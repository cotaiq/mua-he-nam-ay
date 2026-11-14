"""Synthesises the paintball field's sounds (no stock clip had them):
paintball_shot (the marker's CO2 'thup' + a short hiss), paint_splat (the ball
breaking) and whistle (the referee's pea whistle, two blasts). Writes
assets/audio/sfx/<name>.mp3 through ffmpeg. Run: python tools/paintball/gen_sfx.py"""
import subprocess, wave, struct, tempfile, os
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "sfx")
rng = np.random.default_rng(3)


def env(n, attack, decay):
    t = np.arange(n) / SR
    return np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t / decay)


def lowpass(x, k):
    y = np.copy(x)
    for i in range(1, len(y)):
        y[i] = y[i - 1] + k * (x[i] - y[i - 1])
    return y


def shot():
    n = int(SR * 0.28)
    t = np.arange(n) / SR
    thump = np.sin(2 * np.pi * (180 - 260 * t) * t) * env(n, 0.002, 0.035)
    hiss = lowpass(rng.standard_normal(n), 0.35) * env(n, 0.001, 0.06) * 0.55
    click = rng.standard_normal(n) * env(n, 0.0003, 0.004) * 0.6
    return thump + hiss + click


def splat():
    n = int(SR * 0.22)
    t = np.arange(n) / SR
    pop = np.sin(2 * np.pi * 420 * t) * env(n, 0.001, 0.012)
    wet = lowpass(rng.standard_normal(n), 0.12) * env(n, 0.002, 0.05) * 1.4
    return pop * 0.6 + wet


def whistle():
    out = []
    for dur in (0.38, 0.62):
        n = int(SR * dur)
        t = np.arange(n) / SR
        trill = 1.0 + 0.35 * np.sign(np.sin(2 * np.pi * 26 * t))  # the pea rattling
        tone = np.sin(2 * np.pi * 2900 * t + 0.4 * np.sin(2 * np.pi * 26 * t)) * trill
        breath = lowpass(rng.standard_normal(n), 0.5) * 0.08
        shape = np.minimum(1.0, t / 0.02) * np.minimum(1.0, (dur - t) / 0.04)
        out.append((tone * 0.5 + breath) * shape)
        out.append(np.zeros(int(SR * 0.12)))
    return np.concatenate(out)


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


write("paintball_shot", shot())
write("paint_splat", splat())
write("whistle", whistle())
