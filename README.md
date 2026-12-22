# Twitch DataCenter Tycoon

A mod for [DataCenter Tycoon](https://store.steampowered.com/app/5458740/DataCenter_Tycoon/) that brings Twitch chatters into the game as employees.

**Status:** Feasibility test. The mod contains a probe that checks whether employees can be renamed and given speech bubbles.

## Planned

- Employees are named after chatters from the streamer's Twitch chat, for example via `!job`.
- Chat messages appear above the employee's head, with spam protection.

## Technical basis (preliminary)

The scaffold follows the mod format of the unofficial [DCT ModKit](https://github.com/ModworksDCT/DCTModKit), which runs on top of UE4SS. It has not been tested in the game yet.

| Path | Contents |
|---|---|
| `mod/TwitchWorkers/` | The mod, as it goes into `DCTMods/` in the game folder |
| `tools/build.py` | Validates the mod and packages it into `dist/` |
| `.github/` | CI, release and Dependabot |

## Running the probe

1. Install the mod together with the DCT ModKit 0.8.6 or newer.
2. Load a save with at least one employee and press Ctrl+F10.
3. Check whether the employees say "Hello from chat!" and are called "TwitchTester1", "TwitchTester2" and so on. New candidates should be called "TwitchTester".
4. The details are in `AITycoon/Binaries/Win64/ue4ss/UE4SS.log`.

Set `"probe": false` in `config.json` to turn it off.

## Building

```sh
python3 tools/build.py
```

## Releasing

1. Bump `version` in `mod/TwitchWorkers/mod.json` and merge to `main`.
2. Push a matching tag, for example `git tag v0.1.0 && git push origin v0.1.0`.

The release workflow builds the ZIP and attaches it to a GitHub release. It fails if the tag and the version do not match.
