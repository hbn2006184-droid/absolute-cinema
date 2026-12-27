#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "absolute_cinema/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setFullScreen") {
      const auto* on = std::get_if<bool>(call.arguments());
      SetFullScreen(on != nullptr && *on);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });

  // The app shows the window itself once it knows its size. Showing it here
  // too would undo a window that opens maximized.

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetFullScreen(bool on) {
  HWND window = GetHandle();
  if (window == nullptr || on == full_screen_) {
    return;
  }
  full_screen_ = on;
  // The window takes several sizes on its way. Following each of them while a
  // film plays can leave Flutter drawing for one size and showing at another,
  // so its view moves once, at the end.
  settling_ = true;
  if (on) {
    style_before_ = GetWindowLongPtr(window, GWL_STYLE);
    GetWindowPlacement(window, &placement_before_);
    MONITORINFO monitor = {sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                   &monitor);
    if (IsZoomed(window)) {
      // A maximized window keeps clear of the taskbar whatever size it is given.
      ShowWindow(window, SW_SHOWNORMAL);
    }
    SetWindowLongPtr(window, GWL_STYLE,
                     GetWindowLongPtr(window, GWL_STYLE) & ~WS_OVERLAPPEDWINDOW);
    const RECT& area = monitor.rcMonitor;
    SetWindowPos(window, HWND_TOP, area.left, area.top, area.right - area.left,
                 area.bottom - area.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  } else {
    SetWindowLongPtr(window, GWL_STYLE, style_before_ & ~WS_MAXIMIZE);
    SetWindowPlacement(window, &placement_before_);
    SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
  }
  settling_ = false;
  if (flutter_controller_ && flutter_controller_->view()) {
    RECT area = GetClientArea();
    MoveWindow(flutter_controller_->view()->GetNativeWindow(), area.left,
               area.top, area.right - area.left, area.bottom - area.top, TRUE);
  }
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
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

  if (settling_ && message == WM_SIZE) {
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
