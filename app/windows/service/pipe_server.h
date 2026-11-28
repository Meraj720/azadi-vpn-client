#ifndef SERVICE_PIPE_SERVER_H_
#define SERVICE_PIPE_SERVER_H_

#include <windows.h>

#include "core_runner.h"

namespace azadi::service {

class PipeServer {
 public:
  PipeServer(CoreRunner* runner, HANDLE stop_event, DWORD parent_pid = 0);
  ~PipeServer();

  PipeServer(const PipeServer&) = delete;
  PipeServer& operator=(const PipeServer&) = delete;

  int Run();

 private:
  void HandleClientConnection(HANDLE pipe);

  CoreRunner* runner_;
  HANDLE stop_event_;
  DWORD parent_pid_ = 0;
  HANDLE parent_proc_ = nullptr;
};

}  // namespace azadi::service

#endif  // SERVICE_PIPE_SERVER_H_
