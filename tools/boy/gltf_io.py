"""Small helpers to read glTF accessors / node transforms with numpy."""
import numpy as np
import pygltflib

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load(path):
    g = pygltflib.GLTF2().load(path)
    return g, g.binary_blob()


def acc(g, blob, i):
    a = g.accessors[i]
    bv = g.bufferViews[a.bufferView]
    n = NC[a.type]
    dt = np.dtype(CT[a.componentType])
    off = (bv.byteOffset or 0) + (a.byteOffset or 0)
    stride = bv.byteStride or n * dt.itemsize
    if stride == n * dt.itemsize:
        arr = np.frombuffer(blob, dtype=dt, count=a.count * n, offset=off).reshape(a.count, n)
    else:
        raw = np.frombuffer(blob, dtype=np.uint8, count=stride * a.count, offset=off).reshape(a.count, stride)
        arr = raw[:, : n * dt.itemsize].copy().view(dt).reshape(a.count, n)
    arr = arr.astype(np.float64 if dt == np.float32 else dt)
    if a.normalized and dt != np.float32:
        arr = arr / np.iinfo(dt).max
    return arr


def quat_mat(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def local(n):
    m = np.eye(4)
    if n.matrix:
        return np.array(n.matrix).reshape(4, 4).T
    if n.rotation:
        m[:3, :3] = quat_mat(n.rotation)
    if n.scale:
        m[:3, :3] = m[:3, :3] * np.array(n.scale)[None, :]
    if n.translation:
        m[:3, 3] = n.translation
    return m


def world(g):
    parent = {}
    for i, n in enumerate(g.nodes):
        for c in n.children or []:
            parent[c] = i
    out = {}

    def w(i):
        if i in out:
            return out[i]
        m = local(g.nodes[i])
        if i in parent:
            m = w(parent[i]) @ m
        out[i] = m
        return m
    for i in range(len(g.nodes)):
        w(i)
    return out, parent
