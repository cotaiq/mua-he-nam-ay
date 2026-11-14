"""Output: cells/overview/meta write, self-check, preview PNG
(was the "write" section).
"""
from .const import *
from .grids import in_core, tri_height
from .lines import resample, seg_distance
from .lots import rect_cells
from .roads import HAMLETS
from .scatter import SCATTER_NAMES


# ----------------------------------------------------------------- write

def write_all(W, h, mask, shore_u8, recs, core_meta, hc, preview):
    os.makedirs(os.path.join(OUT, "cells"), exist_ok=True)
    assert not np.isnan(h).any(), "NaN in heights"
    h = h.astype(np.float32)
    # scatter per cell, index unique within the cell
    cx = np.clip(((recs[:, 1] - X0) // CELL).astype(int), 0, CELLS - 1)
    cz = np.clip(((recs[:, 3] - Z0) // CELL).astype(int), 0, CELLS - 1)
    order = np.lexsort((recs[:, 0], cz * CELLS + cx))
    recs, cx, cz = recs[order], cx[order], cz[order]
    key = cz * CELLS + cx
    starts = np.searchsorted(key, np.arange(CELLS * CELLS))
    ends = np.searchsorted(key, np.arange(CELLS * CELLS), side="right")
    total = 0
    for j in range(CELLS):
        for i in range(CELLS):
            hh = h[j * CELL:j * CELL + CS, i * CELL:i * CELL + CS]
            mm = mask[j * CELL:j * CELL + CS, i * CELL:i * CELL + CS]
            ss = shore_u8[j * CELL:j * CELL + CS, i * CELL:i * CELL + CS]
            k = j * CELLS + i
            sc = recs[starts[k]:ends[k]].copy()
            rec8 = np.zeros((len(sc), 8), np.float32)
            rec8[:, :7] = sc
            rec8[:, 7] = np.arange(len(sc))
            with open(os.path.join(OUT, "cells", "c_%d_%d.bin" % (i, j)), "wb") as f:
                f.write(b"WCL1")
                f.write(struct.pack("<IiiI", 1, i, j, CS))
                f.write(np.ascontiguousarray(hh, "<f4").tobytes())
                f.write(np.ascontiguousarray(mm).tobytes())
                f.write(np.ascontiguousarray(ss).tobytes())
                f.write(struct.pack("<I", len(rec8)))
                f.write(np.ascontiguousarray(rec8, "<f4").tobytes())
            total += len(rec8)
    log("cells written: 256, scatter %d" % total)
    # overview: point heights every 16 m, masks averaged over 16 m
    ov = h[::16, ::16]
    mg = ndimage.uniform_filter(mask[..., 0].astype(np.float32), 16)[::16, ::16]
    mr = ndimage.uniform_filter(mask[..., 2].astype(np.float32), 16)[::16, ::16]
    ms = ndimage.uniform_filter(mask[..., 3].astype(np.float32), 16)[::16, ::16]
    md = ndimage.uniform_filter((mask[..., 6].astype(np.float32) + mask[..., 7]).clip(0, 255), 16)[::16, ::16]
    om = np.clip(np.round(np.stack([mg, mr, ms, md], -1)), 0, 255).astype(np.uint8)
    with open(os.path.join(OUT, "overview.bin"), "wb") as f:
        f.write(b"WOV1")
        f.write(struct.pack("<Ifff", 257, X0, Z0, 16.0))
        f.write(np.ascontiguousarray(ov, "<f4").tobytes())
        f.write(np.ascontiguousarray(om).tobytes())
    # meta
    def pts4(p, every=4):
        idx = list(range(0, len(p), every))
        if idx[-1] != len(p) - 1:
            idx.append(len(p) - 1)
        return [[round(float(p[i, 0]), 2), round(float(p[i, 1]), 2)] for i in idx]
    roads = [{"name": r.name, "kind": r.kind, "width": r.w, "pts": pts4(r.pts)} for r in W.roads if r.kind != "rail"]
    rl = W.rail
    # level crossings: where a road's centreline meets the track
    crossings = []
    for r in W.roads:
        if r.kind == "rail":
            continue
        d, s_ = seg_distance(r.pts[:, 0], r.pts[:, 1], rl.pts)
        near = np.nonzero(d < 1.5)[0]
        if len(near):
            for grp in np.split(near, np.nonzero(np.diff(near) > 3)[0] + 1):
                i = grp[np.argmin(d[grp])]
                j = min(max(i, 1), len(r.pts) - 1)
                rt = r.pts[j] - r.pts[j - 1]
                crossings.append({"road": r.name, "s": round(float(s_[i]), 2), "x": round(float(r.pts[i, 0]), 2), "z": round(float(r.pts[i, 1]), 2),
                                  "road_dir": [round(float(rt[0] / np.linalg.norm(rt)), 4), round(float(rt[1] / np.linalg.norm(rt)), 4)], "width": r.w})
    rail_meta = {"pts": [[round(float(q[0]), 2), round(float(q[1]), 2), round(float(yv), 3)] for q, yv in zip(rl.pts[::2], rl.y[::2])],
                 "closed": True, "length": round(float(rl.cum[-1]), 1), "formation": rl.w,
                 "stations": W.stations, "bridges": W.rail_bridges, "crossings": crossings}
    log("rail: %.0f m, %d stations, %d bridges, %d level crossings" % (rl.cum[-1], len(W.stations), len(W.rail_bridges), len(crossings)))
    passes = []
    for name in ("west", "north", "southeast"):
        cp = next(p for p in core_meta["passes"] if p["name"] == name)
        ext = W.pass_ext[name]
        passes.append({"name": name, "pts": [list(map(float, q)) for q in cp["pts"]] + pts4(ext.pts, 2)[1:]})
    lots = []
    for it in W.lots.items:
        lots.append(it)
    hamlets = [{"x": hx, "z": hz, "r": hr} for hx, hz, hr in HAMLETS]
    def spawn_at(x, z):
        return [round(float(x), 1), round(float(z), 1)]
    h1 = HAMLETS[0]
    mk = next(it for it in W.lots.items if it.get("kind") == "market")
    # a meadow knoll south-east of the core
    mj, mi = np.unravel_index(np.argmax(np.where((W.wm > 0.9) & (W.sd > 400) & (W.d_core > 250) & (W.road_s > 20)
                                                  & (np.abs(np.arange(NW)[None, :] - (700 - X0)) < 250) & (np.abs(np.arange(NW)[:, None] - (700 - Z0)) < 250), h, -1e9)), h.shape)
    be = np.array(W.resorts[0]["pier"][0]) + np.array([-12.0, 25.0])
    bs = np.array(W.resorts[1]["pier"][0]) + np.array([25.0, -12.0])
    meta = {
        "version": 1, "x0": X0, "z0": Z0, "cell": CELL, "cells": CELLS, "sea_level": SEA,
        "core": {"x0": CX0, "z0": CZ0, "n": CN},
        "roads": roads,
        "passes": passes,
        "lots": lots,
        "river": pts4(W.river, 10),
        "river_width": 30.0,
        "bridges": W.bridges,
        "rail": rail_meta,
        "turnarounds": W.turnarounds,
        "resorts": W.resorts,
        "hamlets": hamlets,
        "ponds": [{"x": round(p[0], 1), "z": round(p[1], 1), "r": round(p[2], 1)} for p in W.ponds],
        "spawn_points": {"paddies": spawn_at(h1[0] + 20.0, h1[1] + 5.0), "city": spawn_at(mk["x"], mk["z"]),
                         "beach_east": spawn_at(*be), "beach_south": spawn_at(*bs),
                         "meadow": spawn_at(X0 + mi, Z0 + mj)},
        "scatter_kinds": {str(k): v for k, v in SCATTER_NAMES.items()},
        "lot_axes": "local u along w, v along d; world = (x,z) + u*(cos yaw, -sin yaw) + v*(sin yaw, cos yaw); front (-v) faces the street / sea",
    }
    with open(os.path.join(OUT, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f)
    log("overview + meta written")
    ok = self_check(W, h, recs, meta, hc)
    if preview:
        save_preview(W, h, mask, preview)
    sizes = {}
    tot = os.path.getsize(os.path.join(OUT, "overview.bin")) + os.path.getsize(os.path.join(OUT, "meta.json"))
    for fn in os.listdir(os.path.join(OUT, "cells")):
        tot += os.path.getsize(os.path.join(OUT, "cells", fn))
    for fn in ("overview.bin", "meta.json"):
        sizes[fn] = os.path.getsize(os.path.join(OUT, fn))
    cell_sz = [os.path.getsize(os.path.join(OUT, "cells", f)) for f in os.listdir(os.path.join(OUT, "cells"))]
    log("sizes: cells %d files %.1f MB (%.2f..%.2f MB each), overview %.1f KB, meta %.1f KB, total %.1f MB"
        % (len(cell_sz), sum(cell_sz) / 1e6, min(cell_sz) / 1e6, max(cell_sz) / 1e6, sizes["overview.bin"] / 1e3, sizes["meta.json"] / 1e3, tot / 1e6))
    if not ok:
        log("WORLD BAKE FAILED")
        sys.exit(1)
    log("WORLD BAKE OK (%.1f min)" % ((time.time() - t_start) / 60.0))


def self_check(W, h, recs, meta, hc):
    fails = []
    def fail(msg):
        fails.append(msg)
        print("  CHECK FAILED:", msg, flush=True)
    # re-read every cell: shared edges, NaN, core window
    grid = np.zeros((NW, NW), np.float32)
    got = np.zeros((NW, NW), bool)
    for j in range(CELLS):
        for i in range(CELLS):
            with open(os.path.join(OUT, "cells", "c_%d_%d.bin" % (i, j)), "rb") as f:
                raw = f.read()
            assert raw[:4] == b"WCL1"
            ver, ci, cj, n = struct.unpack("<IiiI", raw[4:20])
            assert (ver, ci, cj, n) == (1, i, j, CS)
            hh = np.frombuffer(raw, "<f4", CS * CS, 20).reshape(CS, CS)
            if np.isnan(hh).any():
                fail("NaN in cell %d,%d" % (i, j))
            off = 20 + CS * CS * 4 + CS * CS * 8 + CS * CS
            cnt = struct.unpack("<I", raw[off:off + 4])[0]
            assert len(raw) == off + 4 + cnt * 32, "cell %d,%d size" % (i, j)
            sl = (slice(j * CELL, j * CELL + CS), slice(i * CELL, i * CELL + CS))
            prev = grid[sl]
            dup = got[sl]
            if dup.any():
                dd = np.abs(prev[dup] - hh[dup])
                if dd.max() > 0.001:
                    k = np.argmax(np.where(dup, np.abs(prev - hh), 0))
                    jj, ii = np.unravel_index(k, hh.shape)
                    fail("shared edge of cell %d,%d differs by %.4f at x %.1f z %.1f" % (i, j, dd.max(), X0 + i * CELL + ii, Z0 + j * CELL + jj))
            grid[sl] = hh
            got[sl] = True
    core = grid[CJ:CJ + CN, CI:CI + CN]
    dcore = np.abs(core - hc)
    if dcore.max() > 0.001:
        jj, ii = np.unravel_index(np.argmax(dcore), dcore.shape)
        fail("core window differs from height.bin by %.4f at x %.1f z %.1f" % (dcore.max(), CX0 + ii, CZ0 + jj))
    print("  cells: edges ok, core window max diff %.6f m, NaN none" % dcore.max(), flush=True)
    # road grades (off the bridges)
    worst = (0.0, None)
    ground = lambda x, z: np.where(in_core(x, z), np.maximum(tri_height(grid, x, z), 0.0), tri_height(grid, x, z))
    for r in W.roads:
        P = r.pts[::4]
        if len(r.pts) - 1 not in range(0, len(r.pts), 4):
            P = np.vstack([P, r.pts[-1:]])
        cum = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(P, axis=0).T))])
        y = ground(P[:, 0], P[:, 1])
        g = np.abs(np.diff(y)) / np.maximum(np.diff(cum), 1e-6)
        mid = 0.5 * (cum[1:] + cum[:-1])
        on_bridge = np.zeros(len(g), bool)
        for s0, s1, _, _ in r.bridges:
            on_bridge |= (cum[1:] > s0 - 6.0) & (cum[:-1] < s1 + 6.0)
        g = np.where(on_bridge, 0.0, g)
        k = int(np.argmax(g))
        if g[k] > worst[0]:
            worst = (float(g[k]), (r.name, round(float(P[k, 0]), 1), round(float(P[k, 1]), 1)))
        bad = np.nonzero(g > 0.12)[0]
        if len(bad):
            fail("road %s grade %.3f > 12%% at %s" % (r.name, g[bad].max(), [(round(float(P[b, 0]), 1), round(float(P[b, 1]), 1)) for b in bad[:5]]))
    print("  roads: max grade %.3f at %s" % worst, flush=True)
    # pads flat
    worst_pad = 0.0
    for it in meta["lots"]:
        JJ, II, dist = rect_cells(it["x"], it["z"], it["w"] - 1.0, it["d"] - 1.0, it["yaw"], 0.0)
        ins = dist <= 0.0
        if not ins.any():
            continue
        vals = grid[JJ, II]
        gz_ = np.abs(np.diff(vals, axis=0))[(ins[1:] & ins[:-1])]
        gx_ = np.abs(np.diff(vals, axis=1))[(ins[:, 1:] & ins[:, :-1])]
        m = max(gz_.max() if gz_.size else 0.0, gx_.max() if gx_.size else 0.0)
        worst_pad = max(worst_pad, m)
        if m > math.tan(math.radians(2.0)):
            fail("pad at %.1f,%.1f slope %.3f" % (it["x"], it["z"], m))
    print("  pads: %d, max slope %.4f" % (len(meta["lots"]), worst_pad), flush=True)
    for rs in meta["resorts"]:
        if rs["pool"] is None or not 12 <= rs["bungalows"] <= 20:
            fail("resort %s: %d bungalows, pool %s" % (rs["name"], rs["bungalows"], rs["pool"] is not None))
    for k in range(len(HAMLETS)):
        n_h = sum(1 for it in meta["lots"] if it["zone"] == "hamlet" and it.get("hamlet") == k)
        if not 8 <= n_h <= 15:
            fail("hamlet %d has %d houses" % (k, n_h))
    # scatter: never on a road bed, a pad or water (lotus, reeds, beach rocks may be wet)
    wet_ok = np.isin(recs[:, 0], [42, 44, 32])
    x, z = recs[:, 1].astype(np.float64), recs[:, 3].astype(np.float64)
    fx = np.clip(np.floor(x - X0).astype(np.int64), 0, NW - 2)
    fz = np.clip(np.floor(z - Z0).astype(np.int64), 0, NW - 2)
    on_road = np.zeros(len(x), bool)
    on_pad = np.zeros(len(x), bool)
    for dj, di in ((0, 0), (0, 1), (1, 0), (1, 1)):
        on_road |= W.road_bed[fz + dj, fx + di]
        on_pad |= W.pads[fz + dj, fx + di]
    in_water = tri_height(grid, x, z) < SEA
    bad = on_road | on_pad | (in_water & ~wet_ok)
    if bad.any():
        k = np.nonzero(bad)[0]
        fail("%d scatter records on road/pad/water, e.g. %s" % (len(k), [(int(recs[i, 0]), round(float(x[i]), 1), round(float(z[i]), 1)) for i in k[:6]]))
    print("  scatter: %d records, %d on road/pad/water" % (len(recs), int(bad.sum())), flush=True)
    # pass walks: r = 140 -> the ring road, no step over 0.5 m
    for p in meta["passes"]:
        P = resample(np.array(p["pts"]), 0.5)
        y = ground(P[:, 0], P[:, 1])
        st = np.abs(np.diff(y))
        k = int(np.argmax(st))
        r0 = math.hypot(P[0, 0] - CENTRE[0], P[0, 1] - CENTRE[1])
        end_d = float(np.min(np.hypot(*(W.ring.pts - P[-1]).T)))
        print("  pass %-9s: %.0f m from r=%.0f to %.1f m off the ring road, max step %.3f m at %.1f,%.1f"
              % (p["name"], len(P) * 0.5, r0, end_d, st[k], P[k, 0], P[k, 1]), flush=True)
        if st[k] > 0.5:
            fail("pass %s step %.2f m at %.1f,%.1f" % (p["name"], st[k], P[k, 0], P[k, 1]))
        if end_d > 2.0 or abs(r0 - 140.0) > 1.0:
            fail("pass %s does not run r=140 -> ring road" % p["name"])
    return not fails


def save_preview(W, h, mask, path):
    from PIL import Image
    os.makedirs(os.path.dirname(path), exist_ok=True)
    s = 2
    hh = h[::s, ::s].astype(np.float32)
    m = mask[::s, ::s].astype(np.float32) / 255.0
    gz, gx = np.gradient(hh, float(s))
    nx_, nz_ = -gx, -gz
    ln = np.sqrt(nx_ ** 2 + nz_ ** 2 + 1.0)
    L = np.array([-0.55, 0.62, -0.55])
    L /= np.linalg.norm(L)
    shade = np.clip((nx_ * L[0] + 1.0 * L[1] + nz_ * L[2]) / ln, 0, 1) ** 1.1 * 1.25
    pal = np.array([[0.36, 0.52, 0.24], [0.52, 0.42, 0.30], [0.55, 0.53, 0.50], [0.86, 0.80, 0.62],
                    [0.0, 0.0, 0.0], [0.33, 0.30, 0.22], [0.22, 0.22, 0.23], [0.62, 0.50, 0.36]])
    col = np.zeros(hh.shape + (3,), np.float32)
    for c in (0, 1, 2, 3, 5, 6, 7):
        col += m[..., c:c + 1] * pal[c]
    col *= (1.0 - 0.3 * m[..., 4:5])
    img = col * shade[..., None]
    core = np.zeros(hh.shape, bool)
    core[CJ // s:(CJ + CN) // s + 1, CI // s:(CI + CN) // s + 1] = True
    hh = np.where(core, np.maximum(hh, 0.0), hh)
    water = hh < 0
    depth = np.clip(-hh / 15.0, 0, 1)[..., None]
    wcol = np.array([0.35, 0.66, 0.68]) * (1 - depth) + np.array([0.06, 0.25, 0.36]) * depth
    img = np.where(water[..., None], wcol * (0.75 + 0.25 * shade[..., None]), img)
    im = Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8))
    from PIL import ImageDraw
    d = ImageDraw.Draw(im)
    for it in W.lots.items:
        c, sn = math.cos(it["yaw"]), math.sin(it["yaw"])
        pts = []
        for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            uu, vv = u * it["w"] / 2, v * it["d"] / 2
            pts.append(((it["x"] + uu * c + vv * sn - X0) / s, (it["z"] - uu * sn + vv * c - Z0) / s))
        d.polygon(pts, fill=(150, 60, 50) if it["zone"] == "city" else (170, 110, 60))
    im.save(path)
    # 1 m crops for close inspection
    base, ext = os.path.splitext(path)
    for name, (cx, cz) in {"meadow": (700.0, 700.0), "coast": (1150.0, 650.0), "paddy": (-1150.0, 300.0),
                           "town": (-20.0, -850.0), "terraces": (-1750.0, -1650.0), "rim": (-500.0, -1800.0)}.items():
        i0 = int(np.clip(cx - 256 - X0, 0, NW - 512))
        j0 = int(np.clip(cz - 256 - Z0, 0, NW - 512))
        hh = h[j0:j0 + 512, i0:i0 + 512]
        m = mask[j0:j0 + 512, i0:i0 + 512].astype(np.float32) / 255.0
        gz, gx = np.gradient(hh)
        ln = np.sqrt(gx ** 2 + gz ** 2 + 1.0)
        shade = np.clip((-gx * L[0] + L[1] - gz * L[2]) / ln, 0, 1) ** 1.1 * 1.25
        col = np.zeros(hh.shape + (3,), np.float32)
        for c in (0, 1, 2, 3, 5, 6, 7):
            col += m[..., c:c + 1] * pal[c]
        img = col * shade[..., None]
        depth = np.clip(-hh / 15.0, 0, 1)[..., None]
        wcol = np.array([0.35, 0.66, 0.68]) * (1 - depth) + np.array([0.06, 0.25, 0.36]) * depth
        img = np.where((hh < 0)[..., None], wcol, img)
        Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8)).save("%s_%s%s" % (base, name, ext))
    log("preview written: %s (+ 1 m crops)" % path)

