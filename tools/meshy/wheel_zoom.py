"""tools/meshy/wheel_zoom.py <name> [<name> ...] — a 2048 px front-view render
(from +Z: right = +X, up = +Y) of a Meshy vehicle with a 0.02-unit grid in the
bottom half, for reading the wheel centres and radii by eye →
artifacts/meshy_assets/zoom/<name>.png."""
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets/meshy/vehicles"
TMP = ROOT / "artifacts/meshy_assets/zoom"
BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
PX = 2048
env = dict(os.environ, MESHY_PX=str(PX))
names = [a for a in sys.argv[1:] if not a.startswith("--")]
# render_sheet writes into artifacts/meshy_assets/_v_<name>_*.png: render into a copy dir by renaming after
subprocess.run([BLENDER, "-b", "--python", str(ROOT / "tools/meshy/render_sheet.py"), "--"] + [str(SRC / (n + ".glb")) for n in names],
               env=env, stdout=subprocess.DEVNULL, check=False)
for n in names:
    meta = (ROOT / "artifacts/meshy_assets" / ("_v_%s.txt" % n)).read_text().split()
    lx, ly, lz, hx, hy, hz, cx, cy, cz, size = [float(x) for x in meta]
    im = Image.open(ROOT / "artifacts/meshy_assets" / ("_v_%s_front.png" % n)).convert("RGB")
    sc = PX / size
    d = ImageDraw.Draw(im)
    import math
    x = math.floor(lx * 50) / 50
    while x <= hx:
        px = PX / 2 + (x - cx) * sc
        major = abs(x * 10 - round(x * 10)) < 1e-6
        d.line([(px, PX / 2 + (cy - ly) * sc * 0.0), (px, PX)], fill=(255, 0, 0) if major else (90, 90, 230), width=2 if major else 1)
        if major:
            d.text((px + 3, PX - 40), "%.1f" % x, fill=(200, 0, 0))
        x += 0.02
    y = math.floor(ly * 50) / 50
    while y <= cy + 0.1:
        py = PX / 2 - (y - cy) * sc
        major = abs(y * 10 - round(y * 10)) < 1e-6
        d.line([(0, py), (PX, py)], fill=(255, 0, 0) if major else (90, 200, 90), width=2 if major else 1)
        if major:
            d.text((3, py - 14), "%.1f" % y, fill=(200, 0, 0))
        y += 0.02
    big = "--full" in sys.argv
    if big:
        im.resize((PX // 2, PX // 2)).save(TMP / (n + ".png"))
    else:
        im.crop((0, PX // 2 - 300, PX, PX // 2 + 700)).resize((PX // 2, 500)).save(TMP / (n + ".png"))
    # the top view (right = +X, up = -Z) with the same grid, for widths
    top = Image.open(ROOT / "artifacts/meshy_assets" / ("_v_%s_top.png" % n)).convert("RGB")
    d2 = ImageDraw.Draw(top)
    x = math.floor(lx * 10) / 10
    while x <= hx:
        px = PX / 2 + (x - cx) * sc
        d2.line([(px, 0), (px, PX)], fill=(255, 0, 0), width=2)
        d2.text((px + 3, 4), "%.1f" % x, fill=(200, 0, 0))
        x += 0.1
    z = math.floor(lz * 50) / 50
    while z <= hz:
        py = PX / 2 + (z - cz) * sc
        major = abs(z * 10 - round(z * 10)) < 1e-6
        d2.line([(0, py), (PX, py)], fill=(255, 0, 0) if major else (90, 200, 90), width=2 if major else 1)
        if major:
            d2.text((3, py - 14), "z %.1f" % z, fill=(200, 0, 0))
        z += 0.02
    top.crop((0, PX // 2 - 500, PX, PX // 2 + 500)).resize((PX // 2, 500)).save(TMP / (n + "_top.png"))
    print("zoom", n)
