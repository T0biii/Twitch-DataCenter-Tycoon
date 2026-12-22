// Reads a public Twitch chat and loads 7TV emotes for the Lua mod. It only ever connects to these hosts, always with TLS:
//   irc-ws.chat.twitch.tv  the chat, read without an account: Twitch lets anyone read a public chat under a
//                          "justinfan" name. Nothing can be written to the chat.
//   7tv.io, cdn.7tv.app    names and pictures of the channel's emotes. Only when Lua calls emotes().
//
//   start("channel")  begins reading a channel, "" stops. Returns "ok" or "error: ...".
//   poll("")          the state in the first line (stopped, connecting, connected), then the IRC lines since the last call.
//   emotes("id")      begins loading the emote list of the channel with this Twitch id, and 7TV's global one.
//   emote_list("")    "<emote id> <name>" per line, once, as soon as the list is there. Until then nothing.
//   image("id")       path of the emote's picture (PNG), "failed", or nothing while it is being downloaded.
//
// The lines are parsed in Lua (mod/TwitchWorkers/chat.lua).
#include <windows.h>
#include <winhttp.h>

#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <utility>

#define DCT_EXPORT extern "C" __declspec(dllexport)

namespace {

constexpr wchar_t kHost[] = L"irc-ws.chat.twitch.tv";
constexpr size_t kMaxLines = 500;         // unread lines: the oldest go first
constexpr size_t kMaxMessage = 64 * 1024;
constexpr int kReceiveTimeoutMs = 7 * 60 * 1000;  // Twitch sends a PING about every five minutes

struct Shared {
  std::mutex mutex;
  std::deque<std::string> lines;
  std::string channel;
  const char* state = "stopped";
  unsigned generation = 0;      // goes up with every start(): older threads end
  HINTERNET socket = nullptr;   // closing it wakes up the thread that waits in it
};

// Never destroyed: a thread may still use it while the game closes.
Shared& shared() {
  static Shared* s = new Shared;
  return *s;
}

struct Handle {
  HINTERNET h = nullptr;
  explicit Handle(HINTERNET handle) : h(handle) {}
  ~Handle() { if (h) WinHttpCloseHandle(h); }
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
};

bool is_current(unsigned generation) {
  std::lock_guard<std::mutex> lock(shared().mutex);
  return shared().generation == generation;
}

bool send_line(HINTERNET socket, const std::string& line) {
  return WinHttpWebSocketSend(socket, WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE,
                              const_cast<char*>(line.data()), static_cast<DWORD>(line.size())) == NO_ERROR;
}

// "@tags :prefix COMMAND ..." -> "COMMAND"
std::string command_of(const std::string& line) {
  size_t at = 0;
  for (char mark : {'@', ':'}) {
    if (at < line.size() && line[at] == mark) {
      at = line.find(' ', at);
      if (at == std::string::npos) return "";
      ++at;
    }
  }
  return line.substr(at, line.find(' ', at) - at);
}

void handle_line(HINTERNET socket, const std::string& line, unsigned generation) {
  const std::string command = command_of(line);
  if (command == "PING") {
    send_line(socket, "PONG :tmi.twitch.tv");
    return;
  }
  const bool joined = command == "366";   // end of the name list: we are in the channel
  if (!joined && command != "PRIVMSG" && command != "CLEARCHAT" && command != "CLEARMSG" &&
      command != "NOTICE" && command != "ROOMSTATE") {
    return;
  }
  Shared& s = shared();
  std::lock_guard<std::mutex> lock(s.mutex);
  if (s.generation != generation) return;
  if (joined) {
    s.state = "connected";
    return;
  }
  s.lines.push_back(line);
  if (s.lines.size() > kMaxLines) s.lines.pop_front();
}

HINTERNET open_socket(HINTERNET session) {
  Handle connection(WinHttpConnect(session, kHost, INTERNET_DEFAULT_HTTPS_PORT, 0));
  if (!connection.h) return nullptr;
  Handle request(WinHttpOpenRequest(connection.h, L"GET", L"/", nullptr, WINHTTP_NO_REFERER,
                                    WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE));
  if (!request.h) return nullptr;
  if (!WinHttpSetOption(request.h, WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET, nullptr, 0)) return nullptr;
  if (!WinHttpSendRequest(request.h, WINHTTP_NO_ADDITIONAL_HEADERS, 0, nullptr, 0, 0, 0)) return nullptr;
  if (!WinHttpReceiveResponse(request.h, nullptr)) return nullptr;
  return WinHttpWebSocketCompleteUpgrade(request.h, 0);
}

// Reads until the connection ends or another start() takes over.
void read_chat(HINTERNET socket, const std::string& channel, unsigned generation) {
  const std::string name = "justinfan" + std::to_string(10000 + GetTickCount() % 80000);
  if (!send_line(socket, "CAP REQ :twitch.tv/tags twitch.tv/commands") || !send_line(socket, "NICK " + name) ||
      !send_line(socket, "JOIN #" + channel)) {
    return;
  }
  std::string message;
  char buffer[8192];
  while (is_current(generation)) {
    DWORD size = 0;
    WINHTTP_WEB_SOCKET_BUFFER_TYPE type;
    if (WinHttpWebSocketReceive(socket, buffer, sizeof buffer, &size, &type) != NO_ERROR) return;
    if (type == WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE) return;
    message.append(buffer, size);
    if (message.size() > kMaxMessage) return;
    if (type != WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE) continue;   // more of this message follows
    size_t from = 0;
    while (from < message.size()) {
      size_t to = message.find("\r\n", from);
      if (to == std::string::npos) to = message.size();
      if (to > from) handle_line(socket, message.substr(from, to - from), generation);
      from = to + 2;
    }
    message.clear();
  }
}

void connect_once(const std::string& channel, unsigned generation) {
  Handle session(WinHttpOpen(L"TwitchWorkers", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME,
                             WINHTTP_NO_PROXY_BYPASS, 0));
  if (!session.h) return;
  WinHttpSetTimeouts(session.h, 10000, 10000, 10000, kReceiveTimeoutMs);
  HINTERNET socket = open_socket(session.h);
  if (!socket) return;
  Shared& s = shared();
  bool owner = false;
  {
    std::lock_guard<std::mutex> lock(s.mutex);
    if (s.generation == generation) {
      s.socket = socket;
      owner = true;
    }
  }
  if (!owner) {
    WinHttpCloseHandle(socket);
    return;
  }
  read_chat(socket, channel, generation);
  {
    std::lock_guard<std::mutex> lock(s.mutex);
    if (s.generation != generation) return;   // start() has taken the socket and closes it
    s.socket = nullptr;
  }
  WinHttpCloseHandle(socket);
}

void run(std::string channel, unsigned generation) {
  DWORD wait_ms = 2000;
  while (is_current(generation)) {
    const ULONGLONG began = GetTickCount64();
    try {
      connect_once(channel, generation);
    } catch (...) {
      // Out of memory or the like: try again later instead of taking the game down.
    }
    {
      std::lock_guard<std::mutex> lock(shared().mutex);
      if (shared().generation != generation) return;
      shared().state = "connecting";
    }
    if (GetTickCount64() - began > 60000) wait_ms = 2000;   // it worked for a while: start over with short waits
    for (DWORD waited = 0; waited < wait_ms && is_current(generation); waited += 200) Sleep(200);
    if (wait_ms < 60000) wait_ms *= 2;
  }
}

bool valid_channel(const std::string& channel) {
  if (channel.size() > 25) return false;
  for (char c : channel) {
    if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_')) return false;
  }
  return true;
}

// 7TV ------------------------------------------------------------------------------------------------------------

constexpr size_t kMaxList = 8 * 1024 * 1024;
constexpr size_t kMaxImage = 1024 * 1024;

struct Emotes {
  std::mutex mutex;
  std::deque<std::function<void()>> jobs;
  bool working = false;
  std::string channel;          // Twitch id the list belongs to
  std::string list;
  bool list_ready = false;
  std::map<std::string, std::string> images;   // emote id -> path, "failed" or "" while it loads
};

Emotes& emotes_state() {
  static Emotes* e = new Emotes;
  return *e;
}

void work() {
  Emotes& e = emotes_state();
  for (;;) {
    std::function<void()> job;
    {
      std::lock_guard<std::mutex> lock(e.mutex);
      if (e.jobs.empty()) {
        e.working = false;
        return;
      }
      job = std::move(e.jobs.front());
      e.jobs.pop_front();
    }
    try {
      job();
    } catch (...) {
    }
  }
}

// Call with the lock held.
void add_job(std::function<void()> job) {
  Emotes& e = emotes_state();
  e.jobs.push_back(std::move(job));
  if (e.working) return;
  std::thread(work).detach();
  e.working = true;
}

// GET, or POST when there is a body. False unless the answer is 200 and not larger than the limit.
bool http(const wchar_t* host, const std::wstring& path, const std::string& body, size_t limit, std::string& out) {
  out.clear();
  Handle session(WinHttpOpen(L"TwitchWorkers", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME,
                             WINHTTP_NO_PROXY_BYPASS, 0));
  if (!session.h) return false;
  WinHttpSetTimeouts(session.h, 10000, 10000, 10000, 10000);
  Handle connection(WinHttpConnect(session.h, host, INTERNET_DEFAULT_HTTPS_PORT, 0));
  if (!connection.h) return false;
  Handle request(WinHttpOpenRequest(connection.h, body.empty() ? L"GET" : L"POST", path.c_str(), nullptr,
                                    WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE));
  if (!request.h) return false;
  DWORD never = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
  WinHttpSetOption(request.h, WINHTTP_OPTION_REDIRECT_POLICY, &never, sizeof never);
  const DWORD size = static_cast<DWORD>(body.size());
  if (!WinHttpSendRequest(request.h, body.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : L"Content-Type: application/json",
                          body.empty() ? 0 : static_cast<DWORD>(-1), const_cast<char*>(body.data()), size, size, 0) ||
      !WinHttpReceiveResponse(request.h, nullptr)) {
    return false;
  }
  DWORD status = 0, length = sizeof status;
  if (!WinHttpQueryHeaders(request.h, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                           &status, &length, WINHTTP_NO_HEADER_INDEX) || status != 200) {
    return false;
  }
  char buffer[16384];
  for (;;) {
    DWORD got = 0;
    if (!WinHttpReadData(request.h, buffer, sizeof buffer, &got)) return false;
    if (got == 0) return true;
    out.append(buffer, got);
    if (out.size() > limit) return false;
  }
}

bool query(const std::string& graphql, std::string& out) {
  return http(L"7tv.io", L"/v3/gql", "{\"query\":\"" + graphql + "\"}", kMaxList, out);
}

bool valid_emote_id(const std::string& id) {
  if (id.size() < 20 || id.size() > 32) return false;
  for (char c : id) if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))) return false;
  return true;
}

// The text after key, up to the next quote. Moves at behind it. "" if there is none before end.
std::string value_after(const std::string& json, const std::string& key, size_t& at, size_t end) {
  size_t from = json.find(key, at);
  if (from == std::string::npos || from >= end) return "";
  from += key.size();
  const size_t to = json.find('"', from);
  if (to == std::string::npos) return "";
  at = to + 1;
  return json.substr(from, to - from);
}

// {"emotes":[{"id":"...","name":"..."},...]} -> "<id> <name>" lines. We ask for exactly these two fields, so no full
// JSON reader is needed. A name with an escaped character is left out.
std::string emote_lines(const std::string& json) {
  std::string out;
  size_t at = json.find("\"emotes\":[");
  while (at != std::string::npos) {
    const size_t end = json.find('}', at);
    if (end == std::string::npos) break;
    const std::string id = value_after(json, "\"id\":\"", at, end);
    const std::string name = value_after(json, "\"name\":\"", at, std::string::npos);
    if (!valid_emote_id(id) || name.empty()) break;
    if (name.find_first_of("\\ \n") == std::string::npos) out += id + " " + name + "\n";
    if (json[at - 1] != '"' || json.compare(at, 2, "},") != 0) break;
    ++at;
  }
  return out;
}

void load_list(const std::string& channel) {
  std::string json, lines;
  if (query("{ namedEmoteSet(name: GLOBAL) { emotes { id name } } }", json)) lines = emote_lines(json);
  if (query("{ userByConnection(platform: TWITCH, id: \\\"" + channel + "\\\") { connections { platform emote_set_id } } }",
            json)) {
    size_t at = json.find("\"platform\":\"TWITCH\"");
    if (at != std::string::npos) {
      const std::string set = value_after(json, "\"emote_set_id\":\"", at, json.find('}', at));
      // The channel's emotes come last, so they win over a global one of the same name.
      if (valid_emote_id(set) && query("{ emoteSet(id: \\\"" + set + "\\\") { emotes { id name } } }", json)) {
        lines += emote_lines(json);
      }
    }
  }
  Emotes& e = emotes_state();
  std::lock_guard<std::mutex> lock(e.mutex);
  if (e.channel != channel) return;
  e.list = lines;
  e.list_ready = true;
}

std::wstring wide(const std::string& ascii) { return std::wstring(ascii.begin(), ascii.end()); }

// %TEMP%\TwitchWorkers\<id>.png
std::wstring image_path(const std::string& id) {
  wchar_t temp[MAX_PATH + 1];
  const DWORD length = GetTempPathW(MAX_PATH + 1, temp);
  if (length == 0 || length > MAX_PATH) return L"";
  const std::wstring folder = std::wstring(temp) + L"TwitchWorkers";
  CreateDirectoryW(folder.c_str(), nullptr);
  return folder + L"\\" + wide(id) + L".png";
}

std::string utf8(const std::wstring& text) {
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), &out[0], size, nullptr, nullptr);
  return out;
}

bool write_file(const std::wstring& path, const std::string& data) {
  const std::wstring part = path + L".part";
  HANDLE file = CreateFileW(part.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const bool ok = WriteFile(file, data.data(), static_cast<DWORD>(data.size()), &written, nullptr) && written == data.size();
  CloseHandle(file);
  return ok && MoveFileExW(part.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING);
}

void load_image(const std::string& id) {
  const std::wstring path = image_path(id);
  std::string result = "failed", data;
  if (!path.empty()) {
    if (GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES) {
      result = utf8(path);
    } else {
      // Animated emotes have their first picture under "2x_static", the others only "2x".
      const std::wstring base = L"/emote/" + wide(id);
      const bool got = http(L"cdn.7tv.app", base + L"/2x_static.png", "", kMaxImage, data) ||
                       http(L"cdn.7tv.app", base + L"/2x.png", "", kMaxImage, data);
      if (got && data.compare(0, 8, "\x89PNG\r\n\x1a\n") == 0 && write_file(path, data)) result = utf8(path);
    }
  }
  Emotes& e = emotes_state();
  std::lock_guard<std::mutex> lock(e.mutex);
  e.images[id] = result;
}

}  // namespace

DCT_EXPORT const char* start(const char* text) {
  try {
    std::string channel = text;
    for (char& c : channel) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    if (!valid_channel(channel)) return "error: not a channel name";
    Shared& s = shared();
    Handle old(nullptr);   // closed after the lock is gone, because the reading thread may be waiting for it
    std::lock_guard<std::mutex> lock(s.mutex);
    if (channel == s.channel) return "ok";
    ++s.generation;
    std::swap(old.h, s.socket);
    s.channel.clear();   // stays empty if the thread can't be started, so the next start() tries again
    s.lines.clear();
    s.state = "stopped";
    if (channel.empty()) return "ok";
    std::thread(run, channel, s.generation).detach();
    s.channel = channel;
    s.state = "connecting";
    return "ok";
  } catch (...) {
    return "error: could not start";
  }
}

DCT_EXPORT const char* poll(const char*) {
  static std::string out;
  try {
    Shared& s = shared();
    std::lock_guard<std::mutex> lock(s.mutex);
    out = s.state;
    for (const std::string& line : s.lines) out += "\n" + line;
    s.lines.clear();
    return out.c_str();
  } catch (...) {
    return nullptr;
  }
}

DCT_EXPORT const char* emotes(const char* text) {
  try {
    const std::string channel = text;
    if (channel.empty() || channel.size() > 20 || channel.find_first_not_of("0123456789") != std::string::npos) {
      return "error: not a Twitch id";
    }
    Emotes& e = emotes_state();
    std::lock_guard<std::mutex> lock(e.mutex);
    if (channel == e.channel) return "ok";
    add_job([channel] { load_list(channel); });
    e.channel = channel;
    e.list_ready = false;
    return "ok";
  } catch (...) {
    return "error: could not start";
  }
}

DCT_EXPORT const char* emote_list(const char*) {
  static std::string out;
  try {
    Emotes& e = emotes_state();
    std::lock_guard<std::mutex> lock(e.mutex);
    if (!e.list_ready) return nullptr;
    e.list_ready = false;
    out = std::move(e.list);
    e.list.clear();
    return out.c_str();
  } catch (...) {
    return nullptr;
  }
}

DCT_EXPORT const char* image(const char* text) {
  static std::string out;
  try {
    const std::string id = text;
    if (!valid_emote_id(id)) return "failed";
    Emotes& e = emotes_state();
    std::lock_guard<std::mutex> lock(e.mutex);
    const auto known = e.images.find(id);
    if (known == e.images.end()) {
      add_job([id] { load_image(id); });
      e.images[id] = "";
      return nullptr;
    }
    if (known->second.empty()) return nullptr;
    out = known->second;
    return out.c_str();
  } catch (...) {
    return "failed";
  }
}
