#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr const wchar_t kSingleInstanceMutexName[] =
    L"Local\\AzadiVPN_SingleInstance_Mutex";
constexpr const wchar_t kRestoreMessageName[] =
    L"AZADI_VPN_RESTORE_WINDOW";
constexpr const wchar_t kMainWindowProp[] = L"AzadiVpnMainWindow";

struct FindExistingWindowContext {
  UINT restore_msg = 0;
  bool found = false;
};

BOOL CALLBACK EnumRestoreWindowProc(HWND hwnd, LPARAM lparam) {
  auto* ctx = reinterpret_cast<FindExistingWindowContext*>(lparam);
  if (::GetPropW(hwnd, kMainWindowProp) != nullptr) {
    DWORD target_pid = 0;
    ::GetWindowThreadProcessId(hwnd, &target_pid);
    if (target_pid != 0) {
      ::AllowSetForegroundWindow(target_pid);
    }
    ::PostMessageW(hwnd, ctx->restore_msg, 0, 0);
    ctx->found = true;
    return FALSE;
  }
  return TRUE;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  const UINT restore_msg = ::RegisterWindowMessageW(kRestoreMessageName);
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
  if (instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    FindExistingWindowContext ctx{restore_msg, false};
    ::EnumWindows(EnumRestoreWindowProc, reinterpret_cast<LPARAM>(&ctx));
    ::CloseHandle(instance_mutex);
    return EXIT_SUCCESS;
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool start_minimized =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--minimized") != command_line_arguments.end();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, start_minimized, restore_msg);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1140, 740);
  if (!window.Create(L"Azadi VPN", origin, size)) {
    if (instance_mutex != nullptr) {
      ::CloseHandle(instance_mutex);
    }
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_mutex != nullptr) {
    ::ReleaseMutex(instance_mutex);
    ::CloseHandle(instance_mutex);
  }
  return EXIT_SUCCESS;
}
