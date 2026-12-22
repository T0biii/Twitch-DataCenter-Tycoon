// Loads the finished DLL like the ModKit does and joins a channel for real. Run by CI on Windows:
//   test_twitch_chat.exe <path to TwitchChat.dll> <channel>
#include <windows.h>

#include <cstdio>
#include <string>

using Fn = const char* (*)(const char*);

static std::string state_of(Fn poll) {
  const std::string answer = poll("");
  return answer.substr(0, answer.find('\n'));
}

static bool wait_for(Fn poll, const std::string& state) {
  for (int i = 0; i < 100; ++i) {
    if (state_of(poll) == state) return true;
    Sleep(200);
  }
  return false;
}

static int fail(const char* what) {
  std::printf("FAILED: %s\n", what);
  return 1;
}

int main(int argc, char** argv) {
  if (argc != 3) return fail("usage: test_twitch_chat <dll> <channel>");
  HMODULE dll = LoadLibraryA(argv[1]);
  if (!dll) return fail("the DLL does not load");
  const Fn start = reinterpret_cast<Fn>(reinterpret_cast<void*>(GetProcAddress(dll, "start")));
  const Fn poll = reinterpret_cast<Fn>(reinterpret_cast<void*>(GetProcAddress(dll, "poll")));
  if (!start || !poll) return fail("start or poll is missing");

  if (state_of(poll) != "stopped") return fail("not stopped at first");
  if (std::string(start("bad name\r\nJOIN #x")).rfind("error", 0) != 0) return fail("a bad name was accepted");
  if (std::string(start(argv[2])) != "ok") return fail("start");
  if (!wait_for(poll, "connected")) return fail("no connection to Twitch within 20 seconds");
  if (std::string(start("")) != "ok" || state_of(poll) != "stopped") return fail("stop");
  if (std::string(start(argv[2])) != "ok" || !wait_for(poll, "connected")) return fail("second connection");
  std::printf("passed\n");
  return 0;   // still connected on purpose: the game closes like this too
}
