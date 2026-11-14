"""Download Meshy rigging results and build the game rigs.

    python tools/boy/meshy_fetch_rig.py name=rig_task_id [name=rig_task_id ...]
    python tools/boy/meshy_fetch_rig.py --rig name=gen_task_id:height [...]   (5 credits each)

With --rig it first waits for the image-to-3d task, starts the rigging (POST
/openapi/v1/rigging) and waits for it.

For each pair: GET /openapi/v1/rigging/<id>, download its rigged GLB to
artifacts/npc/<name>/rigged.glb, then run npc_build.py (-> assets/characters/npc/<name>.glb).
The API key is read from MESHY_API_KEY (the process env, else the Windows user
environment); it is never printed.
"""
import json
import os
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def api_key() -> str:
    k = os.environ.get("MESHY_API_KEY", "")
    if not k and sys.platform == "win32":
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as h:
            k = winreg.QueryValueEx(h, "MESHY_API_KEY")[0]
    if not k:
        sys.exit("MESHY_API_KEY is not set")
    return k


def get(url: str, key: str) -> dict:
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + key})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read())


def post(url: str, key: str, body: dict) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read())


def wait(url: str, key: str, limit=900) -> dict:
    import time
    t0 = time.time()
    while True:
        t = get(url, key)
        if t.get("status") in ("SUCCEEDED", "FAILED", "CANCELED") or time.time() - t0 > limit:
            return t
        time.sleep(8)


def main():
    key = api_key()
    args = [a for a in sys.argv[1:] if a != "--rig"]
    if "--rig" in sys.argv:
        pairs = []
        for pair in args:
            name, rest = pair.split("=", 1)
            gen, height = rest.split(":")
            g = wait("https://api.meshy.ai/openapi/v1/image-to-3d/" + gen, key)
            if g.get("status") != "SUCCEEDED":
                print(name, "generation", g.get("status"))
                continue
            rid = post("https://api.meshy.ai/openapi/v1/rigging", key, {"input_task_id": gen, "height_meters": float(height)}).get("result")
            print(name, "rigging task", rid)
            wait("https://api.meshy.ai/openapi/v1/rigging/" + rid, key)
            pairs.append("%s=%s" % (name, rid))
        args = pairs
    for pair in args:
        name, tid = pair.split("=", 1)
        task = get("https://api.meshy.ai/openapi/v1/rigging/" + tid, key)
        if task.get("status") != "SUCCEEDED":
            print(name, "not ready:", task.get("status"), task.get("progress"))
            continue
        url = task["result"]["rigged_character_glb_url"]
        out = ROOT / "artifacts/npc" / name / "rigged.glb"
        out.parent.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, out)
        print(name, "rigged.glb", out.stat().st_size // 1024, "KB")
        subprocess.run([sys.executable, str(ROOT / "tools/boy/npc_build.py"), name, str(out)], check=True)


if __name__ == "__main__":
    main()
