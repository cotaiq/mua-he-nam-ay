"""Image -> textured 3D player model through the public TRELLIS Space.

    python tools/gen_boy_trellis.py [image] [--seed=N] [--tex=2048]

Sends the T-pose reference (artifacts/blender/reference_tpose.png) to
trellis-community/TRELLIS and saves the textured GLB to
artifacts/blender/trellis/boy.glb (plus the preview video).
"""
import shutil
import sys
import time
from pathlib import Path

from gradio_client import Client, handle_file

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "artifacts" / "blender" / "trellis"


def _path(v):
    if isinstance(v, str):
        return Path(v)
    if isinstance(v, dict):
        for k in ("value", "path", "video"):
            if v.get(k):
                return _path(v[k])
    return None


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    img = Path(args[0]) if args else ROOT / "artifacts" / "blender" / "reference_tpose.png"
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    OUT.mkdir(parents=True, exist_ok=True)
    c = Client("trellis-community/TRELLIS", verbose=False)
    try:
        c.predict(api_name="/start_session")
    except Exception as e:  # older builds have no session hook
        print("start_session:", repr(e)[:120])
    t0 = time.time()
    res = c.predict(
        image=handle_file(str(img)), multiimages=[], seed=int(opts.get("seed", 0)),
        ss_guidance_strength=7.5, ss_sampling_steps=12,
        slat_guidance_strength=3.0, slat_sampling_steps=12,
        multiimage_algo="stochastic", mesh_simplify=0.9, texture_size=int(opts.get("tex", 2048)),
        api_name="/generate_and_extract_glb",
    )
    print("done in %.0f s" % (time.time() - t0))
    video, glb, dl = res
    for name, v in (("preview.mp4", video), ("boy.glb", dl or glb)):
        src = _path(v)
        if src is not None and src.exists():
            shutil.copy(src, OUT / name)
            print(name, "->", OUT / name, (OUT / name).stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
