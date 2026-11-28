#ifndef SERVICE_CORE_RUNNER_H_
#define SERVICE_CORE_RUNNER_H_

#include <windows.h>

#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

#include "mini_json.h"

namespace azadi::service {

struct ServiceStatusSnapshot {
  std::string status = "idle";
  std::string engine_key;
  std::string error_code;
  bool reconnecting = false;
  bool service_mode = false;
  int64_t uptime_seconds = 0;
  int socks_port = 0;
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
  void StopAll();

 private:
  bool StartUpstreamCoreLocked(const JsonValue& req, std::string* err_code,
                               std::string* err_msg);
  bool ActivateTunLocked(const JsonValue& req, std::string* err_code,
                         std::string* err_msg);
  void StopProcessesLocked();
  void StartWatchdogLocked();
  void StopWatchdog();
  void WatchdogLoop();

  std::wstring BuildSingBoxConfigJson(const std::string& engine_key,
                                      int socks_port, int mtu,
                                      bool smart_route_enabled,
                                      bool allow_ipv6, bool debug_logging,
                                      const JsonValue* emergency_outbound) const;
  bool ValidateCoreBinariesExist(std::string* missing_name) const;
  std::wstring ResolveRulesDir() const;
  bool WaitForLoopbackTcpReady(int port, int timeout_ms, HANDLE proc) const;
  void TerminateManagedProcess(HANDLE* proc, DWORD* pid,
                               bool graceful_ctrl_break) const;

  static std::string BuildResponse(bool ok, const ServiceStatusSnapshot& snap,
                                   const std::string& message = "");

  bool running_as_scm_service_ = false;
  std::wstring exe_dir_;
  std::wstring cores_dir_;
  std::wstring runtime_dir_;

  mutable std::mutex mutex_;
  HANDLE job_object_ = nullptr;
  HANDLE upstream_proc_ = nullptr;
  DWORD upstream_pid_ = 0;
  HANDLE singbox_proc_ = nullptr;
  DWORD singbox_pid_ = 0;
  HANDLE watchdog_thread_ = nullptr;
  HANDLE watchdog_stop_event_ = nullptr;

  ServiceStatusSnapshot status_;
  uint64_t connected_tick_ms_ = 0;
  bool prefer_masque_h2_ = false;
};

}  // namespace azadi::service

#endif  // SERVICE_CORE_RUNNER_H_
