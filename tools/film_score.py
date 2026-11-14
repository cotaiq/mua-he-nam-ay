"""A small cinematic score for the trailer (no music ships with the game).

    python tools/film_score.py <seconds> <hit seconds comma list> <out.wav>

A minor-key pad (Am - F - C - G, detuned saws through a soft low-pass), a low
drone, a slow pulse that builds, a taiko-style boom on every hit time (the
cuts) and a swell into the last hit. 44.1 kHz stereo 16-bit.
"""
import sys
import wave

import numpy as np

SR = 44100


def note(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def saw(f, t, det):
    out = np.zeros_like(t)
    for d in (-det, 0.0, det):
        ph = (f * (1 + d) * t) % 1.0
        out += 2 * ph - 1
    return out / 3


def lowpass(x, cut):
    from scipy.signal import lfilter
    a = np.exp(-2 * np.pi * cut / SR)
    return lfilter([1 - a], [1, -a], x)


def boom(n):
    t = np.arange(n) / SR
    f = 55 * np.exp(-t * 3.0) + 38
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 4.5)
    noise = np.random.default_rng(3).standard_normal(n) * np.exp(-t * 28) * 0.35
    return body + noise


def main():
    secs = float(sys.argv[1])
    hits = [float(x) for x in sys.argv[2].split(",") if x]
    out = sys.argv[3]
    n = int(secs * SR)
    t = np.arange(n) / SR
    chords = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]]  # Am F C G
    bar = 4.0
    pad = np.zeros(n)
    for i, ch in enumerate(chords * int(np.ceil(secs / (bar * 4)) + 1)):
        s0 = int(i * bar * SR)
        if s0 >= n:
            break
        s1 = min(n, int((i + 1) * bar * SR) + int(0.5 * SR))
        tt = t[s0:s1] - t[s0]
        env = np.minimum(1, tt / 1.2) * np.minimum(1, np.maximum(0, (bar + 0.5 - tt) / 0.8))
        seg = sum(saw(note(m), tt, 0.004) for m in ch) / 3
        pad[s0:s1] += seg * env
    pad = lowpass(pad, 900.0) * 0.35
    drone = (np.sin(2 * np.pi * note(33) * t) * 0.5 + np.sin(2 * np.pi * note(45) * t) * 0.2) * 0.35
    # a pulse that grows over the piece
    beat = 60 / 84
    pulse = np.zeros(n)
    k = 0
    while k * beat < secs:
        s0 = int(k * beat * SR)
        m = min(n - s0, int(0.25 * SR))
        if m > 0:
            tt = np.arange(m) / SR
            pulse[s0:s0 + m] += np.sin(2 * np.pi * 70 * tt) * np.exp(-tt * 18) * (0.15 + 0.5 * (k * beat / secs))
        k += 1
    hitbus = np.zeros(n)
    b = boom(int(2.0 * SR))
    for h in hits:
        s0 = int(h * SR)
        m = min(n - s0, len(b))
        if m > 0:
            hitbus[s0:s0 + m] += b[:m] * 0.9
    # swell (reverse noise) into the last hit
    if hits:
        last = hits[-1]
        s1 = int(last * SR)
        s0 = max(0, s1 - int(2.0 * SR))
        sw = np.random.default_rng(5).standard_normal(s1 - s0)
        sw = lowpass(sw, 2500.0) * np.linspace(0, 1, s1 - s0) ** 2 * 0.5
        hitbus[s0:s1] += sw
    mix = pad + drone + pulse + hitbus
    fade = np.minimum(1, t / 1.5) * np.minimum(1, (secs - t) / 2.5)
    mix *= fade
    mix /= max(1e-6, np.abs(mix).max()) / 0.85
    left = mix
    right = np.roll(mix, int(0.012 * SR)) * 0.95 + mix * 0.05
    st = (np.stack([left, right], 1) * 32767).astype(np.int16)
    with wave.open(out, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(st.tobytes())
    print("score", out, secs, "s,", len(hits), "hits")


if __name__ == "__main__":
    main()
