"""Perlin/fBm/ridged noise and smoothstep (was the "noise" section)."""
from .const import *


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ----------------------------------------------------------------- noise
# (the same gradient noise as tools/gen_mountains.py, float32)

class Perlin:
    def __init__(self, seed):
        rng = np.random.RandomState(seed)
        p = rng.permutation(256)
        self.p = np.concatenate([p, p]).astype(np.int32)
        ang = rng.uniform(0, 2 * np.pi, 256)
        self.gx = np.cos(ang).astype(np.float32)
        self.gz = np.sin(ang).astype(np.float32)

    def __call__(self, x, z):
        x = np.asarray(x, np.float32)
        z = np.asarray(z, np.float32)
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
        return ((n00 * (1 - u) + n10 * u) * (1 - v) + (n01 * (1 - u) + n11 * u) * v) * np.float32(1.414)


def fbm(seed, x, z, octaves=4, lac=2.03, gain=0.5):
    total = np.zeros(np.broadcast(x, z).shape, np.float32)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        total += Perlin(seed + o * 101)(x * lac ** o + o * 17.3, z * lac ** o - o * 9.1) * np.float32(amp)
        norm += amp
        amp *= gain
    return total / np.float32(norm)


def ridged(seed, x, z, octaves=4):
    total = np.zeros(np.broadcast(x, z).shape, np.float32)
    weight = np.ones_like(total)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        n = 1.0 - np.abs(Perlin(seed + o * 57)(x * 2.0 ** o + o * 3.7, z * 2.0 ** o + o * 5.1))
        n = n * n * weight
        weight = np.clip(n * 1.6, 0.0, 1.0)
        total += n * np.float32(amp)
        norm += amp
        amp *= 0.5
    return total / np.float32(norm)


def noise1(seed, t, octaves=3):
    t = np.asarray(t, np.float32)
    return fbm(seed, t, np.full_like(t, 0.37 + seed * 0.013), octaves)

