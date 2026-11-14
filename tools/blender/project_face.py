"""Paint the reference picture's face and front hair onto the AI boy's texture.

    python tools/blender/project_face.py

Reads artifacts/blender/trellis/mesh_dump.npz (rest positions, normals,
triangles and UVs of BoyBody, dumped from Blender), the cleaned generator
texture (boy_tex_clean.png) and the T-pose reference. The reference is an
orthographic front view of the same body, so each texel of a front-facing
head triangle takes the reference colour at its (x, z), blended by how
squarely it faces the front. Writes boy_tex_face.png and a registration
overlay (register.png).
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
DIR = ROOT / "artifacts" / "blender" / "trellis"


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def main() -> None:
    d = np.load(DIR / "mesh_dump.npz")
    co, vn, tl, tv, uv = d["co"], d["vn"], d["tri_loops"], d["tri_verts"], d["uv"]
    ref_rgba = np.asarray(Image.open(ROOT / "artifacts" / "blender" / "reference_tpose.png").convert("RGBA")).astype(np.float32) / 255
    alpha = ref_rgba[..., 3] > 0.5
    ys, xs = np.nonzero(alpha)
    # registration: one scale for both axes now that the mesh has the picture's proportions
    s = (ys.max() - ys.min()) / (co[:, 2].max() - co[:, 2].min())
    ox = (xs.min() + xs.max()) / 2 - (co[:, 0].min() + co[:, 0].max()) / 2 * s
    oz = ys.max() + co[:, 2].min() * s
    print("scale px/m %.1f  span check: mesh %.0f px, picture %d px" % (s, (co[:, 0].max() - co[:, 0].min()) * s, xs.max() - xs.min()))
    over = Image.open(ROOT / "artifacts" / "blender" / "reference_tpose.png").convert("RGB")
    dr = ImageDraw.Draw(over)
    for x, y, z in co[co[:, 1] < -0.02][::5]:
        dr.point((ox + x * s, oz - z * s), fill=(0, 220, 0))
    over.save(DIR / "register.png")

    tex = np.asarray(Image.open(DIR / "boy_tex_clean.png").convert("RGB")).astype(np.float32) / 255
    H, W = tex.shape[:2]
    # every texel of the head: its rest position and normal (NaN elsewhere)
    posmap = np.full((H, W, 3), np.nan, np.float32)
    nmap = np.zeros((H, W, 3), np.float32)
    tris = np.nonzero(co[tv][:, :, 2].max(1) > 0.9)[0]
    print("head triangles", len(tris))
    for t in tris:
        P = co[tv[t]]
        N = vn[tv[t]]
        U = uv[tl[t]] * np.array([W, H])
        U[:, 1] = H - U[:, 1] # image rows run down
        x0, y0 = np.floor(U.min(0)).astype(int)
        x1, y1 = np.ceil(U.max(0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, W - 1), min(y1, H - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        a, b, c = U
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-9:
            continue
        l0 = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / den
        l1 = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not inside.any():
            continue
        L = np.stack([l0[inside], l1[inside], l2[inside]], 1)
        rr = (gy[inside] - 0.5).astype(int)
        cc = (gx[inside] - 0.5).astype(int)
        posmap[rr, cc] = L @ P
        nmap[rr, cc] = L @ N
    m = ~np.isnan(posmap[..., 0])
    pos = posmap[m]
    nrm = nmap[m]
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
    out = tex.copy()
    cur = out[m]
    # 1) the face and front hair from the picture, where the surface faces the front
    w = smooth(0.5, 0.82, -nrm[:, 1]) * smooth(0.935, 0.975, pos[:, 2])
    ix = np.clip(np.round(ox + pos[:, 0] * s).astype(int), 0, ref_rgba.shape[1] - 1)
    iy = np.clip(np.round(oz - pos[:, 2] * s).astype(int), 0, ref_rgba.shape[0] - 1)
    w = w * (ref_rgba[iy, ix, 3] > 0.5)
    cur = cur * (1 - w[:, None]) + ref_rgba[iy, ix, :3] * w[:, None]
    # 2) the generator's dark sideburn streaks down the cheeks and jaw: skin
    skin = np.median(np.concatenate([ref_rgba[int(oz - 1.0 * s) - 6:int(oz - 1.0 * s) + 6, int(ox + sx_ * s) - 6:int(ox + sx_ * s) + 6, :3].reshape(-1, 3) for sx_ in (-0.05, 0.05)]), 0)
    lum = cur @ np.array([0.299, 0.587, 0.114])
    # cheeks and jaw in front of the ears (the ears sit further back, y > -0.04)
    jaw = (pos[:, 2] > 0.93) & (pos[:, 2] < 1.06) & (((np.abs(pos[:, 0]) < 0.125) & (-nrm[:, 1] > 0.1)) | ((np.abs(pos[:, 0]) < 0.15) & (pos[:, 1] < -0.04)))
    fix = jaw & (lum < 0.45)
    fw = smooth(0.45, 0.3, lum) * smooth(1.06, 1.03, pos[:, 2]) * smooth(0.15, 0.13, np.abs(pos[:, 0]))
    cur[fix] = cur[fix] * (1 - fw[fix, None]) + skin * fw[fix, None]
    out[m] = cur
    Image.fromarray((out * 255).clip(0, 255).astype(np.uint8)).save(DIR / "boy_tex_face.png")
    print("head texels", int(m.sum()), "projected", int((w > 0.01).sum()), "jaw fixed", int(fix.sum()), "skin", skin)


if __name__ == "__main__":
    main()
