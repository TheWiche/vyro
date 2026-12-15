#include "flutter_window.h"

#include <dwmapi.h>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  windows_bridge_ = std::make_unique<VyroWindowsBridge>(GetHandle());
  windows_bridge_->AttachToController(flutter_controller_.get());

  BOOL use_dark_mode = TRUE;
  ::DwmSetWindowAttribute(GetHandle(), 20, &use_dark_mode,
                          sizeof(use_dark_mode));

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (windows_bridge_) {
    windows_bridge_->Detach();
    windows_bridge_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_VYRO_AMPLITUDE:
      if (windows_bridge_) {
        windows_bridge_->OnAmplitudeMessage(static_cast<int>(wparam));
      }
      return 0;
    case WM_VYRO_WAVEFORM_DONE:
      if (windows_bridge_) {
        windows_bridge_->OnWaveformMessage();
      }
      return 0;
    case WM_CLOSE:
      // Ask Dart first ("¿Cerrar VYRO?"); the bridge lets the close through
      // once confirmed. Shutdown (WM_ENDSESSION) never reaches here.
      if (windows_bridge_ && windows_bridge_->OnCloseRequested()) {
        return 0;
      }
      break;
    case WM_VYRO_CLOSE_ANSWER:
      if (windows_bridge_) {
        windows_bridge_->OnCloseAnswer(wparam != 0);
      }
      return 0;
    case WM_GETMINMAXINFO: {
      auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
      const UINT dpi = ::GetDpiForWindow(hwnd);
      const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
      mmi->ptMinTrackSize.x = static_cast<LONG>(880.0 * scale);
      mmi->ptMinTrackSize.y = static_cast<LONG>(600.0 * scale);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
