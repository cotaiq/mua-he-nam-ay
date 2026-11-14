"""Bakes the Secret Cave floor 1 (spec §6) from assets/data/cave_rooms.json.

Signed distance field (negative = open cave): rooms are ellipsoids, corridors
capsules (a little taller than wide), side alcoves spheres; every shape is cut
flat at its own floor (corridor floors ramp between their ends), a pool is
sunk into the big hall, walls and roof get two octaves of value noise (the
floor stays flat for walking). The surface is meshed with naive surface nets
(one vertex per cell = the mean of the edge crossings, one quad per crossed
grid edge), normals from the SDF gradient, triangles wound clockwise seen
from inside (Godot front faces). Faces in front of the cliff (z > clip_z) are
dropped: the mouth is an open end that the terrain hole shows.

Also writes, on the 2D map grid: the floor and roof heights (NaN outside) and
the walking distance from the mouth (depth). Vertex colour: r = depth / 35 m,
g = wetness (spray at the mouth, the pool), b = moss patches, a = 1.

    python tools/gen_secret_cave.py
Writes assets/cave2/floor1_mesh.bin and floor1_meta.json; prints a check.
"""
import json
import math
import os
import sys

import numpy as np
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LAYOUT = os.path.join(ROOT, "assets", "data", "cave_rooms.json")
OUT_DIR = os.path.join(ROOT, "assets", "cave2")
RES = 0.5
BOUNDS = ((22.0, 64.0), (-1.5, 12.0), (-290.0, -209.0))  # x, y, z
SEED = 19910


def value_noise(shape, cell, rng):
    """Smooth 3D value noise in [-1, 1] on a grid of `shape`, lattice every `cell` samples."""
    lat = [int(math.ceil(s / cell)) + 2 for s in shape]
    g = rng.uniform(-1.0, 1.0, lat).astype(np.float32)
    coords = np.meshgrid(*[np.arange(s, dtype=np.float32) / cell for s in shape], indexing="ij")
    return ndimage.map_coordinates(g, coords, order=3, mode="nearest")


def build_sdf(layout):
    (x0, x1), (y0, y1), (z0, z1) = BOUNDS
    xs = np.arange(x0, x1 + 1e-6, RES, dtype=np.float32)
    ys = np.arange(y0, y1 + 1e-6, RES, dtype=np.float32)
    zs = np.arange(z0, z1 + 1e-6, RES, dtype=np.float32)
    X, Y, Z = np.meshgrid(xs, ys, zs, indexing="ij")
    best = np.full(X.shape, 1e9, dtype=np.float32)   # union of the floor-cut shapes (picks the nearest shape)
    raw = np.full(X.shape, 1e9, dtype=np.float32)    # that shape's own distance, before its floor cut
    floor = np.full(X.shape, 0.0, dtype=np.float32)  # that shape's floor

    def take(d, fl):
        cut = np.maximum(d, fl - Y)          # flat floor
        m = cut < best
        best[m] = cut[m]
        raw[m] = d[m]
        floor[m] = fl[m]

    for room in layout["rooms"]:
        cx, cz = room["c"]
        sx, sz = room["size"]
        fl = float(room["floor"])
        h = float(room["h"])
        cy = fl + h * 0.38
        hx, hy, hz = sx * 0.5, h * 0.62 + 0.4, sz * 0.5
        q = np.sqrt(((X - cx) / hx) ** 2 + ((Y - cy) / hy) ** 2 + ((Z - cz) / hz) ** 2)
        d = (q - 1.0) * min(hx, hy, hz)
        take(d, np.full(X.shape, fl, dtype=np.float32))

    for c in layout["corridors"]:
        ax, az = c["a"]
        bx, bz = c["b"]
        fa, fb, r = float(c["fa"]), float(c["fb"]), float(c["r"])
        dx, dz = bx - ax, bz - az
        L2 = dx * dx + dz * dz
        t = np.clip(((X - ax) * dx + (Z - az) * dz) / max(L2, 1e-6), 0.0, 1.0)
        fl = (fa + (fb - fa) * t).astype(np.float32)
        px, pz = ax + dx * t, az + dz * t
        py = fl + 1.25
        d = np.sqrt((X - px) ** 2 + ((Y - py) / 1.3) ** 2 + (Z - pz) ** 2) - r
        take(d, fl)

    for a in layout.get("alcoves", []):
        cx, cz = a["c"]
        fl = float(a["floor"])
        d = np.sqrt((X - cx) ** 2 + ((Y - fl - 1.0) / 1.2) ** 2 + (Z - cz) ** 2) - float(a["r"])
        take(d, np.full(X.shape, fl, dtype=np.float32))

    pool = layout.get("pool")
    if pool:
        px, pz = pool["c"]
        rx, rz = pool["r"]
        e = ((X - px) / rx) ** 2 + ((Z - pz) / rz) ** 2
        sink = (float(pool["depth"]) * np.sqrt(np.clip(1.0 - e, 0.0, None))).astype(np.float32)
        floor = floor - sink  # the floor cut below is re-applied, so the pool is carved

    rng = np.random.default_rng(SEED)
    n = value_noise(raw.shape, 3.2, rng) * 0.35 + value_noise(raw.shape, 1.4, rng) * 0.12
    above = np.clip((Y - floor - 0.25) / 0.9, 0.0, 1.0)
    sdf = np.maximum(raw + n * above, floor - Y)
    return sdf, floor, (xs, ys, zs)


def surface_nets(sdf, axes):
    xs, ys, zs = axes
    nx, ny, nz = sdf.shape
    inside = sdf < 0.0
    corners = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
    edges = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
    cs = [sdf[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k] for (i, j, k) in corners]
    acc = np.zeros((nx - 1, ny - 1, nz - 1, 3), dtype=np.float32)
    cnt = np.zeros((nx - 1, ny - 1, nz - 1), dtype=np.float32)
    for a, b in edges:
        va, vb = cs[a], cs[b]
        cross = (va < 0) != (vb < 0)
        t = np.where(cross, va / np.where(va - vb == 0, 1e-9, va - vb), 0.0)
        pa, pb = np.array(corners[a], np.float32), np.array(corners[b], np.float32)
        for ax in range(3):
            acc[..., ax] += np.where(cross, pa[ax] + (pb[ax] - pa[ax]) * t, 0.0)
        cnt += cross
    active = cnt > 0
    vid = np.full(active.shape, -1, dtype=np.int64)
    vid[active] = np.arange(int(active.sum()))
    ii, jj, kk = np.nonzero(active)
    local = acc[active] / cnt[active][:, None]
    pos = np.stack([xs[0] + (ii + local[:, 0]) * RES, ys[0] + (jj + local[:, 1]) * RES, zs[0] + (kk + local[:, 2]) * RES], axis=1)

    quads = []
    # x edges: cells (i, j-1..j, k-1..k)
    s0, s1 = inside[:-1, 1:-1, 1:-1], inside[1:, 1:-1, 1:-1]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        j, k = j + 1, k + 1
        quads.append((vid[i, j - 1, k - 1], vid[i, j, k - 1], vid[i, j, k], vid[i, j - 1, k]))
    s0, s1 = inside[1:-1, :-1, 1:-1], inside[1:-1, 1:, 1:-1]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        i, k = i + 1, k + 1
        quads.append((vid[i - 1, j, k - 1], vid[i - 1, j, k], vid[i, j, k], vid[i, j, k - 1]))
    s0, s1 = inside[1:-1, 1:-1, :-1], inside[1:-1, 1:-1, 1:]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        i, j = i + 1, j + 1
        quads.append((vid[i - 1, j - 1, k], vid[i, j - 1, k], vid[i, j, k], vid[i - 1, j, k]))
    q = np.array([qq for qq in quads if min(qq) >= 0], dtype=np.int64)
    tris = np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]], axis=0)
    return pos.astype(np.float32), tris


def gradient_at(sdf, axes, pos):
    xs, ys, zs = axes
    g = np.gradient(sdf, RES)
    coords = [(pos[:, 0] - xs[0]) / RES, (pos[:, 1] - ys[0]) / RES, (pos[:, 2] - zs[0]) / RES]
    out = np.stack([ndimage.map_coordinates(gi, coords, order=1, mode="nearest") for gi in g], axis=1)
    n = np.linalg.norm(out, axis=1, keepdims=True)
    return out / np.maximum(n, 1e-6)


def mountain_height():
    meta = json.load(open(os.path.join(ROOT, "assets", "mountains", "meta.json")))
    n = int(meta["n"])
    h = np.fromfile(os.path.join(ROOT, "assets", "mountains", "height.bin"), dtype=np.float32).reshape(n, n)
    return h, float(meta["x0"]), float(meta["z0"])


def main():
    layout = json.load(open(LAYOUT, encoding="utf-8"))
    sdf, floor_field, axes = build_sdf(layout)
    xs, ys, zs = axes
    pos, tris = surface_nets(sdf, axes)
    normals = -gradient_at(sdf, axes, pos)  # into the open cave
    # clockwise seen from the cave side: cross(b-a, c-a) must point away from the normal
    a, b, c = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
    fn = np.cross(b - a, c - a)
    avg_n = (normals[tris[:, 0]] + normals[tris[:, 1]] + normals[tris[:, 2]])
    flip = np.einsum("ij,ij->i", fn, avg_n) > 0
    tris[flip] = tris[flip][:, [0, 2, 1]]
    # the open mouth: drop faces in front of the cliff
    cz = (a[:, 2] + b[:, 2] + c[:, 2]) / 3.0
    tris = tris[cz <= float(layout["clip_z"])]

    # 2D maps: floor and roof of the open column, walking depth from the mouth
    inside = sdf < 0.0
    has = inside.any(axis=1)
    first = np.argmax(inside, axis=1)
    last = inside.shape[1] - 1 - np.argmax(inside[:, ::-1, :], axis=1)
    fl = np.where(has, ys[0] + first * RES, np.nan).astype(np.float32)
    ce = np.where(has, ys[0] + last * RES, np.nan).astype(np.float32)
    # the floor to walk on is the flat cut, not the first sample above it
    fl_exact = np.take_along_axis(floor_field, first[:, None, :], axis=1)[:, 0, :]
    fl = np.where(has, fl_exact, np.nan).astype(np.float32)
    walk = has & (np.nan_to_num(ce) - np.nan_to_num(fl) > 1.9)
    mx, my, mz = layout["mouth"]
    mi, mk = int(round((mx - xs[0]) / RES)), int(round((layout["clip_z"] - 0.5 - zs[0]) / RES))
    depth = np.full(walk.shape, np.inf, dtype=np.float32)
    depth[mi, mk] = 0.0
    frontier = [(mi, mk)]
    while frontier:  # 4-neighbour BFS in metres (small grid: fast enough)
        nxt = []
        for i, k in frontier:
            d = depth[i, k] + RES
            for di, dk in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                p, q2 = i + di, k + dk
                if 0 <= p < walk.shape[0] and 0 <= q2 < walk.shape[1] and walk[p, q2] and depth[p, q2] > d:
                    if abs(float(fl[p, q2]) - float(fl[i, k])) < 0.45:
                        depth[p, q2] = d
                        nxt.append((p, q2))
        frontier = nxt
    depth_out = np.where(np.isfinite(depth), depth, np.nan).astype(np.float32)

    # vertex colours
    vi = np.clip(np.round((pos[:, 0] - xs[0]) / RES).astype(int), 0, walk.shape[0] - 1)
    vk = np.clip(np.round((pos[:, 2] - zs[0]) / RES).astype(int), 0, walk.shape[1] - 1)
    dv = np.nan_to_num(depth_out[vi, vk], nan=35.0)
    wet = np.clip(np.exp(-np.maximum(0.0, dv) / 6.0), 0, 1)
    pool = layout["pool"]
    e = ((pos[:, 0] - pool["c"][0]) / (pool["r"][0] + 2.0)) ** 2 + ((pos[:, 2] - pool["c"][1]) / (pool["r"][1] + 2.0)) ** 2
    wet = np.maximum(wet, np.clip(1.0 - e, 0, 1))
    moss_n = value_noise((len(xs), len(ys), len(zs)), 5.0, np.random.default_rng(SEED + 1))
    mv = ndimage.map_coordinates(moss_n, [(pos[:, 0] - xs[0]) / RES, (pos[:, 1] - ys[0]) / RES, (pos[:, 2] - zs[0]) / RES], order=1)
    moss = np.clip((mv - 0.35) / 0.3, 0, 1) * np.clip(dv / 8.0, 0, 1)
    col = np.stack([np.clip(dv / 35.0, 0, 1), wet, moss, np.ones_like(wet)], axis=1).astype(np.float32)

    # rock cover over the roof
    h, hx0, hz0 = mountain_height()
    cover = []
    for i in range(0, walk.shape[0], 2):
        for k in range(0, walk.shape[1], 2):
            if has[i, k] and xs[i] > 0 and zs[k] < float(layout["clip_z"]) - 1.5:
                gx, gz = int(round(xs[i] - hx0)), int(round(zs[k] - hz0))
                cover.append(float(h[gz, gx]) - float(ce[i, k]))
    min_cover = min(cover) if cover else 0.0

    os.makedirs(OUT_DIR, exist_ok=True)
    fl_t = np.ascontiguousarray(fl.T)      # (nz, nx), row = z
    ce_t = np.ascontiguousarray(ce.T)
    dp_t = np.ascontiguousarray(depth_out.T)
    blobs = [pos.astype(np.float32), normals.astype(np.float32), col, tris.astype(np.int32), fl_t, ce_t, dp_t]
    names = ["pos", "nrm", "col", "idx", "floor", "ceil", "depth"]
    offsets, off = {}, 0
    # written to temp files; they replace the good ones only after every check passes
    tmp_bin = os.path.join(OUT_DIR, "floor1_mesh.bin.tmp")
    tmp_meta = os.path.join(OUT_DIR, "floor1_meta.json.tmp")
    with open(tmp_bin, "wb") as f:
        for name, arr in zip(names, blobs):
            offsets[name] = off
            data = np.ascontiguousarray(arr).tobytes()
            f.write(data)
            off += len(data)
    meta = {
        "version": 1,
        "origin": [float(xs[0]), float(ys[0]), float(zs[0])],
        "res": RES,
        "size": [len(xs), len(ys), len(zs)],
        "map": {"x0": float(xs[0]), "z0": float(zs[0]), "res": RES, "nx": len(xs), "nz": len(zs)},
        "counts": {"verts": int(len(pos)), "tris": int(len(tris))},
        "offsets": offsets,
        "mouth": layout["mouth"],
        "clip_z": layout["clip_z"],
        "rooms": layout["rooms"],
        "anchors": layout["anchors"],
        "pool": {"c": pool["c"], "r": pool["r"], "y": 0.0},
        "min_cover": min_cover,
    }
    # the pool surface: the hall floor minus a little
    hall = next(r for r in layout["rooms"] if r["id"] == "sanh_lon")
    meta["pool"]["y"] = float(hall["floor"]) - 0.12
    with open(tmp_meta, "w", encoding="utf-8") as mf:
        json.dump(meta, mf, ensure_ascii=False, indent=1)
    reach = {r["id"]: bool(np.isfinite(depth[int(round((r["c"][0] - xs[0]) / RES)), int(round((r["c"][1] - zs[0]) / RES))])) for r in layout["rooms"]}
    print("SECRET CAVE: %d verts, %d tris, min rock cover %.1f m, rooms reachable %s" % (len(pos), len(tris), min_cover, reach))
    problems = anchor_problems(layout, xs, zs, fl, ce, depth_out, walk)
    for msg in problems:
        print("SECRET CAVE anchor: " + msg)
    if min_cover < 5.0 or not all(reach.values()) or problems:
        for t in (tmp_bin, tmp_meta):
            if os.path.exists(t):
                os.remove(t)
        print("SECRET CAVE CHECK FAILED (floor1_mesh.bin / floor1_meta.json left untouched)")
        sys.exit(1)
    os.replace(tmp_bin, os.path.join(OUT_DIR, "floor1_mesh.bin"))
    os.replace(tmp_meta, os.path.join(OUT_DIR, "floor1_meta.json"))


def anchor_problems(layout, xs, zs, fl, ce, depth, walk):
    """Every anchor needs a floor within 0.3 m of its y, a finite walking depth and a 2 m
    headroom; a chest also needs >= 0.75 m to the nearest wall cell (c4 in the bats' room is
    ruled out of that: it stays where it is)."""
    out = []

    def cell(x, z):
        return int(round((x - xs[0]) / RES)), int(round((z - zs[0]) / RES))

    def check(name, p, wall_clear):
        i, k = cell(p[0], p[2])
        if not (0 <= i < fl.shape[0] and 0 <= k < fl.shape[1]) or not np.isfinite(fl[i, k]):
            out.append("%s has no floor" % name)
            return
        if abs(float(fl[i, k]) - float(p[1])) > 0.3:
            out.append("%s y %.2f but the floor is %.2f" % (name, p[1], fl[i, k]))
        if not np.isfinite(depth[i, k]):
            out.append("%s is not reachable from the mouth" % name)
        if float(ce[i, k]) - float(fl[i, k]) < 2.0:
            out.append("%s has only %.2f m of headroom" % (name, float(ce[i, k]) - float(fl[i, k])))
        if wall_clear:
            r = int(math.ceil(wall_clear / RES))
            for di in range(-r, r + 1):
                for dk in range(-r, r + 1):
                    a, b = i + di, k + dk
                    if math.hypot(di, dk) * RES < wall_clear and (not (0 <= a < fl.shape[0] and 0 <= b < fl.shape[1]) or not np.isfinite(fl[a, b])):
                        out.append("%s is within %.2f m of a wall" % (name, wall_clear))
                        return

    an = layout["anchors"]
    for c in an.get("chests", []):
        check("chest " + c["id"], c["p"], 0.0 if c["id"] == "c4" else 0.75)
    for key in ("camp", "lantern"):
        if key in an:
            check(key, an[key], 0.0)
    return out


if __name__ == "__main__":
    main()
