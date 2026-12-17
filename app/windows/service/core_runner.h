#ifndef SERVICE_CORE_RUNNER_H_
#define SERVICE_CORE_RUNNER_H_

#include <windows.h>

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "mini_json.h"

namespace azadi::service {

struct StderrRingBuffer;

struct SplitTunnelingConfig {
  bool enabled = false;
  bool only_mode = false;
  bool exclude_lan = true;
  std::vector<std::string> apps;
  std::vector<std::string> domains;
  std::vector<std::string> ips;
};

struct ServiceStatusSnapshot {
  std::string status = "idle";
  std::string engine_key;
  std::string error_code;
  std::string tun_stack;
  bool reconnecting = false;
  bool service_mode = false;
  bool kill_switch_active = false;
  bool has_quick_reconnect_cache = false;
  int64_t uptime_seconds = 0;
  int socks_port = 0;
  int clash_api_port = 0;
  std::string service_exe_path;
  int64_t service_file_size = 0;
  int64_t service_mtime_ms = 0;
  std::string last_diagnostic;
};

class CoreRunner {
 public:
  CoreRunner(bool running_as_scm_service);
  ~CoreRunner();

  CoreRunner(const CoreRunner&) = delete;
  CoreRunner& operator=(const CoreRunner&) = delete;

  bool Initialize();
  std::string HandleCommandJson(const std::string& request_json);
  void OnPowerResume();
  void RequestShutdown();
  void StopAll();

 private:
  bool StartUpstreamCoreLocked(const JsonValue& req, std::string* err_code,
                               std::string* err_msg,
                               std::vector<HANDLE>* detached_watchdogs);
  bool ActivateTunLocked(const JsonValue& req, std::string* err_code,
                         std::string* err_msg,
                         std::unique_lock<std::mutex>* lock,
                         std::vector<HANDLE>* detached_watchdogs);
  HANDLE StopProcessesLocked();
  HANDLE TeardownProcessesLocked(bool stop_watchdog_thread);
  bool EngageKillSwitchLocked(bool permit_tun_interface);
  void DisengageKillSwitchLocked();
  void CleanupStaleWfpSubLayerLocked();
  void CleanupOrphanedCoresLocked(DWORD exclude_pid_1 = 0,
                                  DWORD exclude_pid_2 = 0) const;
  void StartWatchdogLocked(std::unique_lock<std::mutex>* lock,
                           std::vector<HANDLE>* detached_watchdogs);
  HANDLE DetachWatchdogLocked();
  static void JoinAndCloseWatchdogThread(HANDLE thread);
  static void JoinAndCloseWatchdogHandles(std::vector<HANDLE>* handles);
  void WatchdogLoop();

  std::wstring BuildSingBoxConfigJson(const std::string& engine_key,
                                      int socks_port, int mtu,
                                      bool smart_route_enabled,
                                      bool allow_ipv6, bool debug_logging,
                                      const std::string& tun_stack,
                                      const std::string& dns_server,
                                      int clash_api_port,
                                      bool capture_ipv6_in_tun,
                                      const std::string& custom_rules_dir,
                                      const JsonValue* emergency_outbound,
                                      const SplitTunnelingConfig& split_cfg) const;
  bool ValidateCoreBinariesExist(std::string* missing_name) const;
  bool HasQuickReconnectCacheLocked() const;
  int InvalidateQuickReconnectCacheLocked() const;
  std::wstring ResolveRulesDir(const std::string& custom_rules_dir = "") const;
  int ResolveAvailableLoopbackPort(int preferred_port, int exclude_port = 0) const;
  bool WaitForLoopbackTcpReady(int port, int timeout_ms, HANDLE proc) const;
  bool WaitForClashApiReady(int clash_port, int timeout_ms, HANDLE proc) const;
  void TerminateManagedJobProcess(HANDLE* proc, DWORD* pid, HANDLE* job,
                                  bool graceful_ctrl_break) const;
  static void StopStderrCapture(HANDLE* thread, HANDLE* pipe_read);

  static std::string BuildResponse(bool ok, const ServiceStatusSnapshot& snap,
                                   const std::string& message = "");

  bool running_as_scm_service_ = false;
  std::wstring exe_dir_;
  std::wstring cores_dir_;
  std::wstring runtime_dir_;

  mutable std::mutex mutex_;
  HANDLE upstream_job_ = nullptr;
  HANDLE upstream_proc_ = nullptr;
  DWORD upstream_pid_ = 0;
  HANDLE upstream_stderr_thread_ = nullptr;
  HANDLE upstream_stderr_pipe_ = nullptr;
  std::shared_ptr<struct StderrRingBuffer> upstream_stderr_buf_;
  std::string last_upstream_cmd_summary_;

  HANDLE singbox_job_ = nullptr;
  HANDLE singbox_proc_ = nullptr;
  DWORD singbox_pid_ = 0;
  HANDLE singbox_stderr_thread_ = nullptr;
  HANDLE singbox_stderr_pipe_ = nullptr;
  std::shared_ptr<struct StderrRingBuffer> singbox_stderr_buf_;
  std::string last_singbox_cmd_summary_;

  HANDLE watchdog_thread_ = nullptr;
  HANDLE watchdog_stop_event_ = nullptr;

  ServiceStatusSnapshot status_;
  uint64_t connected_tick_ms_ = 0;
  bool prefer_masque_h2_ = false;
  bool kill_switch_armed_ = false;
  bool kill_switch_active_ = false;
  HANDLE wfp_engine_ = nullptr;
  std::vector<uint64_t> wfp_filter_ids_;
  std::atomic<bool> shutting_down_{false};
};

}  // namespace azadi::service

#endif  // SERVICE_CORE_RUNNER_H_
