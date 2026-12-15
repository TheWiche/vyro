#include "vyro_windows_bridge.h"

#include "vyro_waveform_decoder.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <wininet.h>

#include <algorithm>
#include <cmath>
#include <thread>

namespace {

constexpr int kWaveBufferCount = 4;
constexpr int kWaveBufferFrames = 2048;

const std::string* FindStringArg(const flutter::EncodableMap* args,
                                 const char* key) {
  if (!args) return nullptr;
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return nullptr;
  return std::get_if<std::string>(&it->second);
}

int FindIntArg(const flutter::EncodableMap* args, const char* key,
               int fallback) {
  if (!args) return fallback;
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return fallback;
  if (const auto* val = std::get_if<int32_t>(&it->second)) {
    return *val;
  }
  if (const auto* val64 = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*val64);
  }
  return fallback;
}

}  // namespace

VyroWindowsBridge::VyroWindowsBridge(HWND hwnd) : hwnd_(hwnd) {}

VyroWindowsBridge::~VyroWindowsBridge() { Detach(); }

void VyroWindowsBridge::AttachToController(
    flutter::FlutterViewController* controller) {
  if (!controller || !controller->engine()) return;
  channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          controller->engine()->messenger(), "com.vyro.app/native",
          &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });
}

void VyroWindowsBridge::Detach() {
  CancelAudioCapture(true);
  {
    // Workers still running will see `closed` and drop their result.
    std::lock_guard<std::mutex> lock(waveform_shared_->mutex);
    waveform_shared_->closed = true;
    waveform_shared_->done.clear();
  }
  pending_waveforms_.clear();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

void VyroWindowsBridge::OnAmplitudeMessage(int quantized_level) {
  if (!channel_ || !capturing_.load()) return;
  const double level =
      std::clamp(static_cast<double>(quantized_level) / 10000.0, 0.0, 1.0);
  channel_->InvokeMethod("onAudioAmplitude",
                         std::make_unique<flutter::EncodableValue>(level));
}

void VyroWindowsBridge::StartWaveform(
    const std::string& path, int buckets,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::wstring wide_path = Utf8ToWide(path);
  if (wide_path.empty()) {
    result->Success(flutter::EncodableValue());
    return;
  }
  const int64_t id = next_waveform_id_++;
  {
    std::lock_guard<std::mutex> lock(waveform_shared_->mutex);
    if (waveform_shared_->closed || waveform_shared_->active >= 3) {
      result->Success(flutter::EncodableValue());
      return;
    }
    ++waveform_shared_->active;
  }
  pending_waveforms_[id] = std::move(result);

  // The method result may only be used on the platform thread, so the worker
  // queues its outcome and posts a window message; OnWaveformMessage replies.
  std::shared_ptr<VyroWaveformShared> shared = waveform_shared_;
  const HWND hwnd = hwnd_;
  std::thread([shared, hwnd, id, wide_path, buckets]() {
    std::vector<double> peaks;
    bool ok = false;
    try {
      ok = ComputeWaveformPeaks(wide_path, buckets, &peaks);
    } catch (...) {
      ok = false;
    }
    std::lock_guard<std::mutex> lock(shared->mutex);
    --shared->active;
    if (shared->closed) return;
    VyroWaveformShared::Done done;
    done.id = id;
    done.ok = ok;
    done.peaks = std::move(peaks);
    shared->done.push_back(std::move(done));
    if (hwnd) ::PostMessageW(hwnd, WM_VYRO_WAVEFORM_DONE, 0, 0);
  }).detach();
}

bool VyroWindowsBridge::OnCloseRequested() {
  if (close_allowed_) {
    close_allowed_ = false;
    return false;
  }
  // Fail open: no guard, no channel or a prompt already on screen must never
  // leave the window impossible to close (except the prompt case, which
  // just waits for the answer already on its way).
  if (!close_guard_enabled_ || !channel_) return false;
  if (close_pending_) return true;
  close_pending_ = true;
  const HWND hwnd = hwnd_;
  auto post = [hwnd](bool close) {
    if (::IsWindow(hwnd)) {
      ::PostMessageW(hwnd, WM_VYRO_CLOSE_ANSWER, close ? 1 : 0, 0);
    }
  };
  channel_->InvokeMethod(
      "onCloseRequested", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [post](const flutter::EncodableValue* value) {
            bool close = true;
            if (value) {
              if (const auto* b = std::get_if<bool>(value)) close = *b;
            }
            post(close);
          },
          [post](const std::string&, const std::string&,
                 const flutter::EncodableValue*) { post(true); },
          [post]() { post(true); }));
  return true;
}

void VyroWindowsBridge::OnCloseAnswer(bool close) {
  close_pending_ = false;
  if (!close) return;
  close_allowed_ = true;
  if (hwnd_ && ::IsWindow(hwnd_)) ::PostMessageW(hwnd_, WM_CLOSE, 0, 0);
}

void VyroWindowsBridge::OnWaveformMessage() {
  std::vector<VyroWaveformShared::Done> finished;
  {
    std::lock_guard<std::mutex> lock(waveform_shared_->mutex);
    finished.swap(waveform_shared_->done);
  }
  for (auto& item : finished) {
    auto it = pending_waveforms_.find(item.id);
    if (it == pending_waveforms_.end()) continue;
    auto result = std::move(it->second);
    pending_waveforms_.erase(it);
    if (!item.ok || item.peaks.empty()) {
      result->Success(flutter::EncodableValue());
      continue;
    }
    flutter::EncodableList list;
    list.reserve(item.peaks.size());
    for (double v : item.peaks) list.emplace_back(flutter::EncodableValue(v));
    result->Success(flutter::EncodableValue(list));
  }
}

void VyroWindowsBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());

  if (method == "getAppVersion") {
    std::string version =
#if defined(FLUTTER_VERSION) && defined(FLUTTER_VERSION_BUILD)
        std::string(FLUTTER_VERSION) + "+" +
        std::to_string(FLUTTER_VERSION_BUILD);
#elif defined(FLUTTER_VERSION)
        std::string(FLUTTER_VERSION);
#else
        "3.4.0+36";
#endif
    result->Success(flutter::EncodableValue(version));
    return;
  }

  if (method == "setCloseGuard") {
    bool enabled = false;
    if (args) {
      auto it = args->find(flutter::EncodableValue("enabled"));
      if (it != args->end()) {
        if (const auto* b = std::get_if<bool>(&it->second)) enabled = *b;
      }
    }
    close_guard_enabled_ = enabled;
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "getSupportedAbis") {
    flutter::EncodableList abis;
    abis.push_back(flutter::EncodableValue("windows-x64"));
    result->Success(flutter::EncodableValue(abis));
    return;
  }

  if (method == "getCacheDir") {
    wchar_t temp_buf[MAX_PATH];
    DWORD len = ::GetTempPathW(MAX_PATH, temp_buf);
    if (len == 0 || len >= MAX_PATH) {
      result->Success(flutter::EncodableValue());
      return;
    }
    std::wstring path(temp_buf, len);
    while (!path.empty() && (path.back() == L'\\' || path.back() == L'/')) {
      path.pop_back();
    }
    result->Success(flutter::EncodableValue(WideToUtf8(path)));
    return;
  }

  if (method == "isWifiConnected") {
    DWORD flags = 0;
    const BOOL online = ::InternetGetConnectedState(&flags, 0);
    result->Success(flutter::EncodableValue(online != FALSE));
    return;
  }

  if (method == "pickDirectory") {
    const std::string picked = PickDirectoryDialog();
    if (picked.empty()) {
      result->Success(flutter::EncodableValue());
    } else {
      result->Success(flutter::EncodableValue(picked));
    }
    return;
  }

  if (method == "openFolder" || method == "openMediaFile" ||
      method == "launchWindowsInstaller") {
    const std::string* path = FindStringArg(args, "path");
    if (!path || path->empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    result->Success(flutter::EncodableValue(OpenShellPath(*path)));
    return;
  }

  if (method == "computeWaveform") {
    const std::string* path = FindStringArg(args, "path");
    if (!path || path->empty()) {
      result->Success(flutter::EncodableValue());
      return;
    }
    StartWaveform(*path, FindIntArg(args, "buckets", 200), std::move(result));
    return;
  }

  if (method == "startAudioCapture") {
    const int rate = FindIntArg(args, "sampleRate", 44100);
    std::string err_code;
    std::string err_msg;
    if (StartAudioCapture(rate, &err_code, &err_msg)) {
      result->Success(flutter::EncodableValue(true));
    } else if (!err_code.empty()) {
      result->Error(err_code, err_msg);
    } else {
      result->Success(flutter::EncodableValue(false));
    }
    return;
  }

  if (method == "stopAudioCapture") {
    result->Success(StopAudioCapture());
    return;
  }

  if (method == "cancelAudioCapture") {
    CancelAudioCapture(true);
    result->Success(flutter::EncodableValue(true));
    return;
  }

  result->NotImplemented();
}

std::string VyroWindowsBridge::PickDirectoryDialog() {
  std::string selected;
  IFileOpenDialog* dialog = nullptr;
  HRESULT hr = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL,
                                  IID_IFileOpenDialog,
                                  reinterpret_cast<void**>(&dialog));
  if (SUCCEEDED(hr) && dialog) {
    DWORD options = 0;
    if (SUCCEEDED(dialog->GetOptions(&options))) {
      dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                         FOS_PATHMUSTEXIST);
    }
    dialog->SetTitle(L"Seleccionar carpeta en VYRO");
    if (SUCCEEDED(dialog->Show(hwnd_))) {
      IShellItem* item = nullptr;
      if (SUCCEEDED(dialog->GetResult(&item)) && item) {
        PWSTR psz_path = nullptr;
        if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &psz_path)) &&
            psz_path) {
          selected = WideToUtf8(psz_path);
          ::CoTaskMemFree(psz_path);
        }
        item->Release();
      }
    }
    dialog->Release();
  }
  return selected;
}

bool VyroWindowsBridge::OpenShellPath(const std::string& path) {
  const std::wstring wide = Utf8ToWide(path);
  if (wide.empty()) return false;
  HINSTANCE res = ::ShellExecuteW(hwnd_, L"open", wide.c_str(), nullptr,
                                  nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(res) > 32;
}

bool VyroWindowsBridge::StartAudioCapture(int sample_rate,
                                          std::string* error_code,
                                          std::string* error_message) {
  CancelAudioCapture(true);

  if (::waveInGetNumDevs() == 0) {
    if (error_code) *error_code = "PERMISSION_DENIED";
    if (error_message) {
      *error_message =
          "No se detectó ningún micrófono o dispositivo de entrada en Windows.";
    }
    return false;
  }

  wchar_t temp_dir[MAX_PATH];
  DWORD temp_len = ::GetTempPathW(MAX_PATH, temp_dir);
  if (temp_len == 0 || temp_len >= MAX_PATH) {
    if (error_code) *error_code = "CAPTURE_ERROR";
    if (error_message) *error_message = "No se pudo acceder a Temp.";
    return false;
  }

  const int clamped_rate = std::clamp(sample_rate, 8000, 48000);
  const ULONGLONG ticks = ::GetTickCount64();
  std::wstring file_path =
      std::wstring(temp_dir, temp_len) + L"vyro_capture_" +
      std::to_wstring(ticks) + L".pcm";

  std::lock_guard<std::mutex> lock(capture_mutex_);
  capture_stream_.open(file_path, std::ios::binary | std::ios::trunc);
  if (!capture_stream_.is_open()) {
    if (error_code) *error_code = "CAPTURE_ERROR";
    if (error_message) {
      *error_message = "No se pudo crear el archivo temporal de audio.";
    }
    return false;
  }

  WAVEFORMATEX wfx{};
  wfx.wFormatTag = WAVE_FORMAT_PCM;
  wfx.nChannels = 1;
  wfx.nSamplesPerSec = static_cast<DWORD>(clamped_rate);
  wfx.wBitsPerSample = 16;
  wfx.nBlockAlign = static_cast<WORD>((wfx.nChannels * wfx.wBitsPerSample) / 8);
  wfx.nAvgBytesPerSec = wfx.nSamplesPerSec * wfx.nBlockAlign;
  wfx.cbSize = 0;

  MMRESULT mm = ::waveInOpen(&wave_in_, WAVE_MAPPER, &wfx,
                             reinterpret_cast<DWORD_PTR>(&WaveInProc),
                             reinterpret_cast<DWORD_PTR>(this),
                             CALLBACK_FUNCTION);
  if (mm != MMSYSERR_NOERROR || !wave_in_) {
    capture_stream_.close();
    ::DeleteFileW(file_path.c_str());
    if (error_code) {
      *error_code =
          (mm == MMSYSERR_ALLOCATED) ? "PERMISSION_DENIED" : "CAPTURE_ERROR";
    }
    if (error_message) {
      *error_message = "No se pudo abrir el dispositivo de grabación.";
    }
    return false;
  }

  capture_file_wide_ = file_path;
  capture_file_utf8_ = WideToUtf8(file_path);
  capture_sample_rate_ = clamped_rate;
  capture_start_ticks_ = ticks;
  captured_bytes_ = 0;

  const size_t buf_bytes =
      static_cast<size_t>(kWaveBufferFrames) * sizeof(int16_t);
  buffers_.assign(kWaveBufferCount, std::vector<char>(buf_bytes));
  headers_.assign(kWaveBufferCount, WAVEHDR{});

  capturing_.store(true);
  for (int i = 0; i < kWaveBufferCount; ++i) {
    headers_[i].lpData = buffers_[i].data();
    headers_[i].dwBufferLength = static_cast<DWORD>(buf_bytes);
    headers_[i].dwFlags = 0;
    ::waveInPrepareHeader(wave_in_, &headers_[i], sizeof(WAVEHDR));
    ::waveInAddBuffer(wave_in_, &headers_[i], sizeof(WAVEHDR));
  }

  mm = ::waveInStart(wave_in_);
  if (mm != MMSYSERR_NOERROR) {
    capturing_.store(false);
    ::waveInReset(wave_in_);
    for (auto& hdr : headers_) {
      ::waveInUnprepareHeader(wave_in_, &hdr, sizeof(WAVEHDR));
    }
    ::waveInClose(wave_in_);
    wave_in_ = nullptr;
    capture_stream_.close();
    ::DeleteFileW(file_path.c_str());
    headers_.clear();
    buffers_.clear();
    if (error_code) *error_code = "CAPTURE_ERROR";
    if (error_message) *error_message = "No se pudo iniciar la captura.";
    return false;
  }

  return true;
}

flutter::EncodableValue VyroWindowsBridge::StopAudioCapture() {
  std::string out_path;
  int sample_rate = 44100;
  int64_t byte_count = 0;
  int64_t duration_ms = 0;

  capturing_.store(false);
  {
    std::lock_guard<std::mutex> lock(capture_mutex_);
    if (wave_in_) {
      ::waveInStop(wave_in_);
      ::waveInReset(wave_in_);
      for (auto& hdr : headers_) {
        ::waveInUnprepareHeader(wave_in_, &hdr, sizeof(WAVEHDR));
      }
      ::waveInClose(wave_in_);
      wave_in_ = nullptr;
    }
    headers_.clear();
    buffers_.clear();

    if (capture_stream_.is_open()) {
      capture_stream_.flush();
      capture_stream_.close();
    }

    out_path = capture_file_utf8_;
    sample_rate = capture_sample_rate_;
    byte_count = captured_bytes_;
    const ULONGLONG now_ticks = ::GetTickCount64();
    duration_ms = (now_ticks >= capture_start_ticks_)
                      ? static_cast<int64_t>(now_ticks - capture_start_ticks_)
                      : 0;
  }

  if (out_path.empty() || byte_count <= 0) {
    return flutter::EncodableValue();
  }

  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("path")] = flutter::EncodableValue(out_path);
  payload[flutter::EncodableValue("sampleRate")] =
      flutter::EncodableValue(sample_rate);
  payload[flutter::EncodableValue("channels")] = flutter::EncodableValue(1);
  payload[flutter::EncodableValue("durationMs")] =
      flutter::EncodableValue(duration_ms);
  payload[flutter::EncodableValue("byteCount")] =
      flutter::EncodableValue(byte_count);
  return flutter::EncodableValue(payload);
}

void VyroWindowsBridge::CancelAudioCapture(bool delete_file) {
  capturing_.store(false);
  std::lock_guard<std::mutex> lock(capture_mutex_);
  if (wave_in_) {
    ::waveInStop(wave_in_);
    ::waveInReset(wave_in_);
    for (auto& hdr : headers_) {
      ::waveInUnprepareHeader(wave_in_, &hdr, sizeof(WAVEHDR));
    }
    ::waveInClose(wave_in_);
    wave_in_ = nullptr;
  }
  headers_.clear();
  buffers_.clear();
  if (capture_stream_.is_open()) {
    capture_stream_.close();
  }
  if (delete_file && !capture_file_wide_.empty()) {
    ::DeleteFileW(capture_file_wide_.c_str());
  }
  capture_file_wide_.clear();
  capture_file_utf8_.clear();
  captured_bytes_ = 0;
}

void CALLBACK VyroWindowsBridge::WaveInProc(HWAVEIN hwi, UINT uMsg,
                                            DWORD_PTR dwInstance,
                                            DWORD_PTR dwParam1,
                                            DWORD_PTR dwParam2) {
  if (uMsg != WIM_DATA || dwInstance == 0 || dwParam1 == 0) return;
  auto* self = reinterpret_cast<VyroWindowsBridge*>(dwInstance);
  auto* hdr = reinterpret_cast<WAVEHDR*>(dwParam1);
  self->ProcessAudioBuffer(hdr);
}

void VyroWindowsBridge::ProcessAudioBuffer(WAVEHDR* header) {
  if (!capturing_.load() || !header) return;
  const DWORD bytes = header->dwBytesRecorded;
  if (bytes >= sizeof(int16_t)) {
    double sum_sq = 0.0;
    const size_t sample_count = bytes / sizeof(int16_t);
    const auto* samples = reinterpret_cast<const int16_t*>(header->lpData);
    for (size_t i = 0; i < sample_count; ++i) {
      const double norm = static_cast<double>(samples[i]) / 32768.0;
      sum_sq += norm * norm;
    }
    const double rms = std::sqrt(sum_sq / static_cast<double>(sample_count));
    const int quantized =
        std::clamp(static_cast<int>(rms * 3.2 * 10000.0), 0, 10000);
    if (hwnd_) {
      ::PostMessageW(hwnd_, WM_VYRO_AMPLITUDE,
                     static_cast<WPARAM>(quantized), 0);
    }
  }

  std::lock_guard<std::mutex> lock(capture_mutex_);
  if (capturing_.load() && capture_stream_.is_open() && bytes > 0) {
    capture_stream_.write(header->lpData, static_cast<std::streamsize>(bytes));
    captured_bytes_ += static_cast<int64_t>(bytes);
  }
  if (capturing_.load() && wave_in_) {
    ::waveInAddBuffer(wave_in_, header, sizeof(WAVEHDR));
  }
}

std::wstring VyroWindowsBridge::Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring out(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), out.data(), needed);
  return out;
}

std::string VyroWindowsBridge::WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int needed = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) return {};
  std::string out(static_cast<size_t>(needed), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                        static_cast<int>(wide.size()), out.data(), needed,
                        nullptr, nullptr);
  return out;
}
