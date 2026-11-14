"""Lot placement: town blocks, hamlets, resorts, rail stations, pads
(was the "lots" section).
"""
from .const import *
from .noise import smoothstep
from .roads import HAMLETS, MARKET, STATION


# ------------------------------------------------ lots

def rect_cells(x, z, w, d, yaw, grow=0.0):
    """Grid cells inside a rotated rectangle (local u along w, v along d;
    world = centre + u*(cos yaw, -sin yaw) + v*(sin yaw, cos yaw), Godot's
    rotation about +Y) grown by `grow`, with their outside distance."""
    c, s = math.cos(yaw), math.sin(yaw)
    ext = 0.5 * math.hypot(w, d) + grow + 3.5
    i0, i1 = int(math.floor(x - ext - X0)), int(math.ceil(x + ext - X0)) + 1
    j0, j1 = int(math.floor(z - ext - Z0)), int(math.ceil(z + ext - Z0)) + 1
    i0, j0 = max(i0, 0), max(j0, 0)
    i1, j1 = min(i1, NW), min(j1, NW)
    II, JJ = np.meshgrid(np.arange(i0, i1), np.arange(j0, j1))
    dx = X0 + II - x
    dz = Z0 + JJ - z
    u = dx * c - dz * s
    v = dx * s + dz * c
    ou = np.maximum(np.abs(u) - w * 0.5, 0.0)
    ov = np.maximum(np.abs(v) - d * 0.5, 0.0)
    dist = np.hypot(ou, ov)
    return JJ, II, dist


class Lots:
    def __init__(self):
        self.items = []
        self.occ = np.zeros((NW, NW), bool)

    def free(self, x, z, w, d, yaw, W, grow=1.0, road_clear=1.0, extra=None):
        JJ, II, dist = rect_cells(x, z, w, d, yaw, grow)
        inside = dist <= grow
        if not inside.any():
            return False
        J, I = JJ[inside], II[inside]
        if J.min() <= 1 or I.min() <= 1 or J.max() >= NW - 2 or I.max() >= NW - 2:
            return False
        if self.occ[J, I].any() or W.core_win[J, I].any():
            return False
        if (W.road_s[J, I] < road_clear + 1.5).any():
            return False
        if (W.river_d[J, I] < 32.0).any() or (W.water_design[J, I]).any():
            return False
        if extra is not None and not extra(J, I):
            return False
        return True

    def add(self, zone, x, z, w, d, yaw, floors, kind="house", **kw):
        JJ, II, dist = rect_cells(x, z, w, d, yaw, 1.0)
        self.occ[JJ[dist <= 1.0], II[dist <= 1.0]] = True
        it = {"zone": zone, "x": round(float(x), 2), "z": round(float(z), 2), "w": round(float(w), 2),
              "d": round(float(d), 2), "yaw": round(float(yaw), 4), "floors": int(floors), "y": 0.0, "kind": kind}
        it.update(kw)
        self.items.append(it)
        return it


def plan_lots(W, rng):
    L = Lots()
    plan_rail_stations(W, L)                      # first: the houses keep off the stations
    town_c = (-20.0, -900.0)
    avenue = next(r for r in W.roads if r.name == "avenue")
    # market square beside the avenue, station on street_1 near the east street
    def along(r, s):
        i = int(np.clip(np.searchsorted(r.cum, s), 1, len(r.pts) - 1))
        p = r.pts[i]
        t = r.pts[i] - r.pts[i - 1]
        t /= np.linalg.norm(t)
        return p, t
    s_m = float(np.interp(-960.0, avenue.pts[::-1, 1], avenue.cum[::-1]))
    p, t = along(avenue, s_m)
    n = np.array([-t[1], t[0]])
    if n[0] < 0:
        n = -n
    off = avenue.edge + 1.5 + 2.5 + MARKET[1] * 0.5
    c = p + n * off
    # local -v (the lot's front, Godot forward) faces the street
    yaw_f = facing_yaw(t, n)
    L.add("city", c[0], c[1], MARKET[0], MARKET[1], yaw_f, 0, kind="market")
    st1 = next(r for r in W.roads if r.name == "street_1")
    s_s = float(np.interp(260.0, st1.pts[:, 0], st1.cum))
    p, t = along(st1, s_s)
    n = np.array([-t[1], t[0]])
    if n[1] > 0:
        n = -n                                # north side of street_1
    c = p + n * (st1.edge + 1.5 + 2.5 + STATION[1] * 0.5)
    L.add("city", c[0], c[1], STATION[0], STATION[1], facing_yaw(t, n), 1, kind="station")
    # rows of houses along every town street
    town_roads = [r for r in W.roads if r.name == "avenue" or r.name.startswith("street")]
    for r in town_roads:
        for side in (1.0, -1.0):
            s = float(rng.uniform(0, 6))
            while s < r.cum[-1] - 8:
                f = float(rng.uniform(6.0, 10.0))
                dep = float(rng.uniform(12.0, 20.0))
                sc = s + f * 0.5
                p, t = along(r, sc)
                n = np.array([-t[1], t[0]]) * side
                c = p + n * (r.edge + 1.5 + 2.5 + dep * 0.5)
                s += f + float(rng.uniform(0.4, 1.6))
                dc = math.hypot(c[0] - town_c[0], (c[1] - town_c[1]) * 1.3)
                if W.city_w_at(c[0], c[1]) < 0.5:
                    continue
                if rng.uniform() > 0.97 * smoothstep(820.0, 380.0, dc) + 0.03:
                    s += float(rng.uniform(4.0, 25.0))
                    continue
                yaw = facing_yaw(t, n)
                if not L.free(c[0], c[1], f, dep, yaw, W):
                    continue
                floors = int(rng.randint(3, 6)) if dc < 260.0 else int(rng.randint(2, 5))
                L.add("city", c[0], c[1], f, dep, yaw, floors)
    n_city = len(L.items)
    # hamlets: 8-15 houses each on the mound
    for k, (hx, hz, hr) in enumerate(HAMLETS):
        want = int(rng.randint(8, 16))
        got, tries = 0, 0
        while got < want and tries < 600:
            tries += 1
            a = rng.uniform(0, 2 * np.pi)
            rr = hr * math.sqrt(rng.uniform(0.04, 0.72))
            x, z = hx + rr * math.cos(a), hz + rr * math.sin(a)
            w, d = float(rng.uniform(6.0, 9.0)), float(rng.uniform(7.0, 10.0))
            # face the hamlet road or the centre, loosely
            yaw = math.atan2(hx - x, hz - z) + math.pi + rng.uniform(-0.35, 0.35)
            if not L.free(x, z, w, d, yaw, W, grow=2.0):
                continue
            L.add("hamlet", x, z, w, d, yaw, int(rng.randint(1, 3)), hamlet=k)
            got += 1
    n_ham = len(L.items) - n_city
    # resorts: 12-20 bungalows facing the sea, a pool pad, a pier
    W.resorts = []
    for name, (rx, rz), sea_dir in (("east", W.resort_e, (1.0, 0.0)), ("south", W.resort_s, (0.0, 1.0))):
        sd_ = np.array(sea_dir)
        tan_ = np.array([-sd_[1], sd_[0]])
        yaw = facing_yaw(tan_, -sd_)         # front (-v) towards the sea
        want = int(rng.randint(12, 21))
        got = 0
        for row in range(3):
            for col in range(-4, 5):
                if got >= want:
                    break
                o = 30.0 - row * 22.0 + rng.uniform(-3, 3)
                c = np.array([rx, rz]) + sd_ * o + tan_ * (col * 17.0 + (row % 2) * 8.5 + rng.uniform(-2, 2))
                ci, cj = int(round(c[0] - X0)), int(round(c[1] - Z0))
                if W.sd[cj, ci] < 45.0 or W.cliff_w[cj, ci] > 0.1:
                    continue
                if not L.free(c[0], c[1], 6.0, 7.0, yaw, W, grow=2.0):
                    continue
                L.add("resort", c[0], c[1], 6.0, 7.0, yaw, 1, resort=name)
                got += 1
        pool_it = None
        for a_, b_ in ((-5, 30), (-5, -30), (-20, 45), (-20, -45), (8, 60), (8, -60), (-30, 0), (-45, 30), (-45, -30)):
            pool = np.array([rx, rz]) + sd_ * a_ + tan_ * b_
            if L.free(pool[0], pool[1], 24.0, 12.0, yaw, W, grow=2.0):
                pool_it = L.add("resort", pool[0], pool[1], 24.0, 12.0, yaw, 0, kind="pool", resort=name)
                break
        # pier: from the top of the beach out 130 m to sea
        start = np.array([rx, rz]) + sd_ * 60.0
        k = 0
        while k < 400:
            ci, cj = int(round(start[0] - X0)), int(round(start[1] - Z0))
            if W.sd[cj, ci] < 8.0:
                break
            start = start + sd_
            k += 1
        pier = [start.tolist(), (start + sd_ * 130.0).tolist()]
        W.resorts.append({"name": name, "x": round(float(rx), 2), "z": round(float(rz), 2),
                          "bungalows": got, "pier": [[round(v, 2) for v in p_] for p_ in pier], "pier_width": 3.0,
                          "pool": None if pool_it is None else {k_: pool_it[k_] for k_ in ("x", "z", "w", "d", "yaw")}})
    log("lots: city %d (incl. market + station), hamlet %d, resort %d (pools: %d)" % (n_city, n_ham, len(L.items) - n_city - n_ham,
        sum(1 for r in W.resorts if r["pool"] is not None)))
    W.lots = L


RAIL_STATIONS = [  # name, a point the station should be near, on the outer side?
    ("Ga Thành Phố", (0.0, -600.0)),
    ("Ga Đồng Lúa", (-600.0, -40.0)),
    ("Ga Xóm Bãi", (-600.0, 300.0)),
    ("Ga Biển Nam", (110.0, 560.0)),
    ("Ga Biển Đông", (560.0, 20.0)),
]
PLATFORM_LEN = 120.0
STATION_D = 17.0     # platform (5 m) + the station building behind it


def plan_rail_stations(W, L):
    """A station lot beside the track per RAIL_STATIONS: on the outer side
    of the loop, flattened to the rail's own height (lot y_fixed)."""
    r = W.rail
    W.stations = []
    ctr = np.array([CX0 + CN * 0.5, CZ0 + CN * 0.5])
    for name, near in RAIL_STATIONS:
        i = int(np.argmin(np.hypot(*(r.pts - np.array(near)).T)))
        s_mid = float(r.cum[i])
        a = int(np.searchsorted(r.cum, s_mid - PLATFORM_LEN * 0.5))
        b = int(np.searchsorted(r.cum, s_mid + PLATFORM_LEN * 0.5))
        p = r.pts[i]
        t = r.pts[min(b, len(r.pts) - 1)] - r.pts[max(a, 0)]
        t /= np.linalg.norm(t)
        n = np.array([-t[1], t[0]])
        if (p - ctr) @ n < 0:
            n = -n                                  # outer side
        c = p + n * (r.hw + r.sh + 0.2 + STATION_D * 0.5)
        y = float(np.max(r.y[max(a, 0):b + 1]))
        it = L.add("rail", c[0], c[1], PLATFORM_LEN, STATION_D, facing_yaw(t, -n), 1, kind="rail_station")
        it["y_fixed"] = y
        it["name"] = name
        W.stations.append({"name": name, "s": round(s_mid, 1), "side": 1 if (n @ np.array([-t[1], t[0]])) > 0 else -1,
                           "x": round(float(c[0]), 2), "z": round(float(c[1]), 2), "y": round(y, 3)})
    log("rail stations: %s" % ", ".join("%s @%.0f m" % (st["name"], st["s"]) for st in W.stations))


def facing_yaw(t, n):
    """Yaw whose local +u runs along t and whose front (local -v, Godot's
    forward) faces -n (towards the street / the sea when n points away)."""
    # local v axis in world = (sin yaw, cos yaw); want it = n (away from the street)
    return math.atan2(n[0], n[1])


def flatten_pads(W, h):
    pads = np.zeros((NW, NW), bool)
    for it in W.lots.items:
        yaw = it["yaw"]
        JJ, II, dist = rect_cells(it["x"], it["z"], it["w"], it["d"], yaw, 3.0)
        inside = dist <= 0.0
        J, I = JJ[inside], II[inside]
        y = float(it["y_fixed"]) if "y_fixed" in it else float(np.mean(h[J, I]))
        it["y"] = round(y, 3)
        free = ~W.road_form[JJ, II] & ~pads[JJ, II] & ~W.core_win[JJ, II]
        t = smoothstep(0.0, 3.0, dist)
        cur = h[JJ, II]
        h[JJ, II] = np.where(free, np.float32(y) + (cur - np.float32(y)) * t, cur)
        h[J, I] = np.float32(y)
        pads[J, I] = True
    W.pads = pads
    log("pads flattened: %d lots, %d cells" % (len(W.lots.items), int(pads.sum())))

