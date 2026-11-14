"""tools/meshy/make_sheets.py [group|name ...] — renders the three views of each
Meshy glb in Blender (tools/meshy/render_sheet.py) and lays them out with a
metre grid in Godot axes → artifacts/meshy_assets/sheet_<name>.png.

Panels: SIDE seen from +X (horizontal = Godot -Z ... +Z left to right is
reversed: right of the panel = -Z), TOP seen from +Y (right = +X, down = +Z),
FRONT seen from +Z (right = +X). Grid every 0.5 m, labelled every 1 m, in the
glb's own units (Meshy models come about 1-2 units long, so read lengths as
ratios and scale in fit.json).
"""
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts/meshy_assets"
SRC = ROOT / "assets/meshy"
BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
PX = 640


def glbs(picks):
    out = []
    for g in sorted(SRC.iterdir()) if SRC.exists() else []:
        if not g.is_dir():
            continue
        for f in sorted(g.glob("*.glb")):
            if not picks or g.name in picks or f.stem in picks:
                out.append(f)
    return out


def grid(img, u0, v0, scale, size, hlabel, vlabel, flip_h=False):
    """Draws metre lines on a panel. (u0, v0) = the world coordinates at the panel's
    centre along its horizontal / vertical axes; scale = panel px per unit."""
    d = ImageDraw.Draw(img)
    font = ImageFont.load_default()
    half = size / 2.0
    step = 0.5 if size < 12 else 1.0
    lab_every = 1.0 if size < 12 else 5.0
    import math
    for axis in ("h", "v"):
        c = u0 if axis == "h" else v0
        a = math.floor((c - half) / step) * step
        while a <= c + half:
            off = (a - c) * scale
            if axis == "h":
                x = PX / 2 + (-off if flip_h else off)
                d.line([(x, 0), (x, PX)], fill=(255, 0, 0) if abs(a) < 1e-6 else (120, 120, 200), width=1)
                if abs(a / lab_every - round(a / lab_every)) < 1e-6:
                    d.text((x + 2, PX - 12), "%g" % a, fill=(0, 0, 160), font=font)
            else:
                y = PX / 2 - off
                d.line([(0, y), (PX, y)], fill=(255, 0, 0) if abs(a) < 1e-6 else (120, 200, 120), width=1)
                if abs(a / lab_every - round(a / lab_every)) < 1e-6:
                    d.text((2, y - 12), "%g" % a, fill=(0, 120, 0), font=font)
            a += step
    d.text((4, 4), hlabel + "  |  " + vlabel, fill=(0, 0, 0), font=font)


def main():
    files = glbs(sys.argv[1:])
    todo = [f for f in files if not (OUT / ("sheet_%s.png" % f.stem)).exists()]
    if todo:
        subprocess.run([BLENDER, "-b", "--python", str(ROOT / "tools/meshy/render_sheet.py"), "--"] + [str(f) for f in todo],
                       check=False, stdout=subprocess.DEVNULL)
    for f in files:
        n = f.stem
        meta = OUT / ("_v_%s.txt" % n)
        if not meta.exists():
            print("no render for", n)
            continue
        lx, ly, lz, hx, hy, hz, cx, cy, cz, size = [float(v) for v in meta.read_text().split()]
        scale = PX / size
        sheet = Image.new("RGB", (PX * 3, PX + 24), (255, 255, 255))
        side = Image.open(OUT / ("_v_%s_side.png" % n)).convert("RGB")
        top = Image.open(OUT / ("_v_%s_top.png" % n)).convert("RGB")
        front = Image.open(OUT / ("_v_%s_front.png" % n)).convert("RGB")
        # side from +X: panel right = Godot -Z, up = +Y
        grid(side, cz, cy, scale, size, "SIDE from +X: right = -Z", "up = +Y", flip_h=True)
        # top from +Y: right = +X, down = +Z  (vertical axis drawn with up = -Z)
        grid(top, cx, -cz, scale, size, "TOP from +Y: right = +X", "up = -Z (labels are -Z)")
        grid(front, cx, cy, scale, size, "FRONT from +Z: right = +X", "up = +Y")
        sheet.paste(side, (0, 24))
        sheet.paste(top, (PX, 24))
        sheet.paste(front, (PX * 2, 24))
        d = ImageDraw.Draw(sheet)
        d.text((6, 6), "%s  bbox X %.2f..%.2f  Y %.2f..%.2f  Z %.2f..%.2f" % (n, lx, hx, ly, hy, lz, hz), fill=(0, 0, 0))
        sheet.save(OUT / ("sheet_%s.png" % n))
        print("sheet", n, "X %.2f..%.2f Y %.2f..%.2f Z %.2f..%.2f" % (lx, hx, ly, hy, lz, hz))


if __name__ == "__main__":
    main()
