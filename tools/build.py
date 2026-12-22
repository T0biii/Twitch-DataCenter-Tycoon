#!/usr/bin/env python3
"""Compile the DLL, validate the mod folder and package it as dist/<id>-v<version>.zip."""

import argparse
import json
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD_DIR = ROOT / "mod" / "TwitchWorkers"
DIST_DIR = ROOT / "dist"
COMPILER = "x86_64-w64-mingw32-g++"
FLAGS = ["-std=c++17", "-O2", "-Wall", "-Wextra", "-Werror", "-s", "-static"]


def load_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError as error:
        sys.exit(f"{path.relative_to(ROOT)}: invalid JSON: {error}")


def compile_native():
    if not shutil.which(COMPILER):
        sys.exit(f"{COMPILER} not found (Debian/Ubuntu: apt install g++-mingw-w64-x86-64-posix)")
    dll = MOD_DIR / "dll" / "TwitchChat.dll"
    dll.parent.mkdir(exist_ok=True)
    DIST_DIR.mkdir(exist_ok=True)
    # Without a time stamp the same source gives the same file, so a release can be compared with the code.
    subprocess.run([COMPILER, *FLAGS, "-shared", "-Wl,--no-insert-timestamp", "-o", dll,
                    ROOT / "native" / "twitch_chat.cpp", "-lwinhttp"], check=True)
    subprocess.run([COMPILER, *FLAGS, "-o", DIST_DIR / "test_twitch_chat.exe",
                    ROOT / "native" / "test_twitch_chat.cpp"], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="release tag, must be v<version>")
    args = parser.parse_args()

    compile_native()
    files = sorted(p for p in MOD_DIR.rglob("*") if p.is_file() and p.name != "config.json")
    for path in files:
        if path.suffix == ".json":
            load_json(path)

    manifest = load_json(MOD_DIR / "mod.json")
    for field in ("id", "name", "version"):
        if not isinstance(manifest.get(field), str) or not manifest[field]:
            sys.exit(f"mod.json: field '{field}' is missing")
    if manifest["id"] != MOD_DIR.name:
        sys.exit(f"mod.json: id '{manifest['id']}' does not match the folder '{MOD_DIR.name}'")

    version = manifest["version"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        sys.exit(f"mod.json: version '{version}' is not in the format 1.2.3")
    if args.tag and args.tag != f"v{version}":
        sys.exit(f"tag '{args.tag}' does not match version {version} in mod.json")

    target = DIST_DIR / f"{manifest['id']}-v{version}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            archive.write(path, path.relative_to(MOD_DIR.parent))
    print(target.relative_to(ROOT))


if __name__ == "__main__":
    main()
