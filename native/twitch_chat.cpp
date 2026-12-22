// Reads a public Twitch chat for the Lua mod. It only ever connects to irc-ws.chat.twitch.tv (TLS), without an
// account: Twitch lets anyone read a public chat under a "justinfan" name. Nothing can be written to the chat.
//
//   start("channel")  begins reading a channel, "" stops. Returns "ok" or "error: ...".
//   poll("")          the state in the first line (stopped, connecting, connected), then the IRC lines since the last call.
//
// The lines are parsed in Lua (mod/TwitchWorkers/chat.lua).
#include <windows.h>
#include <winhttp.h>

#include <deque>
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
  if (!joined && command != "PRIVMSG" && command != "CLEARCHAT" && command != "CLEARMSG" && command != "NOTICE") return;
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
