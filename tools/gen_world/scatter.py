"""Poisson-disk placement and the scatter record builder (were the two
"scatter" sections).
"""
from .const import *
from .coast import BAY, shore_e
from .grids import in_core, tri_height
from .noise import fbm, smoothstep
from .roads import HAMLETS


# ------------------------------------------------ scatter

def poisson(rng, density, r_min, region=None, avoid=None, avoid_r=0.0):
    """Jittered-grid dart throwing + conflict removal: points no closer than
    r_min, with `density(x, z)` in points per hectare."""
    cs = r_min / math.sqrt(2.0)
    if region is None:
        region = (X0 + 1.0, Z0 + 1.0, X0 + NW - 2.0, Z0 + NW - 2.0)
    x0, z0, x1, z1 = region
    nx = int((x1 - x0) / cs)
    nz = int((z1 - z0) / cs)
    out_x, out_z = [], []
    # rows in blocks (memory)
    rows = max(1, int(4e6 / max(nx, 1)))
    for r0 in range(0, nz, rows):
        r1 = min(nz, r0 + rows)
        gi, gj = np.meshgrid(np.arange(nx), np.arange(r0, r1))
        x = x0 + (gi.ravel() + rng.uniform(0, 1, gi.size)) * cs
        z = z0 + (gj.ravel() + rng.uniform(0, 1, gj.size)) * cs
        p = density(x, z) * (cs * cs / 10000.0)
        keep = rng.uniform(0, 1, len(x)) < p
        out_x.append(x[keep])
        out_z.append(z[keep])
    x = np.concatenate(out_x)
    z = np.concatenate(out_z)
    if len(x) == 0:
        return x, z
    pts = np.column_stack([x, z])
    alive = np.ones(len(x), bool)
    pairs = cKDTree(pts).query_pairs(r_min, output_type="ndarray")
    if len(pairs):
        order = rng.permutation(len(pairs))
        for a, b in pairs[order]:
            if alive[a] and alive[b]:
                alive[b] = False
    if avoid is not None and len(avoid) and avoid_r > 0:
        d, _ = cKDTree(avoid).query(pts, distance_upper_bound=avoid_r)
        alive &= ~np.isfinite(d)
    return x[alive], z[alive]


def grid_at(a, x, z):
    i = np.clip(np.round(np.asarray(x) - X0).astype(np.int64), 0, NW - 1)
    j = np.clip(np.round(np.asarray(z) - Z0).astype(np.int64), 0, NW - 1)
    return a[j, i]


# ----------------------------------------------------------------- scatter

SCATTER_NAMES = {0: "bamboo", 1: "banana", 2: "areca", 3: "longan", 4: "bang", 5: "sao", 6: "phuong", 7: "eucalyptus",
                 8: "pine", 9: "coconut", 10: "casuarina", 20: "shrub", 21: "hedge", 22: "coastal_shrub", 30: "boulder",
                 31: "outcrop", 32: "beach_rock", 33: "pebbles", 40: "tall_grass", 41: "wildflowers", 42: "reeds",
                 43: "dune_grass", 44: "lotus", 50: "power_pole", 51: "street_lamp", 52: "umbrella", 53: "lounger", 54: "seashell"}


def scatter_all(W, h, rng, X, Z, rim):
    recs = []                                   # (kind, x, z, yaw, scale, tint)
    big = []                                    # xz of trees / rocks / props placed so far
    counts = {}
    pad_near = ndimage.binary_dilation(W.pads, iterations=2)
    tree_block = W.pads | (W.road_s < 2.5) | W.core_win
    small_block = pad_near | (W.road_s < 1.0) | W.core_win
    lotus_ok = W.pond & (h < -0.3)

    def base_ok(x, z, tree, water_ok=False):
        j = np.clip(np.round(z - Z0).astype(np.int64), 0, NW - 1)
        i = np.clip(np.round(x - X0).astype(np.int64), 0, NW - 1)
        ok = ~(tree_block if tree else small_block)[j, i]
        fx, fz = np.floor(x - X0).astype(np.int64), np.floor(z - Z0).astype(np.int64)
        fx = np.clip(fx, 0, NW - 2)
        fz = np.clip(fz, 0, NW - 2)
        # every surrounding sample must be dry (the triangle under the point)
        if not water_ok:
            ok &= (h[fz, fx] >= 0.05) & (h[fz, fx + 1] >= 0.05) & (h[fz + 1, fx] >= 0.05) & (h[fz + 1, fx + 1] >= 0.05)
        # and never on a road bed / pad on any corner
        for dj, di in ((0, 0), (0, 1), (1, 0), (1, 1)):
            ok &= ~W.road_bed[fz + dj, fx + di] & ~W.pads[fz + dj, fx + di]
        return ok

    def put(kind, x, z, scale, tint=(0.0, 1.0), tree=False, water_ok=False, avoid_r=0.0, register=True):
        x = np.asarray(x, np.float64)
        z = np.asarray(z, np.float64)
        if len(x) == 0:
            counts[kind] = counts.get(kind, 0)
            return
        ok = base_ok(x, z, tree, water_ok)
        if avoid_r > 0 and big:
            B = np.concatenate(big)
            if len(B):
                d, _ = cKDTree(B).query(np.column_stack([x, z]), distance_upper_bound=avoid_r)
                ok &= ~np.isfinite(d)
        x, z = x[ok], z[ok]
        n = len(x)
        recs.append(np.column_stack([np.full(n, kind), x, z, rng.uniform(0, 2 * np.pi, n),
                                     rng.uniform(scale[0], scale[1], n), rng.uniform(tint[0], tint[1], n)]))
        if register:
            big.append(np.column_stack([x, z]))
        counts[kind] = counts.get(kind, 0) + n

    def dens(field_fn):
        return field_fn

    ga = lambda a, x, z: grid_at(a, x, z)
    # ---- town street trees, lamps, power poles (props first: they own their spots)
    for r in W.roads:
        if r.kind != "asphalt":
            continue
        t = np.gradient(r.pts, axis=0)
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        nrm = np.column_stack([-t[:, 1], t[:, 0]])
        in_town = ga(W.wc, r.pts[:, 0], r.pts[:, 1]) > 0.5
        # poles every 35 m on the left, just past the ditch
        s_p = np.arange(10.0, r.cum[-1] - 5, 35.0)
        idx = np.searchsorted(r.cum, s_p).clip(0, len(r.pts) - 1)
        p = r.pts[idx] + nrm[idx] * (r.edge + 2.4)
        put(50, p[:, 0], p[:, 1], (0.95, 1.05))
        # lamps every 25 m in town, right side
        s_l = np.arange(5.0, r.cum[-1] - 5, 25.0)
        idx = np.searchsorted(r.cum, s_l).clip(0, len(r.pts) - 1)
        idx = idx[in_town[idx]]
        p = r.pts[idx] - nrm[idx] * (r.edge + 2.2)
        put(51, p[:, 0], p[:, 1], (0.98, 1.02), avoid_r=1.5)
        # street trees every 12-18 m in town, both sides between lamps / poles
        s = 8.0
        pos = []
        while s < r.cum[-1] - 5:
            pos.append(s)
            s += rng.uniform(12.0, 18.0)
        idx = np.searchsorted(r.cum, np.array(pos)).clip(0, len(r.pts) - 1)
        idx = idx[in_town[idx]]
        side = np.where(rng.uniform(0, 1, len(idx)) < 0.5, 1.0, -1.0)[:, None]
        p = r.pts[idx] + nrm[idx] * side * (r.edge + 2.8)
        kinds = rng.choice([4, 5, 6], len(idx), p=[0.45, 0.3, 0.25])
        for k in (4, 5, 6):
            sel = kinds == k
            put(k, p[sel, 0], p[sel, 1], (0.8, 1.25), tree=True, avoid_r=3.0)
    # power poles along the hamlet roads too
    for r in W.roads:
        if r.kind != "dirt":
            continue
        t = np.gradient(r.pts, axis=0)
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        nrm = np.column_stack([-t[:, 1], t[:, 0]])
        idx = np.searchsorted(r.cum, np.arange(10.0, r.cum[-1] - 5, 35.0)).clip(0, len(r.pts) - 1)
        p = r.pts[idx] + nrm[idx] * (r.edge + 2.2)
        put(50, p[:, 0], p[:, 1], (0.9, 1.0), avoid_r=2.0)
    log("  props along roads: %d poles, %d lamps" % (counts.get(50, 0), counts.get(51, 0)))

    # ---- coast
    sd, shore = W.sd, W.shore
    cw = W.cliff_w
    # resorts: umbrellas + loungers in rows on the sand in front
    for rs in W.resorts:
        sea_dir = np.array([1.0, 0.0]) if rs["name"] == "east" else np.array([0.0, 1.0])
        tan_ = np.array([-sea_dir[1], sea_dir[0]])
        c = np.array(rs["pier"][0])
        ux, uz, lx, lz = [], [], [], []
        for k in range(-6, 7):
            if abs(k) < 1:
                continue
            base = c + tan_ * (k * 9.0) - sea_dir * rng.uniform(14.0, 20.0)
            ux.append(base[0]); uz.append(base[1])
            for sgn in (-1, 1):
                q = base + tan_ * (1.4 * sgn) - sea_dir * 0.8
                lx.append(q[0]); lz.append(q[1])
        put(52, ux, uz, (0.95, 1.05), tint=(0.0, 1.0))
        put(53, lx, lz, (1.0, 1.0), register=False)
    # coconut 20-60 m from the water, casuarina behind
    beachland = (1.0 - cw)
    put_poisson = lambda kind, dens_fn, r_min, scale, **kw: put(kind, *poisson(rng, dens_fn, r_min), scale, **kw)
    put_poisson(9, lambda x, z: 26.0 * ga(beachland, x, z) * smoothstep(16, 22, ga(shore, x, z)) * smoothstep(64, 56, ga(shore, x, z))
                * (ga(sd, x, z) > 0) * (0.5 + 0.5 * (fbm(141, x / 80.0, z / 80.0, 2) > -0.2)), 6.0, (0.85, 1.25), tree=True, avoid_r=4.0)
    put_poisson(10, lambda x, z: 70.0 * ga(beachland, x, z) * smoothstep(58, 70, ga(shore, x, z)) * smoothstep(160, 120, ga(shore, x, z))
                * (ga(sd, x, z) > 0) * smoothstep(-0.25, 0.2, fbm(143, x / 110.0, z / 110.0, 2)), 4.2, (0.8, 1.2), tree=True, avoid_r=3.5)
    put_poisson(43, lambda x, z: 320.0 * ga(W.sand_f, x, z) * smoothstep(10, 18, ga(shore, x, z)) * (ga(sd, x, z) > 0), 1.8, (0.7, 1.3))
    put_poisson(22, lambda x, z: 14.0 * ga(beachland, x, z) * smoothstep(50, 80, ga(sd, x, z)) * smoothstep(320, 180, ga(sd, x, z)), 4.0, (0.7, 1.3), avoid_r=2.0)
    put_poisson(32, lambda x, z: 90.0 * ga(cw, x, z) * smoothstep(-25, -5, ga(sd, x, z)) * smoothstep(14, 2, ga(sd, x, z)), 3.0, (0.6, 2.2), water_ok=True, avoid_r=1.5)
    # (beach rocks may stand in the surf: re-check the rule below)
    # seashells: ~40 per beach (east, south, the bay)
    for name, cx_, cz_ in (("east", *W.resort_e), ("south", *W.resort_s), ("bay", float(shore_e(np.array([BAY[0]]))[0]) - 30.0, BAY[0])):
        n = int(rng.randint(30, 51))
        xx = cx_ + rng.uniform(-260, 260, n * 20)
        zz = cz_ + rng.uniform(-260, 260, n * 20)
        s_ = ga(shore, xx, zz)
        sel = np.nonzero((s_ > 1.5) & (s_ < 22) & (ga(W.sand_f, xx, zz) > 0.6))[0][:n]
        put(54, xx[sel], zz[sel], (0.9, 1.1), register=False)
    log("  coast done")

    # ---- paddies + hamlets
    X_ = None
    hamlet_rings = np.zeros((NW, NW), np.float32)
    for hx, hz, hr in HAMLETS:
        j0, j1 = int(hz - hr - 30 - Z0), int(hz + hr + 30 - Z0)
        i0, i1 = int(hx - hr - 30 - X0), int(hx + hr + 30 - X0)
        dist = np.hypot(X[j0:j1, i0:i1] - hx, Z[j0:j1, i0:i1] - hz)
        hamlet_rings[j0:j1, i0:i1] = np.maximum(hamlet_rings[j0:j1, i0:i1], smoothstep(hr + 2, hr + 7, dist) * smoothstep(hr + 18, hr + 12, dist))
    put_poisson(0, lambda x, z: 420.0 * ga(hamlet_rings, x, z), 3.6, (0.85, 1.3), tree=True, avoid_r=2.5)
    put_poisson(0, lambda x, z: 5.0 * ga(W.main_bund, x, z) * ga(W.wp, x, z) * (ga(W.plot_edge, x, z) < 1.0), 12.0, (0.8, 1.2), tree=True, avoid_r=4.0)
    houses = np.array([[it["x"], it["z"]] for it in W.lots.items if it["zone"] == "hamlet"])
    if len(houses):
        hd = lambda x, z: cKDTree(houses).query(np.column_stack([x, z]))[0]
        near_house = lambda x, z: smoothstep(3.0, 7.0, hd(x, z)) * smoothstep(26.0, 14.0, hd(x, z))
        put_poisson(1, lambda x, z: 90.0 * near_house(x, z), 3.5, (0.8, 1.2), tree=True, avoid_r=2.5)
        put_poisson(2, lambda x, z: 55.0 * near_house(x, z), 4.0, (0.85, 1.2), tree=True, avoid_r=2.5)
        put_poisson(3, lambda x, z: 12.0 * near_house(x, z), 7.0, (0.8, 1.2), tree=True, avoid_r=4.0)
    put_poisson(44, lambda x, z: 1400.0 * ga(lotus_ok, x, z), 1.6, (0.7, 1.3), water_ok=True, register=False)
    near_w = (np.abs(h) < 0.45) & (W.shore < 3.0) & ~W.core_win & ((W.wp > 0.3) | (W.river_d < 40.0))
    put_poisson(42, lambda x, z: 260.0 * ga(near_w, x, z), 1.4, (0.7, 1.3), water_ok=True, register=False)
    put_poisson(20, lambda x, z: 6.0 * ga(W.bund, x, z) + 3.0 * ga(W.wc, x, z) * (ga(W.dirt_f, x, z) < 0.5), 4.0, (0.6, 1.2), avoid_r=2.0)
    hedge_band = ndimage.binary_dilation(W.pads, iterations=4) & ~pad_near
    put_poisson(21, lambda x, z: 10.0 * ga(W.wc, x, z) * ga(hedge_band, x, z), 2.5, (0.8, 1.2), avoid_r=1.5)
    log("  paddies + hamlets done")

    # ---- meadow + rims
    meadow = W.wm * (W.sd > 60.0)
    rockf = W.rock_f
    put_poisson(7, lambda x, z: (2.0 * ga(meadow, x, z) * smoothstep(-0.3, 0.4, fbm(151, x / 400.0, z / 400.0, 2)) + 14.0 * ga(rim, x, z) * (fbm(153, x / 90.0, z / 90.0, 2) > -0.1))
                * (ga(rockf, x, z) < 0.4), 14.0, (0.8, 1.3), tree=True, avoid_r=5.0)
    put_poisson(8, lambda x, z: (1.2 * ga(meadow, x, z) * smoothstep(-0.2, 0.5, fbm(155, x / 500.0, z / 500.0, 2)) + 18.0 * ga(rim, x, z))
                * (ga(rockf, x, z) < 0.4), 9.0, (0.75, 1.35), tree=True, avoid_r=4.0)
    put_poisson(31, lambda x, z: 10.0 * smoothstep(0.55, 0.9, ga(rockf, x, z)) * (ga(W.sd, x, z) > 2), 9.0, (0.8, 2.0), tree=True, avoid_r=3.0)
    put_poisson(30, lambda x, z: 45.0 * smoothstep(0.3, 0.7, ga(rockf, x, z)) * (ga(W.sd, x, z) > 2) + 1.2 * ga(meadow, x, z), 4.0, (0.5, 1.8), tree=True, avoid_r=2.0)
    put_poisson(33, lambda x, z: 25.0 * np.clip(ga(W.dirt_f, x, z), 0, 1) * ga(meadow, x, z) + 12.0 * smoothstep(0.2, 0.6, -ga(W.erosion, x, z)), 3.0, (0.6, 1.4), avoid_r=1.2)
    put_poisson(20, lambda x, z: 10.0 * ga(meadow, x, z) * (1 - ga(rockf, x, z)) * (0.5 + smoothstep(1.0, 3.0, ga(W.flow, x, z))), 4.5, (0.6, 1.4), avoid_r=2.0)
    grassy = lambda x, z: (1 - ga(rockf, x, z)) * (1 - np.clip(ga(W.dirt_f, x, z), 0, 1) * 0.6)
    put_poisson(40, lambda x, z: 150.0 * ga(meadow, x, z) * grassy(x, z) * (0.35 + 0.65 * smoothstep(-0.4, 0.3, fbm(157, x / 60.0, z / 60.0, 2)))
                + 25.0 * ga(W.wp, x, z) * ga(W.bund, x, z), 2.4, (0.7, 1.4), avoid_r=1.0, register=False)
    put_poisson(41, lambda x, z: 70.0 * ga(meadow, x, z) * grassy(x, z) * smoothstep(0.05, 0.45, fbm(159, x / 45.0, z / 45.0, 3)), 2.6, (0.7, 1.3), avoid_r=1.0, register=False)
    log("  meadow done")

    R = np.concatenate([r for r in recs if len(r)])
    # y on the drawn surface
    y = tri_height(h, R[:, 1], R[:, 2])
    out = np.column_stack([R[:, 0], R[:, 1], y, R[:, 2], R[:, 3], R[:, 4], R[:, 5]]).astype(np.float32)
    # in the core zone nothing is streamed
    out = out[~in_core(out[:, 1], out[:, 3])]
    log("scatter: %d records: %s" % (len(out), ", ".join("%s %d" % (SCATTER_NAMES[k], counts[k]) for k in sorted(counts))))
    return out

