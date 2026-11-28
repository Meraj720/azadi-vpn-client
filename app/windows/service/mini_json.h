#ifndef SERVICE_MINI_JSON_H_
#define SERVICE_MINI_JSON_H_

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace azadi::service {

// Bounded, exception-free UTF-8 JSON value representation used strictly for
// Named Pipe IPC messages (<= 64 KB).
struct JsonValue {
  enum class Type {
    kNull,
    kBool,
    kInt,
    kString,
    kArray,
    kObject,
  };

  Type type = Type::kNull;
  bool bool_value = false;
  int64_t int_value = 0;
  std::string string_value;
  std::vector<JsonValue> array_value;
  std::map<std::string, JsonValue> object_value;

  const JsonValue* Get(const std::string& key) const;
  std::string GetString(const std::string& key,
                        const std::string& fallback = "") const;
  int64_t GetInt(const std::string& key, int64_t fallback = 0) const;
  bool GetBool(const std::string& key, bool fallback = false) const;
};

bool ParseJson(const std::string& input, JsonValue* out);
std::string SerializeJson(const JsonValue& value);
std::string EscapeJsonString(const std::string& text);

}  // namespace azadi::service

#endif  // SERVICE_MINI_JSON_H_
