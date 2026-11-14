"""The World record, the core-heightfield load and the coast/river shape
(were the "world", "coast" and "river" sections).
"""
from .const import *
from .grids import XS, ZS, upsample
from .lines import resample
from .noise import noise1, smoothstep


# ----------------------------------------------------------------- world

class World:
    pass


def load_core():
    meta = json.load(open(os.path.join(CORE_DIR, "meta.json"), encoding="utf-8"))
    hc = np.fromfile(os.path.join(CORE_DIR, "height.bin"), np.float32).reshape(CN, CN)
    assert int(meta["n"]) == CN and float(meta["x0"]) == CX0 and float(meta["z0"]) == CZ0
    if "passes" not in meta:
        raise SystemExit("assets/mountains/meta.json has no passes: rerun tools/gen_mountains.py")
    return hc, meta


def core_distance():
    """Euclidean distance to the core square (0 inside) and the clamped
    border index of every cell (for extending the core's edge rows)."""
    dx = np.maximum(np.maximum(CX0 - XS, XS - (CX0 + CN - 1)), 0.0)
    dz = np.maximum(np.maximum(CZ0 - ZS, ZS - (CZ0 + CN - 1)), 0.0)
    return np.hypot(dx[None, :], dz[:, None]).astype(np.float32)


# ------------------------------------------------ coast

EAST_SHORE, SOUTH_SHORE = 1300.0, 1300.0
BAY = (-350.0, 230.0, 170.0)            # east coast: z centre, depth, width
HEAD_E = (650.0, 150.0, 170.0)          # east headland: z centre, reach, width
HEAD_S = (-100.0, 140.0, 160.0)         # south headland: x centre, reach, width
CLIFF_E = (450.0, 850.0)                # east cliff stretch (z), 400 m
CLIFF_S = (-280.0, 70.0)                # south cliff stretch (x), 350 m


def shore_e(z):
    z = np.asarray(z, np.float32)
    return (EAST_SHORE + 80.0 * noise1(301, z / 420.0) + 18.0 * noise1(303, z / 90.0)
            - BAY[1] * np.exp(-((z - BAY[0]) / BAY[2]) ** 2)
            + HEAD_E[1] * np.exp(-((z - HEAD_E[0]) / HEAD_E[2]) ** 2))


def shore_s(x):
    x = np.asarray(x, np.float32)
    return (SOUTH_SHORE + 80.0 * noise1(311, x / 420.0) + 18.0 * noise1(313, x / 90.0)
            + HEAD_S[1] * np.exp(-((x - HEAD_S[0]) / HEAD_S[2]) ** 2))


def build_coast(W):
    se = shore_e(ZS)[:, None]            # per row
    ss = shore_s(XS)[None, :]            # per column
    a = se - XS[None, :]
    b = ss - ZS[:, None]
    k = 160.0
    hh = np.maximum(k - np.abs(a - b), 0.0) / k
    smin = np.minimum(a, b) - hh * hh * k * 0.25
    land = smin > 0.0
    del hh
    d_in = ndimage.distance_transform_edt(land).astype(np.float32)
    d_out = ndimage.distance_transform_edt(~land).astype(np.float32)
    W.sd = np.where(land, d_in - 0.5, 0.5 - d_out).astype(np.float32)   # + land, - sea
    del d_in, d_out
    W.east_side = (a < b)                # which coast is nearer
    along = np.where(W.east_side, ZS[:, None], XS[None, :]).astype(np.float32)
    del a, b, smin
    # every coast parameter is read at the nearest point of the shoreline
    # (then softened), so nothing is smeared straight inland or out to sea
    bnd = land & ndimage.binary_dilation(~land)
    idx = ndimage.distance_transform_edt(~bnd, return_distances=False, return_indices=True)
    along_s = along[idx[0], idx[1]]
    east_s = W.east_side[idx[0], idx[1]]
    del idx, bnd, along
    W.along = along_s
    soft = lambda a: upsample(ndimage.gaussian_filter(np.asarray(a, np.float32)[::8, ::8], 2.5), 8, k=1)
    # cliff stretches (0..1), ramps of 70 m
    cz = smoothstep(CLIFF_E[0] - 70, CLIFF_E[0], along_s) * smoothstep(CLIFF_E[1] + 70, CLIFF_E[1], along_s)
    cx = smoothstep(CLIFF_S[0] - 70, CLIFF_S[0], along_s) * smoothstep(CLIFF_S[1] + 70, CLIFF_S[1], along_s)
    W.cliff_w = (np.clip(soft(np.where(east_s, cz, cx)), 0.0, 1.0) * smoothstep(420.0, 380.0, np.abs(W.sd))).astype(np.float32)
    del cz, cx, east_s
    W.beach_w = soft(65.0 + 25.0 * noise1(321, along_s / 300.0))                            # 40..90 m
    W.beach_slope = soft(np.tan(np.radians(2.0 + 1.0 * noise1(323, along_s / 500.0))))     # 1..3 deg
    log("coast: land %.1f%%, cliffs %.0f cells" % (100.0 * land.mean(), float((W.cliff_w > 0.5).sum())))


# ------------------------------------------------ river

def river_polyline():
    xs = np.arange(-1320.0, 1720.0, 10.0)
    city = smoothstep(-900.0, -600.0, xs) * smoothstep(900.0, 600.0, xs)
    zr = -800.0 + (1.0 - 0.45 * city) * (38.0 * noise1(331, xs / 380.0) + 16.0 * noise1(333, xs / 110.0))
    pts = np.column_stack([xs, zr])
    return resample(pts, 1.0)

