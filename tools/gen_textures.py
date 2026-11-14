"""Procedural PBR texture set for the realism renderer.

Every texture is generated from seeded noise (no downloaded sources) and tiles
seamlessly. Output:
  assets/textures/src/layer_XX_<name>_albedo.png   RGB albedo (sRGB), A = height
  assets/textures/src/layer_XX_<name>_pack.png     RG normal (OpenGL, Y up), B roughness, A ambient occlusion
  assets/textures/src/layers.json                  per-layer mean luminance for tinting
  assets/textures/leaf_atlas.png / leaf_atlas_n.png  foliage card atlas (2x2 cells)
  assets/textures/noise_rgba.png                   tileable noise for sky clouds and macro variation
  assets/textures/water_normal.png                 tileable wave normal map

Run: python tools/gen_textures.py   (then tools/BuildTextureArrays.gd packs the layers)
"""
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

N = 1024
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets", "textures")
SRC = os.path.join(ROOT, "src")
os.makedirs(SRC, exist_ok=True)


# ---------------------------------------------------------------- helpers

def spectral(n, beta, seed, fmin=1.0, fmax=None, sx=1.0, sy=1.0):
    """Periodic 1/f^beta noise normalised to 0..1. sx/sy stretch the spectrum
    (sy > sx makes features elongated along the vertical axis)."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(n) * n
    f = np.sqrt((fx[None, :] * sx) ** 2 + (fx[:, None] * sy) ** 2)
    f[0, 0] = 1.0
    amp = f ** (-beta / 2.0)
    amp[f < fmin] = 0.0
    if fmax is not None:
        amp[f > fmax] = 0.0
    amp[0, 0] = 0.0
    phase = rng.uniform(0, 2 * np.pi, (n, n))
    img = np.real(np.fft.ifft2(amp * np.exp(1j * phase)))
    lo, hi = np.percentile(img, [0.5, 99.5])
    return np.clip((img - lo) / (hi - lo + 1e-9), 0.0, 1.0)


def worley(n, count, seed, k=2):
    """Tileable cellular noise. Returns (F1, F2) distances in pixels and the
    index of the closest feature point."""
    rng = np.random.default_rng(seed)
    pts = rng.uniform(0, n, (count, 2))
    tiled = np.concatenate([pts + np.array([dx, dy]) * n for dx in (-1, 0, 1) for dy in (-1, 0, 1)])
    tree = cKDTree(tiled)
    yy, xx = np.mgrid[0:n, 0:n]
    q = np.stack([xx.ravel() + 0.5, yy.ravel() + 0.5], axis=1)
    d, idx = tree.query(q, k=k)
    return d[:, 0].reshape(n, n), d[:, 1].reshape(n, n), (idx[:, 0] % count).reshape(n, n)


def blur(a, s):
    return gaussian_filter(a, s, mode="wrap")


def lerp(a, b, t):
    return a + (b - a) * t


def colour_ramp(t, stops):
    """t: HxW 0..1. stops: list of (pos, (r,g,b) 0..255)."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,))
    pos = [s[0] for s in stops]
    cols = [np.array(s[1], float) / 255.0 for s in stops]
    for i in range(len(stops) - 1):
        a, b = pos[i], pos[i + 1]
        m = (t >= a) & (t <= b) if i == len(stops) - 2 else (t >= a) & (t < b)
        u = ((t - a) / max(b - a, 1e-6))[m][:, None]
        out[m] = cols[i] * (1 - u) + cols[i + 1] * u
    out[t < pos[0]] = cols[0]
    out[t > pos[-1]] = cols[-1]
    return out


def normal_from_height(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    # image rows grow downwards; OpenGL normal maps have +Y up
    n = np.stack([-dx, dy, np.ones_like(h)], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n


def ao_from_height(h, radius, power=1.0):
    cavity = np.clip((blur(h, radius) - h) * 4.0, 0, 1)
    return np.clip(1.0 - cavity * power, 0, 1)


def save_layer(index, name, albedo, height, rough, ao, nstrength):
    albedo = np.clip(albedo, 0, 1)
    n = normal_from_height(height, nstrength)
    a8 = np.dstack([albedo, height]) * 255.0
    Image.fromarray(np.clip(a8, 0, 255).astype(np.uint8), "RGBA").save(os.path.join(SRC, f"layer_{index:02d}_{name}_albedo.png"))
    pack = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, np.clip(rough, 0, 1), np.clip(ao, 0, 1)]) * 255.0
    Image.fromarray(np.clip(pack, 0, 255).astype(np.uint8), "RGBA").save(os.path.join(SRC, f"layer_{index:02d}_{name}_pack.png"))
    lum = float(np.mean(albedo[..., 0] * 0.2126 + albedo[..., 1] * 0.7152 + albedo[..., 2] * 0.0722))
    mean = [float(v) for v in albedo.reshape(-1, 3).mean(0)]
    print(f"layer {index:2d} {name:9s} luma={lum:.3f}")
    return {"index": index, "name": name, "luma": lum, "mean": mean}


def wrap_draw(draw, shape_fn, x, y, reach, n=N):
    """Call shape_fn(dx, dy) for every wrapped copy that could touch the tile."""
    for ox in (-n, 0, n):
        for oy in (-n, 0, n):
            if -reach <= x + ox < n + reach and -reach <= y + oy < n + reach:
                shape_fn(ox, oy)


def stroke_layer(count, seed, length, width, angle_fn, colour_fn, supersample=1):
    """Draw many short strokes into a colour + height canvas with wrapping."""
    rng = np.random.default_rng(seed)
    s = supersample
    col = Image.new("RGB", (N * s, N * s), (0, 0, 0))
    hgt = Image.new("L", (N * s, N * s), 0)
    dc, dh = ImageDraw.Draw(col), ImageDraw.Draw(hgt)
    for i in range(count):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        L = rng.uniform(*length)
        a = angle_fn(rng)
        x2, y2 = x + math.cos(a) * L, y + math.sin(a) * L
        c = colour_fn(rng)
        hv = int(rng.uniform(120, 255))
        w = max(1, int(round(rng.uniform(*width) * s)))

        def shape(ox, oy):
            p = [((x + ox) * s, (y + oy) * s), ((x2 + ox) * s, (y2 + oy) * s)]
            dc.line(p, fill=c, width=w)
            dh.line(p, fill=hv, width=w)
        wrap_draw(None, shape, x, y, L + 4)
    if s > 1:
        col = col.resize((N, N), Image.LANCZOS)
        hgt = hgt.resize((N, N), Image.LANCZOS)
    return np.asarray(col, float) / 255.0, np.asarray(hgt, float) / 255.0


# ---------------------------------------------------------------- layers

def grass():
    macro = spectral(N, 2.6, 11, fmin=1, fmax=10)
    mid = spectral(N, 2.0, 12, fmin=6, fmax=80)
    fine = spectral(N, 1.2, 13, fmin=60)
    base = colour_ramp(macro * 0.6 + mid * 0.4, [(0, (44, 58, 26)), (0.45, (62, 80, 34)), (0.75, (84, 96, 42)), (1, (112, 108, 58))])
    soil = colour_ramp(fine, [(0, (58, 46, 32)), (1, (92, 76, 54))])
    bare = np.clip((mid - 0.72) * 5.0, 0, 1)[..., None]
    # the ground between blades is shaded grass, not black soil: dark gaps
    # repeat every tile and read as speckles on distant slopes
    ground = lerp(base * 0.82, soil, bare * 0.6)

    def gcol(rng):
        t = rng.uniform()
        if t < 0.08:
            return tuple(int(v) for v in rng.uniform([120, 110, 60], [150, 130, 76]))  # dry blade
        g = rng.uniform(0, 1)
        return tuple(int(v) for v in lerp(np.array([40, 62, 22]), np.array([116, 138, 54]), g))
    blades, bh = stroke_layer(90000, 14, (5, 16), (1.0, 2.2), lambda r: r.uniform(0, 2 * math.pi), gcol, supersample=2)
    mask = np.clip(bh * 3.0, 0, 1)[..., None]
    tint = (0.8 + 0.4 * macro)[..., None]
    albedo = lerp(ground, blades * tint, mask * (1 - bare * 0.7))
    height = np.clip(bh * 0.8 + fine * 0.2, 0, 1)
    rough = 0.82 + fine * 0.1 - mask[..., 0] * 0.08
    ao = ao_from_height(height, 3, 0.8) * (0.88 + 0.12 * mask[..., 0])
    return albedo, height, rough, ao, 5.0


def dirt():
    macro = spectral(N, 2.8, 21, fmin=1, fmax=8)
    mid = spectral(N, 2.0, 22, fmin=8, fmax=120)
    fine = spectral(N, 1.0, 23, fmin=100)
    albedo = colour_ramp(macro * 0.5 + mid * 0.5, [(0, (98, 78, 56)), (0.4, (132, 108, 80)), (0.75, (158, 134, 100)), (1, (176, 154, 118))])
    albedo *= (0.9 + 0.2 * fine)[..., None]
    height = mid * 0.35 + fine * 0.15
    # pebbles: cellular domes with their own stone colour
    f1, f2, idx = worley(N, 2600, 24)
    rng = np.random.default_rng(25)
    radius = rng.uniform(2.0, 7.5, 2600)[idx]
    keep = rng.uniform(0, 1, 2600)[idx] < 0.55
    dome = np.clip(1.0 - f1 / radius, 0, 1) * keep
    stone_col = rng.uniform(0, 1, 2600)[idx]
    stones = colour_ramp(stone_col, [(0, (96, 90, 82)), (0.5, (140, 128, 110)), (1, (182, 170, 150))])
    st = np.clip(dome * 3, 0, 1)[..., None]
    albedo = lerp(albedo, stones * (0.75 + 0.35 * dome[..., None]), st)
    height = np.maximum(height, 0.3 + np.sqrt(dome) * 0.7 * (dome > 0))
    # damp darker patches
    damp = np.clip((spectral(N, 2.4, 26, fmin=2, fmax=20) - 0.62) * 4, 0, 1)
    albedo *= (1 - damp * 0.28)[..., None]
    rough = 0.9 - st[..., 0] * 0.18 - damp * 0.15
    ao = ao_from_height(height, 2.5, 1.6)
    return albedo, height, rough, ao, 7.0


def plaster():
    macro = spectral(N, 2.6, 31, fmin=1, fmax=10)
    streak = spectral(N, 2.2, 32, fmin=2, fmax=90, sx=0.6, sy=6.0)  # vertical drip streaks
    fine = spectral(N, 0.9, 33, fmin=140)
    grain = spectral(N, 1.6, 34, fmin=30, fmax=300)
    lum = 0.82 + (macro - 0.5) * 0.12 - np.clip(streak - 0.6, 0, 1) * 0.35 + (fine - 0.5) * 0.06
    albedo = np.dstack([lum * 1.0, lum * 0.975, lum * 0.93])
    # hairline cracks along cellular edges, only in some regions
    f1, f2, _ = worley(N, 90, 35)
    edge = np.clip(1.0 - (f2 - f1) / 2.2, 0, 1)
    crack_zone = np.clip((spectral(N, 2.5, 36, fmin=1, fmax=12) - 0.6) * 5, 0, 1)
    crack = edge * crack_zone
    albedo *= (1 - crack * 0.45)[..., None]
    # patches where the wash has flaked off revealing darker render
    flake = np.clip((spectral(N, 1.8, 37, fmin=10, fmax=120) - 0.8) * 8, 0, 1) * crack_zone
    albedo = lerp(albedo, albedo * np.array([0.78, 0.74, 0.68]), flake[..., None])
    height = grain * 0.5 + fine * 0.3 - crack * 0.6 - flake * 0.25
    height = (height - height.min()) / (np.ptp(height) + 1e-9)
    rough = 0.9 + fine * 0.08
    ao = ao_from_height(height, 2, 1.2)
    return albedo, height, rough, ao, 3.5


def roof():
    rows, cols = 10, 7
    th, tw = N / rows, N / cols
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    row = np.floor(yy / th)
    offset = (row % 2) * tw * 0.5
    col = np.floor((xx + offset) / tw)
    u = ((xx + offset) % tw) / tw          # 0..1 across a tile
    v = (yy % th) / th                     # 0 top .. 1 bottom (exposed lower edge)
    # rounded lower edge: tile bottom boundary follows a shallow arc
    arc = 0.86 + 0.12 * np.sqrt(np.clip(1 - (2 * u - 1) ** 2, 0, 1))
    inside = v < arc
    # height ramps up toward the lower lip; gap at the seam between tiles
    h = np.where(inside, 0.25 + 0.7 * v / arc, 0.05)
    side_gap = np.clip(np.minimum(u, 1 - u) * tw / 2.5, 0, 1)
    h *= 0.55 + 0.45 * side_gap
    rng = np.random.default_rng(41)
    tile_id = (row * 131 + col * 17).astype(int) % 997
    tint = rng.uniform(0, 1, 997)[tile_id]
    base = colour_ramp(tint, [(0, (128, 58, 38)), (0.35, (156, 72, 44)), (0.7, (176, 92, 56)), (1, (150, 96, 70))])
    fine = spectral(N, 1.2, 42, fmin=80)
    albedo = base * (0.85 + 0.25 * fine)[..., None]
    # shadowed seams and lichen / soot weathering
    albedo *= (0.35 + 0.65 * np.where(inside, 1.0, 0.25) * (0.6 + 0.4 * side_gap))[..., None]
    lichen = np.clip((spectral(N, 2.2, 43, fmin=3, fmax=60) - 0.8) * 4, 0, 1)
    soot = np.clip((spectral(N, 2.6, 44, fmin=1, fmax=10) - 0.55) * 3, 0, 1)
    albedo = lerp(albedo, np.array([0.30, 0.31, 0.22]) * (0.7 + 0.5 * fine[..., None]), lichen[..., None] * 0.7)
    albedo *= (1 - soot * 0.35)[..., None]
    height = np.clip(h + fine * 0.08, 0, 1)
    rough = 0.78 + fine * 0.12 + lichen * 0.08
    ao = np.clip(ao_from_height(height, 3, 2.0) * np.where(inside, 1.0, 0.45), 0, 1)
    return albedo, height, rough, ao, 9.0


def wood():
    planks = 6
    pw = N / planks
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    pid = np.floor(xx / pw)
    lx = (xx % pw) / pw
    rng = np.random.default_rng(51)
    shift = rng.uniform(0, 1, planks)[pid.astype(int)]
    warp = spectral(N, 2.8, 52, fmin=1, fmax=10, sx=0.5, sy=8.0)
    rings = 0.5 + 0.5 * np.sin((xx / pw * 3.0 + warp * 2.2 + shift * 7.0) * 2.0 * math.pi)
    rings = rings ** 3
    fibre = spectral(N, 1.4, 53, fmin=20, sx=0.3, sy=10.0)
    knots_f1, _, _ = worley(N, 14, 54)
    knot = np.clip(1 - knots_f1 / 14.0, 0, 1) ** 2
    lum = 0.55 + rings * 0.18 + (fibre - 0.5) * 0.3 - knot * 0.35 + (shift - 0.5) * 0.18
    seam = np.clip(np.minimum(lx, 1 - lx) * pw / 2.0, 0, 1)
    lum *= 0.35 + 0.65 * seam
    albedo = np.dstack([lum * 1.0, lum * 0.78, lum * 0.56])
    height = np.clip(0.55 + (fibre - 0.5) * 0.4 + rings * 0.08, 0, 1) * (0.2 + 0.8 * seam)
    rough = 0.72 + fibre * 0.2
    ao = ao_from_height(height, 2, 1.2) * (0.5 + 0.5 * seam)
    return albedo, height, rough, ao, 4.0


def bark():
    ridges = spectral(N, 2.0, 61, fmin=3, fmax=120, sx=0.45, sy=7.0)
    f1, f2, _ = worley(N, 180, 62)
    # stretch cells vertically by sampling a squashed copy
    cell = np.clip((f2 - f1) / 10.0, 0, 1)
    cell = np.asarray(Image.fromarray((cell * 255).astype(np.uint8)).resize((N, N // 5)).resize((N, N), Image.BICUBIC), float) / 255.0
    fine = spectral(N, 1.1, 63, fmin=90)
    h = np.clip(ridges * 0.7 + cell * 0.3, 0, 1)
    h = h ** 1.4
    albedo = colour_ramp(h * 0.7 + fine * 0.3, [(0, (34, 28, 22)), (0.4, (70, 60, 48)), (0.75, (102, 92, 78)), (1, (132, 124, 110))])
    moss = np.clip((spectral(N, 2.3, 64, fmin=2, fmax=40) - 0.68) * 4, 0, 1) * (1 - h)
    albedo = lerp(albedo, np.array([0.24, 0.29, 0.14]), moss[..., None] * 0.6)
    rough = 0.9 + fine * 0.08
    ao = ao_from_height(h, 3, 1.8)
    return albedo, h, rough, ao, 10.0


def concrete():
    macro = spectral(N, 2.6, 71, fmin=1, fmax=12)
    fine = spectral(N, 0.8, 72, fmin=120)
    f1, _, idx = worley(N, 5000, 73)
    rng = np.random.default_rng(74)
    agg = (f1 < rng.uniform(0.8, 2.6, 5000)[idx]) * rng.uniform(-1, 1, 5000)[idx]
    stain = np.clip((spectral(N, 2.4, 75, fmin=2, fmax=24, sx=0.8, sy=2.5) - 0.55) * 2, 0, 1)
    lum = 0.6 + (macro - 0.5) * 0.14 + (fine - 0.5) * 0.1 + agg * 0.08 - stain * 0.18
    albedo = np.dstack([lum, lum * 0.985, lum * 0.95])
    pores = (f1 < 0.9) * (rng.uniform(0, 1, 5000)[idx] < 0.2)
    height = np.clip(0.6 + (fine - 0.5) * 0.3 - pores * 0.5, 0, 1)
    rough = 0.86 + fine * 0.1 - stain * 0.1
    ao = ao_from_height(height, 1.5, 1.0)
    return albedo, height, rough, ao, 3.0


def fabric():
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    freq = 2 * math.pi * 96 / N
    warp = 0.5 + 0.5 * np.sin(xx * freq)
    weft = 0.5 + 0.5 * np.sin(yy * freq)
    over = (np.floor(xx * 96 / N) + np.floor(yy * 96 / N)) % 2
    weave = np.where(over > 0, warp * (0.7 + 0.3 * weft), weft * (0.7 + 0.3 * warp))
    fuzz = spectral(N, 1.0, 81, fmin=60)
    slub = spectral(N, 2.0, 82, fmin=4, fmax=60, sx=6.0, sy=0.4)
    lum = 0.72 + (weave - 0.5) * 0.2 + (fuzz - 0.5) * 0.12 + (slub - 0.5) * 0.1
    albedo = np.dstack([lum, lum, lum])
    height = np.clip(weave * 0.8 + fuzz * 0.2, 0, 1)
    rough = 0.92 + fuzz * 0.06
    ao = 0.8 + 0.2 * weave
    return albedo, height, rough, ao, 2.2


def rock():
    strata = spectral(N, 2.2, 91, fmin=2, fmax=60, sx=5.0, sy=0.35)
    macro = spectral(N, 2.6, 92, fmin=1, fmax=10)
    fine = spectral(N, 1.2, 93, fmin=60)
    f1, f2, _ = worley(N, 60, 94)
    crack = np.clip(1.0 - (f2 - f1) / 3.5, 0, 1)
    h = np.clip(macro * 0.45 + strata * 0.35 + fine * 0.2 - crack * 0.5, 0, 1)
    albedo = colour_ramp(h, [(0, (54, 50, 46)), (0.4, (98, 92, 84)), (0.7, (126, 118, 104)), (1, (156, 148, 132))])
    ochre = np.clip((spectral(N, 2.4, 95, fmin=2, fmax=30) - 0.6) * 3, 0, 1)
    albedo = lerp(albedo, albedo * np.array([1.12, 0.96, 0.78]), ochre[..., None])
    lichen = np.clip((spectral(N, 1.8, 96, fmin=10, fmax=160) - 0.78) * 7, 0, 1)
    albedo = lerp(albedo, np.array([0.55, 0.56, 0.44]), lichen[..., None] * 0.5)
    rough = 0.82 + fine * 0.14
    ao = ao_from_height(h, 4, 2.0)
    return albedo, h, rough, ao, 8.0


def brick():
    rows, cols = 26, 9
    bh, bw = N / rows, N / cols
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    row = np.floor(yy / bh)
    off = (row % 2) * bw * 0.5
    col = np.floor((xx + off) / bw)
    u = ((xx + off) % bw) / bw
    v = (yy % bh) / bh
    mortar_w = 0.11
    mx = np.clip(np.minimum(u, 1 - u) / (mortar_w * bh / bw), 0, 1)
    my = np.clip(np.minimum(v, 1 - v) / mortar_w, 0, 1)
    brick_mask = np.minimum(mx, my)
    rng = np.random.default_rng(101)
    bid = (row * 57 + col * 13).astype(int) % 1009
    t = rng.uniform(0, 1, 1009)[bid]
    fine = spectral(N, 1.1, 102, fmin=80)
    bc = colour_ramp(t, [(0, (112, 50, 36)), (0.5, (146, 70, 46)), (0.85, (168, 96, 66)), (1, (120, 80, 64))])
    bc *= (0.85 + 0.3 * fine)[..., None]
    mortar = np.dstack([0.62 + fine * 0.1, 0.58 + fine * 0.1, 0.52 + fine * 0.1])
    albedo = lerp(mortar, bc, brick_mask[..., None] ** 0.5)
    height = np.clip(brick_mask ** 0.4 * 0.8 + fine * 0.15, 0, 1)
    rough = 0.88 + fine * 0.08
    ao = ao_from_height(height, 2.5, 1.6)
    return albedo, height, rough, ao, 6.0


def mud():
    macro = spectral(N, 2.6, 111, fmin=1, fmax=10)
    mid = spectral(N, 2.0, 112, fmin=8, fmax=100)
    fine = spectral(N, 1.0, 113, fmin=100)
    albedo = colour_ramp(macro * 0.5 + mid * 0.5, [(0, (40, 34, 26)), (0.5, (66, 56, 42)), (1, (96, 84, 64))])
    puddle = np.clip((macro * 0.6 + mid * 0.4 - 0.62) * 6, 0, 1)
    albedo *= (1 - puddle * 0.35)[..., None]
    height = np.clip(mid * 0.6 + fine * 0.4 - puddle * 0.6, 0, 1)
    rough = np.clip(0.75 - puddle * 0.68 + fine * 0.1, 0.04, 1)
    ao = ao_from_height(height, 3, 1.2)
    return albedo, height, rough, ao, 4.0


def paint():
    macro = spectral(N, 2.6, 121, fmin=1, fmax=10)
    brush = spectral(N, 1.8, 122, fmin=6, fmax=200, sx=0.3, sy=8.0)
    fine = spectral(N, 1.0, 123, fmin=120)
    chips = np.clip((spectral(N, 1.6, 124, fmin=16, fmax=240) - 0.84) * 12, 0, 1)
    dust = np.clip((spectral(N, 2.4, 125, fmin=2, fmax=20) - 0.5) * 2, 0, 1)
    lum = 0.8 + (brush - 0.5) * 0.06 + (macro - 0.5) * 0.08 + (fine - 0.5) * 0.04 - dust * 0.1
    albedo = np.dstack([lum, lum, lum])
    albedo = lerp(albedo, np.array([0.42, 0.37, 0.32]), chips[..., None])
    height = np.clip(0.7 + (brush - 0.5) * 0.15 - chips * 0.4, 0, 1)
    rough = 0.55 + fine * 0.1 + chips * 0.3 + dust * 0.15
    ao = 1 - chips * 0.3
    return albedo, height, rough, ao, 2.5


def skin():
    fine = spectral(N, 0.8, 131, fmin=150)
    mid = spectral(N, 2.0, 132, fmin=6, fmax=80)
    f1, _, idx = worley(N, 9000, 133)
    pores = np.clip(1 - f1 / 1.4, 0, 1)
    lum = 0.8 + (mid - 0.5) * 0.06 + (fine - 0.5) * 0.03 - pores * 0.05
    albedo = np.dstack([lum * 1.02, lum, lum * 0.98])
    height = np.clip(0.7 + (fine - 0.5) * 0.2 - pores * 0.35, 0, 1)
    rough = 0.52 + fine * 0.12 + pores * 0.1
    ao = 1 - pores * 0.15
    return albedo, height, rough, ao, 1.6


def leaf_blob_layer(seed, count, rad, colours, gap_col, pointy=True):
    rng = np.random.default_rng(seed)
    s = 2
    img = Image.new("RGB", (N * s, N * s), gap_col)
    hgt = Image.new("L", (N * s, N * s), 0)
    di, dh = ImageDraw.Draw(img), ImageDraw.Draw(hgt)
    for i in range(count):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        r = rng.uniform(*rad)
        a = rng.uniform(0, 2 * math.pi)
        c = colours[rng.integers(len(colours))]
        shade = rng.uniform(0.7, 1.2)
        col = tuple(int(np.clip(v * shade, 0, 255)) for v in c)
        hv = int(80 + 175 * (i / count))  # later leaves sit on top
        pts = []
        for k in range(14):
            t = k / 13.0
            w = math.sin(t * math.pi) ** (0.8 if pointy else 0.5) * 0.38
            pts.append((t - 0.5, w))
        pts += [(p[0], -p[1]) for p in reversed(pts)]
        ca, sa = math.cos(a), math.sin(a)

        def shape(ox, oy):
            poly = [((x + ox + (px * ca - py * sa) * r * 2) * s, (y + oy + (px * sa + py * ca) * r * 2) * s) for px, py in pts]
            di.polygon(poly, fill=col)
            dh.polygon(poly, fill=hv)
        wrap_draw(None, shape, x, y, r * 2 + 2)
    img = img.resize((N, N), Image.LANCZOS)
    hgt = hgt.resize((N, N), Image.LANCZOS)
    return np.asarray(img, float) / 255.0, np.asarray(hgt, float) / 255.0


def hedge():
    cols = [(46, 66, 28), (60, 84, 34), (74, 98, 40), (88, 108, 46), (52, 76, 36)]
    albedo, h = leaf_blob_layer(141, 26000, (6, 13), cols, (14, 20, 10))
    fine = spectral(N, 1.2, 142, fmin=60)
    albedo *= (0.85 + 0.3 * fine)[..., None]
    rough = 0.7 + fine * 0.15
    ao = np.clip(0.35 + h * 0.8, 0, 1)
    return albedo, h, rough, ao, 5.0


def forest():
    # top view of a dense tropical canopy: overlapping sunlit crowns
    f1, f2, idx = worley(N, 700, 151)
    rng = np.random.default_rng(152)
    r = rng.uniform(14, 34, 700)[idx]
    dome = np.clip(1 - (f1 / r) ** 2, 0, 1)
    leaves = spectral(N, 1.3, 153, fmin=40)
    t = rng.uniform(0, 1, 700)[idx]
    crown = colour_ramp(t, [(0, (30, 44, 20)), (0.4, (42, 60, 26)), (0.8, (58, 76, 32)), (1, (78, 84, 40))])
    light = (0.45 + 0.75 * dome ** 0.6) * (0.75 + 0.5 * leaves)
    gap = np.clip(1 - (f2 - f1) / 3.0, 0, 1) * (0.4 + 0.6 * leaves)
    albedo = crown * light[..., None] * (1 - gap * 0.45)[..., None]
    h = np.clip(dome * 0.8 + leaves * 0.2 - gap * 0.4, 0, 1)
    rough = 0.8 + leaves * 0.1
    ao = np.clip(0.3 + dome * 0.8, 0, 1) * (1 - gap * 0.5)
    return albedo, h, rough, ao, 9.0


def metal():
    brushed = spectral(N, 1.4, 161, fmin=20, sx=0.2, sy=12.0)
    macro = spectral(N, 2.6, 162, fmin=1, fmax=12)
    rust = np.clip((spectral(N, 1.9, 163, fmin=4, fmax=120) - 0.7) * 4, 0, 1)
    lum = 0.7 + (brushed - 0.5) * 0.1 + (macro - 0.5) * 0.1
    albedo = np.dstack([lum, lum, lum])
    albedo = lerp(albedo, np.array([0.36, 0.2, 0.1]), rust[..., None] * 0.8)
    height = np.clip(0.6 + (brushed - 0.5) * 0.1 + rust * 0.25, 0, 1)
    rough = 0.35 + brushed * 0.1 + rust * 0.5
    ao = 1 - rust * 0.2
    return albedo, height, rough, ao, 1.5


LAYERS = [
    ("grass", grass), ("dirt", dirt), ("plaster", plaster), ("roof", roof),
    ("wood", wood), ("bark", bark), ("concrete", concrete), ("fabric", fabric),
    ("rock", rock), ("brick", brick), ("mud", mud), ("paint", paint),
    ("skin", skin), ("hedge", hedge), ("forest", forest), ("metal", metal),
]


# ---------------------------------------------------------------- extras

def leaf_atlas():
    """2x2 atlas of alpha-cut foliage clusters for tree crown cards."""
    S = 1024
    cell = S // 2
    ss = 2
    img = Image.new("RGBA", (S * ss, S * ss), (0, 0, 0, 0))
    hgt = Image.new("L", (S * ss, S * ss), 0)
    di, dh = ImageDraw.Draw(img), ImageDraw.Draw(hgt)
    rng = np.random.default_rng(171)
    specs = [
        # (leaf count, leaf length px, width ratio, palette, twig colour)
        (120, (38, 64), 0.42, [(52, 78, 30), (66, 94, 36), (80, 108, 42), (44, 66, 26), (96, 116, 50)], (70, 56, 40)),
        (80, (80, 130), 0.18, [(46, 72, 30), (58, 88, 34), (72, 100, 40), (86, 110, 46)], (74, 60, 42)),
        (200, (22, 38), 0.5, [(48, 70, 30), (62, 86, 36), (76, 98, 42), (40, 60, 26)], (64, 52, 38)),
        (120, (38, 64), 0.42, [(96, 104, 46), (120, 116, 54), (84, 96, 42), (136, 122, 60), (70, 92, 38)], (78, 62, 44)),
    ]
    for ci, (count, length, wr, pal, twig) in enumerate(specs):
        ox, oy = (ci % 2) * cell, (ci // 2) * cell
        cx, cy = ox + cell / 2, oy + cell / 2
        # twigs radiating from the lower-centre so the card reads as a branch
        base = (cx, oy + cell * 0.92)
        tips = []
        for b in range(7):
            a = -math.pi / 2 + rng.uniform(-1.1, 1.1)
            L = rng.uniform(0.35, 0.52) * cell
            tip = (base[0] + math.cos(a) * L, base[1] + math.sin(a) * L)
            di.line([(base[0] * ss, base[1] * ss), (tip[0] * ss, tip[1] * ss)], fill=twig + (255,), width=int(4 * ss))
            tips.append((base, tip))
        for i in range(count):
            (bx, by), (tx, ty) = tips[rng.integers(len(tips))]
            t = rng.uniform(0.25, 1.0)
            px, py = bx + (tx - bx) * t + rng.normal(0, 18), by + (ty - by) * t + rng.normal(0, 18)
            L = rng.uniform(*length)
            a = math.atan2(ty - by, tx - bx) + rng.uniform(-1.2, 1.2)
            if ci == 1:
                a = math.pi / 2 + rng.uniform(-0.9, 0.9)  # drooping narrow leaves
            c = pal[rng.integers(len(pal))]
            shade = rng.uniform(0.75, 1.2)
            col = tuple(int(np.clip(v * shade, 0, 255)) for v in c)
            pts = []
            for k in range(16):
                u = k / 15.0
                w = math.sin(u * math.pi) ** 0.75 * wr * (1.0 - 0.35 * u)
                pts.append((u, w))
            pts += [(p[0], -p[1]) for p in reversed(pts)]
            ca, sa = math.cos(a), math.sin(a)
            poly = [((px + (u * ca - w * sa) * L) * ss, (py + (u * sa + w * ca) * L) * ss) for u, w in pts]
            # keep leaves inside their cell
            if min(p[0] for p in poly) < (ox + 4) * ss or max(p[0] for p in poly) > (ox + cell - 4) * ss:
                continue
            if min(p[1] for p in poly) < (oy + 4) * ss or max(p[1] for p in poly) > (oy + cell - 4) * ss:
                continue
            di.polygon(poly, fill=col + (255,))
            inner = [((px + (u * ca - w * 0.55 * sa) * L) * ss, (py + (u * sa + w * 0.55 * ca) * L) * ss) for u, w in pts if u > 0.3]
            if len(inner) > 2:
                di.polygon(inner, fill=tuple(min(255, int(v * 1.12)) for v in col) + (255,))
            hv = int(90 + 165 * i / count)
            dh.polygon(poly, fill=hv)
            rib = [((px) * ss, (py) * ss), ((px + ca * L * 0.9) * ss, (py + sa * L * 0.9) * ss)]
            di.line(rib, fill=tuple(min(255, int(v * 1.25)) for v in col) + (255,), width=max(1, int(1.2 * ss)))
    img = img.resize((S, S), Image.LANCZOS)
    hgt = hgt.resize((S, S), Image.LANCZOS)
    a = np.asarray(img, float) / 255.0
    # premultiplied-edge fix: bleed colour into transparent texels so mips stay green
    rgb = a[..., :3].copy()
    alpha = a[..., 3]
    bleed = gaussian_filter(rgb * alpha[..., None], (6, 6, 0)) / (gaussian_filter(alpha, 6)[..., None] + 1e-4)
    rgb = np.where(alpha[..., None] > 0.02, rgb / np.maximum(alpha[..., None], 1e-3), bleed)
    out = np.dstack([np.clip(rgb, 0, 1), alpha])
    Image.fromarray((out * 255).astype(np.uint8), "RGBA").save(os.path.join(ROOT, "leaf_atlas.png"))
    h = np.asarray(hgt, float) / 255.0
    h = gaussian_filter(h, 1.2)
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 3.0
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 3.0
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    thickness = np.clip(0.4 + 0.6 * (1 - h), 0, 1)
    packed = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, thickness, np.ones_like(h)])
    Image.fromarray((packed * 255).astype(np.uint8), "RGBA").save(os.path.join(ROOT, "leaf_atlas_n.png"))
    print("leaf atlas")


def noise_rgba():
    n = 512
    r = spectral(n, 2.4, 181, fmin=1, fmax=48)
    g = spectral(n, 2.0, 182, fmin=4, fmax=160)
    f1, _, _ = worley(n, 64, 183, k=2)
    b = 1 - np.clip(f1 / f1.max(), 0, 1)
    b = (b - b.min()) / np.ptp(b)
    a = spectral(n, 1.2, 184, fmin=32)
    out = np.dstack([r, g, b, a])
    Image.fromarray((out * 255).astype(np.uint8), "RGBA").save(os.path.join(ROOT, "noise_rgba.png"))
    print("noise")


def water_normal():
    n = 512
    h = spectral(n, 3.2, 191, fmin=3, fmax=120) * 0.7 + spectral(n, 2.2, 192, fmin=20, fmax=200) * 0.3
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 4.0
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 4.0
    nn = np.stack([-dx, dy, np.ones_like(h)], -1)
    nn /= np.linalg.norm(nn, axis=-1, keepdims=True)
    out = np.dstack([nn[..., 0] * 0.5 + 0.5, nn[..., 1] * 0.5 + 0.5, nn[..., 2], h])
    Image.fromarray((out * 255).astype(np.uint8), "RGBA").save(os.path.join(ROOT, "water_normal.png"))
    print("water")


if __name__ == "__main__":
    meta = []
    for i, (name, fn) in enumerate(LAYERS):
        meta.append(save_layer(i, name, *fn()))
    with open(os.path.join(SRC, "layers.json"), "w") as f:
        json.dump(meta, f, indent=1)
    open(os.path.join(SRC, ".gdignore"), "w").close()
    leaf_atlas()
    noise_rgba()
    water_normal()
