"""Retarget Meshy animation clips onto the player's game skeleton.

    python tools/boy/meshy_retarget.py [--rig=assets/characters/scholar/scholar_rig.glb]
        [--out=assets/characters/scholar/scholar_anims.glb] src.glb:Clip=GameName[:inplace][:loop] ...

Each source is a Meshy animation GLB (its own 24-bone biped skeleton, FBX
centimetres under an "Armature" node). The game rig (scholar_rig.glb) is the
Quaternius skeleton whose joints were moved onto Meshy's joints by
meshy_weights.py, so both rest poses are the same T-pose on the same body.
For every frame (30 fps) each Meshy bone's world rotation change from its rest
is applied to the matching Quaternius bone's rest world rotation; bones Meshy
has no counterpart for (fingers, leaves, root) keep their rest. The pelvis gets
the hips' world offset (minus the horizontal drift with :inplace). The output
is a GLB with the game skeleton (one dummy skinned triangle so the importer
makes a Skeleton3D) and one animation per clip; RealismCharacters loads it
with _add_clips_from, whose track paths match the UAL clips.
"""
import sys
from pathlib import Path

import numpy as np
import pygltflib

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load, local, quat_mat  # noqa: E402
from meshy_weights import MAP  # noqa: E402  (Meshy bone -> Quaternius bone)

ROOT = Path(__file__).resolve().parents[2]
FPS = 30.0

# Mixamo (Motion2MixamoRig output, "mixamorig:" prefix) bone -> Quaternius bone
MIXAMO_MAP = {"mixamorig:Hips": "pelvis", "mixamorig:Spine": "spine_01", "mixamorig:Spine1": "spine_02",
              "mixamorig:Spine2": "spine_03", "mixamorig:Neck": "neck_01", "mixamorig:Head": "Head"}
for _s, _q in (("Left", "l"), ("Right", "r")):
    MIXAMO_MAP.update({"mixamorig:%sShoulder" % _s: "clavicle_" + _q, "mixamorig:%sArm" % _s: "upperarm_" + _q,
                       "mixamorig:%sForeArm" % _s: "lowerarm_" + _q, "mixamorig:%sHand" % _s: "hand_" + _q,
                       "mixamorig:%sUpLeg" % _s: "thigh_" + _q, "mixamorig:%sLeg" % _s: "calf_" + _q,
                       "mixamorig:%sFoot" % _s: "foot_" + _q, "mixamorig:%sToeBase" % _s: "ball_" + _q})


def mat_quat(m):
    """3x3 rotation -> (x, y, z, w)."""
    m = np.asarray(m, dtype=np.float64)
    t = np.trace(m)
    if t > 0:
        s = np.sqrt(t + 1.0) * 2
        w, x, y, z = 0.25 * s, (m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = np.sqrt(1.0 + m[0, 0] - m[1, 1] - m[2, 2]) * 2
        w, x, y, z = (m[2, 1] - m[1, 2]) / s, 0.25 * s, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s
    elif m[1, 1] > m[2, 2]:
        s = np.sqrt(1.0 + m[1, 1] - m[0, 0] - m[2, 2]) * 2
        w, x, y, z = (m[0, 2] - m[2, 0]) / s, (m[0, 1] + m[1, 0]) / s, 0.25 * s, (m[1, 2] + m[2, 1]) / s
    else:
        s = np.sqrt(1.0 + m[2, 2] - m[0, 0] - m[1, 1]) * 2
        w, x, y, z = (m[1, 0] - m[0, 1]) / s, (m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, 0.25 * s
    q = np.array([x, y, z, w])
    return q / np.linalg.norm(q)


def slerp(a, b, t):
    d = np.dot(a, b)
    if d < 0:
        b, d = -b, -d
    if d > 0.9995:
        r = a + (b - a) * t
        return r / np.linalg.norm(r)
    th = np.arccos(d)
    return (np.sin((1 - t) * th) * a + np.sin(t * th) * b) / np.sin(th)


def ortho(m):
    """Rotation part of a 3x3 with scale."""
    u, _, vt = np.linalg.svd(m)
    r = u @ vt
    if np.linalg.det(r) < 0:
        u[:, -1] *= -1
        r = u @ vt
    return r


class Source:
    def __init__(self, path):
        self.g, self.blob = load(str(path))
        g = self.g
        self.parent = {}
        for i, n in enumerate(g.nodes):
            for c in n.children or []:
                self.parent[c] = i
        self.rest = [local(n) for n in g.nodes]
        self.byname = {n.name: i for i, n in enumerate(g.nodes)}
        self.order = self._order()

    def _order(self):
        seen, out = set(), []

        def visit(i):
            if i in seen:
                return
            if i in self.parent:
                visit(self.parent[i])
            seen.add(i)
            out.append(i)
        for i in range(len(self.g.nodes)):
            visit(i)
        return out

    def clip(self, name):
        for a in self.g.animations:
            if a.name == name or a.name.split("|")[-2:-1] == [name] or name in a.name:
                return a
        raise KeyError(name + " not in " + str([a.name for a in self.g.animations]))

    def tracks(self, anim):
        out = {}
        for ch in anim.channels:
            s = anim.samplers[ch.sampler]
            t = acc(self.g, self.blob, s.input).reshape(-1)
            v = acc(self.g, self.blob, s.output)
            out[(ch.target.node, ch.target.path)] = (t, v)
        return out

    def world_at(self, tracks, time):
        W = {}
        for i in self.order:
            n = self.g.nodes[i]
            m = self.rest[i]
            tr = tracks.get((i, "translation"))
            ro = tracks.get((i, "rotation"))
            sc = tracks.get((i, "scale"))
            if tr or ro or sc:
                T = np.array(n.translation or [0, 0, 0], dtype=np.float64)
                R = np.array(n.rotation or [0, 0, 0, 1], dtype=np.float64)
                S = np.array(n.scale or [1, 1, 1], dtype=np.float64)
                if tr:
                    T = sample_lin(tr, time)
                if ro:
                    R = sample_rot(ro, time)
                if sc:
                    S = sample_lin(sc, time)
                m = np.eye(4)
                m[:3, :3] = quat_mat(R) * S[None, :]
                m[:3, 3] = T
            W[i] = (W[self.parent[i]] @ m) if i in self.parent else m
        return W


def sample_lin(tv, time):
    t, v = tv
    if time <= t[0]:
        return v[0].astype(np.float64)
    if time >= t[-1]:
        return v[-1].astype(np.float64)
    k = np.searchsorted(t, time) - 1
    f = (time - t[k]) / max(t[k + 1] - t[k], 1e-9)
    return v[k] * (1 - f) + v[k + 1] * f


def sample_rot(tv, time):
    t, v = tv
    if time <= t[0]:
        return v[0] / np.linalg.norm(v[0])
    if time >= t[-1]:
        return v[-1] / np.linalg.norm(v[-1])
    k = np.searchsorted(t, time) - 1
    f = (time - t[k]) / max(t[k + 1] - t[k], 1e-9)
    return slerp(v[k] / np.linalg.norm(v[k]), v[k + 1] / np.linalg.norm(v[k + 1]), f)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    rig_path = ROOT / opts.get("rig", "assets/characters/scholar/scholar_rig.glb")
    out_path = ROOT / opts.get("out", "assets/characters/scholar/scholar_anims.glb")

    g, blob = load(str(rig_path))
    skin = g.skins[0]
    joints = list(skin.joints)
    qname = [g.nodes[j].name for j in joints]
    qparent = {}
    for i, n in enumerate(g.nodes):
        for c in n.children or []:
            qparent[c] = i
    # game rest (world) from the rig's own node transforms
    qrest_local = {j: local(g.nodes[j]) for j in joints}
    qrest_world = {}
    for j in joints:  # joints are listed parents first in our rigs
        p = qparent.get(j)
        qrest_world[j] = (qrest_world[p] @ qrest_local[j]) if p in qrest_world else qrest_local[j]
    mixamo = opts.get("map") == "mixamo"  # --map=mixamo: the source is a Mixamo skeleton (a person's height, not the child's)
    inv_map = {}
    for mn, qn in (MIXAMO_MAP if mixamo else MAP).items():
        inv_map.setdefault(qn, mn)  # the first Meshy bone listed for that game bone
    pelvis = joints[qname.index("pelvis")]

    clips = []
    for spec in args:
        cut = 2 if spec[1:3] in (":\\", ":/") else 0  # a drive letter's colon is part of the path
        i = spec.index(":", cut)
        src_file, rest = spec[:i], spec[i + 1:]
        parts = rest.split(":")
        clip_name, game_name = parts[0].split("=")
        flags = set(f for f in parts[1:] if "=" not in f)
        kv = dict(f.split("=", 1) for f in parts[1:] if "=" in f)
        src = Source(ROOT / src_file)
        anim = src.clip(clip_name)
        tr = src.tracks(anim)
        length = max(t[-1] for t, _ in tr.values())
        rest_w = src.world_at({}, 0.0)
        body_k = 1.0
        if mixamo:
            # hips travel scales with the body: the game's pelvis height over the source's
            body_k = float(qrest_world[pelvis][1, 3]) / max(float(rest_w[src.byname["mixamorig:Hips"]][1, 3]), 1e-6)
            print("body scale %.3f" % body_k)
        hips = src.byname["mixamorig:Hips" if mixamo else "Hips"]
        t0 = float(kv.get("from", 0.0))
        t1 = min(float(kv.get("to", length)), length)
        times = np.arange(t0, t1 + 1e-6, 1.0 / FPS)
        rots = {j: [] for j in joints}
        ppos = []
        for tm in times:
            W = src.world_at(tr, tm)
            qworld = {}
            for j in joints:
                qn = g.nodes[j].name
                mn = inv_map.get(qn)
                if mn in src.byname:
                    i = src.byname[mn]
                    d = ortho(W[i][:3, :3]) @ ortho(rest_w[i][:3, :3]).T
                    r = d @ qrest_world[j][:3, :3]
                else:
                    p = qparent.get(j)
                    pr = qworld[p] if p in qworld else np.eye(3)
                    r = pr @ qrest_local[j][:3, :3]
                qworld[j] = r
                p = qparent.get(j)
                pr = qworld[p] if p in qworld else np.eye(3)
                rots[j].append(mat_quat(pr.T @ r))
            off = W[hips][:3, 3] - rest_w[hips][:3, 3]
            ppos.append(off * body_k)
        ppos = np.array(ppos)
        times = times - times[0]
        if "centery" in flags:
            # keep the bob, centre the body on its rest height (flight clips sink the hips)
            ppos[:, 1] -= ppos[:, 1].mean()
        if "noy" in flags:
            # the game moves the body (a jump's height comes from physics)
            ppos[:, 1] = np.minimum(ppos[:, 1], 0.0)
        if "inplace" in flags:
            # keep the bounce, drop the travel: remove the straight-line drift in x/z
            for ax in (0, 2):
                ppos[:, ax] -= np.linspace(ppos[0, ax], ppos[-1, ax], len(ppos))
                ppos[:, ax] -= ppos[:, ax].mean()
        p_par = qparent.get(pelvis)
        par_w = qrest_world[p_par] if p_par in qrest_world else np.eye(4)
        rest_pos = qrest_world[pelvis][:3, 3]
        local_pos = [(np.linalg.inv(par_w) @ np.append(rest_pos + o, 1.0))[:3] for o in ppos]
        clips.append((game_name, times, rots, np.array(local_pos), flags))
        print("clip %-22s -> %-18s %.2f-%.2f s, %d frames %s" % (clip_name, game_name, t0, t1, len(times), " ".join(sorted(flags))))

    # ---- write the GLB: skeleton nodes + a dummy skinned triangle + animations
    out = pygltflib.GLTF2()
    out.asset = pygltflib.Asset(version="2.0", generator="meshy_retarget.py")
    out.nodes = [pygltflib.Node(name=n.name, translation=n.translation, rotation=n.rotation, scale=n.scale,
                                children=list(n.children or [])) for n in g.nodes]
    mesh_node = next(i for i, n in enumerate(g.nodes) if n.mesh is not None)
    root = next(i for i in g.scenes[0].nodes)
    out.nodes[root].name = "Armature"
    buf = bytearray()

    def add(arr, ctype, typ, minmax=False):
        a = np.ascontiguousarray(arr)
        while len(buf) % 4:
            buf.append(0)
        out.bufferViews.append(pygltflib.BufferView(buffer=0, byteOffset=len(buf), byteLength=a.nbytes))
        buf.extend(a.tobytes())
        kw = dict(min=a.reshape(len(a), -1).min(0).tolist(), max=a.reshape(len(a), -1).max(0).tolist()) if minmax else {}
        out.accessors.append(pygltflib.Accessor(bufferView=len(out.bufferViews) - 1, componentType=ctype, count=len(a), type=typ, **kw))
        return len(out.accessors) - 1

    tri = np.array([[0, 0, 0], [0.001, 0, 0], [0, 0.001, 0]], np.float32)
    prim = pygltflib.Primitive(attributes=pygltflib.Attributes(
        POSITION=add(tri, 5126, "VEC3", True),
        JOINTS_0=add(np.zeros((3, 4), np.uint16), 5123, "VEC4"),
        WEIGHTS_0=add(np.tile(np.array([[1, 0, 0, 0]], np.float32), (3, 1)), 5126, "VEC4")),
        indices=add(np.array([0, 1, 2], np.uint16), 5123, "SCALAR"))
    out.meshes = [pygltflib.Mesh(name="Dummy", primitives=[prim])]
    out.nodes[mesh_node] = pygltflib.Node(name="Dummy", mesh=0, skin=0)
    ibm = acc(g, blob, skin.inverseBindMatrices).astype(np.float32)
    out.skins = [pygltflib.Skin(joints=joints, inverseBindMatrices=add(ibm, 5126, "MAT4"))]
    out.scenes = [pygltflib.Scene(nodes=[root])]
    out.scene = 0
    for game_name, times, rots, ppos, _ in clips:
        an = pygltflib.Animation(name=game_name, samplers=[], channels=[])
        tin = add(times.astype(np.float32), 5126, "SCALAR", True)
        for j in joints:
            q = np.array(rots[j], np.float32)
            for k in range(1, len(q)):  # keep the quaternions on one hemisphere
                if np.dot(q[k], q[k - 1]) < 0:
                    q[k] = -q[k]
            an.samplers.append(pygltflib.AnimationSampler(input=tin, output=add(q, 5126, "VEC4"), interpolation="LINEAR"))
            an.channels.append(pygltflib.AnimationChannel(sampler=len(an.samplers) - 1, target=pygltflib.AnimationChannelTarget(node=j, path="rotation")))
        an.samplers.append(pygltflib.AnimationSampler(input=tin, output=add(ppos.astype(np.float32), 5126, "VEC3"), interpolation="LINEAR"))
        an.channels.append(pygltflib.AnimationChannel(sampler=len(an.samplers) - 1, target=pygltflib.AnimationChannelTarget(node=pelvis, path="translation")))
        out.animations.append(an)
    out.buffers = [pygltflib.Buffer(byteLength=len(buf))]
    out.set_binary_blob(bytes(buf))
    out.save_binary(str(out_path))
    print("wrote", out_path, len(buf) // 1024, "KB,", len(clips), "clips")


if __name__ == "__main__":
    main()
