#ifndef RUNNER_VYRO_WINDOW_STATE_H_
#define RUNNER_VYRO_WINDOW_STATE_H_

// Persists the main window placement (position, size, maximized) in
// %APPDATA%\VYRO\window_state.json and resolves a safe placement at startup.
//
// Header-only on purpose: no CMake source list changes are needed.
// All coordinates are physical pixels in virtual-screen space (the process is
// per-monitor DPI aware), exactly as returned by GetWindowRect.

#include <windows.h>

#include <flutter_windows.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <string>

namespace vyro_window_state {

// Logical (96 dpi) sizes. The minimum MUST match the WM_GETMINMAXINFO values
// in flutter_window.cpp (880 x 600).
constexpr int kMinWidthDip = 880;
constexpr int kMinHeightDip = 600;
constexpr int kDefaultWidthDip = 1280;
constexpr int kDefaultHeightDip = 780;

struct State {
  LONG x = 0;
  LONG y = 0;
  LONG width = 0;   // Outer window width, physical pixels (restored state).
  LONG height = 0;  // Outer window height, physical pixels (restored state).
  UINT dpi = 96;    // DPI of the monitor the rect was captured on.
  bool maximized = false;
};

struct Placement {
  RECT bounds;     // Physical pixels; the "restored" (non-maximized) rect.
  bool maximized;  // Show maximized after creation.
};

inline std::wstring StateDirectory() {
  const DWORD len = ::GetEnvironmentVariableW(L"APPDATA", nullptr, 0);
  if (len == 0) {
    return L"";
  }
  std::wstring dir(len, L'\0');
  const DWORD written = ::GetEnvironmentVariableW(L"APPDATA", &dir[0], len);
  if (written == 0 || written >= len) {
    return L"";
  }
  dir.resize(written);
  return dir + L"\\VYRO";
}

inline std::wstring StatePath() {
  const std::wstring dir = StateDirectory();
  return dir.empty() ? L"" : dir + L"\\window_state.json";
}

inline bool FindInteger(const std::string& text, const char* key,
                        long long* value) {
  const std::string needle = std::string("\"") + key + "\"";
  size_t pos = text.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  pos = text.find(':', pos + needle.size());
  if (pos == std::string::npos) {
    return false;
  }
  const char* begin = text.c_str() + pos + 1;
  char* end = nullptr;
  const long long parsed = std::strtoll(begin, &end, 10);
  if (end == begin) {
    return false;
  }
  *value = parsed;
  return true;
}

inline bool FindBool(const std::string& text, const char* key, bool* value) {
  const std::string needle = std::string("\"") + key + "\"";
  size_t pos = text.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  pos = text.find(':', pos + needle.size());
  if (pos == std::string::npos) {
    return false;
  }
  ++pos;
  while (pos < text.size() && (text[pos] == ' ' || text[pos] == '\t' ||
                               text[pos] == '\r' || text[pos] == '\n')) {
    ++pos;
  }
  if (text.compare(pos, 4, "true") == 0) {
    *value = true;
    return true;
  }
  if (text.compare(pos, 5, "false") == 0) {
    *value = false;
    return true;
  }
  return false;
}

// Reads and validates the saved state. Returns false if missing or corrupt.
inline bool LoadState(State* state) {
  const std::wstring path = StatePath();
  if (path.empty()) {
    return false;
  }
  HANDLE file = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                              nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return false;
  }
  std::string text;
  LARGE_INTEGER size{};
  if (::GetFileSizeEx(file, &size) && size.QuadPart > 0 &&
      size.QuadPart <= 4096) {
    text.resize(static_cast<size_t>(size.QuadPart));
    DWORD read = 0;
    if (!::ReadFile(file, &text[0], static_cast<DWORD>(text.size()), &read,
                    nullptr)) {
      read = 0;
    }
    text.resize(read);
  }
  ::CloseHandle(file);
  if (text.empty()) {
    return false;
  }

  long long x = 0, y = 0, width = 0, height = 0, dpi = 0;
  bool maximized = false;
  if (!FindInteger(text, "x", &x) || !FindInteger(text, "y", &y) ||
      !FindInteger(text, "width", &width) ||
      !FindInteger(text, "height", &height) ||
      !FindInteger(text, "dpi", &dpi)) {
    return false;
  }
  FindBool(text, "maximized", &maximized);  // Optional; defaults to false.

  constexpr long long kLimit = 100000;
  if (width < 100 || height < 100 || width > kLimit || height > kLimit ||
      x < -kLimit || x > kLimit || y < -kLimit || y > kLimit || dpi < 48 ||
      dpi > 960) {
    return false;
  }
  state->x = static_cast<LONG>(x);
  state->y = static_cast<LONG>(y);
  state->width = static_cast<LONG>(width);
  state->height = static_cast<LONG>(height);
  state->dpi = static_cast<UINT>(dpi);
  state->maximized = maximized;
  return true;
}

// Writes the state atomically (temp file + replace). Failures are ignored:
// remembering the window is a convenience, never a reason to fail.
inline void SaveState(const State& state) {
  const std::wstring dir = StateDirectory();
  const std::wstring path = StatePath();
  if (dir.empty() || path.empty()) {
    return;
  }
  ::CreateDirectoryW(dir.c_str(), nullptr);  // Fails harmlessly if it exists.

  const std::string json =
      "{\n  \"x\": " + std::to_string(state.x) +
      ",\n  \"y\": " + std::to_string(state.y) +
      ",\n  \"width\": " + std::to_string(state.width) +
      ",\n  \"height\": " + std::to_string(state.height) +
      ",\n  \"dpi\": " + std::to_string(state.dpi) +
      ",\n  \"maximized\": " + (state.maximized ? "true" : "false") + "\n}\n";

  const std::wstring temp = path + L".tmp";
  HANDLE file = ::CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return;
  }
  DWORD written = 0;
  const BOOL ok = ::WriteFile(file, json.data(),
                              static_cast<DWORD>(json.size()), &written,
                              nullptr);
  ::CloseHandle(file);
  if (!ok || written != json.size() ||
      !::MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING)) {
    ::DeleteFileW(temp.c_str());
  }
}

inline UINT MonitorDpi(HMONITOR monitor) {
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  return dpi == 0 ? 96 : dpi;
}

// Fits a window rect into |work|: enforces the minimum size (unless the work
// area itself is smaller), caps the size to the work area and pulls the
// position fully on screen.
inline RECT FitIntoWorkArea(LONG x, LONG y, LONG width, LONG height, UINT dpi,
                            const RECT& work) {
  const double scale = static_cast<double>(dpi) / 96.0;
  const LONG min_width = static_cast<LONG>(std::lround(kMinWidthDip * scale));
  const LONG min_height = static_cast<LONG>(std::lround(kMinHeightDip * scale));
  const LONG work_width = work.right - work.left;
  const LONG work_height = work.bottom - work.top;

  width = std::min(std::max(width, min_width), work_width);
  height = std::min(std::max(height, min_height), work_height);
  x = std::max(work.left, std::min(x, work.right - width));
  y = std::max(work.top, std::min(y, work.bottom - height));
  return RECT{x, y, x + width, y + height};
}

// Default size, centered in the primary monitor's work area.
inline RECT DefaultBounds() {
  const POINT origin = {0, 0};
  HMONITOR monitor = ::MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  const UINT dpi = MonitorDpi(monitor);
  const double scale = static_cast<double>(dpi) / 96.0;
  const LONG default_width =
      static_cast<LONG>(std::lround(kDefaultWidthDip * scale));
  const LONG default_height =
      static_cast<LONG>(std::lround(kDefaultHeightDip * scale));
  if (!::GetMonitorInfo(monitor, &info)) {
    // Should not happen; fall back to the historical position.
    return RECT{40, 24, 40 + default_width, 24 + default_height};
  }
  const RECT fit =
      FitIntoWorkArea(0, 0, default_width, default_height, dpi, info.rcWork);
  const LONG w = fit.right - fit.left;
  const LONG h = fit.bottom - fit.top;
  const LONG x =
      info.rcWork.left + ((info.rcWork.right - info.rcWork.left) - w) / 2;
  const LONG y =
      info.rcWork.top + ((info.rcWork.bottom - info.rcWork.top) - h) / 2;
  return RECT{x, y, x + w, y + h};
}

// Re-validates a saved rect against the monitors that exist right now.
// Returns false when it no longer lands on any monitor (e.g. unplugged).
inline bool TryRestoreBounds(const State& state, RECT* bounds) {
  const RECT saved = {state.x, state.y, state.x + state.width,
                      state.y + state.height};
  HMONITOR monitor = ::MonitorFromRect(&saved, MONITOR_DEFAULTTONULL);
  if (monitor == nullptr) {
    return false;
  }
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!::GetMonitorInfo(monitor, &info)) {
    return false;
  }
  // Keep the same logical size if that monitor's DPI changed since saving.
  const UINT dpi = MonitorDpi(monitor);
  const double ratio = static_cast<double>(dpi) / static_cast<double>(state.dpi);
  *bounds = FitIntoWorkArea(
      state.x, state.y, static_cast<LONG>(std::lround(state.width * ratio)),
      static_cast<LONG>(std::lround(state.height * ratio)), dpi, info.rcWork);
  return true;
}

// Startup entry point: saved placement when valid, otherwise the default.
inline Placement ResolveInitialPlacement() {
  State state;
  const bool have_state = LoadState(&state);
  RECT bounds{};
  if (have_state && TryRestoreBounds(state, &bounds)) {
    return Placement{bounds, state.maximized};
  }
  return Placement{DefaultBounds(), have_state && state.maximized};
}

}  // namespace vyro_window_state

#endif  // RUNNER_VYRO_WINDOW_STATE_H_
