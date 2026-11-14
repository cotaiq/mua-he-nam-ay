"""Bakes the rugged mountain heightfield for the Godot scene.

    python tools/gen_mountains.py

Starts from the original three mountain rings (SceneRebuilder._raw_terrain,
the JS terrain the scene was laid out on) and adds realistic detail on top:
domain-warped ridged relief and gullies, cliff bands (terraced risers) and
rock outcrops, then relaxes every slope that is not a cliff to a walkable
talus angle (thermal erosion), cuts a worn dirt footpath with switchbacks
from the village edge over the three ridges, and bakes surface masks and a
vegetation / boulder scatter.

Water courses, the waterfall and its outcrop and the valley floor are frozen
so they stay exactly where the scene has them.

Writes to assets/mountains/:
  height.bin   float32 N*N heights, row-major (z rows, x columns), 1 m grid
  mask.bin     uint8 N*N*4: R rock, G dirt, B lush (gully / damp), A trail
  scatter.bin  float32 records [kind, x, z, yaw, scale, tint]
  meta.json    grid origin/size, chunk min/max, trail polyline, summits
"""
import heapq
import json
import math
import os
import sys
import time

import numpy as np
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "mountains")
CENTRE = (-8.0, -25.0)
HALF = 416
N = 2 * HALF + 1           # 833 samples = 13 chunks of 64 m
CHUNK = 64
X0 = CENTRE[0] - HALF      # -424
Z0 = CENTRE[1] - HALF      # -441
TALUS = 0.78               # max rise per 1 m step on eroded ground (~38 deg per axis)
WALK_MAX = math.tan(math.radians(50.0))  # player floor_max_angle

t_start = time.time()


def log(*a):
    print("[%5.1fs]" % (time.time() - t_start), *a, flush=True)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ----------------------------------------------------------------- noise

class Perlin:
    def __init__(self, seed):
        rng = np.random.RandomState(seed)
        p = rng.permutation(256)
        self.p = np.concatenate([p, p]).astype(np.int32)
        ang = rng.uniform(0, 2 * np.pi, 256)
        self.gx = np.cos(ang)
        self.gz = np.sin(ang)

    def __call__(self, x, z):
        xi = np.floor(x).astype(np.int32)
        zi = np.floor(z).astype(np.int32)
        xf = x - xi
        zf = z - zi
        xi &= 255
        zi &= 255
        p = self.p

        def grad(ix, iz, dx, dz):
            h = p[p[ix] + iz]
            return self.gx[h] * dx + self.gz[h] * dz

        n00 = grad(xi, zi, xf, zf)
        n10 = grad(xi + 1, zi, xf - 1, zf)
        n01 = grad(xi, zi + 1, xf, zf - 1)
        n11 = grad(xi + 1, zi + 1, xf - 1, zf - 1)
        u = xf * xf * xf * (xf * (xf * 6 - 15) + 10)
        v = zf * zf * zf * (zf * (zf * 6 - 15) + 10)
        return ((n00 * (1 - u) + n10 * u) * (1 - v) + (n01 * (1 - u) + n11 * u) * v) * 1.414


def fbm(noise_seed, x, z, octaves=4, lac=2.03, gain=0.5):
    total = np.zeros_like(x)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        total += Perlin(noise_seed + o * 101)(x * lac ** o + o * 17.3, z * lac ** o - o * 9.1) * amp
        norm += amp
        amp *= gain
    return total / norm


def ridged(noise_seed, x, z, octaves=4):
    total = np.zeros_like(x)
    weight = np.ones_like(x)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        n = 1.0 - np.abs(Perlin(noise_seed + o * 57)(x * 2.0 ** o + o * 3.7, z * 2.0 ** o + o * 5.1))
        n = n * n * weight
        weight = np.clip(n * 1.6, 0.0, 1.0)
        total += n * amp
        norm += amp
        amp *= 0.5
    return total / norm


# ----------------------------------------------------------------- base

def raw_terrain(X, Z):
    """Vectorised port of SceneRebuilder._raw_terrain (without the meadow bump,
    which lies inside the valley)."""
    dx = X + 8.0
    dz = Z + 25.0
    r = np.hypot(dx, dz)
    a = np.arctan2(dz, dx)
    h = np.zeros_like(X)
    inners = [150.0, 210.0, 278.0]
    outers = [243.0, 320.0, 395.0]
    heights = [30.0, 48.0, 64.0]
    for ring in range(3):
        inner, outer = inners[ring], outers[ring]
        wave = 8.0 * np.sin(a * 3.0 + 0.8) + 5.0 * np.sin(a * 7.0 + ring)
        t = np.clip((r - inner) / (outer - inner), 0.0, 1.0)
        for _ in range(5):
            t = np.clip((r - inner - wave * np.sin(t * np.pi)) / (outer - inner), 0.0, 1.0)
        v = np.sin(t * np.pi) ** 1.45 * (heights[ring] + 10.0 * np.sin(a * 5.0 + ring * 0.8) + 6.0 * np.sin(a * 9.0 + 1.4) + 3.4 * np.sin(a * 17.0))
        if ring == 0:
            gorge = (Z > -214.0) & (Z < -159.0)
            v = np.where(gorge, v * (1.0 - np.exp(-((X - 43.0) / 8.0) ** 2)), v)
        inside = (r >= inner - 14.0) & (r <= outer + 14.0)
        h = np.where(inside, np.maximum(h, v - 0.15), h)
    return h


# ----------------------------------------------------------------- passes

# Three mountain passes (the Outer World roads): from the valley edge out
# through all three rings to the edge of the grid, where tools/gen_world.py
# continues them to the provincial ring road.
PASS_BEARINGS = [("west", 180.0), ("north", -90.0), ("southeast", 45.0)]
PASS_R0 = 140.0            # start: the valley edge
PASS_GRADE = 0.105         # profile grade limit (12% with margin)
PASS_BED = 3.5             # half the 7 m road bed
PASS_SHOULDER = 2.0        # shoulders each side
PASS_BATTER = 0.78         # cut / fill batter: tan(38 deg)
PASS_CLEAR = 5.0           # no scatter this close to the centreline
PASS_DEV_FREE = 70.0       # m either side of the bearing before the detour cost
PASS_DEV_W = 6.0
CAVE_MOUTH = (68.0, -377.5)  # game/mountain/Cave.gd MOUTH_GUESS / INTO
CAVE_INTO = (-0.268, 0.964)
PASS_OFFS = sorted([(dz, dx) for dz in (-2, -1, 0, 1, 2) for dx in (-2, -1, 0, 1, 2)
                    if (dz, dx) != (0, 0) and math.gcd(abs(dz), abs(dx)) == 1],
                   key=lambda o: math.atan2(o[0], o[1]))  # 16 headings by angle


def road_crown(d):
    """Road cross-section above the profile height at distance d from the
    centreline: a 0.1 m crown over the 7 m bed, flat 2 m shoulders."""
    return np.where(d < PASS_BED, 0.1 * (1.0 - (d / PASS_BED) ** 2), 0.0)


def lipschitz_profile(g, run, grade, pins=()):
    """Road heights along a polyline: the mean of the lower (cut) and upper
    (fill) grade-limited envelopes of the ground g, clamped into the cones of
    the pinned samples. Any value is within `grade` per metre of its
    neighbours (min/max/means of grade-limited sequences stay limited)."""
    step = grade * run                 # allowed rise between i and i+1
    def env(y, lower):
        out = y.copy()
        for _ in range(2):
            for i in range(1, len(out)):
                out[i] = min(out[i], out[i - 1] + step[i - 1]) if lower else max(out[i], out[i - 1] - step[i - 1])
            for i in range(len(out) - 2, -1, -1):
                out[i] = min(out[i], out[i + 1] + step[i]) if lower else max(out[i], out[i + 1] - step[i])
        return out
    y = 0.5 * (env(g, True) + env(g, False))
    cum = np.concatenate([[0.0], np.cumsum(run)])
    for i, v in pins:
        reach = np.abs(cum - cum[i]) * grade
        y = np.clip(y, v - reach, v + reach)
    return y


def cone_fields(seed, zone, talus, rounds=120):
    """Min-plus cones from the seeded cells (NaN = unseeded) inside `zone`:
    hi = min(seed + talus * dist), lo = max(seed - talus * dist)."""
    hi = np.where(np.isnan(seed), np.inf, seed).astype(np.float32)
    lo = np.where(np.isnan(seed), -np.inf, seed).astype(np.float32)
    n0, n1 = seed.shape
    for it in range(rounds):
        changed = False
        for arr, lower in ((hi, True), (lo, False)):
            pad = np.pad(arr, 2, mode="edge")
            best = arr.copy()
            for dz, dx in PASS_OFFS:
                nb = pad[2 + dz:2 + dz + n0, 2 + dx:2 + dx + n1]
                d = np.float32(talus * math.hypot(dz, dx))
                if lower:
                    np.minimum(best, nb + d, out=best)
                else:
                    np.maximum(best, nb - d, out=best)
            best = np.where(zone, best, arr)
            if not np.array_equal(best, arr):
                changed = True
            arr[...] = best
        if not changed:
            break
    return hi, lo


def carve_passes(h, X, Z, R, F, dist_water, fixed_rock):
    """Cuts the three pass roads into h (after erosion, before the masks and
    the scatter). A* over (cell, heading) on a 4 m grid with a slope cost and
    a turning limit (no hairpin tighter than ~10 m radius), a grade-limited
    cut/fill profile, then a 7 m crowned bed with 2 m shoulders and cut/fill
    batters of at most 38 deg. Returns (h, dist to the nearest centreline,
    [{name, pts, y}] polylines sampled every metre)."""
    S = 4
    hsm = ndimage.gaussian_filter(h, 2.0)
    hs = hsm[::S, ::S]
    ns = hs.shape[0]
    xs_s = X0 + np.arange(ns) * S
    zs_s = Z0 + np.arange(ns) * S
    XS, ZS = np.meshgrid(xs_s, zs_s)
    RS = np.hypot(XS - CENTRE[0], ZS - CENTRE[1])
    blocked = (dist_water[::S, ::S] < 11.0) | ((F[::S, ::S] < 0.3) & (hs > 0.5))
    # Hang Doi: keep well clear of the mouth and the rock over the tube
    ax, az = CAVE_MOUTH[0] - CAVE_INTO[0] * 15.0, CAVE_MOUTH[1] - CAVE_INTO[1] * 15.0
    bx, bz = CAVE_MOUTH[0] + CAVE_INTO[0] * 100.0, CAVE_MOUTH[1] + CAVE_INTO[1] * 100.0
    t = np.clip(((XS - ax) * (bx - ax) + (ZS - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0.0, 1.0)
    blocked |= np.hypot(XS - (ax + t * (bx - ax)), ZS - (az + t * (bz - az))) < 45.0
    blocked |= RS < PASS_R0 - 6.0
    rock_pen = ndimage.maximum_filter(fixed_rock.astype(np.float64), size=9)[::S, ::S]
    offs = PASS_OFFS
    K = len(offs)
    run_k = np.array([math.hypot(dz, dx) * S for dz, dx in offs])
    polylines = []
    for name, bearing in PASS_BEARINGS:
        b = math.radians(bearing)
        sx = CENTRE[0] + PASS_R0 * math.cos(b)
        sz = CENTRE[1] + PASS_R0 * math.sin(b)
        # goal: border cells within 90 m of where the bearing leaves the grid
        tmax = min([(tb - c) / d for c, d, tb in ((CENTRE[0], math.cos(b), X0), (CENTRE[0], math.cos(b), X0 + N - 1),
                                                   (CENTRE[1], math.sin(b), Z0), (CENTRE[1], math.sin(b), Z0 + N - 1))
                    if abs(d) > 1e-9 and (tb - c) / d > 0])
        ex, ez = CENTRE[0] + tmax * math.cos(b), CENTRE[1] + tmax * math.sin(b)
        border = np.zeros((ns, ns), bool)
        border[0, :] = border[-1, :] = border[:, 0] = border[:, -1] = True
        goal = border & (np.hypot(XS - ex, ZS - ez) < 90.0) & ~blocked
        hgrid = ndimage.distance_transform_edt(~goal) * S
        # stay near the bearing: switchbacks up the rings rather than a long
        # traverse round them to the lowest saddle
        lat = np.abs((XS - CENTRE[0]) * math.sin(b) - (ZS - CENTRE[1]) * math.cos(b))
        dev = PASS_DEV_W * (np.maximum(lat - PASS_DEV_FREE, 0.0) / 100.0) ** 2
        si = (int(round((sz - Z0) / S)), int(round((sx - X0) / S)))
        dist = np.full((ns, ns, K), np.inf)
        prev = {}
        pq = []
        for k in range(K):
            dist[si[0], si[1], k] = 0.0
            heapq.heappush(pq, (0.0, 0.0, si[0], si[1], k))
        found = None
        while pq:
            f, d, cz, cx, k = heapq.heappop(pq)
            if d > dist[cz, cx, k]:
                continue
            if goal[cz, cx]:
                found = (cz, cx, k)
                break
            h0 = hs[cz, cx]
            for dk in (-1, 0, 1):
                k2 = (k + dk) % K
                dz, dx = offs[k2]
                nz, nx = cz + dz, cx + dx
                if not (0 <= nz < ns and 0 <= nx < ns) or blocked[nz, nx]:
                    continue
                run = run_k[k2]
                g = abs(hs[nz, nx] - h0) / run
                if g > 0.6:
                    continue
                over = max(0.0, g - 0.10)
                c = run * (1.0 + 2.0 * g + 500.0 * over * over + 2.0 * rock_pen[nz, nx] + dev[nz, nx]) + (1.5 if dk else 0.0)
                nd = d + c
                if nd < dist[nz, nx, k2]:
                    dist[nz, nx, k2] = nd
                    prev[(nz, nx, k2)] = (cz, cx, k)
                    heapq.heappush(pq, (nd + hgrid[nz, nx], nd, nz, nx, k2))
        if found is None:
            raise SystemExit("pass search failed: %s" % name)
        cells = [found]
        while cells[-1][:2] != si:
            cells.append(prev[cells[-1]])
        cells.reverse()
        pts = np.array([(X0 + c[1] * S, Z0 + c[0] * S) for c in cells], dtype=np.float64)
        pts[0] = (sx, sz)
        # smooth (Chaikin), keep both ends, then snap the end onto the border
        for _ in range(3):
            q = 0.75 * pts[:-1] + 0.25 * pts[1:]
            r_ = 0.25 * pts[:-1] + 0.75 * pts[1:]
            pts = np.vstack([pts[:1], np.column_stack([q, r_]).reshape(-1, 2), pts[-1:]])
        seglen = np.hypot(*(pts[1:] - pts[:-1]).T)
        keep = np.concatenate([[True], seglen > 1e-6])
        pts = pts[keep]
        seglen = np.hypot(*(pts[1:] - pts[:-1]).T)
        cum = np.concatenate([[0.0], np.cumsum(seglen)])
        sm = np.linspace(0.0, cum[-1], int(math.ceil(cum[-1])) + 1)
        tx = np.interp(sm, cum, pts[:, 0])
        tz = np.interp(sm, cum, pts[:, 1])
        g = ndimage.map_coordinates(ndimage.gaussian_filter(np.maximum(h, 0.0), 1.5), [tz - Z0, tx - X0], order=1)
        run = np.hypot(np.diff(tx), np.diff(tz))
        ty = lipschitz_profile(g, run, PASS_GRADE, pins=[(0, max(float(g[0]), 0.0)), (len(g) - 1, max(float(g[-1]), 0.0))])
        cutfill = ty - g
        log("pass %-9s %4.0f m, climbs to %.1f m, cut max %.1f m, fill max %.1f m, grade max %.3f"
            % (name, cum[-1], ty.max(), -cutfill.min(), cutfill.max(), (np.abs(np.diff(ty)) / run).max()))
        polylines.append({"name": name, "x": tx, "z": tz, "y": ty})

    # ---- carve: bed + shoulders at the profile, batters to the ground
    ax_ = np.concatenate([p["x"] for p in polylines])
    az_ = np.concatenate([p["z"] for p in polylines])
    ay_ = np.concatenate([p["y"] for p in polylines])
    pid = np.concatenate([np.full(len(p["x"]), i) for i, p in enumerate(polylines)])
    seed = np.full((N, N), -1, np.int64)
    ix = np.clip(np.round(ax_ - X0).astype(int), 0, N - 1)
    iz = np.clip(np.round(az_ - Z0).astype(int), 0, N - 1)
    seed[iz, ix] = np.arange(len(ax_))
    d0, (nz_, nx_) = ndimage.distance_transform_edt(seed < 0, return_indices=True)
    near = seed[nz_, nx_]
    corridor = d0 < 70.0
    cj, ci = np.nonzero(corridor)
    k = near[cj, ci]
    px, pz = X[cj, ci], Z[cj, ci]
    best_d = np.full(len(k), np.inf)
    best_y = np.zeros(len(k))
    for dk in (-1, 0):                    # segments (k-1, k) and (k, k+1)
        a = np.clip(k + dk, 0, len(ax_) - 1)
        b2 = np.clip(k + dk + 1, 0, len(ax_) - 1)
        same = (pid[a] == pid[b2]) & (a != b2)
        vx, vz = ax_[b2] - ax_[a], az_[b2] - az_[a]
        L2 = np.maximum(vx * vx + vz * vz, 1e-9)
        tt = np.clip(((px - ax_[a]) * vx + (pz - az_[a]) * vz) / L2, 0.0, 1.0)
        tt = np.where(same, tt, 0.0)
        qx, qz = ax_[a] + vx * tt, az_[a] + vz * tt
        dd = np.hypot(px - qx, pz - qz)
        yy = ay_[a] + (ay_[b2] - ay_[a]) * tt
        better = dd < best_d
        best_d = np.where(better, dd, best_d)
        best_y = np.where(better, yy, best_y)
    dist_road = np.full((N, N), 1e3)
    dist_road[cj, ci] = best_d
    road_y = np.full((N, N), np.nan)
    road_y[cj, ci] = best_y
    bed = dist_road <= PASS_BED + PASS_SHOULDER
    bed_y = road_y + road_crown(dist_road)
    seed_h = np.where(bed, bed_y, np.nan)
    keep_out = dist_water < 3.0                     # streams keep their levels
    zone = corridor & ~bed & ~keep_out
    hi, lo = cone_fields(seed_h, zone, PASS_BATTER)
    out = h.copy()
    out = np.where(zone, np.clip(out, lo, hi), out)
    out = np.where(bed & ~keep_out, bed_y, out)
    moved = np.abs(out - h)
    log("passes carved: bed %d cells, earthworks %.0f m3, max cut/fill %.1f m" % (int(bed.sum()), float(moved.sum()), float(moved.max())))
    for p in polylines:
        p["pts"] = np.column_stack([p["x"], p["z"]])
    return out, dist_road, polylines, moved > 1e-4


def _hash2(i, j, s):
    v = np.sin(i * 127.1 + j * 311.7 + s * 74.7) * 43758.5453
    return v - np.floor(v)


def gully_filter(h, X, Z, mob, octaves, seed=7):
    """Slope-aligned stripes (gullies running downhill, sharp spurs),
    blended over a jittered grid, one octave after another. Returns a copy."""
    h = h.copy()
    for k, (lam, amp) in enumerate(octaves):
        sm = ndimage.gaussian_filter(h, lam * 0.35)
        gz, gx = np.gradient(sm)
        sl = np.hypot(gx, gz) + 1e-6
        tx, tz = -gz / sl, gx / sl
        ci = np.floor(X / lam)
        cj = np.floor(Z / lam)
        acc = np.zeros_like(h)
        wsum = np.zeros_like(h)
        for dj in (-1, 0, 1):
            for di in (-1, 0, 1):
                ii, jj = ci + di, cj + dj
                dx = X - (ii + _hash2(ii, jj, seed + k)) * lam
                dz = Z - (jj + _hash2(jj, ii, seed + k + 9)) * lam
                w = np.exp(-(dx * dx + dz * dz) / (lam * lam * 0.6))
                acc += w * np.cos((dx * tx + dz * tz) * (2 * np.pi / lam))
                wsum += w
        steep = np.clip((sl - 0.03) / 0.3, 0.0, 1.0) ** 0.8
        h += amp * lam * (acc / np.maximum(wsum, 1e-6)) * steep * mob
    return h


def main():
    os.makedirs(OUT, exist_ok=True)
    xs = X0 + np.arange(N, dtype=np.float64)
    zs = Z0 + np.arange(N, dtype=np.float64)
    X, Z = np.meshgrid(xs, zs)          # [iz, ix]
    R = np.hypot(X - CENTRE[0], Z - CENTRE[1])
    base = raw_terrain(X, Z)
    log("base ready, max %.1f" % base.max())

    # ------------------------------------------------ frozen zones
    scene = json.load(open(os.path.join(ROOT, "assets", "scene.json"), encoding="utf-8"))
    water = np.zeros((N, N), bool)
    for e in scene["collision"]:
        if e.get("kind") not in ("water", "canal"):
            continue
        ix = int(round(e["x"] - X0))
        iz = int(round(e["z"] - Z0))
        rad = float(e.get("r", max(e.get("rx", 1.0), e.get("rz", 1.0)))) + 1.0
        k = int(math.ceil(rad))
        for jz in range(iz - k, iz + k + 1):
            for jx in range(ix - k, ix + k + 1):
                if 0 <= jx < N and 0 <= jz < N and (jx - ix) ** 2 + (jz - iz) ** 2 <= rad * rad:
                    water[jz, jx] = True
    dist_water = ndimage.distance_transform_edt(~water)
    # the waterfall, its plunge pool and the outcrop (RealismWaterfall._build_cliff)
    # (a soft-edged core around the lip and the plunge, so no hard rectangle)
    fall_d = np.hypot(np.maximum(np.abs(X - 43.0) - 12.0, 0.0), np.maximum(np.maximum(-238.0 - Z, Z + 202.0), 0.0))
    F = smoothstep(2.0, 7.0, dist_water) * smoothstep(0.0, 22.0, fall_d)
    F *= smoothstep(122.0, 132.0, R)
    valley = base < 0.25
    m = smoothstep(0.3, 9.0, base) * F
    alt = np.clip(base / 45.0, 0.0, 1.3)
    log("frozen zones ready")

    # ------------------------------------------------ rugged detail
    wx = fbm(11, X / 170.0, Z / 170.0, 3) * 32.0
    wz = fbm(23, X / 170.0 + 7.1, Z / 170.0 - 3.3, 3) * 32.0
    qx = X + wx
    qz = Z + wz
    ridge = ridged(31, qx / 105.0, qz / 105.0, 4)            # 0..~0.8
    ridge = ridge / max(ridge.max(), 1e-6)
    mid = fbm(41, qx / 30.0, qz / 30.0, 3)
    small = fbm(53, X / 9.0, Z / 9.0, 2)
    micro = fbm(61, X / 3.3, Z / 3.3, 2)
    gully = (1.0 - np.abs(fbm(71, qx / 62.0, qz / 62.0, 3))) ** 9
    gully *= smoothstep(-0.2, 0.3, fbm(73, X / 140.0, Z / 140.0, 2))
    detail = (ridge - 0.45) * (3.0 + 5.0 * alt) + mid * (3.0 + 2.5 * alt) + small * 0.7 + micro * 0.2 - gully * (2.0 + 4.0 * alt)
    h = base + m * detail
    # cliff bands: terraced risers on steep ground where the ridged relief is high
    gy, gx = np.gradient(ndimage.gaussian_filter(base, 3.0))
    base_slope = np.hypot(gx, gy)
    band = smoothstep(0.12, 0.34, fbm(83, X / 115.0, Z / 115.0, 3)) * smoothstep(0.35, 0.6, ridge)
    cliff = band * smoothstep(0.35, 0.6, base_slope) * m * smoothstep(10.0, 18.0, base)
    log("detail ready")

    # ------------------------------------------------ thermal erosion
    OFFS = [(dz, dx) for dz in (-2, -1, 0, 1, 2) for dx in (-2, -1, 0, 1, 2)
            if (dz, dx) != (0, 0) and math.gcd(abs(dz), abs(dx)) == 1]

    def envelope(h, mob, talus=TALUS, lower=True, rounds=400):
        if not lower:
            return -envelope(-h, mob, talus, True, rounds)
        """Highest surface below h whose rise to any of the 16 neighbours
        (axis, diagonal and knight steps) is at most `talus` per metre,
        changing only mobile cells: a near-isotropic slope limit."""
        out = h.astype(np.float32).copy()
        fixed = ~mob
        hf = h.astype(np.float32)
        for it in range(rounds):
            pad = np.pad(out, 2, mode="edge")
            best = out.copy()
            for dz, dx in OFFS:
                nb = pad[2 + dz:2 + dz + N, 2 + dx:2 + dx + N]
                np.minimum(best, nb + np.float32(talus * math.hypot(dz, dx)), out=best)
            best[fixed] = hf[fixed]
            change = float(np.abs(best - out).max())
            out = best
            if change < 0.002:
                break
        log("  envelope converged in %d rounds (last change %.4f)" % (it + 1, change))
        return out.astype(np.float64)

    def relax(h, mob, wlow):
        # cut the over-steep ground down to talus (a lower envelope: nothing
        # is ever raised, so the valley, water and waterfall keep their levels)
        out = envelope(h, mob, lower=True)
        if wlow is not None:
            # keep the peaks up: part of the cut becomes fill in the hollows
            out = out * wlow + envelope(h, mob, lower=False) * (1.0 - wlow)
        # soften the axis-aligned facets the envelope leaves (a blur keeps
        # the slope bound), then clip once more for the blend weights
        soft = ndimage.gaussian_filter(out, 2.6)
        out = np.where(mob, soft, out)
        return envelope(out, mob, lower=True, rounds=400)

    # 1) relax everything that may move to a walkable talus slope
    mobile_all = (F > 0.5) & (~valley)
    h = relax(h, mobile_all, 1.0 - 0.8 * smoothstep(10.0, 30.0, base))
    # 2) cliffs and rock outcrops on top of the relaxed slope: terraced risers
    #    (flat ledges, near-vertical steps no taller than one step) and low
    #    ridged tors, kept off the crests so every summit keeps a walkable cap
    bsm = ndimage.gaussian_filter(base, 4.0)
    crest = bsm > ndimage.maximum_filter(bsm, size=61) - 7.0
    crest_keep = 1.0 - ndimage.gaussian_filter(crest.astype(np.float64), 3.0)
    cliff *= crest_keep
    step = 3.5 + 3.0 * (fbm(89, X / 60.0, Z / 60.0, 2) * 0.5 + 0.5)
    k = h / step
    terr = (np.floor(k) + smoothstep(0.7, 0.97, k - np.floor(k))) * step
    h = h + (terr - h) * cliff
    outcrop = smoothstep(0.7, 0.86, ridge) * smoothstep(0.3, 0.6, base_slope) * m * crest_keep
    # tors: flat-topped blocks with steep sides, not ridged spikes
    tor = smoothstep(0.05, 0.35, fbm(131, X / 9.0, Z / 9.0, 3)) * (2.2 + 1.6 * (fbm(133, X / 4.0, Z / 4.0, 2) * 0.5 + 0.5))
    h = h + tor * outcrop
    fixed_rock = (cliff > 0.3) | (outcrop > 0.35)
    mobile = mobile_all & ~fixed_rock
    wlow = None
    log("cliff cover %.1f%%, outcrops %.1f%%" % (100.0 * (cliff > 0.3).mean(), 100.0 * (outcrop > 0.35).mean()))
    log("erosion done")

    # ------------------------------------------------ foothills
    # the flat corners of the grid (outside ring 3) rise into low rolling
    # foothills towards the grid edge, so the outer world
    # (tools/gen_world.py) meets rolling ground rather than a flat square
    foot_w = smoothstep(412.0, 480.0, R) * (base < 0.25)
    foot = foot_w * (2.0 + 4.5 * (fbm(171, X / 170.0, Z / 170.0, 3) * 0.5 + 0.5)
                     + 2.5 * ridged(173, X / 130.0, Z / 130.0, 3) + fbm(175, X / 25.0, Z / 25.0, 2) * 0.4)
    h = h + foot
    # the same slope-aligned gully detail as the outer world's meadow
    # (tools/gen_world.py gully_filter), so the grid edge does not show
    h = gully_filter(h, X, Z, smoothstep(0.05, 0.6, foot_w), [(64, 0.04), (32, 0.036), (16, 0.03), (8, 0.02)])
    valley = valley & (foot_w < 1e-3)
    log("foothills: %.1f%% of the grid, up to %.1f m" % (100.0 * (foot_w > 0.01).mean(), float(foot.max())))

    # ------------------------------------------------ passes
    h, dist_road, passes, carved = carve_passes(h, X, Z, R, F, dist_water, fixed_rock)
    road_zone = dist_road <= PASS_BED + PASS_SHOULDER + 1.0
    # the road bed, its shoulders and the earthworks keep their levels
    road_zone |= carved & (dist_road < 70.0)
    mobile_all = mobile_all & ~road_zone
    mobile = mobile & ~road_zone

    # ------------------------------------------------ summits
    smooth = ndimage.gaussian_filter(h, 2.0)
    peaks = (smooth == ndimage.maximum_filter(smooth, size=71)) & (smooth > 18.0) & (R < 385.0)
    peaks &= (smooth - ndimage.minimum_filter(smooth, size=71)) > 10.0
    pz, px = np.nonzero(peaks)
    summits = sorted([(float(xs[i]), float(h[j, i]), float(zs[j])) for j, i in zip(pz, px)], key=lambda s: -s[1])
    log("summits: %d" % len(summits))

    # ------------------------------------------------ trail
    # village edge -> ring 0 summit west of the gorge -> ring 1 -> ring 2
    def ring_of(p):
        r = math.hypot(p[0] - CENTRE[0], p[2] - CENTRE[1])
        return 0 if r < 232 else (1 if r < 305 else 2)

    def near_fall(p):
        return 0.0 < p[0] < 95.0 and -300.0 < p[2] < -140.0 or (-60.0 < p[0] < 110.0 and p[2] < -150.0)

    # the ring-0 crest west of the gorge, then the peaks behind the waterfall
    def top_in(x_lo, x_hi, z_lo, z_hi):
        box = np.where((X > x_lo) & (X < x_hi) & (Z > z_lo) & (Z < z_hi) & (F > 0.6), smooth, -1.0)
        j, i = np.unravel_index(np.argmax(box), box.shape)
        return (float(xs[i]), float(h[j, i]), float(zs[j]))
    goals = [top_in(-45, 10, -245, -185), top_in(15, 95, -305, -250), top_in(20, 100, -370, -320)]
    start = (20.0, -128.0)
    log("trail goals: %s" % goals)

    S = 4  # path search grid step (m): no switchback legs shorter than this
    hs = h[::S, ::S]
    ns = hs.shape[0]
    # keep the path well away from cliff edges and tors (dilated 8 m)
    rock_pen = ndimage.maximum_filter(np.maximum(cliff, (outcrop > 0.35) * 1.0), size=17)[::S, ::S]
    blocked = (F[::S, ::S] < 0.3) & (hs > 0.5)

    def search(a, b):
        ai = (int(round((a[1] - Z0) / S)), int(round((a[0] - X0) / S)))
        bi = (int(round((b[2] - Z0) / S)), int(round((b[0] - X0) / S)))
        dist = {ai: 0.0}
        prev = {}
        pq = [(0.0, ai)]
        nbrs = [(dz, dx) for dz in (-2, -1, 0, 1, 2) for dx in (-2, -1, 0, 1, 2) if (dz, dx) != (0, 0) and math.gcd(abs(dz), abs(dx)) == 1]
        while pq:
            d, cur = heapq.heappop(pq)
            if cur == bi:
                break
            if d > dist.get(cur, 1e18):
                continue
            cz, cx = cur
            h0 = hs[cz, cx]
            for dz, dx in nbrs:
                nz, nx = cz + dz, cx + dx
                if not (0 <= nz < ns and 0 <= nx < ns) or blocked[nz, nx]:
                    continue
                run = math.hypot(dz, dx) * S
                g = abs(hs[nz, nx] - h0) / run
                near_end = min(abs(nz - bi[0]) + abs(nx - bi[1]), abs(nz - ai[0]) + abs(nx - ai[1])) < 3
                if g > (0.78 if near_end else 0.45):
                    continue
                steep = max(0.0, g - (0.6 if near_end else 0.32))
                c = run * (1.0 + 6.0 * g * g + 25.0 * rock_pen[nz, nx] + 400.0 * steep * steep) + (3.0 if abs(dz) + abs(dx) > 2 else 0.0)
                nd = d + c
                if nd < dist.get((nz, nx), 1e18):
                    dist[(nz, nx)] = nd
                    prev[(nz, nx)] = cur
                    heapq.heappush(pq, (nd, (nz, nx)))
        if bi not in prev:
            print([ (round(s[0]),round(s[1]),round(s[2])) for s in summits]); raise SystemExit("trail search failed %s -> %s" % (a, b))
        path = [bi]
        while path[-1] != ai:
            path.append(prev[path[-1]])
        path.reverse()
        return [(X0 + p[1] * S, Z0 + p[0] * S) for p in path]

    route = []
    a = start
    for g in goals:
        seg = search(a, g)
        route.extend(seg if not route else seg[1:])
        route.append((g[0], g[2])) # onto the exact top, off the search grid
        a = (g[0], g[2])
    # smooth (Chaikin) and resample every metre
    pts = np.array(route, dtype=np.float64)
    for _ in range(2):
        q = 0.75 * pts[:-1] + 0.25 * pts[1:]
        r_ = 0.25 * pts[:-1] + 0.75 * pts[1:]
        pts = np.vstack([pts[:1], np.column_stack([q, r_]).reshape(-1, 2), pts[-1:]])
    seglen = np.hypot(*(pts[1:] - pts[:-1]).T)
    cum = np.concatenate([[0.0], np.cumsum(seglen)])
    samples = np.arange(0.0, cum[-1], 1.0)
    tx = np.interp(samples, cum, pts[:, 0])
    tz = np.interp(samples, cum, pts[:, 1])
    ty = ndimage.map_coordinates(h, [tz - Z0, tx - X0], order=1)
    ty = ndimage.uniform_filter1d(ty, 7, mode="nearest")
    # grade-limit the tread (cut and fill): no step of the path climbs
    # more than 0.42 m per metre, the mean of the 1D cut/fill envelopes
    def env1d(y, g, lower):
        # g[i]: allowed rise between samples i and i+1 (straight-line metres,
        # so the tight switchback corners stay gentle too)
        out = y.copy()
        for _ in range(2):
            for i in range(1, len(out)):
                out[i] = min(out[i], out[i - 1] + g[i - 1]) if lower else max(out[i], out[i - 1] - g[i - 1])
            for i in range(len(out) - 2, -1, -1):
                out[i] = min(out[i], out[i + 1] + g[i]) if lower else max(out[i], out[i + 1] - g[i])
        return out
    # cut only (never fill): the tread is never above the ground, so no
    # embankment - the lower envelope then trims the cut banks to talus.
    # The last pitch onto each summit may be steeper (a scramble).
    run_d = np.hypot(np.diff(tx), np.diff(tz))
    near_goal = np.zeros(len(run_d), bool)
    for g in goals:
        gi = int(np.argmin(np.hypot(tx - g[0], tz - g[2])))
        near_goal[max(gi - 11, 0):gi + 11] = True
    gstep = np.where(near_goal, 0.8, 0.36) * run_d
    ty_ground = ty.copy()
    ty = env1d(ty, gstep, True)
    cut = ty_ground - ty
    log("path cut: max %.2f m, >1.5 m on %d of %d samples" % (cut.max(), int((cut > 1.5).sum()), len(cut)))
    ty = np.maximum(ty, 0.0)
    gty = np.abs(np.diff(ty)) / np.maximum(np.hypot(np.diff(tx), np.diff(tz)), 1e-6)
    log("trail length %.0f m, tread grade max %.2f" % (cum[-1], gty.max()))

    # carve the bench: nearest trail sample per cell
    seed_grid = np.full((N, N), -1, np.int32)
    ix = np.clip(np.round(tx - X0).astype(int), 0, N - 1)
    iz = np.clip(np.round(tz - Z0).astype(int), 0, N - 1)
    seed_grid[iz, ix] = np.arange(len(tx))
    dist_t, (nz_, nx_) = ndimage.distance_transform_edt(seed_grid < 0, return_indices=True)
    nearest = seed_grid[nz_, nx_]
    # tread height: a normalised gaussian splat of the samples (the nearest
    # sample alone steps at the bends, where Voronoi neighbours lie several
    # metres apart along the path)
    acc = np.zeros((N, N))
    wsum = np.zeros((N, N))
    np.add.at(acc, (iz, ix), ty)
    np.add.at(wsum, (iz, ix), 1.0)
    acc = ndimage.gaussian_filter(acc, 1.6)
    wsum = ndimage.gaussian_filter(wsum, 1.6)
    target = np.where(wsum > 1e-4, acc / np.maximum(wsum, 1e-9), ty[nearest])
    wt = smoothstep(3.4, 1.5, dist_t) * (F > 0.3) * ~road_zone
    h = h + (target - h) * wt
    trail_core = dist_t < 1.6
    # the nearest-sample targets make a fine staircase: smooth the tread
    h = np.where((dist_t < 1.8) & ~road_zone, ndimage.gaussian_filter(h, 1.0), h)
    # no cliff steps right beside the path: fill the embankment below the
    # tread up to talus (the cut never raises ground), then relax everything
    # within 7 m (cut banks)
    near_path = mobile_all & (dist_t < 10.0) & ~trail_core
    h = relax(h, (mobile | near_path) & ~trail_core & (dist_t > 6.0), wlow)
    # a firm shoulder beside the tread: filled up to talus from it, then kept
    shoulder = near_path & (dist_t < 3.2)
    h = envelope(h, shoulder, lower=False)
    h = envelope(h, (mobile | near_path) & ~trail_core & ~shoulder, lower=True)
    # soften the stair-steps the tread's cells leave on the banks
    bank = (dist_t > 1.8) & (dist_t < 7.0) & mobile_all
    h = np.where(bank, ndimage.gaussian_filter(h, 1.0), h)
    h = np.where(valley & ~road_zone, base, h)
    # the talus cut leaves straight facets: break them with fine relief
    fine = (fbm(161, X / 5.0, Z / 5.0, 2) * 0.3 + fbm(163, X / 2.1, Z / 2.1, 2) * 0.1) * smoothstep(1.5, 3.0, dist_t)
    h = h + fine * (mobile_all & ~valley) * m
    res = np.abs(h - target)[dist_t < 1.0]
    log("trail carved; tread residual max %.2f mean %.3f" % (res.max(), res.mean()))

    # ------------------------------------------------ masks + rugged rock
    gz2, gx2 = np.gradient(h)
    slope = np.hypot(gx2, gz2)
    expose = np.clip(smoothstep(0.62, 0.84, ridge + fbm(113, X / 14.0, Z / 14.0, 3) * 0.2) * smoothstep(0.4, 0.75, slope), 0.0, 1.0) * m
    expose *= (0.35 + 0.65 * crest_keep) * smoothstep(4.0, 9.0, dist_t)
    # exposed rock is layered and broken, not a smooth ramp: strata ledges
    # (1-1.8 m steps following the contours, warped) and blocky joints; kept
    # off the path and the summit caps
    rw = np.maximum(smoothstep(0.3, 0.8, expose), smoothstep(0.85, 1.15, slope) * m) * smoothstep(3.0, 6.0, dist_t) * (F > 0.5)
    rw *= smoothstep(8.0, 12.0, dist_road)  # no rock ledges on the pass roads
    lay = 1.0 + 0.8 * (fbm(147, X / 40.0, Z / 40.0, 2) * 0.5 + 0.5)
    hw = h + fbm(143, X / 6.0, Z / 6.0, 2) * 0.6
    kk = hw / lay
    strata = (np.floor(kk) + smoothstep(0.55, 0.95, kk - np.floor(kk))) * lay
    joints = np.abs(fbm(149, X / 7.0, Z / 7.0, 2)) < 0.05
    h = h + ((strata - hw) * 0.85 + fbm(151, X / 2.2, Z / 2.2, 2) * 0.25 - joints * 0.35) * rw
    gz2, gx2 = np.gradient(h)
    slope = np.hypot(gx2, gz2)
    lap = ndimage.gaussian_laplace(h, 5.0)
    concave = np.clip(lap * 6.0, 0.0, 1.0)
    patches = smoothstep(0.32, 0.55, fbm(97, X / 22.0, Z / 22.0, 3))
    rock = np.clip(smoothstep(0.95, 1.35, slope) + cliff * smoothstep(0.7, 1.1, slope) + expose, 0.0, 1.0) * (h > 0.4)
    scree = np.clip((ndimage.gaussian_filter(rock, 2.5) - rock) * 2.5, 0.0, 0.7)
    trail_mask = smoothstep(2.1, 1.0, dist_t + fbm(101, X / 2.5, Z / 2.5, 2) * 0.5) * (F > 0.3)
    # the pass roads: bed and shoulders on the trail channel, fresh-cut dirt on the batters
    road_mask = smoothstep(PASS_BED + PASS_SHOULDER + 0.6, PASS_BED + 0.5, dist_road + fbm(103, X / 2.0, Z / 2.0, 2) * 0.4)
    trail_mask = np.maximum(trail_mask, road_mask)
    batter = smoothstep(0.45, 0.7, slope) * smoothstep(45.0, 25.0, dist_road) * (dist_road > PASS_BED + PASS_SHOULDER)
    dirt = np.clip(smoothstep(0.82, 1.0, slope) * (1.0 - rock) * 0.5 + patches * m * 0.35 + scree
                   + smoothstep(3.0, 2.0, dist_t) * 0.4 + batter * 0.55, 0.0, 1.0) * (h > 0.3)
    lush = np.clip(concave * 0.9 + gully * m * 0.8, 0.0, 1.0)
    mask = np.stack([rock, dirt, lush, trail_mask], axis=-1)
    mask = np.clip(np.round(mask * 255.0), 0, 255).astype(np.uint8)
    log("masks ready")

    # ------------------------------------------------ walkability check
    h00 = h[:-1, :-1]; h10 = h[:-1, 1:]; h01 = h[1:, :-1]; h11 = h[1:, 1:]
    g1 = np.hypot(h10 - h00, h01 - h00)
    g2 = np.hypot(h11 - h01, h11 - h10)
    quad_ok = np.maximum(g1, g2) <= WALK_MAX * 0.97
    lab, nlab = ndimage.label(quad_ok)
    sq = (int(round(start[1] - Z0)), int(round(start[0] - X0)))
    reach = lab == lab[sq]
    hq = h[:-1, :-1]
    rq = R[:-1, :-1]
    mountain = (hq > 3.0) & (rq < 390.0)
    frac = (reach & mountain).sum() / max(mountain.sum(), 1)
    unreached = []
    for s in summits:
        j = int(round(s[2] - Z0)); i = int(round(s[0] - X0))
        ok = reach[max(j - 3, 0):j + 4, max(i - 3, 0):i + 4].any()
        if not ok and math.hypot(s[0] - CENTRE[0], s[2] - CENTRE[1]) < 388.0:
            unreached.append(s)
    bad = []
    for x, y, z in zip(tx, ty, tz):
        j = min(int(round(z - Z0)), N - 2); i = min(int(round(x - X0)), N - 2)
        if not reach[max(j - 1, 0):j + 2, max(i - 1, 0):i + 2].any():
            bad.append((round(x), round(z), round(float(h[j, i]), 1)))
    trail_ok = not bad
    if bad:
        log("  trail samples off the walkable region: %d, e.g. %s" % (len(bad), bad[:8]))
    log("  start label %d, reach cells %d" % (lab[sq], reach.sum()))
    log("walkable: %.1f%% of mountain reachable from the village; summits unreached %d/%d; trail on walkable ground: %s"
        % (100.0 * frac, len(unreached), len(summits), trail_ok))
    steep = (~quad_ok) & mountain
    log("unwalkable (cliff) cover: %.1f%%" % (100.0 * steep.sum() / mountain.sum()))

    # ------------------------------------------------ scatter
    rng = np.random.RandomState(1991)
    records = []
    lushf = lush.astype(np.float64)
    rockf = rock.astype(np.float64)
    dirtf = dirt.astype(np.float64)
    tree_density = fbm(111, X / 45.0, Z / 45.0, 3) * 0.5 + 0.5

    def scatter(kind, count, weight_fn, scale_rng, tint_rng=(0.0, 1.0), clear_trail=2.5):
        xs_ = rng.uniform(X0 + 1, X0 + N - 2, count * 6)
        zs_ = rng.uniform(Z0 + 1, Z0 + N - 2, count * 6)
        ixs = np.round(xs_ - X0).astype(int)
        izs = np.round(zs_ - Z0).astype(int)
        w = weight_fn(izs, ixs)
        w = np.where((h[izs, ixs] > 0.6) & (dist_t[izs, ixs] > clear_trail) & (F[izs, ixs] > 0.2) & (R[izs, ixs] < 400.0), w, 0.0)
        w = np.where(dist_road[izs, ixs] > PASS_CLEAR + 1.0, w, 0.0)  # nothing on the pass roads
        keep = rng.uniform(0, 1, len(w)) < w
        idx = np.nonzero(keep)[0][:count]
        for i in idx:
            records.append([kind, xs_[i], zs_[i], rng.uniform(0, 2 * np.pi), rng.uniform(*scale_rng), rng.uniform(*tint_rng)])
        return len(idx)

    counts = {}
    # 0 large boulders: rock faces and the scree below them
    counts["boulder"] = scatter(0, 2600, lambda j, i: np.clip(rockf[j, i] * 0.9 + dirtf[j, i] * 0.15, 0, 1) * smoothstep(0.2, 0.5, slope[j, i]), (0.9, 2.6), clear_trail=2.2)
    # 1 small stones: everywhere off the grass, denser on dirt
    counts["stone"] = scatter(1, 7000, lambda j, i: np.clip(0.12 + dirtf[j, i] * 0.5 + rockf[j, i] * 0.5, 0, 1), (0.18, 0.6), clear_trail=1.4)
    # 2 shrubs: gentle-to-moderate slopes off rock
    counts["shrub"] = scatter(2, 9000, lambda j, i: (1 - rockf[j, i]) * smoothstep(1.1, 0.5, slope[j, i]) * (0.35 + 0.5 * lushf[j, i]), (0.5, 1.3))
    # 3 ferns: damp gullies and hollows, low and middle slopes
    counts["fern"] = scatter(3, 11000, lambda j, i: (1 - rockf[j, i]) * np.clip(lushf[j, i] * 1.2 + 0.08, 0, 1) * smoothstep(58.0, 30.0, h[j, i]), (0.6, 1.3))
    # 4 tall grass clumps on grassy slopes
    counts["tuft"] = scatter(4, 22000, lambda j, i: (1 - rockf[j, i]) * (1 - dirtf[j, i] * 0.7) * smoothstep(1.0, 0.4, slope[j, i]), (0.6, 1.4))
    # 5 conifers: high slopes, off rock and cliffs
    counts["pine"] = scatter(5, 2600, lambda j, i: (1 - rockf[j, i]) * smoothstep(26.0, 44.0, h[j, i]) * smoothstep(0.95, 0.55, slope[j, i]) * (0.3 + 0.7 * tree_density[j, i]), (0.75, 1.35), clear_trail=3.2)
    # 6 bamboo clumps: low damp ground at the foot and in gullies
    counts["bamboo"] = scatter(6, 520, lambda j, i: (1 - rockf[j, i]) * smoothstep(28.0, 4.0, h[j, i]) * np.clip(lushf[j, i] + 0.45, 0, 1) * smoothstep(0.95, 0.45, slope[j, i]), (0.8, 1.3), clear_trail=3.5)
    # 7 broadleaf canopy trees: gullies and sheltered middle slopes
    counts["canopy"] = scatter(7, 1500, lambda j, i: (1 - rockf[j, i]) * np.clip(lushf[j, i] * 1.3 + 0.1, 0, 1) * smoothstep(52.0, 20.0, h[j, i]) * smoothstep(0.9, 0.5, slope[j, i]) * (0.4 + 0.6 * tree_density[j, i]), (0.8, 1.4), clear_trail=3.2)
    log("scatter: %s" % counts)

    # ------------------------------------------------ write
    # normals of the final surface (world space, packed 0..255)
    gzn, gxn = np.gradient(h)
    nrm = np.stack([-gxn, np.ones_like(h), -gzn], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    np.clip(np.round((nrm * 0.5 + 0.5) * 255.0), 0, 255).astype(np.uint8).tofile(os.path.join(OUT, "normal.bin"))
    # flat valley ground goes under the valley's own ground plane (y -0.05),
    # so the mountain mesh and heightmap never cover it
    # (just under it along the mountain foot, so the heightmap rises out of
    # the valley ground without a step)
    # (the pass roads keep their true levels; the outermost rows sit just
    # under the ground plane, where gen_world.py joins the outer world)
    flat = (h <= 0.02) & ~road_zone
    foot = ndimage.binary_dilation(~flat, iterations=2)
    rim = np.zeros((N, N), bool)
    rim[:3, :] = rim[-3:, :] = rim[:, :3] = rim[:, -3:] = True
    h32 = np.where(flat, np.where(foot | rim, -0.08, -1.5), h).astype(np.float32)
    h32.tofile(os.path.join(OUT, "height.bin"))
    mask.tofile(os.path.join(OUT, "mask.bin"))
    np.array(records, dtype=np.float32).tofile(os.path.join(OUT, "scatter.bin"))
    chunks = []
    nch = (N - 1) // CHUNK
    for cz in range(nch):
        for cx in range(nch):
            blk = h32[cz * CHUNK:cz * CHUNK + CHUNK + 1, cx * CHUNK:cx * CHUNK + CHUNK + 1]
            chunks.append([float(blk.min()), float(blk.max())])
    tyf = ndimage.map_coordinates(h, [tz - Z0, tx - X0], order=1)
    gr = np.abs(np.diff(tyf)) / np.maximum(np.hypot(np.diff(tx), np.diff(tz)), 1e-6)
    worst = np.argsort(-gr)[:6]
    log("trail grade: max %.2f, 99%% %.2f; worst at %s" % (gr.max(), np.percentile(gr, 99), [(round(tx[i]), round(tz[i]), round(float(gr[i]), 2), round(float(dist_t[int(round(tz[i]-Z0)), int(round(tx[i]-X0))]),1), round(float(F[int(round(tz[i]-Z0)), int(round(tx[i]-X0))]),2)) for i in worst]))
    keep = list(range(0, len(tx), 2))
    if keep[-1] != len(tx) - 1:
        keep.append(len(tx) - 1) # always end exactly on the summit
    trail = [[round(float(tx[i]), 2), round(float(h[int(round(tz[i] - Z0)), int(round(tx[i] - X0))]), 2), round(float(tz[i]), 2)] for i in keep]
    goals = [(g[0], float(h[int(round(g[2] - Z0)), int(round(g[0] - X0))]), g[2]) for g in goals]
    meta = {
        "version": 3, "x0": X0, "z0": Z0, "n": N, "chunk": CHUNK, "chunks": chunks,
        "trail": trail, "trail_start": [start[0], float(h[int(start[1] - Z0), int(start[0] - X0)]), start[1]],
        "goals": [list(g) for g in goals],
        "summits": [list(s) for s in summits],
        "walkable_fraction": float(frac), "unreached_summits": len(unreached),
        "passes": [],
    }
    for p in passes:
        idx = list(range(0, len(p["x"]), 2))
        if idx[-1] != len(p["x"]) - 1:
            idx.append(len(p["x"]) - 1)
        meta["passes"].append({
            "name": p["name"], "width": 2.0 * PASS_BED, "shoulder": PASS_SHOULDER,
            "pts": [[round(float(p["x"][i]), 2), round(float(p["z"][i]), 2)] for i in idx],
            "y": [round(float(h32[int(round(p["z"][i] - Z0)), int(round(p["x"][i] - X0))]), 3) for i in idx],
        })
    json.dump(meta, open(os.path.join(OUT, "meta.json"), "w"))
    # preview (optional, path as the first argument): hillshade + masks,
    # unwalkable ground in red
    if len(sys.argv) < 2:
        log("written to %s" % OUT)
        return
    try:
        from PIL import Image
        gz3, gx3 = np.gradient(h)
        shade = np.clip(0.55 + (-gx3 * 0.7 - gz3 * 0.5) / np.sqrt(1 + gx3 ** 2 + gz3 ** 2) * 0.6, 0, 1)
        img = np.stack([shade * (0.55 + 0.45 * rock) + trail_mask * 0.4, shade * (0.8 - 0.3 * rock), shade * (0.45 + 0.3 * lush)], -1)
        img[np.pad(~quad_ok, ((0, 1), (0, 1)), constant_values=False) & (h > 3)] *= np.array([1.0, 0.4, 0.4])
        Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8)).save(sys.argv[1])
    except Exception as ex:  # preview is optional
        log("preview skipped: %s" % ex)
    log("written to %s" % OUT)


if __name__ == "__main__":
    main()
