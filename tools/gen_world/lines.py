"""Polyline helpers: Catmull-Rom, resampling, distance fields
(was the "polylines" section).
"""
from .const import *
from .grids import XS, ZS
from .noise import noise1, smoothstep


# ----------------------------------------------------------------- polylines

def catmull(ctrl, step=1.0):
    """Catmull-Rom through the control points, resampled every `step` m."""
    P = np.asarray(ctrl, np.float64)
    P = np.vstack([P[0] * 2 - P[1], P, P[-1] * 2 - P[-2]])
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        n = max(int(np.hypot(*(p2 - p1)) / 0.5), 2)
        t = np.linspace(0.0, 1.0, n, endpoint=False)[:, None]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(P[-2][None])
    return resample(np.vstack(out), step)


def resample(pts, step=1.0):
    pts = np.asarray(pts, np.float64)
    seg = np.hypot(*(pts[1:] - pts[:-1]).T)
    keep = np.concatenate([[True], seg > 1e-9])
    pts = pts[keep]
    seg = np.hypot(*(pts[1:] - pts[:-1]).T)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    n = max(int(math.ceil(cum[-1] / step)), 1)
    s = np.linspace(0.0, cum[-1], n + 1)
    return np.column_stack([np.interp(s, cum, pts[:, 0]), np.interp(s, cum, pts[:, 1])])


def wiggle(pts, seed, amp, scale, keep_ends=True):
    """Bend a polyline sideways by 1D noise along its length."""
    d = np.gradient(pts, axis=0)
    d /= np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
    nrm = np.column_stack([-d[:, 1], d[:, 0]])
    s = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    off = noise1(seed, s / scale) * amp
    if keep_ends:
        L = s[-1]
        off *= smoothstep(0.0, 60.0, s) * smoothstep(0.0, 60.0, L - s)
    return resample(pts + nrm * off[:, None], 1.0)


def lipschitz_profile(g, run, grade, pins=()):
    """Mean of the cut and fill grade-limited envelopes of g, clamped into
    the cones of the pinned samples (see gen_mountains.lipschitz_profile)."""
    step = grade * run
    def env(y, lower):
        out = y.astype(np.float64).copy()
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


def seg_distance(px, pz, pts):
    """Distance from points to a polyline plus the arc position there."""
    pts = np.asarray(pts, np.float64)
    tree = cKDTree(pts)
    _, k = tree.query(np.column_stack([px, pz]))
    best_d = np.full(len(px), np.inf)
    best_s = np.zeros(len(px))
    seg = np.hypot(*np.diff(pts, axis=0).T)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    for dk in (-1, 0):
        a = np.clip(k + dk, 0, len(pts) - 2)
        b = a + 1
        vx, vz = pts[b, 0] - pts[a, 0], pts[b, 1] - pts[a, 1]
        L2 = np.maximum(vx * vx + vz * vz, 1e-12)
        t = np.clip(((px - pts[a, 0]) * vx + (pz - pts[a, 1]) * vz) / L2, 0.0, 1.0)
        d = np.hypot(px - pts[a, 0] - vx * t, pz - pts[a, 1] - vz * t)
        better = d < best_d
        best_d = np.where(better, d, best_d)
        best_s = np.where(better, cum[a] + t * np.sqrt(L2), best_s)
    return best_d, best_s


def polyline_field(pts, margin):
    """Distance + arc position of every grid cell within `margin` of the
    polyline (inside its bounding box). Returns (j0, i0, dist, s) blocks."""
    pts = np.asarray(pts)
    i0 = max(int(math.floor(pts[:, 0].min() - margin - X0)), 0)
    i1 = min(int(math.ceil(pts[:, 0].max() + margin - X0)) + 1, NW)
    j0 = max(int(math.floor(pts[:, 1].min() - margin - Z0)), 0)
    j1 = min(int(math.ceil(pts[:, 1].max() + margin - Z0)) + 1, NW)
    sub = np.zeros((j1 - j0, i1 - i0), bool)
    ii = np.clip(np.round(pts[:, 0] - X0).astype(int) - i0, 0, i1 - i0 - 1)
    jj = np.clip(np.round(pts[:, 1] - Z0).astype(int) - j0, 0, j1 - j0 - 1)
    sub[jj, ii] = True
    d0 = ndimage.distance_transform_edt(~sub)
    near = d0 < margin + 1.5
    jz, ix = np.nonzero(near)
    d, s = seg_distance(XS[ix + i0].astype(np.float64), ZS[jz + j0].astype(np.float64), pts)
    return j0, i0, jz, ix, d, s

