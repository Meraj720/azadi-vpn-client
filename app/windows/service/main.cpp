#include <windows.h>
#include <aclapi.h>
#include <sddl.h>
#include <shellapi.h>

#include <memory>
#include <string>
#include <vector>

#include "core_runner.h"
#include "pipe_server.h"

namespace {

constexpr const wchar_t* kServiceName = L"AzadiVpnService";
constexpr const wchar_t* kServiceDisplayName = L"Azadi VPN Tunnel Service";
constexpr const wchar_t* kServiceDescription =
    L"Manages Wintun network interfaces and routing for Azadi VPN without daily UAC prompts.";

SERVICE_STATUS_HANDLE g_status_handle = nullptr;
HANDLE g_stop_event = nullptr;
DWORD g_service_checkpoint = 1;
std::unique_ptr<azadi::service::CoreRunner> g_runner;

void ReportServiceState(DWORD state, DWORD exit_code = NO_ERROR,
                        DWORD wait_hint_ms = 0) {
  if (g_status_handle == nullptr) return;
  SERVICE_STATUS ss{};
  ss.dwServiceType = SERVICE_WIN32_OWN_PROCESS;
  ss.dwCurrentState = state;
  ss.dwWin32ExitCode = exit_code;
  ss.dwWaitHint = wait_hint_ms;
  if (state == SERVICE_RUNNING || state == SERVICE_STOPPED) {
    ss.dwCheckPoint = 0;
  } else {
    ss.dwCheckPoint = g_service_checkpoint++;
  }
  ss.dwControlsAccepted =
      (state == SERVICE_RUNNING)
          ? (SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN |
             SERVICE_ACCEPT_PRESHUTDOWN | SERVICE_ACCEPT_POWEREVENT)
          : 0;
  ::SetServiceStatus(g_status_handle, &ss);
}

DWORD WINAPI ServiceCtrlHandler(DWORD control, DWORD event_type, LPVOID,
                                LPVOID) {
  switch (control) {
    case SERVICE_CONTROL_STOP:
    case SERVICE_CONTROL_SHUTDOWN:
    case SERVICE_CONTROL_PRESHUTDOWN: {
      const DWORD wait_hint =
          (control == SERVICE_CONTROL_PRESHUTDOWN ||
           control == SERVICE_CONTROL_SHUTDOWN)
              ? 12000
              : 5000;
      ReportServiceState(SERVICE_STOP_PENDING, NO_ERROR, wait_hint);
      if (g_runner != nullptr) {
        // Immediately abort any in-flight connect/probe wait loops so
        // PipeServer exits promptly and StopAll() tears down Wintun/DNS/WFP
        // cleanly during Windows Shutdown, Restart, or Fast Startup.
        g_runner->RequestShutdown();
      }
      if (g_stop_event != nullptr) {
        ::SetEvent(g_stop_event);
      }
      return NO_ERROR;
    }

    case SERVICE_CONTROL_POWEREVENT:
      if ((event_type == PBT_APMRESUMEAUTOMATIC ||
           event_type == PBT_APMRESUMESUSPEND) &&
          g_runner != nullptr) {
        g_runner->OnPowerResume();
      }
      return NO_ERROR;

    case SERVICE_CONTROL_INTERROGATE:
      return NO_ERROR;

    default:
      return ERROR_CALL_NOT_IMPLEMENTED;
  }
}

void WINAPI ServiceMain(DWORD, LPWSTR*) {
  g_stop_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  g_status_handle = ::RegisterServiceCtrlHandlerExW(
      kServiceName, ServiceCtrlHandler, nullptr);
  if (g_status_handle == nullptr || g_stop_event == nullptr) {
    return;
  }

  ReportServiceState(SERVICE_START_PENDING, NO_ERROR, 3000);

  g_runner = std::make_unique<azadi::service::CoreRunner>(true);
  if (!g_runner->Initialize()) {
    ReportServiceState(SERVICE_STOPPED, ERROR_SERVICE_SPECIFIC_ERROR);
    return;
  }

  ReportServiceState(SERVICE_RUNNING);

  azadi::service::PipeServer server(g_runner.get(), g_stop_event);
  server.Run();

  ReportServiceState(SERVICE_STOP_PENDING, NO_ERROR, 5000);
  g_runner->StopAll();
  g_runner.reset();
  ::CloseHandle(g_stop_event);
  g_stop_event = nullptr;

  ReportServiceState(SERVICE_STOPPED);
}

bool GrantInteractiveServiceStartStopDacl(SC_HANDLE service) {
  // Allow SYSTEM/Admins full access and Authenticated Users Start/Stop/Query
  // so standard desktop sessions can start/stop the service without daily UAC.
  constexpr const wchar_t* kServiceSddl =
      L"D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)"
      L"(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)"
      L"(A;;RPWPLC;;;AU)";
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (!::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          kServiceSddl, SDDL_REVISION_1, &sd, nullptr)) {
    return false;
  }
  const BOOL ok = ::SetServiceObjectSecurity(service, DACL_SECURITY_INFORMATION, sd);
  ::LocalFree(sd);
  return ok == TRUE;
}

int InstallService() {
  wchar_t exe_path[MAX_PATH] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  if (len == 0) return 1;

  const std::wstring bin_cmd = L"\"" + std::wstring(exe_path, len) + L"\" --service";

  SC_HANDLE scm = ::OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CREATE_SERVICE);
  if (scm == nullptr) return 2;

  SC_HANDLE svc = ::CreateServiceW(
      scm, kServiceName, kServiceDisplayName,
      SERVICE_ALL_ACCESS | WRITE_DAC,
      SERVICE_WIN32_OWN_PROCESS,
      SERVICE_DEMAND_START,
      SERVICE_ERROR_NORMAL,
      bin_cmd.c_str(),
      nullptr, nullptr, L"Tcpip\0Nsi\0", nullptr, nullptr);

  if (svc == nullptr && ::GetLastError() == ERROR_SERVICE_EXISTS) {
    svc = ::OpenServiceW(scm, kServiceName,
                         SERVICE_CHANGE_CONFIG | WRITE_DAC | SERVICE_START);
    if (svc != nullptr) {
      ::ChangeServiceConfigW(svc, SERVICE_WIN32_OWN_PROCESS, SERVICE_DEMAND_START,
                             SERVICE_ERROR_NORMAL, bin_cmd.c_str(), nullptr,
                             nullptr, L"Tcpip\0Nsi\0", nullptr, nullptr,
                             kServiceDisplayName);
    }
  }

  if (svc == nullptr) {
    ::CloseServiceHandle(scm);
    return 3;
  }

  SERVICE_DESCRIPTIONW desc{};
  desc.lpDescription = const_cast<LPWSTR>(kServiceDescription);
  ::ChangeServiceConfig2W(svc, SERVICE_CONFIG_DESCRIPTION, &desc);
  SERVICE_PRESHUTDOWN_INFO preshutdown_info{};
  preshutdown_info.dwPreshutdownTimeout = 15000;
  ::ChangeServiceConfig2W(svc, SERVICE_CONFIG_PRESHUTDOWN_INFO,
                          &preshutdown_info);
  GrantInteractiveServiceStartStopDacl(svc);
  ::StartServiceW(svc, 0, nullptr);

  ::CloseServiceHandle(svc);
  ::CloseServiceHandle(scm);
  return 0;
}

int UninstallService() {
  SC_HANDLE scm = ::OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT);
  if (scm == nullptr) return 2;

  SC_HANDLE svc = ::OpenServiceW(scm, kServiceName,
                                 SERVICE_STOP | SERVICE_QUERY_STATUS | DELETE);
  if (svc == nullptr) {
    const DWORD err = ::GetLastError();
    ::CloseServiceHandle(scm);
    return err == ERROR_SERVICE_DOES_NOT_EXIST ? 0 : 3;
  }

  SERVICE_STATUS status{};
  ::ControlService(svc, SERVICE_CONTROL_STOP, &status);
  for (int i = 0; i < 20; ++i) {
    if (::QueryServiceStatus(svc, &status) && status.dwCurrentState == SERVICE_STOPPED) {
      break;
    }
    ::Sleep(150);
  }

  const BOOL deleted = ::DeleteService(svc);
  ::CloseServiceHandle(svc);
  ::CloseServiceHandle(scm);
  return deleted ? 0 : 4;
}

int RunStandalonePipe(DWORD parent_pid) {
  HANDLE stop_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (stop_event == nullptr) return 1;

  azadi::service::CoreRunner runner(false);
  if (!runner.Initialize()) {
    ::CloseHandle(stop_event);
    return 1;
  }

  azadi::service::PipeServer server(&runner, stop_event, parent_pid);
  const int rc = server.Run();
  ::CloseHandle(stop_event);
  return rc;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ LPWSTR,
                      _In_ int) {
  int argc = 0;
  LPWSTR* argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);

  bool want_install = false;
  bool want_uninstall = false;
  bool want_standalone = false;
  bool want_service = false;
  DWORD parent_pid = 0;

  if (argv != nullptr) {
    for (int i = 1; i < argc; ++i) {
      const std::wstring arg = argv[i];
      if (arg == L"--install") {
        want_install = true;
      } else if (arg == L"--uninstall") {
        want_uninstall = true;
      } else if (arg == L"--standalone-pipe") {
        want_standalone = true;
      } else if (arg == L"--service") {
        want_service = true;
      } else if (arg == L"--parent-pid" && i + 1 < argc) {
        parent_pid = static_cast<DWORD>(::wcstoul(argv[++i], nullptr, 10));
      }
    }
    ::LocalFree(argv);
  }

  if (want_install) {
    return InstallService();
  }
  if (want_uninstall) {
    return UninstallService();
  }
  if (want_standalone) {
    return RunStandalonePipe(parent_pid);
  }

  (void)want_service;
  SERVICE_TABLE_ENTRYW dispatch_table[] = {
      {const_cast<LPWSTR>(kServiceName), ServiceMain},
      {nullptr, nullptr},
  };

  if (!::StartServiceCtrlDispatcherW(dispatch_table)) {
    // Allow developer fallback if invoked manually with elevated rights outside SCM.
    if (::GetLastError() == ERROR_FAILED_SERVICE_CONTROLLER_CONNECT) {
      return RunStandalonePipe(0);
    }
    return 1;
  }
  return 0;
}
