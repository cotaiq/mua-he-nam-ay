"""Cut the Movie Maker recording into the trailer's clips.

    python tools/film_cut.py [artifacts/film/raw.avi] [artifacts/film/film.log]

Reads the "SHOT <name> <first> <last>" lines tools/FilmReel.gd printed (movie
frames at 30 fps) and writes video/public/clips/<name>.mp4 (H.264, the game's
sound kept) and video/src/clips.json ({name: frames}) for the Remotion project.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FPS = 30


def main():
    raw = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "artifacts/film/raw.avi"
    log = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "artifacts/film/film.log"
    out = ROOT / "video/public/clips"
    out.mkdir(parents=True, exist_ok=True)
    clips = {}
    for line in log.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r"SHOT (\S+) (\d+) (\d+)", line.strip())
        if not m:
            continue
        name, f0, f1 = m.group(1), int(m.group(2)), int(m.group(3))
        n = f1 - f0
        dst = out / (name + ".mp4")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(raw),
                        "-vf", "select='between(n,%d,%d)',setpts=N/FRAME_RATE/TB" % (f0, f1 - 1),
                        "-af", "atrim=start=%f:end=%f,asetpts=PTS-STARTPTS" % (f0 / FPS, f1 / FPS),
                        "-c:v", "libx264", "-crf", "17", "-preset", "medium", "-pix_fmt", "yuv420p",
                        "-c:a", "aac", "-b:a", "160k", "-r", str(FPS), str(dst)], check=True)
        clips[name] = n
        print(name, n, "frames ->", dst.name)
    (ROOT / "video/src/clips.json").write_text(json.dumps(clips, indent=1))


if __name__ == "__main__":
    main()
