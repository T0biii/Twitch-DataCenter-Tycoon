# Twitch DataCenter Tycoon

A mod for [DataCenter Tycoon](https://store.steampowered.com/app/5458740/DataCenter_Tycoon/) that brings Twitch chatters into the game as employees.

**Status:** Scaffold. So far the mod only writes one line to the log.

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

## Building

```sh
python3 tools/build.py
```

## Releasing

1. Bump `version` in `mod/TwitchWorkers/mod.json` and merge to `main`.
2. Push a matching tag, for example `git tag v0.1.0 && git push origin v0.1.0`.

The release workflow builds the ZIP and attaches it to a GitHub release. It fails if the tag and the version do not match.
