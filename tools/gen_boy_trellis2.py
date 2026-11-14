"""Image -> textured 3D player model through the microsoft/TRELLIS.2 Space.

    python tools/gen_boy_trellis2.py [image] [--seed=N] [--out=dir]

Needs HF_TOKEN (ZeroGPU quota). The image should be square with a transparent
margin (artifacts/boy_v3/ref_square.png): a tall picture gets squeezed.
Writes <out>/boy.glb plus whatever preview the Space returns.
"""
import os
import shutil
import sys
import time
from pathlib import Path

from gradio_client import Client, handle_file

ROOT = Path(__file__).resolve().parent.parent


def _paths(v, acc):
    if isinstance(v, str):
        p = Path(v)
        if p.exists():
            acc.append(p)
    elif isinstance(v, dict):
        for x in v.values():
            _paths(x, acc)
    elif isinstance(v, (list, tuple)):
        for x in v:
            _paths(x, acc)
    return acc


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    img = Path(args[0]) if args else ROOT / "artifacts" / "boy_v3" / "ref_square.png"
    out = Path(opts.get("out", ROOT / "artifacts" / "boy_v3" / "trellis2"))
    out.mkdir(parents=True, exist_ok=True)
    c = Client("microsoft/TRELLIS.2", token=os.environ.get("HF_TOKEN"), verbose=False)
    c.predict(api_name="/start_session")
    t0 = time.time()
    pre = c.predict(input=handle_file(str(img)), api_name="/preprocess_image")
    print("preprocessed", pre)
    res = c.predict(image=handle_file(_paths(pre, [])[0] if _paths(pre, []) else str(img)),
                    seed=int(opts.get("seed", 0)), resolution=opts.get("res", "1024"),
                    api_name="/image_to_3d")
    print("image_to_3d %.0f s:" % (time.time() - t0), str(res)[:300])
    for p in _paths(res, []):
        shutil.copy(p, out / ("preview_" + p.name))
    glb = c.predict(decimation_target=int(opts.get("faces", 120000)),
                    texture_size=int(opts.get("tex", 2048)), api_name="/extract_glb")
    print("extract_glb %.0f s:" % (time.time() - t0), str(glb)[:300])
    for p in _paths(glb, []):
        dst = out / ("boy.glb" if p.suffix == ".glb" else p.name)
        shutil.copy(p, dst)
        print(dst, dst.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
