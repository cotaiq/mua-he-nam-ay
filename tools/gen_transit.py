"""Bake the transit network (roads between the village and the rest of the
world, bus routes and stops) into assets/world/transit.json.

The mountain passes (tools/gen_mountains.py) run from the valley edge out to
the ring road, but nothing joined their valley ends to the village lanes, and
the village traffic only drove two small loops. This finds a drivable link
from the village loops to each pass head (A* on a 1 m grid over the core:
houses, trees, fences, water and steep ground are walls; a canal may be
crossed, where a road bridge is then built), smooths it, and chains
village -> link -> pass -> ring -> destination road into one polyline per
bus route, with the stops along it.

usage: python tools/gen_transit.py
"""
import heapq
import json
import math
import os

import numpy as np

GP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOUNT = os.path.join(GP, "assets", "mountains")
WORLD = os.path.join(GP, "assets", "world")

ROAD_HALF = 3.0  # a 6 m road
CLEAR = ROAD_HALF + 0.8  # kept from any obstacle
MAX_SLOPE = 0.12
VILLAGE_LOOPS = {  # Vehicles.gd ROUTES (the village lanes the links start from)
    "town": [[-102.25, -40.25], [-50.2, -40.25], [-50.2, 56.3], [-102.25, 56.3]],
    "east": [[-50.2, 56.3], [-0.5, 56.7], [-0.4, 23.6], [-50.2, 23.6]],
}


def log(*a):
    print("[transit]", *a, flush=True)


mmeta = json.load(open(os.path.join(MOUNT, "meta.json"), encoding="utf-8"))
N = int(mmeta["n"])
X0, Z0 = float(mmeta["x0"]), float(mmeta["z0"])
H = np.fromfile(os.path.join(MOUNT, "height.bin"), dtype=np.float32).reshape(N, N)
wmeta = json.load(open(os.path.join(WORLD, "meta.json"), encoding="utf-8"))
scene = json.load(open(os.path.join(GP, "assets", "scene.json"), encoding="utf-8"))


def gi(x, z):
    return int(round(z - Z0)), int(round(x - X0))


# ------------------------------------------------------------ obstacle grid

block = np.zeros((N, N), dtype=bool)
water = np.zeros((N, N), dtype=bool)
zz, xx = np.mgrid[0:N, 0:N]
wx = xx + X0
wz = zz + Z0


def mark(grid, x, z, rx, rz, pad):
    r0, c0 = gi(x - rx - pad, z - rz - pad)
    r1, c1 = gi(x + rx + pad, z + rz + pad)
    r0, c0 = max(r0, 0), max(c0, 0)
    r1, c1 = min(r1, N - 1), min(c1, N - 1)
    if r1 >= r0 and c1 >= c0:
        grid[r0:r1 + 1, c0:c1 + 1] = True


for c in scene["collision"]:
    k = c.get("kind", "solid")
    x, z = float(c["x"]), float(c["z"])
    if k in ("water", "canal"):
        r = float(c.get("r", 0.0))
        mark(water, x, z, float(c.get("rx", r)), float(c.get("rz", r)), 1.0)
    elif k == "gap":
        continue
    elif k == "trunk":
        mark(block, x, z, 0.4, 0.4, CLEAR - 0.6)
    else:
        mark(block, x, z, float(c.get("rx", 0.5)), float(c.get("rz", 0.5)), CLEAR)

# crops and other planted ground (rice, vegetables): allowed but dear, so a
# link goes round a field rather than through it
plant = np.zeros((N, N), dtype=np.float32)
for g in scene.get("instanceGroups", []):
    nm = str(g.get("name", ""))
    if any(k in nm for k in ("RoadStones", "GrassTufts", "TownLeaves")):
        continue
    for t in g.get("transforms", []):
        m = t.get("localMatrix") if isinstance(t, dict) else None
        if not m:
            continue
        r, c = gi(float(m[12]), float(m[14]))
        if 0 <= r < N and 0 <= c < N:
            plant[max(r - 2, 0):r + 3, max(c - 2, 0):c + 3] = 1.0
log("planted cells", int(plant.sum()))

# steep ground (the valley floor is flat; the passes are carved beds)
# (the valley floor is not in this heightfield: it holds a -1.5 filler there,
# and the step from the filler to the first mountain cell is not a cliff)
valley = H <= -1.49
Hs = np.where(valley, np.nan, H)
gy, gx = np.gradient(Hs)
slope = np.nan_to_num(np.hypot(gx, gy), nan=0.0)
steep = (slope > MAX_SLOPE) & ~valley
block |= steep
log("blocked cells", int(block.sum()), "water", int(water.sum()))


# ------------------------------------------------------------ A*

def astar(starts, goal):
    """Multi-source A* from any of `starts` (grid cells) to `goal`."""
    gr, gc = goal
    dist = {}
    came = {}
    pq = []
    for s in starts:
        if not block[s]:
            dist[s] = 0.0
            heapq.heappush(pq, (math.hypot(s[0] - gr, s[1] - gc), 0.0, s))
    steps = [(-1, 0, 1), (1, 0, 1), (0, -1, 1), (0, 1, 1), (-1, -1, 1.414), (-1, 1, 1.414), (1, -1, 1.414), (1, 1, 1.414)]
    while pq:
        _, d, cur = heapq.heappop(pq)
        if cur == goal:
            path = [cur]
            while cur in came:
                cur = came[cur]
                path.append(cur)
            return path[::-1]
        if d > dist.get(cur, 1e18):
            continue
        r, c = cur
        for dr, dc, w in steps:
            nr, nc = r + dr, c + dc
            if nr < 0 or nc < 0 or nr >= N or nc >= N or block[nr, nc]:
                continue
            cost = w * (1.0 + 60.0 * water[nr, nc] + 12.0 * plant[nr, nc])  # canals and fields: allowed, but dear
            nd = d + cost
            if nd < dist.get((nr, nc), 1e18):
                dist[(nr, nc)] = nd
                came[(nr, nc)] = cur
                heapq.heappush(pq, (nd + math.hypot(nr - gr, nc - gc), nd, (nr, nc)))
    return None


def loop_points(corners, step=2.0):
    pts = []
    for i in range(len(corners)):
        a, b = corners[i], corners[(i + 1) % len(corners)]
        n = max(1, int(math.dist(a, b) / step))
        for k in range(n):
            t = k / n
            pts.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    return pts


def clear_disk(r, c, rad):
    r0, r1 = max(r - rad, 0), min(r + rad, N - 1)
    c0, c1 = max(c - rad, 0), min(c + rad, N - 1)
    block[r0:r1 + 1, c0:c1 + 1] = False


def smooth(pts, iters=3):
    """Chaikin corner cutting, endpoints kept."""
    for _ in range(iters):
        out = [pts[0]]
        for a, b in zip(pts[:-1], pts[1:]):
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        out.append(pts[-1])
        pts = out
    return pts


def resample(pts, step):
    out = [pts[0]]
    acc = 0.0
    for a, b in zip(pts[:-1], pts[1:]):
        seg = math.dist(a, b)
        t = step - acc
        while t <= seg:
            f = t / seg
            out.append((a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f))
            t += step
        acc = (acc + seg) % step
    if math.dist(out[-1], pts[-1]) > 0.5:
        out.append(pts[-1])
    return out


loop_all = []
for name, corners in VILLAGE_LOOPS.items():
    for p in loop_points(corners):
        loop_all.append((name, p))
# the village lanes themselves are open ground for the search
for _, p in loop_all:
    r, c = gi(*p)
    clear_disk(r, c, 3)

links = {}
bridges = []
for pas in wmeta["passes"]:
    head = pas["pts"][0]
    goal = gi(*head)
    clear_disk(goal[0], goal[1], 7)
    starts = [gi(*p) for _, p in loop_all]
    path = astar(starts, goal)
    if path is None:
        log("NO LINK for pass", pas["name"])
        continue
    pts = [(c + X0, r + Z0) for r, c in path]
    start = pts[0]
    loop_name = min(loop_all, key=lambda lp: math.dist(lp[1], start))[0]
    pts = resample(smooth(resample(pts, 4.0), 3), 3.0)
    # canal crossings -> a road bridge over each wet run
    wet = [water[gi(*p)] for p in pts]
    i = 0
    while i < len(pts):
        if wet[i]:
            j = i
            while j + 1 < len(pts) and wet[j + 1]:
                j += 1
            a = pts[max(i - 2, 0)]
            b = pts[min(j + 2, len(pts) - 1)]
            bridges.append({"a": [round(a[0], 2), round(a[1], 2)], "b": [round(b[0], 2), round(b[1], 2)], "width": 7.0})
            i = j + 1
        else:
            i += 1
    length = sum(math.dist(a, b) for a, b in zip(pts[:-1], pts[1:]))
    links[pas["name"]] = {"loop": loop_name, "pts": [[round(x, 2), round(z, 2)] for x, z in pts]}
    log("link to pass %-9s from %s loop at (%.0f, %.0f): %.0f m" % (pas["name"], loop_name, start[0], start[1], length))
log("bridges", len(bridges))


# ------------------------------------------------------------ routes
#
# Every route is a closed circuit driven one way round (traffic pass,
# 2026-09-29): nobody turns round on the spot any more.
#  * in the village a bus leaves the station the way it arrived and goes on
#    round the village loops to its link (a no-U-turn search over the loops,
#    keeping the east loop one-way, the same way as Vehicles.gd), and comes
#    back the short way;
#  * at the far end it goes round a turnaround circle baked into the world
#    (meta.turnarounds / the "turn_*" roads), or, in the city, round the
#    block of streets behind the market;
#  * stops sit on the circuit where it passes them, on the right-hand side.

roads = {r["name"]: [tuple(q) for q in r["pts"]] for r in wmeta["roads"]}
ring = roads["ring"]
turns = {t["road"]: t for t in wmeta.get("turnarounds", [])}


def nearest_i(poly, p):
    return min(range(len(poly)), key=lambda i: (poly[i][0] - p[0]) ** 2 + (poly[i][1] - p[1]) ** 2)


def ring_arc(a, b):
    """The shorter way round the (closed) ring road from near a to near b."""
    ia, ib = nearest_i(ring, a), nearest_i(ring, b)
    n = len(ring)
    fwd = [ring[(ia + k) % n] for k in range((ib - ia) % n + 1)]
    back = [ring[(ia - k) % n] for k in range((ia - ib) % n + 1)]
    return fwd if len(fwd) <= len(back) else back


def chain(parts):
    out = []
    for part in parts:
        for q in part:
            q = (float(q[0]), float(q[1]))
            if out and math.dist(out[-1], q) < 1.0:
                continue
            out.append(q)
    return out


def span(poly, a, b):
    """`poly` from its point nearest a to its point nearest b (either way)."""
    ia, ib = nearest_i(poly, a), nearest_i(poly, b)
    return poly[ia:ib + 1] if ia <= ib else poly[ib:ia + 1][::-1]


def crossing(p1, p2):
    """The point where two polylines come closest (a junction)."""
    best = (1e18, None)
    for i in range(0, len(p1)):
        for j in range(0, len(p2)):
            d = (p1[i][0] - p2[j][0]) ** 2 + (p1[i][1] - p2[j][1]) ** 2
            if d < best[0]:
                best = (d, ((p1[i][0] + p2[j][0]) * 0.5, (p1[i][1] + p2[j][1]) * 0.5))
    return best[1]


# ---- the village loops as a directed graph (town: two-way; east: one-way)
GRID = 3.0
nodes = []   # (x, z)
adj = {}     # node -> set(node)


def node_at(p):
    for i, q in enumerate(nodes):
        if math.dist(p, q) < 1.2:
            return i
    nodes.append((float(p[0]), float(p[1])))
    adj[len(nodes) - 1] = set()
    return len(nodes) - 1


for name, corners in VILLAGE_LOOPS.items():
    pts = loop_points(corners, GRID)
    ids = [node_at(p) for p in pts]
    for k in range(len(ids)):
        a, b = ids[k], ids[(k + 1) % len(ids)]
        if a == b:
            continue
        adj[a].add(b)
        if name != "east":
            adj[b].add(a)


def village_path(start, first_dir, goal):
    """Shortest walk over the loops from the node nearest `start`, leaving
    roughly along `first_dir` (no U-turn), to the node nearest `goal`."""
    s0 = min(range(len(nodes)), key=lambda i: math.dist(nodes[i], start))
    g0 = min(range(len(nodes)), key=lambda i: math.dist(nodes[i], goal))
    fd = (first_dir[0] / math.hypot(*first_dir), first_dir[1] / math.hypot(*first_dir))
    pq = [(0.0, s0, -1)]
    best = {(s0, -1): 0.0}
    came = {}
    while pq:
        d, u, pv = heapq.heappop(pq)
        if u == g0:
            path = [u]
            st = (u, pv)
            while st in came:
                st = came[st]
                path.append(st[0])
            return [nodes[i] for i in path[::-1]]
        if d > best.get((u, pv), 1e18):
            continue
        if pv < 0:
            hx, hz = fd
        else:
            hx, hz = nodes[u][0] - nodes[pv][0], nodes[u][1] - nodes[pv][1]
            L = math.hypot(hx, hz)
            hx, hz = hx / L, hz / L
        for v in adj[u]:
            sx, sz = nodes[v][0] - nodes[u][0], nodes[v][1] - nodes[u][1]
            L = math.hypot(sx, sz)
            if (sx * hx + sz * hz) / L < -0.3:
                continue          # no turning round
            nd = d + L
            if nd < best.get((v, u), 1e18):
                best[(v, u)] = nd
                came[(v, u)] = (u, pv)
                heapq.heappush(pq, (nd, v, u))
    return None


STATION = (-50.2, 12.0)


def link_road(pass_name):
    """The link and the pass as one road, from the village loop to the ring."""
    link = links[pass_name]["pts"]
    pas = [tuple(q) for q in pass_pts[pass_name]]
    return chain([link, pas])


def market_stop():
    for lot in wmeta["lots"]:
        if lot.get("kind") == "market":
            return (float(lot["x"]), float(lot["z"]))
    return (0.0, -960.0)


def turnaround(name):
    """Round the baked turnaround circle at the end of road `name`: from
    its end, the circle once round, back to the end."""
    t = turns[name]
    loop = roads["turn_" + name]
    return chain([loop, [tuple(t["end"])]])


def circle_far(name):
    """The point of the turnaround circle farthest from its road end."""
    t = turns[name]
    c, e = t["centre"], t["end"]
    d = math.dist(c, e)
    return (c[0] + (c[0] - e[0]) / d * t["r"], c[1] + (c[1] - e[1]) / d * t["r"])


def circuit(pass_name, outer):
    """station -> village (no U-turn) -> link/pass -> `outer` (out to the far
    end and back to the pass's ring end) -> pass/link back -> village ->
    station."""
    road = link_road(pass_name)
    j = road[0]
    inbound = village_path(j, (j[0] - road[1][0], j[1] - road[1][1]), STATION)
    arrive = (inbound[-1][0] - inbound[-2][0], inbound[-1][1] - inbound[-2][1])
    outbound = village_path(STATION, arrive, j)
    return chain([outbound, road, outer, road[::-1], inbound])


def smooth_closed(pts, iters=3):
    for _ in range(iters):
        out = []
        n = len(pts)
        for k in range(n):
            a, b = pts[k], pts[(k + 1) % n]
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        pts = out
    return pts


routes = []
pass_pts = {p["name"]: p["pts"] for p in wmeta["passes"]}

if "north" in links:
    av = roads["avenue"]
    s3, s4, sw = roads["street_3"], roads["street_4"], roads["street_w"]
    j3, j4 = crossing(av, s3), crossing(av, s4)
    jw4, jw3 = crossing(sw, s4), crossing(sw, s3)
    ring_end = tuple(pass_pts["north"][-1])
    # up the avenue past the market to street 4, west, south on street_w,
    # east on street 3, and back down the avenue to the ring
    outer = chain([span(av, ring_end, j4), span(s4, j4, jw4), span(sw, jw4, jw3), span(s3, jw3, j3), span(av, j3, ring_end)])
    routes.append({"id": "city", "name": "Thành phố", "fare": 25, "color": [0.2, 0.45, 0.75],
                   "pts": circuit("north", outer), "far": [{"name": "Chợ Trung Tâm", "at": market_stop()}]})

if "southeast" in links:
    se_end = tuple(pass_pts["southeast"][-1])
    east = roads["resort_east"]
    outer = chain([ring_arc(se_end, east[0]), east, turnaround("resort_east"), east[::-1], ring_arc(east[0], se_end)])
    routes.append({"id": "beach_east", "name": "Biển Đông", "fare": 30, "color": [0.1, 0.6, 0.62],
                   "pts": circuit("southeast", outer), "far": [{"name": "Khu nghỉ dưỡng Biển Đông", "at": circle_far("resort_east")}]})
    south = roads["resort_south"]
    outer = chain([ring_arc(se_end, south[0]), south, turnaround("resort_south"), south[::-1], ring_arc(south[0], se_end)])
    routes.append({"id": "beach_south", "name": "Biển Nam", "fare": 30, "color": [0.9, 0.55, 0.15],
                   "pts": circuit("southeast", outer), "far": [{"name": "Bãi biển Nam", "at": circle_far("resort_south")}]})

if "west" in links:
    w_end = tuple(pass_pts["west"][-1])
    h1 = roads["hamlet_1"]
    outer = chain([ring_arc(w_end, h1[0]), h1, turnaround("hamlet_1"), h1[::-1], ring_arc(h1[0], w_end)])
    routes.append({"id": "paddies", "name": "Đồng lúa", "fare": 20, "color": [0.45, 0.62, 0.2],
                   "pts": circuit("west", outer), "far": [{"name": "Xóm Đồng Lúa", "at": circle_far("hamlet_1")}]})

rail = wmeta.get("rail", {})
rail_stations = [(st["name"], (st["x"], st["z"])) for st in rail.get("stations", [])]

for r in routes:
    pts = resample(smooth_closed(resample(r["pts"], 3.0), 2), 2.0)
    cum = [0.0]
    for a, b in zip(pts, pts[1:] + pts[:1]):
        cum.append(cum[-1] + math.dist(a, b))
    total = cum[-1]

    def s_near(p, lo=0.0, hi=1e18):
        best = (1e18, 0.0)
        for i, q in enumerate(pts):
            if lo <= cum[i] <= hi:
                d = math.dist(q, p)
                if d < best[0]:
                    best = (d, cum[i])
        return best

    stops = [{"name": "Bến xe Làng", "s": 0.0}]
    for f in r.pop("far"):
        d, s = s_near(f["at"])
        stops.append({"name": f["name"], "s": round(s, 1)})
    # an interchange stop wherever the circuit passes a railway station, on
    # both the way out and the way back
    for name, at in rail_stations:
        for lo, hi in ((0.0, total * 0.5), (total * 0.5, total)):
            d, s = s_near(at, lo, hi)
            if d < 160.0:
                stops.append({"name": name, "s": round(s, 1)})
    stops.sort(key=lambda st: st["s"])
    r["pts"] = [[round(x, 2), round(z, 2)] for x, z in pts]
    r["length"] = round(total, 1)
    r["stops"] = stops
    r["closed"] = True
    log("route %-12s %6.0f m circuit, fare %d, stops %s" % (r["id"], total, r["fare"], [(st["name"], st["s"]) for st in stops]))

# roads to pave inside the core: each pass's link and valley-side dirt as one road
core = wmeta["core"]


def in_core(p):
    return core["x0"] <= p[0] <= core["x0"] + core["n"] and core["z0"] <= p[1] <= core["z0"] + core["n"]


pave = []
junctions = []
for name, link in links.items():
    pp = [tuple(q) for q in pass_pts[name] if in_core(q)]
    road = chain([link["pts"], resample(pp, 3.0)])
    road = resample(smooth(resample(road, 3.0), 2), 3.0)
    pave.append({"name": "road_" + name, "pts": [[round(float(x), 2), round(float(z), 2)] for x, z in road]})
    start = tuple(link["pts"][0])
    hit = next((jn for jn in junctions if math.dist(jn["at"], start) < 12.0), None)
    if hit is None:
        junctions.append({"at": [round(start[0], 2), round(start[1], 2)], "roads": ["road_" + name], "village": link["loop"]})
    else:
        hit["roads"].append("road_" + name)
log("junctions", [(j["at"], j["roads"]) for j in junctions])

out = {"version": 2, "road_width": ROAD_HALF * 2.0, "station": list(STATION), "pave": pave, "junctions": junctions,
       "village_loops": VILLAGE_LOOPS, "bridges": bridges, "routes": routes}
json.dump(out, open(os.path.join(WORLD, "transit.json"), "w", encoding="utf-8"), ensure_ascii=False)
log("wrote", os.path.join(WORLD, "transit.json"))
