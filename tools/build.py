#!/usr/bin/env python3
"""Validate the mod folder and package it as dist/<id>-v<version>.zip."""

import argparse
import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD_DIR = ROOT / "mod" / "TwitchWorkers"
DIST_DIR = ROOT / "dist"


def load_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError as error:
        sys.exit(f"{path.relative_to(ROOT)}: invalid JSON: {error}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="release tag, must be v<version>")
    args = parser.parse_args()

    files = sorted(p for p in MOD_DIR.rglob("*") if p.is_file())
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

    DIST_DIR.mkdir(exist_ok=True)
    target = DIST_DIR / f"{manifest['id']}-v{version}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            archive.write(path, path.relative_to(MOD_DIR.parent))
    print(target.relative_to(ROOT))


if __name__ == "__main__":
    main()
