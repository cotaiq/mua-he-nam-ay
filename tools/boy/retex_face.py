"""Paint a new face (and skin tone) from a front picture onto the rigged player.

    python tools/boy/retex_face.py [--ref=artifacts/boy_v4/ref_777.png] [--glb=assets/characters/boy_ai/boy_v3.glb]

The picture must show the same character in the same framing as the one the
mesh was generated from (a FLUX Kontext edit of the T-pose picture keeps it):
the head silhouette is registered to the mesh's front silhouette (scale and
offset search), then every head texel that is seen from the front and lies in
both faces (the picture's skin region and the mesh's own, holes filled so the
eyes, brows and mouth come along) takes the picture's colour, feathered at the
edge. All other skin texels get the picture's skin tone by a Lab mean/std
transfer. The texture is written back into the GLB (geometry and rig untouched).
"""
import io
import sys
from pathlib import Path

import numpy as np
import pygltflib
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
NB = 14  # barycentric samples per triangle edge


def rgb2lab(c):
    c = c / 255.0
    c = np.where(c > 0.04045, ((c + 0.055) / 1.055) ** 2.4, c / 12.92)
    M = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]])
    xyz = c @ M.T / np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def lab2rgb(lab):
    fy = (lab[..., 0] + 16) / 116
    fx = fy + lab[..., 1] / 500
    fz = fy - lab[..., 2] / 200
    f = np.stack([fx, fy, fz], -1)
    xyz = np.where(f ** 3 > 0.008856, f ** 3, (f - 16 / 116) / 7.787) * np.array([0.95047, 1.0, 1.08883])
    M = np.array([[3.2406, -1.5372, -0.4986], [-0.9689, 1.8758, 0.0415], [0.0557, -0.2040, 1.0570]])
    c = xyz @ M.T
    c = np.where(c > 0.0031308, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055, 12.92 * c)
    return np.clip(c * 255, 0, 255)


def skin_mask(rgb):
    r, g, b = rgb[..., 0].astype(float), rgb[..., 1].astype(float), rgb[..., 2].astype(float)
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    return (r > 95) & (r > g) & (g > b * 0.9) & (mx - mn > 18) & (r - b > 25) & (mx > 110)


def flatten_eyes(P, N, I, centres, radius=0.024, iters=40):
    """Smooth the eye bulges of the generated head (the painted eyes are
    smaller, so the old bulge shades as bags under the new ones). Only
    front-facing vertices within `radius` (xy) of each eye centre move."""
    key = np.round(P / 1e-5).astype(np.int64)
    _, weld = np.unique(key, axis=0, return_inverse=True)
    weld = weld.reshape(-1)
    nw = weld.max() + 1
    Pw = np.zeros((nw, 3))
    Pw[weld] = P
    tri = weld[I]
    edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
    w = np.zeros(nw)
    for c in centres:
        d = np.hypot(Pw[:, 0] - c[0], Pw[:, 1] - c[1])
        w = np.maximum(w, np.clip(1.0 - d / radius, 0, 1) ** 0.7)
    w *= Pw[:, 2] > 0.08  # the face, not the back of the head
    deg = np.bincount(edges.reshape(-1), minlength=nw)[:, None]
    for _ in range(iters):
        acc_p = np.zeros_like(Pw)
        np.add.at(acc_p, edges[:, 0], Pw[edges[:, 1]])
        np.add.at(acc_p, edges[:, 1], Pw[edges[:, 0]])
        avg = acc_p / np.maximum(deg, 1)
        Pw = Pw + (avg - Pw) * (0.5 * w)[:, None]
    moved = w > 0
    # area-weighted normals on the welded mesh, written back where it moved
    fn = np.cross(Pw[tri[:, 1]] - Pw[tri[:, 0]], Pw[tri[:, 2]] - Pw[tri[:, 0]])
    vn = np.zeros_like(Pw)
    for k in range(3):
        np.add.at(vn, tri[:, k], fn)
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
    P2, N2 = P.copy(), N.copy()
    mv = moved[weld]
    P2[mv] = Pw[weld][mv]
    N2[mv] = vn[weld][mv]
    print("eye bulges smoothed: %d vertices" % mv.sum())
    return P2, N2


def main():
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    ref_path = ROOT / opts.get("ref", "artifacts/boy_v4/ref_777.png")
    glb_path = ROOT / opts.get("glb", "assets/characters/boy_ai/boy_v3.glb")
    out_path = ROOT / opts.get("out", str(glb_path.relative_to(ROOT)))
    dbg = ROOT / "artifacts/boy_v4"

    g, blob = load(str(glb_path))
    pr = g.meshes[0].primitives[0]
    P = acc(g, blob, pr.attributes.POSITION)
    N = acc(g, blob, pr.attributes.NORMAL)
    UV = acc(g, blob, pr.attributes.TEXCOORD_0)
    I = acc(g, blob, pr.indices).reshape(-1, 3)
    tex_i = g.textures[g.materials[0].pbrMetallicRoughness.baseColorTexture.index]
    src = tex_i.source if tex_i.source is not None else tex_i.extensions["EXT_texture_webp"]["source"]
    bv = g.bufferViews[g.images[src].bufferView]
    tex_img = Image.open(io.BytesIO(blob[bv.byteOffset: bv.byteOffset + bv.byteLength]))
    tex_mode = tex_img.mode
    tex = np.asarray(tex_img.convert("RGB")).astype(float)
    TH, TW = tex.shape[:2]

    ref = np.asarray(Image.open(ref_path).convert("RGB")).astype(float)
    RH, RW = ref.shape[:2]
    m = ref.sum(2) > 60
    lab_, n = ndimage.label(m)
    m = lab_ == 1 + np.argmax(ndimage.sum(m, lab_, range(1, n + 1)))
    m = ndimage.binary_fill_holes(m)

    # --- register the head silhouettes (mesh front mask at 1 px = 1 mm)
    mesh_mask = Image.new("L", (1000, 1400), 0)
    d = ImageDraw.Draw(mesh_mask)
    for t in P[I]:
        d.polygon([(500 + v[0] * 1000, 1350 - v[1] * 1000) for v in t], fill=255)
    mesh = np.asarray(mesh_mask) > 0
    ys, xs = np.nonzero(m)
    ybot, cx = ys.max(), (xs.min() + xs.max()) / 2
    s0 = (ybot - ys.min()) / 1300.0
    band = int(0.45 * RH)
    vv, uu = np.mgrid[0:band, 0:RW]
    best = None
    for s in np.linspace(s0 * 0.92, s0 * 1.1, 19):
        for dx in range(-24, 25, 2):
            for dy in range(-24, 25, 2):
                my_f = (vv - ybot - dy) / s + 1350
                mx = np.round((uu - cx - dx) / s + 500).astype(int)
                my = np.round(my_f).astype(int)
                ok = (mx >= 0) & (mx < 1000) & (my >= 0) & (my < 1400)
                A = np.zeros_like(ok)
                A[ok] = mesh[my[ok], mx[ok]]
                A &= my_f < 430
                B = m[:band] & (my_f < 430)
                iou = (A & B).sum() / max((A | B).sum(), 1)
                if best is None or iou > best[0]:
                    best = (iou, s, cx + dx, ybot + dy)
    iou, s, ox, oy = best
    print("head registration IoU %.3f  scale %.4f px/mm" % (iou, s))

    def to_img(p):
        return p[..., 0] * 1000 * s + ox, -p[..., 1] * 1000 * s + oy

    # --- the eyes in the picture -> flatten the mesh's own (bigger) eye bulges
    flat_eyes = opts.get("flatten_eyes", "1") != "0"
    if flat_eyes:
        sk = skin_mask(ref) & m
        sk[int(0.33 * RH):] = False
        lb, nb_ = ndimage.label(sk)
        face = ndimage.binary_fill_holes(lb == 1 + np.argmax(ndimage.sum(sk, lb, range(1, nb_ + 1))))
        fy0, fy1 = np.nonzero(face)[0].min(), np.nonzero(face)[0].max()
        dark = face & ~sk & (ref.sum(2) < 200)
        dark[int(fy0 + 0.62 * (fy1 - fy0)):] = False  # not the mouth
        lb, nb_ = ndimage.label(dark)
        sizes = ndimage.sum(dark, lb, range(1, nb_ + 1))
        blobs = [ndimage.center_of_mass(dark, lb, i + 1) for i in np.argsort(-sizes)[:4]]
        # the irises: the two biggest blobs at about the same height, side by side
        best_pair = None
        for i in range(len(blobs)):
            for j in range(i + 1, len(blobs)):
                (y1, x1), (y2, x2) = blobs[i], blobs[j]
                if abs(y1 - y2) < 12 and abs(x1 - x2) > 40:
                    best_pair = (blobs[i], blobs[j])
                    break
            if best_pair:
                break
        if best_pair:
            centres = [((x - ox) / (1000 * s), (oy - y) / (1000 * s)) for y, x in best_pair]
            print("eyes at", [tuple(round(v, 3) for v in c) for c in centres])
            P, N = flatten_eyes(P, N, I, centres)
        else:
            print("eyes not found; bulges kept")
            flat_eyes = False

    # --- dense samples on head triangles
    cen = P[I].mean(1)
    head = I[cen[:, 1] > 0.88]
    a, b = np.meshgrid(np.arange(NB + 1), np.arange(NB + 1))
    keep = a + b <= NB
    w1, w2 = a[keep] / NB, b[keep] / NB
    W = np.stack([1 - w1 - w2, w1, w2], 1)  # S x 3
    pts = np.einsum("sk,tkc->tsc", W, P[head]).reshape(-1, 3)
    nrm = np.einsum("sk,tkc->tsc", W, N[head]).reshape(-1, 3)
    uvs = np.einsum("sk,tkc->tsc", W, UV[head]).reshape(-1, 2)
    iu, iv = to_img(pts)
    pu, pv = np.round(iu).astype(int), np.round(iv).astype(int)
    tu = np.clip((uvs[:, 0] * TW).astype(int), 0, TW - 1)
    tv = np.clip((uvs[:, 1] * TH).astype(int), 0, TH - 1)
    inb = (pu >= 0) & (pu < RW) & (pv >= 0) & (pv < RH)

    # z-buffer from the front
    zbuf = np.full((RH, RW), -9.0)
    np.maximum.at(zbuf, (pv[inb], pu[inb]), pts[inb, 2])
    vis = np.zeros(len(pts), bool)
    vis[inb] = pts[inb, 2] >= zbuf[pv[inb], pu[inb]] - 0.004
    # the mesh's own front picture (for its face region)
    front = np.zeros((RH, RW, 3))
    sel = vis & inb
    order = np.nonzero(sel)[0]
    order = order[np.argsort(pts[order, 2])]  # nearest written last
    front[pv[order], pu[order]] = tex[tv[order], tu[order]]
    filled = zbuf > -9
    front_mask = ndimage.binary_closing(filled, iterations=2)
    front = np.where(filled[..., None], front, ndimage.grey_dilation(front, size=(3, 3, 1)))
    Image.fromarray(front.astype(np.uint8)).save(dbg / "mesh_front_tex.png")

    def face_region(rgb, msk):
        sk = skin_mask(rgb) & msk
        sk[int(0.33 * RH):] = False  # head only
        sk = ndimage.binary_opening(sk, iterations=1)
        lab2, n2 = ndimage.label(sk)
        if n2 == 0:
            return sk
        # the face is the biggest skin blob in the head
        sk = lab2 == 1 + np.argmax(ndimage.sum(sk, lab2, range(1, n2 + 1)))
        sk = ndimage.binary_closing(sk, iterations=8)
        return ndimage.binary_fill_holes(sk)

    face_ref = face_region(ref, m)
    face_mesh = face_region(front, front_mask)
    region = ndimage.binary_erosion(face_ref & face_mesh, iterations=6)
    edge_dist = ndimage.distance_transform_edt(region)
    feather = np.clip(edge_dist / 18.0, 0, 1)
    dbg_img = (ref * 0.5).astype(np.uint8)
    dbg_img[face_ref] = [255, 0, 0]
    dbg_img[face_mesh & ~face_ref] = [0, 0, 255]
    dbg_img[region] = [255, 255, 0]
    Image.fromarray(dbg_img[: int(0.4 * RH)]).save(dbg / "face_regions.png")
    print("face px: ref %d mesh %d both %d" % (face_ref.sum(), face_mesh.sum(), region.sum()))

    # --- skin tone transfer for all skin texels (before the face paint)
    tex_lab = rgb2lab(tex)
    # skin in the generated texture, shaded parts too (not hair, cloth, scarf)
    tskin = (tex_lab[..., 1] > 6) & (tex_lab[..., 2] > 8) & (tex_lab[..., 0] > 22) & (tex_lab[..., 1] < 45)
    rskin = skin_mask(ref) & face_ref
    ref_lab = rgb2lab(ref[rskin])
    src_lab = tex_lab[tskin]
    mu_s, sd_s = src_lab.mean(0), src_lab.std(0) + 1e-6
    mu_r, sd_r = ref_lab.mean(0), ref_lab.std(0) + 1e-6
    print("skin Lab: mesh", mu_s.round(1), "picture", mu_r.round(1))
    new_lab = (tex_lab - mu_s) / sd_s * sd_r + mu_r
    soft = ndimage.gaussian_filter(tskin.astype(float), 1.5)
    out = tex * (1 - soft[..., None]) + lab2rgb(new_lab) * soft[..., None]

    # --- project the face
    # only the front of the face: oblique surfaces smear the picture into streaks
    nz = nrm[:, 2] / np.maximum(np.linalg.norm(nrm, axis=1), 1e-6)
    # deep inside the face (eyes, nose, mouth) the sockets may turn away more
    cpv, cpu = np.clip(pv, 0, RH - 1), np.clip(pu, 0, RW - 1)
    thr = 0.45 - 0.35 * np.clip((edge_dist[cpv, cpu] - 15) / 15, 0, 1)
    # ...and texels the eyeball bulge hides from the front (socket rims) still take
    # the picture there, as long as they lie close behind the front surface
    near = inb & (pts[:, 2] >= zbuf[cpv, cpu] - 0.03) & (edge_dist[cpv, cpu] > 20)
    face_on = (sel | near) & (nz > thr) & region[cpv, cpu]
    fw = feather[pv[face_on], pu[face_on]] * np.clip((nz[face_on] - thr[face_on]) / 0.3, 0, 1)
    # bilinear sample of the picture
    x, y = iu[face_on], iv[face_on]
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = (x - x0)[:, None], (y - y0)[:, None]
    x1, y1 = np.clip(x0 + 1, 0, RW - 1), np.clip(y0 + 1, 0, RH - 1)
    col = (ref[y0, x0] * (1 - fx) * (1 - fy) + ref[y0, x1] * fx * (1 - fy)
           + ref[y1, x0] * (1 - fx) * fy + ref[y1, x1] * fx * fy)
    acc_c = np.zeros((TH, TW, 3))
    acc_w = np.zeros((TH, TW))
    np.add.at(acc_c, (tv[face_on], tu[face_on]), col * fw[:, None])
    np.add.at(acc_w, (tv[face_on], tu[face_on]), fw)
    cnt = np.zeros((TH, TW))
    np.add.at(cnt, (tv[face_on], tu[face_on]), 1)
    hit = cnt > 0
    wavg = np.where(hit, acc_w / np.maximum(cnt, 1), 0)
    cavg = np.where(hit[..., None], acc_c / np.maximum(acc_w, 1e-6)[..., None], 0)
    # close one-texel gaps inside painted islands
    for _ in range(2):
        grow = ndimage.binary_dilation(hit) & ~hit
        if not grow.any():
            break
        cs = np.stack([ndimage.uniform_filter(cavg[..., k] * hit, 3) for k in range(3)], -1)
        ws = ndimage.uniform_filter(hit.astype(float), 3)
        cavg[grow] = cs[grow] / np.maximum(ws[grow], 1e-6)[:, None]
        wavg[grow] = ndimage.uniform_filter(wavg, 3)[grow] / np.maximum(ws[grow], 1e-6)
        hit = hit | grow
    out = out * (1 - wavg[..., None]) + cavg * wavg[..., None]
    print("face texels painted:", int(hit.sum()))

    res = Image.fromarray(out.astype(np.uint8))
    if tex_mode == "RGBA":
        res = res.convert("RGBA")
    res.save(dbg / "tex_new.png")
    buf = io.BytesIO()
    res.save(buf, "WEBP", quality=92)
    data = buf.getvalue()

    # write the texture back: rebuild the blob with the image's bufferView replaced
    old = bytes(blob)
    repl = {g.images[src].bufferView: data}
    if flat_eyes:
        repl[g.accessors[pr.attributes.POSITION].bufferView] = P.astype(np.float32).tobytes()
        repl[g.accessors[pr.attributes.NORMAL].bufferView] = N.astype(np.float32).tobytes()
        g.accessors[pr.attributes.POSITION].min = P.min(0).tolist()
        g.accessors[pr.attributes.POSITION].max = P.max(0).tolist()
    views = []
    for k, v in enumerate(g.bufferViews):
        views.append(repl.get(k, old[(v.byteOffset or 0): (v.byteOffset or 0) + v.byteLength]))
    nb = bytearray()
    for k, chunk in enumerate(views):
        while len(nb) % 4:
            nb.append(0)
        g.bufferViews[k].byteOffset = len(nb)
        g.bufferViews[k].byteLength = len(chunk)
        nb.extend(chunk)
    g.buffers[0].byteLength = len(nb)
    g.set_binary_blob(bytes(nb))
    g.save_binary(str(out_path))
    print("wrote", out_path, out_path.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
