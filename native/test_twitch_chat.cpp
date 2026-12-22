// Loads the finished DLL like the ModKit does, joins a channel and loads 7TV emotes for real. Run by CI on Windows:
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

  const Fn emotes = reinterpret_cast<Fn>(reinterpret_cast<void*>(GetProcAddress(dll, "emotes")));
  const Fn emote_list = reinterpret_cast<Fn>(reinterpret_cast<void*>(GetProcAddress(dll, "emote_list")));
  const Fn image = reinterpret_cast<Fn>(reinterpret_cast<void*>(GetProcAddress(dll, "image")));
  if (!emotes || !emote_list || !image) return fail("an emote function is missing");
  if (std::string(emotes("1\"}")) == "ok") return fail("a bad Twitch id was accepted");
  if (std::string(emotes("71092938")) != "ok") return fail("emotes");
  const char* answer = nullptr;
  for (int i = 0; i < 150 && !answer; ++i) {
    Sleep(200);
    answer = emote_list("");
  }
  const std::string list = answer ? answer : "";
  int count = 0;
  for (char c : list) count += c == '\n';
  std::printf("%d emotes\n", count);
  if (count < 100) return fail("the channel's emotes did not load");   // the global list alone has fewer
  const std::string id = list.substr(0, list.find(' '));
  answer = image("../../../some/other/file");
  if (!answer || std::string(answer) != "failed") return fail("a bad emote id was accepted");
  answer = image(id.c_str());
  for (int i = 0; i < 100 && !answer; ++i) {
    Sleep(200);
    answer = image(id.c_str());
  }
  if (!answer || std::string(answer) == "failed") return fail("the picture did not load");
  std::printf("picture: %s\npassed\n", answer);
  return 0;   // still connected on purpose: the game closes like this too
}
