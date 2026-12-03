#include "pipe_server.h"

#include <sddl.h>

#include <string>

namespace azadi::service {

namespace {

constexpr const wchar_t* kPipeName = L"\\\\.\\pipe\\AzadiVpnService";
constexpr DWORD kMaxRequestBytes = 65536;

// Restricts access strictly to SYSTEM, Built-in Administrators, and Interactive
// logged-in desktop users (never anonymous/network logons).
constexpr const wchar_t* kPipeSddl = L"D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;FRFW;;;IU)";

HANDLE CreateHardenedPipeInstance() {
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (!::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          kPipeSddl, SDDL_REVISION_1, &sd, nullptr)) {
    return INVALID_HANDLE_VALUE;
  }

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.lpSecurityDescriptor = sd;
  sa.bInheritHandle = FALSE;

  HANDLE pipe = ::CreateNamedPipeW(
      kPipeName,
      PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED | FILE_FLAG_FIRST_PIPE_INSTANCE,
      PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
      1, kMaxRequestBytes, kMaxRequestBytes, 0, &sa);

  ::LocalFree(sd);
  return pipe;
}

}  // namespace

PipeServer::PipeServer(CoreRunner* runner, HANDLE stop_event, DWORD parent_pid)
    : runner_(runner), stop_event_(stop_event), parent_pid_(parent_pid) {
  if (parent_pid_ != 0) {
    parent_proc_ = ::OpenProcess(SYNCHRONIZE, FALSE, parent_pid_);
  }
}

PipeServer::~PipeServer() {
  if (parent_proc_ != nullptr) {
    ::CloseHandle(parent_proc_);
    parent_proc_ = nullptr;
  }
}

int PipeServer::Run() {
  int access_denied_streak = 0;
  while (::WaitForSingleObject(stop_event_, 0) == WAIT_TIMEOUT) {
    if (parent_proc_ != nullptr &&
        ::WaitForSingleObject(parent_proc_, 0) != WAIT_TIMEOUT) {
      break;
    }

    HANDLE pipe = CreateHardenedPipeInstance();
    if (pipe == INVALID_HANDLE_VALUE) {
      const DWORD err = ::GetLastError();
      if (err == ERROR_ACCESS_DENIED && parent_pid_ != 0 &&
          ++access_denied_streak >= 6) {
        // Another authorized service instance already owns the single pipe;
        // exit cleanly instead of lingering as an orphaned standalone helper.
        break;
      }
      if (::WaitForSingleObject(stop_event_, 500) != WAIT_TIMEOUT) {
        break;
      }
      continue;
    }
    access_denied_streak = 0;

    OVERLAPPED ov{};
    ov.hEvent = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
    const BOOL connected = ::ConnectNamedPipe(pipe, &ov);
    bool client_ready = false;

    if (connected) {
      client_ready = true;
    } else {
      const DWORD err = ::GetLastError();
      if (err == ERROR_PIPE_CONNECTED) {
        client_ready = true;
      } else if (err == ERROR_IO_PENDING) {
        HANDLE waits[3] = {stop_event_, ov.hEvent, parent_proc_};
        const DWORD wait_count = parent_proc_ != nullptr ? 3U : 2U;
        const DWORD signaled =
            ::WaitForMultipleObjects(wait_count, waits, FALSE, INFINITE);
        if (signaled == WAIT_OBJECT_0 + 1) {
          DWORD unused = 0;
          client_ready = ::GetOverlappedResult(pipe, &ov, &unused, FALSE) == TRUE;
        } else {
          ::CancelIoEx(pipe, &ov);
        }
      }
    }
    ::CloseHandle(ov.hEvent);

    if (client_ready) {
      HandleClientConnection(pipe);
      ::FlushFileBuffers(pipe);
      ::DisconnectNamedPipe(pipe);
    }
    ::CloseHandle(pipe);
  }

  runner_->StopAll();
  return 0;
}

void PipeServer::HandleClientConnection(HANDLE pipe) {
  std::string buffer;
  char chunk[4096];
  while (::WaitForSingleObject(stop_event_, 0) == WAIT_TIMEOUT) {
    OVERLAPPED ov{};
    ov.hEvent = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
    DWORD bytes_read = 0;
    BOOL ok = ::ReadFile(pipe, chunk, sizeof(chunk), &bytes_read, &ov);
    if (!ok) {
      const DWORD err = ::GetLastError();
      if (err == ERROR_IO_PENDING) {
        HANDLE waits[3] = {stop_event_, ov.hEvent, parent_proc_};
        const DWORD wait_count = parent_proc_ != nullptr ? 3U : 2U;
        const DWORD sig = ::WaitForMultipleObjects(wait_count, waits, FALSE, 15000);
        if (sig == WAIT_OBJECT_0 + 1) {
          ok = ::GetOverlappedResult(pipe, &ov, &bytes_read, FALSE);
        } else {
          ::CancelIoEx(pipe, &ov);
        }
      }
    }
    ::CloseHandle(ov.hEvent);

    if (!ok || bytes_read == 0) {
      break;
    }
    buffer.append(chunk, bytes_read);
    if (buffer.size() > kMaxRequestBytes) {
      break;
    }

    const size_t nl = buffer.find('\n');
    if (nl != std::string::npos) {
      const std::string line = buffer.substr(0, nl);
      std::string response = runner_->HandleCommandJson(line);
      response.push_back('\n');

      OVERLAPPED wov{};
      wov.hEvent = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
      DWORD written = 0;
      BOOL wok = ::WriteFile(pipe, response.data(),
                             static_cast<DWORD>(response.size()), &written, &wov);
      if (!wok && ::GetLastError() == ERROR_IO_PENDING) {
        ::WaitForSingleObject(wov.hEvent, 5000);
      }
      ::CloseHandle(wov.hEvent);
      break;
    }
  }
}

}  // namespace azadi::service
