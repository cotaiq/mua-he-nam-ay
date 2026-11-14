"""Roads and the railway: planning, profiles, earthworks, batters
(was the "roads" section).
"""
from .const import *
from .coast import shore_e, shore_s
from .grids import tri_height
from .lines import (catmull, lipschitz_profile, polyline_field, resample,
                    seg_distance, wiggle)


# ------------------------------------------------ roads

class Road:
    def __init__(self, name, kind, pts):
        self.name = name
        self.kind = kind
        self.w = ASPHALT_W if kind == "asphalt" else (RAIL_W if kind == "rail" else DIRT_W)
        self.hw = self.w * 0.5
        self.sh = 1.0 if kind == "asphalt" else (1.2 if kind == "rail" else 0.5)
        self.grade = RAIL_GRADE if kind == "rail" else ROAD_GRADE
        self.pts = np.asarray(pts, np.float64)
        self.y = None
        self.bridges = []   # (s0, s1) arc spans over the river

    @property
    def edge(self):         # bed + shoulders
        return self.hw + self.sh


def rounded_rect(x0, z0, x1, z1, r):
    pts = []
    corners = [(x1 - r, z0 + r, -90.0), (x1 - r, z1 - r, 0.0), (x0 + r, z1 - r, 90.0), (x0 + r, z0 + r, 180.0)]
    for cx, cz, a0 in corners:
        for a in np.arange(a0, a0 + 90.0 + 1e-6, 3.0):
            pts.append((cx + r * math.cos(math.radians(a)), cz + r * math.sin(math.radians(a))))
    pts.append(pts[0])
    return resample(pts, 1.0)


HAMLETS = [(-900.0, -230.0, 60.0), (-1380.0, 260.0, 55.0), (-1120.0, 820.0, 60.0), (-1600.0, -700.0, 50.0)]
RESORT_E_Z = 150.0
RESORT_S_X = 520.0
MARKET = (60.0, 40.0)
STATION = (80.0, 20.0)


def plan_roads(W, core_meta):
    roads = []
    ring = rounded_rect(CX0 - 70, CZ0 - 70, CX0 + CN - 1 + 70, CZ0 + CN - 1 + 70, 130.0)
    ring = wiggle(ring, 401, 11.0, 260.0, keep_ends=False)
    ring[-1] = ring[0]
    W.ring = Road("ring", "asphalt", ring)
    roads.append(W.ring)
    # pass extensions: from the core border straight out, then onto the ring
    W.pass_ext = {}
    rt = cKDTree(ring)
    for p in core_meta["passes"]:
        e = np.array(p["pts"][-1], np.float64)
        prev = np.array(p["pts"][-4], np.float64)
        if abs(e[0] - CX0) < 0.01:
            nrm = np.array([-1.0, 0.0])
        elif abs(e[0] - (CX0 + CN - 1)) < 0.01:
            nrm = np.array([1.0, 0.0])
        elif abs(e[1] - CZ0) < 0.01:
            nrm = np.array([0.0, -1.0])
        else:
            nrm = np.array([0.0, 1.0])
        d_in = e - prev
        d_in /= np.linalg.norm(d_in)
        # the ring point straight out along the border normal
        cand = ring[np.abs((ring - e) @ np.array([-nrm[1], nrm[0]])) < 3.0]
        cand = cand[((cand - e) @ nrm) > 0]
        j = cand[np.argmin(np.hypot(*(cand - e).T))]
        ctrl = [e, e + d_in * 6.0 + nrm * 6.0, e + nrm * 30.0, j]
        pts = catmull(ctrl)
        r = Road("pass_%s" % p["name"], "asphalt", pts)
        r.core_pass = p
        roads.append(r)
        W.pass_ext[p["name"]] = r
    # town: the avenue continues the north pass; two more N-S streets, five E-W
    nj = W.pass_ext["north"].pts[-1]
    town = [
        ("avenue", [nj, (nj[0] + 5, -640), (-45, -800), (-30, -1000), (-20, -1200), (-15, -1380)]),
        ("street_w", [(-430, ring[np.argmin(np.abs(ring[:, 0] + 430) + np.where(ring[:, 1] < -300, 0, 1e4))][1]), (-420, -700), (-405, -800), (-395, -1000), (-380, -1260)]),
        ("street_e", [(330, ring[np.argmin(np.abs(ring[:, 0] - 330) + np.where(ring[:, 1] < -300, 0, 1e4))][1]), (335, -640), (340, -745)]),
        ("street_1", [(-660, -622), (-300, -619), (0, -616), (300, -614), (660, -612)]),
        ("street_2", [(-560, -718), (-200, -716), (200, -714), (540, -712)]),
        ("street_3", [(-610, -890), (-200, -893), (200, -896), (600, -898)]),
        ("street_4", [(-560, -1032), (-200, -1030), (200, -1028), (560, -1026)]),
        ("street_5", [(-440, -1182), (-150, -1184), (150, -1186), (440, -1188)]),
    ]
    for name, ctrl in town:
        roads.append(Road(name, "asphalt", catmull(ctrl)))
    # hamlets in the paddies (dirt)
    def ring_pt(x=None, z=None, side=None):
        if x is not None:
            m = np.abs(ring[:, 0] - x) + (np.where(ring[:, 1] > 0, 0, 1e4) if side == "s" else np.where(ring[:, 1] < 0, 0, 1e4))
        else:
            m = np.abs(ring[:, 1] - z) + (np.where(ring[:, 0] < 0, 0, 1e4) if side == "w" else np.where(ring[:, 0] > 0, 0, 1e4))
        return tuple(ring[np.argmin(m)])
    H1, H2, H3, H4 = [(h[0], h[1]) for h in HAMLETS]
    hamlet_roads = [
        ("hamlet_1", [ring_pt(z=-160, side="w"), (-640, -190), (-780, -215), H1]),
        ("hamlet_4", [H1, (-1080, -330), (-1300, -520), (-1480, -640), H4]),
        ("hamlet_2", [H1, (-1020, -120), (-1180, 60), (-1300, 180), H2]),
        ("hamlet_3", [ring_pt(z=380, side="w"), (-640, 520), (-860, 680), (-1020, 780), H3]),
        ("hamlet_23", [H2, (-1330, 450), (-1230, 650), H3]),
    ]
    for name, ctrl in hamlet_roads:
        roads.append(Road(name, "dirt", wiggle(catmull(ctrl), 411 + len(roads), 6.0, 90.0)))
    # resorts
    xe = float(shore_e(np.array([RESORT_E_Z]))[0])
    zs = float(shore_s(np.array([RESORT_S_X]))[0])
    W.resort_e = (xe - 115.0, RESORT_E_Z)
    W.resort_s = (RESORT_S_X, zs - 115.0)
    roads.append(Road("resort_east", "asphalt", wiggle(catmull([ring_pt(z=140, side="e"), (700, 170), (900, 120), (1050, 160), (W.resort_e[0] - 35, W.resort_e[1])]), 421, 10.0, 160.0)))
    roads.append(Road("resort_south", "asphalt", wiggle(catmull([ring_pt(x=240, side="s"), (270, 700), (380, 900), (470, 1060), (W.resort_s[0], W.resort_s[1] - 35)]), 423, 10.0, 160.0)))
    # bus turnarounds (Transit's routes end in a loop, never a U-turn on the
    # spot): the resort roads stop 25 m short and end in a circle; the
    # paddies route's hamlet road gets a roundabout 70 m before the hamlet
    W.turnarounds = []
    for name, cut, through in (("resort_east", 25.0, False), ("resort_south", 25.0, False), ("hamlet_1", 70.0, True)):
        r = next(x for x in roads if x.name == name)
        cum = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(r.pts, axis=0).T))])
        s_end = cum[-1] - cut
        k = int(np.searchsorted(cum, s_end))
        e = r.pts[k]
        t = r.pts[k] - r.pts[max(k - 6, 0)]
        t /= np.linalg.norm(t)
        n_r = np.array([-t[1], t[0]])
        c = e + t * (TURN_R + 3.0)
        th = np.radians(np.arange(180.0, -180.0 - 1e-6, -2.0))
        ring_pts = c[None, :] + TURN_R * (np.cos(th)[:, None] * t[None, :] + np.sin(th)[:, None] * n_r[None, :])
        rest = r.pts[k:]
        r.pts = r.pts[:k + 1]
        stem = np.vstack([e[None, :], ring_pts])
        roads.append(Road("turn_" + name, r.kind, resample(stem, 1.0)))
        if through:
            # the hamlet road carries on from the far side of the circle
            far = c + t * TURN_R
            keep = rest[np.hypot(*(rest - c).T) > TURN_R + 1.0]
            keep = keep[(keep - c) @ t > 0]
            roads.append(Road(name + "_in", r.kind, resample(np.vstack([far[None, :], keep]), 1.0)))
        W.turnarounds.append({"road": name, "end": [round(float(e[0]), 2), round(float(e[1]), 2)], "t": [round(float(t[0]), 4), round(float(t[1]), 4)],
                              "centre": [round(float(c[0]), 2), round(float(c[1]), 2)], "r": TURN_R})
    # the railway loop, profiled first so the roads that cross it meet it level
    rail = rounded_rect(CX0 - RAIL_OFFSET, CZ0 - RAIL_OFFSET, CX0 + CN - 1 + RAIL_OFFSET, CZ0 + CN - 1 + RAIL_OFFSET, RAIL_CORNER)
    rail = wiggle(rail, 431, 5.0, 520.0, keep_ends=False)
    rail[-1] = rail[0]
    W.rail = Road("rail", "rail", rail)
    roads.insert(0, W.rail)
    W.roads = roads
    log("roads planned: %d, %.1f km (rail loop %.1f km, %d turnarounds)" % (len(roads), sum(np.hypot(*np.diff(r.pts, axis=0).T).sum() for r in roads) / 1000.0,
        np.hypot(*np.diff(rail, axis=0).T).sum() / 1000.0, len(W.turnarounds)))


def profile_roads(W, h):
    """Grade-limited heights for every road, pinned where it meets a road
    that already has one (junctions, crossings, the pass ends)."""
    hs = ndimage.gaussian_filter(h, 3.0)
    done = []
    for r in W.roads:
        x, z = r.pts[:, 0], r.pts[:, 1]
        g = tri_height(hs, x, z)
        # over the river the ground is the banks, not the bed
        dr, _ = seg_distance(x, z, W.river)
        on_river = dr < 26.0
        if on_river.any():
            idx = np.nonzero(~on_river)[0]
            g = np.where(on_river, np.interp(np.arange(len(g)), idx, g[idx]), g)
            runs = np.nonzero(np.diff(on_river.astype(int)))[0]
            s = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(r.pts, axis=0).T))])
            starts = [i + 1 for i in runs if not on_river[i]]
            ends = [i for i in runs if on_river[i]]
            if on_river[0]:
                starts = [0] + starts
            if on_river[-1]:
                ends = ends + [len(g) - 1]
            r.bridges = [(float(s[a]), float(s[b]), a, b) for a, b in zip(starts, ends)]
        if r.kind == "dirt":
            g = g + 0.35 * W.paddy_w_at(x, z)          # raised on a dyke over the paddies
        run = np.hypot(*np.diff(r.pts, axis=0).T)
        pins = []
        if r.name.startswith("pass_"):
            y0 = float(r.core_pass["y"][-1]) - 0.1       # core centreline minus crown
            pins.append((0, y0))
        for o in done:
            d, s = seg_distance(x, z, o.pts)
            near = np.nonzero(d < 1.5)[0]
            # crossings / junctions: the nearest sample of each contact run
            if len(near):
                groups = np.split(near, np.nonzero(np.diff(near) > 3)[0] + 1)
                for grp in groups:
                    i = grp[np.argmin(d[grp])]
                    pins.append((int(i), float(np.interp(s[i], o.cum, o.y))))
            # ends that stop just short of another road (T-junctions)
            for i in (0, len(x) - 1):
                if d[i] < o.edge + 3.0 and all(p[0] != i for p in pins):
                    pins.append((i, float(np.interp(s[i], o.cum, o.y))))
        if r is W.rail:
            pins.append((len(x) - 1, float(g[0])))
            pins.append((0, float(g[0])))
        if r is W.ring:
            # the ring must meet each pass end within reach of the grade
            for pe in W.pass_ext.values():
                e = pe.pts[0]
                L = np.hypot(*np.diff(pe.pts, axis=0).T).sum()
                y0 = float(pe.core_pass["y"][-1]) - 0.1
                d, s = seg_distance(np.array([pe.pts[-1, 0]]), np.array([pe.pts[-1, 1]]), r.pts)
                i = int(np.argmin(np.hypot(*(r.pts - pe.pts[-1]).T)))
                gi = float(g[i])
                pins.append((i, float(np.clip(gi, y0 - 0.8 * ROAD_GRADE * L, y0 + 0.8 * ROAD_GRADE * L))))
            pins.append((len(x) - 1, float(g[0])))
            pins.append((0, float(g[0])))
        r.y = lipschitz_profile(g, run, r.grade, pins)
        r.cum = np.concatenate([[0.0], np.cumsum(run)])
        r.pins = pins
        done.append(r)
    W.bridges = []
    W.rail_bridges = []
    for r in W.roads:
        for s0, s1, a, b in r.bridges:
            if r.kind == "rail":
                a0, b0 = max(a - 3, 0), min(b + 3, len(r.pts) - 1)
                W.rail_bridges.append({"s0": round(float(r.cum[a0]), 2), "s1": round(float(r.cum[b0]), 2),
                                       "y0": round(float(r.y[a0]), 3), "y1": round(float(r.y[b0]), 3)})
                continue
            a0, b0 = max(a - 1, 0), min(b + 1, len(r.pts) - 1)
            p0, p1 = r.pts[a0], r.pts[b0]
            W.bridges.append({"road": r.name, "x0": round(float(p0[0]), 2), "z0": round(float(p0[1]), 2),
                              "x1": round(float(p1[0]), 2), "z1": round(float(p1[1]), 2),
                              "y0": round(float(r.y[a0]) + 0.1, 3), "y1": round(float(r.y[b0]) + 0.1, 3), "width": r.w})
    log("road profiles: %s" % ", ".join("%s %.0fm y %.1f..%.1f" % (r.name, r.cum[-1], r.y.min(), r.y.max()) for r in W.roads[:4]))


def carve_roads(W, h):
    """Crowned bed + shoulders at the profile, 0.4 m ditches on the cut
    side, cut/fill batters of at most 38 deg to the ground."""
    NEG = np.float32(1e9)
    s_best = np.full((NW, NW), NEG, np.float32)     # distance past the formation edge (<0 inside the bed)
    y_best = np.full((NW, NW), np.nan, np.float32)
    d_best = np.full((NW, NW), NEG, np.float32)
    hw_best = np.zeros((NW, NW), np.float32)
    kind = np.zeros((NW, NW), np.int8)              # 1 asphalt, 2 dirt
    no_road = W.core_win | (W.river_d < 24.0)
    for r in W.roads:
        j0, i0, jz, ix, d, s = polyline_field(r.pts, 70.0)
        y = np.interp(s, r.cum, r.y)
        sv = (d - r.edge).astype(np.float32)
        J, I = jz + j0, ix + i0
        better = sv < s_best[J, I]
        J, I = J[better], I[better]
        s_best[J, I] = sv[better]
        y_best[J, I] = y[better]
        d_best[J, I] = d[better]
        hw_best[J, I] = r.hw
        kind[J, I] = 1 if r.kind == "asphalt" else (3 if r.kind == "rail" else 2)
    DITCH = 1.5
    form = (s_best <= DITCH) & ~no_road                 # bed, shoulders, ditch strip
    crown = np.where(d_best < hw_best, 0.1 * (1.0 - (d_best / np.maximum(hw_best, 1e-3)) ** 2), 0.0).astype(np.float32)
    seed = np.where(form, y_best + np.where(s_best <= 0, crown, 0.0), np.nan).astype(np.float32)
    corridor = (s_best < 70.0) & ~form & ~no_road
    # cones on a cropped window around the roads
    jj, ii = np.nonzero(form)
    j0, j1 = max(jj.min() - 80, 0), min(jj.max() + 81, NW)
    i0, i1 = max(ii.min() - 80, 0), min(ii.max() + 81, NW)
    hi, lo = cone_fields(seed[j0:j1, i0:i1], corridor[j0:j1, i0:i1], BATTER)
    sub = h[j0:j1, i0:i1]
    zone = corridor[j0:j1, i0:i1]
    before = sub.copy()
    sub[...] = np.where(zone, np.clip(sub, lo, hi), sub)
    f = form[j0:j1, i0:i1]
    ground = before
    sb = s_best[j0:j1, i0:i1]
    yb = y_best[j0:j1, i0:i1]
    # ditch: on the cut side (ground at or above the road), never into the sea
    ditch = f & (sb > 0.0) & (ground >= yb - 0.15)
    dshape = 0.4 * np.sin(np.pi * np.clip(sb / DITCH, 0.0, 1.0))
    val = np.where(ditch, np.maximum(yb - dshape, 0.15), seed[j0:j1, i0:i1])
    sub[...] = np.where(f, val, sub)
    W.road_s = s_best
    W.road_d = d_best
    W.road_kind = kind
    W.road_y = y_best
    W.road_form = form
    W.road_bed = (s_best <= 0.0) & ~no_road
    moved = np.abs(sub - before)
    log("roads carved: formation %d cells, earthworks %.0f m3, max %.1f m" % (int(form.sum()), float(moved.sum()), float(moved.max())))


def cone_fields(seed, zone, talus, rounds=160):
    hi = np.where(np.isnan(seed), np.inf, seed).astype(np.float32)
    lo = np.where(np.isnan(seed), -np.inf, seed).astype(np.float32)
    offs = [(dz, dx) for dz in (-2, -1, 0, 1, 2) for dx in (-2, -1, 0, 1, 2)
            if (dz, dx) != (0, 0) and math.gcd(abs(dz), abs(dx)) == 1]
    n0, n1 = seed.shape
    for it in range(rounds):
        changed = False
        for arr, lower in ((hi, True), (lo, False)):
            pad = np.pad(arr, 2, mode="edge")
            best = arr.copy()
            for dz, dx in offs:
                nb = pad[2 + dz:2 + dz + n0, 2 + dx:2 + dx + n1]
                d = np.float32(talus * math.hypot(dz, dx))
                if lower:
                    np.minimum(best, nb + d, out=best)
                else:
                    np.maximum(best, nb - d, out=best)
            np.copyto(best, arr, where=~zone)
            if not changed and not np.array_equal(best, arr):
                changed = True
            arr[...] = best
        if not changed:
            break
    return hi, lo

