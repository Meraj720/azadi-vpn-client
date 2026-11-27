#include "flutter_window.h"

#include <dwmapi.h>
#include <endpointvolume.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <mmdeviceapi.h>
#include <shellapi.h>

#include <cmath>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWCP_DEFAULT
#define DWMWCP_DEFAULT 0
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif

namespace {

bool IsSystemAudioMuted() {
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = ::CoCreateInstance(
      __uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
      __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr) || enumerator == nullptr) {
    return false;
  }

  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
  enumerator->Release();
  if (FAILED(hr) || device == nullptr) {
    return false;
  }

  IAudioEndpointVolume* endpoint_volume = nullptr;
  hr = device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&endpoint_volume));
  device->Release();
  if (FAILED(hr) || endpoint_volume == nullptr) {
    return false;
  }

  BOOL is_muted = FALSE;
  hr = endpoint_volume->GetMute(&is_muted);
  endpoint_volume->Release();
  if (FAILED(hr)) {
    return false;
  }
  return is_muted == TRUE;
}

bool IsFocusAssistOrQuietActive() {
  QUERY_USER_NOTIFICATION_STATE state = QUNS_ACCEPTS_NOTIFICATIONS;
  if (SUCCEEDED(::SHQueryUserNotificationState(&state))) {
    if (state == QUNS_BUSY || state == QUNS_RUNNING_D3D_FULL_SCREEN ||
        state == QUNS_PRESENTATION_MODE || state == QUNS_QUIET_TIME) {
      return true;
    }
  }

  DWORD toasts_enabled = 1;
  DWORD size = sizeof(toasts_enabled);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Notifications\\Settings",
      L"NOC_GLOBAL_SETTING_TOASTS_ENABLED", RRF_RT_REG_DWORD, nullptr,
      &toasts_enabled, &size);
  if (status == ERROR_SUCCESS && toasts_enabled == 0) {
    return true;
  }

  return false;
}

bool ShouldAllowWindowsUiAudio() {
  return !IsSystemAudioMuted() && !IsFocusAssistOrQuietActive();
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupAudioChannel();
  SetupWindowChannel();
  ApplyWindowMode(false);
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupAudioChannel() {
  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "me.azadivpn.app/audio",
          &flutter::StandardMethodCodec::GetInstance());

  audio_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "isOsAudioAllowed") {
          result->Success(flutter::EncodableValue(ShouldAllowWindowsUiAudio()));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::SetupWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "me.azadivpn.app/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setSplashFloatingCard") {
          ApplyWindowMode(true);
          result->Success();
          return;
        }
        if (call.method_name() == "setMainWindow") {
          ApplyWindowMode(false);
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::ApplyWindowMode(bool floating_card) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  is_floating_card_ = floating_card;
  const bool was_visible = ::IsWindowVisible(hwnd) == TRUE;

  HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (!::GetMonitorInfo(monitor, &mi)) {
    ::SystemParametersInfo(SPI_GETWORKAREA, 0, &mi.rcWork, 0);
  }

  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const double scale = dpi / 96.0;

  const DWORD base_style =
      floating_card ? (WS_POPUP | WS_CLIPCHILDREN) : WS_OVERLAPPEDWINDOW;
  const DWORD style = was_visible ? (base_style | WS_VISIBLE) : base_style;
  ::SetWindowLongPtr(hwnd, GWL_STYLE, static_cast<LONG_PTR>(style));

  const LONG corner_pref = floating_card ? DWMWCP_ROUND : DWMWCP_DEFAULT;
  ::DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner_pref,
                          sizeof(corner_pref));

  const int logical_w = floating_card ? 460 : 960;
  const int logical_h = floating_card ? 312 : 640;
  int target_w = static_cast<int>(std::lround(logical_w * scale));
  int target_h = static_cast<int>(std::lround(logical_h * scale));

  if (!floating_card) {
    RECT client_rect{0, 0, target_w, target_h};
    const DWORD ex_style =
        static_cast<DWORD>(::GetWindowLongPtr(hwnd, GWL_EXSTYLE));
    ::AdjustWindowRectExForDpi(&client_rect, style, FALSE, ex_style, dpi);
    target_w = client_rect.right - client_rect.left;
    target_h = client_rect.bottom - client_rect.top;
  }

  const int work_w = mi.rcWork.right - mi.rcWork.left;
  const int work_h = mi.rcWork.bottom - mi.rcWork.top;
  const int x = mi.rcWork.left + (work_w - target_w) / 2;
  const int y = mi.rcWork.top + (work_h - target_h) / 2;

  ::SetWindowPos(hwnd, nullptr, x, y, target_w, target_h,
                 SWP_FRAMECHANGED | SWP_NOZORDER | SWP_NOACTIVATE);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  audio_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
