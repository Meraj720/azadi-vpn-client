#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// Hosts the Azadi VPN Flutter view, splash sizing, tray hide/restore behavior,
// taskbar theme change events, startup registry toggle, and audio cues.
class FlutterWindow : public Win32Window {
 public:
  FlutterWindow(const flutter::DartProject& project, bool start_minimized,
                UINT restore_message_id);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupAudioChannel();
  void SetupWindowChannel();
  enum class AzadiWindowMode { kMainWindow, kSplashCard, kTrayPopover };
  bool IsWindows11OrLater() const;
  void UpdateWindowRegion();
  void ApplyWindowMode(AzadiWindowMode mode);
  void BeginHiddenGpuWarmup();
  void ClearWarmupLayeredState();
  void RevealSplashWindow();
  void RestoreAndFocusWindow();
  void HideWindowToTray();
  void NotifyTaskbarThemeIfChanged(bool force_emit);
  void NotifyWindowModeChanged();
  void NotifyWindowMaximizedChanged();
  void NotifyWindowVisibilityChanged(bool visible, bool force_emit = false);
  void BeginSystemShutdownCleanup();
  void WaitAndFallbackSystemShutdownCleanup();
  bool GetLaunchOnStartup() const;
  bool SetLaunchOnStartup(bool enabled, bool silent_in_tray = true) const;

  flutter::DartProject project_;
  bool start_minimized_ = false;
  UINT restore_message_id_ = 0;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> audio_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  AzadiWindowMode window_mode_ = AzadiWindowMode::kMainWindow;
  bool allow_quit_ = false;
  bool shutdown_cleanup_requested_ = false;
  bool shutdown_cleanup_completed_ = false;
  bool window_shown_ = false;
  bool hidden_warmup_active_ = false;
  bool last_notified_visible_ = true;
  bool last_taskbar_light_ = false;
  ULONGLONG last_popover_shown_tick_ = 0;
  ULONGLONG last_popover_hidden_tick_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
