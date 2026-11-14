"""Mocap Studio: a local web UI for Motion2MixamoRig.

Upload a Mixamo-rigged character (.fbx) and a video of one person, press run, and
watch the character perform the motion in the browser; download the .glb, the
motion (.npz), the comparison video and a clip retargeted to the game's rig.

    C:\\tools\\m2mr\\.venv\\Scripts\\python.exe D:\\game\\tools\\mocap_server\\server.py [--port 8765] [--lan]

Needs Motion2MixamoRig installed (M2MR_ROOT, with SMPL-X in assets/body_models).
Jobs run one at a time (the extraction is heavy); data lives in M2MR_ROOT/server_data.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import uuid
from pathlib import Path

import hashlib
import hmac
import secrets

from fastapi import FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles

M2MR_ROOT = Path(os.environ.get("M2MR_ROOT", r"C:\tools\m2mr"))
M2MR_EXE = M2MR_ROOT / ".venv" / "Scripts" / "m2mr.exe"
GAME_ROOT = Path(__file__).resolve().parents[2]
RETARGET = GAME_ROOT / "tools" / "boy" / "meshy_retarget.py"
SYSTEM_PYTHON = os.environ.get("SYSTEM_PYTHON", r"C:\Python314\python.exe")
DATA = M2MR_ROOT / "server_data"
JOBS = DATA / "jobs"
RIGS = DATA / "rigs"
STATIC = Path(__file__).parent / "static"
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
for d in (JOBS, RIGS):
    d.mkdir(parents=True, exist_ok=True)

app = FastAPI(title="Mocap Studio")


# ------------------------------------------------------------------ password (public link only)
# Requests that come through the Cloudflare tunnel carry cf-connecting-ip (Cloudflare
# sets it and overwrites any the client sends); those need the password. This machine
# and the LAN stay open. The password is MOCAP_PASSWORD or password.txt beside this file
# (made on first start); changing it logs every phone out.
PASS_FILE = Path(__file__).parent / "password.txt"


def _password() -> str:
    pw = os.environ.get("MOCAP_PASSWORD", "").strip()
    if pw:
        return pw
    if not PASS_FILE.exists():
        alphabet = "abcdefghjkmnpqrstuvwxyz23456789"
        PASS_FILE.write_text("".join(secrets.choice(alphabet) for _ in range(10)), encoding="utf-8")
    return PASS_FILE.read_text(encoding="utf-8").strip()


def _token(pw: str) -> str:
    return hmac.new(pw.encode(), b"mocap-studio-v1", hashlib.sha256).hexdigest()


COOKIE = "mocap_auth"
_fails: dict[str, list[float]] = {}
LOGIN_HTML = """<!doctype html><html lang="vi"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><meta name="theme-color" content="#14161a">
<title>Mocap Studio</title><style>
*{box-sizing:border-box}html,body{height:100%;margin:0}
body{background:#14161a;color:#e8eaee;font:16px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;display:grid;place-items:center;padding:16px}
form{width:min(380px,100%);background:#1c1f25;border:1px solid #2f343f;border-radius:16px;padding:22px;display:flex;flex-direction:column;gap:12px}
h1{font-size:20px;margin:0}p{margin:0;color:#8d95a3;font-size:14px}
input{width:100%;min-height:50px;background:#232730;color:#e8eaee;border:1px solid #2f343f;border-radius:12px;padding:12px 14px;font:16px system-ui,sans-serif}
input:focus{outline:2px solid #4cc2a5;outline-offset:1px}
button{min-height:52px;border:0;border-radius:12px;background:#4cc2a5;color:#06201a;font:700 16px system-ui,sans-serif;cursor:pointer}
.err{color:#e46a6a;font-size:14px}</style></head><body>
<form method="post" action="/login"><h1>Mocap Studio</h1><p>Nhập mật khẩu để vào.</p>
<input type="password" name="password" autocomplete="current-password" placeholder="Mật khẩu" autofocus required>
%ERR%<button type="submit">Vào</button></form></body></html>"""


def _public(req: Request) -> bool:
    return "cf-connecting-ip" in req.headers


def _authed(req: Request) -> bool:
    return hmac.compare_digest(req.cookies.get(COOKIE, ""), _token(_password()))


@app.middleware("http")
async def password_gate(req: Request, call_next):
    if not _public(req) or req.url.path == "/login" or _authed(req):
        return await call_next(req)
    if req.url.path.startswith(("/api/", "/files/")):
        return JSONResponse({"detail": "Cần đăng nhập lại."}, status_code=401)
    return RedirectResponse("/login", status_code=303)


@app.get("/login")
def login_page():
    return HTMLResponse(LOGIN_HTML.replace("%ERR%", ""), headers={"Cache-Control": "no-store"})


@app.post("/login")
def login(req: Request, password: str = Form("")):
    ip = req.headers.get("cf-connecting-ip", "local")
    now = time.time()
    recent = [t for t in _fails.get(ip, []) if now - t < 300]
    if len(recent) >= 8:
        return HTMLResponse(LOGIN_HTML.replace("%ERR%", '<div class="err">Sai quá nhiều lần, thử lại sau 5 phút.</div>'), status_code=429)
    if not hmac.compare_digest(password.strip().encode(), _password().encode()):
        recent.append(now)
        _fails[ip] = recent
        time.sleep(1.0)
        return HTMLResponse(LOGIN_HTML.replace("%ERR%", '<div class="err">Sai mật khẩu.</div>'), status_code=401)
    _fails.pop(ip, None)
    r = RedirectResponse("/", status_code=303)
    r.set_cookie(COOKIE, _token(_password()), max_age=30 * 86400, httponly=True, secure=_public(req), samesite="lax")
    return r

lock = threading.Lock()
queue: list[str] = []
current: dict = {"id": None, "proc": None}


# ------------------------------------------------------------------ job storage
def job_dir(jid: str) -> Path:
    if not re.fullmatch(r"[0-9a-z\-]{6,40}", jid):
        raise HTTPException(404, "no such job")
    return JOBS / jid


def read_meta(jid: str) -> dict:
    p = job_dir(jid) / "meta.json"
    if not p.exists():
        raise HTTPException(404, "no such job")
    return json.loads(p.read_text(encoding="utf-8"))


def write_meta(jid: str, meta: dict) -> None:
    p = job_dir(jid) / "meta.json"
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(meta, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(p)


def public(meta: dict) -> dict:
    jid = meta["id"]
    out = JOBS / jid / "out"
    files = {}
    for key, rel in (("glb", "mixamo_character.glb"), ("npz", "skeleton_motion.npz"), ("rotations", "mixamo_rotations.npz"),
                     ("compare", "videos/compare.mp4"), ("game_clip", "game_clip.glb")):
        base = JOBS / jid
        p = (out / rel) if key != "game_clip" else (base / rel)
        if p.exists():
            files[key] = "/files/%s/%s" % (jid, ("out/" + rel) if key != "game_clip" else rel)
    if (JOBS / jid / "input" / meta.get("video_name", "-")).exists():
        files["video"] = "/files/%s/input/%s" % (jid, meta["video_name"])
    m = dict(meta)
    m["files"] = files
    m["position"] = queue.index(jid) + 1 if jid in queue else 0
    return m


def tail_log(jid: str, n=6000) -> str:
    p = JOBS / jid / "log.txt"
    if not p.exists():
        return ""
    data = p.read_bytes()[-n:].decode("utf-8", errors="replace")
    data = ANSI.sub("", data).replace("\r", "\n")
    lines = [l.rstrip() for l in data.split("\n") if l.strip()]
    return "\n".join(lines[-16:])


# ------------------------------------------------------------------ worker
def worker() -> None:
    while True:
        jid = None
        with lock:
            if queue and current["id"] is None:
                jid = queue.pop(0)
                current["id"] = jid
        if jid is None:
            time.sleep(0.5)
            continue
        try:
            run_job(jid)
        except Exception as e:  # noqa: BLE001
            meta = read_meta(jid)
            meta.update(state="error", error=str(e), finished=time.time())
            write_meta(jid, meta)
        finally:
            with lock:
                current.update(id=None, proc=None)


def explain_failure(code: int, jid: str) -> str:
    """A readable reason from the tool's log (its own hint lines start with '->')."""
    raw = (JOBS / jid / "log.txt").read_text(encoding="utf-8", errors="replace") if (JOBS / jid / "log.txt").exists() else ""
    text = ANSI.sub("", raw).replace("\r", "\n")
    if re.search(r"no person was detected", text, re.I):
        return "Không thấy người nào trong ảnh/video. Cần đúng 1 người, thấy rõ toàn thân từ đầu đến chân."
    if re.search(r"more than one|two people|multiple (people|persons)", text, re.I):
        return "Có nhiều hơn 1 người trong khung hình. Hãy dùng video chỉ có 1 người."
    lines = [l.strip() for l in text.split("\n") if l.strip() and not l.startswith("---")]
    hints = [l for l in lines if l.startswith("->")]
    pick = hints[0].lstrip("-> ").strip() if hints else (lines[-1] if lines else "")
    return "Lỗi (m2mr thoát với mã %s): %s" % (code, pick[:240])


def run_job(jid: str) -> None:
    d = JOBS / jid
    meta = read_meta(jid)
    meta.update(state="running", started=time.time())
    write_meta(jid, meta)
    out = d / "out"
    env = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUNBUFFERED="1", NO_COLOR="1", TERM="dumb")

    def attempt(device: str) -> int:
        if out.exists():
            shutil.rmtree(out)
        cmd = [str(M2MR_EXE), "run", "--rig", str(RIGS / meta["rig"]), "--output-dir", str(out),
               "--progress-jsonl", str(d / "progress.jsonl"), "--device", device]
        if meta.get("reuse"):
            cmd += ["--skeleton", str(JOBS / meta["reuse"] / "out" / "skeleton_motion.npz")]
        elif meta["kind"] == "image":
            cmd += ["--image", str(d / "input" / meta["video_name"])]
        else:
            cmd += ["--video", str(d / "input" / meta["video_name"])]
        with open(d / "log.txt", "ab") as log:
            log.write(("\n--- device: %s ---\n" % device).encode())
            proc = subprocess.Popen(cmd, cwd=str(M2MR_ROOT), stdout=log, stderr=subprocess.STDOUT, env=env,
                                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            current["proc"] = proc
            return proc.wait()

    (d / "log.txt").write_bytes(b"")
    device = meta.get("device", "cpu")
    code = attempt(device)
    full = (d / "log.txt").read_text(encoding="utf-8", errors="replace")
    if code != 0 and device == "cuda" and read_meta(jid).get("state") != "cancelled" and re.search(r"out of memory|CUDA error|cudaError", full, re.I):
        # the card is full (other programs hold part of its 6 GB): finish on the CPU instead of failing
        meta["device"] = "cpu"
        meta["note"] = "GPU hết bộ nhớ, đã tự chuyển sang CPU"
        write_meta(jid, meta)
        code = attempt("cpu")
    meta = read_meta(jid)
    if meta.get("state") == "cancelled":
        return
    ok = code == 0 and (out / "mixamo_character.glb").exists()
    meta.update(state="done" if ok else "error", finished=time.time())
    if not ok:
        meta["error"] = explain_failure(code, jid)
    write_meta(jid, meta)


threading.Thread(target=worker, daemon=True).start()

# jobs left "running" by a previous server process cannot continue
for _d in JOBS.glob("*/meta.json"):
    try:
        _m = json.loads(_d.read_text(encoding="utf-8"))
        if _m.get("state") in ("running", "queued"):
            _m.update(state="error", error="the server stopped while this job was running")
            _d.write_text(json.dumps(_m, ensure_ascii=False, indent=1), encoding="utf-8")
    except Exception:  # noqa: BLE001
        pass


# ------------------------------------------------------------------ api
def save_upload(up: UploadFile, dst: Path) -> None:
    with open(dst, "wb") as f:
        shutil.copyfileobj(up.file, f, 1024 * 1024)


def is_fbx_binary(p: Path) -> bool:
    return p.read_bytes()[:18] == b"Kaydara FBX Binary"


@app.get("/api/info")
def info():
    cuda = False
    try:
        out = subprocess.run([str(M2MR_ROOT / ".venv" / "Scripts" / "python.exe"), "-c", "import torch;print(torch.cuda.is_available())"],
                             capture_output=True, text=True, timeout=60).stdout.strip()
        cuda = out == "True"
    except Exception:  # noqa: BLE001
        pass
    smplx = (M2MR_ROOT / "assets/body_models/smplx/SMPLX_NEUTRAL.npz").exists()
    return {"cuda": cuda, "smplx": smplx, "ffmpeg": shutil.which("ffmpeg") is not None, "root": str(M2MR_ROOT)}


@app.get("/api/rigs")
def rigs():
    out = []
    for p in sorted(RIGS.glob("*.fbx")):
        out.append({"name": p.name, "size": p.stat().st_size})
    for p in sorted((M2MR_ROOT / "assets/mixamo").glob("*.fbx")):
        if not (RIGS / p.name).exists():
            shutil.copy(p, RIGS / p.name)
            out.append({"name": p.name, "size": p.stat().st_size})
    return sorted(out, key=lambda r: r["name"])


@app.post("/api/jobs")
async def create_job(name: str = Form(""), rig_name: str = Form(""), device: str = Form("cpu"),
                     reuse: str = Form(""), start: float = Form(0.0), end: float = Form(0.0),
                     rig: UploadFile | None = File(None), video: UploadFile | None = File(None)):
    jid = time.strftime("%m%d-%H%M%S-") + uuid.uuid4().hex[:4]
    d = job_dir(jid)
    (d / "input").mkdir(parents=True)
    try:
        # the character
        if rig is not None and rig.filename:
            safe = re.sub(r"[^A-Za-z0-9_.\-]", "_", Path(rig.filename).name)
            if not safe.lower().endswith(".fbx"):
                raise HTTPException(400, "Nhân vật phải là file .fbx (Mixamo, FBX Binary, T-pose).")
            save_upload(rig, RIGS / safe)
            if not is_fbx_binary(RIGS / safe):
                (RIGS / safe).unlink()
                raise HTTPException(400, "File FBX phải ở dạng Binary (Mixamo: Format = FBX Binary).")
            rig_name = safe
        if not rig_name or not (RIGS / rig_name).exists():
            raise HTTPException(400, "Chưa chọn nhân vật (.fbx của Mixamo).")
        meta = {"id": jid, "name": name.strip() or jid, "rig": rig_name, "device": device if device in ("cpu", "cuda") else "cpu",
                "state": "queued", "created": time.time(), "kind": "video"}
        # the motion: a new video, or a previous run's skeleton
        if reuse:
            if not (JOBS / reuse / "out" / "skeleton_motion.npz").exists():
                raise HTTPException(400, "Lượt chạy cũ không có dữ liệu chuyển động.")
            meta["reuse"] = reuse
            src_meta = read_meta(reuse)
            meta["video_name"] = src_meta.get("video_name", "")
            vsrc = JOBS / reuse / "input" / meta["video_name"]
            if meta["video_name"] and vsrc.exists():
                shutil.copy(vsrc, d / "input" / meta["video_name"])
            meta["kind"] = src_meta.get("kind", "video")
        else:
            if video is None or not video.filename:
                raise HTTPException(400, "Chưa chọn video (hoặc ảnh) có 1 người.")
            ext = Path(video.filename).suffix.lower()
            if ext not in (".mp4", ".mov", ".mkv", ".avi", ".webm", ".m4v", ".jpg", ".jpeg", ".png"):
                raise HTTPException(400, "Video: .mp4 .mov .mkv .avi .webm; ảnh: .jpg .png")
            is_img = ext in (".jpg", ".jpeg", ".png")
            raw = d / "input" / ("raw" + ext)
            save_upload(video, raw)
            final = d / "input" / ("input" + (ext if is_img else ".mp4"))
            if is_img:
                raw.replace(final)
                meta["kind"] = "image"
            elif start > 0 or end > 0 or ext != ".mp4":
                cmd = ["ffmpeg", "-y", "-loglevel", "error"]
                if start > 0:
                    cmd += ["-ss", str(start)]
                if end > start:
                    cmd += ["-to", str(end)]
                cmd += ["-i", str(raw), "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", "-c:a", "aac", str(final)]
                r = subprocess.run(cmd, capture_output=True, text=True)
                if r.returncode != 0:
                    raise HTTPException(400, "ffmpeg không đọc được video: " + r.stderr[-200:])
                raw.unlink()
            else:
                raw.replace(final)
            meta["video_name"] = final.name
        write_meta(jid, meta)
    except HTTPException:
        shutil.rmtree(d, ignore_errors=True)
        raise
    with lock:
        queue.append(jid)
    return public(meta)


@app.get("/api/jobs")
def list_jobs():
    out = []
    for p in sorted(JOBS.glob("*/meta.json"), reverse=True):
        try:
            out.append(public(json.loads(p.read_text(encoding="utf-8"))))
        except Exception:  # noqa: BLE001
            pass
    return out


@app.get("/api/jobs/{jid}")
def get_job(jid: str):
    meta = public(read_meta(jid))
    meta["log"] = tail_log(jid)
    if meta.get("state") == "running":
        meta["elapsed"] = time.time() - meta.get("started", time.time())
    return meta


@app.post("/api/jobs/{jid}/cancel")
def cancel(jid: str):
    meta = read_meta(jid)
    with lock:
        if jid in queue:
            queue.remove(jid)
        elif current["id"] == jid and current["proc"] is not None:
            meta["state"] = "cancelled"
            write_meta(jid, meta)
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(current["proc"].pid)], capture_output=True)
            return {"ok": True}
    meta.update(state="cancelled", finished=time.time())
    write_meta(jid, meta)
    return {"ok": True}


@app.delete("/api/jobs/{jid}")
def delete_job(jid: str):
    d = job_dir(jid)
    if current["id"] == jid:
        raise HTTPException(400, "Đang chạy, hãy huỷ trước.")
    with lock:
        if jid in queue:
            queue.remove(jid)
    shutil.rmtree(d, ignore_errors=True)
    return {"ok": True}


@app.post("/api/jobs/{jid}/game-clip")
def game_clip(jid: str, clip: str = Form("")):
    """Retarget the result onto the game's Quaternius skeleton (tools/boy/meshy_retarget.py)."""
    d = job_dir(jid)
    src = d / "out" / "mixamo_character.glb"
    if not src.exists():
        raise HTTPException(400, "Chưa có kết quả.")
    name = re.sub(r"[^A-Za-z0-9_]", "_", clip or read_meta(jid)["name"]) or "Mocap"
    out = d / "game_clip.glb"
    r = subprocess.run([SYSTEM_PYTHON, str(RETARGET), "--map=mixamo", "--out=" + str(out),
                        "%s:mixamo_clip=%s:inplace" % (src, name)], capture_output=True, text=True, cwd=str(GAME_ROOT))
    if r.returncode != 0 or not out.exists():
        raise HTTPException(500, "Retarget lỗi: " + (r.stderr or r.stdout)[-300:])
    return {"file": "/files/%s/game_clip.glb" % jid, "clip": name, "log": r.stdout[-300:]}


@app.get("/files/{jid}/{path:path}")
def files(jid: str, path: str):
    base = job_dir(jid).resolve()
    p = (base / path).resolve()
    if base not in p.parents or not p.is_file():
        raise HTTPException(404)
    return FileResponse(p)


@app.get("/")
def index():
    return FileResponse(STATIC / "index.html", headers={"Cache-Control": "no-store"})


app.mount("/static", StaticFiles(directory=STATIC), name="static")


if __name__ == "__main__":
    import uvicorn

    port = 8765
    if "--port" in sys.argv:
        port = int(sys.argv[sys.argv.index("--port") + 1])
    host = "0.0.0.0" if "--lan" in sys.argv else "127.0.0.1"
    print("Mocap Studio: http://%s:%d" % (host, port))
    uvicorn.run(app, host=host, port=port, log_level="warning")
