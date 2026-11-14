"""tools/meshy/patch_texture.py <glb> <x0,y0,x1,y1> [...] — paints rectangles of a
Meshy glb's base-colour texture over with the colour around them (a brand name
or logo the generator printed on a product: the repo is public, original
designs only) and writes the glb back in place, the old one kept as
<glb>.orig. Rectangles are in texture pixels; find them with
tools/meshy/patch_texture.py <glb> --dump (writes the texture next to
artifacts/meshy_assets/zoom/)."""
import io
import shutil
import sys
from pathlib import Path

import numpy as np
import pygltflib
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]


def main():
    path = Path(sys.argv[1])
    g = pygltflib.GLTF2().load(str(path))
    blob = bytearray(g.binary_blob())
    mat = g.materials[0]
    ti = mat.pbrMetallicRoughness.baseColorTexture.index
    img_i = g.textures[ti].source
    img = g.images[img_i]
    bv = g.bufferViews[img.bufferView]
    data = bytes(blob[bv.byteOffset:bv.byteOffset + bv.byteLength])
    im = Image.open(io.BytesIO(data)).convert("RGB")
    if "--dump" in sys.argv:
        out = ROOT / "artifacts/meshy_assets/zoom" / (path.stem + "_tex.png")
        im.save(out)
        print(out, im.size)
        return
    a = np.array(im).astype(np.float32)
    for r in sys.argv[2:]:
        x0, y0, x1, y1 = [int(v) for v in r.split(",")]
        # the colour round the rectangle (a 6 px ring), median per channel
        ring = np.concatenate([a[max(0, y0 - 6):y0, x0:x1].reshape(-1, 3), a[y1:y1 + 6, x0:x1].reshape(-1, 3),
                               a[y0:y1, max(0, x0 - 6):x0].reshape(-1, 3), a[y0:y1, x1:x1 + 6].reshape(-1, 3)])
        c = np.median(ring, axis=0)
        a[y0:y1, x0:x1] = c
        # a little noise so the patch is not a flat swatch
        a[y0:y1, x0:x1] += np.random.default_rng(1).normal(0.0, 3.0, a[y0:y1, x0:x1].shape)
    out = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    buf = io.BytesIO()
    out.save(buf, "JPEG" if (img.mimeType or "").endswith("jpeg") else "PNG", quality=95)
    new = buf.getvalue()
    # rebuild the binary chunk with the image's view resized, every later view moved
    views = sorted(range(len(g.bufferViews)), key=lambda i: g.bufferViews[i].byteOffset or 0)
    out_blob = bytearray()
    for i in views:
        v = g.bufferViews[i]
        chunk = new if i == img.bufferView else bytes(blob[(v.byteOffset or 0):(v.byteOffset or 0) + v.byteLength])
        while len(out_blob) % 4:
            out_blob.append(0)
        v.byteOffset = len(out_blob)
        v.byteLength = len(chunk)
        out_blob += chunk
    while len(out_blob) % 4:
        out_blob.append(0)
    g.buffers[0].byteLength = len(out_blob)
    g.set_binary_blob(bytes(out_blob))
    orig = path.with_suffix(".glb.orig")
    if not orig.exists():
        shutil.copy(path, orig)
    g.save_binary(str(path))
    print("patched", path, len(sys.argv) - 2, "rects")


if __name__ == "__main__":
    main()
