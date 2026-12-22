# Twitch DataCenter Tycoon

A mod for [DataCenter Tycoon](https://store.steampowered.com/app/5458740/DataCenter_Tycoon/) that brings Twitch chatters into the game as employees.

**Status:** In development. Names and speech bubbles work in the demo (single player). The mod can read a Twitch chat; turning chatters into employees comes next.

## Planned

- Employees are named after chatters from the streamer's Twitch chat, for example via `!job`.
- Chat messages appear above the employee's head, with spam protection.

## Technical basis (preliminary)

The scaffold follows the mod format of the unofficial [DCT ModKit](https://github.com/ModworksDCT/DCTModKit), which runs on top of UE4SS. 

| Path | Contents |
|---|---|
| `mod/TwitchWorkers/` | The mod, as it goes into `DCTMods/` in the game folder |
| `native/` | Source of the DLL that reads the Twitch chat and loads emotes, and its test |
| `tests/` | Lua tests |
| `tools/build.py` | Compiles the DLL, validates the mod and packages it into `dist/` |
| `.github/` | CI, release and Dependabot |

## Connecting to Twitch

Create `config.json` in the mod folder with the channel name:

```json
{ "channel": "yourchannel" }
```

No login is needed. The Lua side cannot open network connections, so a small DLL does it: `native/twitch_chat.cpp`. It reads the public chat of that channel from `irc-ws.chat.twitch.tv` without an account, and cannot write to it. For 7TV emotes it also connects to `7tv.io` (list of the channel's emotes) and `cdn.7tv.app` (their pictures, kept in `%TEMP%\TwitchWorkers`). It connects to nothing else. The binary is not in the repository; `tools/build.py` compiles it from the source.

| Setting | Meaning |
|---|---|
| `channel` | Twitch channel whose chat is read. Empty: off |
| `bubble_seconds` | How long a message stays above an employee, default 8 |
| `bubble_messages` | How many messages an employee shows at the same time, default 3 |
| `bubble_gap` | With all places taken, a new message replaces the oldest at most every so many seconds, default 3. Only the newest waiting message is shown |
| `emotes` | Show the 7TV emotes of the channel, and 7TV's global ones, as pictures. Default `true`. `false`: names as text, no connection to 7TV |
| `probe` | Test keys, see below |

Animated emotes show their first picture. Guests in co-op see the names of the emotes as text (untested).

## Running the probe

1. Install the mod together with the DCT ModKit 0.8.6 or newer.
2. Load a save with at least one employee and press Ctrl+F10.
3. Check whether the employees say "Hello ... number 1 ..." with two emotes as pictures and are called "TwitchTester1", "TwitchTester2" and so on. New candidates should be called "TwitchTester". Press the keys again to stack more messages.
4. The details are in `AITycoon/Binaries/Win64/ue4ss/UE4SS.log`.

Set `"probe": false` in `config.json` to turn it off.

## Building

Needs Python 3 and MinGW-w64 (`apt install g++-mingw-w64-x86-64-posix`).

```sh
python3 tools/build.py
lua5.4 tests/chat_test.lua
lua5.4 tests/employees_test.lua
lua5.4 tests/emotes_test.lua
```

## Releasing

1. Bump `version` in `mod/TwitchWorkers/mod.json` and merge to `main`.
2. Push a matching tag, for example `git tag v0.1.0 && git push origin v0.1.0`.

The release workflow builds the ZIP and attaches it to a GitHub release. It fails if the tag and the version do not match.
