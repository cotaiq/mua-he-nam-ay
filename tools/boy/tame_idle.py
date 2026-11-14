"""Narrow the stance of the player's Idle clip.

    python tools/boy/tame_idle.py [--keep=0.3] [--keep_hips=0.35] [--clip=Idle] [--glb=assets/characters/scholar/scholar_anims.glb]

Meshy's Idle stands with one foot 35-40 cm in front of the other (a ready
stance). This blends every leg bone's rotation toward the rig's rest pose, keeping
`keep` of the motion (0.4 = 60 % of the stagger gone), then moves the pelvis
vertically so the lower foot keeps the height it had and the feet still touch the
ground. The clip is rewritten in place (same accessors, same length); the original
file is kept once as artifacts/scholar/<name>.orig.glb and is always the source, so running it again
with another `keep` starts from the original.
"""
import shutil
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load, quat_mat  # noqa: E402
from meshy_retarget import slerp  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
LEGS = ["thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r", "ball_l", "ball_r"]
# the hips of the Idle are twisted too (that alone throws a foot forward), so they
# are damped by `keep_hips`; the spine keeps its own motion
HIPS = ["pelvis"]


def main():
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    keep = float(opts.get("keep", "0.3"))
    keep_hips = float(opts.get("keep_hips", "0.35"))
    clip = opts.get("clip", "Idle")
    path = ROOT / opts.get("glb", "assets/characters/scholar/scholar_anims.glb")
    backup = ROOT / "artifacts/scholar" / (path.stem + ".orig.glb")  # outside assets/: the importer would take it for a model
    if not backup.exists():
        shutil.copy(path, backup)
    g, blob = load(str(backup))
    blob = bytearray(blob)
    gi = {n.name: i for i, n in enumerate(g.nodes)}
    par = {}
    for i, n in enumerate(g.nodes):
        for c in n.children or []:
            par[c] = i
    an = next(a for a in g.animations if a.name == clip)
    ch = {(c.target.node, c.target.path): an.samplers[c.sampler] for c in an.channels}
    pelvis = gi["pelvis"]
    pel = acc(g, blob, ch[(pelvis, "translation")].output).copy()
    n = len(pel)
    rots = {j: acc(g, blob, s.output).copy() for (j, p), s in ch.items() if p == "rotation"}
    rest_q = {j: np.array(nd.rotation or [0, 0, 0, 1], float) for j, nd in enumerate(g.nodes)}
    rest_t = {j: np.array(nd.translation or [0, 0, 0], float) for j, nd in enumerate(g.nodes)}

    def feet(k, use, pelvis_t):
        W = {}

        def get(i):
            if i in W:
                return W[i]
            q = use[i][k] if i in use else rest_q[i]
            m = np.eye(4)
            m[:3, :3] = quat_mat(q / np.linalg.norm(q))
            m[:3, 3] = pelvis_t if i == pelvis else rest_t[i]
            W[i] = (get(par[i]) @ m) if i in par else m
            return W[i]
        return get(gi["foot_l"])[:3, 3], get(gi["foot_r"])[:3, 3]

    new = {j: v.copy() for j, v in rots.items()}
    for names_, amount in ((LEGS, keep), (HIPS, keep_hips)):
        for leg in names_:
            j = gi[leg]
            rq = rest_q[j] / np.linalg.norm(rest_q[j])
            for k in range(n):
                new[j][k] = slerp(rq, rots[j][k] / np.linalg.norm(rots[j][k]), amount)
    # the parent chain of the pelvis is static: its rotation takes a world-Y shift to the local frame
    chain, p = [], par.get(pelvis)
    while p is not None:
        chain.append(p)
        p = par.get(p)
    pw = np.eye(4)
    for a_ in reversed(chain):
        m = np.eye(4)
        m[:3, :3] = quat_mat(rest_q[a_])
        m[:3, 3] = rest_t[a_]
        pw = pw @ m
    inv = np.linalg.inv(pw[:3, :3])
    new_pel = pel.copy()
    before, after, shift = [], [], []
    for k in range(n):
        fl0, fr0 = feet(k, rots, pel[k])
        fl1, fr1 = feet(k, new, pel[k])
        dy = min(fl0[1], fr0[1]) - min(fl1[1], fr1[1])  # world Y: keep the lower foot where it was
        new_pel[k] = pel[k] + inv @ np.array([0.0, dy, 0.0])
        fl2, fr2 = feet(k, new, new_pel[k])
        before.append(abs(fl0[2] - fr0[2]))
        after.append(abs(fl2[2] - fr2[2]))
        shift.append(dy)
    for j, v in new.items():
        a = g.accessors[ch[(j, "rotation")].output]
        bv = g.bufferViews[a.bufferView]
        off = (bv.byteOffset or 0) + (a.byteOffset or 0)
        raw = np.ascontiguousarray(v.astype(np.float32)).tobytes()
        blob[off:off + len(raw)] = raw
    a = g.accessors[ch[(pelvis, "translation")].output]
    bv = g.bufferViews[a.bufferView]
    off = (bv.byteOffset or 0) + (a.byteOffset or 0)
    raw = np.ascontiguousarray(new_pel.astype(np.float32)).tobytes()
    blob[off:off + len(raw)] = raw
    g.set_binary_blob(bytes(blob))
    g.save_binary(str(path))
    print("tamed %s (keep %.2f, %d frames): foot stagger %.2f..%.2f m -> %.2f..%.2f m, pelvis shift %.3f..%.3f m"
          % (clip, keep, n, min(before), max(before), min(after), max(after), min(shift), max(shift)))


if __name__ == "__main__":
    main()
