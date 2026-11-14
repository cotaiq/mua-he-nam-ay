"""Village props made by Meshy: a design picture (text-to-image, nano-banana-2,
6 credits) then a textured, remeshed model (image-to-3d, meshy-7.1, 30 credits).

    python tools/meshy_props.py [name ...]        (default: every prop in PROPS)

Writes artifacts/props/<name>.png (the picture) and assets/props/meshy/<name>.glb.
A prop whose glb exists is skipped; task ids are kept in artifacts/props/tasks.json
so a rerun picks up running tasks instead of paying again. At most 8 tasks run at
once (Meshy's queue holds 10). The key comes from MESHY_API_KEY (the process env,
else the Windows user environment) and is never printed.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
API = "https://api.meshy.ai/openapi/v1/"
ART = ROOT / "artifacts/props"
OUT = ROOT / "assets/props/meshy"
STYLE = ("single object, realistic photographic game asset, rural northern Vietnam village, "
         "weathered and used, centred, whole object visible, plain light grey background, soft even light, no people, no text")

# name: (prompt, target polycount)
PROPS = {
    "cay_rom": ("a tall Vietnamese rice straw haystack (cay rom) built round a bamboo pole, golden dry straw, "
                "rounded dome top with the pole tip sticking out, about 3 m tall", 6000),
    "chum_nuoc": ("a large glazed brown ceramic Vietnamese water jar (chum nuoc) with a round wooden lid and a coconut-shell ladle on top", 5000),
    "vai_sanh": ("a small Vietnamese stoneware pickling jar (vai sanh), dark brown glaze, wide mouth", 3000),
    "thung_tre": ("a round woven bamboo basket (thung) used to carry rice, deep, tightly woven, worn", 4000),
    "nia_tre": ("a large flat round woven bamboo winnowing tray (nia) leaning upright on its edge", 3000),
    "ghe_dau": ("a low square wooden stool (ghe dau) with four legs, old worn wood", 2500),
    "ghe_tre": ("a small Vietnamese bamboo chair with a low back, lashed bamboo frame", 4000),
    "xo_nhom": ("a dented aluminium water bucket with a wire handle", 2500),
    "long_ga": ("a dome shaped woven bamboo chicken coop (long ga) with open lattice", 5000),
    "bo_cui": ("a bundle of dry firewood branches tied with a bamboo strip, lying on its side", 4000),
    "coi_da": ("a stone rice mortar (coi gia gao) carved from grey granite with a wooden pestle resting in it", 4000),
    "noi_dat": ("a round unglazed clay cooking pot (noi dat) with a lid, sooty black bottom", 3000),
    "quang_ganh": ("a Vietnamese carrying pole (don ganh) resting on two round bamboo baskets (quang ganh) with rope hangers, set down on the ground", 6000),
    "chong_tre": ("a low Vietnamese bamboo daybed bench (chong tre) with slatted bamboo top and four legs", 5000),
}


def api_key() -> str:
    k = os.environ.get("MESHY_API_KEY", "")
    if not k and sys.platform == "win32":
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as h:
            k = winreg.QueryValueEx(h, "MESHY_API_KEY")[0]
    if not k:
        sys.exit("MESHY_API_KEY is not set")
    return k


KEY = api_key()


def call(path: str, body=None) -> dict:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method="POST" if body is not None else "GET",
                                 headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        return {"error": e.code, "body": e.read().decode(errors="replace")[:400]}


def load_tasks() -> dict:
    p = ART / "tasks.json"
    return json.loads(p.read_text()) if p.exists() else {}


def save_tasks(t: dict) -> None:
    (ART / "tasks.json").write_text(json.dumps(t, indent=1))


def main():
    names = sys.argv[1:] or list(PROPS)
    ART.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    tasks = load_tasks()
    todo = [n for n in names if not (OUT / (n + ".glb")).exists()]
    while todo:
        busy = sum(1 for n in todo if tasks.get(n, {}).get("stage") in ("image", "model"))
        for n in todo:
            st = tasks.setdefault(n, {})
            if not st.get("stage") and busy < 8:
                prompt, _ = PROPS[n]
                r = call("text-to-image", {"ai_model": "nano-banana-2", "prompt": prompt + ". " + STYLE, "aspect_ratio": "1:1"})
                if "result" not in r:
                    print(n, "text-to-image refused:", r)
                    st["stage"] = "failed"
                    continue
                st.update(stage="image", image_task=r["result"])
                busy += 1
                print(n, "picture task", r["result"])
            elif st.get("stage") == "image":
                r = call("text-to-image/" + st["image_task"])
                if r.get("status") == "SUCCEEDED":
                    url = r["image_urls"][0]
                    urllib.request.urlretrieve(url, ART / (n + ".png"))
                    _, poly = PROPS[n]
                    m = call("image-to-3d", {"image_url": url, "ai_model": "latest", "should_texture": True,
                                              "should_remesh": True, "target_polycount": poly, "enable_pbr": False})
                    if "result" not in m:
                        print(n, "image-to-3d refused:", m)
                        st["stage"] = "failed"
                        continue
                    st.update(stage="model", model_task=m["result"])
                    print(n, "model task", m["result"])
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "picture", r.get("status"), r.get("task_error"))
                    st["stage"] = "failed"
            elif st.get("stage") == "model":
                r = call("image-to-3d/" + st["model_task"])
                if r.get("status") == "SUCCEEDED":
                    urllib.request.urlretrieve(r["model_urls"]["glb"], OUT / (n + ".glb"))
                    st["stage"] = "done"
                    print(n, "glb", (OUT / (n + ".glb")).stat().st_size // 1024, "KB")
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "model", r.get("status"), r.get("task_error"))
                    st["stage"] = "failed"
        save_tasks(tasks)
        todo = [n for n in todo if tasks.get(n, {}).get("stage") not in ("done", "failed")]
        if todo:
            time.sleep(10)
    print("done:", [n for n in names if (OUT / (n + ".glb")).exists()])


if __name__ == "__main__":
    main()
