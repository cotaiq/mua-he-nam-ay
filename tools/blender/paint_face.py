# The boy's face as a clean decal (eyes, brows, nose, mouth, blush) drawn at 2048 px, each feature placed
# where it sits in the turnaround's front view (positions measured on artifacts/blender/views/front.png in
# model metres: +x = image right = the boy's left, z up). build_boy2.py maps it onto the head from the front.
#   python tools/blender/paint_face.py   -> artifacts/blender/boy2_face.png
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = r"D:\game\artifacts\blender\boy2_face.png"
X0, X1, Z0, Z1 = -0.13, 0.13, 0.89, 1.15  # the decal's frame (build_boy2.py FACE_BOX)
S = 4096  # drawn at 2x, saved at 2048
K = S / (X1 - X0)


def P(x, z):
    return ((x - X0) * K, (Z1 - z) * K)


def blank():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def blob(cx, cz, sx, sz, colour, alpha):
    """A soft gaussian spot (blush, shading)."""
    xs = X0 + (np.arange(S) + 0.5) / K
    zs = Z1 - (np.arange(S) + 0.5) / K
    gx = np.exp(-0.5 * ((xs - cx) / sx) ** 2)
    gz = np.exp(-0.5 * ((zs - cz) / sz) ** 2)
    a = np.outer(gz, gx) * alpha
    arr = np.zeros((S, S, 4), np.uint8)
    arr[..., :3] = colour
    arr[..., 3] = np.clip(a * 255, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")


def stroke(pts, widths, colour):
    """A filled ribbon along a polyline with a width per point (tapered strokes)."""
    pts = np.array(pts, float)
    left, right = [], []
    for i in range(len(pts)):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        d = b - a
        d /= max(np.linalg.norm(d), 1e-9)
        n = np.array([-d[1], d[0]])
        left.append(pts[i] + n * widths[i] / 2)
        right.append(pts[i] - n * widths[i] / 2)
    poly = [P(*p) for p in left + right[::-1]]
    im = blank()
    ImageDraw.Draw(im).polygon(poly, fill=colour)
    return im


def eye(side):
    """side -1: the eye on the image left (the boy's right), +1: image right."""
    layers = []
    inner, outer = 0.036 * side, 0.088 * side
    xs = np.linspace(0, 1, 60)

    def lid(t, up):
        x = inner + (outer - inner) * t
        zc = 1.018 + 0.007 * t
        h = (0.0235 * np.sin(np.pi * np.clip(t, 0, 1)) ** 0.75) if up else (-0.0185 * np.sin(np.pi * np.clip(t, 0, 1)) ** 0.95)
        return x, zc + h

    upper = [lid(t, True) for t in xs]
    lower = [lid(t, False) for t in xs]
    shape = [P(*p) for p in upper + lower[::-1]]
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(shape, fill=255)
    # the white, a little shaded under the upper lid
    zs = Z1 - (np.arange(S) + 0.5) / K
    shade = np.clip((zs - 1.012) / 0.03, 0, 1)
    white = np.zeros((S, S, 4), np.uint8)
    rows = (np.array([252, 250, 250])[None, :] * (1 - shade[:, None] * 0.12)).astype(np.uint8)
    white[..., :3] = rows[:, None, :]
    white[..., 3] = np.array(mask)
    layers.append(Image.fromarray(white, "RGBA"))
    # the iris: dark rim, warm brown inside, lighter below; the pupil; clipped to the eye
    icx, icz, ir = 0.056 * side, 1.0195, 0.0190
    # computed in a window round the iris only
    u0, v0 = P(icx - ir * 1.1, icz + ir * 1.1)
    u0, v0 = int(u0), int(v0)
    n = int(ir * 2.2 * K) + 2
    xg = X0 + (np.arange(u0, u0 + n) + 0.5) / K
    zg = Z1 - (np.arange(v0, v0 + n) + 0.5) / K
    dx = xg[None, :] - icx
    dz = zg[:, None] - icz
    r = np.sqrt(dx ** 2 + dz ** 2) / ir
    rim = np.array([46, 24, 16], float)
    mid = np.array([112, 62, 38], float)
    low = np.array([176, 110, 70], float)
    lowness = np.clip(-dz / ir, 0, 1)
    col = mid[None, None, :] * (1 - lowness[..., None]) + low[None, None, :] * lowness[..., None]
    col = col * (1 - np.clip((r[..., None] - 0.72) / 0.28, 0, 1)) + rim * np.clip((r[..., None] - 0.72) / 0.28, 0, 1)
    pupil = np.clip((0.50 - r) / 0.04, 0, 1)[..., None]
    col = col * (1 - pupil) + np.array([16, 9, 8]) * pupil
    a = np.clip((1.0 - r) * ir * K / 1.5, 0, 1) * (np.array(mask)[v0:v0 + n, u0:u0 + n] / 255.0)
    iris = np.zeros((S, S, 4), np.uint8)
    iris[v0:v0 + n, u0:u0 + n, :3] = np.clip(col, 0, 255).astype(np.uint8)
    iris[v0:v0 + n, u0:u0 + n, 3] = (a * 255).astype(np.uint8)
    layers.append(Image.fromarray(iris, "RGBA"))
    # the upper lid's shadow on the eye
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([P(*p) for p in upper] + [P(x, z - 0.006) for (x, z) in upper[::-1]], fill=(60, 30, 25, 90))
    sh = sh.filter(ImageFilter.GaussianBlur(14))
    sha = np.array(sh)
    sha[..., 3] = (sha[..., 3] * (np.array(mask) / 255.0)).astype(np.uint8)
    layers.append(Image.fromarray(sha, "RGBA"))
    # highlights
    hl = blank()
    d = ImageDraw.Draw(hl)
    for (ox, oz, rr, al) in ((-0.0062, 0.0068, 0.0050, 255), (0.0060, -0.0058, 0.0022, 230)):
        c = P(icx + ox, icz + oz)
        d.ellipse([c[0] - rr * K, c[1] - rr * K, c[0] + rr * K, c[1] + rr * K], fill=(255, 255, 255, al))
    layers.append(hl)
    # the upper lash line, heavier at the outer corner, a small flick past it
    ts = np.linspace(0.03, 1.0, 50)
    pts = [lid(t, True) for t in ts]
    pts = [(x, z + 0.0012) for (x, z) in pts]
    w = [0.0024 + 0.0040 * float(np.sin(np.pi * min(t * 0.62 + 0.05, 1.0))) for t in ts]
    layers.append(stroke(pts, w, (34, 20, 18, 255)))
    # the lower lash line (thin, darker at the outer end) and the eyelid crease above
    ts = np.linspace(0.12, 1.0, 40)
    pts = [lid(t, False) for t in ts]
    pts = [(x, z - 0.0006) for (x, z) in pts]
    layers.append(stroke(pts, [0.0007 + 0.0011 * float(t) for t in ts], (96, 58, 48, 215)))
    ts = np.linspace(0.18, 0.96, 40)
    pts = [lid(t, True) for t in ts]
    pts = [(x, z + 0.0085 - 0.002 * float(t)) for (x, z), t in zip(pts, ts)]
    layers.append(stroke(pts, [0.0010] * len(ts), (165, 105, 90, 130)))
    return layers


def brow(side):
    # inner end low and thick, peak at a third, tapering to the outer end
    ts = np.linspace(0, 1, 40)
    xs = 0.024 * side + (0.104 - 0.024) * side * ts
    zs = 1.0555 + 0.0150 * np.sin(np.pi * np.clip(ts * 0.80 + 0.06, 0, 1)) ** 0.8 - 0.006 * ts
    w = 0.0105 * (1 - ts) ** 0.55 * 0.8 + 0.0022
    im = stroke(list(zip(xs, zs)), list(w), (52, 32, 28, 255))
    d = ImageDraw.Draw(im)
    for i in (0, -1):  # round ends
        c = P(xs[i], zs[i])
        rr = w[i] / 2 * K
        d.ellipse([c[0] - rr, c[1] - rr, c[0] + rr, c[1] + rr], fill=(52, 32, 28, 255))
    return im


def draw():
    out = blank()
    for x in (-0.074, 0.074):
        out.alpha_composite(blob(x, 0.982, 0.020, 0.011, (250, 135, 125), 0.26))
    # nose: shade on the sides of the tip, two small nostrils, a light on the tip
    for x in (-0.011, 0.011):
        out.alpha_composite(blob(x, 0.975, 0.0045, 0.0055, (200, 115, 95), 0.50))
        out.alpha_composite(blob(x * 0.66, 0.9702, 0.0026, 0.0015, (110, 55, 48), 0.85))
    out.alpha_composite(blob(0.0, 0.9680, 0.0085, 0.0024, (195, 110, 92), 0.55))
    out.alpha_composite(blob(0.0, 0.978, 0.0045, 0.0040, (255, 232, 215), 0.35))
    # mouth (the geometry's mouth line is at z 0.9525): pink lips, a soft line, a light on the lower lip
    up = blank()
    ts = np.linspace(-1, 1, 41)
    top = [(0.0255 * t, 0.9525 + 0.0046 * (1 - abs(t) ** 1.6) - 0.0010 * np.exp(-(t / 0.18) ** 2)) for t in ts]
    mid = [(0.0255 * t, 0.9525 + 0.0010 * (1 - t * t)) for t in ts[::-1]]
    ImageDraw.Draw(up).polygon([P(*p) for p in top + mid], fill=(212, 118, 110, 225))
    out.alpha_composite(up.filter(ImageFilter.GaussianBlur(6)))
    lo = blank()
    bot = [(0.0200 * t, 0.9525 - 0.0072 * (1 - abs(t) ** 2.2)) for t in ts]
    mid2 = [(0.0200 * t, 0.9525 + 0.0008 * (1 - t * t)) for t in ts[::-1]]
    ImageDraw.Draw(lo).polygon([P(*p) for p in bot + mid2], fill=(228, 140, 130, 215))
    out.alpha_composite(lo.filter(ImageFilter.GaussianBlur(10)))
    out.alpha_composite(blob(0.0, 0.9488, 0.0060, 0.0014, (255, 220, 210), 0.45))
    mx = 0.0265 * ts
    mz = 0.9528 + 0.0006 * (1 - ts * ts) + 0.0016 * ts ** 4
    out.alpha_composite(stroke(list(zip(mx, mz)), list(0.0006 + 0.0009 * (1 - np.abs(ts)) ** 0.5), (165, 85, 80, 235)))
    for side in (-1, 1):
        for layer in eye(side):
            out.alpha_composite(layer)
        out.alpha_composite(brow(side))
    out = out.resize((S // 2, S // 2), Image.LANCZOS)
    out.save(OUT)
    # a check on a skin background
    chk = Image.new("RGBA", out.size, (246, 204, 184, 255))
    chk.alpha_composite(out)
    chk.convert("RGB").save(OUT.replace(".png", "_check.png"))
    print("wrote", OUT)


draw()
