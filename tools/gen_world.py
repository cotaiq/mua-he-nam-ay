"""Bakes the 4 x 4 km outer world around the mountain core.

    python tools/gen_world.py [--preview PATH] [--drops N]

Reads the core heightfield (assets/mountains/height.bin + meta.json, written
by tools/gen_mountains.py, which also cuts the three mountain passes) and
builds a 4097 x 4097 1 m grid around it:

  paddies in the west (level plots, bunds, canals, lotus ponds, terraces in
  the NW corner, hamlets ringed by bamboo), the town in the north (lot pads,
  street grid, a river W -> E with two bridges), rolling eroded meadow
  everywhere else, and an L-shaped coast in the south and east (beaches,
  one bay, two headlands with cliffs, the sea floor down to -15 m), with
  hills along the west and north rims.

Stages: region skeleton -> roads (grade-limited profiles, crowned beds,
ditches, cut/fill batters) -> lot pads -> hydraulic droplet erosion (flow
map) -> thermal erosion -> micro relief -> masks + shore distance ->
Poisson-disk scatter -> cells / overview / meta -> self-check.

Writes assets/world/ (formats: .superpowers/sdd/2026-09-27-
outer-world/task-1-brief.md, "Shared data formats"):
  cells/c_<cx>_<cz>.bin   16 x 16 cells of 257 x 257 samples (shared edges)
  overview.bin            257 x 257 heights at 16 m + 4 mask channels
  meta.json               grid, roads, passes, lots, river, resorts, ...
"""

# the bake code lives in the gen_world/ package next to this file (one
# module per original section banner); run as `python tools/gen_world.py`,
# whose directory lands on sys.path so `gen_world` resolves to the package
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from gen_world.const import *  # np/math/os/sys/ndimage + every constant + log()
from gen_world.noise import fbm, noise1, ridged, smoothstep
from gen_world.grids import coarse_grid, full_xz, upsample
from gen_world.lines import polyline_field
from gen_world.coast import World, build_coast, core_distance, load_core, river_polyline
from gen_world.roads import HAMLETS, carve_roads, plan_roads, profile_roads
from gen_world.lots import flatten_pads, plan_lots, rect_cells
from gen_world.erosion import gully_filter, hydraulic, thermal
from gen_world.scatter import grid_at, scatter_all
from gen_world.writer import write_all


# ----------------------------------------------------------------- main

def main():
    args = sys.argv[1:]
    preview = PREVIEW
    n_drops = 200_000
    if "--preview" in args:
        preview = args[args.index("--preview") + 1]
    if "--drops" in args:
        n_drops = int(args[args.index("--drops") + 1])
    rng = np.random.RandomState(20260927)
    W = World()
    hc, core_meta = load_core()
    log("core loaded: %d passes" % len(core_meta["passes"]))

    # ============================================== 1. region skeleton
    W.core_win = np.zeros((NW, NW), bool)
    W.core_win[CJ:CJ + CN, CI:CI + CN] = True
    d_core = core_distance()
    build_coast(W)
    W.river = river_polyline()
    rj0, ri0, jz, ix, d, s = polyline_field(W.river, 320.0)
    W.river_d = np.full((NW, NW), 1e4, np.float32)
    W.river_d[jz + rj0, ix + ri0] = d
    W.river_s = np.zeros((NW, NW), np.float32)
    W.river_s[jz + rj0, ix + ri0] = s
    river_len = float(np.hypot(*np.diff(W.river, axis=0).T).sum())
    log("river %.0f m" % river_len)

    # low-frequency fields on a 4 m grid, upsampled (cubic)
    ST = 4
    XC, ZC = coarse_grid(ST)
    wx = fbm(11, XC / 700.0, ZC / 700.0, 3) * 140.0
    wz = fbm(23, XC / 700.0 + 7.1, ZC / 700.0 - 3.3, 3) * 140.0
    qx, qz = XC + wx, ZC + wz
    # regions (noise-warped distance fields, blended over ~100 m)
    edge_warp = fbm(31, XC / 420.0, ZC / 420.0, 4) * 150.0
    city_box = (smoothstep(-500.0 + 50, -500.0 - 50, ZC + edge_warp) * smoothstep(-1400.0 - 60, -1400.0 + 60, ZC - edge_warp)
                * smoothstep(700.0 + 60, 700.0 - 60, np.abs(XC + 20.0) + edge_warp))
    paddy_x = np.where(ZC < -500.0 + edge_warp, -700.0, -450.0)
    paddy_x = ndimage.gaussian_filter(paddy_x.astype(np.float32), 60.0 / ST)
    paddy = smoothstep(paddy_x + 55.0, paddy_x - 55.0, XC + edge_warp) * (1.0 - city_box)
    wc_c, wp_c = city_box.astype(np.float32), paddy.astype(np.float32)
    # meadow relief: ridged + domain-warped fBm, 5..25 m
    amp = 7.0 + 18.0 * smoothstep(-0.4, 0.35, fbm(41, XC / 1300.0, ZC / 1300.0, 2))
    # broad hills with sharp ridged crests, then 100-200 m spurs and hollows
    # (the gully filter and the droplets cut the drainage into them)
    shape = (0.60 * ridged(43, qx / 520.0, qz / 520.0, 3) / 0.75
             + 0.30 * (fbm(47, qx / 300.0, qz / 300.0, 3) * 0.5 + 0.5))
    rx_, rz_ = qx + fbm(45, XC / 150.0, ZC / 150.0, 2) * 30.0, qz + fbm(46, XC / 150.0, ZC / 150.0, 2) * 30.0
    shape = shape + 0.20 * (ridged(49, rx_ / 190.0, rz_ / 190.0, 2) / 0.75 - 0.35)
    shape = np.clip(shape, 0.0, None) ** 1.25
    del rx_, rz_
    m_base = 3.5 + 2.5 * fbm(51, XC / 900.0, ZC / 900.0, 2)
    # paddy elevation: 0.5..2 m, rising to ~25 m terraces in the NW corner
    e_pad = 1.2 + 0.6 * fbm(61, XC / 700.0, ZC / 700.0, 3)
    nw = np.hypot((XC - X0) * 0.9, (ZC - Z0) * 1.1)
    terr_rise = 24.0 * smoothstep(1150.0, 260.0, nw + fbm(63, XC / 260.0, ZC / 260.0, 3) * 160.0) ** 1.4
    terr_rise *= (0.8 + 0.2 * (fbm(65, XC / 180.0, ZC / 180.0, 2) * 0.5 + 0.5))
    e_pad = e_pad + terr_rise
    e_city = 4.5 + 2.0 * fbm(71, XC / 600.0, ZC / 600.0, 2)
    # rim hills along the west and north edges (last ~150 m)
    rim_n = smoothstep(Z0 + 190.0, Z0 + 10.0, ZC + fbm(81, XC / 300.0, ZC / 300.0, 2) * 40.0) * smoothstep(1150.0, 850.0, XC)
    rim_w = smoothstep(X0 + 190.0, X0 + 10.0, XC + fbm(83, XC / 300.0, ZC / 300.0, 2) * 40.0) * smoothstep(1150.0, 850.0, ZC)
    rim = np.maximum(rim_n, rim_w) ** 1.5
    rim_h = rim * (60.0 + 30.0 * (fbm(85, XC / 400.0, ZC / 400.0, 2) * 0.5 + 0.5)) * (0.7 + 0.3 * ridged(87, qx / 260.0, qz / 260.0, 3) / 0.8)
    fields = {}
    for name, arr in (("amp", amp), ("shape", shape), ("m_base", m_base), ("e_pad", e_pad), ("e_city", e_city),
                      ("rim_h", rim_h), ("wc", wc_c), ("wp", wp_c), ("rim", rim)):
        fields[name] = upsample(arr, ST)
    del XC, ZC, wx, wz, qx, qz, amp, shape, m_base, e_pad, e_city, rim_h, rim, city_box, paddy, edge_warp
    log("low-frequency fields ready")
    wc = np.clip(fields.pop("wc"), 0.0, 1.0)
    wp = np.clip(fields.pop("wp"), 0.0, 1.0)
    W.wc, W.wp = wc, wp
    W.city_w_at = lambda x, z: float(grid_at(W.wc, x, z)) if np.isscalar(x) else grid_at(W.wc, x, z)
    W.paddy_w_at = lambda x, z: grid_at(W.wp, x, z)

    # damping near the core (foothills) and along the river valley
    core_damp = 0.4 + 0.6 * smoothstep(40.0, 260.0, d_core)   # foothills continue to the core
    river_damp = smoothstep(28.0, 240.0, W.river_d)
    relief = fields.pop("amp") * np.clip(fields.pop("shape"), 0.0, 1.2)
    H_meadow = fields.pop("m_base") * smoothstep(0.0, 120.0, d_core) + relief * core_damp * river_damp
    H_meadow = np.maximum(H_meadow, 1.2 + 1.0 * (1.0 - river_damp))
    del relief

    # paddy plots: rotated, warped grid; level plots, bunds, canals
    X, Z = full_xz()
    th = math.radians(8.0)
    wu = fbm(91, X / 400.0, Z / 400.0, 2) * 14.0
    wv = fbm(93, X / 400.0 + 3.1, Z / 400.0, 2) * 14.0
    U = (X * math.cos(th) + Z * math.sin(th)) + wu
    V = (-X * math.sin(th) + Z * math.cos(th)) + wv
    del wu, wv
    PU, PV = 46.0, 28.0
    pj = np.floor(V / PV)
    stagger = (np.sin(pj * 12.9898) * 43758.5453) % 1.0 * PU
    pi_ = np.floor((U + stagger) / PU)
    fu = (U + stagger) - pi_ * PU
    fv = V - pj * PV
    edge = np.minimum(np.minimum(fu, PU - fu), np.minimum(fv, PV - fv)).astype(np.float32)
    main_u = (np.mod(pi_, 4) == 0) & (fu < 1.2)
    main_v = (np.mod(pj, 3) == 0) & (fv < 1.2)
    # the level of each plot: the elevation at its centre, quantised
    cu = pi_ * PU + PU * 0.5 - stagger
    cv = pj * PV + PV * 0.5
    ccx = cu * math.cos(th) - cv * math.sin(th)
    ccz = cu * math.sin(th) + cv * math.cos(th)
    e_pad = fields.pop("e_pad")
    e_at_c = grid_at(e_pad, ccx, ccz)
    del ccx, ccz, cu, cv
    terr_zone = smoothstep(2.4, 4.0, e_pad)
    # terraces: contour-following 0.6 m steps where it climbs; level plots below
    step_q = 0.6
    terr = np.floor(e_pad / step_q) * step_q
    flat_lvl = np.round(e_at_c / 0.15) * 0.15
    H_paddy = np.where(terr_zone > 0.5, terr, flat_lvl).astype(np.float32)
    # a bund along each terrace edge / plot edge
    t_edge = np.abs(e_pad / step_q - np.round(e_pad / step_q))
    gz_e, gx_e = np.gradient(e_pad)
    t_edge_m = t_edge * step_q / np.maximum(np.hypot(gx_e, gz_e), 1e-3)   # metres to the riser
    del gz_e, gx_e, t_edge
    bund = smoothstep(0.9, 0.3, edge) * 0.28 + (main_u | main_v) * smoothstep(1.3, 0.5, edge) * 0.14
    bund = np.maximum(bund, smoothstep(0.9, 0.3, t_edge_m) * 0.25 * (terr_zone > 0.5))
    W.bund = (bund > 0.1) & (wp > 0.5)
    H_paddy = H_paddy + bund
    # canals along some main bund lines (lowland only), bed below sea level
    canal = (np.mod(pj, 6) == 3) & (fv < 3.2) & (e_pad < 2.3)
    canal_d = np.where(canal, np.abs(fv - 1.6), 9.0)
    H_paddy = np.where(canal, np.minimum(H_paddy, -0.7 + canal_d * 0.35), H_paddy)
    W.paddy_dir = th
    W.plot_edge = edge
    W.main_bund = (main_u | main_v)
    del fu, fv, pi_, pj, stagger, main_u, main_v, bund, t_edge_m, canal_d, e_at_c
    W.terr_zone = terr_zone
    # lotus ponds
    ponds = []
    prng = np.random.RandomState(77)
    while len(ponds) < 9:
        x = prng.uniform(-1900, -560)
        z = prng.uniform(-420, 1150)
        i, j = int(x - X0), int(z - Z0)
        if wp[j, i] < 0.9 or e_pad[j, i] > 2.3 or W.sd[j, i] < 250:
            continue
        if any(math.hypot(x - hx, z - hz) < hr + 60 for hx, hz, hr in HAMLETS):
            continue
        if any(math.hypot(x - px, z - pz) < 250 for px, pz, _ in ponds):
            continue
        ponds.append((x, z, prng.uniform(22, 42)))
    # two ponds by hamlets (they get lotus)
    for (hx, hz, hr), (ox, oz) in zip(HAMLETS[:2], ((0.0, -1.0), (-1.0, 0.0))):   # away from their roads
        ponds.append((hx + ox * (hr + 45.0), hz + oz * (hr + 45.0), 24.0))
    pond_mask = np.zeros((NW, NW), bool)
    for px, pz, pr in ponds:
        JJ, II, dist = rect_cells(px, pz, 0.0, 0.0, 0.0, pr + 12)
        ang = np.arctan2(Z0 + JJ - pz, X0 + II - px)
        rr = pr * (1.0 + 0.18 * np.sin(ang * 3 + px) + 0.1 * np.sin(ang * 5 + pz))
        dd = dist - rr
        bed = -1.1 + 1.1 * smoothstep(-8.0, 0.0, dd) + 0.4 * smoothstep(0.0, 4.0, dd)
        H_paddy[JJ, II] = np.where(dd < 4.0, np.minimum(H_paddy[JJ, II], bed), H_paddy[JJ, II])
        pond_mask[JJ, II] |= dd < -1.0
    W.ponds = ponds
    W.pond = pond_mask
    # hamlet mounds (villages sit on raised ground)
    for hx, hz, hr in HAMLETS:
        dist = np.hypot(X - hx, Z - hz)
        sel = dist < hr + 40
        mound = 1.9 + 0.3 * fbm(97, X[sel] / 40.0, Z[sel] / 40.0, 2)
        H_paddy[sel] = np.maximum(H_paddy[sel], mound + (H_paddy[sel] - mound) * smoothstep(hr + 8, hr + 38, dist[sel]))
    del e_pad
    log("paddies: %d ponds, plots %.0f x %.0f m, rotated %.0f deg" % (len(ponds), PU, PV, math.degrees(th)))

    H_city = fields.pop("e_city")
    # blend land regions
    wm = np.clip(1.0 - wp - wc, 0.0, 1.0)
    W.wm = wm
    H_land = wp * H_paddy + wc * H_city + wm * H_meadow
    del H_paddy, H_city, H_meadow
    rd = W.river_d
    H_land = np.where(rd < 90.0, np.maximum(H_land, 1.4 * smoothstep(90.0, 40.0, rd)), H_land)   # banks

    # coast: beach, dunes, cliffs, sea floor
    sd = W.sd
    bw, bsl = W.beach_w, W.beach_slope
    top = bw * bsl
    dunes = (0.9 * smoothstep(0.35, 0.9, fbm(101, X / 26.0, Z / 26.0, 3) * 0.5 + 0.5)) * smoothstep(bw - 30, bw - 8, sd) * smoothstep(bw + 25, bw + 5, sd)
    beach = np.minimum(sd, bw) * bsl + dunes
    ramp = smoothstep(bw, bw + 320.0, sd)
    H_coastal = beach + (H_land - top) * ramp
    # cliffs: plateau 8..20 m, near-vertical face, rugged
    ct = 14.0 + 6.0 * noise1(107, W.along / 420.0) + 1.5 * fbm(108, X / 60.0, Z / 60.0, 2)
    face = smoothstep(0.0, 6.0 + 2.0 * fbm(109, X / 9.0, Z / 9.0, 2), sd)
    H_cliffland = np.maximum(H_land, ct * smoothstep(380.0, 90.0, sd)) * face ** 0.55
    H_cliffland += fbm(111, X / 5.0, Z / 5.0, 3) * 1.4 * smoothstep(0.0, 3.0, sd) * smoothstep(12.0, 4.0, sd)
    cw = W.cliff_w
    H_land2 = H_coastal * (1.0 - cw) + H_cliffland * cw
    del H_coastal, H_cliffland, beach, dunes, ramp
    # sea floor to -15 m within 400 m; rocky shelf at the cliffs
    dsea = np.maximum(-sd, 0.0)
    floor_sand = -15.0 * np.clip(dsea / 400.0, 0.0, 1.0) ** 1.25 - dsea * bsl * smoothstep(60.0, 0.0, dsea) * 0.6
    floor_rock = -2.0 - 13.0 * np.clip(dsea / 300.0, 0.0, 1.0) ** 0.9 + fbm(113, X / 12.0, Z / 12.0, 3) * 1.6
    sea = floor_sand * (1.0 - cw) + floor_rock * cw + 0.25 * fbm(115, X / 40.0, Z / 40.0, 2)
    H = np.where(sd > 0, H_land2, np.minimum(sea, -0.05)).astype(np.float32)
    del H_land2, sea, floor_sand, floor_rock, dsea
    # the river channel (30 m at the waterline, 3 m deep) with banks; it
    # tapers out at its western source and runs out through the beach
    taper = smoothstep(0.0, 180.0, W.river_s)
    half = 6.0 + 9.0 * taper
    depth = 1.0 + 1.6 * taper
    bed = -depth + (depth + 1.5) * smoothstep(half - 3.0, half + 9.0, rd)
    H = np.where(rd < half + 9.0, np.minimum(H, bed), H).astype(np.float32)
    W.river_half = half
    del bed, taper, depth
    # rim hills
    H += fields.pop("rim_h") * (sd > 300)
    del H_land
    log("height skeleton ready: %.1f .. %.1f m" % (float(H.min()), float(H.max())))
    # designed water (never filled by later steps)
    W.water_design = (H < 0.0) | (W.river_d < W.river_half + 2.0)

    # blend into the core: extend its edge rows, 40 m
    cjj = np.clip(np.arange(NW) - CJ, 0, CN - 1)
    cii = np.clip(np.arange(NW) - CI, 0, CN - 1)
    edge_ext = hc[cjj[:, None], cii[None, :]]
    t = smoothstep(0.0, 40.0, d_core)
    H = edge_ext + (H - edge_ext) * t
    del edge_ext, t
    H[W.core_win] = hc.ravel()
    h = H
    W.d_core = d_core

    # ============================================== 2. roads + pads
    plan_roads(W, core_meta)
    profile_roads(W, h)
    carve_roads(W, h)
    plan_lots(W, rng)
    flatten_pads(W, h)
    frozen = W.core_win | W.road_form | W.pads | (d_core < 1.0)

    # ============================================== 3. erosion
    # hydraulic droplets on a 2 m grid over the meadow, rims and coast land
    mob = (np.clip(wm + fields["rim"], 0.0, 1.0) * (sd > 6.0) * smoothstep(20.0, 90.0, d_core)
           * ~ndimage.binary_dilation(frozen, iterations=3) * ~W.water_design).astype(np.float32)
    # slope-aligned gully filter: multi-octave stripes running downhill,
    # each octave steered by the slopes so far (dendritic-looking rills,
    # spurs and sharp crests on every hillside)
    gmob = (np.clip(wm + fields["rim"], 0.0, 1.0) * (sd > 6.0) * smoothstep(3.0, 30.0, d_core)
            * ~ndimage.binary_dilation(frozen, iterations=3) * ~W.water_design).astype(np.float32)
    gully_filter(h, X, Z, gmob, [(128, 0.045), (64, 0.045), (32, 0.04), (16, 0.032), (8, 0.022)])
    del gmob
    E = 2
    if os.environ.get("WORLD_DUMP"):
        np.save(os.path.join(os.environ["WORLD_DUMP"], "pre_erosion_h.npy"), h)
        np.save(os.path.join(os.environ["WORLD_DUMP"], "pre_erosion_mob.npy"), mob)
    h2 = h[::E, ::E].copy()
    m2 = mob[::E, ::E].copy()
    h2_before = h2.copy()
    flow2 = hydraulic(h2, m2, n_drops, 4096, rng)
    d2 = h2 - h2_before
    d2 = np.clip(np.minimum(d2, 0.0) + 0.5 * np.maximum(d2, 0.0), -2.5, 1.5)   # cuts, some fill
    delta = upsample(d2, E, k=1)
    delta *= mob
    h += delta
    W.erosion = delta
    W.flow = upsample(np.log1p(flow2), E, k=1)
    del h2, m2, h2_before, flow2
    log("hydraulic erosion: cut %.2f m max, fill %.2f m max" % (float(-delta.min()), float(delta.max())))
    del delta
    # thermal on non-cliff mobile ground
    tmob = (mob > 0.05) & (W.cliff_w < 0.3)
    tmob = tmob.astype(np.float32)
    thermal(h, tmob, TALUS, 40)
    del tmob
    # micro relief (1-3 m: below that the 1 m grid cannot hold it)
    micro_m = (fbm(121, X / 2.6, Z / 2.6, 2) * 0.15 + fbm(123, X / 7.0, Z / 7.0, 2) * 0.12) * wm * (sd > 10)
    furrow = np.sin((U - 0.0) * (2 * np.pi / 3.0)).astype(np.float32) * 0.05 * wp * (W.plot_edge > 1.0) * (W.terr_zone < 0.5)
    ripple_dir = X * 0.8 + Z * 0.6 + fbm(125, X / 30.0, Z / 30.0, 2) * 6.0
    ripples = np.sin(ripple_dir * (2 * np.pi / 3.5)).astype(np.float32) * 0.03 * smoothstep(bw + 10, bw - 10, sd) * (sd > 1.0) * (1 - cw)
    rim_rough = fbm(127, X / 4.0, Z / 4.0, 2) * 0.25 * fields["rim"]
    add = (micro_m + furrow + ripples + rim_rough) * ~frozen * ~W.water_design
    h += add.astype(np.float32)
    del micro_m, furrow, ripple_dir, ripples, rim_rough, add, U, V
    # no accidental puddles inland
    inland = ~W.water_design & ~W.core_win & (sd > 12.0)
    h[inland & (h < 0.12)] = 0.12
    del inland
    # the core must be untouched
    dcore = float(np.abs(h[W.core_win] - hc.ravel()).max())
    h[W.core_win] = hc.ravel()
    log("erosion + micro relief done (core drift before re-paste: %.4f m)" % dcore)

    # ============================================== 4. masks + shore
    gz, gx = np.gradient(h)
    slope = np.hypot(gx, gz)
    del gz, gx
    water = (h < SEA) & ~W.core_win
    shore = ndimage.distance_transform_edt(~water).astype(np.float32)
    shore_u8 = np.clip(np.round(shore), 0, 255).astype(np.uint8)
    shore_u8[water] = 0
    ero = W.erosion
    rock = np.clip(smoothstep(0.62, 0.80, slope) + smoothstep(0.6, 1.6, -ero) * 0.8 + cw * smoothstep(0.5, 1.0, slope)
                   + smoothstep(0.35, 0.7, slope) * fields["rim"] * 0.5, 0.0, 1.0)
    rock *= ~W.road_form
    beachy = smoothstep(bw + 45.0, bw + 5.0, sd) * (1.0 - cw) * smoothstep(3.2, 2.2, h)
    sand = np.clip(np.maximum(beachy, (sd <= 0) * (1.0 - cw)), 0.0, 1.0)
    sand = np.where(W.river_d < W.river_half + 3.0, 0.5, sand)          # river bed: silt
    wet = np.clip(np.maximum(smoothstep(8.0, 0.0, shore) * (~W.core_win), smoothstep(2.0, 4.5, W.flow) * 0.8), 0.0, 1.0)
    plot_var = 0.55 + 0.45 * smoothstep(-0.3, 0.3, fbm(135, X / 70.0, Z / 70.0, 2))
    mud = (wp * (W.plot_edge > 0.8) * ~W.bund * plot_var).astype(np.float32)
    del plot_var
    for hx, hz, hr in HAMLETS:
        dist = np.hypot(X - hx, Z - hz)
        mud *= smoothstep(hr + 10.0, hr + 25.0, dist)
    mud *= (h > 0.0)
    patches = smoothstep(0.3, 0.6, fbm(131, X / 25.0, Z / 25.0, 3))
    dirt = np.clip(smoothstep(0.42, 0.62, slope) * 0.7 + smoothstep(0.15, 0.6, ero) * 0.7 + patches * 0.25 * wm
                   + W.bund * 0.85 + W.pads * 0.9 + wc * 0.35 + smoothstep(0.5, 1.2, -ero) * 0.3, 0.0, 1.0)
    for hx, hz, hr in HAMLETS:
        dist = np.hypot(X - hx, Z - hz)
        dirt = np.maximum(dirt, smoothstep(hr + 5.0, hr - 10.0, dist) * 0.6)
    edge_soft = smoothstep(0.6, -0.4, W.road_s + fbm(133, X / 3.0, Z / 3.0, 2) * 0.3)
    asphalt = (W.road_kind == 1) * edge_soft * smoothstep(0.3, -0.7, W.road_d - ASPHALT_W * 0.5)
    droad = ((W.road_kind == 2) | (W.road_kind == 3)) * edge_soft
    shoulder = (W.road_kind == 1) * edge_soft * (1.0 - asphalt)
    dirt = np.maximum(dirt, shoulder)
    for it in W.lots.items:
        if it["kind"] in ("market", "station", "pool"):
            JJ, II, dist = rect_cells(it["x"], it["z"], it["w"], it["d"], it["yaw"], 0.0)
            ins = dist <= 0
            asphalt[JJ[ins], II[ins]] = 1.0
    road = np.clip(asphalt + droad, 0.0, 1.0)
    rest = 1.0 - road
    rock_ = rock * rest
    sand_ = sand * rest * (1.0 - rock_)
    mud_ = mud * rest * (1.0 - rock_ - sand_).clip(0, 1)
    dirt_ = dirt * (rest - rock_ - sand_ - mud_).clip(0, 1)
    grass_ = (rest - rock_ - sand_ - mud_ - dirt_).clip(0, 1)
    mask = np.zeros((NW, NW, 8), np.uint8)
    for c, a in enumerate([grass_, dirt_, rock_, sand_, wet, mud_, asphalt, droad]):
        mask[..., c] = np.clip(np.round(a * 255.0), 0, 255).astype(np.uint8)
    del grass_, dirt_, rock_, sand_, mud_, rest, patches
    # exact partition of unity on the surface channels (0-3, 5-7)
    tot = mask[..., [0, 1, 2, 3, 5, 6, 7]].astype(np.int16).sum(-1)
    mask[..., 0] = np.clip(mask[..., 0].astype(np.int16) + (255 - tot), 0, 255).astype(np.uint8)
    del tot
    W.rock_f, W.sand_f, W.dirt_f = rock, sand, dirt
    W.slope, W.shore = slope, shore
    W.mud = mud
    del edge_soft, shoulder
    log("masks + shore ready")

    # ============================================== 5. scatter
    recs = scatter_all(W, h, rng, X, Z, fields["rim"])
    del X, Z

    # ============================================== 6. write + self-check
    write_all(W, h, mask, shore_u8, recs, core_meta, hc, preview)


if __name__ == "__main__":
    main()
