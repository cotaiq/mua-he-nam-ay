"""Re-rig the player with Meshy's own auto-rig: its joint positions and weights.

    python tools/boy/meshy_weights.py [--npz=artifacts/scholar/meshy_rig.npz]
        [--rig=assets/characters/scholar/scholar_rig.glb] [--out=same] [--smooth=3]

Input: the npz written from Blender (the Meshy-rigged "Little Scholar" sent
through the Meshy Bridge): rest vertex positions, per-bone weights, bone
heads/tails, Blender axes (Z up, front -Y). The game rig (scholar_rig.glb)
keeps the Quaternius skeleton the UAL clips need; here every joint of it is
moved onto the matching Meshy joint (bone orientations kept, so the clips
still play; fingers and leaf bones ride along with their hand / foot), the
inverse bind matrices are recomputed, and each game vertex takes the weights
of its nearest Meshy vertex, mapped to the Quaternius bones. The fingers keep
the old per-finger weights inside the hand (Meshy has no finger bones). Then
the weights are smoothed over the welded surface and limited to 4.
"""
import sys
from pathlib import Path

import numpy as np
import pygltflib
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load, world  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]

# Meshy bone -> Quaternius bone
MAP = {
    "Hips": "pelvis", "Spine02": "spine_01", "Spine01": "spine_02", "Spine": "spine_03",
    "neck": "neck_01", "Head": "Head", "head_end": "Head", "headfront": "Head",
}
for s, q in (("Left", "l"), ("Right", "r")):
    MAP.update({
        s + "Shoulder": "clavicle_" + q, s + "Arm": "upperarm_" + q, s + "ForeArm": "lowerarm_" + q,
        s + "Hand": "hand_" + q, s + "Hand_End": "hand_" + q,
        s + "UpLeg": "thigh_" + q, s + "Leg": "calf_" + q, s + "Foot": "foot_" + q,
        s + "ToeBase": "ball_" + q, s + "Toe_end": "ball_" + q,
    })
# joints placed straight from a Meshy bone head
JOINT_FROM = {
    "pelvis": "Hips", "spine_01": "Spine02", "spine_02": "Spine01", "spine_03": "Spine",
    "neck_01": "neck", "Head": "Head",
}
for s, q in (("Left", "l"), ("Right", "r")):
    JOINT_FROM.update({
        "clavicle_" + q: s + "Shoulder", "upperarm_" + q: s + "Arm", "lowerarm_" + q: s + "ForeArm",
        "hand_" + q: s + "Hand", "thigh_" + q: s + "UpLeg", "calf_" + q: s + "Leg",
        "foot_" + q: s + "Foot", "ball_" + q: s + "ToeBase", "ball_leaf_" + q: s + "Toe_end",
    })
FINGERS = ("index", "middle", "ring", "pinky", "thumb")


def to_game(p):
    """Blender (x, y, z), Z up, front -Y  ->  glTF (x, y, z), Y up, front +Z."""
    p = np.asarray(p, dtype=np.float64)
    return np.stack([p[..., 0], p[..., 2], -p[..., 1]], -1)


def main():
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    npz = np.load(ROOT / opts.get("npz", "artifacts/scholar/meshy_rig.npz"))
    rig_path = ROOT / opts.get("rig", "assets/characters/scholar/scholar_rig.glb")
    out_path = ROOT / opts.get("out", str(rig_path.relative_to(ROOT)))
    smooth = int(opts.get("smooth", "3"))

    g, blob = load(str(rig_path))
    prim = g.meshes[0].primitives[0]
    q = acc(g, blob, prim.attributes.POSITION)
    j_old = acc(g, blob, prim.attributes.JOINTS_0).astype(int)
    w_old = acc(g, blob, prim.attributes.WEIGHTS_0)
    idx = acc(g, blob, prim.indices).astype(np.int64).reshape(-1, 3)
    skin = g.skins[0]
    joint_nodes = list(skin.joints)
    qnames = [g.nodes[n].name for n in joint_nodes]
    QI = {n: i for i, n in enumerate(qnames)}
    nb = len(qnames)

    # Meshy mesh into the game rig's frame: same height, feet at 0, bbox centred
    co = to_game(npz["co"])
    heads = to_game(npz["heads"])
    mnames = [str(n) for n in npz["names"]]
    lo, hi = co.min(0), co.max(0)
    s = (q[:, 1].max() - q[:, 1].min()) / (hi[1] - lo[1])
    off = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
    qlo, qhi = q.min(0), q.max(0)
    qoff = np.array([(qlo[0] + qhi[0]) / 2, qlo[1], (qlo[2] + qhi[2]) / 2])
    co = (co - off) * s + qoff
    heads = (heads - off) * s + qoff
    H = {n: heads[i] for i, n in enumerate(mnames)}
    print("meshy -> game scale %.4f" % s)

    # ---- joints: world matrices of the current rig, new origins from Meshy
    Wm, parent = world(g)
    old_world = {qn: Wm[joint_nodes[i]] for i, qn in enumerate(qnames)}
    new_pos = {qn: old_world[qn][:3, 3].copy() for qn in qnames}
    for qn, mn in JOINT_FROM.items():
        if qn in new_pos and mn in H:
            new_pos[qn] = H[mn].copy()
    # fingers (and their leaves) follow their hand's move; with --fingers=geo the
    # finger offsets are also scaled to this mesh's hand length
    geo = opts.get("fingers", "old") == "geo"
    for side in ("l", "r"):
        h_old = old_world["hand_" + side][:3, 3]
        k = 1.0
        if geo:
            sx = 1.0 if side == "l" else -1.0
            tip_new = np.max(q[:, 0] * sx)
            tip_old = old_world["middle_04_leaf_" + side][:3, 3][0] * sx + 0.012
            k = (tip_new - new_pos["hand_" + side][0] * sx) / max(tip_old - h_old[0] * sx, 1e-3)
            print("  hand %s: finger offsets x%.2f" % (side, k))
        for qn in qnames:
            if qn.endswith("_" + side) and qn.split("_")[0] in FINGERS:
                new_pos[qn] = new_pos["hand_" + side] + (old_world[qn][:3, 3] - h_old) * k
    for qn in ("pelvis", "thigh_l", "calf_l", "foot_l", "upperarm_l", "lowerarm_l", "hand_l", "Head"):
        print("  %-11s %s -> %s" % (qn, np.round(old_world[qn][:3, 3], 3), np.round(new_pos[qn], 3)))

    # write local translations (rotations kept), recompute inverse binds
    node_of = {qn: joint_nodes[i] for i, qn in enumerate(qnames)}
    new_world = {}
    for qn in qnames:
        m = old_world[qn].copy()
        m[:3, 3] = new_pos[qn]
        new_world[qn] = m
    for qn in qnames:
        n = node_of[qn]
        pn = parent.get(n)
        if pn is None:
            pw = np.eye(4)
        else:
            pname = g.nodes[pn].name
            pw = new_world[pname] if pname in new_world else Wm[pn]
        local = np.linalg.inv(pw) @ new_world[qn]
        g.nodes[n].translation = local[:3, 3].tolist()
    ibm = np.stack([np.linalg.inv(new_world[qn]) for qn in qnames]).astype(np.float32)

    # ---- weights: nearest Meshy vertex, mapped to the game bones
    Wmesh = npz["W"]
    Wq = np.zeros((len(Wmesh), nb))
    for i, mn in enumerate(mnames):
        if mn in MAP and MAP[mn] in QI:
            Wq[:, QI[MAP[mn]]] += Wmesh[:, i]
    d, nn = cKDTree(co).query(q, k=4)
    wt = 1.0 / np.maximum(d, 1e-5) ** 2
    wt /= wt.sum(1, keepdims=True)
    W = (Wq[nn] * wt[:, :, None]).sum(1)
    print("nearest Meshy vertex: median %.2f mm, max %.1f mm" % (np.median(d[:, 0]) * 1000, d[:, 0].max() * 1000))

    if geo:
        # fingers by distance to the finger bones: the Meshy hand weight is shared
        # out among the hand and the finger segments past the knuckles
        for side in ("l", "r"):
            sx = 1.0 if side == "l" else -1.0
            hcol = QI["hand_" + side]
            hpos = new_pos["hand_" + side]
            segs = [(hcol, hpos, new_pos["middle_01_" + side])]
            for f in FINGERS:
                for a, b in (("01", "02"), ("02", "03"), ("03", "04_leaf")):
                    segs.append((QI["%s_%s_%s" % (f, a, side)], new_pos["%s_%s_%s" % (f, a, side)], new_pos["%s_%s_%s" % (f, b, side)]))
            sel = (W[:, hcol] > 1e-4) & (q[:, 0] * sx > hpos[0] * sx)
            P = q[sel]
            D = []
            for _, a, b in segs:
                ab = b - a
                t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
                D.append(np.linalg.norm(P - (a + t[:, None] * ab), axis=1))
            D = np.stack(D, 1)
            inv = 1.0 / (D + 0.003) ** 4
            inv /= inv.sum(1, keepdims=True)
            hand_w = W[sel, hcol].copy()
            W[sel, hcol] = 0.0
            for i, (col, _, _) in enumerate(segs):
                W[sel, col] += inv[:, i] * hand_w
    # fingers: keep the old per-finger split inside the hand
    finger_cols = [QI[n] for n in qnames if n.split("_")[0] in FINGERS]
    old_dense = np.zeros((len(q), nb))
    for c in range(4):
        np.add.at(old_dense, (np.arange(len(q)), j_old[:, c]), w_old[:, c])
    fing = old_dense[:, finger_cols].sum(1)
    for side in (() if geo else ("l", "r")):
        hcol = QI["hand_" + side]
        sel = (fing > 0.05) & (np.sign(q[:, 0]) == (1 if side == "l" else -1))
        # the Meshy hand weight is shared out as the old rig shared hand + fingers
        hand_w = W[sel, hcol].copy()
        cols = [hcol] + [QI[n] for n in qnames if n.endswith("_" + side) and n.split("_")[0] in FINGERS]
        old_part = old_dense[np.ix_(sel, cols)]
        old_part /= np.maximum(old_part.sum(1, keepdims=True), 1e-9)
        W[sel, hcol] = 0.0
        W[np.ix_(sel, cols)] += old_part * hand_w[:, None]

    # ---- smooth over the welded surface (the head stays rigid on Head)
    key = np.round(q / 1e-5).astype(np.int64)
    _, weld = np.unique(key, axis=0, return_inverse=True)
    weld = weld.reshape(-1)
    nw = weld.max() + 1
    tri = weld[idx]
    edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    Ww = np.zeros((nw, nb))
    np.add.at(Ww, weld, W)
    Ww /= np.maximum(np.bincount(weld, minlength=nw), 1)[:, None]
    pw_ = np.zeros((nw, 3))
    pw_[weld] = q
    deg = np.bincount(edges[:, 0], minlength=nw)[:, None]
    head_rigid = Ww[:, QI["Head"]] > 0.98
    for _ in range(smooth):
        acc_w = np.zeros_like(Ww)
        np.add.at(acc_w, edges[:, 0], Ww[edges[:, 1]])
        nxt = 0.5 * Ww + 0.5 * acc_w / np.maximum(deg, 1)
        nxt[head_rigid] = Ww[head_rigid]
        Ww = nxt
    W = Ww[weld]

    top = np.argsort(-W, axis=1)[:, :4]
    tw = np.take_along_axis(W, top, 1)
    tw[tw < 0.01] = 0.0
    tw /= np.maximum(tw.sum(1, keepdims=True), 1e-9)
    joints = top.astype(np.uint16)
    weights = tw.astype(np.float32)
    print("bones used:", len(np.unique(joints[weights > 0.01])))

    # ---- write: same file layout, three accessors replaced
    def replace(acc_index, arr):
        a = g.accessors[acc_index]
        bv = g.bufferViews[a.bufferView]
        data = np.ascontiguousarray(arr).tobytes()
        assert (a.byteOffset or 0) == 0 and len(data) == bv.byteLength, "accessor layout changed"
        return a.bufferView, data

    old = bytes(blob)
    repl = dict([replace(prim.attributes.JOINTS_0, joints), replace(prim.attributes.WEIGHTS_0, weights),
                 # glTF matrices are column-major
                 replace(skin.inverseBindMatrices, ibm.transpose(0, 2, 1).reshape(len(qnames), 16))])
    nbuf = bytearray()
    for k, v in enumerate(g.bufferViews):
        chunk = repl.get(k, old[(v.byteOffset or 0):(v.byteOffset or 0) + v.byteLength])
        while len(nbuf) % 4:
            nbuf.append(0)
        g.bufferViews[k].byteOffset = len(nbuf)
        g.bufferViews[k].byteLength = len(chunk)
        nbuf.extend(chunk)
    g.accessors[prim.attributes.JOINTS_0].componentType = 5123
    g.buffers[0].byteLength = len(nbuf)
    g.set_binary_blob(bytes(nbuf))
    g.save_binary(str(out_path))
    print("wrote", out_path)


if __name__ == "__main__":
    main()
