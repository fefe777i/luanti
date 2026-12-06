#!/usr/bin/env python3
"""Renders the .bbmodel (Blockbench) 'формик' run animation to a sprite strip.
python3 render_formik.py model.bbmodel out_dir   -> ws47_formik_run.png (8 frames, 128x128 stacked vertically)"""
import sys, json, base64, io, math
import numpy as np
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
j = json.load(open(src))
tex = Image.open(io.BytesIO(base64.b64decode(j["textures"][0]["source"].split(",", 1)[1]))).convert("RGBA")
TW, TH = tex.size; TA = np.array(tex)
RW, RH = j["resolution"]["width"], j["resolution"]["height"]
el = {e["uuid"]: e for e in j["elements"]}
gr = {g["uuid"]: g for g in j["groups"]}
anim = [a for a in j["animations"] if a["name"] == "бег"][0]

def f(v):
    try: return float(v)
    except: return 0.0
def rot(r):
    x, y, z = [math.radians(f(v)) for v in r]
    cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]); Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]); Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Rz @ Ry @ Rx
def about(R, o, p=(0, 0, 0)):
    M = np.eye(4); M[:3, :3] = R; o = np.array(o, float); M[:3, 3] = o - R @ o + np.array(p, float); return M

def sample(kfs, ch, t, default):
    k = sorted([(f(x["time"]), [f(x["data_points"][0].get(a, 0)) for a in "xyz"]) for x in kfs if x["channel"] == ch])
    if not k: return default
    if t <= k[0][0]: return k[0][1]
    for (t0, v0), (t1, v1) in zip(k, k[1:]):
        if t0 <= t <= t1:
            w = (t - t0) / (t1 - t0) if t1 > t0 else 0
            return [a + (b - a) * w for a, b in zip(v0, v1)]
    return k[-1][1]

# camera: model front (-Z) points to screen-right, 3/4 view from above
YAW, PITCH = math.radians(-62), math.radians(10)
CAM = np.array([[math.cos(YAW), 0, math.sin(YAW)], [0, 1, 0], [-math.sin(YAW), 0, math.cos(YAW)]])
CAM = np.array([[1, 0, 0], [0, math.cos(PITCH), -math.sin(PITCH)], [0, math.sin(PITCH), math.cos(PITCH)]]) @ CAM
S = 128; PPU = 7.2
FACES = {  # corner: (right vector, down vector, face centre selector)
 "north": ((-1, 0, 0), (0, -1, 0), (0, 0, -1)), "south": ((1, 0, 0), (0, -1, 0), (0, 0, 1)),
 "east": ((0, 0, -1), (0, -1, 0), (1, 0, 0)), "west": ((0, 0, 1), (0, -1, 0), (-1, 0, 0)),
 "up": ((1, 0, 0), (0, 0, 1), (0, 1, 0)), "down": ((1, 0, 0), (0, 0, -1), (0, -1, 0))}

def render(t):
    img = np.zeros((S, S, 4), np.uint8); zb = np.full((S, S), -1e9)
    anims = anim["animators"]
    def draw(node, M):
        if isinstance(node, str):
            e = el[node]
            if e.get("name") == "ВОТЕРМАРКА" or e.get("visibility") is False: return
            Me = M
            if e.get("rotation"): Me = M @ about(rot(e["rotation"]), e["origin"])
            fr, to = [np.array(v, float) for v in (e["from"], e["to"])]
            ctr = (fr + to) / 2; ext = (to - fr) / 2
            for name, fc in e["faces"].items():
                if fc.get("texture") is None: continue
                r, d, n = [np.array(v, float) for v in FACES[name]]
                c = ctr + n * ext
                half_r = np.abs(r) * ext; half_d = np.abs(d) * ext
                if (half_r.sum() == 0) or (half_d.sum() == 0): continue
                R = r * half_r.sum(); D = d * half_d.sum()
                # corners: top-left, top-right, bottom-left, bottom-right
                P = [c - R + (-D), c + R - D, c - R + D, c + R + D]
                P = [(Me @ np.append(p, 1))[:3] for p in P]
                P = [CAM @ p for p in P]
                scr = [(S / 2 + (-p[2]) * PPU, S - 10 - (p[1] + 0) * PPU - 0, p[0]) for p in P]
                u1, v1, u2, v2 = fc["uv"]
                for tri, uvs in (((0, 1, 2), ((0, 0), (1, 0), (0, 1))), ((1, 3, 2), ((1, 0), (1, 1), (0, 1)))):
                    (ax, ay, az), (bx, by, bz), (cx, cy, cz) = [scr[i] for i in tri]
                    den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
                    if abs(den) < 1e-9: continue
                    for y in range(max(0, int(min(ay, by, cy))), min(S, int(max(ay, by, cy)) + 2)):
                        for x in range(max(0, int(min(ax, bx, cx))), min(S, int(max(ax, bx, cx)) + 2)):
                            l1 = ((by - cy) * (x + .5 - cx) + (cx - bx) * (y + .5 - cy)) / den
                            l2 = ((cy - ay) * (x + .5 - cx) + (ax - cx) * (y + .5 - cy)) / den; l3 = 1 - l1 - l2
                            if min(l1, l2, l3) < -1e-6: continue
                            z = l1 * az + l2 * bz + l3 * cz
                            if z <= zb[y, x]: continue
                            a = l1 * uvs[0][0] + l2 * uvs[1][0] + l3 * uvs[2][0]; b = l1 * uvs[0][1] + l2 * uvs[1][1] + l3 * uvs[2][1]
                            u = (u1 + (u2 - u1) * a) * TW / RW; v = (v1 + (v2 - v1) * b) * TH / RH
                            tx, ty = min(TW - 1, max(0, int(u))), min(TH - 1, max(0, int(v)))
                            px = TA[ty, tx]
                            if px[3] < 128: continue
                            zb[y, x] = z
                            img[y, x] = px
            return
        g = gr[node["uuid"]]
        rr = list(g.get("rotation") or [0, 0, 0]); pp = [0, 0, 0]
        ph = 2 * math.pi * t / anim["length"]
        nm = g["name"]
        add = {"all": ([-10, 0, 0], [0, 0.35 * abs(math.sin(2 * ph)), 0]),
               "right_leg": ([38 * math.sin(ph), 0, 0], [0, 0, 0]), "left_leg3": ([38 * math.sin(ph), 0, 0], [0, 0, 0]),
               "left_leg": ([38 * math.sin(ph + math.pi), 0, 0], [0, 0, 0]), "right_leg3": ([38 * math.sin(ph + math.pi), 0, 0], [0, 0, 0]),
               "right_leg2": ([55 * max(0, math.sin(ph + 1.6)), 0, 0], [0, 0, 0]), "left_leg4": ([55 * max(0, math.sin(ph + 1.6)), 0, 0], [0, 0, 0]),
               "left_leg2": ([55 * max(0, math.sin(ph + math.pi + 1.6)), 0, 0], [0, 0, 0]), "right_leg4": ([55 * max(0, math.sin(ph + math.pi + 1.6)), 0, 0], [0, 0, 0]),
               "right_arm": ([45 * math.sin(ph + math.pi), 0, 0], [0, 0, 0]), "left_arm": ([45 * math.sin(ph), 0, 0], [0, 0, 0]),
               "right_arm2": ([-35, 0, 0], [0, 0, 0]), "left_arm2": ([-35, 0, 0], [0, 0, 0])}.get(nm)
        if add:
            rr = [f(x) + y for x, y in zip(rr, add[0])]; pp = add[1]
        Mg = M @ about(rot(rr), g["origin"], pp)
        for c in node.get("children", []): draw(c, Mg)
    for n in j["outliner"]: draw(n, np.eye(4))
    return Image.fromarray(img)

N = 8
strip = Image.new("RGBA", (S, S * N))
for i in range(N): strip.paste(render(anim["length"] * i / N), (0, S * i))
strip.save(out + "/ws47_formik_run.png")
strip.crop((0, 0, S, S)).save(out + "/ws47_formik_still.png")
print("ok")
