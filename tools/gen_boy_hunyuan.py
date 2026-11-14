"""Image -> textured 3D player model through the public tencent/Hunyuan3D-2 Space (2.1 refuses anonymous GPU time).

    python tools/gen_boy_hunyuan.py [image] [--seed N]

Sends the T-pose reference (artifacts/blender/reference_tpose.png) to
tencent/Hunyuan3D-2.1 (shape + texture), and copies the textured GLB to artifacts/blender/hy/boy.glb.
With HF_TOKEN set (a free Hugging Face account) the 2.1 Space runs; anonymous runs
are refused (GPU time limit).
"""
import shutil
import sys
import time
from pathlib import Path

from gradio_client import Client, handle_file

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "artifacts" / "blender" / "hy"
SPACE = "tencent/Hunyuan3D-2.1" # --space=tencent/Hunyuan3D-2 for the older one (needs caption=)


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    img = Path(args[0]) if args else ROOT / "artifacts" / "blender" / "reference_tpose.png"
    seed = 1234
    for a in sys.argv[1:]:
        if a.startswith("--seed="):
            seed = int(a.split("=", 1)[1])
    OUT.mkdir(parents=True, exist_ok=True)
    space = next((a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--space=")), SPACE)
    c = Client(space, verbose=False)
    t0 = time.time()
    extra = {"caption": ""} if space.endswith("Hunyuan3D-2") else {}
    res = c.predict(
        **extra,
        image=handle_file(str(img)),
        mv_image_front=None, mv_image_back=None, mv_image_left=None, mv_image_right=None,
        steps=30, guidance_scale=5.0, seed=seed, octree_resolution=384,
        check_box_rembg=True, num_chunks=8000, randomize_seed=False,
        api_name="/generation_all",
    )
    print("generation_all done in %.0f s" % (time.time() - t0))
    shape, textured, _html, stats, used_seed = res
    print("stats", stats, "seed", used_seed)
    for name, f in (("shape", shape), ("textured", textured)):
        src = Path(f if isinstance(f, str) else (f or {}).get("path", "") or ".")
        if src.is_file():
            dst = OUT / (name + src.suffix)
            shutil.copy(src, dst)
            print(name, "->", dst, dst.stat().st_size // 1024, "KB")
    # the textured GLB is the result (artifacts/blender/hy/boy.glb)
    if (OUT / "textured.glb").is_file():
        shutil.copy(OUT / "textured.glb", OUT / "boy.glb")
        print("-> boy.glb")


if __name__ == "__main__":
    main()
