"""Synthesises the destruction sounds for LooseProps (no stock clip had them):
wood_crack (a wooden prop splitting), pot_shatter (a clay/ceramic jar bursting
into shards) and stall_crash (a market stall or cart coming down, deep and
wide). Writes assets/audio/sfx/<name>.mp3 through ffmpeg.
Run: python tools/gen_destruct_sfx.py"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio", "sfx")
rng = np.random.default_rng(23)


def env(n, attack, decay):
    t = np.arange(n) / SR
    return np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t / decay)


def lowpass(x, k):
    y = np.copy(x)
    for i in range(1, len(y)):
        y[i] = y[i - 1] + k * (x[i] - y[i - 1])
    return y


def bandpass(x, lo, hi):
    return lowpass(x, hi) - lowpass(x, lo)


def wood_crack():
    n = int(SR * 0.4)
    t = np.arange(n) / SR
    snap = rng.standard_normal(n) * env(n, 0.0005, 0.012) * 1.1
    splinter = bandpass(rng.standard_normal(n), 0.05, 0.45) * env(n, 0.002, 0.09) * 0.8
    body = np.sin(2 * np.pi * (160 - 90 * t) * t) * env(n, 0.003, 0.1) * 0.5
    rattle = bandpass(rng.standard_normal(n), 0.08, 0.3) * env(n, 0.02, 0.25) * 0.12
    return snap + splinter + body + rattle


def pot_shatter():
    n = int(SR * 0.55)
    t = np.arange(n) / SR
    crack = rng.standard_normal(n) * env(n, 0.0004, 0.008) * 1.0
    shards = np.zeros(n)
    # a handful of bright shard pings at random pitches and times
    for _ in range(14):
        m = int(SR * rng.uniform(0.03, 0.12))
        start = int(rng.uniform(0.005, 0.18) * SR)
        if start + m > n:
            continue
        tt = np.arange(m) / SR
        f = rng.uniform(2400, 6800)
        ping = np.sin(2 * np.pi * f * tt) * np.exp(-tt / rng.uniform(0.015, 0.05))
        shards[start:start + m] += ping * rng.uniform(0.1, 0.3)
    thud = np.sin(2 * np.pi * (110 - 50 * t) * t) * env(n, 0.004, 0.08) * 0.35
    clatter = bandpass(rng.standard_normal(n), 0.15, 0.6) * env(n, 0.004, 0.12) * 0.35
    return crack + shards + thud + clatter


def stall_crash():
    n = int(SR * 0.9)
    t = np.arange(n) / SR
    crack = rng.standard_normal(n) * env(n, 0.0005, 0.015) * 1.2
    splinter = bandpass(rng.standard_normal(n), 0.04, 0.4) * env(n, 0.003, 0.15) * 0.9
    slam = np.sin(2 * np.pi * (70 - 30 * t) * t) * env(n, 0.005, 0.22) * 0.8
    debris = bandpass(rng.standard_normal(n), 0.08, 0.35) * env(n, 0.02, 0.5) * 0.2
    return crack + splinter + slam + debris


def write(name, x):
    x = x / max(1e-6, np.max(np.abs(x))) * 0.85
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
    tmp.close()
    with wave.open(tmp.name, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())
    out = os.path.join(OUT, name + ".mp3")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp.name, "-b:a", "128k", out], check=True)
    os.unlink(tmp.name)
    print("wrote", out)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    write("wood_crack", wood_crack())
    write("pot_shatter", pot_shatter())
    write("stall_crash", stall_crash())
