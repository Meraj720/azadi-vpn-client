#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <netioapi.h>
#include <fwpmu.h>
#include <shlobj.h>
#include <tlhelp32.h>

#include "core_runner.h"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cwctype>
#include <utility>

namespace azadi::service {

struct StderrRingBuffer {
  std::mutex mu;
  std::string tail;

  void Append(const char* data, size_t len) {
    std::lock_guard<std::mutex> lk(mu);
    tail.append(data, len);
    constexpr size_t kMaxKeep = 2048;
    if (tail.size() > kMaxKeep) {
      tail.erase(0, tail.size() - kMaxKeep);
    }
  }

  std::string CopyTail() {
    std::lock_guard<std::mutex> lk(mu);
    return tail;
  }
};

namespace {

std::wstring Utf8ToWide(const std::string& utf8);
std::string WideToUtf8(const std::wstring& wide);

// {8A6A4E1B-3B3C-4B28-9E2E-0C4B7A4519A1}
constexpr GUID kAzadiKillSwitchSubLayerKey = {
    0x8a6a4e1b,
    0x3b3c,
    0x4b28,
    {0x9e, 0x2e, 0x0c, 0x4b, 0x7a, 0x45, 0x19, 0xa1}};

bool AddWfpFilter(HANDLE engine, const GUID& layer_key, FWP_ACTION_TYPE action,
                  UINT8 weight_val, FWPM_FILTER_CONDITION0* conds,
                  UINT32 cond_count, std::vector<uint64_t>* out_ids) {
  FWPM_FILTER0 filter{};
  filter.layerKey = layer_key;
  filter.subLayerKey = kAzadiKillSwitchSubLayerKey;
  filter.displayData.name = const_cast<wchar_t*>(L"Azadi VPN Kill Switch");
  filter.action.type = action;
  filter.weight.type = FWP_UINT8;
  filter.weight.uint8 = weight_val;
  filter.numFilterConditions = cond_count;
  filter.filterCondition = conds;
  UINT64 filter_id = 0;
  if (::FwpmFilterAdd0(engine, &filter, nullptr, &filter_id) != ERROR_SUCCESS) {
    return false;
  }
  if (out_ids != nullptr) {
    out_ids->push_back(static_cast<uint64_t>(filter_id));
  }
  return true;
}

bool AddWfpAppPermitFilter(HANDLE engine, const std::wstring& exe_path,
                           std::vector<uint64_t>* out_ids) {
  if (exe_path.empty()) return false;
  const DWORD attrs = ::GetFileAttributesW(exe_path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return false;
  }
  FWP_BYTE_BLOB* app_id = nullptr;
  if (::FwpmGetAppIdFromFileName0(exe_path.c_str(), &app_id) != ERROR_SUCCESS ||
      app_id == nullptr) {
    return false;
  }
  FWPM_FILTER_CONDITION0 cond{};
  cond.fieldKey = FWPM_CONDITION_ALE_APP_ID;
  cond.matchType = FWP_MATCH_EQUAL;
  cond.conditionValue.type = FWP_BYTE_BLOB_TYPE;
  cond.conditionValue.byteBlob = app_id;
  const bool ok_v4 = AddWfpFilter(engine, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                                  FWP_ACTION_PERMIT, 13, &cond, 1, out_ids);
  const bool ok_v6 = AddWfpFilter(engine, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                                  FWP_ACTION_PERMIT, 13, &cond, 1, out_ids);
  ::FwpmFreeMemory0(reinterpret_cast<void**>(&app_id));
  return ok_v4 && ok_v6;
}

bool AddWfpDhcpPermitFilter(HANDLE engine, const GUID& layer_key, UINT16 port,
                            std::vector<uint64_t>* out_ids) {
  FWPM_FILTER_CONDITION0 conds[2]{};
  conds[0].fieldKey = FWPM_CONDITION_IP_PROTOCOL;
  conds[0].matchType = FWP_MATCH_EQUAL;
  conds[0].conditionValue.type = FWP_UINT8;
  conds[0].conditionValue.uint8 = IPPROTO_UDP;
  conds[1].fieldKey = FWPM_CONDITION_IP_REMOTE_PORT;
  conds[1].matchType = FWP_MATCH_EQUAL;
  conds[1].conditionValue.type = FWP_UINT16;
  conds[1].conditionValue.uint16 = port;
  return AddWfpFilter(engine, layer_key, FWP_ACTION_PERMIT, 14, conds, 2, out_ids);
}

std::string ScrubDiagnosticText(const std::string& input) {
  std::string out = input;
  // Redact Windows user profile folder names (e.g. C:\Users\<name>\ -> C:\Users\<user>\)
  for (const char* marker : {"\\Users\\", "\\users\\", "/Users/"}) {
    size_t pos = 0;
    const size_t mlen = ::strlen(marker);
    while ((pos = out.find(marker, pos)) != std::string::npos) {
      const size_t start = pos + mlen;
      size_t end = start;
      while (end < out.size() && out[end] != '\\' && out[end] != '/' &&
             out[end] != ' ' && out[end] != '"' && out[end] != '\'') {
        ++end;
      }
      if (end > start) {
        out.replace(start, end - start, "<user>");
      }
      pos = start + 6;
    }
  }
  // Mask non-loopback IPv4 literals so client/edge IPs are never logged raw.
  std::string masked;
  masked.reserve(out.size());
  size_t i = 0;
  while (i < out.size()) {
    if (std::isdigit(static_cast<unsigned char>(out[i]))) {
      size_t j = i;
      int dots = 0;
      int seg_len = 0;
      bool valid = true;
      while (j < out.size()) {
        const unsigned char ch = static_cast<unsigned char>(out[j]);
        if (std::isdigit(ch)) {
          if (++seg_len > 3) {
            valid = false;
            break;
          }
        } else if (ch == '.') {
          if (seg_len == 0 || ++dots > 3) {
            valid = false;
            break;
          }
          seg_len = 0;
        } else {
          break;
        }
        ++j;
      }
      if (valid && dots == 3 && seg_len > 0) {
        const std::string token = out.substr(i, j - i);
        if (token.rfind("127.", 0) == 0 || token.rfind("172.19.", 0) == 0 ||
            token == "0.0.0.0" || token == "1.1.1.1" || token == "8.8.8.8" ||
            token == "9.9.9.9" || token == "185.51.200.2") {
          masked.append(token);
        } else {
          masked.append("<redacted-ip>");
        }
        i = j;
        continue;
      }
    }
    masked.push_back(out[i]);
    ++i;
  }
  return masked;
}

std::string ExtractLastNonEmptyLine(const std::string& raw) {
  std::string last;
  size_t pos = 0;
  while (pos < raw.size()) {
    size_t nl = raw.find_first_of("\r\n", pos);
    if (nl == std::string::npos) nl = raw.size();
    std::string line = raw.substr(pos, nl - pos);
    while (!line.empty() && (line.back() == ' ' || line.back() == '\t')) {
      line.pop_back();
    }
    size_t lead = 0;
    while (lead < line.size() && (line[lead] == ' ' || line[lead] == '\t')) {
      ++lead;
    }
    if (lead < line.size()) {
      last = line.substr(lead);
    }
    pos = nl + 1;
  }
  if (last.size() > 260) {
    last = last.substr(last.size() - 260);
  }
  return ScrubDiagnosticText(last);
}

std::string BasenameOfPathUtf8(const std::string& path) {
  std::string clean = path;
  if (clean.size() >= 2 && clean.front() == '"' && clean.back() == '"') {
    clean = clean.substr(1, clean.size() - 2);
  }
  const size_t slash = clean.find_last_of("\\/");
  return slash == std::string::npos ? clean : clean.substr(slash + 1);
}

std::string SummarizeSafeCommandFlags(const std::wstring& cmd_line) {
  const std::string utf8 = WideToUtf8(cmd_line);
  std::vector<std::string> tokens;
  std::string cur;
  bool in_quotes = false;
  for (const char c : utf8) {
    if (c == '"') {
      in_quotes = !in_quotes;
      continue;
    }
    if (!in_quotes && (c == ' ' || c == '\t')) {
      if (!cur.empty()) {
        tokens.push_back(cur);
        cur.clear();
      }
    } else {
      cur.push_back(c);
    }
  }
  if (!cur.empty()) tokens.push_back(cur);
  if (tokens.empty()) return "";

  std::string out = BasenameOfPathUtf8(tokens[0]);
  for (size_t i = 1; i < tokens.size(); ++i) {
    out.push_back(' ');
    const std::string& prev = tokens[i - 1];
    if (prev == "--config" || prev == "-c" || prev == "-D") {
      out.append(BasenameOfPathUtf8(tokens[i]));
    } else if (prev == "--upstream") {
      out.append("<upstream>");
    } else {
      out.append(ScrubDiagnosticText(tokens[i]));
    }
  }
  return out;
}

void PopulateSelfBinaryMetadata(ServiceStatusSnapshot* snap) {
  wchar_t buf[MAX_PATH * 2] = {};
  const DWORD len = ::GetModuleFileNameW(nullptr, buf, static_cast<DWORD>(std::size(buf)));
  if (len > 0) {
    const std::wstring exe_path(buf, len);
    snap->service_exe_path = WideToUtf8(exe_path);
    WIN32_FILE_ATTRIBUTE_DATA fad{};
    if (::GetFileAttributesExW(exe_path.c_str(), GetFileExInfoStandard, &fad)) {
      snap->service_file_size =
          (static_cast<int64_t>(fad.nFileSizeHigh) << 32) |
          static_cast<int64_t>(fad.nFileSizeLow);
      const uint64_t ft =
          (static_cast<uint64_t>(fad.ftLastWriteTime.dwHighDateTime) << 32) |
          static_cast<uint64_t>(fad.ftLastWriteTime.dwLowDateTime);
      constexpr uint64_t kEpochDiff100ns = 116444736000000000ULL;
      if (ft > kEpochDiff100ns) {
        snap->service_mtime_ms =
            static_cast<int64_t>((ft - kEpochDiff100ns) / 10000ULL);
      }
    }
  }
}

struct StderrReaderArgs {
  HANDLE pipe_read = nullptr;
  std::shared_ptr<StderrRingBuffer> buffer;
};

DWORD WINAPI StderrReaderThreadProc(LPVOID param) {
  std::unique_ptr<StderrReaderArgs> args(
      reinterpret_cast<StderrReaderArgs*>(param));
  if (!args || args->pipe_read == nullptr || !args->buffer) {
    return 0;
  }
  char chunk[512];
  DWORD bytes_read = 0;
  while (::ReadFile(args->pipe_read, chunk, sizeof(chunk), &bytes_read, nullptr) &&
         bytes_read > 0) {
    args->buffer->Append(chunk, static_cast<size_t>(bytes_read));
  }
  ::CloseHandle(args->pipe_read);
  return 0;
}

std::string FormatFailureDiagnostic(const std::string& cmd_summary,
                                    HANDLE proc,
                                    const std::shared_ptr<StderrRingBuffer>& buf,
                                    const std::string& reason,
                                    int64_t elapsed_ms = -1,
                                    int timeout_ms = -1) {
  std::string exit_part = "running/timeout";
  if (proc != nullptr) {
    DWORD code = 0;
    if (::GetExitCodeProcess(proc, &code) && code != STILL_ACTIVE) {
      exit_part = std::to_string(code);
    }
  }
  std::string stderr_line;
  if (buf) {
    stderr_line = ExtractLastNonEmptyLine(buf->CopyTail());
  }
  std::string out = reason;
  if (!cmd_summary.empty()) {
    out += " | cmd=[" + cmd_summary + "]";
  }
  out += " | exitCode=" + exit_part;
  if (elapsed_ms >= 0) {
    out += " | elapsed=" + std::to_string(elapsed_ms) + "ms";
    if (timeout_ms > 0) {
      out += "/" + std::to_string(timeout_ms) + "ms";
    }
  }
  if (!stderr_line.empty()) {
    out += " | stderr=" + stderr_line;
  }
  return out;
}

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
  return key == "aether_masque" || key == "aether_wg" ||
         key == "global_reality" || key == "emergency_nodes";
}

bool IsDirectSingBoxEngine(const std::string& key) {
  return key == "global_reality" || key == "emergency_nodes";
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

std::string ToLowerAscii(const std::string& s) {
  std::string out;
  out.reserve(s.size());
  for (const unsigned char c : s) {
    out.push_back(static_cast<char>(std::tolower(c)));
  }
  return out;
}

bool IsSafeProcessName(const std::string& raw, std::string* normalized_out) {
  if (raw.size() < 5 || raw.size() > 128) return false;
  if (!std::isalnum(static_cast<unsigned char>(raw.front()))) return false;
  if (raw.find("..") != std::string::npos) return false;
  for (const unsigned char c : raw) {
    if (!(std::isalnum(c) || c == '_' || c == '-' || c == '.')) {
      return false;
    }
  }
  const std::string lower = ToLowerAscii(raw);
  if (lower.size() < 5 || lower.rfind(".exe") != lower.size() - 4) {
    return false;
  }
  if (lower == "aether.exe" || lower == "azadivpnservice.exe" ||
      lower == "sing-box.exe") {
    return false;
  }
  *normalized_out = raw.substr(0, raw.size() - 4) + ".exe";
  return true;
}

bool IsSafeDomainRule(const std::string& raw, std::string* normalized_out) {
  if (raw.size() < 2 || raw.size() > 253) return false;
  const std::string lower = ToLowerAscii(raw);
  const bool has_leading_dot = lower.front() == '.';
  const std::string body = has_leading_dot ? lower.substr(1) : lower;
  if (body.empty() || body.front() == '.' || body.back() == '.') {
    return false;
  }

  std::vector<std::string> labels;
  size_t pos = 0;
  while (pos < body.size()) {
    const size_t dot = body.find('.', pos);
    const std::string label =
        dot == std::string::npos ? body.substr(pos) : body.substr(pos, dot - pos);
    if (label.empty() || label.size() > 63) return false;
    if (!std::isalnum(static_cast<unsigned char>(label.front())) ||
        !std::isalnum(static_cast<unsigned char>(label.back()))) {
      return false;
    }
    for (const unsigned char c : label) {
      if (!(std::isalnum(c) || c == '-')) {
        return false;
      }
    }
    labels.push_back(label);
    if (dot == std::string::npos) break;
    pos = dot + 1;
  }
  if (labels.empty() || (!has_leading_dot && labels.size() < 2)) {
    return false;
  }
  bool last_has_alpha = false;
  for (const unsigned char c : labels.back()) {
    if (std::isalpha(c)) {
      last_has_alpha = true;
      break;
    }
  }
  if (!last_has_alpha) return false;
  *normalized_out = lower;
  return true;
}

bool IsSafeIpCidrRule(const std::string& raw, std::string* out_cidr) {
  if (raw.empty() || raw.size() > 22) return false;
  const size_t slash = raw.find('/');
  const std::string ip_part =
      slash == std::string::npos ? raw : raw.substr(0, slash);
  if (ip_part.empty() || ip_part.size() > 15) return false;
  for (const unsigned char c : ip_part) {
    if (!(std::isdigit(c) || c == '.')) return false;
  }

  in_addr addr{};
  if (::inet_pton(AF_INET, ip_part.c_str(), &addr) != 1) {
    return false;
  }

  if (slash == std::string::npos) {
    *out_cidr = ip_part + "/32";
    return true;
  }

  const std::string prefix_part = raw.substr(slash + 1);
  if (prefix_part.empty() || prefix_part.size() > 2) return false;
  int prefix = 0;
  for (const unsigned char c : prefix_part) {
    if (!std::isdigit(c)) return false;
    prefix = prefix * 10 + (c - '0');
  }
  if (prefix < 0 || prefix > 32) return false;
  *out_cidr = ip_part + "/" + std::to_string(prefix);
  return true;
}

SplitTunnelingConfig ParseSplitTunnelingConfig(const JsonValue& req) {
  SplitTunnelingConfig cfg;
  cfg.enabled = req.GetBool("splitTunnelingEnabled", false);
  if (!cfg.enabled) return cfg;

  cfg.only_mode = (req.GetString("splitTunnelingMode") == "only");
  cfg.exclude_lan = req.GetBool("splitTunnelingExcludeLan", true);

  if (const JsonValue* apps = req.Get("splitTunnelingApps");
      apps != nullptr && apps->type == JsonValue::Type::kArray) {
    for (const auto& item : apps->array_value) {
      if (item.type != JsonValue::Type::kString) continue;
      std::string normalized;
      if (IsSafeProcessName(item.string_value, &normalized)) {
        cfg.apps.push_back(normalized);
        if (cfg.apps.size() >= 128) break;
      }
    }
  }
  if (const JsonValue* domains = req.Get("splitTunnelingDomains");
      domains != nullptr && domains->type == JsonValue::Type::kArray) {
    for (const auto& item : domains->array_value) {
      if (item.type != JsonValue::Type::kString) continue;
      std::string normalized;
      if (IsSafeDomainRule(item.string_value, &normalized)) {
        cfg.domains.push_back(normalized);
        if (cfg.domains.size() >= 256) break;
      }
    }
  }
  if (const JsonValue* ips = req.Get("splitTunnelingIps");
      ips != nullptr && ips->type == JsonValue::Type::kArray) {
    for (const auto& item : ips->array_value) {
      if (item.type != JsonValue::Type::kString) continue;
      std::string normalized;
      if (IsSafeIpCidrRule(item.string_value, &normalized)) {
        cfg.ips.push_back(normalized);
        if (cfg.ips.size() >= 256) break;
      }
    }
  }
  return cfg;
}

JsonValue MakeStringArray(const std::vector<std::string>& items) {
  JsonValue arr;
  arr.type = JsonValue::Type::kArray;
  for (const auto& item : items) {
    arr.array_value.push_back({JsonValue::Type::kString, false, 0, item});
  }
  return arr;
}

bool IsValidCountryCode(const std::string& s) {
  if (s.size() == 2) {
    return std::isupper(static_cast<unsigned char>(s[0])) &&
           std::isupper(static_cast<unsigned char>(s[1]));
  }
  if (s.size() == 3 && s[0] == '!') {
    return std::isupper(static_cast<unsigned char>(s[1])) &&
           std::isupper(static_cast<unsigned char>(s[2]));
  }
  return false;
}

std::string SanitizeFragmentSpec(const std::string& s,
                                 const std::string& fallback) {
  if (s.empty() || s.size() > 16) return fallback;
  size_t dash_count = 0;
  for (size_t i = 0; i < s.size(); ++i) {
    const unsigned char c = static_cast<unsigned char>(s[i]);
    if (c == '-') {
      if (i == 0 || i + 1 >= s.size() || ++dash_count > 1) return fallback;
    } else if (!std::isdigit(c)) {
      return fallback;
    }
  }
  return s;
}

std::string SanitizeMasqueSni(const std::string& s,
                              const std::string& fallback) {
  if (s.empty() || s.size() > 512) return fallback;
  std::string normalized;
  size_t pos = 0;
  while (pos <= s.size()) {
    size_t comma = s.find(',', pos);
    if (comma == std::string::npos) comma = s.size();
    size_t start = pos;
    size_t end = comma;
    while (start < end && (s[start] == ' ' || s[start] == '\t')) ++start;
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t')) --end;
    if (start >= end || (end - start) > 253) return fallback;
    const std::string token = s.substr(start, end - start);
    if (!std::isalnum(static_cast<unsigned char>(token.front())) ||
        !std::isalnum(static_cast<unsigned char>(token.back()))) {
      return fallback;
    }
    for (size_t i = 0; i < token.size(); ++i) {
      const unsigned char c = static_cast<unsigned char>(token[i]);
      if (!(std::isalnum(c) || c == '.' || c == '_' || c == '-')) {
        return fallback;
      }
      if (c == '.' && i + 1 < token.size() && token[i + 1] == '.') {
        return fallback;
      }
    }
    if (!normalized.empty()) normalized.push_back(',');
    normalized.append(token);
    if (comma == s.size()) break;
    pos = comma + 1;
  }
  return normalized.empty() ? fallback : normalized;
}

bool IsSafeUpstreamUrl(const std::string& s) {
  if (s.empty() || s.size() > 256) return false;
  const bool valid_scheme = s.rfind("socks5://", 0) == 0 ||
                            s.rfind("http://", 0) == 0 ||
                            s.rfind("https://", 0) == 0;
  if (!valid_scheme) return false;
  for (const unsigned char c : s) {
    if (c <= 0x20 || c >= 0x7F || c == '"' || c == '\'' || c == ';') {
      return false;
    }
  }
  return true;
}

std::string AllowlistOrDefault(const std::string& val,
                               const std::vector<const char*>& allowed,
                               const std::string& fallback) {
  for (const char* item : allowed) {
    if (val == item) return val;
  }
  return fallback;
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

bool IsLoopbackOrUnspecifiedHost(const std::string& server) {
  std::string lower;
  lower.reserve(server.size());
  for (const unsigned char c : server) {
    lower.push_back(static_cast<char>(std::tolower(c)));
  }
  if (lower == "localhost" || lower == "localhost.localdomain" ||
      lower == "0.0.0.0" || lower == "::1" || lower == "[::1]" ||
      lower == "::" || lower == "[::]" || lower == "127.0.0.1" ||
      lower.rfind("127.", 0) == 0 || lower.rfind("::ffff:127.", 0) == 0) {
    return true;
  }
  static constexpr const char kDotLocalhost[] = ".localhost";
  const size_t suffix_len = sizeof(kDotLocalhost) - 1;
  if (lower.size() > suffix_len &&
      lower.rfind(kDotLocalhost) == lower.size() - suffix_len) {
    return true;
  }
  return false;
}

bool ValidateEmergencyOutbound(const JsonValue* obj) {
  if (obj == nullptr || obj->type != JsonValue::Type::kObject) {
    return false;
  }
  // Never allow indirect chaining to other internal/local outbounds.
  if (obj->object_value.find("detour") != obj->object_value.end()) {
    return false;
  }
  const std::string type = obj->GetString("type");
  const bool allowed_type = type == "vless" || type == "hysteria2" ||
                            type == "trojan" || type == "vmess" ||
                            type == "shadowsocks" || type == "tuic";
  if (!allowed_type) {
    return false;
  }
  const std::string server = obj->GetString("server");
  if (server.empty() || server.size() > 255) {
    return false;
  }
  for (const unsigned char c : server) {
    if (c <= 0x20 || c >= 0x7F || std::isspace(c)) {
      return false;
    }
  }
  if (IsLoopbackOrUnspecifiedHost(server)) {
    return false;
  }
  const int64_t port = obj->GetInt("server_port", 0);
  return port >= 1 && port <= 65535;
}

bool IsTcpBasedOutbound(const JsonValue* obj) {
  if (obj == nullptr || obj->type != JsonValue::Type::kObject) {
    return false;
  }
  const std::string type = ToLowerAscii(obj->GetString("type"));
  return type == "vless" || type == "vmess" || type == "trojan" ||
         type == "shadowsocks" || type == "http";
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

std::wstring ToLowerWide(const std::wstring& s) {
  std::wstring out = s;
  for (wchar_t& ch : out) {
    ch = static_cast<wchar_t>(::towlower(ch));
  }
  return out;
}

bool StartsWithIgnoreCase(const std::wstring& value,
                          const std::wstring& prefix) {
  if (prefix.empty() || value.size() < prefix.size()) return false;
  return ToLowerWide(value.substr(0, prefix.size())) == ToLowerWide(prefix);
}

bool IsManagedCoreImageName(const wchar_t* exe_file) {
  if (exe_file == nullptr) return false;
  const std::wstring lower = ToLowerWide(exe_file);
  return lower == L"aether.exe" || lower == L"sing-box.exe";
}

bool IsLoopbackPortAvailable(int port) {
  if (port < 1024 || port > 65535) return false;
  SOCKET sock = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) return false;
  BOOL exclusive = TRUE;
  ::setsockopt(sock, SOL_SOCKET, SO_EXCLUSIVEADDRUSE,
               reinterpret_cast<const char*>(&exclusive), sizeof(exclusive));
  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = ::htonl(INADDR_LOOPBACK);
  addr.sin_port = ::htons(static_cast<u_short>(port));
  const bool ok =
      (::bind(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);
  ::closesocket(sock);
  return ok;
}

int AllocateEphemeralLoopbackPort() {
  SOCKET sock = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) return 0;
  BOOL exclusive = TRUE;
  ::setsockopt(sock, SOL_SOCKET, SO_EXCLUSIVEADDRUSE,
               reinterpret_cast<const char*>(&exclusive), sizeof(exclusive));
  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = ::htonl(INADDR_LOOPBACK);
  addr.sin_port = 0;
  int port = 0;
  if (::bind(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0) {
    int len = sizeof(addr);
    if (::getsockname(sock, reinterpret_cast<sockaddr*>(&addr), &len) == 0) {
      port = static_cast<int>(::ntohs(addr.sin_port));
    }
  }
  ::closesocket(sock);
  return port;
}

HANDLE CreateKillOnCloseJob() {
  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (job != nullptr) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
    jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    ::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &jeli,
                              sizeof(jeli));
  }
  return job;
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
                           HANDLE* out_proc, DWORD* out_pid,
                           std::shared_ptr<StderrRingBuffer>* out_buf,
                           HANDLE* out_reader_thread) {
  SECURITY_ATTRIBUTES nul_sa{};
  nul_sa.nLength = sizeof(nul_sa);
  nul_sa.bInheritHandle = TRUE;
  HANDLE nul_in = ::CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                &nul_sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  HANDLE pipe_read = nullptr;
  HANDLE pipe_write = nullptr;
  if (!::CreatePipe(&pipe_read, &pipe_write, &nul_sa, 0)) {
    pipe_read = nullptr;
    pipe_write = nullptr;
  } else {
    ::SetHandleInformation(pipe_read, HANDLE_FLAG_INHERIT, 0);
  }
  HANDLE nul_out = INVALID_HANDLE_VALUE;
  if (pipe_write == nullptr) {
    nul_out = ::CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                            &nul_sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  }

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
  HANDLE std_sink = pipe_write != nullptr
                        ? pipe_write
                        : (nul_out != INVALID_HANDLE_VALUE ? nul_out : nullptr);
  si.hStdOutput = std_sink;
  si.hStdError = std_sink;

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
  if (pipe_write != nullptr) ::CloseHandle(pipe_write);

  if (!ok) {
    if (pipe_read != nullptr) ::CloseHandle(pipe_read);
    return false;
  }

  if (pipe_read != nullptr) {
    auto buf = std::make_shared<StderrRingBuffer>();
    StderrReaderArgs* args = new StderrReaderArgs{pipe_read, buf};
    HANDLE reader_h = ::CreateThread(nullptr, 0, StderrReaderThreadProc, args, 0, nullptr);
    if (reader_h != nullptr) {
      if (out_buf != nullptr) *out_buf = buf;
      if (out_reader_thread != nullptr) {
        *out_reader_thread = reader_h;
      } else {
        ::CloseHandle(reader_h);
      }
    } else {
      delete args;
      ::CloseHandle(pipe_read);
    }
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
}

bool CoreRunner::Initialize() {
  shutting_down_.store(false);
  exe_dir_ = GetExecutableDir();
  cores_dir_ = exe_dir_ + L"\\cores";
  runtime_dir_ = CreateRuntimeDir(running_as_scm_service_);

  // Guarantee a strictly clean Disconnected baseline on every service boot
  // (including Windows Fast Startup / post-crash restarts) before serving IPC.
  status_ = ServiceStatusSnapshot{};
  status_.status = "idle";
  status_.service_mode = running_as_scm_service_;
  connected_tick_ms_ = 0;
  kill_switch_armed_ = false;
  kill_switch_active_ = false;
  PopulateSelfBinaryMetadata(&status_);

  WSADATA wsa{};
  ::WSAStartup(MAKEWORD(2, 2), &wsa);

  watchdog_stop_event_ = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  CleanupOrphanedCoresLocked();
  CleanupStaleWfpSubLayerLocked();
  FlushWindowsDnsCache();
  return true;
}

void CoreRunner::RequestShutdown() {
  shutting_down_.store(true);
}

int CoreRunner::ResolveAvailableLoopbackPort(int preferred_port,
                                             int exclude_port) const {
  const int clamped = std::clamp(preferred_port, 1024, 65535);
  for (int offset = 0; offset < 32; ++offset) {
    const int candidate = clamped + offset;
    if (candidate > 65535) break;
    if (candidate == exclude_port) continue;
    if (IsLoopbackPortAvailable(candidate)) {
      return candidate;
    }
  }
  for (int attempt = 0; attempt < 8; ++attempt) {
    const int ephem = AllocateEphemeralLoopbackPort();
    if (ephem >= 1024 && ephem != exclude_port) {
      return ephem;
    }
  }
  return clamped;
}

void CoreRunner::CleanupOrphanedCoresLocked(DWORD exclude_pid_1,
                                            DWORD exclude_pid_2) const {
  if (cores_dir_.empty()) return;
  HANDLE snap = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return;

  const DWORD self_pid = ::GetCurrentProcessId();
  const std::wstring cores_prefix = cores_dir_ + L"\\";

  PROCESSENTRY32W pe{};
  pe.dwSize = sizeof(pe);
  if (::Process32FirstW(snap, &pe)) {
    do {
      if (pe.th32ProcessID == 0 || pe.th32ProcessID == self_pid ||
          pe.th32ProcessID == exclude_pid_1 ||
          pe.th32ProcessID == exclude_pid_2 ||
          (exclude_pid_1 != 0 && pe.th32ParentProcessID == exclude_pid_1) ||
          (exclude_pid_2 != 0 && pe.th32ParentProcessID == exclude_pid_2)) {
        continue;
      }
      if (!IsManagedCoreImageName(pe.szExeFile)) {
        continue;
      }
      HANDLE proc = ::OpenProcess(
          PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | SYNCHRONIZE,
          FALSE, pe.th32ProcessID);
      if (proc == nullptr) continue;

      wchar_t image_path[MAX_PATH * 2] = {};
      DWORD path_len = static_cast<DWORD>(std::size(image_path));
      if (::QueryFullProcessImageNameW(proc, 0, image_path, &path_len) &&
          path_len > 0) {
        const std::wstring full_path(image_path, path_len);
        if (StartsWithIgnoreCase(full_path, cores_prefix)) {
          ::TerminateProcess(proc, 1);
          ::WaitForSingleObject(proc, 1500);
        }
      }
      ::CloseHandle(proc);
    } while (::Process32NextW(snap, &pe));
  }
  ::CloseHandle(snap);
}

std::wstring CoreRunner::ResolveRulesDir(const std::string& custom_rules_dir) const {
  if (!custom_rules_dir.empty() && custom_rules_dir.size() <= MAX_PATH &&
      custom_rules_dir.find("..") == std::string::npos) {
    const std::wstring candidate = Utf8ToWide(custom_rules_dir);
    const std::wstring lower = ToLowerWide(candidate);
    constexpr wchar_t kRequiredSuffix[] = L"\\azadivpn\\rules";
    const size_t suffix_len = (sizeof(kRequiredSuffix) / sizeof(wchar_t)) - 1;
    if (lower.size() > suffix_len &&
        lower.compare(lower.size() - suffix_len, suffix_len, kRequiredSuffix) == 0 &&
        DirExists(candidate) &&
        FileExists(candidate + L"\\geoip-ir.srs") &&
        FileExists(candidate + L"\\geosite-ir.srs")) {
      return candidate;
    }
  }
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

bool CoreRunner::HasQuickReconnectCacheLocked() const {
  if (runtime_dir_.empty()) return false;
  WIN32_FIND_DATAW ffd{};
  const std::wstring pattern = runtime_dir_ + L"\\aether-*-lastconn.toml";
  HANDLE hFind = ::FindFirstFileW(pattern.c_str(), &ffd);
  if (hFind == INVALID_HANDLE_VALUE) return false;
  bool found = false;
  do {
    if ((ffd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 &&
        (ffd.nFileSizeLow > 0 || ffd.nFileSizeHigh > 0)) {
      found = true;
      break;
    }
  } while (::FindNextFileW(hFind, &ffd));
  ::FindClose(hFind);
  return found;
}

int CoreRunner::InvalidateQuickReconnectCacheLocked() const {
  if (runtime_dir_.empty()) return 0;
  WIN32_FIND_DATAW ffd{};
  const std::wstring pattern = runtime_dir_ + L"\\aether-*-lastconn.toml";
  HANDLE hFind = ::FindFirstFileW(pattern.c_str(), &ffd);
  if (hFind == INVALID_HANDLE_VALUE) return 0;
  int deleted = 0;
  do {
    if ((ffd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      const std::wstring full = runtime_dir_ + L"\\" + ffd.cFileName;
      if (::DeleteFileW(full.c_str())) {
        ++deleted;
      }
    }
  } while (::FindNextFileW(hFind, &ffd));
  ::FindClose(hFind);
  return deleted;
}

std::string CoreRunner::HandleCommandJson(const std::string& request_json) {
  JsonValue req;
  if (!ParseJson(request_json, &req)) {
    ServiceStatusSnapshot snap;
    return BuildResponse(false, snap, "Invalid JSON payload.");
  }

  const std::string op = req.GetString("op");
  std::vector<HANDLE> detached_watchdogs;
  std::string response;

  {
    std::unique_lock<std::mutex> lock(mutex_);

    if (connected_tick_ms_ > 0 && status_.status == "connected") {
      status_.uptime_seconds = static_cast<int64_t>(
          (::GetTickCount64() - connected_tick_ms_) / 1000ULL);
    } else {
      status_.uptime_seconds = 0;
    }

    if (op == "ping" || op == "status") {
      if (status_.status == "connecting" && upstream_proc_ != nullptr &&
          !IsProcessRunning(upstream_proc_)) {
        status_.last_diagnostic = FormatFailureDiagnostic(
            last_upstream_cmd_summary_, upstream_proc_, upstream_stderr_buf_,
            "Upstream core process exited prematurely during startup.");
        if (HANDLE wd = StopProcessesLocked()) {
          detached_watchdogs.push_back(wd);
        }
        status_.status = "idle";
        status_.error_code = "CORE_UNAVAILABLE";
        status_.socks_port = 0;
      }
      status_.kill_switch_active = kill_switch_active_;
      status_.has_quick_reconnect_cache = HasQuickReconnectCacheLocked();
      response = BuildResponse(true, status_);
    } else if (op == "invalidate_aether_cache") {
      InvalidateQuickReconnectCacheLocked();
      status_.has_quick_reconnect_cache = HasQuickReconnectCacheLocked();
      response = BuildResponse(true, status_);
    } else if (op == "set_kill_switch") {
      const bool enabled = req.GetBool("enabled", false);
      kill_switch_armed_ = enabled;
      if (!enabled) {
        DisengageKillSwitchLocked();
      }
      status_.kill_switch_active = kill_switch_active_;
      response = BuildResponse(true, status_);
    } else if (op == "confirm_tun_ready") {
      kill_switch_armed_ = req.GetBool("killSwitchEnabled", kill_switch_armed_);
      DisengageKillSwitchLocked();
      status_.kill_switch_active = kill_switch_active_;
      response = BuildResponse(true, status_);
    } else if (op == "start_core") {
      if (shutting_down_.load()) {
        response = BuildResponse(false, status_, "Service is shutting down.");
      } else {
        std::string err_code;
        std::string err_msg;
        if (!StartUpstreamCoreLocked(req, &err_code, &err_msg,
                                     &detached_watchdogs)) {
          ServiceStatusSnapshot snap = status_;
          snap.error_code = err_code;
          response = BuildResponse(false, snap, err_msg);
        } else {
          response = BuildResponse(true, status_);
        }
      }
    } else if (op == "activate_tun") {
      if (shutting_down_.load()) {
        response = BuildResponse(false, status_, "Service is shutting down.");
      } else {
        std::string err_code;
        std::string err_msg;
        if (!ActivateTunLocked(req, &err_code, &err_msg, &lock,
                               &detached_watchdogs)) {
          ServiceStatusSnapshot snap = status_;
          snap.error_code = err_code;
          response = BuildResponse(false, snap, err_msg);
        } else {
          response = BuildResponse(true, status_);
        }
      }
    } else if (op == "flush_dns") {
      FlushWindowsDnsCache();
      response = BuildResponse(true, status_);
    } else if (op == "stop") {
      const bool preserve_ks = req.GetBool("preserveKillSwitch", false);
      const bool engage_ks = req.GetBool("engageKillSwitch", false);
      if (preserve_ks && (kill_switch_armed_ || engage_ks || kill_switch_active_)) {
        kill_switch_armed_ = true;
        EngageKillSwitchLocked(false);
      } else {
        kill_switch_armed_ = false;
        DisengageKillSwitchLocked();
      }
      if (HANDLE wd = StopProcessesLocked()) {
        detached_watchdogs.push_back(wd);
      }
      FlushWindowsDnsCache();
      status_.status = "idle";
      status_.engine_key.clear();
      status_.error_code.clear();
      status_.tun_stack.clear();
      status_.reconnecting = false;
      status_.kill_switch_active = kill_switch_active_;
      status_.socks_port = 0;
      status_.clash_api_port = 0;
      status_.uptime_seconds = 0;
      connected_tick_ms_ = 0;
      response = BuildResponse(true, status_);
    } else {
      response = BuildResponse(false, status_, "Unsupported IPC operation.");
    }
  }

  JoinAndCloseWatchdogHandles(&detached_watchdogs);
  return response;
}

bool CoreRunner::StartUpstreamCoreLocked(
    const JsonValue& req, std::string* err_code, std::string* err_msg,
    std::vector<HANDLE>* detached_watchdogs) {
  if (HANDLE wd = StopProcessesLocked()) {
    detached_watchdogs->push_back(wd);
  }

  const std::string engine_key = req.GetString("engineKey");
  if (!IsValidEngineKey(engine_key) || IsDirectSingBoxEngine(engine_key)) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Invalid upstream core engine key.";
    return false;
  }

  const int requested_socks_port = static_cast<int>(req.GetInt("socksPort", 0));
  if (requested_socks_port < 1024 || requested_socks_port > 65535) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Invalid SOCKS5 loopback port.";
    return false;
  }
  const int socks_port = ResolveAvailableLoopbackPort(requested_socks_port);
  const bool async_start = req.GetBool("asyncStart", false);
  const std::string requested_variant = req.GetString("masqueVariant");

  std::string aether_protocol = AllowlistOrDefault(
      req.GetString("aetherProtocol"),
      {"masque_auto", "masque_h3", "masque_h2", "mim", "wireguard"},
      "masque_auto");
  if (engine_key == "aether_wg") {
    aether_protocol = "wireguard";
  }
  const std::string raw_country = req.GetString("exitCountryCode");
  const std::string exit_country =
      IsValidCountryCode(raw_country) ? raw_country : "";
  const std::string scan_mode = AllowlistOrDefault(
      req.GetString("scanMode"),
      {"turbo", "balanced", "thorough", "verified", "ironclad"}, "turbo");
  const bool enable_noize = req.GetBool("enableNoize", true);
  const std::string dpi_noise = enable_noize
      ? AllowlistOrDefault(
            req.GetString("dpiNoise"),
            {"off", "light", "firewall", "balanced", "gfw", "aggressive"},
            "firewall")
      : "off";
  const std::string masque_sni = SanitizeMasqueSni(
      req.GetString("masqueSni"),
      "android.chat.openai.com,openai.com,chatgpt.com,grok.com,nodejs.org,hubspot.com");
  const bool enable_quic_v2_opener = req.GetBool("enableQuicV2Opener", true);
  const bool enable_h2_fallback = req.GetBool("enableH2Fallback", true);
  const bool tls_fragment = req.GetBool("tlsFragmentEnabled", false);
  const std::string frag_size =
      SanitizeFragmentSpec(req.GetString("tlsFragmentSize"), "10-30");
  const std::string frag_delay =
      SanitizeFragmentSpec(req.GetString("tlsFragmentDelay"), "10-20");
  const bool ech_enabled = req.GetBool("echEnabled", false);
  const bool no_quick_reconnect = req.GetBool("noQuickReconnect", false);
  const std::string ip_pref =
      AllowlistOrDefault(req.GetString("ipPreference"), {"v4", "both", "v6"}, "v4");
  const std::string raw_upstream = req.GetString("upstreamProxyUrl");
  const std::string upstream_url =
      IsSafeUpstreamUrl(raw_upstream) ? raw_upstream : "";

  status_.status = "connecting";
  status_.engine_key = engine_key;
  status_.error_code.clear();
  status_.last_diagnostic.clear();
  status_.tun_stack.clear();
  status_.reconnecting = false;
  status_.socks_port = socks_port;
  status_.clash_api_port = 0;

  std::wstring exe_path = cores_dir_ + L"\\aether.exe";
  if (!FileExists(exe_path)) {
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = "Missing cores/aether.exe.";
    return false;
  }

  std::wstring cmd_line;
  const std::string raw_clean_ep = req.GetString("cleanEndpoint");
  const std::wstring clean_ep_wide =
      IsValidEndpointHostPort(raw_clean_ep) ? Utf8ToWide(raw_clean_ep) : L"";
  const std::wstring upstream_flag =
      upstream_url.empty() ? L"" : (L" --upstream \"" + Utf8ToWide(upstream_url) + L"\"");

  const std::string eff_proto = aether_protocol;
  const bool auto_masque =
      (eff_proto == "masque_auto" || eff_proto == "mim");

  enum class MasqueVariant { kQuic, kH2, kH2Frag };
  std::vector<MasqueVariant> variants;
  if (requested_variant == "quic") {
    variants = {MasqueVariant::kQuic};
  } else if (requested_variant == "h2") {
    variants = {enable_h2_fallback ? MasqueVariant::kH2 : MasqueVariant::kQuic};
  } else if (requested_variant == "h2_frag") {
    variants = {enable_h2_fallback ? MasqueVariant::kH2Frag : MasqueVariant::kQuic};
  } else if (!auto_masque) {
    variants = {(eff_proto == "masque_h2" && enable_h2_fallback)
                    ? MasqueVariant::kH2
                    : MasqueVariant::kQuic};
  } else if (!enable_h2_fallback) {
    variants = {MasqueVariant::kQuic};
  } else if (eff_proto == "mim") {
    variants = prefer_masque_h2_
                   ? std::vector<MasqueVariant>{MasqueVariant::kH2, MasqueVariant::kQuic}
                   : std::vector<MasqueVariant>{MasqueVariant::kQuic, MasqueVariant::kH2};
  } else {
    variants = {MasqueVariant::kQuic, MasqueVariant::kH2, MasqueVariant::kH2Frag};
  }

  const std::wstring ip_flag =
      ip_pref == "both" ? L" --dual" : (ip_pref == "v6" ? L" -6" : L" -4");
  const bool has_warm_cache = HasQuickReconnectCacheLocked();
  const bool is_cold_scan = no_quick_reconnect || !has_warm_cache;
  const std::wstring scan_flag =
      (scan_mode == "turbo")
          ? (is_cold_scan ? L" --scan balanced" : L" --turbo")
          : (L" --scan " + Utf8ToWide(scan_mode));

  for (MasqueVariant variant : variants) {
    if (HANDLE wd = StopProcessesLocked()) {
      detached_watchdogs->push_back(wd);
    }
    const int attempt_socks_port =
        ResolveAvailableLoopbackPort(requested_socks_port);
    status_.socks_port = attempt_socks_port;

    const std::string step_proto = eff_proto;
    // Reuse `aether-masque.toml` across MASQUE modes so warm WARP device
    // registrations and cached gateways persist instead of re-registering.
    const std::wstring cfg_tag =
        (step_proto == "masque_auto" || step_proto == "masque_h3" ||
         step_proto == "masque_h2")
            ? L"masque"
            : Utf8ToWide(step_proto);
    const std::wstring cfg = runtime_dir_ + L"\\aether-" + cfg_tag + L".toml";

    const bool use_h2 =
        enable_h2_fallback &&
        ((variant != MasqueVariant::kQuic) || step_proto == "masque_h2");
    const bool use_fragment =
        tls_fragment || (variant == MasqueVariant::kH2Frag);
    const std::string eff_noise =
        !enable_noize
            ? "off"
            : ((variant == MasqueVariant::kH2Frag && dpi_noise == "firewall")
                   ? "gfw"
                   : dpi_noise);

    std::wstring proto_flags;
    if (step_proto == "wireguard") {
      proto_flags = L"--wg";
    } else if (step_proto == "mim") {
      proto_flags = use_h2 ? L"--mim --h2" : L"--mim";
    } else if (step_proto == "masque_h3") {
      proto_flags = L"--masque --h3";
    } else {
      proto_flags = use_h2 ? L"--masque --h2" : L"--masque";
    }

    const std::wstring noize_flag =
        use_h2 ? L"" : (L" --noize " + Utf8ToWide(eff_noise));
    const std::wstring masque_sni_flag =
        (step_proto == "wireguard")
            ? L""
            : (L" --masque-sni " + Utf8ToWide(masque_sni));
    const std::wstring opener_flag =
        (step_proto == "wireguard" || use_h2)
            ? L""
            : (enable_quic_v2_opener ? L" --opener quic-v2" : L" --no-quic-v2");
    const std::wstring frag_flags =
        use_fragment ? (L" --fragment --fragment-size " +
                        Utf8ToWide(frag_size) + L" --fragment-delay " +
                        Utf8ToWide(frag_delay))
                     : L"";
    const std::wstring ech_flags =
        ech_enabled ? L" --ech auto --enable-ech-grease" : L"";
    const std::wstring peer_flag =
        clean_ep_wide.empty()
            ? L""
            : (use_h2 ? L" --h2-peer \"" + clean_ep_wide + L"\""
                      : L" --peer \"" + clean_ep_wide + L"\"");
    const bool is_fast_failover_quic =
        (step_proto == "masque_auto") && !use_h2 && enable_h2_fallback;
    const std::wstring validate_secs =
        is_fast_failover_quic ? L"4" : L"10";
    const std::wstring reconnect_flag =
        (no_quick_reconnect || variant == MasqueVariant::kH2Frag)
            ? (L" --no-quick-reconnect --validate-secs " + validate_secs)
            : (L" --quick-reconnect --validate-secs " + validate_secs);
    const std::wstring startup_flag =
        (step_proto == "wireguard")
            ? L""
            : (is_fast_failover_quic ? L" --startup-secs 8"
                                     : L" --startup-secs 30");

    const std::wstring bind_flag =
        L" --bind 127.0.0.1:" + std::to_wstring(attempt_socks_port);
    const std::string eff_exit_country =
        !exit_country.empty()
            ? exit_country
            : (step_proto == "mim" ? "!IR" : "");
    const std::wstring exit_loc_flag =
        !eff_exit_country.empty()
            ? (L" --exit-loc " + Utf8ToWide(eff_exit_country))
            : L"";

    cmd_line = L"\"" + exe_path + L"\" " + proto_flags + ip_flag +
               scan_flag + noize_flag +
               masque_sni_flag + opener_flag +
               startup_flag + frag_flags + ech_flags + peer_flag +
               bind_flag + exit_loc_flag + upstream_flag +
               L" --config \"" + cfg + L"\"" + reconnect_flag;
    last_upstream_cmd_summary_ = SummarizeSafeCommandFlags(cmd_line);

    const int wait_budget =
        (step_proto == "mim")
            ? 40000
            : (variant == MasqueVariant::kH2Frag
                   ? 40000
                   : (use_h2
                          ? 35000
                          : (step_proto == "wireguard"
                                 ? 32000
                                 : (is_fast_failover_quic
                                        ? (is_cold_scan ? 9000 : 4500)
                                        : 30000))));

    upstream_job_ = CreateKillOnCloseJob();
    if (!LaunchBackgroundChild(exe_path, cmd_line, runtime_dir_, {},
                               upstream_job_, false, &upstream_proc_,
                               &upstream_pid_, &upstream_stderr_buf_,
                               &upstream_stderr_thread_)) {
      status_.last_diagnostic = FormatFailureDiagnostic(
          last_upstream_cmd_summary_, nullptr, upstream_stderr_buf_,
          "Failed to spawn aether.exe");
      if (HANDLE wd = StopProcessesLocked()) {
        detached_watchdogs->push_back(wd);
      }
      continue;
    }
    if (async_start) {
      ::Sleep(150);
      if (IsProcessRunning(upstream_proc_)) {
        prefer_masque_h2_ = use_h2;
        return true;
      }
      status_.last_diagnostic = FormatFailureDiagnostic(
          last_upstream_cmd_summary_, upstream_proc_, upstream_stderr_buf_,
          "aether.exe exited immediately after launch");
      if (HANDLE wd = StopProcessesLocked()) {
        detached_watchdogs->push_back(wd);
      }
      continue;
    }
    if (WaitForLoopbackTcpReady(attempt_socks_port, wait_budget,
                                upstream_proc_)) {
      prefer_masque_h2_ = use_h2;
      return true;
    }
    status_.last_diagnostic = FormatFailureDiagnostic(
        last_upstream_cmd_summary_, upstream_proc_, upstream_stderr_buf_,
        "aether.exe SOCKS5 listener did not become ready in time");
  }
  if (HANDLE wd = StopProcessesLocked()) {
    detached_watchdogs->push_back(wd);
  }
  *err_code = "HANDSHAKE_TIMEOUT";
  *err_msg = status_.last_diagnostic.empty()
                 ? "Core loopback SOCKS5 port did not become ready in time."
                 : status_.last_diagnostic;
  status_.status = "idle";
  return false;
}

bool CoreRunner::ActivateTunLocked(
    const JsonValue& req, std::string* err_code, std::string* err_msg,
    std::unique_lock<std::mutex>* lock,
    std::vector<HANDLE>* detached_watchdogs) {
  std::string missing;
  if (!ValidateCoreBinariesExist(&missing)) {
    if (HANDLE wd = StopProcessesLocked()) {
      detached_watchdogs->push_back(wd);
    }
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

  int socks_port = static_cast<int>(req.GetInt("socksPort", 0));
  const JsonValue* emergency_obj = req.Get("emergencyOutbound");
  if (IsDirectSingBoxEngine(engine_key)) {
    if (HANDLE wd = StopProcessesLocked()) {
      detached_watchdogs->push_back(wd);
    }
    if (!ValidateEmergencyOutbound(emergency_obj)) {
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Invalid direct sing-box outbound payload.";
      status_.status = "idle";
      return false;
    }
  } else {
    if (HANDLE wd = DetachWatchdogLocked()) {
      detached_watchdogs->push_back(wd);
    }
    TerminateManagedJobProcess(&singbox_proc_, &singbox_pid_, &singbox_job_, true);
    CleanupOrphanedCoresLocked(upstream_pid_, 0);
    if (status_.socks_port >= 1024 && status_.socks_port <= 65535 &&
        socks_port != status_.socks_port) {
      socks_port = status_.socks_port;
    }
    if (socks_port < 1024 || socks_port > 65535 ||
        !IsProcessRunning(upstream_proc_)) {
      if (HANDLE wd = StopProcessesLocked()) {
        detached_watchdogs->push_back(wd);
      }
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

  std::string dns_server = req.GetString("dnsServer");
  if (dns_server != "8.8.8.8" && dns_server != "9.9.9.9") {
    dns_server = "1.1.1.1";
  }

  const int requested_clash_port =
      static_cast<int>(req.GetInt("clashApiPort", 18290));
  const int clash_api_port =
      ResolveAvailableLoopbackPort(requested_clash_port, socks_port);

  const std::string requested_stack = req.GetString("tunStack");
  struct TunAttempt {
    std::string stack;
    bool capture_ipv6;
  };
  std::vector<TunAttempt> attempts;
  if (requested_stack == "gvisor") {
    attempts = {{"gvisor", true}, {"gvisor", false}};
  } else if (requested_stack == "mixed") {
    attempts = {{"mixed", true}, {"mixed", false}};
  } else {
    attempts = {{"mixed", true}, {"gvisor", true}, {"gvisor", false}};
  }

  const std::wstring cfg_path = runtime_dir_ + L"\\sing-box-tun.json";
  const std::wstring singbox_exe = cores_dir_ + L"\\sing-box.exe";
  const std::wstring cmd_line = L"\"" + singbox_exe + L"\" run -c \"" +
                                cfg_path + L"\" -D \"" + runtime_dir_ + L"\"";
  last_singbox_cmd_summary_ = SummarizeSafeCommandFlags(cmd_line);

  const bool preserve_ks = req.GetBool("preserveKillSwitch", false);
  const bool kill_switch_req = req.GetBool("killSwitchEnabled", false);
  if (preserve_ks && kill_switch_req) {
    kill_switch_armed_ = true;
  }
  const SplitTunnelingConfig split_cfg = ParseSplitTunnelingConfig(req);

  // Allow up to 15s per attempt for Windows PnP / NetBT Wintun adapter creation
  // on systems running extra DNS/VPN/network filter drivers (e.g. ShecanDNS,
  // NextDNS, or other Wintun clients). WaitForClashApiReady still checks
  // !IsProcessRunning(singbox_proc_) every 150ms so genuine crashes fail fast.
  constexpr int kWintunReadyTimeoutMs = 15000;

  std::string active_stack;
  bool tun_ready = false;
  for (const auto& attempt : attempts) {
    if (shutting_down_.load()) {
      break;
    }
    TerminateManagedJobProcess(&singbox_proc_, &singbox_pid_, &singbox_job_, true);
    StopStderrCapture(&singbox_stderr_thread_, &singbox_stderr_pipe_);
    singbox_stderr_buf_.reset();
    CleanupOrphanedCoresLocked(upstream_pid_, 0);

    const std::string custom_rules_dir = req.GetString("rulesDir");
    const std::wstring cfg_wide = BuildSingBoxConfigJson(
        engine_key, socks_port, mtu, smart_route, allow_ipv6, debug_log,
        attempt.stack, dns_server, clash_api_port, attempt.capture_ipv6,
        custom_rules_dir, emergency_obj, split_cfg);
    if (!WriteUtf8File(cfg_path, WideToUtf8(cfg_wide))) {
      if (HANDLE wd = StopProcessesLocked()) {
        detached_watchdogs->push_back(wd);
      }
      *err_code = "CORE_UNAVAILABLE";
      *err_msg = "Failed to write runtime sing-box configuration.";
      status_.status = "idle";
      return false;
    }

    singbox_job_ = CreateKillOnCloseJob();
    if (!LaunchBackgroundChild(singbox_exe, cmd_line, cores_dir_, {},
                               singbox_job_, true, &singbox_proc_,
                               &singbox_pid_, &singbox_stderr_buf_,
                               &singbox_stderr_thread_)) {
      status_.last_diagnostic = FormatFailureDiagnostic(
          last_singbox_cmd_summary_, nullptr, singbox_stderr_buf_,
          "Failed to spawn sing-box.exe for Wintun");
      TerminateManagedJobProcess(&singbox_proc_, &singbox_pid_, &singbox_job_,
                                 false);
      StopStderrCapture(&singbox_stderr_thread_, &singbox_stderr_pipe_);
      continue;
    }

    const ULONGLONG attempt_start_ms = ::GetTickCount64();
    if (WaitForClashApiReady(clash_api_port, kWintunReadyTimeoutMs,
                             singbox_proc_)) {
      active_stack = attempt.stack;
      tun_ready = true;
      break;
    }
    const int64_t elapsed_ms =
        static_cast<int64_t>(::GetTickCount64() - attempt_start_ms);
    status_.last_diagnostic = FormatFailureDiagnostic(
        last_singbox_cmd_summary_, singbox_proc_, singbox_stderr_buf_,
        "sing-box Wintun initialization failed on stack=" + attempt.stack,
        elapsed_ms, kWintunReadyTimeoutMs);
  }

  if (!tun_ready) {
    if (preserve_ks && (kill_switch_armed_ || kill_switch_active_)) {
      EngageKillSwitchLocked(false);
    }
    if (HANDLE wd = StopProcessesLocked()) {
      detached_watchdogs->push_back(wd);
    }
    *err_code = "CORE_UNAVAILABLE";
    *err_msg = status_.last_diagnostic.empty()
                   ? "sing-box failed to initialize Wintun interface (mixed/gvisor)."
                   : status_.last_diagnostic;
    status_.status = "idle";
    status_.kill_switch_active = kill_switch_active_;
    return false;
  }

  if (kill_switch_active_) {
    // Allow traffic routed into the live AzadiVPN Wintun interface so the
    // end-to-end 204 Tunnel-Ready probe succeeds without opening physical NICs.
    EngageKillSwitchLocked(true);
  }

  FlushWindowsDnsCache();

  status_.status = "connected";
  status_.engine_key = engine_key;
  status_.error_code.clear();
  status_.tun_stack = active_stack;
  status_.reconnecting = false;
  status_.kill_switch_active = kill_switch_active_;
  status_.socks_port = socks_port;
  status_.clash_api_port = clash_api_port;
  connected_tick_ms_ = ::GetTickCount64();
  status_.uptime_seconds = 0;

  StartWatchdogLocked(lock, detached_watchdogs);
  return true;
}

std::wstring CoreRunner::BuildSingBoxConfigJson(
    const std::string& engine_key, int socks_port, int mtu,
    bool smart_route_enabled, bool allow_ipv6, bool debug_logging,
    const std::string& tun_stack, const std::string& dns_server,
    int clash_api_port, bool capture_ipv6_in_tun,
    const std::string& custom_rules_dir,
    const JsonValue* emergency_outbound,
    const SplitTunnelingConfig& split_cfg) const {
  const std::wstring rules_dir = ResolveRulesDir(custom_rules_dir);
  const std::wstring geoip_path = rules_dir + L"\\geoip-ir.srs";
  const std::wstring geosite_path = rules_dir + L"\\geosite-ir.srs";
  const bool split_only = split_cfg.enabled && split_cfg.only_mode;
  const bool split_bypass = split_cfg.enabled && !split_only;
  const bool srs_ready = !split_only &&
      smart_route_enabled && !rules_dir.empty() && FileExists(geoip_path) &&
      FileExists(geosite_path);
  const bool need_direct_resolver = smart_route_enabled ||
      IsDirectSingBoxEngine(engine_key) || split_cfg.enabled;

  JsonValue root;
  root.type = JsonValue::Type::kObject;

  JsonValue log_obj;
  log_obj.type = JsonValue::Type::kObject;
  log_obj.object_value["level"] = {
      JsonValue::Type::kString, false, 0, debug_logging ? "warn" : "error"};
  log_obj.object_value["timestamp"] = {JsonValue::Type::kBool, true};
  root.object_value["log"] = log_obj;

  // Loopback-only Clash API for in-memory bandwidth telemetry & readiness check.
  JsonValue clash_api_obj;
  clash_api_obj.type = JsonValue::Type::kObject;
  clash_api_obj.object_value["external_controller"] = {
      JsonValue::Type::kString, false, 0,
      "127.0.0.1:" + std::to_string(std::clamp(clash_api_port, 1024, 65535))};
  JsonValue experimental_obj;
  experimental_obj.type = JsonValue::Type::kObject;
  experimental_obj.object_value["clash_api"] = clash_api_obj;
  root.object_value["experimental"] = experimental_obj;

  // DNS config: encrypted DoH/DoT through tunnel + direct domestic UDP resolver.
  JsonValue dns_obj;
  dns_obj.type = JsonValue::Type::kObject;
  JsonValue dns_servers;
  dns_servers.type = JsonValue::Type::kArray;

  JsonValue dns_remote;
  dns_remote.type = JsonValue::Type::kObject;
  if (dns_server == "9.9.9.9") {
    dns_remote.object_value["type"] = {JsonValue::Type::kString, false, 0, "tls"};
    dns_remote.object_value["tag"] = {JsonValue::Type::kString, false, 0, "dns-remote"};
    dns_remote.object_value["server"] = {JsonValue::Type::kString, false, 0, "9.9.9.9"};
    dns_remote.object_value["server_port"] = {JsonValue::Type::kInt, false, 853};
    dns_remote.object_value["detour"] = {JsonValue::Type::kString, false, 0, "proxy"};
  } else {
    const std::string safe_dns = (dns_server == "8.8.8.8") ? "8.8.8.8" : "1.1.1.1";
    dns_remote.object_value["type"] = {JsonValue::Type::kString, false, 0, "https"};
    dns_remote.object_value["tag"] = {JsonValue::Type::kString, false, 0, "dns-remote"};
    dns_remote.object_value["server"] = {JsonValue::Type::kString, false, 0, safe_dns};
    dns_remote.object_value["detour"] = {JsonValue::Type::kString, false, 0, "proxy"};
  }
  dns_servers.array_value.push_back(dns_remote);

  if (need_direct_resolver) {
    JsonValue dns_direct;
    dns_direct.type = JsonValue::Type::kObject;
    dns_direct.object_value["type"] = {JsonValue::Type::kString, false, 0, "udp"};
    dns_direct.object_value["tag"] = {JsonValue::Type::kString, false, 0, "dns-direct"};
    dns_direct.object_value["server"] = {JsonValue::Type::kString, false, 0, "185.51.200.2"};
    dns_servers.array_value.push_back(dns_direct);
  }

  JsonValue dns_rules;
  dns_rules.type = JsonValue::Type::kArray;
  if (split_only) {
    if (!split_cfg.domains.empty()) {
      JsonValue split_dns_rule;
      split_dns_rule.type = JsonValue::Type::kObject;
      split_dns_rule.object_value["domain_suffix"] =
          MakeStringArray(split_cfg.domains);
      split_dns_rule.object_value["server"] = {
          JsonValue::Type::kString, false, 0, "dns-remote"};
      dns_rules.array_value.push_back(split_dns_rule);
    }
  } else {
    if (smart_route_enabled) {
      JsonValue rule_ir_tld;
      rule_ir_tld.type = JsonValue::Type::kObject;
      rule_ir_tld.object_value["domain_suffix"] = MakeStringArray({".ir"});
      rule_ir_tld.object_value["server"] = {
          JsonValue::Type::kString, false, 0, "dns-direct"};
      dns_rules.array_value.push_back(rule_ir_tld);

      if (srs_ready) {
        JsonValue rule_ir_set;
        rule_ir_set.type = JsonValue::Type::kObject;
        rule_ir_set.object_value["rule_set"] = MakeStringArray({"geosite-ir"});
        rule_ir_set.object_value["server"] = {
            JsonValue::Type::kString, false, 0, "dns-direct"};
        dns_rules.array_value.push_back(rule_ir_set);
      }
    }
    if (split_bypass && !split_cfg.domains.empty()) {
      JsonValue split_dns_rule;
      split_dns_rule.type = JsonValue::Type::kObject;
      split_dns_rule.object_value["domain_suffix"] =
          MakeStringArray(split_cfg.domains);
      split_dns_rule.object_value["server"] = {
          JsonValue::Type::kString, false, 0, "dns-direct"};
      dns_rules.array_value.push_back(split_dns_rule);
    }
  }
  if (!dns_rules.array_value.empty()) {
    dns_obj.object_value["rules"] = dns_rules;
  }
  dns_obj.object_value["servers"] = dns_servers;
  dns_obj.object_value["final"] = {
      JsonValue::Type::kString, false, 0, split_only ? "dns-direct" : "dns-remote"};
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
  if (allow_ipv6 || capture_ipv6_in_tun) {
    addrs.array_value.push_back({JsonValue::Type::kString, false, 0, "fdfe:dcba:9876::1/126"});
  }
  tun_in.object_value["address"] = addrs;
  tun_in.object_value["mtu"] = {JsonValue::Type::kInt, false, mtu};
  tun_in.object_value["auto_route"] = {JsonValue::Type::kBool, true};
  tun_in.object_value["strict_route"] = {JsonValue::Type::kBool, true};
  const std::string safe_stack = (tun_stack == "gvisor") ? "gvisor" : "mixed";
  tun_in.object_value["stack"] = {JsonValue::Type::kString, false, 0, safe_stack};
  inbounds.array_value.push_back(tun_in);
  root.object_value["inbounds"] = inbounds;

  // Outbounds
  JsonValue outbounds;
  outbounds.type = JsonValue::Type::kArray;
  if (IsDirectSingBoxEngine(engine_key) && emergency_outbound != nullptr) {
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
  if (need_direct_resolver) {
    route_obj.object_value["default_domain_resolver"] = {
        JsonValue::Type::kString, false, 0, "dns-direct"};
  }
  if (srs_ready) {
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
  for (const char* name : {"aether.exe", "AzadiVpnService.exe", "sing-box.exe"}) {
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

  if (!split_cfg.enabled || split_cfg.exclude_lan) {
    JsonValue lan_rule;
    lan_rule.type = JsonValue::Type::kObject;
    lan_rule.object_value["ip_is_private"] = {JsonValue::Type::kBool, true};
    lan_rule.object_value["outbound"] = {JsonValue::Type::kString, false, 0, "direct"};
    rules.array_value.push_back(lan_rule);
  }

  if (split_only) {
    if (!split_cfg.apps.empty()) {
      JsonValue split_proc_rule;
      split_proc_rule.type = JsonValue::Type::kObject;
      split_proc_rule.object_value["process_name"] =
          MakeStringArray(split_cfg.apps);
      split_proc_rule.object_value["outbound"] = {
          JsonValue::Type::kString, false, 0, "proxy"};
      rules.array_value.push_back(split_proc_rule);
    }
    if (!split_cfg.domains.empty()) {
      JsonValue split_dom_rule;
      split_dom_rule.type = JsonValue::Type::kObject;
      split_dom_rule.object_value["domain_suffix"] =
          MakeStringArray(split_cfg.domains);
      split_dom_rule.object_value["outbound"] = {
          JsonValue::Type::kString, false, 0, "proxy"};
      rules.array_value.push_back(split_dom_rule);
    }
    if (!split_cfg.ips.empty()) {
      JsonValue split_ip_rule;
      split_ip_rule.type = JsonValue::Type::kObject;
      split_ip_rule.object_value["ip_cidr"] = MakeStringArray(split_cfg.ips);
      split_ip_rule.object_value["outbound"] = {
          JsonValue::Type::kString, false, 0, "proxy"};
      rules.array_value.push_back(split_ip_rule);
    }
  } else {
    if (smart_route_enabled) {
      JsonValue ir_tld_rule;
      ir_tld_rule.type = JsonValue::Type::kObject;
      ir_tld_rule.object_value["domain_suffix"] = MakeStringArray({".ir"});
      ir_tld_rule.object_value["outbound"] = {
          JsonValue::Type::kString, false, 0, "direct"};
      rules.array_value.push_back(ir_tld_rule);

      if (srs_ready) {
        JsonValue smart_rule;
        smart_rule.type = JsonValue::Type::kObject;
        smart_rule.object_value["rule_set"] =
            MakeStringArray({"geosite-ir", "geoip-ir"});
        smart_rule.object_value["outbound"] = {
            JsonValue::Type::kString, false, 0, "direct"};
        rules.array_value.push_back(smart_rule);
      }
    }
    if (split_bypass) {
      if (!split_cfg.apps.empty()) {
        JsonValue split_proc_rule;
        split_proc_rule.type = JsonValue::Type::kObject;
        split_proc_rule.object_value["process_name"] =
            MakeStringArray(split_cfg.apps);
        split_proc_rule.object_value["outbound"] = {
            JsonValue::Type::kString, false, 0, "direct"};
        rules.array_value.push_back(split_proc_rule);
      }
      if (!split_cfg.domains.empty()) {
        JsonValue split_dom_rule;
        split_dom_rule.type = JsonValue::Type::kObject;
        split_dom_rule.object_value["domain_suffix"] =
            MakeStringArray(split_cfg.domains);
        split_dom_rule.object_value["outbound"] = {
            JsonValue::Type::kString, false, 0, "direct"};
        rules.array_value.push_back(split_dom_rule);
      }
      if (!split_cfg.ips.empty()) {
        JsonValue split_ip_rule;
        split_ip_rule.type = JsonValue::Type::kObject;
        split_ip_rule.object_value["ip_cidr"] = MakeStringArray(split_cfg.ips);
        split_ip_rule.object_value["outbound"] = {
            JsonValue::Type::kString, false, 0, "direct"};
        rules.array_value.push_back(split_ip_rule);
      }
    }
    const bool should_block_quic =
        IsDirectSingBoxEngine(engine_key) &&
        IsTcpBasedOutbound(emergency_outbound);
    if (should_block_quic) {
      // Reject QUIC and UDP/443 on TCP-based tunnels (VLESS/VMess/Trojan/SS/HTTP)
      // so browsers fall back to HTTP/2 over TCP instead of stalling YouTube/Instagram.
      JsonValue quic_rule;
      quic_rule.type = JsonValue::Type::kObject;
      quic_rule.object_value["protocol"] = {
          JsonValue::Type::kString, false, 0, "quic"};
      quic_rule.object_value["action"] = {
          JsonValue::Type::kString, false, 0, "reject"};
      rules.array_value.push_back(quic_rule);

      JsonValue udp443_rule;
      udp443_rule.type = JsonValue::Type::kObject;
      udp443_rule.object_value["network"] = {
          JsonValue::Type::kString, false, 0, "udp"};
      udp443_rule.object_value["port"] = {JsonValue::Type::kInt, false, 443};
      udp443_rule.object_value["action"] = {
          JsonValue::Type::kString, false, 0, "reject"};
      rules.array_value.push_back(udp443_rule);
    }
  }

  route_obj.object_value["rules"] = rules;
  route_obj.object_value["final"] = {
      JsonValue::Type::kString, false, 0, split_only ? "direct" : "proxy"};
  root.object_value["route"] = route_obj;

  return Utf8ToWide(SerializeJson(root));
}

bool CoreRunner::WaitForLoopbackTcpReady(int port, int timeout_ms,
                                         HANDLE proc) const {
  const ULONGLONG deadline = ::GetTickCount64() + static_cast<ULONGLONG>(timeout_ms);
  while (::GetTickCount64() < deadline) {
    if (shutting_down_.load() || !IsProcessRunning(proc)) {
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

bool CoreRunner::WaitForClashApiReady(int clash_port, int timeout_ms,
                                      HANDLE proc) const {
  const ULONGLONG deadline = ::GetTickCount64() + static_cast<ULONGLONG>(timeout_ms);
  while (::GetTickCount64() < deadline) {
    if (shutting_down_.load() || !IsProcessRunning(proc)) {
      return false;
    }
    SOCKET sock = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (sock != INVALID_SOCKET) {
      u_long non_blocking = 1;
      ::ioctlsocket(sock, FIONBIO, &non_blocking);

      sockaddr_in addr{};
      addr.sin_family = AF_INET;
      addr.sin_port = ::htons(static_cast<u_short>(clash_port));
      ::inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);

      bool tcp_connected =
          (::connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);
      if (!tcp_connected && ::WSAGetLastError() == WSAEWOULDBLOCK) {
        fd_set write_set;
        FD_ZERO(&write_set);
        FD_SET(sock, &write_set);
        timeval tv{0, 200000};
        if (::select(0, nullptr, &write_set, nullptr, &tv) > 0) {
          int so_error = 0;
          int opt_len = sizeof(so_error);
          ::getsockopt(sock, SOL_SOCKET, SO_ERROR,
                       reinterpret_cast<char*>(&so_error), &opt_len);
          tcp_connected = (so_error == 0);
        }
      }

      if (tcp_connected) {
        u_long blocking = 0;
        ::ioctlsocket(sock, FIONBIO, &blocking);
        const DWORD rw_timeout_ms = 500;
        ::setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO,
                     reinterpret_cast<const char*>(&rw_timeout_ms),
                     sizeof(rw_timeout_ms));
        ::setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO,
                     reinterpret_cast<const char*>(&rw_timeout_ms),
                     sizeof(rw_timeout_ms));
        static constexpr char kReq[] =
            "GET /version HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n";
        if (::send(sock, kReq, static_cast<int>(sizeof(kReq) - 1), 0) ==
            static_cast<int>(sizeof(kReq) - 1)) {
          char resp[64] = {};
          const int n = ::recv(sock, resp, sizeof(resp) - 1, 0);
          if (n > 0) {
            const std::string line(resp, static_cast<size_t>(n));
            if (line.find("200") != std::string::npos) {
              ::closesocket(sock);
              return true;
            }
          }
        }
      }
      ::closesocket(sock);
    }
    ::Sleep(150);
  }
  return false;
}

void CoreRunner::TerminateManagedJobProcess(HANDLE* proc, DWORD* pid,
                                            HANDLE* job,
                                            bool graceful_ctrl_break) const {
  if (*proc != nullptr) {
    if (IsProcessRunning(*proc)) {
      if (graceful_ctrl_break && *pid != 0) {
        ::FreeConsole();
        if (::AttachConsole(*pid)) {
          ::SetConsoleCtrlHandler(nullptr, TRUE);
          ::GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, *pid);
          ::FreeConsole();
          ::SetConsoleCtrlHandler(nullptr, FALSE);
        }
        if (::WaitForSingleObject(*proc, 2500) == WAIT_TIMEOUT) {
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
  }
  *pid = 0;

  if (job != nullptr && *job != nullptr) {
    ::TerminateJobObject(*job, 1);
    ::CloseHandle(*job);
    *job = nullptr;
  }
}

void CoreRunner::StopStderrCapture(HANDLE* thread, HANDLE* pipe_read) {
  if (thread != nullptr && *thread != nullptr) {
    ::WaitForSingleObject(*thread, 350);
    ::CloseHandle(*thread);
    *thread = nullptr;
  }
  if (pipe_read != nullptr && *pipe_read != nullptr) {
    ::CloseHandle(*pipe_read);
    *pipe_read = nullptr;
  }
}

HANDLE CoreRunner::StopProcessesLocked() {
  return TeardownProcessesLocked(true);
}

bool CoreRunner::EngageKillSwitchLocked(bool permit_tun_interface) {
  if (wfp_engine_ == nullptr) {
    FWPM_SESSION0 session{};
    session.flags = FWPM_SESSION_FLAG_DYNAMIC;
    if (::FwpmEngineOpen0(nullptr, RPC_C_AUTHN_WINNT, nullptr, &session,
                          &wfp_engine_) != ERROR_SUCCESS ||
        wfp_engine_ == nullptr) {
      wfp_engine_ = nullptr;
      return false;
    }
    FWPM_SUBLAYER0 sublayer{};
    sublayer.subLayerKey = kAzadiKillSwitchSubLayerKey;
    sublayer.displayData.name =
        const_cast<wchar_t*>(L"Azadi VPN Kill Switch Sublayer");
    sublayer.weight = 0x8000;
    const DWORD sl_err = ::FwpmSubLayerAdd0(wfp_engine_, &sublayer, nullptr);
    if (sl_err != ERROR_SUCCESS && sl_err != FWP_E_ALREADY_EXISTS) {
      ::FwpmEngineClose0(wfp_engine_);
      wfp_engine_ = nullptr;
      return false;
    }
  }

  if (::FwpmTransactionBegin0(wfp_engine_, 0) != ERROR_SUCCESS) {
    return false;
  }

  for (const uint64_t fid : wfp_filter_ids_) {
    ::FwpmFilterDeleteById0(wfp_engine_, static_cast<UINT64>(fid));
  }
  wfp_filter_ids_.clear();

  bool ok = true;

  // 1. Permit loopback (IPC, Clash API, local SOCKS5)
  FWPM_FILTER_CONDITION0 lb{};
  lb.fieldKey = FWPM_CONDITION_FLAGS;
  lb.matchType = FWP_MATCH_FLAGS_ALL_SET;
  lb.conditionValue.type = FWP_UINT32;
  lb.conditionValue.uint32 = FWP_CONDITION_FLAG_IS_LOOPBACK;
  ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                          FWP_ACTION_PERMIT, 15, &lb, 1, &wfp_filter_ids_);
  ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                          FWP_ACTION_PERMIT, 15, &lb, 1, &wfp_filter_ids_);

  // 2. Permit DHCP so physical NIC keeps lease for Smart Reconnect
  ok = ok && AddWfpDhcpPermitFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                                    67, &wfp_filter_ids_);
  ok = ok && AddWfpDhcpPermitFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                                    68, &wfp_filter_ids_);
  ok = ok && AddWfpDhcpPermitFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                                    546, &wfp_filter_ids_);
  ok = ok && AddWfpDhcpPermitFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                                    547, &wfp_filter_ids_);

  // 3. Permit AzadiVpnService.exe + core binaries so Smart Reconnect can dial
  wchar_t self_buf[MAX_PATH * 2] = {};
  const DWORD self_len =
      ::GetModuleFileNameW(nullptr, self_buf, static_cast<DWORD>(std::size(self_buf)));
  if (self_len > 0) {
    AddWfpAppPermitFilter(wfp_engine_, std::wstring(self_buf, self_len),
                          &wfp_filter_ids_);
  }
  AddWfpAppPermitFilter(wfp_engine_, cores_dir_ + L"\\aether.exe", &wfp_filter_ids_);
  AddWfpAppPermitFilter(wfp_engine_, cores_dir_ + L"\\sing-box.exe", &wfp_filter_ids_);

  // 4. Optionally permit live AzadiVPN Wintun interface for 204 health probe
  if (permit_tun_interface) {
    NET_LUID luid{};
    if (::ConvertInterfaceAliasToLuid(L"AzadiVPN", &luid) == NO_ERROR) {
      UINT64 luid_val = luid.Value;
      FWPM_FILTER_CONDITION0 iface_cond{};
      iface_cond.fieldKey = FWPM_CONDITION_IP_LOCAL_INTERFACE;
      iface_cond.matchType = FWP_MATCH_EQUAL;
      iface_cond.conditionValue.type = FWP_UINT64;
      iface_cond.conditionValue.uint64 = &luid_val;
      ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                              FWP_ACTION_PERMIT, 12, &iface_cond, 1,
                              &wfp_filter_ids_);
      ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                              FWP_ACTION_PERMIT, 12, &iface_cond, 1,
                              &wfp_filter_ids_);
    }
  }

  // 5. Block all remaining IPv4 and IPv6 outbound traffic outside the tunnel
  ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V4,
                          FWP_ACTION_BLOCK, 1, nullptr, 0, &wfp_filter_ids_);
  ok = ok && AddWfpFilter(wfp_engine_, FWPM_LAYER_ALE_AUTH_CONNECT_V6,
                          FWP_ACTION_BLOCK, 1, nullptr, 0, &wfp_filter_ids_);

  if (!ok || ::FwpmTransactionCommit0(wfp_engine_) != ERROR_SUCCESS) {
    ::FwpmTransactionAbort0(wfp_engine_);
    wfp_filter_ids_.clear();
    return false;
  }

  kill_switch_active_ = true;
  status_.kill_switch_active = true;
  return true;
}

void CoreRunner::DisengageKillSwitchLocked() {
  if (wfp_engine_ != nullptr) {
    if (::FwpmTransactionBegin0(wfp_engine_, 0) == ERROR_SUCCESS) {
      for (const uint64_t fid : wfp_filter_ids_) {
        ::FwpmFilterDeleteById0(wfp_engine_, static_cast<UINT64>(fid));
      }
      ::FwpmSubLayerDeleteByKey0(wfp_engine_, &kAzadiKillSwitchSubLayerKey);
      ::FwpmTransactionCommit0(wfp_engine_);
    }
    ::FwpmEngineClose0(wfp_engine_);
    wfp_engine_ = nullptr;
  }
  wfp_filter_ids_.clear();
  kill_switch_active_ = false;
  status_.kill_switch_active = false;
}

void CoreRunner::CleanupStaleWfpSubLayerLocked() {
  HANDLE engine = nullptr;
  if (::FwpmEngineOpen0(nullptr, RPC_C_AUTHN_WINNT, nullptr, nullptr, &engine) !=
          ERROR_SUCCESS ||
      engine == nullptr) {
    return;
  }
  if (::FwpmTransactionBegin0(engine, 0) == ERROR_SUCCESS) {
    HANDLE enum_handle = nullptr;
    if (::FwpmFilterCreateEnumHandle0(engine, nullptr, &enum_handle) ==
            ERROR_SUCCESS &&
        enum_handle != nullptr) {
      FWPM_FILTER0** filters = nullptr;
      UINT32 count = 0;
      while (::FwpmFilterEnum0(engine, enum_handle, 64, &filters, &count) ==
                 ERROR_SUCCESS &&
             count > 0 && filters != nullptr) {
        for (UINT32 i = 0; i < count; ++i) {
          if (filters[i] != nullptr &&
              ::IsEqualGUID(filters[i]->subLayerKey,
                            kAzadiKillSwitchSubLayerKey)) {
            ::FwpmFilterDeleteById0(engine, filters[i]->filterId);
          }
        }
        ::FwpmFreeMemory0(reinterpret_cast<void**>(&filters));
        filters = nullptr;
        count = 0;
      }
      ::FwpmFilterDestroyEnumHandle0(engine, enum_handle);
    }
    ::FwpmSubLayerDeleteByKey0(engine, &kAzadiKillSwitchSubLayerKey);
    ::FwpmTransactionCommit0(engine);
  }
  ::FwpmEngineClose0(engine);
}

HANDLE CoreRunner::TeardownProcessesLocked(bool stop_watchdog_thread) {
  HANDLE detached_watchdog =
      stop_watchdog_thread ? DetachWatchdogLocked() : nullptr;
  TerminateManagedJobProcess(&singbox_proc_, &singbox_pid_, &singbox_job_, true);
  TerminateManagedJobProcess(&upstream_proc_, &upstream_pid_, &upstream_job_, false);
  StopStderrCapture(&singbox_stderr_thread_, &singbox_stderr_pipe_);
  StopStderrCapture(&upstream_stderr_thread_, &upstream_stderr_pipe_);
  CleanupOrphanedCoresLocked();
  return detached_watchdog;
}

HANDLE CoreRunner::DetachWatchdogLocked() {
  if (watchdog_stop_event_ != nullptr) {
    ::SetEvent(watchdog_stop_event_);
  }
  return std::exchange(watchdog_thread_, nullptr);
}

void CoreRunner::JoinAndCloseWatchdogThread(HANDLE thread) {
  if (thread != nullptr) {
    if (::GetCurrentThreadId() != ::GetThreadId(thread)) {
      ::WaitForSingleObject(thread, 2000);
    }
    ::CloseHandle(thread);
  }
}

void CoreRunner::JoinAndCloseWatchdogHandles(std::vector<HANDLE>* handles) {
  if (handles == nullptr) return;
  for (HANDLE thread : *handles) {
    JoinAndCloseWatchdogThread(thread);
  }
  handles->clear();
}

void CoreRunner::StartWatchdogLocked(
    std::unique_lock<std::mutex>* lock,
    std::vector<HANDLE>* detached_watchdogs) {
  if (HANDLE stale = DetachWatchdogLocked()) {
    detached_watchdogs->push_back(stale);
  }
  if (!detached_watchdogs->empty()) {
    if (lock != nullptr && lock->owns_lock()) {
      lock->unlock();
      JoinAndCloseWatchdogHandles(detached_watchdogs);
      lock->lock();
    } else {
      JoinAndCloseWatchdogHandles(detached_watchdogs);
    }
  }
  if (status_.status != "connected") {
    return;
  }
  if (watchdog_stop_event_ != nullptr) {
    ::ResetEvent(watchdog_stop_event_);
  }
  auto entry = [](LPVOID param) -> DWORD {
    reinterpret_cast<CoreRunner*>(param)->WatchdogLoop();
    return 0;
  };
  watchdog_thread_ = ::CreateThread(nullptr, 0, entry, this, 0, nullptr);
}

void CoreRunner::WatchdogLoop() {
  while (watchdog_stop_event_ != nullptr &&
         ::WaitForSingleObject(watchdog_stop_event_, 1000) == WAIT_TIMEOUT) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (::WaitForSingleObject(watchdog_stop_event_, 0) == WAIT_OBJECT_0 ||
        status_.status != "connected") {
      break;
    }
    const bool singbox_ok = IsProcessRunning(singbox_proc_);
    const bool upstream_needed = !IsDirectSingBoxEngine(status_.engine_key);
    const bool upstream_ok = !upstream_needed || IsProcessRunning(upstream_proc_);
    if (!singbox_ok || !upstream_ok) {
      if (!singbox_ok) {
        status_.last_diagnostic = FormatFailureDiagnostic(
            last_singbox_cmd_summary_, singbox_proc_, singbox_stderr_buf_,
            "sing-box process terminated unexpectedly");
      } else {
        status_.last_diagnostic = FormatFailureDiagnostic(
            last_upstream_cmd_summary_, upstream_proc_, upstream_stderr_buf_,
            "Upstream core process terminated unexpectedly");
      }
      if (kill_switch_armed_) {
        EngageKillSwitchLocked(false);
      }
      TeardownProcessesLocked(false);
      FlushWindowsDnsCache();
      status_.status = "error";
      status_.error_code = "HANDSHAKE_TIMEOUT";
      status_.tun_stack.clear();
      status_.kill_switch_active = kill_switch_active_;
      status_.clash_api_port = 0;
      connected_tick_ms_ = 0;
      break;
    }
  }
}

void CoreRunner::OnPowerResume() {
  HANDLE detached_watchdog = nullptr;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (status_.status == "connected") {
      const bool singbox_ok = IsProcessRunning(singbox_proc_);
      const bool upstream_needed = !IsDirectSingBoxEngine(status_.engine_key);
      const bool upstream_ok = !upstream_needed || IsProcessRunning(upstream_proc_);
      if (!singbox_ok || !upstream_ok) {
        if (kill_switch_armed_) {
          EngageKillSwitchLocked(false);
        }
        detached_watchdog = TeardownProcessesLocked(true);
        FlushWindowsDnsCache();
        status_.status = "error";
        status_.error_code = "NETWORK_UNAVAILABLE";
        status_.tun_stack.clear();
        status_.kill_switch_active = kill_switch_active_;
        status_.clash_api_port = 0;
        connected_tick_ms_ = 0;
      }
    }
  }
  JoinAndCloseWatchdogThread(detached_watchdog);
}

void CoreRunner::StopAll() {
  HANDLE detached_watchdog = nullptr;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    detached_watchdog = StopProcessesLocked();
    kill_switch_armed_ = false;
    DisengageKillSwitchLocked();
    FlushWindowsDnsCache();
    status_.status = "idle";
    status_.engine_key.clear();
    status_.error_code.clear();
    status_.tun_stack.clear();
    status_.reconnecting = false;
    status_.kill_switch_active = false;
    status_.socks_port = 0;
    status_.clash_api_port = 0;
    status_.uptime_seconds = 0;
    connected_tick_ms_ = 0;
  }
  JoinAndCloseWatchdogThread(detached_watchdog);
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
  res.object_value["killSwitchActive"] = {JsonValue::Type::kBool, snap.kill_switch_active};
  res.object_value["hasQuickReconnectCache"] = {JsonValue::Type::kBool, snap.has_quick_reconnect_cache};
  res.object_value["uptimeSec"] = {JsonValue::Type::kInt, false, snap.uptime_seconds};
  res.object_value["socksPort"] = {JsonValue::Type::kInt, false, snap.socks_port};
  res.object_value["clashApiPort"] = {JsonValue::Type::kInt, false, snap.clash_api_port};
  if (!snap.tun_stack.empty()) {
    res.object_value["tunStack"] = {JsonValue::Type::kString, false, 0, snap.tun_stack};
  }
  if (!snap.engine_key.empty()) {
    res.object_value["engineKey"] = {JsonValue::Type::kString, false, 0, snap.engine_key};
  }
  if (!snap.error_code.empty()) {
    res.object_value["errorCode"] = {JsonValue::Type::kString, false, 0, snap.error_code};
  }
  if (!snap.service_exe_path.empty()) {
    res.object_value["serviceExePath"] = {
        JsonValue::Type::kString, false, 0, snap.service_exe_path};
  }
  if (snap.service_file_size > 0) {
    res.object_value["serviceFileSize"] = {
        JsonValue::Type::kInt, false, snap.service_file_size};
  }
  if (snap.service_mtime_ms > 0) {
    res.object_value["serviceMtimeMs"] = {
        JsonValue::Type::kInt, false, snap.service_mtime_ms};
  }
  if (!snap.last_diagnostic.empty()) {
    res.object_value["lastDiagnostic"] = {
        JsonValue::Type::kString, false, 0, snap.last_diagnostic};
  }
  if (!message.empty()) {
    res.object_value["message"] = {JsonValue::Type::kString, false, 0, message};
  }
  return SerializeJson(res);
}

}  // namespace azadi::service
