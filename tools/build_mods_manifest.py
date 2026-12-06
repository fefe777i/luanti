#!/usr/bin/env python3
"""Builds mods_dist/ (one zip per mod + mods.json) for the in-game auto-updater.
Usage: python3 build_mods_manifest.py <folder with mods> [output folder=mods_dist]
Commit mods_dist/ to the repo (branch workshop47); the game downloads
.../mods_dist/mods.json and every zip whose "version" changed. Only changed mods
get new versions, so players download just those."""
import sys, os, json, hashlib, zipfile
src = sys.argv[1]; out = sys.argv[2] if len(sys.argv) > 2 else "mods_dist"
os.makedirs(out, exist_ok=True)
SKIP = (".bak", ".git", ".github", ".DS_Store")
mods = []
for name in sorted(os.listdir(src)):
    d = os.path.join(src, name)
    if not os.path.isdir(d) or name.startswith("."): continue
    files = []
    for dp, dn, fn in os.walk(d):
        dn[:] = sorted(x for x in dn if x not in SKIP)
        for f in sorted(fn):
            if not f.endswith(SKIP): files.append(os.path.join(dp, f))
    h = hashlib.sha1()
    for p in files:
        h.update(os.path.relpath(p, d).encode()); h.update(open(p, "rb").read())
    ver = h.hexdigest()[:12]
    zp = os.path.join(out, name + ".zip")
    with zipfile.ZipFile(zp, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for p in files: z.write(p, os.path.join(name, os.path.relpath(p, d)))
    mods.append({"name": name, "version": ver, "url": name + ".zip"})
json.dump({"mods": mods}, open(os.path.join(out, "mods.json"), "w"), indent=1)
print(len(mods), "mods ->", out)
