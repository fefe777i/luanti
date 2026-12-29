#!/usr/bin/env python3
"""Packs builtin/mainmenu into mods_dist/menu.zip + menu.json for the menu
auto-updater. Run in the repo root after changing the menu, then commit
builtin/mainmenu and mods_dist. The build number only grows on real changes."""
import hashlib, json, os, time, zipfile

SRC, OUT = os.path.join("builtin", "mainmenu"), "mods_dist"
STAMP = "ws47_menu_build.txt"
files = []
for dp, dn, fn in os.walk(SRC):
    dn[:] = sorted(d for d in dn if d != "tests")
    files += [os.path.join(dp, f) for f in sorted(fn) if f != STAMP]
h = hashlib.sha1()
for p in files:
    h.update(os.path.relpath(p, SRC).replace(os.sep, "/").encode())
    with open(p, "rb") as f:
        h.update(f.read())
digest = h.hexdigest()[:12]
try:
    with open(os.path.join(OUT, "menu.json")) as f:
        old = json.load(f)
except OSError:
    old = {}
if old.get("hash") == digest:
    print("menu not changed, build", old["build"])
    raise SystemExit
build = max(int(time.time()), old.get("build", 0) + 1)
with open(os.path.join(SRC, STAMP), "w") as f:
    f.write("%d\n" % build)
with zipfile.ZipFile(os.path.join(OUT, "menu.zip"), "w", zipfile.ZIP_DEFLATED) as z:
    for p in files + [os.path.join(SRC, STAMP)]:
        z.write(p, os.path.join("mainmenu", os.path.relpath(p, SRC)))
with open(os.path.join(OUT, "menu.json"), "w") as f:
    json.dump({"build": build, "hash": digest, "url": "menu.zip"}, f)
print("menu build", build)
