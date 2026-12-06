#!/usr/bin/env python3
"""Draws the textures that mods/human_fortress references but does not ship.
Run:  python3 draw_missing.py <path to mods/human_fortress>   (needs Pillow)"""
import sys, os, json, base64, struct, random
from PIL import Image, ImageDraw
R = sys.argv[1]
T, M = os.path.join(R, "textures"), os.path.join(R, "models")
made = []
def save(im, folder, name):
    p = os.path.join(folder, name)
    if os.path.exists(p):
        return
    im.save(p); made.append(os.path.relpath(p, R))
def px(im, pts, c):
    for x, y in pts:
        if 0 <= x < im.width and 0 <= y < im.height: im.putpixel((x, y), c)
def load(n): return Image.open(os.path.join(T, n)).convert("RGBA")

# ---------- 16x16 command icons (same face as cmd_attack/cmd_build) ----------
atk, bld = load("human_fortress_cmd_attack.png"), load("human_fortress_cmd_build.png")
def face():
    f = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for y in range(16):
        for x in range(16):
            a, b = atk.getpixel((x, y)), bld.getpixel((x, y))
            if a == b and a[3] > 0 and x < 11: f.putpixel((x, y), a)
    return f
ex = load("human_fortress_cmd_exit.png").transpose(Image.FLIP_LEFT_RIGHT)
g = Image.new("RGBA", ex.size)
for y in range(16):
    for x in range(16):
        r, gg, b, a = ex.getpixel((x, y)); g.putpixel((x, y), (gg, r, b, a))
save(g, T, "human_fortress_cmd_enter.png")

rep = face(); d = ImageDraw.Draw(rep)
d.line([(14, 2), (8, 8)], fill=(150, 150, 160, 255), width=2)           # wrench handle
d.rectangle([12, 1, 15, 4], fill=(200, 200, 210, 255)); d.rectangle([13, 2, 14, 3], fill=(0, 0, 0, 0))
d.line([(8, 8), (4, 12)], fill=(120, 80, 40, 255), width=2)
px(rep, [(9, 7), (10, 6)], (230, 230, 240, 255))
save(rep, T, "human_fortress_cmd_repair.png")

des = face(); d = ImageDraw.Draw(des)
d.ellipse([7, 5, 14, 12], fill=(40, 40, 45, 255), outline=(15, 15, 18, 255))
px(des, [(9, 7), (10, 7)], (110, 110, 120, 255))
d.line([(11, 5), (13, 2)], fill=(130, 90, 40, 255)); px(des, [(14, 1), (13, 1), (14, 2)], (255, 200, 40, 255)); px(des, [(15, 0)], (255, 90, 20, 255))
save(des, T, "human_fortress_cmd_destroy.png")

# ---------- resource items ----------
st = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(st)
d.polygon([(2, 12), (3, 6), (7, 3), (11, 5), (13, 12), (8, 14)], fill=(128, 128, 134, 255), outline=(60, 60, 66, 255))
d.polygon([(3, 6), (7, 3), (11, 5), (8, 8)], fill=(170, 170, 176, 255))
d.polygon([(8, 8), (11, 5), (13, 12), (8, 14)], fill=(98, 98, 104, 255))
px(st, [(5, 7), (6, 6), (10, 7)], (200, 200, 205, 255))
save(st, T, "human_fortress_stone_item.png")

wd = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(wd)
for y0 in (3, 8):
    d.rectangle([1, y0, 13, y0 + 4], fill=(140, 94, 52, 255), outline=(70, 44, 22, 255))
    d.ellipse([11, y0, 15, y0 + 4], fill=(205, 160, 100, 255), outline=(70, 44, 22, 255))
    px(wd, [(13, y0 + 2)], (120, 80, 40, 255))
    d.line([(3, y0 + 1), (9, y0 + 1)], fill=(170, 120, 70, 255))
save(wd, T, "human_fortress_wood_item.png")

# ---------- arrow (archer): 16x16 ----------
ar = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(ar)
d.line([(2, 13), (12, 3)], fill=(150, 105, 60, 255)); px(ar, [(13, 2), (14, 1), (13, 1), (14, 2), (15, 0)], (190, 190, 200, 255))
px(ar, [(1, 12), (2, 11), (1, 14), (3, 14)], (230, 230, 230, 255))
save(ar, T, "human_fortress_arrow.png")

# ---------- round level-up button 64x64 (normal / pressed / off) ----------
def round_btn(rim, mid, hi, arrow, shift=0):
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.ellipse([2, 2 + shift, 61, 61 + shift], fill=rim)
    d.ellipse([6, 6 + shift, 57, 57 + shift], fill=mid)
    d.ellipse([10, 9 + shift, 53, 36 + shift], fill=hi)
    d.polygon([(32, 14 + shift), (46, 32 + shift), (37, 32 + shift), (37, 48 + shift), (27, 48 + shift), (27, 32 + shift), (18, 32 + shift)], fill=arrow, outline=(40, 20, 0, 255))
    return im
save(round_btn((60, 30, 110, 255), (150, 70, 230, 255), (190, 120, 255, 200), (255, 220, 80, 255)), T, "hf_levelup_round.png")
save(round_btn((40, 20, 80, 255), (110, 45, 180, 255), (150, 90, 210, 160), (230, 180, 50, 255), 3), T, "hf_levelup_round_pressed.png")
save(round_btn((55, 55, 60, 255), (95, 95, 100, 255), (125, 125, 130, 170), (150, 150, 150, 255)), T, "hf_levelup_round_off.png")

# ---------- ether tree picture for the formspec: 64x64 ----------
et = Image.new("RGBA", (64, 64), (10, 10, 26, 255)); d = ImageDraw.Draw(et)
random.seed(47)
for _ in range(40): px(et, [(random.randrange(64), random.randrange(40))], (120, 140, 255, 255))
d.rectangle([28, 34, 36, 58], fill=(90, 60, 40, 255)); d.rectangle([24, 54, 40, 58], fill=(70, 46, 30, 255))
for cx, cy, r, c in [(32, 22, 18, (60, 80, 200, 255)), (22, 28, 11, (80, 100, 230, 255)), (42, 28, 11, (80, 100, 230, 255)), (32, 14, 10, (110, 140, 255, 255))]:
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
for _ in range(30):
    x, y = random.randrange(14, 50), random.randrange(6, 40)
    if et.getpixel((x, y))[:3] != (10, 10, 26): px(et, [(x, y)], (200, 230, 255, 255))
save(et, T, "human_fortress_ether_tree.png")

# ---------- big ether tree: medium texture, brighter, + enlarged mesh ----------
med = Image.open(os.path.join(M, "human_fortress_tree_medium.png")).convert("RGBA")
big = Image.new("RGBA", med.size)
for y in range(med.height):
    for x in range(med.width):
        r, gg, b, a = med.getpixel((x, y)); big.putpixel((x, y), (min(255, int(r * 1.1) + 12), min(255, int(gg * 1.1) + 12), min(255, int(b * 1.1) + 25), a))
save(big, M, "human_fortress_tree_big.png")
bo = os.path.join(M, "human_fortress_tree_big.obj")
if not os.path.exists(bo):
    out = []
    for l in open(os.path.join(M, "human_fortress_tree_medium.obj")):
        if l.startswith("v "):
            x, y, z = map(float, l.split()[1:4]); out.append("v %.5f %.5f %.5f\n" % (x * 1.6, (y + 0.5) * 1.6 - 0.5, z * 1.6))
        else: out.append(l)
    open(bo, "w").write("".join(out)); made.append(os.path.relpath(bo, R))

# ---------- miner skin (64x32 standard layout) ----------
def rect(im, x, y, w, h, c): ImageDraw.Draw(im).rectangle([x, y, x + w - 1, y + h - 1], fill=c)
def box(im, ox, oy, w, h, dp, c_top, c_front, c_side, c_bot=None):
    rect(im, ox + dp, oy, w, dp, c_top); rect(im, ox + dp + w, oy, w, dp, c_bot or c_top)
    rect(im, ox, oy + dp, dp, h, c_side); rect(im, ox + dp, oy + dp, w, h, c_front)
    rect(im, ox + dp + w, oy + dp, dp, h, c_side); rect(im, ox + 2 * dp + w, oy + dp, w, h, c_side)
SK, HAIR, SHIRT, OVER, BOOT, HELM = (224, 172, 130, 255), (70, 45, 25, 255), (170, 60, 50, 255), (70, 90, 150, 255), (60, 40, 25, 255), (240, 190, 40, 255)
skin = Image.new("RGBA", (64, 32), (0, 0, 0, 0))
box(skin, 0, 0, 8, 8, 8, HAIR, SK, HAIR)                       # head
rect(skin, 8, 8, 8, 2, HAIR); px(skin, [(10, 12), (13, 12)], (30, 30, 30, 255)); rect(skin, 10, 14, 4, 1, (150, 90, 70, 255))
box(skin, 16, 16, 8, 12, 4, SHIRT, OVER, OVER)                  # body
box(skin, 40, 16, 4, 12, 4, SHIRT, SHIRT, SHIRT); rect(skin, 44, 26, 4, 2, SK)   # arm R
box(skin, 0, 16, 4, 12, 4, OVER, OVER, OVER); rect(skin, 4, 26, 4, 2, BOOT)      # leg R
skin.save(os.path.join(T, "human_fortress_miner_skin.png")) if not os.path.exists(os.path.join(T, "human_fortress_miner_skin.png")) else None
made.append("textures/human_fortress_miner_skin.png")
cl = Image.new("RGBA", (64, 32), (0, 0, 0, 0))                   # overlay: yellow helmet
rect(cl, 8, 0, 16, 8, HELM); rect(cl, 0, 8, 32, 3, HELM); rect(cl, 12, 11, 1, 1, (255, 255, 200, 255))
save(cl, T, "human_fortress_miner_clothes.png")

# ---------- player models 30_f/40/40_f/50_f : paint the UV islands per body part ----------
def paint(gltf, palette, size=64, seed=1):
    j = json.load(open(os.path.join(M, gltf)))
    b = j["buffers"][0]["uri"]; buf = base64.b64decode(b.split(",", 1)[1]) if b.startswith("data:") else open(os.path.join(M, b), "rb").read()
    def acc(i):
        a = j["accessors"][i]; bv = j["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]; ct = a["componentType"]
        fmt, sz = {5126: ("f", 4), 5123: ("H", 2), 5125: ("I", 4), 5121: ("B", 1)}[ct]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0); st = bv.get("byteStride") or n * sz
        return [struct.unpack_from("<%d%s" % (n, fmt), buf, off + k * st) for k in range(a["count"])]
    p = j["meshes"][0]["primitives"][0]; at = p["attributes"]
    uv = acc(at["TEXCOORD_0"]); nor = acc(at["NORMAL"]); jt = acc(at["JOINTS_0"]); wt = acc(at["WEIGHTS_0"])
    idx = [i[0] for i in acc(p["indices"])]
    jn = [j["nodes"][n]["name"] for n in j["skins"][0]["joints"]]
    def part(v):
        k = max(range(4), key=lambda q: wt[v][q]); return jn[jt[v][k]]
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0)); rnd = random.Random(seed)
    for t in range(0, len(idx), 3):
        vs = idx[t:t + 3]; nm = part(vs[0]); n = nor[vs[0]]
        col = palette.get(nm, palette["torso"])
        sh = 1.12 if n[1] > 0.5 else 0.8 if n[1] < -0.5 else 1.0 - 0.06 * abs(n[0])
        P = [(uv[v][0] * size, uv[v][1] * size) for v in vs]
        x0, x1 = int(max(0, min(p[0] for p in P) - 1)), int(min(size - 1, max(p[0] for p in P) + 1))
        y0, y1 = int(max(0, min(p[1] for p in P) - 1)), int(min(size - 1, max(p[1] for p in P) + 1))
        (ax, ay), (bx, by), (cx, cy) = P; den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-9: continue
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                px_, py_ = x + .5, y + .5
                l1 = ((by - cy) * (px_ - cx) + (cx - bx) * (py_ - cy)) / den; l2 = ((cy - ay) * (px_ - cx) + (ax - cx) * (py_ - cy)) / den; l3 = 1 - l1 - l2
                if min(l1, l2, l3) >= -0.02:
                    k = sh * (1 + rnd.uniform(-.05, .05))
                    im.putpixel((x, y), tuple(max(0, min(255, int(c * k))) for c in col[:3]) + (255,))
    return im
base = {"head": (224, 172, 130), "armR": (224, 172, 130), "armL": (224, 172, 130)}
def pal(torso, legs, arms=None, head=(224, 172, 130)):
    return {"torso": torso, "legR": legs, "legL": legs, "root": torso, "head": head, "armR": arms or torso, "armL": arms or torso}
save(paint("player_lvl_30_f.gltf", pal((120, 60, 140), (70, 40, 90), (120, 60, 140))), M, "player_lvl_30_f.png")
save(paint("player_lvl_30_f.gltf", {k: (224, 172, 130) for k in ("torso", "legR", "legL", "root", "head", "armR", "armL")}), T, "player_lvl_30_f_skin.png")
save(paint("player_lvl_40.gltf", pal((40, 90, 170), (50, 55, 90), (40, 90, 170), (224, 172, 130)), seed=2), M, "player_lvl_40.png")
save(paint("player_lvl_40_f.gltf", pal((170, 60, 120), (80, 40, 90), (170, 60, 120)), seed=3), M, "player_lvl_40_f.png")
save(paint("player_lvl_50_f.gltf", pal((215, 175, 55), (120, 80, 40), (215, 175, 55)), seed=4), M, "player_lvl_50_f.png")
print("\n".join(sorted(set(made))))
