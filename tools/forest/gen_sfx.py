"""Synthesises the forest monsters' sounds (no stock clip had them):
treant_step (a slow woody thud with a creak), treant_groan (bark bending and
a low moan), boar_grunt (a short nasal grunt) and snap_bite (a wet, toothed
snap). Writes assets/audio/sfx/<name>.mp3 through ffmpeg.
Run: python tools/forest/gen_sfx.py"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "sfx")
rng = np.random.default_rng(11)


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


def step():
    n = int(SR * 0.45)
    t = np.arange(n) / SR
    thud = np.sin(2 * np.pi * (90 - 40 * t) * t) * env(n, 0.004, 0.09)
    crack = bandpass(rng.standard_normal(n), 0.02, 0.3) * env(n, 0.001, 0.02) * 0.5
    creak = np.sin(2 * np.pi * (310 + 40 * np.sin(2 * np.pi * 7 * t)) * t) * env(n, 0.03, 0.12) * 0.12
    return thud + crack + creak


def groan():
    n = int(SR * 1.4)
    t = np.arange(n) / SR
    f = 78 + 9 * np.sin(2 * np.pi * 1.3 * t) - 18 * t
    moan = sum(np.sin(2 * np.pi * f * h * t) / h for h in range(1, 6))
    moan *= np.minimum(1.0, t / 0.25) * np.exp(-np.maximum(0.0, t - 0.4) / 0.5)
    grain = bandpass(rng.standard_normal(n), 0.01, 0.08) * env(n, 0.2, 0.6) * 0.35
    return moan * 0.5 + grain


def grunt():
    out = []
    for k, dur in enumerate((0.11, 0.09)):
        n = int(SR * dur)
        t = np.arange(n) / SR
        f = 130 - 300 * t + (12 if k else 0)
        body = np.sin(2 * np.pi * f * t) * env(n, 0.006, dur * 0.45)
        breath = bandpass(rng.standard_normal(n), 0.15, 0.5) * env(n, 0.004, dur * 0.35) * 0.6
        out.append(body * 0.7 + breath)
        out.append(np.zeros(int(SR * 0.05)))
    return np.concatenate(out)


def snap():
    n = int(SR * 0.34)
    t = np.arange(n) / SR
    clack = rng.standard_normal(n) * env(n, 0.0004, 0.006) * 0.9
    wet = bandpass(rng.standard_normal(n), 0.02, 0.18) * env(n, 0.002, 0.05) * 1.2
    squeal = np.sin(2 * np.pi * (760 - 500 * t) * t) * env(n, 0.004, 0.05) * 0.3
    return clack + wet + squeal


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
    write("treant_step", step())
    write("treant_groan", groan())
    write("boar_grunt", grunt())
    write("snap_bite", snap())
