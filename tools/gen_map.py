"""Bakes the 2D map (game/ui/MapPanel.gd) from the game's own data, so every
road, house, river and label sits where it is in the 3D world.

    godot --headless --path D:/game --script res://tools/MapProbe.gd   (live samples -> artifacts/map/)
    python tools/gen_map.py

Inputs: assets/world (cells: 1 m heights + 8 masks + scatter; meta.json: roads,
rail, river, ponds, lots, resorts, hamlets), assets/mountains (the valley round
the village: heights, masks, trail, summits), artifacts/map/core_probe.bin
(water / paved / roofs sampled in the running game), city.json (the CityPlan's
houses and streets), pois.json (named places read from the live objects).

Writes assets/map/:
  world.jpg   4096 px, 1 m/px, the whole 4096 m square (north up: +x right, +z down)
  core.jpg    1666 px, 0.5 m/px, the village valley (drawn over world.jpg when zoomed in)
  map.json    both images' transforms (x0, z0, metres per pixel, size) and the labels
"""
import json
import math
import os
import struct

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORLD = os.path.join(ROOT, "assets", "world")
MOUNT = os.path.join(ROOT, "assets", "mountains")
PROBE = os.path.join(ROOT, "artifacts", "map")
OUT = os.path.join(ROOT, "assets", "map")

# palette (map style: light, soft, readable)
C_GRASS = np.array([200, 216, 156], float)
C_FOREST = np.array([142, 178, 112], float)
C_DIRT = np.array([216, 200, 160], float)
C_ROCK = np.array([186, 180, 168], float)
C_SAND = np.array([240, 228, 188], float)
C_PADDY = np.array([196, 214, 120], float)
C_WET = np.array([176, 206, 160], float)
C_SEA_SHALLOW = np.array([160, 212, 222], float)
C_SEA_DEEP = np.array([96, 162, 196], float)
C_WATER = (118, 184, 222)
C_WATER_EDGE = (84, 150, 196)
C_ROAD = (255, 255, 252)
C_ROAD_EDGE = (168, 156, 132)
C_DIRT_ROAD = (238, 220, 178)
C_DIRT_ROAD_EDGE = (176, 148, 104)
C_RAIL = (88, 84, 92)
C_HOUSE = (214, 176, 150)
C_HOUSE_EDGE = (160, 122, 100)
C_ROOF = (204, 120, 96)
C_ROOF_EDGE = (150, 82, 64)
C_PAVED = (236, 226, 204)
C_TRAIL = (150, 112, 72)


def log(*a):
    print(*a, flush=True)


def hillshade(h, mpp, strength=1.0):
    gz, gx = np.gradient(h, mpp)
    shade = np.zeros(h.shape, np.float32)
    # two lights (north-west key, a softer west fill) keep it readable without harsh shadows
    for (lx, ly, lz), w in (((-0.55, 0.62, -0.55), 0.75), ((-0.9, 0.7, 0.2), 0.25)):
        L = np.array([lx, ly, lz]) / np.linalg.norm([lx, ly, lz])
        ln = np.sqrt(gx ** 2 + gz ** 2 + 1.0)
        shade += w * np.clip((-gx * L[0] + L[1] - gz * L[2]) / ln, 0, 1)
    flat = (np.array([0, 1, 0]) @ np.array([-0.55, 0.62, -0.55]) / np.linalg.norm([-0.55, 0.62, -0.55])) * 0.75 + 0.25 * 0.7 / np.linalg.norm([-0.9, 0.7, 0.2])
    return 1.0 + (shade / flat - 1.0) * 0.55 * strength


def contours(h, step, mpp):
    """0..1 strength of a thin line at every `step` metres of height."""
    q = h / step
    f = np.abs(q - np.round(q))
    g = np.sqrt(sum(x ** 2 for x in np.gradient(q, mpp))) * mpp
    return np.clip(1.0 - f / np.maximum(g * 0.9, 1e-3), 0, 1) * (np.abs(h) > 1.0)


# ------------------------------------------------------------------ world (outer square)
def load_world():
    meta = json.load(open(os.path.join(WORLD, "meta.json"), encoding="utf-8"))
    cells, cell = meta["cells"], meta["cell"]
    nw = cells * cell + 1
    H = np.zeros((nw, nw), np.float32)
    M = np.zeros((nw, nw, 8), np.uint8)
    trees = np.zeros((nw // 4 + 1, nw // 4 + 1), np.float32)
    cs = cell + 1
    for j in range(cells):
        for i in range(cells):
            b = open(os.path.join(WORLD, "cells", "c_%d_%d.bin" % (i, j)), "rb").read()
            o = 20
            h = np.frombuffer(b, "<f4", cs * cs, o).reshape(cs, cs)
            o += cs * cs * 4
            m = np.frombuffer(b, np.uint8, cs * cs * 8, o).reshape(cs, cs, 8)
            o += cs * cs * 8 + cs * cs
            n = struct.unpack_from("<I", b, o)[0]
            o += 4
            rec = np.frombuffer(b, "<f4", n * 8, o).reshape(n, 8)
            H[j * cell:j * cell + cs, i * cell:i * cell + cs] = h
            M[j * cell:j * cell + cs, i * cell:i * cell + cs] = m
            t = rec[rec[:, 0] <= 10]
            if len(t):
                ix = ((t[:, 1] - meta["x0"]) / 4).astype(int).clip(0, trees.shape[1] - 1)
                iz = ((t[:, 3] - meta["z0"]) / 4).astype(int).clip(0, trees.shape[0] - 1)
                np.add.at(trees, (iz, ix), 1.0)
    log("world cells read", H.shape)
    return meta, H, M, trees


def paint_ground(H, M, trees_density, mpp, sea_level=0.0):
    m = M.astype(np.float32) / 255.0
    col = (m[..., 0:1] * C_GRASS + m[..., 1:2] * C_DIRT + m[..., 2:3] * C_ROCK + m[..., 3:4] * C_SAND
           + m[..., 5:6] * C_PADDY + m[..., 6:7] * C_DIRT * 0.9 + m[..., 7:8] * C_DIRT)
    wsum = m[..., [0, 1, 2, 3, 5, 6, 7]].sum(-1, keepdims=True)
    col = np.where(wsum > 0.05, col / np.maximum(wsum, 1e-3), C_GRASS)
    col = col * (1 - 0.35 * m[..., 4:5]) + C_WET * 0.35 * m[..., 4:5]
    if trees_density is not None:
        col = col * (1 - trees_density[..., None]) + C_FOREST * trees_density[..., None]
    col = col * hillshade(H, mpp)[..., None]
    c = contours(H, 20.0, mpp)
    col = col * (1 - 0.10 * c[..., None])
    sea = H < sea_level - 0.15
    depth = np.clip(-(H - sea_level) / 12.0, 0, 1)[..., None]
    wc = C_SEA_SHALLOW * (1 - depth) + C_SEA_DEEP * depth
    col = np.where(sea[..., None], wc, col)
    # a pale surf line along the coast
    shore = ndimage.binary_dilation(sea, iterations=2) & ~sea
    col[shore] = col[shore] * 0.5 + np.array([250, 248, 236]) * 0.5
    return np.clip(col, 0, 255).astype(np.uint8)


def to_px(x0, z0, mpp):
    return lambda x, z: ((x - x0) / mpp, (z - z0) / mpp)


def polyline(d, pts, P, width_px, fill, edge=None, edge_px=1.5):
    xy = [P(p[0], p[1]) for p in pts]
    if len(xy) < 2:
        return
    if edge is not None:
        d.line(xy, fill=edge, width=max(1, int(round(width_px + 2 * edge_px))), joint="curve")
    d.line(xy, fill=fill, width=max(1, int(round(width_px))), joint="curve")


def lot_poly(lot, P):
    c, s = math.cos(lot["yaw"]), math.sin(lot["yaw"])
    out = []
    for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        uu, vv = u * lot["w"] / 2, v * lot["d"] / 2
        out.append(P(lot["x"] + uu * c + vv * s, lot["z"] - uu * s + vv * c))
    return out


def bake_world(meta, H, M, trees, city, core_img, core_rect):
    S = 4096
    mpp = (meta["cells"] * meta["cell"]) / S
    x0, z0 = meta["x0"], meta["z0"]
    h = H[:S, :S]
    msk = M[:S, :S]
    td = ndimage.zoom(ndimage.gaussian_filter(trees, 1.2), 4, order=1)[:S, :S]
    td = np.clip(td / 3.0, 0, 0.75).astype(np.float32)
    img = Image.fromarray(paint_ground(h, msk, td, mpp))
    P = to_px(x0, z0, mpp)
    d = ImageDraw.Draw(img)
    # river, ponds
    riv = meta["river"]
    polyline(d, riv, P, meta.get("river_width", 30.0) / mpp + 2, C_WATER_EDGE)
    polyline(d, riv, P, meta.get("river_width", 30.0) / mpp, C_WATER)
    for p in meta["ponds"]:
        cx, cz = P(p["x"], p["z"])
        r = p["r"] / mpp
        d.ellipse([cx - r - 1.5, cz - r - 1.5, cx + r + 1.5, cz + r + 1.5], fill=C_WATER_EDGE)
        d.ellipse([cx - r, cz - r, cx + r, cz + r], fill=C_WATER)
    # roads: dirt first, asphalt over; the city plan's streets and alleys
    for r in meta["roads"]:
        if r["kind"] == "dirt":
            polyline(d, r["pts"], P, max(r["width"] / mpp, 2.5), C_DIRT_ROAD, C_DIRT_ROAD_EDGE, 1.2)
    for s in city.get("streets", []):
        if s["kind"] == "alley":
            polyline(d, s["pts"], P, max(s["w"] / mpp, 1.5), (244, 238, 226))
    roads = [r for r in meta["roads"] if r["kind"] != "dirt"]
    streets = [s for s in city.get("streets", []) if s["kind"] != "alley"]
    for r in roads:
        polyline(d, r["pts"], P, 0, C_ROAD_EDGE, C_ROAD_EDGE, (max(r["width"] / mpp, 3.0) + 3) / 2)
    for s in streets:
        polyline(d, s["pts"], P, 0, C_ROAD_EDGE, C_ROAD_EDGE, (max(s["w"] / mpp, 2.5) + 2.5) / 2)
    for r in roads:
        polyline(d, r["pts"], P, max(r["width"] / mpp, 3.0), C_ROAD)
    for s in streets:
        polyline(d, s["pts"], P, max(s["w"] / mpp, 2.5), C_ROAD)
    # bridges
    for b in meta.get("bridges", []):
        a, c = P(b["x0"], b["z0"]), P(b["x1"], b["z1"])
        d.line([a, c], fill=(120, 110, 100), width=int(b["width"] / mpp + 4))
        d.line([a, c], fill=C_ROAD, width=int(b["width"] / mpp))
    # houses: city plan, hamlets, resorts, stations
    for b in city.get("buildings", []):
        poly = lot_poly({"x": b[0], "z": b[1], "yaw": b[2], "w": b[3], "d": b[4]}, P)
        d.polygon(poly, fill=C_HOUSE, outline=C_HOUSE_EDGE)
    for lot in meta["lots"]:
        if lot["zone"] == "city" and lot.get("kind") not in ("market", "station"):
            continue
        fill = {"rail_station": (196, 150, 128), "pool": C_WATER, "market": (230, 190, 120)}.get(lot.get("kind"), C_HOUSE)
        d.polygon(lot_poly(lot, P), fill=fill, outline=C_HOUSE_EDGE)
    for res in meta.get("resorts", []):
        a, c = P(*res["pier"][0]), P(*res["pier"][1])
        d.line([a, c], fill=(170, 136, 96), width=max(2, int(res.get("pier_width", 3.0) / mpp)))
    # railway: dark line with white ticks
    rp = [(q[0], q[1]) for q in meta["rail"]["pts"]]
    rp.append(rp[0])
    polyline(d, rp, P, 4.0, C_RAIL)
    xy = [P(*q) for q in rp]
    for k in range(0, len(xy) - 1, 6):
        d.line([xy[k], xy[min(k + 3, len(xy) - 1)]], fill=(250, 250, 250), width=2)
    # the village valley: the core image, scaled down, pasted over its rect
    cx0, cz0, cw = core_rect
    a = P(cx0, cz0)
    size = int(round(cw / mpp))
    small = core_img.resize((size, size), Image.LANCZOS)
    # feathered edge so the valley blends into the world terrain round it
    fe = 70
    yy, xx = np.mgrid[0:size, 0:size]
    edge = np.minimum(np.minimum(xx, size - 1 - xx), np.minimum(yy, size - 1 - yy)).astype(np.float32)
    alpha = Image.fromarray((np.clip(edge / fe, 0, 1) * 255).astype(np.uint8))
    img.paste(small, (int(round(a[0])), int(round(a[1]))), alpha)
    return img, {"x0": x0, "z0": z0, "mpp": mpp, "size": S}


# ------------------------------------------------------------------ the village valley (core)
def bake_core(meta_world):
    mm = json.load(open(os.path.join(MOUNT, "meta.json"), encoding="utf-8"))
    n = mm["n"]
    x0, z0 = mm["x0"], mm["z0"]
    H = np.fromfile(os.path.join(MOUNT, "height.bin"), "<f4", n * n).reshape(n, n)
    MK = np.fromfile(os.path.join(MOUNT, "mask.bin"), np.uint8, n * n * 4).reshape(n, n, 4).astype(np.float32) / 255.0
    pb = open(os.path.join(PROBE, "core_probe.bin"), "rb").read()
    pn = struct.unpack_from("<I", pb, 4)[0]
    px0, pz0, pstep = struct.unpack_from("<fff", pb, 8)
    G = np.frombuffer(pb, np.uint8, pn * pn, 20).reshape(pn, pn)
    assert pn == n and abs(px0 - x0) < 0.01 and abs(pz0 - z0) < 0.01, "probe grid != mountains grid"
    water = (G & 1) > 0
    paved = (G & 2) > 0
    roof = (G & 4) > 0
    # roofs: keep blobs >= 6 m^2 (drop boulders and tree trunks), close small gaps
    lab, k = ndimage.label(roof)
    sizes = ndimage.sum(roof, lab, range(1, k + 1))
    roof = np.isin(lab, np.nonzero(sizes >= 6)[0] + 1)
    roof = ndimage.binary_closing(roof, iterations=1)
    # mountains' scatter: tree density for the forest tint
    sc = np.fromfile(os.path.join(MOUNT, "scatter.bin"), "<f4")
    sc = sc.reshape(-1, 6) if sc.size % 6 == 0 else np.zeros((0, 6), np.float32)
    dens = np.zeros((n, n), np.float32)
    if len(sc):
        ix = (sc[:, 1] - x0).astype(int).clip(0, n - 1)
        iz = (sc[:, 2] - z0).astype(int).clip(0, n - 1)
        np.add.at(dens, (iz, ix), 1.0)
    dens = np.clip(ndimage.gaussian_filter(dens, 5.0) * 14.0, 0, 0.7)
    dens = np.maximum(dens, MK[..., 2] * 0.45)
    # ground colour at 1 m, then up to 0.5 m/px
    rock, dirt = MK[..., 0], MK[..., 1]
    grass = np.clip(1 - rock - dirt, 0, 1)
    col = grass[..., None] * C_GRASS + dirt[..., None] * C_DIRT + rock[..., None] * C_ROCK
    col = col * (1 - dens[..., None]) + C_FOREST * dens[..., None]
    col = col * hillshade(H, 1.0, 1.2)[..., None]
    col = col * (1 - 0.12 * contours(H, 10.0, 1.0)[..., None])
    col[paved] = col[paved] * 0.15 + np.array(C_PAVED) * 0.85
    col = np.clip(col, 0, 255).astype(np.uint8)
    S = 2 * n
    img = Image.fromarray(col).resize((S, S), Image.BICUBIC)
    # crisp layers on the 0.5 m image: water, roofs (with an edge), the footpath
    def layer(mask, fill, edge=None, grow=0):
        m = Image.fromarray((mask * 255).astype(np.uint8)).resize((S, S), Image.BILINEAR).filter(ImageFilter.GaussianBlur(0.7))
        a = np.array(m).astype(np.float32) / 255.0
        a = np.clip((a - 0.45) * 6.0, 0, 1)
        base = np.array(img).astype(np.float32)
        if edge is not None:
            e = Image.fromarray((ndimage.binary_dilation(mask, iterations=1) * 255).astype(np.uint8)).resize((S, S), Image.BILINEAR)
            ea = np.clip((np.array(e).astype(np.float32) / 255.0 - 0.45) * 6.0, 0, 1)
            base = base * (1 - ea[..., None]) + np.array(edge) * ea[..., None]
        base = base * (1 - a[..., None]) + np.array(fill) * a[..., None]
        return Image.fromarray(np.clip(base, 0, 255).astype(np.uint8))
    img = layer(water, C_WATER, C_WATER_EDGE)
    img = layer(roof, C_ROOF, C_ROOF_EDGE)
    d = ImageDraw.Draw(img)
    P = to_px(x0, z0, 0.5)
    trail = mm.get("trail", [])
    if trail:
        tp = [(q[0], q[-1]) for q in trail]
        xy = [P(*q) for q in tp]
        for k in range(0, len(xy) - 1, 2):
            d.line([xy[k], xy[k + 1]], fill=C_TRAIL, width=3)
    return img, (x0, z0, float(n - 1)), {"x0": x0, "z0": z0, "mpp": 0.5, "size": S}, mm


# ------------------------------------------------------------------ labels
def labels(meta, mm, pois):
    out = []
    def add(name, kind, x, z, tier):
        out.append({"name": name, "kind": kind, "x": round(float(x), 1), "z": round(float(z), 1), "tier": tier})
    # regions (tier 0: shown zoomed out)
    mk = next((l for l in meta["lots"] if l.get("kind") == "market"), None)
    if mk:
        add("THÀNH PHỐ", "region", mk["x"], mk["z"] + 60, 0)
    add("LÀNG QUÊ", "region", -8.0, 40.0, 0)
    sp = meta["spawn_points"]
    add("ĐỒNG LÚA", "region", sp["paddies"][0], sp["paddies"][1] - 70, 0)
    add("BIỂN ĐÔNG", "region", sp["beach_east"][0] + 120, sp["beach_east"][1], 0)
    add("BIỂN NAM", "region", sp["beach_south"][0], sp["beach_south"][1] + 120, 0)
    add("ĐỒI CỎ", "region", sp["meadow"][0], sp["meadow"][1], 0)
    for st in meta["rail"]["stations"]:
        add(st["name"], "rail", st["x"], st["z"], 1)
    if mk:
        add("Chợ thành phố", "market", mk["x"], mk["z"], 1)
    for p in pois:
        name = p["name"]
        if name.isupper() and p["kind"] != "region":
            name = name[:1] + name[1:].lower()  # "TRẠM KIỂM LÂM" -> "Trạm kiểm lâm" (signs are in caps)
        name = FIX.get(name, name)
        if name in SKIP or any(o["name"] == name for o in out):
            continue  # Mẹ is at home; a place named twice (landmark and story place) shows once
        add(name, p["kind"], p["x"], p["z"], p["tier"])
    return out


FIX = {"Tạp hóa cô lan": "Tạp hóa cô Lan"}
SKIP = {"Mẹ"}


VALLEY_C = (-8.0, -25.0)  # the mountains' centre (tools/gen_mountains.py CENTRE)
VALLEY_R0 = 250.0  # photo inside this radius (the village floor and the inner slopes)
VALLEY_R1 = 380.0  # drawn map beyond this one (the outer slopes)


def stitch(pattern, n, px):
    """The middle square of each tools/MapTopDown.gd window shot, n x n tiles of px pixels each."""
    if not os.path.exists(pattern % (n - 1, n - 1)):
        return None
    out = Image.new("RGB", (n * px, n * px))
    for j in range(n):
        for i in range(n):
            im = Image.open(pattern % (i, j)).convert("RGB")
            w, h = im.size
            l = (w - h) // 2
            out.paste(im.crop((l, 0, l + h, h)).resize((px, px), Image.LANCZOS), (i * px, j * px))
    return out


def grade_photo(img):
    """The top-down render, pulled towards the map's palette: lighter, a little less saturated."""
    a = np.array(img.convert("RGB")).astype(np.float32)
    grey = a.mean(-1, keepdims=True)
    a = grey + (a - grey) * 0.78
    a = a * 1.04 + 14.0
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def main():
    os.makedirs(OUT, exist_ok=True)
    meta, H, M, trees = load_world()
    city = json.load(open(os.path.join(PROBE, "city.json"), encoding="utf-8"))
    pois = json.load(open(os.path.join(PROBE, "pois.json"), encoding="utf-8"))["pois"]
    core_img, core_rect, core_tf, mm = bake_core(meta)
    top = stitch(os.path.join(PROBE, "top_%d_%d.png"), 6, 347)
    if top is not None:
        # the village valley as the game draws it (orthographic top-down tiles, tools/MapTopDown.gd),
        # kept inside the ring of mountains and faded into the drawn map (same style as the world)
        # so there is no pasted square
        photo = grade_photo(top)
        S = photo.size[0]
        drawn = core_img.resize((S, S), Image.LANCZOS)
        yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
        span = core_rect[2]
        wx = core_rect[0] + (xx + 0.5) / S * span
        wz = core_rect[1] + (yy + 0.5) / S * span
        r = np.hypot(wx - VALLEY_C[0], wz - VALLEY_C[1])
        a = np.clip((VALLEY_R1 - r) / (VALLEY_R1 - VALLEY_R0), 0, 1) ** 1.5
        mixed = np.array(drawn).astype(np.float32) * (1 - a[..., None]) + np.array(photo).astype(np.float32) * a[..., None]
        core_img = Image.fromarray(np.clip(mixed, 0, 255).astype(np.uint8))
        core_tf = {"x0": core_rect[0], "z0": core_rect[1], "mpp": core_rect[2] / core_img.size[0], "size": core_img.size[0]}
    core_img.save(os.path.join(OUT, "core.jpg"), quality=90)
    log("core.jpg", core_img.size)
    wt = stitch(os.path.join(PROBE, "wtop_%d_%d.png"), 16, 256)
    if wt is not None:
        # the whole world as the game draws it, the valley's sharper render pasted over its square
        world_img = grade_photo(wt)
        cx0, cz0, cw = core_rect
        P = to_px(meta["x0"], meta["z0"], 1.0)
        a = P(cx0, cz0)
        size = int(round(cw))
        small = core_img.resize((size, size), Image.LANCZOS)
        fe = 40
        yy, xx = np.mgrid[0:size, 0:size]
        edge = np.minimum(np.minimum(xx, size - 1 - xx), np.minimum(yy, size - 1 - yy)).astype(np.float32)
        world_img.paste(small, (int(round(a[0])), int(round(a[1]))), Image.fromarray((np.clip(edge / fe, 0, 1) * 255).astype(np.uint8)))
        world_tf = {"x0": meta["x0"], "z0": meta["z0"], "mpp": 1.0, "size": world_img.size[0]}
    else:
        world_img, world_tf = bake_world(meta, H, M, trees, city, core_img, core_rect)
    world_img.save(os.path.join(OUT, "world.jpg"), quality=88)
    log("world.jpg", world_img.size)
    out = {"version": 1, "note": "Written by tools/gen_map.py. Pixel = (world - (x0, z0)) / mpp; north (-z) up.",
           "world": world_tf, "core": core_tf, "labels": labels(meta, mm, pois)}
    json.dump(out, open(os.path.join(OUT, "map.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    log("map.json labels", len(out["labels"]))


if __name__ == "__main__":
    main()
