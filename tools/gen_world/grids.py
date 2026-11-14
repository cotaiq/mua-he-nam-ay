"""Grid axes and height/upsampling helpers (was the "grids" section)."""
from .const import *


# ----------------------------------------------------------------- grids

XS = (X0 + np.arange(NW)).astype(np.float32)
ZS = (Z0 + np.arange(NW)).astype(np.float32)


def coarse_grid(step):
    xc = X0 + np.arange(0, NW, step, dtype=np.float32)
    zc = Z0 + np.arange(0, NW, step, dtype=np.float32)
    return np.meshgrid(xc, zc)


def upsample(a, step, k=3):
    c = np.arange(a.shape[0], dtype=np.float64) * step
    f = np.arange(NW, dtype=np.float64)
    return RectBivariateSpline(c, c, a.astype(np.float64), kx=k, ky=k)(f, f).astype(np.float32)


def full_xz():
    return np.meshgrid(XS, ZS)


def tri_height(h, x, z):
    """Height of the drawn / collider surface: every 1 m quad split along
    its (1,0)-(0,1) diagonal (RealismMountains.height, HeightMapShape3D)."""
    fx = np.clip(np.asarray(x, np.float64) - X0, 0.0, NW - 1.0001)
    fz = np.clip(np.asarray(z, np.float64) - Z0, 0.0, NW - 1.0001)
    ix = fx.astype(np.int64)
    iz = fz.astype(np.int64)
    u = fx - ix
    v = fz - iz
    h00 = h[iz, ix].astype(np.float64)
    h10 = h[iz, ix + 1].astype(np.float64)
    h01 = h[iz + 1, ix].astype(np.float64)
    h11 = h[iz + 1, ix + 1].astype(np.float64)
    a = h00 + (h10 - h00) * u + (h01 - h00) * v
    b = h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)
    return np.where(u + v <= 1.0, a, b)


def in_core(x, z):
    return (x >= CX0) & (x <= CX0 + CN - 1) & (z >= CZ0) & (z <= CZ0 + CN - 1)

