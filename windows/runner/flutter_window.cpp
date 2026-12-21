#include "flutter_window.h"

#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  // WHY the destructor releases it too: window_manager's `destroy` (the close
  // path IRIS uses) posts WM_QUIT before SC_CLOSE, so the message loop exits
  // first and WM_DESTROY is never dispatched - OnDestroy never runs. The
  // controller is then destroyed as a plain member here, which kills the
  // Flutter child window and synchronously re-enters MessageHandler with
  // WM_PARENTNOTIFY(WM_DESTROY) while the member still points at the
  // half-destroyed controller (view reset, engine not). Forwarding that
  // message dereferences a null view: 0xC0000005 in flutter_windows.dll.
  ReleaseController();
}

void FlutterWindow::ReleaseController() {
  // Move first, then let the local go: the member is null for the WHOLE
  // destruction, so a re-entrant message sees "no controller" instead of one
  // whose view has already been reset.
  auto controller = std::move(flutter_controller_);
}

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
  // Same release as the destructor: destroying the controller also destroys the
  // Flutter child window, and DestroyWindow synchronously notifies the parent
  // with WM_PARENTNOTIFY(WM_DESTROY). Releasing the member first keeps that
  // re-entrant message away from a controller whose view is already gone.
  ReleaseController();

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
    case WM_FONTCHANGE:
      // A broadcast can arrive after the controller was released above; the
      // engine pointer is only valid while the controller is alive.
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
