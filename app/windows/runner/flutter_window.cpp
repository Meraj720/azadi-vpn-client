#include "flutter_window.h"

#include <dwmapi.h>
#include <endpointvolume.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <mmdeviceapi.h>
#include <shellapi.h>
#include <windowsx.h>
#include <wininet.h>

#include <cmath>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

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

int PhysicalBorderForDpi(DWORD style, DWORD ex_style, UINT dpi) {
  RECT r{0, 0, 0, 0};
  ::AdjustWindowRectExForDpi(&r, style, FALSE, ex_style, dpi);
  return -r.left;
}

constexpr const wchar_t kPersonalizeSubKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kRunSubKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr const wchar_t kStartupValueName[] = L"AzadiVPN";
constexpr const wchar_t kMainWindowProp[] = L"AzadiVpnMainWindow";
constexpr UINT_PTR kSplashWarmupSafetyTimerId = 4102;
constexpr UINT_PTR kTrayTrimTimerId = 4103;
// Undocumented Win32 messages sent by user32/uxtheme to paint legacy GDI
// caption bars & frames on custom-chrome WS_OVERLAPPEDWINDOW windows.
constexpr UINT kWmNcuahDrawCaption = 0x00AE;
constexpr UINT kWmNcuahDrawFrame = 0x00AF;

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
  static ULONGLONG last_checked_tick = 0;
  static bool last_allowed = true;
  const ULONGLONG now = ::GetTickCount64();
  if (last_checked_tick != 0 && (now - last_checked_tick) < 250ULL) {
    return last_allowed;
  }
  last_allowed = !IsSystemAudioMuted() && !IsFocusAssistOrQuietActive();
  last_checked_tick = now;
  return last_allowed;
}

void EnsureWindowIconApplied(HWND hwnd) {
  if (hwnd == nullptr) return;
  HINSTANCE instance = ::GetModuleHandleW(nullptr);
  HICON big_icon = static_cast<HICON>(::LoadImageW(
      instance, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXICON), ::GetSystemMetrics(SM_CYICON),
      LR_DEFAULTCOLOR | LR_SHARED));
  if (big_icon == nullptr) {
    big_icon = ::LoadIconW(instance, MAKEINTRESOURCEW(IDI_APP_ICON));
  }
  HICON small_icon = static_cast<HICON>(::LoadImageW(
      instance, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_DEFAULTCOLOR | LR_SHARED));
  if (small_icon == nullptr) {
    small_icon = big_icon;
  }
  if (big_icon != nullptr) {
    ::SetClassLongPtrW(hwnd, GCLP_HICON,
                       reinterpret_cast<LONG_PTR>(big_icon));
    ::SendMessageW(hwnd, WM_SETICON, ICON_BIG,
                   reinterpret_cast<LPARAM>(big_icon));
  }
  if (small_icon != nullptr) {
    ::SetClassLongPtrW(hwnd, GCLP_HICONSM,
                       reinterpret_cast<LONG_PTR>(small_icon));
    ::SendMessageW(hwnd, WM_SETICON, ICON_SMALL,
                   reinterpret_cast<LPARAM>(small_icon));
  }
}

void EmergencyClearAzadiSystemProxyIfActive() {
  constexpr const wchar_t kInternetSettingsKey[] =
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
  HKEY key = nullptr;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, kInternetSettingsKey, 0,
                      KEY_QUERY_VALUE | KEY_SET_VALUE, &key) != ERROR_SUCCESS ||
      key == nullptr) {
    return;
  }

  DWORD enabled = 0;
  DWORD enabled_size = sizeof(enabled);
  const LSTATUS en_status = ::RegQueryValueExW(
      key, L"ProxyEnable", nullptr, nullptr,
      reinterpret_cast<LPBYTE>(&enabled), &enabled_size);

  wchar_t server_buf[512] = {};
  DWORD server_size = sizeof(server_buf);
  const LSTATUS srv_status = ::RegQueryValueExW(
      key, L"ProxyServer", nullptr, nullptr,
      reinterpret_cast<LPBYTE>(server_buf), &server_size);

  const std::wstring server_str =
      (srv_status == ERROR_SUCCESS) ? std::wstring(server_buf) : L"";
  const bool matches_azadi =
      en_status == ERROR_SUCCESS && enabled != 0 &&
      (server_str.find(L"127.0.0.1:10808") != std::wstring::npos ||
       server_str.find(L"127.0.0.1:10809") != std::wstring::npos);

  if (matches_azadi) {
    DWORD zero = 0;
    ::RegSetValueExW(key, L"ProxyEnable", 0, REG_DWORD,
                     reinterpret_cast<const BYTE*>(&zero), sizeof(zero));
    ::RegDeleteValueW(key, L"ProxyServer");
    ::InternetSetOptionW(nullptr, INTERNET_OPTION_SETTINGS_CHANGED, nullptr, 0);
    ::InternetSetOptionW(nullptr, INTERNET_OPTION_REFRESH, nullptr, 0);
  }
  ::RegCloseKey(key);
}

void EmergencyStopAzadiServicePipe() {
  constexpr const wchar_t kPipeName[] = L"\\\\.\\pipe\\AzadiVpnService";
  if (!::WaitNamedPipeW(kPipeName, 400)) {
    return;
  }
  HANDLE pipe = ::CreateFileW(kPipeName, GENERIC_READ | GENERIC_WRITE, 0,
                              nullptr, OPEN_EXISTING, 0, nullptr);
  if (pipe == INVALID_HANDLE_VALUE) {
    return;
  }
  static constexpr char kStopCmd[] =
      "{\"op\":\"stop\",\"preserveKillSwitch\":false}\n";
  DWORD written = 0;
  ::WriteFile(pipe, kStopCmd, static_cast<DWORD>(sizeof(kStopCmd) - 1),
              &written, nullptr);
  ::FlushFileBuffers(pipe);
  ::CloseHandle(pipe);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized, UINT restore_message_id)
    : project_(project),
      start_minimized_(start_minimized),
      restore_message_id_(restore_message_id),
      last_notified_visible_(!start_minimized) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::SetPropW(hwnd, kMainWindowProp, reinterpret_cast<HANDLE>(1));
    EnsureWindowIconApplied(hwnd);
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
  ApplyWindowMode(AzadiWindowMode::kMainWindow);
  if (start_minimized_) {
    NotifyWindowVisibilityChanged(false, true);
  }
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (!start_minimized_) {
      this->BeginHiddenGpuWarmup();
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
        if (method == "ensureWindowVisibleForSplash") {
          HWND hwnd = GetHandle();
          if (hwnd != nullptr && !start_minimized_) {
            if (::IsWindowVisible(hwnd) == FALSE && !hidden_warmup_active_) {
              this->BeginHiddenGpuWarmup();
            }
            if (flutter_controller_) {
              flutter_controller_->ForceRedraw();
            }
          }
          const bool visible = hwnd != nullptr && ::IsWindowVisible(hwnd) == TRUE;
          result->Success(flutter::EncodableValue(visible));
          return;
        }
        if (method == "revealSplashWindow") {
          if (!start_minimized_) {
            RevealSplashWindow();
          }
          result->Success(flutter::EncodableValue(window_shown_));
          return;
        }
        if (method == "setSplashFloatingCard") {
          ApplyWindowMode(AzadiWindowMode::kSplashCard);
          result->Success();
          return;
        }
        if (method == "setMainWindow") {
          ApplyWindowMode(AzadiWindowMode::kMainWindow);
          result->Success();
          return;
        }
        if (method == "enterTrayPopover") {
          ::KillTimer(GetHandle(), kTrayTrimTimerId);
          ClearWarmupLayeredState();
          window_shown_ = true;
          ApplyWindowMode(AzadiWindowMode::kTrayPopover);
          HWND hwnd = GetHandle();
          if (hwnd != nullptr) {
            last_popover_shown_tick_ = ::GetTickCount64();
            ::ShowWindow(hwnd, SW_SHOW);
            ::SetForegroundWindow(hwnd);
            ::SetActiveWindow(hwnd);
            NotifyWindowVisibilityChanged(true);
          }
          result->Success();
          return;
        }
        if (method == "toggleTrayPopover") {
          HWND hwnd = GetHandle();
          const ULONGLONG now = ::GetTickCount64();
          if (hwnd != nullptr && ::IsWindowVisible(hwnd) == TRUE &&
              window_mode_ == AzadiWindowMode::kTrayPopover) {
            HideWindowToTray();
          } else if (window_mode_ == AzadiWindowMode::kTrayPopover &&
                     (now - last_popover_hidden_tick_) < 250) {
            // Popover was just dismissed by focus loss from clicking the tray icon;
            // keep it closed instead of bouncing back open immediately.
          } else {
            ::KillTimer(hwnd, kTrayTrimTimerId);
            ClearWarmupLayeredState();
            window_shown_ = true;
            ApplyWindowMode(AzadiWindowMode::kTrayPopover);
            if (hwnd != nullptr) {
              last_popover_shown_tick_ = ::GetTickCount64();
              ::ShowWindow(hwnd, SW_SHOW);
              ::SetForegroundWindow(hwnd);
              ::SetActiveWindow(hwnd);
              NotifyWindowVisibilityChanged(true);
            }
          }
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
        if (method == "startDragging") {
          HWND hwnd = GetHandle();
          if (hwnd != nullptr && window_mode_ == AzadiWindowMode::kMainWindow) {
            ::ReleaseCapture();
            ::SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          }
          result->Success();
          return;
        }
        if (method == "minimizeWindow") {
          HWND hwnd = GetHandle();
          if (hwnd != nullptr) {
            ::ShowWindow(hwnd, SW_MINIMIZE);
          }
          result->Success();
          return;
        }
        if (method == "toggleMaximizeWindow") {
          HWND hwnd = GetHandle();
          bool is_max = false;
          if (hwnd != nullptr && window_mode_ == AzadiWindowMode::kMainWindow) {
            ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
            is_max = ::IsZoomed(hwnd) == TRUE;
          }
          result->Success(flutter::EncodableValue(is_max));
          return;
        }
        if (method == "isWindowMaximized") {
          HWND hwnd = GetHandle();
          const bool is_max = hwnd != nullptr && ::IsZoomed(hwnd) == TRUE;
          result->Success(flutter::EncodableValue(is_max));
          return;
        }
        if (method == "isWindowVisible") {
          HWND hwnd = GetHandle();
          const bool is_vis = hwnd != nullptr &&
                              (hidden_warmup_active_ ||
                               (::IsWindowVisible(hwnd) == TRUE &&
                                ::IsIconic(hwnd) == FALSE));
          result->Success(flutter::EncodableValue(is_vis));
          return;
        }
        if (method == "quitApp") {
          allow_quit_ = true;
          HideWindowToTray();
          result->Success();
          HWND hwnd = GetHandle();
          if (hwnd != nullptr) {
            ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
          }
          return;
        }
        if (method == "notifyShutdownCleanupComplete") {
          shutdown_cleanup_completed_ = true;
          result->Success();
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
          bool silent_in_tray = true;
          if (call.arguments() != nullptr) {
            if (const auto* map =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              const auto it = map->find(flutter::EncodableValue("enabled"));
              if (it != map->end()) {
                if (const auto* val = std::get_if<bool>(&it->second)) {
                  enabled = *val;
                }
              }
              const auto silent_it =
                  map->find(flutter::EncodableValue("silentInTray"));
              if (silent_it != map->end()) {
                if (const auto* val = std::get_if<bool>(&silent_it->second)) {
                  silent_in_tray = *val;
                }
              }
            }
          }
          const bool ok = SetLaunchOnStartup(enabled, silent_in_tray);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::ApplyWindowMode(AzadiWindowMode mode) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  const AzadiWindowMode prev_mode = window_mode_;
  window_mode_ = mode;
  const bool was_visible = ::IsWindowVisible(hwnd) == TRUE;
  const bool mask_floating_to_main =
      was_visible && prev_mode == AzadiWindowMode::kSplashCard &&
      mode == AzadiWindowMode::kMainWindow && flutter_controller_;

  if (mask_floating_to_main) {
    // Hide invisibly with WS_EX_LAYERED (alpha=0) while resizing 460x312 ->
    // 1140x740 so DWM never exposes an unrendered L-shaped border artifact.
    hidden_warmup_active_ = true;
    const LONG_PTR ex_style = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
    ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style | WS_EX_LAYERED);
    ::SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
    ::SetTimer(hwnd, kSplashWarmupSafetyTimerId, 1800, nullptr);
  }

  HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (!::GetMonitorInfo(monitor, &mi)) {
    ::SystemParametersInfo(SPI_GETWORKAREA, 0, &mi.rcWork, 0);
  }

  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const double scale = dpi / 96.0;

  const bool is_popup = (mode != AzadiWindowMode::kMainWindow);
  const DWORD base_style =
      is_popup ? (WS_POPUP | WS_CLIPCHILDREN)
               : (WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN);
  const DWORD style = was_visible ? (base_style | WS_VISIBLE) : base_style;
  if (is_popup && ::IsZoomed(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  ::SetWindowLongPtr(hwnd, GWL_STYLE, static_cast<LONG_PTR>(style));

  if (mode == AzadiWindowMode::kMainWindow) {
    const MARGINS margins = {0, 0, 0, 1};
    ::DwmExtendFrameIntoClientArea(hwnd, &margins);
  } else {
    const MARGINS margins = {0, 0, 0, 0};
    ::DwmExtendFrameIntoClientArea(hwnd, &margins);
  }

  int logical_w = 1140;
  int logical_h = 740;
  if (mode == AzadiWindowMode::kSplashCard) {
    logical_w = 460;
    logical_h = 312;
  } else if (mode == AzadiWindowMode::kTrayPopover) {
    logical_w = 372;
    logical_h = 480;
  }

  const int target_w = static_cast<int>(std::lround(logical_w * scale));
  const int target_h = static_cast<int>(std::lround(logical_h * scale));

  const int work_w = mi.rcWork.right - mi.rcWork.left;
  const int work_h = mi.rcWork.bottom - mi.rcWork.top;
  int x = mi.rcWork.left + (work_w - target_w) / 2;
  int y = mi.rcWork.top + (work_h - target_h) / 2;
  if (mode == AzadiWindowMode::kTrayPopover) {
    const int margin = static_cast<int>(std::lround(12 * scale));
    x = mi.rcWork.right - target_w - margin;
    y = mi.rcWork.bottom - target_h - margin;
    if (x < mi.rcWork.left) x = mi.rcWork.left;
    if (y < mi.rcWork.top) y = mi.rcWork.top;
  }

  ::SetWindowPos(hwnd, is_popup ? HWND_TOPMOST : HWND_NOTOPMOST, x, y,
                 target_w, target_h, SWP_FRAMECHANGED | SWP_NOACTIVATE);
  EnsureWindowIconApplied(hwnd);
  UpdateWindowRegion();
  if (flutter_controller_) {
    if (mask_floating_to_main) {
      flutter_controller_->engine()->SetNextFrameCallback([this]() {
        this->RevealSplashWindow();
      });
    }
    flutter_controller_->ForceRedraw();
  }
  NotifyWindowModeChanged();
  NotifyWindowMaximizedChanged();
}

bool FlutterWindow::IsWindows11OrLater() const {
  using RtlGetNtVersionNumbersFn = void(WINAPI*)(DWORD*, DWORD*, DWORD*);
  static const bool is_win11 = []() {
    HMODULE ntdll = ::GetModuleHandleW(L"ntdll.dll");
    if (!ntdll) return false;
    auto fn = reinterpret_cast<RtlGetNtVersionNumbersFn>(
        ::GetProcAddress(ntdll, "RtlGetNtVersionNumbers"));
    if (!fn) return false;
    DWORD major = 0, minor = 0, build = 0;
    fn(&major, &minor, &build);
    build &= 0x0FFFFFFF;
    return major > 10 || (major == 10 && build >= 22000);
  }();
  return is_win11;
}

void FlutterWindow::UpdateWindowRegion() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;

  if (IsWindows11OrLater() && window_mode_ != AzadiWindowMode::kTrayPopover) {
    const LONG corner_pref = DWMWCP_ROUND;
    ::DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner_pref,
                            sizeof(corner_pref));
    ::SetWindowRgn(hwnd, nullptr, TRUE);
    return;
  }

  // Windows 10 (or Windows 11 Tray Popover): edge-to-edge when maximized,
  // rounded GDI region otherwise. kTrayPopover uses a 14px radius (2 * r + 1)
  // so Flutter's 15.5px inset 1.5px stroke clears the GDI 45-degree clip.
  if (::IsZoomed(hwnd)) {
    ::SetWindowRgn(hwnd, nullptr, TRUE);
    return;
  }

  RECT win_rect{};
  if (!::GetWindowRect(hwnd, &win_rect)) return;
  const int width = win_rect.right - win_rect.left;
  const int height = win_rect.bottom - win_rect.top;
  if (width <= 0 || height <= 0) return;

  HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const double scale = dpi / 96.0;
  const int diameter =
      (window_mode_ == AzadiWindowMode::kTrayPopover)
          ? (static_cast<int>(std::lround(14.0 * scale)) * 2 + 1)
          : static_cast<int>(std::lround(30.0 * scale));
  HRGN region = ::CreateRoundRectRgn(0, 0, width + 1, height + 1,
                                     diameter, diameter);
  if (region != nullptr) {
    if (::SetWindowRgn(hwnd, region, TRUE) == 0) {
      ::DeleteObject(region);
    }
  }
}

void FlutterWindow::BeginHiddenGpuWarmup() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || window_shown_ || hidden_warmup_active_) {
    return;
  }

  // Show invisibly via WS_EX_LAYERED + LWA_ALPHA=0 so ANGLE/Skia/DWM actively
  // compile shaders, upload fonts, and rasterize RepaintBoundary textures at
  // full GPU speed before any frame is visible to the user.
  hidden_warmup_active_ = true;
  const LONG_PTR ex_style = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style | WS_EX_LAYERED);
  ::SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
  ::ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  ::SetTimer(hwnd, kSplashWarmupSafetyTimerId, 1800, nullptr);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

void FlutterWindow::ClearWarmupLayeredState() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  ::KillTimer(hwnd, kSplashWarmupSafetyTimerId);
  hidden_warmup_active_ = false;
  const LONG_PTR ex_style = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  if ((ex_style & WS_EX_LAYERED) != 0) {
    ::SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
    ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style & ~WS_EX_LAYERED);
    ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
  }
}

void FlutterWindow::RevealSplashWindow() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  ::KillTimer(hwnd, kTrayTrimTimerId);
  ClearWarmupLayeredState();
  window_shown_ = true;

  if (::IsWindowVisible(hwnd) == FALSE) {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  NotifyWindowVisibilityChanged(true);
  UpdateWindowRegion();
  ::SetForegroundWindow(hwnd);
  ::SetActiveWindow(hwnd);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

void FlutterWindow::RestoreAndFocusWindow() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  ::KillTimer(hwnd, kTrayTrimTimerId);
  if (hidden_warmup_active_) {
    RevealSplashWindow();
  }
  if (window_mode_ != AzadiWindowMode::kMainWindow) {
    ApplyWindowMode(AzadiWindowMode::kMainWindow);
  }
  EnsureWindowIconApplied(hwnd);
  ::ShowWindow(hwnd, SW_SHOW);
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  NotifyWindowVisibilityChanged(true);
  ::SetForegroundWindow(hwnd);
  ::SetActiveWindow(hwnd);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

void FlutterWindow::NotifyWindowModeChanged() {
  if (!window_channel_) return;
  const char* name = "main";
  if (window_mode_ == AzadiWindowMode::kSplashCard) {
    name = "splash_card";
  } else if (window_mode_ == AzadiWindowMode::kTrayPopover) {
    name = "tray_popover";
  }
  window_channel_->InvokeMethod(
      "onWindowModeChanged",
      std::make_unique<flutter::EncodableValue>(std::string(name)));
}

void FlutterWindow::NotifyWindowMaximizedChanged() {
  if (!window_channel_) return;
  HWND hwnd = GetHandle();
  const bool maximized = hwnd != nullptr && ::IsZoomed(hwnd) == TRUE;
  window_channel_->InvokeMethod(
      "onWindowMaximizedChanged",
      std::make_unique<flutter::EncodableValue>(maximized));
}

void FlutterWindow::NotifyWindowVisibilityChanged(bool visible,
                                                  bool force_emit) {
  if (!force_emit && visible == last_notified_visible_) {
    return;
  }
  last_notified_visible_ = visible;
  if (!window_channel_) return;
  window_channel_->InvokeMethod(
      "onWindowVisibilityChanged",
      std::make_unique<flutter::EncodableValue>(visible));
}

void FlutterWindow::BeginSystemShutdownCleanup() {
  if (shutdown_cleanup_requested_) return;
  shutdown_cleanup_requested_ = true;
  shutdown_cleanup_completed_ = false;
  if (window_channel_) {
    window_channel_->InvokeMethod("onSystemShutdown", nullptr);
  } else {
    shutdown_cleanup_completed_ = true;
  }
}

void FlutterWindow::WaitAndFallbackSystemShutdownCleanup() {
  const ULONGLONG deadline = ::GetTickCount64() + 2500ULL;
  while (!shutdown_cleanup_completed_ && ::GetTickCount64() < deadline) {
    MSG msg{};
    bool pumped = false;
    while (::PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      pumped = true;
      if (msg.message == WM_QUIT) {
        ::PostQuitMessage(static_cast<int>(msg.wParam));
        break;
      }
      ::TranslateMessage(&msg);
      ::DispatchMessageW(&msg);
    }
    if (!shutdown_cleanup_completed_ && !pumped) {
      ::Sleep(20);
    }
  }
  if (!shutdown_cleanup_completed_) {
    EmergencyStopAzadiServicePipe();
    EmergencyClearAzadiSystemProxyIfActive();
  }
}

void FlutterWindow::HideWindowToTray() {
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ClearWarmupLayeredState();
    if (window_mode_ == AzadiWindowMode::kTrayPopover) {
      last_popover_hidden_tick_ = ::GetTickCount64();
    }
    ::ShowWindow(hwnd, SW_HIDE);
    NotifyWindowVisibilityChanged(false);
    // Trim immediately and again once Dart finishes clearing imageCache and
    // pausing TickerMode so pages faulted during hide are also released.
    ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                               static_cast<SIZE_T>(-1));
    ::SetTimer(hwnd, kTrayTrimTimerId, 600, nullptr);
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

bool FlutterWindow::SetLaunchOnStartup(bool enabled, bool silent_in_tray) const {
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
    const std::wstring cmd = silent_in_tray
        ? (L"\"" + std::wstring(exe_path, len) + L"\" --minimized")
        : (L"\"" + std::wstring(exe_path, len) + L"\"");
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
    ::KillTimer(hwnd, kSplashWarmupSafetyTimerId);
    ::KillTimer(hwnd, kTrayTrimTimerId);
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

  if (message == WM_ACTIVATE &&
      LOWORD(wparam) == WA_INACTIVE &&
      window_mode_ == AzadiWindowMode::kTrayPopover &&
      ::IsWindowVisible(hwnd) == TRUE) {
    const ULONGLONG now = ::GetTickCount64();
    if (now - last_popover_shown_tick_ >= 150) {
      HideWindowToTray();
      return 0;
    }
  }

  if (message == WM_TIMER) {
    if (wparam == kSplashWarmupSafetyTimerId) {
      RevealSplashWindow();
      return 0;
    }
    if (wparam == kTrayTrimTimerId) {
      ::KillTimer(hwnd, kTrayTrimTimerId);
      if (::IsWindowVisible(hwnd) == FALSE) {
        ::SetProcessWorkingSetSize(::GetCurrentProcess(),
                                   static_cast<SIZE_T>(-1),
                                   static_cast<SIZE_T>(-1));
      }
      return 0;
    }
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
    case WM_NCACTIVATE:
      // Prevent DefWindowProc from drawing a classic white/Aero Windows title
      // bar or border during Alt+Tab, focus changes, or close on custom frames.
      if (::IsIconic(hwnd) == TRUE) {
        break;
      }
      return TRUE;

    case WM_NCPAINT:
    case kWmNcuahDrawCaption:
    case kWmNcuahDrawFrame:
      return 0;

    case WM_SETICON:
    case WM_SETTEXT: {
      // DefWindowProc paints a legacy GDI title bar directly onto the window DC
      // when handling WM_SETICON / WM_SETTEXT on a visible WS_CAPTION window
      // (most visible when closing/hiding a maximized window). Temporarily clear
      // WS_VISIBLE without SWP_FRAMECHANGED so metadata updates silently.
      const LONG_PTR style = ::GetWindowLongPtrW(hwnd, GWL_STYLE);
      const bool was_visible = (style & WS_VISIBLE) != 0;
      if (was_visible) {
        ::SetWindowLongPtrW(hwnd, GWL_STYLE, style & ~WS_VISIBLE);
      }
      const LRESULT res = ::DefWindowProcW(hwnd, message, wparam, lparam);
      if (was_visible) {
        ::SetWindowLongPtrW(hwnd, GWL_STYLE, style);
      }
      return res;
    }

    case WM_NCCALCSIZE:
      if (wparam == TRUE && window_mode_ == AzadiWindowMode::kMainWindow) {
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        if (::IsZoomed(hwnd)) {
          HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
          const DWORD style =
              static_cast<DWORD>(::GetWindowLongPtr(hwnd, GWL_STYLE));
          const DWORD ex_style =
              static_cast<DWORD>(::GetWindowLongPtr(hwnd, GWL_EXSTYLE));
          const int border = PhysicalBorderForDpi(style, ex_style, dpi);
          params->rgrc[0].left += border;
          params->rgrc[0].top += border;
          params->rgrc[0].right -= border;
          params->rgrc[0].bottom -= border;
        }
        return 0;
      }
      break;

    case WM_NCHITTEST:
      if (window_mode_ == AzadiWindowMode::kMainWindow && !::IsZoomed(hwnd)) {
        RECT win_rect{};
        if (::GetWindowRect(hwnd, &win_rect)) {
          HMONITOR monitor =
              ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
          const int border =
              static_cast<int>(std::lround(7 * (dpi / 96.0)));
          const int x = GET_X_LPARAM(lparam);
          const int y = GET_Y_LPARAM(lparam);
          const bool left = x >= win_rect.left && x < win_rect.left + border;
          const bool right =
              x <= win_rect.right && x >= win_rect.right - border;
          const bool top = y >= win_rect.top && y < win_rect.top + border;
          const bool bottom =
              y <= win_rect.bottom && y >= win_rect.bottom - border;
          if (top && left) return HTTOPLEFT;
          if (top && right) return HTTOPRIGHT;
          if (bottom && left) return HTBOTTOMLEFT;
          if (bottom && right) return HTBOTTOMRIGHT;
          if (left) return HTLEFT;
          if (right) return HTRIGHT;
          if (top) return HTTOP;
          if (bottom) return HTBOTTOM;
        }
      }
      break;

    case WM_GETMINMAXINFO:
      if (window_mode_ == AzadiWindowMode::kMainWindow) {
        auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
        HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        MONITORINFO mi{};
        mi.cbSize = sizeof(mi);
        if (::GetMonitorInfo(monitor, &mi)) {
          const int work_w = mi.rcWork.right - mi.rcWork.left;
          const int work_h = mi.rcWork.bottom - mi.rcWork.top;
          mmi->ptMaxPosition.x = mi.rcWork.left - mi.rcMonitor.left;
          mmi->ptMaxPosition.y = mi.rcWork.top - mi.rcMonitor.top;
          mmi->ptMaxSize.x = work_w;
          mmi->ptMaxSize.y = work_h;
        }
        const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
        const double scale = dpi / 96.0;
        mmi->ptMinTrackSize.x = static_cast<LONG>(std::lround(960 * scale));
        mmi->ptMinTrackSize.y = static_cast<LONG>(std::lround(640 * scale));
        return 0;
      }
      break;

    case WM_SHOWWINDOW:
      if (lparam == 0) {
        if (wparam == FALSE) {
          NotifyWindowVisibilityChanged(false);
        } else if (!hidden_warmup_active_) {
          NotifyWindowVisibilityChanged(true);
        }
      }
      break;

    case WM_SIZE:
      UpdateWindowRegion();
      if (wparam == SIZE_MINIMIZED) {
        NotifyWindowVisibilityChanged(false);
      } else if ((wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) &&
                 ::IsWindowVisible(hwnd) == TRUE && !hidden_warmup_active_) {
        NotifyWindowVisibilityChanged(true);
      }
      if (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED) {
        NotifyWindowMaximizedChanged();
      }
      break;

    case WM_DPICHANGED: {
      LRESULT res = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      EnsureWindowIconApplied(hwnd);
      UpdateWindowRegion();
      return res;
    }

    case WM_ERASEBKGND: {
      HDC hdc = reinterpret_cast<HDC>(wparam);
      if (hdc != nullptr) {
        RECT client_rect{};
        ::GetClientRect(hwnd, &client_rect);
        HBRUSH bg_brush = ::CreateSolidBrush(RGB(9, 14, 28));
        if (bg_brush != nullptr) {
          ::FillRect(hdc, &client_rect, bg_brush);
          ::DeleteObject(bg_brush);
          return 1;
        }
      }
      break;
    }

    case WM_CLOSE:
      if (!allow_quit_) {
        HideWindowToTray();
        return 0;
      }
      break;

    case WM_QUERYENDSESSION:
      ::ShutdownBlockReasonCreate(
          hwnd, L"Disconnecting Azadi VPN and restoring network settings...");
      BeginSystemShutdownCleanup();
      return TRUE;

    case WM_ENDSESSION:
      if (wparam == TRUE) {
        allow_quit_ = true;
        BeginSystemShutdownCleanup();
        WaitAndFallbackSystemShutdownCleanup();
        ::ShutdownBlockReasonDestroy(hwnd);
        return 0;
      }
      // User cancelled Windows shutdown; re-arm cleanup state cleanly.
      shutdown_cleanup_requested_ = false;
      shutdown_cleanup_completed_ = false;
      ::ShutdownBlockReasonDestroy(hwnd);
      return 0;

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
