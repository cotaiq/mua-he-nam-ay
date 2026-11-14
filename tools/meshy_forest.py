"""The mountain forest's monsters, made by Meshy (the 2026-11-05 pass):

    python tools/meshy_forest.py [treant] [boar] [snap_jaw]

A picture (text-to-image, nano-banana-2, 6 credits), then image-to-3d
(meshy-7.1, textured, remeshed, 30 credits):

  * treant    -> assets/characters/npc/treant.glb, a rigged villager-style
                 body (rigging 5 credits, then tools/boy/npc_build.py), so the
                 whole UAL clip set (Walk, Sprint, Punch_Cross, Hit_Chest,
                 Death01) plays on the tree-man;
  * boar      -> assets/characters/animals/Boar.glb, grafted onto the
                 Quaternius Stag skeleton and clips (tools/boy/graft_animal.py);
  * snap_jaw  -> assets/characters/monsters/snap_jaw.glb, unrigged: the
                 carnivorous plant is posed in code (sway, rear back, snap).

Task ids are kept in artifacts/forest/tasks.json, so a rerun picks a running
task up instead of paying again. The key comes from MESHY_API_KEY and is never
printed.
"""
import json
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from meshy_props import call  # noqa: E402  (the same key lookup and HTTP call)

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "artifacts/forest"
STYLE = ("stylised realistic 3D game creature, believable anatomy, natural materials, "
         "plain light grey background, soft even studio light, whole body visible, no text, no logo")

CHARS = {
    "treant": {
        "prompt": "a forest tree-man guardian standing in a T-pose with both arms straight out to the sides, "
                  "a tall body of gnarled dark oak bark, moss and small ferns growing on its shoulders and forearms, "
                  "a knotted wooden face with two glowing amber eyes and a creased brow, branch antlers on its head, "
                  "thick root-like legs with toe roots, no clothes, full body, front view",
        "poly": 22000, "pose": "t-pose",
        "out": ROOT / "artifacts/forest/treant.glb", "rig_height": 2.6, "npc": "treant",
    },
    "boar": {
        "prompt": "a wild forest boar standing in a neutral four-legged stance seen from the side at a slight angle, "
                  "coarse dark grey-brown bristly fur, a heavy muscular shoulder hump, a long snout with two curved "
                  "white tusks, small ears, short sturdy legs with dark hooves, full body",
        "poly": 12000, "pose": "",
        "out": ROOT / "artifacts/forest/boar.glb",
    },
    "snap_jaw": {
        "prompt": "a carnivorous forest plant monster: a big pitcher-flower head with a gaping toothed maw wide open, "
                  "mottled dark green and crimson inner petals, thick thorned stem with two curled tendrils, "
                  "a root ball gripping the ground, wet fleshy leaves, whole plant visible, three-quarter view",
        "poly": 14000, "pose": "",
        "out": ROOT / "assets/characters/monsters/snap_jaw.glb",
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
                    print(n, "text-to-image refused:", r, flush=True)
                    st["stage"] = "failed"
                else:
                    st.update(stage="image", image_task=r["result"])
                    print(n, "picture task", r["result"], flush=True)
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
                        print(n, "image-to-3d refused:", m, flush=True)
                        st["stage"] = "failed"
                    else:
                        st.update(stage="model", model_task=m["result"])
                        print(n, "model task", m["result"], flush=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "picture", r.get("status"), r.get("task_error"), flush=True)
                    st["stage"] = "failed"
            elif stage == "model":
                r = call("image-to-3d/" + st["model_task"])
                if r.get("status") == "SUCCEEDED":
                    c["out"].parent.mkdir(parents=True, exist_ok=True)
                    urllib.request.urlretrieve(r["model_urls"]["glb"], c["out"])
                    print(n, "glb", c["out"].stat().st_size // 1024, "KB", flush=True)
                    if "rig_height" in c:
                        rr = call("rigging", {"input_task_id": st["model_task"], "height_meters": c["rig_height"]})
                        if "result" not in rr:
                            print(n, "rigging refused:", rr, flush=True)
                            st["stage"] = "failed"
                        else:
                            st.update(stage="rig", rig_task=rr["result"])
                            print(n, "rigging task", rr["result"], flush=True)
                    else:
                        st["stage"] = "done"
                        if n == "boar":  # put the body on the Stag's skeleton and clips
                            subprocess.run([sys.executable, str(ROOT / "tools/boy/graft_animal.py"),
                                            str(ROOT / "assets/thirdparty/quaternius/animals/Stag.glb"),
                                            str(c["out"]), str(ROOT / "assets/characters/animals/Boar.glb")], check=True)
                            print("boar grafted ->", ROOT / "assets/characters/animals/Boar.glb", flush=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "model", r.get("status"), r.get("task_error"), flush=True)
                    st["stage"] = "failed"
            elif stage == "rig":
                r = call("rigging/" + st["rig_task"])
                if r.get("status") == "SUCCEEDED":
                    st["stage"] = "done"
                    save(t)
                    subprocess.run([sys.executable, str(ROOT / "tools/boy/meshy_fetch_rig.py"), "%s=%s" % (c["npc"], st["rig_task"])], check=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "rigging", r.get("status"), r.get("task_error"), flush=True)
                    st["stage"] = "failed"
            if t[n].get("stage") in ("done", "failed"):
                todo.remove(n)
        save(t)
        if todo:
            time.sleep(10)
    print("stages:", {n: t[n].get("stage") for n in names}, flush=True)


if __name__ == "__main__":
    main()
