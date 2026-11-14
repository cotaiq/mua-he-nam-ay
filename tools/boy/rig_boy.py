"""Put a generated (unrigged) boy mesh on the player's skeleton.

    python tools/boy/rig_boy.py [new.glb] [--out=assets/characters/boy_ai/boy_v3.glb]

The rigged reference is assets/characters/boy_ai/boy_ai.glb (Quaternius
skeleton fitted into a 1.3 m child, UAL clip bone names). The new mesh comes
from the same T-pose picture (artifacts/boy_v3/ref_square.png -> TRELLIS.2),
so its proportions already match: it is scaled to 1.3 m with the feet at 0,
the arms are pulled in a little to the old hand joints, and each vertex takes
the skin weights of its nearest old vertices (same side only), smoothed over
the new surface and limited to 4 bones. The skeleton, joint order and inverse
bind matrices are copied unchanged, so every clip plays as before.
"""
import sys
from pathlib import Path

import numpy as np
import pygltflib
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OLD = ROOT / "assets/characters/boy_ai/boy_ai.glb"
K = 8
SMOOTH = 3


def norm_new(q):
    s = 1.3 / (q[:, 1].max() - q[:, 1].min())
    c = np.array([(q[:, 0].max() + q[:, 0].min()) / 2, q[:, 1].min(), (q[:, 2].max() + q[:, 2].min()) / 2])
    return (q - c) * s, s


def arm_fit(q, span_old, span_new, arm_dy):
    """Pull the arms (|x| past the shoulder) in so the reach matches the old rig."""
    sh = 0.133
    k = (span_old - sh) / (span_new - sh)
    out = q.copy()
    ax = np.abs(q[:, 0])
    t = np.clip((ax - 0.11) / 0.05, 0, 1)  # blend in over the shoulder
    nx = np.where(ax > sh, sh + (ax - sh) * k, ax)
    out[:, 0] = np.sign(q[:, 0]) * (ax * (1 - t) + nx * t)
    out[:, 1] = q[:, 1] + arm_dy * t
    return out


def dense_weights(j, w, n_joints):
    d = np.zeros((len(j), n_joints))
    for c in range(4):
        np.add.at(d, (np.arange(len(j)), j[:, c].astype(int)), w[:, c])
    return d


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    new_path = Path(args[0]) if args else ROOT / "artifacts/boy_v3/trellis2/boy.glb"
    out_path = ROOT / opts.get("out", "assets/characters/boy_ai/boy_v3.glb")

    g, blob = load(str(ROOT / opts["old"]) if "old" in opts else str(OLD))
    prim = g.meshes[0].primitives[0]
    p_old = acc(g, blob, prim.attributes.POSITION)
    j_old = acc(g, blob, prim.attributes.JOINTS_0)
    w_old = acc(g, blob, prim.attributes.WEIGHTS_0)
    n_joints = len(g.skins[0].joints)
    W_old = dense_weights(j_old, w_old, n_joints)
    W_old /= np.maximum(W_old.sum(1, keepdims=True), 1e-9)

    g2, blob2 = load(str(new_path))
    p2 = g2.meshes[0].primitives[0]
    q = acc(g2, blob2, p2.attributes.POSITION)
    q, s = norm_new(q)
    span_old = np.abs(p_old[:, 0]).max()
    span_new = np.abs(q[:, 0]).max()
    arm_old = np.median(p_old[np.abs(p_old[:, 0]) > 0.30][:, 1])
    arm_new = np.median(q[np.abs(q[:, 0]) > 0.30][:, 1])
    if opts.get("arm_fit", "1") != "0":
        q = arm_fit(q, span_old, span_new, arm_old - arm_new)
    print("span %.3f -> %.3f, arm dy %.3f" % (span_new, span_old, arm_old - arm_new))
    nrm = acc(g2, blob2, p2.attributes.NORMAL) if p2.attributes.NORMAL is not None else None
    idx0 = acc(g2, blob2, p2.indices).astype(np.uint32).reshape(-1)
    if opts.get("smooth", "0") == "1":
        # smooth vertex normals over the welded surface (generators ship faceted ones)
        k_ = np.round(q / 1e-5).astype(np.int64)
        _, wi = np.unique(k_, axis=0, return_inverse=True)
        wi = wi.reshape(-1)
        t = idx0.reshape(-1, 3)
        fn = np.cross(q[t[:, 1]] - q[t[:, 0]], q[t[:, 2]] - q[t[:, 0]])
        vn = np.zeros((wi.max() + 1, 3))
        for c in range(3):
            np.add.at(vn, wi[t[:, c]], fn)
        vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
        nrm = vn[wi]
        print("normals smoothed")
    uv = acc(g2, blob2, p2.attributes.TEXCOORD_0)
    idx = acc(g2, blob2, p2.indices).astype(np.uint32).reshape(-1)

    # nearest old vertices on the same side of the body (no left/right bleed)
    W = np.zeros((len(q), n_joints))
    for side in (-1, 1):
        mo = (np.sign(p_old[:, 0]) == side) | (np.abs(p_old[:, 0]) < 0.015)
        mn = (np.sign(q[:, 0]) == side) | (np.abs(q[:, 0]) < 0.015)
        tree = cKDTree(p_old[mo])
        d, ii = tree.query(q[mn], k=K)
        wt = 1.0 / np.maximum(d, 1e-4) ** 2
        wt /= wt.sum(1, keepdims=True)
        Wm = (W_old[mo][ii] * wt[:, :, None]).sum(1)
        W[mn] = np.where(np.abs(q[mn, 0:1]) < 0.015, (W[mn] + Wm) * 0.5 if side == 1 else Wm, Wm)

    # smooth over the welded surface (UV seams split vertices)
    key = np.round(q / 1e-5).astype(np.int64)
    _, weld = np.unique(key, axis=0, return_inverse=True)
    weld = weld.reshape(-1)
    nw = weld.max() + 1
    tri = weld[idx.reshape(-1, 3)]
    edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
    Ww = np.zeros((nw, n_joints))
    np.add.at(Ww, weld, W)
    cnt = np.bincount(weld, minlength=nw)[:, None]
    Ww /= np.maximum(cnt, 1)
    deg = np.bincount(edges.reshape(-1), minlength=nw)[:, None]
    for _ in range(SMOOTH):
        acc_w = np.zeros_like(Ww)
        np.add.at(acc_w, edges[:, 0], Ww[edges[:, 1]])
        np.add.at(acc_w, edges[:, 1], Ww[edges[:, 0]])
        Ww = 0.5 * Ww + 0.5 * acc_w / np.maximum(deg, 1)
    W = Ww[weld]

    top = np.argsort(-W, axis=1)[:, :4]
    tw = np.take_along_axis(W, top, 1)
    tw /= np.maximum(tw.sum(1, keepdims=True), 1e-9)
    joints = top.astype(np.uint16)
    weights = tw.astype(np.float32)
    print("verts", len(q), "tris", len(idx) // 3, "bones used", len(np.unique(joints[weights > 0.01])))

    # --- write: old skeleton/skin + new geometry and material
    out = pygltflib.GLTF2()
    out.asset = pygltflib.Asset(version="2.0", generator="rig_boy.py")
    out.scene = 0
    out.scenes = g.scenes
    out.nodes = g.nodes
    out.skins = g.skins
    buf = bytearray()

    def view(data: bytes, target=None):
        while len(buf) % 4:
            buf.append(0)
        out.bufferViews.append(pygltflib.BufferView(buffer=0, byteOffset=len(buf), byteLength=len(data), target=target))
        buf.extend(data)
        return len(out.bufferViews) - 1

    def add_acc(arr, ctype, typ, target=None, minmax=False):
        a = np.ascontiguousarray(arr)
        v = view(a.tobytes(), target)
        kw = {}
        if minmax:
            kw = dict(min=a.min(0).tolist(), max=a.max(0).tolist())
        out.accessors.append(pygltflib.Accessor(bufferView=v, componentType=ctype, count=len(a), type=typ, **kw))
        return len(out.accessors) - 1

    # inverse bind matrices, copied
    ibm = acc(g, blob, g.skins[0].inverseBindMatrices).astype(np.float32)
    out.skins[0].inverseBindMatrices = add_acc(ibm, 5126, "MAT4")
    attrs = pygltflib.Attributes(
        POSITION=add_acc(q.astype(np.float32), 5126, "VEC3", 34962, True),
        TEXCOORD_0=add_acc(uv.astype(np.float32), 5126, "VEC2", 34962),
        JOINTS_0=add_acc(joints, 5123, "VEC4", 34962),
        WEIGHTS_0=add_acc(weights, 5126, "VEC4", 34962),
    )
    if nrm is not None:
        attrs.NORMAL = add_acc(nrm.astype(np.float32), 5126, "VEC3", 34962)
    ind = add_acc(idx.astype(np.uint32), 5125, "SCALAR", 34963)

    # images / textures / material from the generated file
    for im in g2.images:
        bv = g2.bufferViews[im.bufferView]
        data = blob2[(bv.byteOffset or 0):(bv.byteOffset or 0) + bv.byteLength]
        out.images.append(pygltflib.Image(bufferView=view(data), mimeType=im.mimeType, name=im.name))
    out.samplers = g2.samplers
    out.textures = g2.textures
    out.materials = g2.materials
    out.materials[0].name = opts.get("mat", "BoyV3")
    if opts.get("no_normal_map", "0") == "1":
        out.materials[0].normalTexture = None
    out.materials[0].doubleSided = False
    out.extensionsUsed = g2.extensionsUsed
    out.extensionsRequired = g2.extensionsRequired
    out.meshes = [pygltflib.Mesh(name="BoyBody", primitives=[pygltflib.Primitive(attributes=attrs, indices=ind, material=0)])]
    out.buffers = [pygltflib.Buffer(byteLength=len(buf))]
    out.set_binary_blob(bytes(buf))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save_binary(str(out_path))
    print("wrote", out_path, out_path.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
