#ifndef RUNNER_VYRO_WINDOWS_BRIDGE_H_
#define RUNNER_VYRO_WINDOWS_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

constexpr UINT WM_VYRO_AMPLITUDE = WM_APP + 101;
constexpr UINT WM_VYRO_WAVEFORM_DONE = WM_APP + 102;
// Posted when Dart answered the close prompt: wparam 1 = close, 0 = stay.
constexpr UINT WM_VYRO_CLOSE_ANSWER = WM_APP + 103;

// State shared with detached waveform worker threads. Workers only touch this
// (never the bridge), so they stay safe if the bridge is destroyed first.
struct VyroWaveformShared {
  struct Done {
    int64_t id = 0;
    bool ok = false;
    std::vector<double> peaks;
  };
  std::mutex mutex;
  bool closed = false;
  int active = 0;
  std::vector<Done> done;
};

class VyroWindowsBridge {
 public:
  explicit VyroWindowsBridge(HWND hwnd);
  ~VyroWindowsBridge();

  void AttachToController(flutter::FlutterViewController* controller);
  void Detach();
  void OnAmplitudeMessage(int quantized_level);
  // Platform thread: replies to finished computeWaveform calls.
  void OnWaveformMessage();

  // WM_CLOSE hook. Returns true when the close was swallowed because Dart is
  // being asked to confirm; the window then closes via OnCloseAnswer(true).
  bool OnCloseRequested();
  // Platform thread: Dart answered. True lets the next WM_CLOSE through.
  void OnCloseAnswer(bool close);

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void StartWaveform(
      const std::string& path, int buckets,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::string PickDirectoryDialog();
  bool OpenShellPath(const std::string& path);

  bool StartAudioCapture(int sample_rate, std::string* error_code,
                         std::string* error_message);
  flutter::EncodableValue StopAudioCapture();
  void CancelAudioCapture(bool delete_file);

  static void CALLBACK WaveInProc(HWAVEIN hwi, UINT uMsg, DWORD_PTR dwInstance,
                                  DWORD_PTR dwParam1, DWORD_PTR dwParam2);
  void ProcessAudioBuffer(WAVEHDR* header);

  static std::wstring Utf8ToWide(const std::string& utf8);
  static std::string WideToUtf8(const std::wstring& wide);

  HWND hwnd_;
  bool close_guard_enabled_{false};
  bool close_pending_{false};
  bool close_allowed_{false};
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::shared_ptr<VyroWaveformShared> waveform_shared_ =
      std::make_shared<VyroWaveformShared>();
  std::unordered_map<
      int64_t, std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>>
      pending_waveforms_;  // platform thread only
  int64_t next_waveform_id_{1};

  std::mutex capture_mutex_;
  std::atomic<bool> capturing_{false};
  HWAVEIN wave_in_{nullptr};
  std::vector<WAVEHDR> headers_;
  std::vector<std::vector<char>> buffers_;
  std::ofstream capture_stream_;
  std::wstring capture_file_wide_;
  std::string capture_file_utf8_;
  int capture_sample_rate_{44100};
  ULONGLONG capture_start_ticks_{0};
  int64_t captured_bytes_{0};
};

#endif  // RUNNER_VYRO_WINDOWS_BRIDGE_H_
