"""Synthesises Bồn cầu nhảy's sounds: toilet_song (a short goofy bouncing
'doo-doo-dap' hum of our own, voice-like through two formants, over a plucked
bass) and toilet_flush (a rising rush of water with a gurgle that swirls away).
Writes assets/audio/sfx/<name>.mp3 through ffmpeg. Run: python tools/meme/gen_sfx.py"""
import os
import struct
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "sfx")
rng = np.random.default_rng(7)


def lowpass(x, k):
    k = np.broadcast_to(np.asarray(k, dtype=float), x.shape) # a fixed or a sweeping cutoff
    y = np.copy(x)
    for i in range(1, len(y)):
        y[i] = y[i - 1] + k[i] * (x[i] - y[i - 1])
    return y


def resonate(x, f, q=0.97):
    # a two-pole resonator: the vowel's formant
    w = 2 * np.pi * f / SR
    a1, a2 = 2 * q * np.cos(w), -q * q
    y = np.zeros_like(x)
    for i in range(2, len(x)):
        y[i] = x[i] + a1 * y[i - 1] + a2 * y[i - 2]
    return y


def note(f, dur, vowel=(450, 1100)):
    n = int(SR * dur)
    t = np.arange(n) / SR
    vib = 1.0 + 0.012 * np.sin(2 * np.pi * 6.0 * t)
    saw = 2.0 * ((f * vib * t) % 1.0) - 1.0
    v = resonate(saw, vowel[0]) * 0.6 + resonate(saw, vowel[1]) * 0.3
    v /= max(1e-6, np.max(np.abs(v)))
    shape = np.minimum(1.0, t / 0.015) * np.minimum(1.0, (dur - t) / 0.05)
    return v * shape


def bass(f, dur):
    n = int(SR * dur)
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f * t) * np.exp(-t / 0.12)


def song():
    # an original 2-bar bounce in D major, about 118 bpm
    beat = 60.0 / 118.0
    tune = [(587, 0.5), (587, 0.5), (740, 0.5), (659, 0.25), (587, 0.25),
            (494, 0.5), (587, 0.5), (659, 1.0)]
    vowels = [(450, 1100), (450, 1100), (700, 1200), (450, 1100), (450, 1100), (300, 900), (700, 1200), (300, 900)]
    voice = np.concatenate([note(f, b * beat, vw) for (f, b), vw in zip(tune, vowels)])
    lows = np.concatenate([bass(f, beat) for f in (147, 147, 196, 220)])
    n = max(len(voice), len(lows))
    mix = np.zeros(n)
    mix[:len(voice)] += voice * 0.7
    mix[:len(lows)] += lows * 0.5
    return mix


def flush():
    n = int(SR * 2.2)
    t = np.arange(n) / SR
    rush = lowpass(rng.standard_normal(n), 0.08 + 0.25 * np.minimum(1.0, t / 0.4)) * np.minimum(1.0, t / 0.15) * np.exp(-np.maximum(0.0, t - 0.9) / 0.5)
    swirl = np.sin(2 * np.pi * (300 - 180 * t) * t + 3.0 * np.sin(2 * np.pi * 7.0 * t)) * 0.25 * np.exp(-t / 0.9)
    gurgle = np.zeros(n)
    for k in range(9):
        at = int(SR * (0.9 + 0.12 * k + rng.uniform(0.0, 0.05)))
        m = int(SR * 0.08)
        tt = np.arange(m) / SR
        if at + m < n:
            gurgle[at:at + m] += np.sin(2 * np.pi * (520 - 2600 * tt) * tt) * np.exp(-tt / 0.025) * (1.0 - k / 10.0)
    return rush * 1.2 + swirl + gurgle * 0.6


def write(name, x):
    x = x / max(1e-6, np.max(np.abs(x))) * 0.85
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
    tmp.close()
    with wave.open(tmp.name, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(v * 32767)) for v in x))
    dst = os.path.abspath(os.path.join(OUT, name + ".mp3"))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp.name, "-codec:a", "libmp3lame", "-q:a", "4", dst], check=True)
    os.unlink(tmp.name)
    print("wrote", dst)


write("toilet_song", song())
write("toilet_flush", flush())
