#include <winsock2.h>
#include <ws2tcpip.h>
#include <shlobj.h>

#include "core_runner.h"

#include <algorithm>
#include <cctype>
#include <cstdio>

namespace azadi::service {

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  const int len = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        &out[0], len);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  const int len = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(static_cast<size_t>(len), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                        &out[0], len, nullptr, nullptr);
  return out;
}

bool FileExists(const std::wstring& path) {
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool DirExists(const std::wstring& path) {
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0;
}

bool WriteUtf8File(const std::wstring& path, const std::string& content) {
  HANDLE h = ::CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr,
                           CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return false;
  }
  DWORD written = 0;
  const BOOL ok = ::WriteFile(h, content.data(),
                              static_cast<DWORD>(content.size()), &written,
                              nullptr);
  ::CloseHandle(h);
  return ok == TRUE && written == content.size();
}

bool IsProcessRunning(HANDLE proc) {
  if (proc == nullptr) return false;
  return ::WaitForSingleObject(proc, 0) == WAIT_TIMEOUT;
}

bool IsValidEngineKey(const std::string& key) {
  return key == "aether_masque" || key == "aether_wg" || key == "psiphon" ||
         key == "tor" || key == "emergency_nodes";
}

bool IsSafeToken(const std::string& s, size_t max_len) {
  if (s.size() > max_len) return false;
  for (const unsigned char c : s) {
    if (!(std::isalnum(c) || c == '_' || c == '-' || c == '.')) {
      return false;
    }
  }
  return true;
}

bool IsSafeBridgeLine(const std::string& s) {
  if (s.empty() || s.size() > 512) return false;
  for (const unsigned char c : s) {
    if (c < 0x20 || c > 0x7E) {
      return false;
    }
  }
  return true;
}

bool IsValidEndpointHostPort(const std::string& s) {
  if (s.empty() || s.size() > 128) return false;
  const size_t colon = s.rfind(':');
  if (colon == std::string::npos || colon == 0 || colon + 1 >= s.size()) {
    return false;
  }
  for (const unsigned char c : s) {
    if (!(std::isalnum(c) || c == '.' || c == ':' || c == '-' || c == '[' ||
          c == ']')) {
      return false;
    }
  }
  int port = 0;
  for (size_t i = colon + 1; i < s.size(); ++i) {
    if (!std::isdigit(static_cast<unsigned char>(s[i]))) return false;
    port = port * 10 + (s[i] - '0');
    if (port > 65535) return false;
  }
  return port >= 1 && port <= 65535;
}

bool ValidateEmergencyOutbound(const JsonValue* obj) {
  if (obj == nullptr || obj->type != JsonValue::Type::kObject) {
    return false;
  }
  const std::string type = obj->GetString("type");
  const bool allowed_type = type == "vless" || type == "trojan" ||
                            type == "vmess" || type == "shadowsocks" ||
                            type == "hysteria2" || type == "tuic" ||
                            type == "socks" || type == "http";
  if (!allowed_type) {
    return false;
  }
  const std::string server = obj->GetString("server");
  const int64_t port = obj->GetInt("server_port", 0);
  return !server.empty() && server.size() <= 255 && port >= 1 && port <= 65535;
}

std::string Base64Encode(const std::string& input) {
  static constexpr char kAlphabet[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  int val = 0;
  int valb = -6;
  for (const unsigned char c : input) {
    val = (val << 8) + c;
    valb += 8;
    while (valb >= 0) {
      out.push_back(kAlphabet[(val >> valb) & 0x3F]);
      valb -= 6;
    }
  }
  if (valb > -6) {
    out.push_back(kAlphabet[((val << 8) >> (valb + 8)) & 0x3F]);
  }
  while (out.size() % 4 != 0) {
    out.push_back('=');
  }
  return out;
}

void FlushWindowsDnsCache() {
  using DnsFlushFn = BOOL(WINAPI*)();
  HMODULE dnsapi = ::LoadLibraryW(L"dnsapi.dll");
  if (dnsapi != nullptr) {
    auto fn = reinterpret_cast<DnsFlushFn>(
        ::GetProcAddress(dnsapi, "DnsFlushResolverCache"));
    if (fn != nullptr) {
      fn();
    }
    ::FreeLibrary(dnsapi);
  }
}

std::wstring GetExecutableDir() {
  wchar_t buf[MAX_PATH] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, buf, MAX_PATH);
  std::wstring full(buf, len);
  const size_t slash = full.find_last_of(L"\\/");
  if (slash == std::wstring::npos) return L".";
  return full.substr(0, slash);
}

std::wstring CreateRuntimeDir(bool as_service) {
  PWSTR base = nullptr;
  const KNOWNFOLDERID folder_id =
      as_service ? FOLDERID_ProgramData : FOLDERID_LocalAppData;
  std::wstring root;
  if (SUCCEEDED(::SHGetKnownFolderPath(folder_id, 0, nullptr, &base)) &&
      base != nullptr) {
    root = base;
    ::CoTaskMemFree(base);
  } else {
    root = GetExecutableDir();
  }
  const std::wstring dir = root + L"\\AzadiVPN";
  const std::wstring runtime = dir + L"\\runtime";
  ::CreateDirectoryW(dir.c_str(), nullptr);
  ::CreateDirectoryW(runtime.c_str(), nullptr);
  return runtime;
}

bool LaunchBackgroundChild(const std::wstring& exe_path,
                           const std::wstring& command_line,
                           const std::wstring& working_dir,
                           const std::vector<std::pair<std::wstring, std::wstring>>& extra_env,
                           HANDLE job_object, bool new_console_group,
                           HANDLE* out_proc, DWORD* out_pid) {
  SECURITY_ATTRIBUTES nul_sa{};
  nul_sa.nLength = sizeof(nul_sa);
  nul_sa.bInheritHandle = TRUE;
  HANDLE nul_in = ::CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                &nul_sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  HANDLE nul_out = ::CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                 &nul_sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);

  std::vector<wchar_t> cmd_buf(command_line.begin(), command_line.end());
  cmd_buf.push_back(L'\0');

  std::wstring env_block;
  if (!extra_env.empty()) {
    LPWCH raw_env = ::GetEnvironmentStringsW();
    if (raw_env != nullptr) {
      const wchar_t* p = raw_env;
      while (*p != L'\0') {
        const size_t len = ::wcslen(p);
        env_block.append(p, len + 1);
        p += len + 1;
      }
      ::FreeEnvironmentStringsW(raw_env);
    }
    for (const auto& kv : extra_env) {
      env_block.append(kv.first);
      env_block.push_back(L'=');
      env_block.append(kv.second);
      env_block.push_back(L'\0');
    }
    env_block.push_back(L'\0');
  }

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW | STARTF_USESTDHANDLES;
  si.wShowWindow = SW_HIDE;
  si.hStdInput = nul_in != INVALID_HANDLE_VALUE ? nul_in : nullptr;
  si.hStdOutput = nul_out != INVALID_HANDLE_VALUE ? nul_out : nullptr;
  si.hStdError = nul_out != INVALID_HANDLE_VALUE ? nul_out : nullptr;

  DWORD flags = CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT;
  if (new_console_group) {
    flags |= CREATE_NEW_CONSOLE | CREATE_NEW_PROCESS_GROUP;
  } else {
    flags |= CREATE_NO_WINDOW;
  }

  PROCESS_INFORMATION pi{};
  const BOOL ok = ::CreateProcessW(
      exe_path.c_str(), cmd_buf.data(), nullptr, nullptr, TRUE, flags,
      extra_env.empty() ? nullptr : const_cast<wchar_t*>(env_block.data()),
      working_dir.c_str(), &si, &pi);

  if (nul_in != INVALID_HANDLE_VALUE) ::CloseHandle(nul_in);
  if (nul_out != INVALID_HANDLE_VALUE) ::CloseHandle(nul_out);

  if (!ok) {
    return false;
  }

  if (job_object != nullptr) {
    ::AssignProcessToJobObject(job_object, pi.hProcess);
  }
  ::ResumeThread(pi.hThread);
  ::CloseHandle(pi.hThread);

  *out_proc = pi.hProcess;
  *out_pid = pi.dwProcessId;
  return true;
}

}  // namespace

CoreRunner::CoreRunner(bool running_as_scm_service)
    : running_as_scm_service_(running_as_scm_service) {}

CoreRunner::~CoreRunner() {
  StopAll();
  if (watchdog_stop_event_ != nullptr) {
    ::CloseHandle(watchdog_stop_event_);
    watchdog_stop_event_ = nullptr;
  }
  if (job_object_ != nullptr) {
    ::CloseHandle(job_object_);
    job_object_ = nullptr;
  }
}

bool CoreRunner::Initialize() {
  exe_dir_ = GetExecutableDir();
  cores_dir_ = exe_dir_ + L"\\cores";
  runtime_dir_ = CreateRuntimeDir(running_as_scm_service_);
  status_.service_mode = running_as_scm_service_;

  WSADATA wsa{};
  ::WSAStartup(MAKEWORD(2, 2), &wsa);

  job_object_ = ::CreateJobObjectW(nullptr, nullptr);
  if (job_object_ != nullptr) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
    jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    ::SetInformationJobObject(job_object_, JobObjectExtendedLimitInformation,
                              &jeli, sizeof(jeli));
  }
  watchdog_stop_event_ = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  return true;
}

std::wstring CoreRunner::ResolveRulesDir() const {
  const std::wstring bundled = exe_dir_ + L"\\data\\rules";
  if (DirExists(bundled)) {
    return bundled;
  }
  const std::wstring adjacent = cores_dir_ + L"\\rules";
  if (DirExists(adjacent)) {
    return adjacent;
  }
  return L"";
}

bool CoreRunner::ValidateCoreBinariesExist(std::string* missing_name) const {
  const struct {
    std::wstring path;
    const char* name;
  } required[] = {
      {cores_dir_ + L"\\sing-box.exe", "cores/sing-box.exe"},
      {cores_dir_ + L"\\wintun.dll", "cores/wintun.dll"},
  };
  for (const auto& item : required) {
    if (!FileExists(item.path)) {
      if (missing_name != nullptr) *missing_name = item.name;
      return false;
    }
  }
  return true;
}

std::string CoreRunner::HandleCommandJson(const std::string& request_json) {
  JsonValue req;
  if (!ParseJson(request_json, &req)) {
    ServiceStatusSnapshot snap;
    return BuildResponse(false, snap, "Invalid JSON payload.");
  }

  const std::string op = req.GetString("op");
  std::lock_guard<std::mutex> lock(mutex_);

  if (connected_tick_ms_ > 0 && status_.status == "connected") {
    status_.uptime_seconds = static_cast<int64_t>(
        (::GetTickCount64() - connected_tick_ms_) / 1000ULL);
  } else {
    status_.uptime_seconds = 0;
  }

  if (op == "ping" || op == "status") {
    return BuildResponse(true, status_);
  }

  if (op == "start_core") {
    std::string err_code;
    std::string err_msg;
    if (!StartUpstreamCoreLocked(req, &err_code, &err_msg)) {
      ServiceStatusSnapshot snap = status_;
      snap.error_code = err_code;
      return BuildResponse(false, snap, err_msg);
    }
    return BuildResponse(true, status_);
  }

  if (op == "activate_tun") {
    std::string err_code;
    std::string err_msg;
    if (!ActivateTunLocked(req, &err_code, &err_msg)) {
      ServiceStatusSnapshot snap = status_;
      snap.error_code = err_code;
      return BuildResponse(false, snap, err_msg);
    }
    return BuildResponse(true, status_);
  }

  if (op == "stop") {
    StopProcessesLocked();
    FlushWindowsDnsCache();
    status_.status = "idle";
    status_.engine_key.clear();
    status_.error_code.clear();
    status_.reconnecting = false;
    status_.socks_port = 0;
    status_.uptime_seconds = 0;
    connected_tick_ms_ = 0;
    return BuildResponse(true, status_);
  }

  return BuildResponse(false, status_, "Unsupported IPC operation.");
}

bool CoreRunner::StartUpstreamCoreLocked(const JsonValue& req,
                                         std::string* err_code,
                                         std::string* err_msg) {
  StopProcessesLocked();

  const std::string engine_key = req.GetString("engineKey");
  if (!IsValidEngineKey(engine_key) || engine_key == "emergency_nodes") {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Invalid upstream core engine key.";
    return false;
  }

  const int socks_port = static_cast<int>(req.GetInt("socksPort", 0));
  if (socks_port < 1024 || socks_port > 65535) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Invalid SOCKS5 loopback port.";
    return false;
  }

  const int timeout_ms =
      static_cast<int>(std::clamp<int64_t>(req.GetInt("connectTimeoutMs", 15000),
                                           3000, 60000));
  const bool async_start = req.GetBool("asyncStart", false);
  const std::string requested_variant = req.GetString("masqueVariant");

  status_.status = "connecting";
  status_.engine_key = engine_key;
  status_.error_code.clear();
  status_.reconnecting = false;
  status_.socks_port = socks_port;

  std::wstring exe_path;
  std::wstring cmd_line;
  std::vector<std::pair<std::wstring, std::wstring>> extra_env;

  const std::string raw_clean_ep = req.GetString("cleanEndpoint");
  const std::wstring clean_ep_wide =
      IsValidEndpointHostPort(raw_clean_ep) ? Utf8ToWide(raw_clean_ep) : L"";

  if (engine_key == "aether_masque") {
    exe_path = cores_dir_ + L"\\aether.exe";
    if (!FileExists(exe_path)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Missing cores/aether.exe.";
      return false;
    }
    const std::wstring cfg = runtime_dir_ + L"\\aether-masque.toml";
    enum class MasqueVariant { kQuic, kH2, kH2Frag };
    std::vector<MasqueVariant> variants;
    if (requested_variant == "quic") {
      variants = {MasqueVariant::kQuic};
    } else if (requested_variant == "h2") {
      variants = {MasqueVariant::kH2};
    } else if (requested_variant == "h2_frag") {
      variants = {MasqueVariant::kH2Frag};
    } else if (prefer_masque_h2_) {
      variants = {MasqueVariant::kH2, MasqueVariant::kH2Frag, MasqueVariant::kQuic};
    } else {
      variants = {MasqueVariant::kQuic, MasqueVariant::kH2, MasqueVariant::kH2Frag};
    }
    for (MasqueVariant variant : variants) {
      StopProcessesLocked();
      const bool use_h2 = variant != MasqueVariant::kQuic;
      const bool use_fragment = variant == MasqueVariant::kH2Frag;
      const std::wstring mode_flags =
          use_fragment
              ? L"--masque --h2 --fragment -4 --turbo --noize gfw --startup-secs 17"
              : (use_h2
                     ? L"--masque --h2 -4 --turbo --noize gfw --startup-secs 17"
                     : L"--masque -4 --turbo --noize firewall --startup-secs 9");
      const std::wstring peer_flag =
          clean_ep_wide.empty()
              ? L""
              : (use_h2 ? L" --h2-peer \"" + clean_ep_wide + L"\""
                        : L" --peer \"" + clean_ep_wide + L"\"");
      const std::wstring reconnect_flag =
          use_fragment ? L" --no-quick-reconnect --validate-secs 8"
                       : (use_h2 ? L" --quick-reconnect --validate-secs 8"
                                 : L" --quick-reconnect --validate-secs 7");
      const int wait_budget = use_fragment ? 26000 : (use_h2 ? 24000 : 11000);
      cmd_line = L"\"" + exe_path + L"\" " + mode_flags + peer_flag +
                 L" --bind 127.0.0.1:" + std::to_wstring(socks_port) +
                 L" --config \"" + cfg + L"\"" + reconnect_flag;
      if (!LaunchBackgroundChild(exe_path, cmd_line, runtime_dir_, {},
                                 job_object_, false, &upstream_proc_,
                                 &upstream_pid_)) {
        continue;
      }
      if (async_start) {
        ::Sleep(120);
        if (IsProcessRunning(upstream_proc_)) {
          prefer_masque_h2_ = use_h2;
          return true;
        }
        StopProcessesLocked();
        continue;
      }
      if (WaitForLoopbackTcpReady(socks_port, wait_budget, upstream_proc_)) {
        prefer_masque_h2_ = use_h2;
        return true;
      }
    }
    StopProcessesLocked();
    *err_code = "HANDSHAKE_TIMEOUT";
    *err_msg = "Core loopback SOCKS5 port did not become ready in time.";
    status_.status = "idle";
    return false;
  }

  if (engine_key == "aether_wg") {
    exe_path = cores_dir_ + L"\\aether.exe";
    if (!FileExists(exe_path)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Missing cores/aether.exe.";
      return false;
    }
    const std::wstring cfg = runtime_dir_ + L"\\aether-wg.toml";
    const std::wstring peer_flag =
        clean_ep_wide.empty() ? L"" : (L" --peer \"" + clean_ep_wide + L"\"");
    cmd_line = L"\"" + exe_path +
               L"\" --wg -4 --turbo --noize balanced" + peer_flag +
               L" --bind 127.0.0.1:" +
               std::to_wstring(socks_port) + L" --config \"" + cfg +
               L"\" --quick-reconnect --validate-secs 8";
  } else if (engine_key == "tor") {
    exe_path = cores_dir_ + L"\\aether.exe";
    const std::wstring lyrebird = cores_dir_ + L"\\pt\\lyrebird.exe";
    if (!FileExists(exe_path) || !FileExists(lyrebird)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Missing aether.exe or pt/lyrebird.exe for Tor.";
      return false;
    }
    const std::wstring tor_dir = runtime_dir_ + L"\\tor-state";
    ::CreateDirectoryW(tor_dir.c_str(), nullptr);

    std::string bridge_text;
    const JsonValue* bridges_val = req.Get("torBridges");
    if (bridges_val != nullptr && bridges_val->type == JsonValue::Type::kArray) {
      for (const auto& item : bridges_val->array_value) {
        if (item.type == JsonValue::Type::kString &&
            IsSafeBridgeLine(item.string_value)) {
          bridge_text += item.string_value;
          bridge_text += "\n";
        }
      }
    }
    const std::wstring bridge_file = runtime_dir_ + L"\\tor-bridges.txt";
    WriteUtf8File(bridge_file, bridge_text);

    const std::wstring pt_spec = L"obfs4=" + lyrebird + L";snowflake=" +
                                 lyrebird + L";webtunnel=" + lyrebird +
                                 L";meek_lite=" + lyrebird;
    extra_env.push_back({L"AETHER_TOR_PT", pt_spec});
    extra_env.push_back({L"AETHER_TOR_PT_DIR", cores_dir_ + L"\\pt"});
    extra_env.push_back({L"AETHER_TOR_BRIDGES", L"auto"});
    extra_env.push_back({L"AETHER_TOR_STALL_SECS", L"18"});
    extra_env.push_back({L"AETHER_TOR_DIRECT_SECS", L"30"});

    cmd_line = L"\"" + exe_path + L"\" --tor-only --bind 127.0.0.1:" +
               std::to_wstring(socks_port) + L" --tor-dir \"" + tor_dir +
               L"\" --tor-bridge-file \"" + bridge_file + L"\"";
  } else if (engine_key == "psiphon") {
    exe_path = cores_dir_ + L"\\pt\\psiphon-tunnel-core.exe";
    if (!FileExists(exe_path)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Missing pt/psiphon-tunnel-core.exe.";
      return false;
    }
    std::string prop_id = req.GetString("psiphonPropagationChannelId");
    std::string sponsor_id = req.GetString("psiphonSponsorId");
    if (prop_id.empty()) prop_id = AZADI_PSIPHON_PROPAGATION_CHANNEL_ID;
    if (sponsor_id.empty()) sponsor_id = AZADI_PSIPHON_SPONSOR_ID;
    if (prop_id.empty() || sponsor_id.empty() ||
        !IsSafeToken(prop_id, 128) || !IsSafeToken(sponsor_id, 128)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Psiphon credentials not configured.";
      return false;
    }

    const std::wstring psiphon_dir = runtime_dir_ + L"\\psiphon-state";
    ::CreateDirectoryW(psiphon_dir.c_str(), nullptr);
    const std::string data_root_utf8 = WideToUtf8(psiphon_dir);
    const std::string encoded_url = Base64Encode(
        "https://s3.amazonaws.com//psiphon/web/mjr4-p23r-puwl/server_list_compressed");

    JsonValue cfg;
    cfg.type = JsonValue::Type::kObject;
    cfg.object_value["PropagationChannelId"] = {JsonValue::Type::kString, false, 0, prop_id};
    cfg.object_value["SponsorId"] = {JsonValue::Type::kString, false, 0, sponsor_id};
    cfg.object_value["ClientPlatform"] = {JsonValue::Type::kString, false, 0, "Windows_azadi"};
    cfg.object_value["ClientVersion"] = {JsonValue::Type::kString, false, 0, "1"};
    cfg.object_value["DataRootDirectory"] = {JsonValue::Type::kString, false, 0, data_root_utf8};
    cfg.object_value["LocalSocksProxyPort"] = {JsonValue::Type::kInt, false, socks_port};
    cfg.object_value["DisableLocalHTTPProxy"] = {JsonValue::Type::kBool, true};
    cfg.object_value["EmitDiagnosticNotices"] = {JsonValue::Type::kBool, false};
    cfg.object_value["EmitBytesTransferred"] = {JsonValue::Type::kBool, false};
    JsonValue url_obj;
    url_obj.type = JsonValue::Type::kObject;
    url_obj.object_value["URL"] = {JsonValue::Type::kString, false, 0, encoded_url};
    JsonValue urls_arr;
    urls_arr.type = JsonValue::Type::kArray;
    urls_arr.array_value.push_back(url_obj);
    cfg.object_value["RemoteServerListURLs"] = urls_arr;

    const std::wstring psiphon_cfg = runtime_dir_ + L"\\psiphon-config.json";
    WriteUtf8File(psiphon_cfg, SerializeJson(cfg));
    cmd_line = L"\"" + exe_path + L"\" -config \"" + psiphon_cfg +
               L"\" -dataRootDirectory \"" + psiphon_dir + L"\"";
  }

  if (!LaunchBackgroundChild(exe_path, cmd_line, runtime_dir_, extra_env,
                             job_object_, false, &upstream_proc_, &upstream_pid_)) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Failed to spawn upstream core process.";
    status_.status = "idle";
    return false;
  }

  if (async_start) {
    ::Sleep(120);
    if (!IsProcessRunning(upstream_proc_)) {
      StopProcessesLocked();
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Upstream core exited immediately after launch.";
      status_.status = "idle";
      return false;
    }
    return true;
  }

  if (!WaitForLoopbackTcpReady(socks_port, timeout_ms, upstream_proc_)) {
    StopProcessesLocked();
    *err_code = "HANDSHAKE_TIMEOUT";
    *err_msg = "Core loopback SOCKS5 port did not become ready in time.";
    status_.status = "idle";
    return false;
  }

  return true;
}

bool CoreRunner::ActivateTunLocked(const JsonValue& req,
                                   std::string* err_code,
                                   std::string* err_msg) {
  std::string missing;
  if (!ValidateCoreBinariesExist(&missing)) {
    StopProcessesLocked();
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Missing required binary: " + missing;
    status_.status = "idle";
    return false;
  }

  const std::string engine_key = req.GetString("engineKey");
  if (!IsValidEngineKey(engine_key)) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Invalid engineKey for TUN activation.";
    return false;
  }

  const int socks_port = static_cast<int>(req.GetInt("socksPort", 0));
  const JsonValue* emergency_obj = req.Get("emergencyOutbound");
  if (engine_key == "emergency_nodes") {
    StopProcessesLocked();
    if (!ValidateEmergencyOutbound(emergency_obj)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Invalid emergency rescue node payload.";
      status_.status = "idle";
      return false;
    }
  } else {
    if (socks_port < 1024 || socks_port > 65535 || !IsProcessRunning(upstream_proc_)) {
      StopProcessesLocked();
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Upstream SOCKS5 core process is not running.";
      status_.status = "idle";
      return false;
    }
  }

  const int mtu =
      static_cast<int>(std::clamp<int64_t>(req.GetInt("mtu", 1280), 1200, 1500));
  const bool smart_route = req.GetBool("smartRouteEnabled", true);
  const bool allow_ipv6 = req.GetBool("allowIpv6", false);
  const bool debug_log = req.GetBool("debugLogging", false);

  const std::wstring cfg_wide = BuildSingBoxConfigJson(
      engine_key, socks_port, mtu, smart_route, allow_ipv6, debug_log,
      emergency_obj);
  const std::wstring cfg_path = runtime_dir_ + L"\\sing-box-tun.json";
  if (!WriteUtf8File(cfg_path, WideToUtf8(cfg_wide))) {
    StopProcessesLocked();
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Failed to write runtime sing-box configuration.";
    status_.status = "idle";
    return false;
  }

  const std::wstring singbox_exe = cores_dir_ + L"\\sing-box.exe";
  const std::wstring cmd_line = L"\"" + singbox_exe + L"\" run -c \"" +
                                cfg_path + L"\" -D \"" + runtime_dir_ + L"\"";

  if (!LaunchBackgroundChild(singbox_exe, cmd_line, cores_dir_, {}, job_object_,
                             true, &singbox_proc_, &singbox_pid_)) {
    StopProcessesLocked();
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Failed to launch sing-box Wintun core.";
    status_.status = "idle";
    return false;
  }

  // Confirm sing-box initializes Wintun cleanly rather than exiting immediately.
  for (int i = 0; i < 12; ++i) {
    if (!IsProcessRunning(singbox_proc_)) {
      StopProcessesLocked();
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "sing-box terminated during Wintun initialization.";
      status_.status = "idle";
      return false;
    }
    ::Sleep(150);
  }

  status_.status = "connected";
  status_.engine_key = engine_key;
  status_.error_code.clear();
  status_.reconnecting = false;
  status_.socks_port = socks_port;
  connected_tick_ms_ = ::GetTickCount64();
  status_.uptime_seconds = 0;

  StartWatchdogLocked();
  return true;
}

std::wstring CoreRunner::BuildSingBoxConfigJson(
    const std::string& engine_key, int socks_port, int mtu,
    bool smart_route_enabled, bool allow_ipv6, bool debug_logging,
    const JsonValue* emergency_outbound) const {
  const std::wstring rules_dir = ResolveRulesDir();
  const std::wstring geoip_path = rules_dir + L"\\geoip-ir.srs";
  const std::wstring geosite_path = rules_dir + L"\\geosite-ir.srs";
  const bool smart_route_ready =
      smart_route_enabled && !rules_dir.empty() && FileExists(geoip_path) &&
      FileExists(geosite_path);

  JsonValue root;
  root.type = JsonValue::Type::kObject;

  JsonValue log_obj;
  log_obj.type = JsonValue::Type::kObject;
  log_obj.object_value["level"] = {
      JsonValue::Type::kString, false, 0, debug_logging ? "warn" : "error"};
  log_obj.object_value["timestamp"] = {JsonValue::Type::kBool, true};
  root.object_value["log"] = log_obj;

  // Loopback-only Clash API for in-memory bandwidth telemetry (zero disk logs).
  JsonValue clash_api_obj;
  clash_api_obj.type = JsonValue::Type::kObject;
  clash_api_obj.object_value["external_controller"] = {
      JsonValue::Type::kString, false, 0, "127.0.0.1:18290"};
  JsonValue experimental_obj;
  experimental_obj.type = JsonValue::Type::kObject;
  experimental_obj.object_value["clash_api"] = clash_api_obj;
  root.object_value["experimental"] = experimental_obj;

  // DNS config: encrypted DoH 1.1.1.1 through tunnel + direct domestic resolver.
  JsonValue dns_obj;
  dns_obj.type = JsonValue::Type::kObject;
  JsonValue dns_servers;
  dns_servers.type = JsonValue::Type::kArray;

  JsonValue dns_remote;
  dns_remote.type = JsonValue::Type::kObject;
  dns_remote.object_value["type"] = {JsonValue::Type::kString, false, 0, "https"};
  dns_remote.object_value["tag"] = {JsonValue::Type::kString, false, 0, "dns-remote"};
  dns_remote.object_value["server"] = {JsonValue::Type::kString, false, 0, "1.1.1.1"};
  dns_remote.object_value["detour"] = {JsonValue::Type::kString, false, 0, "proxy"};
  dns_servers.array_value.push_back(dns_remote);

  if (smart_route_ready) {
    JsonValue dns_direct;
    dns_direct.type = JsonValue::Type::kObject;
    dns_direct.object_value["type"] = {JsonValue::Type::kString, false, 0, "local"};
    dns_direct.object_value["tag"] = {JsonValue::Type::kString, false, 0, "dns-direct"};
    dns_servers.array_value.push_back(dns_direct);

    JsonValue dns_rules;
    dns_rules.type = JsonValue::Type::kArray;
    JsonValue rule_ir;
    rule_ir.type = JsonValue::Type::kObject;
    JsonValue rs_arr;
    rs_arr.type = JsonValue::Type::kArray;
    rs_arr.array_value.push_back({JsonValue::Type::kString, false, 0, "geosite-ir"});
    rule_ir.object_value["rule_set"] = rs_arr;
    rule_ir.object_value["server"] = {JsonValue::Type::kString, false, 0, "dns-direct"};
    dns_rules.array_value.push_back(rule_ir);
    dns_obj.object_value["rules"] = dns_rules;
  }
  dns_obj.object_value["servers"] = dns_servers;
  dns_obj.object_value["final"] = {JsonValue::Type::kString, false, 0, "dns-remote"};
  dns_obj.object_value["strategy"] = {
      JsonValue::Type::kString, false, 0,
      allow_ipv6 ? "prefer_ipv4" : "ipv4_only"};
  root.object_value["dns"] = dns_obj;

  // Wintun inbound
  JsonValue inbounds;
  inbounds.type = JsonValue::Type::kArray;
  JsonValue tun_in;
  tun_in.type = JsonValue::Type::kObject;
  tun_in.object_value["type"] = {JsonValue::Type::kString, false, 0, "tun"};
  tun_in.object_value["tag"] = {JsonValue::Type::kString, false, 0, "tun-in"};
  tun_in.object_value["interface_name"] = {JsonValue::Type::kString, false, 0, "AzadiVPN"};
  JsonValue addrs;
  addrs.type = JsonValue::Type::kArray;
  addrs.array_value.push_back({JsonValue::Type::kString, false, 0, "172.19.0.1/30"});
  if (allow_ipv6) {
    addrs.array_value.push_back({JsonValue::Type::kString, false, 0, "fdfe:dcba:9876::1/126"});
  }
  tun_in.object_value["address"] = addrs;
  tun_in.object_value["mtu"] = {JsonValue::Type::kInt, false, mtu};
  tun_in.object_value["auto_route"] = {JsonValue::Type::kBool, true};
  tun_in.object_value["strict_route"] = {JsonValue::Type::kBool, true};
  tun_in.object_value["stack"] = {JsonValue::Type::kString, false, 0, "gvisor"};
  inbounds.array_value.push_back(tun_in);
  root.object_value["inbounds"] = inbounds;

  // Outbounds
  JsonValue outbounds;
  outbounds.type = JsonValue::Type::kArray;
  if (engine_key == "emergency_nodes" && emergency_outbound != nullptr) {
    JsonValue node = *emergency_outbound;
    node.object_value["tag"] = {JsonValue::Type::kString, false, 0, "proxy"};
    outbounds.array_value.push_back(node);
  } else {
    JsonValue socks_out;
    socks_out.type = JsonValue::Type::kObject;
    socks_out.object_value["type"] = {JsonValue::Type::kString, false, 0, "socks"};
    socks_out.object_value["tag"] = {JsonValue::Type::kString, false, 0, "proxy"};
    socks_out.object_value["server"] = {JsonValue::Type::kString, false, 0, "127.0.0.1"};
    socks_out.object_value["server_port"] = {JsonValue::Type::kInt, false, socks_port};
    socks_out.object_value["version"] = {JsonValue::Type::kString, false, 0, "5"};
    outbounds.array_value.push_back(socks_out);
  }
  JsonValue direct_out;
  direct_out.type = JsonValue::Type::kObject;
  direct_out.object_value["type"] = {JsonValue::Type::kString, false, 0, "direct"};
  direct_out.object_value["tag"] = {JsonValue::Type::kString, false, 0, "direct"};
  outbounds.array_value.push_back(direct_out);
  root.object_value["outbounds"] = outbounds;

  // Routing rules with strict process-level loop prevention on Windows Wintun.
  JsonValue route_obj;
  route_obj.type = JsonValue::Type::kObject;
  route_obj.object_value["auto_detect_interface"] = {JsonValue::Type::kBool, true};
  if (smart_route_ready) {
    route_obj.object_value["default_domain_resolver"] = {
        JsonValue::Type::kString, false, 0, "dns-direct"};
    JsonValue rs_defs;
    rs_defs.type = JsonValue::Type::kArray;
    JsonValue geoip_def;
    geoip_def.type = JsonValue::Type::kObject;
    geoip_def.object_value["type"] = {JsonValue::Type::kString, false, 0, "local"};
    geoip_def.object_value["tag"] = {JsonValue::Type::kString, false, 0, "geoip-ir"};
    geoip_def.object_value["format"] = {JsonValue::Type::kString, false, 0, "binary"};
    geoip_def.object_value["path"] = {JsonValue::Type::kString, false, 0, WideToUtf8(geoip_path)};
    rs_defs.array_value.push_back(geoip_def);

    JsonValue geosite_def;
    geosite_def.type = JsonValue::Type::kObject;
    geosite_def.object_value["type"] = {JsonValue::Type::kString, false, 0, "local"};
    geosite_def.object_value["tag"] = {JsonValue::Type::kString, false, 0, "geosite-ir"};
    geosite_def.object_value["format"] = {JsonValue::Type::kString, false, 0, "binary"};
    geosite_def.object_value["path"] = {JsonValue::Type::kString, false, 0, WideToUtf8(geosite_path)};
    rs_defs.array_value.push_back(geosite_def);
    route_obj.object_value["rule_set"] = rs_defs;
  }

  JsonValue rules;
  rules.type = JsonValue::Type::kArray;

  JsonValue sniff_rule;
  sniff_rule.type = JsonValue::Type::kObject;
  sniff_rule.object_value["action"] = {JsonValue::Type::kString, false, 0, "sniff"};
  rules.array_value.push_back(sniff_rule);

  JsonValue hijack_rule;
  hijack_rule.type = JsonValue::Type::kObject;
  hijack_rule.object_value["protocol"] = {JsonValue::Type::kString, false, 0, "dns"};
  hijack_rule.object_value["action"] = {JsonValue::Type::kString, false, 0, "hijack-dns"};
  rules.array_value.push_back(hijack_rule);

  JsonValue proc_rule;
  proc_rule.type = JsonValue::Type::kObject;
  JsonValue procs;
  procs.type = JsonValue::Type::kArray;
  for (const char* name : {"aether.exe", "psiphon-tunnel-core.exe",
                           "lyrebird.exe", "AzadiVpnService.exe"}) {
    procs.array_value.push_back({JsonValue::Type::kString, false, 0, name});
  }
  proc_rule.object_value["process_name"] = procs;
  proc_rule.object_value["outbound"] = {JsonValue::Type::kString, false, 0, "direct"};
  rules.array_value.push_back(proc_rule);

  if (!allow_ipv6) {
    JsonValue ipv6_rule;
    ipv6_rule.type = JsonValue::Type::kObject;
    ipv6_rule.object_value["ip_version"] = {JsonValue::Type::kInt, false, 6};
    ipv6_rule.object_value["action"] = {JsonValue::Type::kString, false, 0, "reject"};
    rules.array_value.push_back(ipv6_rule);
  }

  JsonValue lan_rule;
  lan_rule.type = JsonValue::Type::kObject;
  lan_rule.object_value["ip_is_private"] = {JsonValue::Type::kBool, true};
  lan_rule.object_value["outbound"] = {JsonValue::Type::kString, false, 0, "direct"};
  rules.array_value.push_back(lan_rule);

  if (smart_route_ready) {
    JsonValue smart_rule;
    smart_rule.type = JsonValue::Type::kObject;
    JsonValue rs;
    rs.type = JsonValue::Type::kArray;
    rs.array_value.push_back({JsonValue::Type::kString, false, 0, "geoip-ir"});
    rs.array_value.push_back({JsonValue::Type::kString, false, 0, "geosite-ir"});
    smart_rule.object_value["rule_set"] = rs;
    smart_rule.object_value["outbound"] = {JsonValue::Type::kString, false, 0, "direct"};
    rules.array_value.push_back(smart_rule);
  }

  route_obj.object_value["rules"] = rules;
  route_obj.object_value["final"] = {JsonValue::Type::kString, false, 0, "proxy"};
  root.object_value["route"] = route_obj;

  return Utf8ToWide(SerializeJson(root));
}

bool CoreRunner::WaitForLoopbackTcpReady(int port, int timeout_ms,
                                         HANDLE proc) const {
  const ULONGLONG deadline = ::GetTickCount64() + static_cast<ULONGLONG>(timeout_ms);
  while (::GetTickCount64() < deadline) {
    if (!IsProcessRunning(proc)) {
      return false;
    }
    SOCKET sock = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (sock != INVALID_SOCKET) {
      u_long non_blocking = 1;
      ::ioctlsocket(sock, FIONBIO, &non_blocking);

      sockaddr_in addr{};
      addr.sin_family = AF_INET;
      addr.sin_port = ::htons(static_cast<u_short>(port));
      ::inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

      bool tcp_connected =
          (::connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);
      if (!tcp_connected && ::WSAGetLastError() == WSAEWOULDBLOCK) {
        fd_set write_set;
        FD_ZERO(&write_set);
        FD_SET(sock, &write_set);
        timeval tv{0, 250000};
        if (::select(0, nullptr, &write_set, nullptr, &tv) > 0) {
          int so_error = 0;
          int opt_len = sizeof(so_error);
          ::getsockopt(sock, SOL_SOCKET, SO_ERROR,
                       reinterpret_cast<char*>(&so_error), &opt_len);
          tcp_connected = (so_error == 0);
        }
      }

      if (tcp_connected) {
        // Verify active SOCKS5 greeting [0x05, 0x01, 0x00] -> [0x05, 0x00] so
        // listeners bound early in the Winsock backlog before tunnel validation
        // do not trigger a false-positive ready signal.
        u_long blocking = 0;
        ::ioctlsocket(sock, FIONBIO, &blocking);
        const DWORD rw_timeout_ms = 600;
        ::setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO,
                     reinterpret_cast<const char*>(&rw_timeout_ms),
                     sizeof(rw_timeout_ms));
        ::setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO,
                     reinterpret_cast<const char*>(&rw_timeout_ms),
                     sizeof(rw_timeout_ms));
        const char greeting[3] = {0x05, 0x01, 0x00};
        if (::send(sock, greeting, 3, 0) == 3) {
          char reply[2] = {0, 0};
          const int n = ::recv(sock, reply, 2, MSG_WAITALL);
          if (n == 2 && reply[0] == 0x05 && reply[1] == 0x00) {
            ::closesocket(sock);
            return true;
          }
        }
      }
      ::closesocket(sock);
    }
    ::Sleep(200);
  }
  return false;
}

void CoreRunner::TerminateManagedProcess(HANDLE* proc, DWORD* pid,
                                         bool graceful_ctrl_break) const {
  if (*proc == nullptr) {
    *pid = 0;
    return;
  }
  if (IsProcessRunning(*proc)) {
    if (graceful_ctrl_break && *pid != 0) {
      ::FreeConsole();
      if (::AttachConsole(*pid)) {
        ::SetConsoleCtrlHandler(nullptr, TRUE);
        ::GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, *pid);
        ::FreeConsole();
        ::SetConsoleCtrlHandler(nullptr, FALSE);
      }
      if (::WaitForSingleObject(*proc, 2000) == WAIT_TIMEOUT) {
        ::TerminateProcess(*proc, 1);
        ::WaitForSingleObject(*proc, 1000);
      }
    } else {
      ::TerminateProcess(*proc, 1);
      ::WaitForSingleObject(*proc, 1000);
    }
  }
  ::CloseHandle(*proc);
  *proc = nullptr;
  *pid = 0;
}

void CoreRunner::StopProcessesLocked() {
  StopWatchdog();
  TerminateManagedProcess(&singbox_proc_, &singbox_pid_, true);
  TerminateManagedProcess(&upstream_proc_, &upstream_pid_, false);
}

void CoreRunner::StartWatchdogLocked() {
  StopWatchdog();
  if (watchdog_stop_event_ != nullptr) {
    ::ResetEvent(watchdog_stop_event_);
  }
  auto entry = [](LPVOID param) -> DWORD {
    reinterpret_cast<CoreRunner*>(param)->WatchdogLoop();
    return 0;
  };
  watchdog_thread_ = ::CreateThread(nullptr, 0, entry, this, 0, nullptr);
}

void CoreRunner::StopWatchdog() {
  if (watchdog_stop_event_ != nullptr) {
    ::SetEvent(watchdog_stop_event_);
  }
  if (watchdog_thread_ != nullptr) {
    if (::GetCurrentThreadId() != ::GetThreadId(watchdog_thread_)) {
      ::WaitForSingleObject(watchdog_thread_, 2000);
    }
    ::CloseHandle(watchdog_thread_);
    watchdog_thread_ = nullptr;
  }
}

void CoreRunner::WatchdogLoop() {
  while (watchdog_stop_event_ != nullptr &&
         ::WaitForSingleObject(watchdog_stop_event_, 1000) == WAIT_TIMEOUT) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (status_.status != "connected") {
      break;
    }
    const bool singbox_ok = IsProcessRunning(singbox_proc_);
    const bool upstream_needed = status_.engine_key != "emergency_nodes";
    const bool upstream_ok = !upstream_needed || IsProcessRunning(upstream_proc_);
    if (!singbox_ok || !upstream_ok) {
      TerminateManagedProcess(&singbox_proc_, &singbox_pid_, true);
      TerminateManagedProcess(&upstream_proc_, &upstream_pid_, false);
      FlushWindowsDnsCache();
      status_.status = "error";
      status_.error_code = "HANDSHAKE_TIMEOUT";
      connected_tick_ms_ = 0;
      break;
    }
  }
}

void CoreRunner::OnPowerResume() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (status_.status == "connected") {
    const bool singbox_ok = IsProcessRunning(singbox_proc_);
    const bool upstream_needed = status_.engine_key != "emergency_nodes";
    const bool upstream_ok = !upstream_needed || IsProcessRunning(upstream_proc_);
    if (!singbox_ok || !upstream_ok) {
      TerminateManagedProcess(&singbox_proc_, &singbox_pid_, true);
      TerminateManagedProcess(&upstream_proc_, &upstream_pid_, false);
      FlushWindowsDnsCache();
      status_.status = "error";
      status_.error_code = "NETWORK_UNAVAILABLE";
      connected_tick_ms_ = 0;
    }
  }
}

void CoreRunner::StopAll() {
  std::lock_guard<std::mutex> lock(mutex_);
  StopProcessesLocked();
  FlushWindowsDnsCache();
  status_.status = "idle";
  status_.engine_key.clear();
  status_.error_code.clear();
  status_.reconnecting = false;
  status_.socks_port = 0;
  status_.uptime_seconds = 0;
  connected_tick_ms_ = 0;
}

std::string CoreRunner::BuildResponse(bool ok,
                                      const ServiceStatusSnapshot& snap,
                                      const std::string& message) {
  JsonValue res;
  res.type = JsonValue::Type::kObject;
  res.object_value["ok"] = {JsonValue::Type::kBool, ok};
  res.object_value["status"] = {JsonValue::Type::kString, false, 0, snap.status};
  res.object_value["serviceMode"] = {JsonValue::Type::kBool, snap.service_mode};
  res.object_value["reconnecting"] = {JsonValue::Type::kBool, snap.reconnecting};
  res.object_value["uptimeSec"] = {JsonValue::Type::kInt, false, snap.uptime_seconds};
  res.object_value["socksPort"] = {JsonValue::Type::kInt, false, snap.socks_port};
  if (!snap.engine_key.empty()) {
    res.object_value["engineKey"] = {JsonValue::Type::kString, false, 0, snap.engine_key};
  }
  if (!snap.error_code.empty()) {
    res.object_value["errorCode"] = {JsonValue::Type::kString, false, 0, snap.error_code};
  }
  if (!message.empty()) {
    res.object_value["message"] = {JsonValue::Type::kString, false, 0, message};
  }
  return SerializeJson(res);
}

}  // namespace azadi::service
