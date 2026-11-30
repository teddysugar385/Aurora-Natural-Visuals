#!/usr/bin/env python3
"""Package the pack folder into a .mcpack that Minecraft accepts.

Bedrock is strict about the archive layout: `manifest.json` must sit at the
root of the zip, `subpacks/<folder>/` must keep its exact name, and no tooling
or build output may be shipped inside. This script does that deterministically
(sorted entries, fixed timestamps, deflate) so two builds of the same source
produce the same bytes.

    python tools/build_mcpack.py                 # -> dist/Aurora-Natural-Visuals-2.0.mcpack
    python tools/build_mcpack.py --verify        # also re-open the archive and check it
    python tools/build_mcpack.py --zip-only      # .zip instead of .mcpack (for sideloading)
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import zipfile

EXCLUDE_DIRS = {".git", ".github", "build", "dist", "tools", "__pycache__", ".vscode"}
EXCLUDE_FILES = {".DS_Store", "Thumbs.db"}


def collect(root):
    entries = []
    for base, dirs, names in os.walk(root):
        dirs[:] = sorted(d for d in dirs if d not in EXCLUDE_DIRS)
        for name in sorted(names):
            if name in EXCLUDE_FILES or name.endswith("~"):
                continue
            full = os.path.join(base, name)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            entries.append((full, rel))
    entries.sort(key=lambda pair: pair[1])
    return entries


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pack", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    parser.add_argument("--out", default=None)
    parser.add_argument("--zip-only", action="store_true")
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args(argv)

    root = os.path.abspath(args.pack)
    manifest_path = os.path.join(root, "manifest.json")
    if not os.path.isfile(manifest_path):
        print("error: %s has no manifest.json" % root)
        return 2
    with open(manifest_path, "r", encoding="utf-8-sig") as handle:
        manifest = json.load(handle)
    name = (manifest.get("header", {}).get("name") or "pack").replace(" ", "-")
    if args.out:
        out_path = args.out
    else:
        extension = ".zip" if args.zip_only else ".mcpack"
        out_path = os.path.join(root, "dist", name + extension)
    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)

    entries = collect(root)
    if not any(rel == "manifest.json" for _, rel in entries):
        print("error: manifest.json did not make it into the archive")
        return 2

    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for full, rel in entries:
            info = zipfile.ZipInfo(rel, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            with open(full, "rb") as handle:
                archive.writestr(info, handle.read())

    total = sum(os.path.getsize(full) for full, _ in entries)
    print("wrote %s" % out_path)
    print("  %d entries, %.2f MB uncompressed, %.2f MB on disk"
          % (len(entries), total / 1048576.0, os.path.getsize(out_path) / 1048576.0))

    if args.verify:
        with zipfile.ZipFile(out_path) as archive:
            bad = archive.testzip()
            names = archive.namelist()
        if bad:
            print("error: corrupt entry %s" % bad)
            return 1
        if "manifest.json" not in names:
            print("error: manifest.json is not at the archive root")
            return 1
        stray = [n for n in names if n.split("/")[0] in EXCLUDE_DIRS]
        if stray:
            print("error: excluded paths leaked into the archive: %s" % stray[:5])
            return 1
        declared = [pack.get("folder_name") for pack in manifest.get("subpacks", [])]
        for folder in declared:
            if not folder:
                continue
            if not any(n.startswith("subpacks/%s/" % folder) for n in names):
                print("error: declared subpack '%s' is empty in the archive" % folder)
                return 1
        print("  verified: %d entries, manifest at root, %d subpack(s) present"
              % (len(names), len(declared)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
