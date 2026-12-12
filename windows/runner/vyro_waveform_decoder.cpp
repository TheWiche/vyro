#include "vyro_waveform_decoder.h"

#include <windows.h>

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <propvarutil.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdint>

using Microsoft::WRL::ComPtr;

namespace {

constexpr LONGLONG kHnsPerSecond = 10000000LL;
// Tracks longer than this are sampled (seek + short slice) instead of fully
// decoded, keeping the cost bounded.
constexpr LONGLONG kSparseThresholdHns = 10LL * 60LL * kHnsPerSecond;
constexpr LONGLONG kSliceHns = 3500000LL;  // 350 ms
constexpr ULONGLONG kTimeBudgetMs = 60000;

// MF_SOURCE_READER_* are negative enum values; cast once to DWORD (C4245).
constexpr DWORD kMfAudioStream =
    static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
constexpr DWORD kMfAllStreams =
    static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS);
constexpr DWORD kMfMediaSource =
    static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE);

struct Accumulator {
  explicit Accumulator(int n)
      : buckets(n), peak(n, 0.0), sum_sq(n, 0.0), count(n, 0) {}
  void Add(int bucket, double v) {
    if (bucket < 0 || bucket >= buckets) return;
    if (v > peak[bucket]) peak[bucket] = v;
    sum_sq[bucket] += v * v;
    ++count[bucket];
  }
  int buckets;
  std::vector<double> peak;
  std::vector<double> sum_sq;
  std::vector<int64_t> count;
};

// RAII for Media Foundation + COM on the worker thread.
class MediaFoundationScope {
 public:
  MediaFoundationScope() {
    const HRESULT co = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    // S_FALSE: already initialized on this thread (still needs the matching
    // CoUninitialize). RPC_E_CHANGED_MODE: leave COM alone, do not uninit.
    com_initialized_ = SUCCEEDED(co);
    if (SUCCEEDED(co) || co == RPC_E_CHANGED_MODE) {
      mf_ok_ = SUCCEEDED(::MFStartup(MF_VERSION, MFSTARTUP_LITE));
    }
  }
  ~MediaFoundationScope() {
    if (mf_ok_) ::MFShutdown();
    if (com_initialized_) ::CoUninitialize();
  }
  bool ok() const { return mf_ok_; }

 private:
  bool com_initialized_ = false;
  bool mf_ok_ = false;
};

// Reads samples from the reader until |until_hns| (sample timestamps) or EOS.
// |from_hns| drops pre-roll samples. Returns false on a hard read error.
bool ReadRange(IMFSourceReader* reader, int channels, int sample_rate,
               LONGLONG duration_hns, LONGLONG from_hns, LONGLONG until_hns,
               ULONGLONG deadline, Accumulator* acc) {
  const double hns_per_frame = static_cast<double>(kHnsPerSecond) / sample_rate;
  const double buckets_per_hns =
      static_cast<double>(acc->buckets) / static_cast<double>(duration_hns);
  // ~11 kHz of analysis is plenty for a 200-bar envelope.
  const int stride = std::max(1, sample_rate / 11025);
  LONGLONG running_hns = from_hns;

  while (true) {
    if (::GetTickCount64() > deadline) return false;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    ComPtr<IMFSample> sample;
    HRESULT hr = reader->ReadSample(kMfAudioStream, 0,
                                    nullptr, &flags, &timestamp, &sample);
    if (FAILED(hr)) return false;
    if (flags & (MF_SOURCE_READERF_ENDOFSTREAM | MF_SOURCE_READERF_ERROR)) {
      return (flags & MF_SOURCE_READERF_ERROR) == 0;
    }
    if (flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) return false;
    if (!sample) continue;

    LONGLONG start_hns = timestamp;
    if (start_hns <= 0 && running_hns > from_hns) start_hns = running_hns;

    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(sample->ConvertToContiguousBuffer(&buffer)) || !buffer) {
      continue;
    }
    BYTE* data = nullptr;
    DWORD max_len = 0;
    DWORD cur_len = 0;
    if (FAILED(buffer->Lock(&data, &max_len, &cur_len)) || !data) continue;

    const int frames =
        static_cast<int>(cur_len / (sizeof(int16_t) * channels));
    const auto* pcm = reinterpret_cast<const int16_t*>(data);
    bool reached_end = false;
    for (int f = 0; f < frames; f += stride) {
      const LONGLONG t =
          start_hns + static_cast<LONGLONG>(static_cast<double>(f) *
                                            hns_per_frame);
      if (t < from_hns) continue;
      if (t >= until_hns) {
        reached_end = true;
        break;
      }
      int frame_peak = 0;
      for (int c = 0; c < channels; ++c) {
        const int v = std::abs(static_cast<int>(pcm[f * channels + c]));
        if (v > frame_peak) frame_peak = v;
      }
      acc->Add(static_cast<int>(static_cast<double>(t) * buckets_per_hns),
               static_cast<double>(frame_peak) / 32768.0);
    }
    buffer->Unlock();
    running_hns =
        start_hns + static_cast<LONGLONG>(static_cast<double>(frames) *
                                          hns_per_frame);
    if (reached_end || running_hns >= until_hns) return true;
  }
}

bool Finish(const Accumulator& acc, std::vector<double>* out) {
  const int n = acc.buckets;
  std::vector<double> values(n, 0.0);
  std::vector<bool> filled(n, false);
  bool any = false;
  for (int i = 0; i < n; ++i) {
    if (acc.count[i] > 0) {
      const double rms =
          std::sqrt(acc.sum_sq[i] / static_cast<double>(acc.count[i]));
      values[i] = std::clamp(0.6 * acc.peak[i] + 0.4 * rms, 0.0, 1.0);
      filled[i] = true;
      any = true;
    }
  }
  if (!any) return false;
  // Buckets without samples copy the nearest known neighbour.
  int last = -1;
  for (int i = 0; i < n; ++i) {
    if (filled[i]) {
      last = i;
    } else if (last >= 0) {
      values[i] = values[last];
    }
  }
  int first = 0;
  while (first < n && !filled[first]) ++first;
  for (int i = 0; i < first && first < n; ++i) values[i] = values[first];
  *out = std::move(values);
  return true;
}

}  // namespace

bool ComputeWaveformPeaks(const std::wstring& path, int buckets,
                          std::vector<double>* out) {
  if (!out) return false;
  out->clear();
  if (path.empty()) return false;
  const int n = std::clamp(buckets, 8, 1024);

  MediaFoundationScope mf;
  if (!mf.ok()) return false;

  ComPtr<IMFSourceReader> reader;
  if (FAILED(::MFCreateSourceReaderFromURL(path.c_str(), nullptr, &reader)) ||
      !reader) {
    return false;
  }
  reader->SetStreamSelection(kMfAllStreams, FALSE);
  if (FAILED(reader->SetStreamSelection(kMfAudioStream,
                                        TRUE))) {
    return false;
  }

  ComPtr<IMFMediaType> want;
  if (FAILED(::MFCreateMediaType(&want))) return false;
  want->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  want->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  want->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  if (FAILED(reader->SetCurrentMediaType(kMfAudioStream,
                                         nullptr, want.Get()))) {
    return false;
  }

  ComPtr<IMFMediaType> actual;
  if (FAILED(reader->GetCurrentMediaType(kMfAudioStream,
                                         &actual)) ||
      !actual) {
    return false;
  }
  UINT32 channels = 0;
  UINT32 sample_rate = 0;
  UINT32 bits = 0;
  actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels);
  actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &sample_rate);
  actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits);
  if (channels == 0 || sample_rate == 0 || bits != 16) return false;

  PROPVARIANT var;
  ::PropVariantInit(&var);
  LONGLONG duration_hns = 0;
  if (SUCCEEDED(reader->GetPresentationAttribute(kMfMediaSource,
                                                 MF_PD_DURATION, &var)) &&
      var.vt == VT_UI8) {
    duration_hns = static_cast<LONGLONG>(var.uhVal.QuadPart);
  }
  ::PropVariantClear(&var);
  if (duration_hns <= 0) return false;

  Accumulator acc(n);
  const ULONGLONG deadline = ::GetTickCount64() + kTimeBudgetMs;
  const int ch = static_cast<int>(channels);
  const int rate = static_cast<int>(sample_rate);

  if (duration_hns > kSparseThresholdHns) {
    for (int b = 0; b < n; ++b) {
      if (::GetTickCount64() > deadline) return false;
      const LONGLONG start = duration_hns * b / n;
      PROPVARIANT pos;
      ::PropVariantInit(&pos);
      pos.vt = VT_I8;
      pos.hVal.QuadPart = start;
      const GUID time_format = {};  // GUID_NULL: 100-ns units
      const HRESULT hr = reader->SetCurrentPosition(time_format, pos);
      ::PropVariantClear(&pos);
      if (FAILED(hr)) return false;
      if (!ReadRange(reader.Get(), ch, rate, duration_hns, start,
                     start + kSliceHns, deadline, &acc)) {
        return false;
      }
    }
  } else if (!ReadRange(reader.Get(), ch, rate, duration_hns, 0,
                        duration_hns + kHnsPerSecond, deadline, &acc)) {
    return false;
  }
  return Finish(acc, out);
}
