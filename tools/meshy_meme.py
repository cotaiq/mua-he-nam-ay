"""The two meme characters made by Meshy: Bồn cầu nhảy (an enemy: a toilet with a
cartoon head, unrigged, animated in code) and Chú Camera (an ally: a man in a suit
with a CCTV camera for a head, rigged like the villagers).

    python tools/meshy_meme.py [toilet] [camera]

A picture (text-to-image, nano-banana-2, 6 credits), then image-to-3d (meshy-7.1,
textured, remeshed, 30 credits). The camera man goes on to Meshy's rigging (5
credits) and tools/boy/npc_build.py, like the villagers. Writes
artifacts/meme/<name>.png, assets/characters/meme/toilet.glb and
assets/characters/npc/camera_man.glb. Task ids are kept in artifacts/meme/tasks.json,
so a rerun picks a running task up instead of paying again. The key comes from
MESHY_API_KEY and is never printed.
"""
import json
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from meshy_props import call  # noqa: E402  (reads MESHY_API_KEY)

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "artifacts/meme"
STYLE = "stylised cartoon 3D game character, Pixar-like render, plain white background, soft even studio light, whole figure visible, no text, no logo"

CHARS = {
    "toilet": {
        "prompt": "a white porcelain toilet bowl with the head of a cheeky bald cartoon man sticking up out of the bowl, big grin and raised eyebrows, "
                  "the seat ring around his neck, the lid open behind his head, the cistern tank at the back, front three-quarter view",
        "poly": 10000, "pose": "", "out": ROOT / "assets/characters/meme/toilet.glb",
    },
    "camera": {
        "prompt": "an adult man standing in a T-pose with arms straight out to the sides, wearing a dark grey business suit, white shirt, black tie and black shoes, "
                  "whose head is a grey CCTV security camera box with one big round black lens facing forward, full body, front view",
        "poly": 18000, "pose": "t-pose", "out": ROOT / "artifacts/meme/camera_man.glb", "rig_height": 1.75, "npc": "camera_man",
    },
}


def tasks() -> dict:
    p = ART / "tasks.json"
    return json.loads(p.read_text()) if p.exists() else {}


def save(t: dict) -> None:
    (ART / "tasks.json").write_text(json.dumps(t, indent=1))


def main():
    names = [a for a in sys.argv[1:] if a in CHARS] or list(CHARS)
    ART.mkdir(parents=True, exist_ok=True)
    t = tasks()
    todo = list(names)
    while todo:
        for n in list(todo):
            c = CHARS[n]
            st = t.setdefault(n, {})
            stage = st.get("stage", "")
            if stage == "":
                r = call("text-to-image", {"ai_model": "nano-banana-2", "prompt": c["prompt"] + ". " + STYLE, "aspect_ratio": "1:1"})
                if "result" not in r:
                    print(n, "text-to-image refused:", r)
                    st["stage"] = "failed"
                else:
                    st.update(stage="image", image_task=r["result"])
                    print(n, "picture task", r["result"])
            elif stage == "image":
                r = call("text-to-image/" + st["image_task"])
                if r.get("status") == "SUCCEEDED":
                    url = r["image_urls"][0]
                    urllib.request.urlretrieve(url, ART / (n + ".png"))
                    body = {"image_url": url, "ai_model": "latest", "should_texture": True, "should_remesh": True,
                            "target_polycount": c["poly"], "enable_pbr": False}
                    if c["pose"]:
                        body["pose_mode"] = c["pose"]
                    m = call("image-to-3d", body)
                    if "result" not in m:
                        print(n, "image-to-3d refused:", m)
                        st["stage"] = "failed"
                    else:
                        st.update(stage="model", model_task=m["result"])
                        print(n, "model task", m["result"])
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "picture", r.get("status"), r.get("task_error"))
                    st["stage"] = "failed"
            elif stage == "model":
                r = call("image-to-3d/" + st["model_task"])
                if r.get("status") == "SUCCEEDED":
                    c["out"].parent.mkdir(parents=True, exist_ok=True)
                    urllib.request.urlretrieve(r["model_urls"]["glb"], c["out"])
                    print(n, "glb", c["out"].stat().st_size // 1024, "KB")
                    if "rig_height" in c:
                        rr = call("rigging", {"input_task_id": st["model_task"], "height_meters": c["rig_height"]})
                        if "result" not in rr:
                            print(n, "rigging refused:", rr)
                            st["stage"] = "failed"
                        else:
                            st.update(stage="rig", rig_task=rr["result"])
                            print(n, "rigging task", rr["result"])
                    else:
                        st["stage"] = "done"
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "model", r.get("status"), r.get("task_error"))
                    st["stage"] = "failed"
            elif stage == "rig":
                r = call("rigging/" + st["rig_task"])
                if r.get("status") == "SUCCEEDED":
                    st["stage"] = "done"
                    save(t)
                    subprocess.run([sys.executable, str(ROOT / "tools/boy/meshy_fetch_rig.py"), "%s=%s" % (c["npc"], st["rig_task"])], check=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "rigging", r.get("status"), r.get("task_error"))
                    st["stage"] = "failed"
            if t[n].get("stage") in ("done", "failed"):
                todo.remove(n)
        save(t)
        if todo:
            time.sleep(10)
    print("stages:", {n: t[n].get("stage") for n in names})


if __name__ == "__main__":
    main()
