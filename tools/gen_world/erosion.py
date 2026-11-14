"""Erosion passes: gully filter, droplet hydraulic, thermal talus
(was the "erosion" section).
"""
from .const import *
from .grids import upsample


# ------------------------------------------------ erosion

def _hash2(i, j, s):
    v = np.sin(i * np.float32(127.1) + j * np.float32(311.7) + np.float32(s * 74.7)) * np.float32(43758.5453)
    return v - np.floor(v)


def gully_filter(h, X, Z, mob, octaves, seed=7):
    """Erosion-like detail (after the 'erosion filter' idea: gabor-style
    stripes aligned with the local slope, blended over a jittered grid).
    Gullies run downhill, crests sharpen, flats are left alone. In place."""
    for k, (lam, amp) in enumerate(octaves):
        f = max(1, lam // 16)
        sm = ndimage.gaussian_filter(h[::f, ::f], lam * 0.35 / f)
        gz, gx = np.gradient(sm, float(f))
        if f > 1:
            gz, gx = upsample(gz, f, k=1), upsample(gx, f, k=1)
        sl = np.hypot(gx, gz) + np.float32(1e-6)
        tx, tz = -gz / sl, gx / sl
        del gx, gz, sm
        ci = np.floor(X / lam)
        cj = np.floor(Z / lam)
        acc = np.zeros_like(h)
        wsum = np.zeros_like(h)
        for dj in (-1, 0, 1):
            for di in (-1, 0, 1):
                ii, jj = ci + di, cj + dj
                dx = X - (ii + _hash2(ii, jj, seed + k)) * lam
                dz = Z - (jj + _hash2(jj, ii, seed + k + 9)) * lam
                w = np.exp(-(dx * dx + dz * dz) * np.float32(1.0 / (lam * lam * 0.6)))
                acc += w * np.cos((dx * tx + dz * tz) * np.float32(2 * np.pi / lam))
                wsum += w
                del dx, dz, w
        steep = np.clip((sl - 0.03) / 0.3, 0.0, 1.0) ** 0.8
        h += (np.float32(amp * lam) * (acc / np.maximum(wsum, 1e-6)) * steep * mob).astype(np.float32)
        del acc, wsum, steep, tx, tz, sl, ci, cj
    log("  gully filter: %d octaves" % len(octaves))


def hydraulic(H, mob, n_drops, batch, rng, inertia=0.05, capf=4.0, deposit=0.3, erode=0.3,
              evaporate=0.02, radius=3, gravity=4.0, steps=80, min_cap=0.01, hscale=HSCALE):
    """Droplet erosion (numpy, one batch of droplets moves in lockstep) on
    heights divided by `hscale` (the classic parameters assume a unit-height
    map). H is changed in place. Returns the flow map (water per cell)."""
    ny, nx = H.shape
    Hf = (H / np.float32(hscale)).ravel()
    flow = np.zeros(ny * nx, np.float32)
    mobf = mob.ravel()
    offs = []
    wts = []
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            d = math.hypot(dx, dy)
            if d < radius:
                offs.append(dy * nx + dx)
                wts.append(radius - d)
    offs = np.array(offs, np.int64)
    wts = np.array(wts, np.float32)
    wts /= wts.sum()
    spawn = np.nonzero((mobf > 0.5))[0]
    spawn = spawn[((spawn % nx) > radius + 1) & ((spawn % nx) < nx - radius - 2) & ((spawn // nx) > radius + 1) & ((spawn // nx) < ny - radius - 2)]
    nb = int(math.ceil(n_drops / batch))
    for b in range(nb):
        cells = spawn[rng.randint(0, len(spawn), batch)]
        px = (cells % nx).astype(np.float32) + rng.uniform(0, 1, batch).astype(np.float32)
        py = (cells // nx).astype(np.float32) + rng.uniform(0, 1, batch).astype(np.float32)
        dx_ = np.zeros(batch, np.float32)
        dy_ = np.zeros(batch, np.float32)
        speed = np.ones(batch, np.float32)
        water = np.ones(batch, np.float32)
        sed = np.zeros(batch, np.float32)
        alive = np.ones(batch, bool)
        for st in range(steps):
            idx = np.nonzero(alive)[0]
            if len(idx) == 0:
                break
            x, y = px[idx], py[idx]
            ix = x.astype(np.int64)
            iy = y.astype(np.int64)
            u = x - ix
            v = y - iy
            i00 = iy * nx + ix
            h00, h10, h01, h11 = Hf[i00], Hf[i00 + 1], Hf[i00 + nx], Hf[i00 + nx + 1]
            gx = (h10 - h00) * (1 - v) + (h11 - h01) * v
            gy = (h01 - h00) * (1 - u) + (h11 - h10) * u
            hcur = h00 * (1 - u) * (1 - v) + h10 * u * (1 - v) + h01 * (1 - u) * v + h11 * u * v
            ddx = dx_[idx] * inertia - gx * (1 - inertia)
            ddy = dy_[idx] * inertia - gy * (1 - inertia)
            ln = np.hypot(ddx, ddy)
            zero = ln < 1e-6
            if zero.any():
                a = rng.uniform(0, 2 * np.pi, int(zero.sum())).astype(np.float32)
                ddx[zero] = np.cos(a)
                ddy[zero] = np.sin(a)
                ln[zero] = 1.0
            ddx /= ln
            ddy /= ln
            nxp = x + ddx
            nyp = y + ddy
            inside = (nxp > radius + 1) & (nxp < nx - radius - 2) & (nyp > radius + 1) & (nyp < ny - radius - 2)
            nix = np.where(inside, nxp, x).astype(np.int64)
            niy = np.where(inside, nyp, y).astype(np.int64)
            ni = niy * nx + nix
            ok = inside & (mobf[ni] > 0.05)
            nu = np.where(inside, nxp, x) - nix
            nv = np.where(inside, nyp, y) - niy
            hnew = (Hf[ni] * (1 - nu) * (1 - nv) + Hf[ni + 1] * nu * (1 - nv) + Hf[ni + nx] * (1 - nu) * nv + Hf[ni + nx + 1] * nu * nv)
            dh = hnew - hcur
            s_ = sed[idx]
            cap = np.maximum(-dh * speed[idx] * water[idx] * capf, min_cap)
            dep_mode = (s_ > cap) | (dh > 0) | ~ok
            amt_dep = np.where(~ok, s_, np.where(dh > 0, np.minimum(dh, s_), (s_ - cap) * deposit))
            amt_dep = np.where(dep_mode, amt_dep, 0.0).astype(np.float32)
            amt_ero = np.where(dep_mode, 0.0, np.minimum((cap - s_) * erode, -dh)).astype(np.float32)
            # deposit bilinearly on the old cell's corners
            dm = amt_dep > 0
            if dm.any():
                ii = i00[dm]
                a = amt_dep[dm]
                uu, vv = u[dm], v[dm]
                np.add.at(Hf, ii, a * (1 - uu) * (1 - vv))
                np.add.at(Hf, ii + 1, a * uu * (1 - vv))
                np.add.at(Hf, ii + nx, a * (1 - uu) * vv)
                np.add.at(Hf, ii + nx + 1, a * uu * vv)
            em = amt_ero > 0
            if em.any():
                ii = (i00[em][:, None] + offs[None, :]).ravel()
                w = (amt_ero[em][:, None] * wts[None, :]).ravel() * mobf[ii]
                np.add.at(Hf, ii, -w)
            sed[idx] = s_ + amt_ero - amt_dep
            sp = speed[idx]
            speed[idx] = np.sqrt(np.maximum(sp * sp - dh * gravity, 0.0))
            water[idx] *= (1.0 - evaporate)
            np.add.at(flow, ni[ok], water[idx][ok])
            px[idx] = nxp
            py[idx] = nyp
            dx_[idx] = ddx
            dy_[idx] = ddy
            alive[idx] = ok
        if b % 10 == 0 or b == nb - 1:
            log("  droplets %d / %d" % (min((b + 1) * batch, n_drops), n_drops))
    H[...] = Hf.reshape(ny, nx) * np.float32(hscale)
    return flow.reshape(ny, nx)


def thermal(h, mob, talus, iters):
    """Material-moving talus relaxation on the mobile cells."""
    offs = [(0, 1, 1.0), (1, 0, 1.0), (1, 1, math.sqrt(2)), (1, -1, math.sqrt(2))]
    for it in range(iters):
        moved = 0.0
        for dz, dx, dist in offs:
            # neighbour pairs (p, q = p + (dz, dx))
            if dx >= 0:
                P = (slice(0, NW - dz), slice(0, NW - dx))
                Q = (slice(dz, NW), slice(dx, NW))
            else:
                P = (slice(0, NW - dz), slice(-dx, NW))
                Q = (slice(dz, NW), slice(0, NW + dx))
            hp, hq = h[P], h[Q]
            diff = hp - hq
            ex = (np.abs(diff) - np.float32(talus * dist))
            m = np.where(ex > 0, ex * 0.25, 0.0).astype(np.float32) * np.minimum(mob[P], mob[Q])
            m = m * np.sign(diff)
            hp -= m
            hq += m
            moved = max(moved, float(np.abs(m).max()))
        if moved < 0.002:
            break
    log("  thermal: %d iterations, last move %.4f m" % (it + 1, moved))

