#include "mini_json.h"

#include <cctype>
#include <cstdio>

namespace azadi::service {

namespace {

constexpr size_t kMaxJsonInputBytes = 65536;
constexpr int kMaxJsonDepth = 8;

class Parser {
 public:
  explicit Parser(const std::string& input) : input_(input), pos_(0) {}

  bool ParseRoot(JsonValue* out) {
    if (input_.size() > kMaxJsonInputBytes) {
      return false;
    }
    if (input_.size() >= 3 &&
        static_cast<unsigned char>(input_[0]) == 0xEF &&
        static_cast<unsigned char>(input_[1]) == 0xBB &&
        static_cast<unsigned char>(input_[2]) == 0xBF) {
      pos_ = 3;
    }
    SkipWhitespace();
    if (!ParseValue(out, 0)) {
      return false;
    }
    SkipWhitespace();
    return pos_ == input_.size() && out->type == JsonValue::Type::kObject;
  }

 private:
  void SkipWhitespace() {
    while (pos_ < input_.size() &&
           (input_[pos_] == ' ' || input_[pos_] == '\t' ||
            input_[pos_] == '\r' || input_[pos_] == '\n')) {
      ++pos_;
    }
  }

  bool Consume(char ch) {
    SkipWhitespace();
    if (pos_ < input_.size() && input_[pos_] == ch) {
      ++pos_;
      return true;
    }
    return false;
  }

  bool ParseValue(JsonValue* out, int depth) {
    if (depth > kMaxJsonDepth) {
      return false;
    }
    SkipWhitespace();
    if (pos_ >= input_.size()) {
      return false;
    }

    const char ch = input_[pos_];
    if (ch == '{') {
      return ParseObject(out, depth + 1);
    }
    if (ch == '[') {
      return ParseArray(out, depth + 1);
    }
    if (ch == '"') {
      out->type = JsonValue::Type::kString;
      return ParseString(&out->string_value);
    }
    if (ch == 't' && input_.compare(pos_, 4, "true") == 0) {
      pos_ += 4;
      out->type = JsonValue::Type::kBool;
      out->bool_value = true;
      return true;
    }
    if (ch == 'f' && input_.compare(pos_, 5, "false") == 0) {
      pos_ += 5;
      out->type = JsonValue::Type::kBool;
      out->bool_value = false;
      return true;
    }
    if (ch == 'n' && input_.compare(pos_, 4, "null") == 0) {
      pos_ += 4;
      out->type = JsonValue::Type::kNull;
      return true;
    }
    if (ch == '-' || std::isdigit(static_cast<unsigned char>(ch))) {
      return ParseInt(out);
    }
    return false;
  }

  bool ParseObject(JsonValue* out, int depth) {
    if (!Consume('{')) {
      return false;
    }
    out->type = JsonValue::Type::kObject;
    out->object_value.clear();

    SkipWhitespace();
    if (Consume('}')) {
      return true;
    }

    while (true) {
      SkipWhitespace();
      if (pos_ >= input_.size() || input_[pos_] != '"') {
        return false;
      }
      std::string key;
      if (!ParseString(&key)) {
        return false;
      }
      if (!Consume(':')) {
        return false;
      }
      JsonValue val;
      if (!ParseValue(&val, depth)) {
        return false;
      }
      out->object_value[key] = val;

      SkipWhitespace();
      if (Consume('}')) {
        return true;
      }
      if (!Consume(',')) {
        return false;
      }
    }
  }

  bool ParseArray(JsonValue* out, int depth) {
    if (!Consume('[')) {
      return false;
    }
    out->type = JsonValue::Type::kArray;
    out->array_value.clear();

    SkipWhitespace();
    if (Consume(']')) {
      return true;
    }

    while (true) {
      JsonValue item;
      if (!ParseValue(&item, depth)) {
        return false;
      }
      out->array_value.push_back(item);

      SkipWhitespace();
      if (Consume(']')) {
        return true;
      }
      if (!Consume(',')) {
        return false;
      }
    }
  }

  bool ParseString(std::string* out) {
    if (pos_ >= input_.size() || input_[pos_] != '"') {
      return false;
    }
    ++pos_;
    out->clear();
    while (pos_ < input_.size()) {
      const char ch = input_[pos_++];
      if (ch == '"') {
        return true;
      }
      if (static_cast<unsigned char>(ch) < 0x20) {
        return false;
      }
      if (ch == '\\') {
        if (pos_ >= input_.size()) {
          return false;
        }
        const char esc = input_[pos_++];
        switch (esc) {
          case '"':
          case '\\':
          case '/':
            out->push_back(esc);
            break;
          case 'b':
            out->push_back('\b');
            break;
          case 'f':
            out->push_back('\f');
            break;
          case 'n':
            out->push_back('\n');
            break;
          case 'r':
            out->push_back('\r');
            break;
          case 't':
            out->push_back('\t');
            break;
          case 'u': {
            if (pos_ + 4 > input_.size()) {
              return false;
            }
            uint32_t cp = 0;
            for (int i = 0; i < 4; ++i) {
              const char h = input_[pos_++];
              cp <<= 4;
              if (h >= '0' && h <= '9') {
                cp |= static_cast<uint32_t>(h - '0');
              } else if (h >= 'a' && h <= 'f') {
                cp |= static_cast<uint32_t>(10 + h - 'a');
              } else if (h >= 'A' && h <= 'F') {
                cp |= static_cast<uint32_t>(10 + h - 'A');
              } else {
                return false;
              }
            }
            AppendUtf8(cp, out);
            break;
          }
          default:
            return false;
        }
      } else {
        out->push_back(ch);
      }
    }
    return false;
  }

  static void AppendUtf8(uint32_t cp, std::string* out) {
    if (cp <= 0x7F) {
      out->push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FF) {
      out->push_back(static_cast<char>(0xC0 | (cp >> 6)));
      out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
      out->push_back(static_cast<char>(0xE0 | (cp >> 12)));
      out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
      out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
  }

  bool ParseInt(JsonValue* out) {
    const size_t start = pos_;
    if (input_[pos_] == '-') {
      ++pos_;
    }
    if (pos_ >= input_.size() ||
        !std::isdigit(static_cast<unsigned char>(input_[pos_]))) {
      return false;
    }
    int64_t val = 0;
    const bool neg = input_[start] == '-';
    size_t i = neg ? start + 1 : start;
    while (pos_ < input_.size() &&
           std::isdigit(static_cast<unsigned char>(input_[pos_]))) {
      const int digit = input_[pos_] - '0';
      if (val > 900000000000000000LL) {
        return false;
      }
      val = val * 10 + digit;
      ++pos_;
    }
    if (pos_ < input_.size() &&
        (input_[pos_] == '.' || input_[pos_] == 'e' || input_[pos_] == 'E')) {
      return false;
    }
    (void)i;
    out->type = JsonValue::Type::kInt;
    out->int_value = neg ? -val : val;
    return true;
  }

  const std::string& input_;
  size_t pos_;
};

}  // namespace

const JsonValue* JsonValue::Get(const std::string& key) const {
  if (type != Type::kObject) {
    return nullptr;
  }
  const auto it = object_value.find(key);
  if (it == object_value.end()) {
    return nullptr;
  }
  return &it->second;
}

std::string JsonValue::GetString(const std::string& key,
                                 const std::string& fallback) const {
  const JsonValue* v = Get(key);
  if (v != nullptr && v->type == Type::kString) {
    return v->string_value;
  }
  return fallback;
}

int64_t JsonValue::GetInt(const std::string& key, int64_t fallback) const {
  const JsonValue* v = Get(key);
  if (v != nullptr && v->type == Type::kInt) {
    return v->int_value;
  }
  return fallback;
}

bool JsonValue::GetBool(const std::string& key, bool fallback) const {
  const JsonValue* v = Get(key);
  if (v != nullptr && v->type == Type::kBool) {
    return v->bool_value;
  }
  return fallback;
}

bool ParseJson(const std::string& input, JsonValue* out) {
  Parser parser(input);
  return parser.ParseRoot(out);
}

std::string EscapeJsonString(const std::string& text) {
  std::string out;
  out.reserve(text.size() + 8);
  out.push_back('"');
  for (const unsigned char ch : text) {
    switch (ch) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (ch < 0x20) {
          char buf[8];
          std::snprintf(buf, sizeof(buf), "\\u%04x", ch);
          out += buf;
        } else {
          out.push_back(static_cast<char>(ch));
        }
        break;
    }
  }
  out.push_back('"');
  return out;
}

std::string SerializeJson(const JsonValue& value) {
  switch (value.type) {
    case JsonValue::Type::kNull:
      return "null";
    case JsonValue::Type::kBool:
      return value.bool_value ? "true" : "false";
    case JsonValue::Type::kInt:
      return std::to_string(value.int_value);
    case JsonValue::Type::kString:
      return EscapeJsonString(value.string_value);
    case JsonValue::Type::kArray: {
      std::string out = "[";
      for (size_t i = 0; i < value.array_value.size(); ++i) {
        if (i > 0) out += ",";
        out += SerializeJson(value.array_value[i]);
      }
      out += "]";
      return out;
    }
    case JsonValue::Type::kObject: {
      std::string out = "{";
      bool first = true;
      for (const auto& kv : value.object_value) {
        if (!first) out += ",";
        first = false;
        out += EscapeJsonString(kv.first);
        out += ":";
        out += SerializeJson(kv.second);
      }
      out += "}";
      return out;
    }
  }
  return "null";
}

}  // namespace azadi::service
