"""tools/meshy/make_lods.py [group|name ...] [--force] — distance LODs for the
Meshy models: assets/meshy/<group>/lod/<name>_l1.glb (about 50 % of the
triangles, a 512 px texture) and _l2.glb (a ~3 % voxel proxy, 256 px), each
with its <name>_l<i>.png.

Two steps, no window:
  1. tools/meshy/SimplifyShapes.gd (Godot headless): the welded shape
     simplified by meshoptimizer for L1 (Blender's collapse caved the roofs and
     porches in) → artifacts/meshy_assets/shapes/<name>_l1.glb;
  2. tools/meshy/blender_lods.py (Blender -b): the full model's normals and a
     colour bake onto UVs of their own (see there for why).
Godot's own LOD pass gives up on these meshes (their UV atlas splits almost
every vertex), so without these every copy was drawn at full detail. Skips
models whose LODs exist unless --force. Run `godot --headless --import` after.
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets/meshy"
SHAPES = ROOT / "artifacts/meshy_assets/shapes"
BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
GODOT = r"C:\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
GROUPS = ["town", "village", "home", "school", "vehicles"]
# L1 (45-70 m on): Godot's simplifier at about half the triangles, a 512 px
# bake; L2 (120-205 m on, where thousands of town houses are drawn): a voxel
# proxy of ~3 % (never under 300 triangles), a 256 px bake. A 25 % L2 put the
# city at ~10 M drawn triangles against ~1.5 M with the old budgets.
L1_SHARE, L1_PX = 0.5, 512
L2_VOX = "vox:0.012:0.03:300:256"
IMPORT_STUB = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
mipmaps/generate=true
detect_3d/compress_to=0
"""


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    force = "--force" in sys.argv
    todo = []
    for g in sorted(SRC.iterdir()):
        if not g.is_dir() or g.name not in GROUPS:
            continue
        for f in sorted(g.glob("*.glb")):
            if args and g.name not in args and f.stem not in args:
                continue
            if not force and (g / "lod" / ("%s_l2.glb" % f.stem)).exists():
                continue
            todo.append(f)
    if not todo:
        print("nothing to do")
        return
    cmd = [GODOT, "--headless", "--path", str(ROOT), "--script", "res://tools/meshy/SimplifyShapes.gd", "--"]
    for i, f in enumerate(todo):
        if i:
            cmd.append("--")
        cmd += [str(f), str(SHAPES), str(L1_SHARE)]
    out = subprocess.run(cmd, capture_output=True, text=True)
    for line in out.stdout.splitlines():
        if line.startswith("SIMPLIFY"):
            print(line)
    cmd = [BLENDER, "-b", "--python", str(ROOT / "tools/meshy/blender_lods.py"), "--"]
    for i, f in enumerate(todo):
        if i:
            cmd.append("--")
        cmd += [str(f), str(f.parent / "lod")]
        cmd += ["%s:%d" % (SHAPES / ("%s_l1.glb" % f.stem), L1_PX), L2_VOX]
    out = subprocess.run(cmd, capture_output=True, text=True)
    for line in out.stdout.splitlines():
        if line.startswith("LOD "):
            print(line)
    if out.returncode:
        print(out.stderr[-2000:])
    # the baked textures import VRAM-compressed with mipmaps (the default would
    # keep them lossless: ~4x the memory); Godot fills in the rest of the file
    for f in todo:
        for li in range(2):
            imp = f.parent / "lod" / ("%s_l%d.png.import" % (f.stem, li + 1))
            if not imp.exists():
                imp.write_text(IMPORT_STUB, encoding="utf-8")


if __name__ == "__main__":
    main()
