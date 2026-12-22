# Twitch DataCenter Tycoon

Mod für [DataCenter Tycoon](https://store.steampowered.com/app/5458740/DataCenter_Tycoon/), die Twitch-Chatter als Mitarbeiter ins Spiel bringt.

**Status:** Grundgerüst. Die Mod schreibt bisher nur eine Zeile ins Log.

## Geplant

- Mitarbeiter bekommen die Namen von Chattern aus dem Twitch-Chat des Streamers, zum Beispiel über `!job`.
- Chatnachrichten erscheinen über dem Kopf des Mitarbeiters, mit Spamschutz.

## Technik (vorläufig)

Das Gerüst folgt dem Mod-Format des inoffiziellen [DCT ModKit](https://github.com/ModworksDCT/DCTModKit), das auf UE4SS aufsetzt. Im Spiel getestet ist es noch nicht.

| Pfad | Inhalt |
|---|---|
| `mod/TwitchWorkers/` | Die Mod, wie sie nach `DCTMods/` im Spielordner kommt |
| `tools/build.py` | Prüft die Mod und packt sie nach `dist/` |
| `.github/` | CI, Release und Dependabot |

## Bauen

```sh
python3 tools/build.py
```

## Release

1. `version` in `mod/TwitchWorkers/mod.json` erhöhen und nach `main` mergen.
2. Einen passenden Tag pushen, zum Beispiel `git tag v0.1.0 && git push origin v0.1.0`.

Der Release-Workflow baut die ZIP und hängt sie an ein GitHub-Release. Passen Tag und Version nicht zusammen, bricht er ab.
