"""Put a Meshy-made animal mesh on an old animal's skeleton and clips.

    python tools/boy/graft_animal.py <old.glb> <meshy.glb> <out.glb>

The old file (a Quaternius animal: skinned mesh, skeleton, ~24 clips) keeps its
nodes, skin and animations; its mesh is swapped for the Meshy one. The Meshy
mesh is fitted onto the old body in its rest pose: both are put on their
bounding box (centre, feet at 0), the best of 8 orientations (4 turns x mirror)
is picked by chamfer distance after a per-axis scale, then a few rounds of
per-axis scale + offset ICP pull it in. Each new vertex takes the skin weights
of its nearest old vertices; positions and normals go back into the old mesh's
bind space, so every old clip plays on the new body.
"""
import io
import sys
from pathlib import Path

import numpy as np
import pygltflib
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).parent))
from gltf_io import acc, load, world  # noqa: E402


def old_body(g, blob):
    """World rest positions, dense weights and the bind matrix of the skinned meshes."""
    W, _ = world(g)
    skin = g.skins[0]
    ibm = acc(g, blob, skin.inverseBindMatrices).reshape(-1, 4, 4).transpose(0, 2, 1)
    S = np.stack([W[j] @ ibm[k] for k, j in enumerate(skin.joints)])
    nj = len(skin.joints)
    pts, wts = [], []
    for ni, n in enumerate(g.nodes):
        if n.mesh is None or n.skin is None:
            continue
        for p in g.meshes[n.mesh].primitives:
            v = acc(g, blob, p.attributes.POSITION)
            j = acc(g, blob, p.attributes.JOINTS_0).astype(int)
            w = acc(g, blob, p.attributes.WEIGHTS_0)
            w = w / np.maximum(w.sum(1, keepdims=True), 1e-9)
            vh = np.c_[v, np.ones(len(v))]
            M = np.einsum("nk,nkab->nab", w, S[j])  # per-vertex skinning matrix at rest
            pts.append(np.einsum("nab,nb->na", M, vh)[:, :3])
            d = np.zeros((len(v), nj))
            for c in range(4):
                np.add.at(d, (np.arange(len(v)), j[:, c]), w[:, c])
            wts.append(d)
    P = np.concatenate(pts)
    D = np.concatenate(wts)
    # the rest skinning matrix (one for the whole body in these files)
    M0 = np.einsum("j,jab->ab", D.sum(0) / D.sum(), S)
    return P, D, M0


def new_body(g, blob):
    W, _ = world(g)
    ni = next(i for i, n in enumerate(g.nodes) if n.mesh is not None)
    p = g.meshes[g.nodes[ni].mesh].primitives[0]
    v = acc(g, blob, p.attributes.POSITION)
    n = acc(g, blob, p.attributes.NORMAL) if p.attributes.NORMAL is not None else None
    uv = acc(g, blob, p.attributes.TEXCOORD_0)
    idx = acc(g, blob, p.indices).astype(np.uint32).reshape(-1)
    M = W[ni]
    v = (np.c_[v, np.ones(len(v))] @ M.T)[:, :3]
    if n is not None:
        n = n @ np.linalg.inv(M[:3, :3])
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    return v, n, uv, idx, p.material


def base(P):
    lo, hi = P.min(0), P.max(0)
    return np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]), hi - lo


def chamfer(A, B):
    return cKDTree(B).query(A)[0].mean() + cKDTree(A).query(B)[0].mean()


def fit(Pn, Po):
    co, eo = base(Po)
    po = Po - co
    best = None
    for mirror in (1.0, -1.0):
        for turn in range(4):
            a = turn * np.pi / 2
            R = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]]) @ np.diag([mirror, 1, 1])
            q = Pn @ R.T
            cq, eq = base(q)
            s = eo / np.maximum(eq, 1e-9)
            q = (q - cq) * s
            sub = q[:: max(1, len(q) // 3000)]
            c = chamfer(sub, po[:: max(1, len(po) // 3000)])
            if best is None or c < best[0]:
                best = (c, R, cq, s)
    c, R, cq, s = best
    q = (Pn @ R.T - cq) * s
    # per-axis scale + offset ICP (both directions)
    to = cKDTree(po)
    for _ in range(12):
        _, i = to.query(q)
        tgt = po[i]
        _, j = cKDTree(q).query(po)
        A = np.concatenate([q, q[j]])
        B = np.concatenate([tgt, po])
        for ax in range(3):
            x, y = A[:, ax], B[:, ax]
            k, b = np.polyfit(x, y, 1)
            q[:, ax] = q[:, ax] * k + b
    print("fit: chamfer %.4f -> %.4f (old size %s)" % (c, chamfer(q[::4], po[::4]), np.round(eo, 3)))
    return q + co, R


def main():
    old_p, new_p, out_p = sys.argv[1:4]
    g, blob = load(old_p)
    gn, blobn = load(new_p)
    Po, Do, M0 = old_body(g, blob)
    Pn, Nn, UV, idx, nmat = new_body(gn, blobn)
    Q, R = fit(Pn, Po)
    d, nn = cKDTree(Po).query(Q, k=4)
    w = 1.0 / np.maximum(d, 1e-6) ** 2
    w /= w.sum(1, keepdims=True)
    Wd = (Do[nn] * w[:, :, None]).sum(1)
    top = np.argsort(-Wd, axis=1)[:, :4]
    tw = np.take_along_axis(Wd, top, 1)
    tw[tw < 0.02] = 0
    tw /= np.maximum(tw.sum(1, keepdims=True), 1e-9)
    # back to the old bind space
    Minv = np.linalg.inv(M0)
    raw = (np.c_[Q, np.ones(len(Q))] @ Minv.T)[:, :3].astype(np.float32)
    if Nn is not None:
        # world normals (turned like the points), into bind space with the
        # inverse transpose of Minv, i.e. M0 transposed (row vectors: n @ M0)
        nrm = (Nn @ R.T) @ M0[:3, :3]
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
        nrm = nrm.astype(np.float32)
    # ---- append the new mesh, its texture and material to the old file
    buf = bytearray(blob)

    def view(data: bytes, target=None):
        while len(buf) % 4:
            buf.append(0)
        g.bufferViews.append(pygltflib.BufferView(buffer=0, byteOffset=len(buf), byteLength=len(data), target=target))
        buf.extend(data)
        return len(g.bufferViews) - 1

    def add(arr, ctype, typ, target=None, minmax=False):
        a = np.ascontiguousarray(arr)
        v = view(a.tobytes(), target)
        kw = dict(min=a.min(0).tolist(), max=a.max(0).tolist()) if minmax else {}
        g.accessors.append(pygltflib.Accessor(bufferView=v, componentType=ctype, count=len(a), type=typ, **kw))
        return len(g.accessors) - 1

    attrs = pygltflib.Attributes(
        POSITION=add(raw, 5126, "VEC3", 34962, True),
        TEXCOORD_0=add(UV.astype(np.float32), 5126, "VEC2", 34962),
        JOINTS_0=add(top.astype(np.uint16), 5123, "VEC4", 34962),
        WEIGHTS_0=add(tw.astype(np.float32), 5126, "VEC4", 34962))
    if Nn is not None:
        attrs.NORMAL = add(nrm, 5126, "VEC3", 34962)
    ind = add(idx.astype(np.uint32), 5125, "SCALAR", 34963)
    # images / textures / material of the Meshy model (base colour only; matte)
    m_src = gn.materials[nmat if nmat is not None else 0]
    tex_map = {}

    def copy_tex(ti):
        if ti is None:
            return None
        if ti in tex_map:
            return tex_map[ti]
        t = gn.textures[ti]
        src = t.source if t.source is not None else (t.extensions or {}).get("EXT_texture_webp", {}).get("source")
        im = gn.images[src]
        bv = gn.bufferViews[im.bufferView]
        data = blobn[(bv.byteOffset or 0):(bv.byteOffset or 0) + bv.byteLength]
        g.images.append(pygltflib.Image(bufferView=view(data), mimeType=im.mimeType))
        g.textures.append(pygltflib.Texture(source=len(g.images) - 1))
        tex_map[ti] = len(g.textures) - 1
        return tex_map[ti]

    pbr = m_src.pbrMetallicRoughness
    bc = copy_tex(pbr.baseColorTexture.index if pbr and pbr.baseColorTexture else None)
    nm = copy_tex(m_src.normalTexture.index if m_src.normalTexture else None)
    mat = pygltflib.Material(name="MeshyAnimal", pbrMetallicRoughness=pygltflib.PbrMetallicRoughness(
        baseColorTexture=pygltflib.TextureInfo(index=bc) if bc is not None else None, metallicFactor=0.0, roughnessFactor=0.85))
    if nm is not None:
        mat.normalTexture = pygltflib.NormalMaterialTexture(index=nm)
    g.materials.append(mat)
    g.meshes.append(pygltflib.Mesh(name="MeshyBody", primitives=[pygltflib.Primitive(attributes=attrs, indices=ind, material=len(g.materials) - 1)]))
    new_mesh = len(g.meshes) - 1
    first = True
    for n in g.nodes:
        if n.mesh is not None and n.skin is not None:
            n.mesh = new_mesh if first else None
            if not first:
                n.skin = None
            first = False
        elif n.mesh is not None:
            n.mesh = None
    g.buffers[0].byteLength = len(buf)
    g.set_binary_blob(bytes(buf))
    Path(out_p).parent.mkdir(parents=True, exist_ok=True)
    g.save_binary(out_p)
    print("wrote", out_p, len(buf) // 1024, "KB,", len(Q), "verts", len(idx) // 3, "tris")


if __name__ == "__main__":
    main()
