#include "flutter_window.h"

#include <dwmapi.h>
#include <endpointvolume.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <mmdeviceapi.h>
#include <shellapi.h>

#include <cmath>
#include <optional>
#include <string>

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

constexpr const wchar_t kPersonalizeSubKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kRunSubKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr const wchar_t kStartupValueName[] = L"AzadiVPN";
constexpr const wchar_t kMainWindowProp[] = L"AzadiVpnMainWindow";

bool ReadTaskbarLightThemeFromRegistry() {
  DWORD value = 0;
  DWORD size = sizeof(value);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kPersonalizeSubKey, L"SystemUsesLightTheme",
      RRF_RT_REG_DWORD, nullptr, &value, &size);
  if (status != ERROR_SUCCESS) {
    return false;
  }
  return value != 0;
}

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

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized, UINT restore_message_id)
    : project_(project),
      start_minimized_(start_minimized),
      restore_message_id_(restore_message_id) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::SetPropW(hwnd, kMainWindowProp, reinterpret_cast<HANDLE>(1));
  }

  last_taskbar_light_ = ReadTaskbarLightThemeFromRegistry();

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

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (!start_minimized_) {
      this->Show();
    }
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
        const auto& method = call.method_name();
        if (method == "setSplashFloatingCard") {
          ApplyWindowMode(true);
          result->Success();
          return;
        }
        if (method == "setMainWindow") {
          ApplyWindowMode(false);
          result->Success();
          return;
        }
        if (method == "showWindow") {
          RestoreAndFocusWindow();
          result->Success();
          return;
        }
        if (method == "hideToTray") {
          HideWindowToTray();
          result->Success();
          return;
        }
        if (method == "quitApp") {
          allow_quit_ = true;
          result->Success();
          HWND hwnd = GetHandle();
          if (hwnd != nullptr) {
            ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
          }
          return;
        }
        if (method == "isStartedMinimized") {
          result->Success(flutter::EncodableValue(start_minimized_));
          return;
        }
        if (method == "isTaskbarLightTheme") {
          last_taskbar_light_ = ReadTaskbarLightThemeFromRegistry();
          result->Success(flutter::EncodableValue(last_taskbar_light_));
          return;
        }
        if (method == "getLaunchOnStartup") {
          result->Success(flutter::EncodableValue(GetLaunchOnStartup()));
          return;
        }
        if (method == "setLaunchOnStartup") {
          bool enabled = false;
          if (call.arguments() != nullptr) {
            if (const auto* map =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              const auto it = map->find(flutter::EncodableValue("enabled"));
              if (it != map->end()) {
                if (const auto* val = std::get_if<bool>(&it->second)) {
                  enabled = *val;
                }
              }
            }
          }
          const bool ok = SetLaunchOnStartup(enabled);
          result->Success(flutter::EncodableValue(ok));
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

void FlutterWindow::RestoreAndFocusWindow() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  if (is_floating_card_) {
    ApplyWindowMode(false);
  }
  ::ShowWindow(hwnd, SW_SHOW);
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  ::SetForegroundWindow(hwnd);
  ::SetActiveWindow(hwnd);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

void FlutterWindow::HideWindowToTray() {
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::ShowWindow(hwnd, SW_HIDE);
  }
}

void FlutterWindow::NotifyTaskbarThemeIfChanged(bool force_emit) {
  const bool light = ReadTaskbarLightThemeFromRegistry();
  if (!force_emit && light == last_taskbar_light_) {
    return;
  }
  last_taskbar_light_ = light;
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "onTaskbarThemeChanged",
        std::make_unique<flutter::EncodableValue>(light));
  }
}

bool FlutterWindow::GetLaunchOnStartup() const {
  DWORD size = 0;
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kRunSubKey, kStartupValueName, RRF_RT_REG_SZ, nullptr,
      nullptr, &size);
  return status == ERROR_SUCCESS && size > sizeof(wchar_t);
}

bool FlutterWindow::SetLaunchOnStartup(bool enabled) const {
  HKEY key = nullptr;
  const LSTATUS open_res = ::RegOpenKeyExW(HKEY_CURRENT_USER, kRunSubKey, 0,
                                           KEY_SET_VALUE, &key);
  if (open_res != ERROR_SUCCESS) {
    return false;
  }

  LSTATUS op_res = ERROR_SUCCESS;
  if (enabled) {
    wchar_t exe_path[MAX_PATH] = {};
    const DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
    if (len == 0) {
      ::RegCloseKey(key);
      return false;
    }
    const std::wstring cmd =
        L"\"" + std::wstring(exe_path, len) + L"\" --minimized";
    const DWORD bytes =
        static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t));
    op_res = ::RegSetValueExW(key, kStartupValueName, 0, REG_SZ,
                              reinterpret_cast<const BYTE*>(cmd.c_str()),
                              bytes);
  } else {
    op_res = ::RegDeleteValueW(key, kStartupValueName);
    if (op_res == ERROR_FILE_NOT_FOUND) {
      op_res = ERROR_SUCCESS;
    }
  }

  ::RegCloseKey(key);
  return op_res == ERROR_SUCCESS;
}

void FlutterWindow::OnDestroy() {
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::RemovePropW(hwnd, kMainWindowProp);
  }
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
  if (restore_message_id_ != 0 && message == restore_message_id_) {
    RestoreAndFocusWindow();
    return 0;
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_CLOSE:
      if (!allow_quit_) {
        HideWindowToTray();
        return 0;
      }
      break;

    case WM_ENDSESSION:
      if (wparam == TRUE) {
        allow_quit_ = true;
      }
      break;

    case WM_SETTINGCHANGE:
      if (lparam == 0 ||
          (reinterpret_cast<ULONG_PTR>(reinterpret_cast<const void*>(lparam)) >
               0xFFFF &&
           ::wcscmp(reinterpret_cast<const wchar_t*>(lparam),
                    L"ImmersiveColorSet") == 0)) {
        NotifyTaskbarThemeIfChanged(false);
      }
      break;

    case WM_THEMECHANGED:
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      NotifyTaskbarThemeIfChanged(false);
      break;

    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
