# tools/blender/build_boy2.py: the player's boy rebuilt from the six-view turnaround
# (artifacts/blender/turnaround.webp, cut by prep_views.py, measured by prep_targets.py).
# - Body: the Quaternius male (same skeleton, bone names, orientations), its proportions mapped to the
#   turnaround and then fitted band by band to the front and side silhouettes (clothes thickness taken off).
# - Head and hair: carved from all six silhouettes on a voxel grid (visual hull), remeshed and smoothed.
# - Colour: every surface takes its colour from the views that face it and can see it (per-vertex
#   visibility by ray cast), blended by how directly each view looks at it.
# - Clothes are separate meshes on the same skeleton (top / bottom / neck / feet), as in build_boy.py.
#   blender -b --python tools/blender/build_boy2.py
# Writes artifacts/blender/boy2.blend, boy2.glb, boy2_base.glb, outfit2_school.glb, boy2_parts.json.

import bpy, bmesh, json, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ART = r"D:\game\artifacts\blender"
VD = ART + r"\views"
SRC = r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf"
T = json.load(open(VD + r"\targets.json"))
VIEWS = T["views"]
ORDER = ["front", "left_34", "left", "back", "right", "right_34"]
PDIR = {"front": (0.0, -1.0), "back": (0.0, 1.0), "left": (1.0, 0.0), "right": (-1.0, 0.0),
        "left_34": (0.7071, -0.7071), "right_34": (-0.7071, -0.7071)}  # from the boy towards the camera


def rvec(p):
    return (-p[1], p[0])  # the image's rightward direction


def smoothstep(a, b, x):
    t = np.clip((np.asarray(x, dtype=float) - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def interp(anchors, v):
    xs = [a for a, _ in anchors]
    ys = [b for _, b in anchors]
    return np.interp(v, xs, ys)


def lin(c):
    return [(x / 255.0) ** 2.2 for x in c] + [1.0]


# ------------------------------------------------------------------ the first map (proportions)
ZMAP = [(-0.0095, 0.0), (0.0865, 0.072), (0.5424, 0.262), (0.9712, 0.50), (1.072, 0.565), (1.1778, 0.635),
        (1.3109, 0.715), (1.4555, 0.815), (1.4953, 0.838), (1.5205, 0.86), (1.5998, 0.915), (1.81, 1.10), (2.0, 1.28)]
SHOULDER_X = 0.14  # new shoulder joint
TIP_X = 0.574  # the fingertips (front view)
ARM_K = (TIP_X - SHOULDER_X) / (0.9325 - 0.212)
ARM_THICK = 0.64
ARM_AXIS0 = (0.065, 1.4555)  # original arm axis (y, z)
ARM_AXIS1 = (0.018, 0.815)  # new arm axis


def init_map(P):
    """P: (n, 3) original coordinates -> (mapped (n, 3), arm weight (n,))."""
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    ax = np.abs(x)
    sgn = np.where(x >= 0, 1.0, -1.0)
    zn = interp(ZMAP, z)
    # torso and legs
    legw = 1.0 - smoothstep(0.92, 1.08, z)
    xt = ax * 0.72
    xl = np.maximum(0.10 + (ax - 0.1143) * 0.75, 0.0)
    xn = (xt * (1 - legw) + xl * legw) * sgn
    yn = 0.0 + (y - 0.02) * 0.65
    # arms (from the shoulder out)
    wa = smoothstep(0.17, 0.24, ax) * smoothstep(1.22, 1.33, z) * (1.0 - smoothstep(1.62, 1.70, z))
    xa = (SHOULDER_X + (ax - 0.212) * ARM_K) * sgn
    ya = ARM_AXIS1[0] + (y - ARM_AXIS0[0]) * ARM_THICK
    za = ARM_AXIS1[1] + (z - ARM_AXIS0[1]) * ARM_THICK
    out = np.stack([xn * (1 - wa) + xa * wa, yn * (1 - wa) + ya * wa, zn * (1 - wa) + za * wa], 1)
    return out, wa


# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
for n in ("Icosphere", "Eyebrows", "Eyes"):
    if n in bpy.data.objects:
        bpy.data.objects.remove(bpy.data.objects[n])
arm = bpy.data.objects["Armature"]
body = bpy.data.objects["SuperHero_Male"]
body.name = "Body"
bm = bmesh.new()
bm.from_mesh(body.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bm.to_mesh(body.data)
bm.free()
GROUPS = [g.name for g in body.vertex_groups]
HEAD_IDX = GROUPS.index("Head")
NECK_IDX = GROUPS.index("neck_01")

me = body.data
nv = len(me.vertices)
P0 = np.empty(nv * 3)
me.vertices.foreach_get("co", P0)
P0 = P0.reshape(-1, 3)
dom = np.full(nv, -1)
for v in me.vertices:
    if v.groups:
        dom[v.index] = max(v.groups, key=lambda g: g.weight).group
P1, WA = init_map(P0)

# muscle relief smoothed away (hands and feet keep their shape)
me.vertices.foreach_set("co", P1.ravel())
me.update()
bm = bmesh.new()
bm.from_mesh(me)
bm.verts.ensure_lookup_table()
soft = [bm.verts[i] for i in range(nv) if dom[i] != HEAD_IDX and P1[i, 2] > 0.11 and abs(P1[i, 0]) < 0.42]
for _ in range(10):
    bmesh.ops.smooth_vert(bm, verts=soft, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
bm.to_mesh(me)
bm.free()
P1 = np.empty(nv * 3)
me.vertices.foreach_get("co", P1)
P1 = P1.reshape(-1, 3)


# ------------------------------------------------------------------ fit to the silhouettes
def cloth_off(z):
    z = np.asarray(z, float)
    shorts = 0.012 + 0.012 * smoothstep(0.62, 0.34, z)
    off = np.where(z > 0.615, 0.014, np.where(z > 0.335, shorts, 0.0))
    return np.where(z < 0.125, 0.012, off)  # the feet inside the sandals


Z = np.arange(0, 96) * 0.01
body_mask = (WA < 0.5) & (dom != HEAD_IDX)
Pb = P1[body_mask]


def band(z, w=0.013):
    return Pb[np.abs(Pb[:, 2] - z) < w]


Y_TC = None
yy = band(0.69, 0.015)
Y_TC = float((yy[:, 1].min() + yy[:, 1].max()) / 2)
print("Y_TC", Y_TC)

kx = np.full(len(Z), np.nan)
lc_cur = np.full(len(Z), np.nan); lh_cur = np.full(len(Z), np.nan)
lc_t = np.full(len(Z), np.nan); lh_t = np.full(len(Z), np.nan)
ky = np.full(len(Z), np.nan); yc_cur = np.full(len(Z), np.nan); yc_t = np.full(len(Z), np.nan)
for k, z in enumerate(Z):
    b = band(z)
    if len(b) < 6:
        continue
    f = T["front"].get(str(k))
    off = float(cloth_off(z))
    if f and "half" in f and z > 0.44:
        cur = np.percentile(np.abs(b[:, 0]), 97)
        kx[k] = max(f["half"] - off, 0.02) / max(cur, 1e-3)
    elif f and "leg_centre" in f:
        s = b[b[:, 0] > 0.01]
        if len(s) > 3:
            lc_cur[k] = (s[:, 0].min() + s[:, 0].max()) / 2
            lh_cur[k] = (s[:, 0].max() - s[:, 0].min()) / 2
            lc_t[k] = f["leg_centre"]
            lh_t[k] = max(f["leg_half"] - off, 0.02)
    sd = T["side"].get(str(k))
    if sd:
        fr, bk = Y_TC + sd["front"] + off, Y_TC + sd["back"] - off
        yc_cur[k] = (b[:, 1].min() + b[:, 1].max()) / 2
        ky[k] = max(bk - fr, 0.03) / max(b[:, 1].max() - b[:, 1].min(), 1e-3)
        yc_t[k] = (fr + bk) / 2


def fill_smooth(a, win=5, default=1.0):
    idx = np.arange(len(a))
    good = ~np.isnan(a)
    if not good.any():
        return np.full(len(a), default)
    a = np.interp(idx, idx[good], a[good])
    k = np.ones(win) / win
    pad = np.pad(a, win // 2, mode="edge")
    return np.convolve(pad, k, mode="valid")


kx = np.clip(fill_smooth(kx), 0.6, 1.8); ky = np.clip(fill_smooth(ky), 0.6, 1.8)
lc_cur = fill_smooth(lc_cur, default=0.1); lh_cur = fill_smooth(lh_cur, default=0.05)
lc_t = fill_smooth(lc_t, default=0.1); lh_t = fill_smooth(lh_t, default=0.05)
yc_cur = fill_smooth(yc_cur, default=0.0); yc_t = fill_smooth(yc_t, default=0.0)


def fit(P, wa):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    zc = np.clip(z, 0.0, 0.95)
    sgn = np.where(x >= 0, 1.0, -1.0)
    xt = x * np.interp(zc, Z, kx)
    c0, h0 = np.interp(zc, Z, lc_cur), np.interp(zc, Z, lh_cur)
    c1, h1 = np.interp(zc, Z, lc_t), np.interp(zc, Z, lh_t)
    xl = sgn * np.maximum(c1 + (np.abs(x) - c0) * np.clip(h1 / np.maximum(h0, 1e-3), 0.6, 1.8), 0.0)
    wl = 1.0 - smoothstep(0.45, 0.49, z)
    xn = xt * (1 - wl) + xl * wl
    yn = np.interp(zc, Z, yc_t) + (y - np.interp(zc, Z, yc_cur)) * np.interp(zc, Z, ky)
    above = smoothstep(0.86, 0.90, z)  # the neck and head keep the first map
    w = (1 - wa) * (1 - above)
    return np.stack([x + (xn - x) * w, y + (yn - y) * w, z], 1)


P2 = fit(P1, WA)
me.vertices.foreach_set("co", P2.ravel())
me.update()

# skeleton: bone heads through the same maps, every bone's orientation kept
orig = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in arm.data.bones}
names = list(orig)
H0 = np.array([list(orig[n][0]) for n in names])
T0 = np.array([list(orig[n][1]) for n in names])
H1, wh = init_map(H0)
H2 = fit(H1, wh)
T1, wt = init_map(T0)
T2 = fit(T1, wt)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for eb in arm.data.edit_bones:
    eb.use_connect = False
for i, n in enumerate(names):
    eb = arm.data.edit_bones[n]
    d = (orig[n][1] - orig[n][0]).normalized()
    h = Vector(H2[i])
    length = max((Vector(T2[i]) - h).length, 0.004)
    roll = eb.roll
    eb.head = h
    eb.tail = h + d * length
    eb.roll = roll
bpy.ops.object.mode_set(mode="OBJECT")

# ---- the superhero's head and neck go: the carved head replaces them
bm = bmesh.new()
bm.from_mesh(me)
bm.verts.ensure_lookup_table()
bm.faces.ensure_lookup_table()
kill = [f for f in bm.faces if any(dom[v.index] == HEAD_IDX for v in f.verts)
        or (f.calc_center_median().z > 0.872 and abs(f.calc_center_median().x) < 0.09)]
bmesh.ops.delete(bm, geom=kill, context="FACES")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
bm.to_mesh(me)
bm.free()
for uv in list(me.uv_layers):
    me.uv_layers.remove(uv)
for p in me.polygons:
    p.use_smooth = True
me.update()
print("BODY fitted; verts", len(me.vertices))


# ------------------------------------------------------------------ view projection helpers
MASK = {n: np.load(VD + r"\%s_mask.npy" % n) for n in ORDER}
TCR = {}  # the torso centre's image coordinate offset per view


def view_px(n, P):
    v = VIEWS[n]
    p = PDIR[n]
    r = rvec(p)
    c = 0.0 * r[0] + Y_TC * r[1]
    u = v["u0"] + (P[:, 0] * r[0] + P[:, 1] * r[1] - c) / v["s"]
    w = v["bottom"] - P[:, 2] / v["s"]
    return u, w


def view_px_angle(n, P, ang_deg, du=0.0):
    a = math.radians(ang_deg)
    p = (math.sin(a), -math.cos(a))  # 0 = front, +90 = the boy's left
    r = rvec(p)
    v = VIEWS[n]
    c = Y_TC * r[1]
    u = v["u0"] + du + (P[:, 0] * r[0] + P[:, 1] * r[1] - c) / v["s"]
    w = v["bottom"] - P[:, 2] / v["s"]
    return u, w


# ------------------------------------------------------------------ head and hair: the visual hull
# (no scipy in Blender: a numpy dilation)


def dilate(m, it=1):
    out = m.copy()
    for _ in range(it):
        o = out.copy()
        o[1:, :] |= out[:-1, :]; o[:-1, :] |= out[1:, :]; o[:, 1:] |= out[:, :-1]; o[:, :-1] |= out[:, 1:]
        out = o
    return out


CARVE = {n: (np.load(VD + r"\%s_carve.npy" % n) if n in ("front", "back") else MASK[n]) for n in ORDER}
DM = {n: dilate(CARVE[n], 1) for n in ORDER}
VOX = 0.0028
gx = np.arange(-0.25, 0.25, VOX)
gy = np.arange(Y_TC - 0.27, Y_TC + 0.27, VOX)
gz = np.arange(0.872, 1.32, VOX)
X, Yg, Zg = np.meshgrid(gx, gy, gz, indexing="ij")
pts = np.stack([X.ravel(), Yg.ravel(), Zg.ravel()], 1)


def inside(n, pts, u, w):
    m = DM[n]
    ui = np.round(u).astype(int)
    wi = np.round(w).astype(int)
    ok = (ui >= 0) & (ui < m.shape[1]) & (wi >= 0) & (wi < m.shape[0])
    res = np.zeros(len(pts), bool)
    res[ok] = m[wi[ok], ui[ok]]
    return res


occ = np.ones(len(pts), bool)
for n in ("front", "back", "left", "right"):
    u, w = view_px(n, pts)
    occ &= inside(n, pts, u, w)
# (the 3/4 views' camera angle cannot be recovered reliably: they are used only to check the result)
occ = occ.reshape(X.shape)
# below the chin only the neck: the outlines there also hold the collar and the shoulders
neck_r = 0.048 + 0.0 * gz
low = gz < 0.935
cyn = Y_TC + 0.004
rad = np.sqrt(X ** 2 + (Yg - cyn) ** 2)
occ &= ~((rad > (0.046 + 1.5 * np.clip(Zg - 0.905, 0, None))) & (Zg < 0.945))  # the jaw tapers into the neck
# round each horizontal slice: a superellipse inside its own box keeps the four outlines but not the box's corners
NSE = 2.5
for kz in range(occ.shape[2]):
    sl = occ[:, :, kz]
    if not sl.any():
        continue
    ix = np.where(sl.any(1))[0]
    iy = np.where(sl.any(0))[0]
    cxs, hxs = (ix.min() + ix.max()) / 2, (ix.max() - ix.min()) / 2 + 0.5
    cys, hys = (iy.min() + iy.max()) / 2, (iy.max() - iy.min()) / 2 + 0.5
    I, J = np.meshgrid(np.arange(sl.shape[0]), np.arange(sl.shape[1]), indexing="ij")
    occ[:, :, kz] &= (np.abs((I - cxs) / hxs) ** NSE + np.abs((J - cys) / hys) ** NSE) <= 1.0
print("hull voxels", int(occ.sum()))


def voxel_mesh(occ):
    """Boundary faces of the occupied voxels as a mesh (vertices shared)."""
    nx, ny, nz = occ.shape
    pad = np.pad(occ, 1)
    verts = {}
    vlist = []
    faces = []

    def vid(i, j, k):
        key = (i, j, k)
        if key not in verts:
            verts[key] = len(vlist)
            vlist.append((gx[0] + (i - 0.5) * VOX, gy[0] + (j - 0.5) * VOX, gz[0] + (k - 0.5) * VOX))
        return verts[key]

    for axis in range(3):
        a = np.diff(pad.astype(np.int8), axis=axis)
        for sign in (1, -1):
            idx = np.argwhere(a == sign)
            for (i, j, k) in idx:
                # voxel grid coordinates of the face's corner (pad offset 1)
                if axis == 0:
                    x = i  # the face lies at x = i (between cell i-1 and i in unpadded coords)
                    q = [(x, j - 1, k - 1), (x, j, k - 1), (x, j, k), (x, j - 1, k)]
                elif axis == 1:
                    y = j
                    q = [(i - 1, y, k - 1), (i - 1, y, k), (i, y, k), (i, y, k - 1)]
                else:
                    z = k
                    q = [(i - 1, j - 1, z), (i, j - 1, z), (i, j, z), (i - 1, j, z)]
                ids = [vid(*c) for c in q]
                faces.append(ids if sign == 1 else ids[::-1])
    return vlist, faces


vl, fl = voxel_mesh(occ)
hme = bpy.data.meshes.new("HeadHull")
hme.from_pydata([Vector(v) for v in vl], [], fl)
hme.update()
head = bpy.data.objects.new("HeadMesh", hme)
bpy.context.scene.collection.objects.link(head)
bm = bmesh.new()
bm.from_mesh(hme)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(hme)
bm.free()
rm = head.modifiers.new("Remesh", "REMESH")
rm.mode = "VOXEL"
rm.voxel_size = 0.0045
sm = head.modifiers.new("Smooth", "SMOOTH")
sm.factor = 0.6
sm.iterations = 8
dc = head.modifiers.new("Decimate", "DECIMATE")
dc.ratio = 0.35
dg = bpy.context.evaluated_depsgraph_get()
new = bpy.data.meshes.new_from_object(head.evaluated_get(dg))
head.data = new
bpy.data.meshes.remove(hme)
for m in list(head.modifiers):
    head.modifiers.remove(m)
for p in head.data.polygons:
    p.use_smooth = True
print("HEAD tris", sum(len(p.vertices) - 2 for p in head.data.polygons))


# ------------------------------------------------------------------ rigging helpers
def rig(obj, groups=None, weight_fn=None):
    obj.parent = arm
    if groups is not None:
        for bone, w in groups.items():
            obj.vertex_groups.new(name=bone).add([v.index for v in obj.data.vertices], w, "REPLACE")
    if weight_fn is not None:
        weight_fn(obj)
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return obj


def head_weights(obj):
    gh = obj.vertex_groups.new(name="Head")
    gn = obj.vertex_groups.new(name="neck_01")
    for v in obj.data.vertices:
        wh = float(smoothstep(0.895, 0.935, v.co.z))
        gh.add([v.index], wh, "REPLACE")
        gn.add([v.index], 1.0 - wh, "REPLACE")


rig(head, weight_fn=head_weights)


def build_ears():
    e = T["ear"]
    b = bmesh.new()
    for sg in (-1, 1):
        res = bmesh.ops.create_uvsphere(b, u_segments=20, v_segments=14, radius=1.0)
        cx = sg * (e["x_in"] + e["x_out"]) / 2
        cz = (e["z0"] + e["z1"]) / 2
        for v in res["verts"]:
            q = v.co.copy()
            # a cupped shell: thin across, the outer side flatter, tilted back at the top
            x = q.x * (e["x_out"] - e["x_in"]) / 2 * 1.05
            y = q.y * 0.024
            z = q.z * (e["z1"] - e["z0"]) / 2
            x -= sg * 0.006 * (1 - q.z * q.z)  # cup
            v.co = Vector((cx + x, Y_TC + e["y"] + y + 0.10 * (z), cz + z))
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    me_ = bpy.data.meshes.new("Ears")
    b.to_mesh(me_)
    b.free()
    o = bpy.data.objects.new("Ears", me_)
    bpy.context.scene.collection.objects.link(o)
    for p in me_.polygons:
        p.use_smooth = True
    return rig(o, {"Head": 1.0})


build_ears()


def new_object(name, bm, groups=None, modifiers=(), keep_body_groups=False):
    me_ = bpy.data.meshes.new(name)
    bm.to_mesh(me_)
    bm.free()
    obj = bpy.data.objects.new(name, me_)
    bpy.context.scene.collection.objects.link(obj)
    if keep_body_groups:
        for g in GROUPS:
            obj.vertex_groups.new(name=g)
    for kind, params in modifiers:
        m = obj.modifiers.new(kind.title(), kind)
        for k, v in params.items():
            setattr(m, k, v)
    if modifiers:
        dg = bpy.context.evaluated_depsgraph_get()
        nm = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
        old = obj.data
        obj.data = nm
        bpy.data.meshes.remove(old)
        for m in list(obj.modifiers):
            obj.modifiers.remove(m)
    for p in obj.data.polygons:
        p.use_smooth = True
    return rig(obj, groups)


SUB1 = ("SUBSURF", {"levels": 1, "render_levels": 1})


def body_bm():
    b = bmesh.new()
    b.from_mesh(body.data)
    b.verts.ensure_lookup_table()
    b.faces.ensure_lookup_table()
    b.normal_update()
    return b


def keep_faces(b, pred):
    drop = [f for f in b.faces if not pred(f)]
    bmesh.ops.delete(b, geom=drop, context="FACES")
    bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS")
    b.normal_update()


def cut(b, co, no):
    geom = list(b.verts) + list(b.edges) + list(b.faces)
    bmesh.ops.bisect_plane(b, geom=geom, plane_co=co, plane_no=no, clear_outer=True, clear_inner=False)
    bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS")
    b.normal_update()


def garment(name, pred, offset_fn, cuts):
    b = body_bm()
    keep_faces(b, pred)
    for v in b.verts:
        v.co = offset_fn(v)
    b.normal_update()
    for co, no in cuts:
        cut(b, co, no)
    bmesh.ops.dissolve_degenerate(b, edges=b.edges, dist=0.003)  # slivers the cuts leave would spike under solidify
    bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS")
    return new_object(name, b, None, [("SOLIDIFY", {"thickness": 0.007, "offset": -1.0, "use_even_offset": False})], keep_body_groups=True)


SLEEVE_X = 0.262
shirt = garment("Shirt",
                lambda f: 0.58 <= f.calc_center_median().z <= 0.93 and abs(f.calc_center_median().x) <= 0.32,
                lambda v: v.co + v.normal * float(cloth_off(max(v.co.z, 0.62))),
                [(Vector((0, 0, 0.618)), Vector((0, 0, -1))), (Vector((SLEEVE_X, 0, 0)), Vector((1, 0, 0))),
                 (Vector((-SLEEVE_X, 0, 0)), Vector((-1, 0, 0))), (Vector((0, 0, 0.885)), Vector((0, 0, 1)))])
shorts = garment("Shorts",
                 lambda f: 0.30 <= f.calc_center_median().z <= 0.68,
                 lambda v: v.co + v.normal * float(cloth_off(min(v.co.z, 0.66)) - 0.004 * smoothstep(0.62, 0.66, v.co.z)),
                 [(Vector((0, 0, 0.338)), Vector((0, 0, -1))), (Vector((0, 0, 0.655)), Vector((0, 0, 1)))])
print("garments built")


# ---- collar, scarf, sandals
def front_y(z, x, xw=0.03):
    v = np.array([list(p.co) for p in body.data.vertices])
    sel = v[(np.abs(v[:, 2] - z) < 0.012) & (np.abs(v[:, 0] - x) < xw)]
    return float(sel[:, 1].min()) if len(sel) else Y_TC - 0.08


def neck_ring(z):
    hv = np.array([list(v.co) for v in head.data.vertices])
    sel = hv[np.abs(hv[:, 2] - z) < 0.004]
    if len(sel) < 8:
        sel = hv[np.abs(hv[:, 2] - z) < 0.01]
    cx, cy = 0.0, (sel[:, 1].min() + sel[:, 1].max()) / 2
    return sel, cy


def build_collar():
    b = bmesh.new()
    sel, cy = neck_ring(0.888)
    seg = 48
    gap = math.radians(22)
    prof = [(0.896, 0.003), (0.884, 0.010), (0.872, 0.012), (0.862, 0.006)]
    cols = []
    for i in range(seg + 1):
        a = -math.pi / 2 + gap + i / seg * (math.tau - 2 * gap)  # around from the front-left to the front-right
        d = (math.cos(a), math.sin(a))
        side = sel[(sel[:, 0] * d[0] + (sel[:, 1] - cy) * d[1]) > 0.5 * np.hypot(sel[:, 0], sel[:, 1] - cy)]
        rr = float(((side[:, 0] * d[0] + (side[:, 1] - cy) * d[1]).max())) if len(side) else 0.045
        cols.append([b.verts.new(Vector(((rr + o) * d[0], cy + (rr + o) * d[1], z))) for (z, o) in prof])
    for i in range(seg):
        for k in range(len(prof) - 1):
            b.faces.new((cols[i][k], cols[i + 1][k], cols[i + 1][k + 1], cols[i][k + 1]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    new_object("CollarBand", b, {"neck_01": 1.0}, [("SOLIDIFY", {"thickness": 0.005, "offset": 0.0}), SUB1])
    # flaps lying on the chest
    b = bmesh.new()
    for sg in (-1, 1):
        A = Vector((sg * 0.018, front_y(0.886, sg * 0.02) - 0.006, 0.888))
        B = Vector((sg * 0.075, front_y(0.872, sg * 0.07) - 0.004, 0.874))
        C = Vector((sg * 0.050, front_y(0.832, sg * 0.05) - 0.016, 0.830))
        n = 6
        grid = {}
        for iu in range(n + 1):
            for iv in range(n + 1 - iu):
                u, v = iu / n, iv / n
                pt = A + (C - A) * u + (B - A) * v
                pt.y = min(pt.y, front_y(pt.z, pt.x) - 0.016)
                grid[(iu, iv)] = b.verts.new(pt)
        for iu in range(n):
            for iv in range(n - iu):
                b.faces.new((grid[(iu, iv)], grid[(iu + 1, iv)], grid[(iu, iv + 1)]))
                if iv < n - iu - 1:
                    b.faces.new((grid[(iu + 1, iv)], grid[(iu + 1, iv + 1)], grid[(iu, iv + 1)]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    new_object("CollarFlaps", b, {"spine_03": 1.0}, [("SOLIDIFY", {"thickness": 0.005, "offset": 0.0}), SUB1])


def build_scarf():
    b = bmesh.new()
    zk = 0.850
    yk = front_y(zk, 0.0) - 0.024
    res = bmesh.ops.create_uvsphere(b, u_segments=16, v_segments=12, radius=1.0)
    for v in res["verts"]:
        v.co = Vector((v.co.x * 0.024, v.co.y * 0.016 + yk, v.co.z * 0.020 + zk))
    new_object("ScarfKnot", b, {"spine_03": 1.0})
    b = bmesh.new()
    for (x0, x1, zend, wmax) in ((-0.010, -0.050, 0.690, 0.046), (0.012, 0.042, 0.705, 0.042)):
        n = 14
        prev = None
        for i in range(n + 1):
            t = i / n
            z = zk - 0.008 - (zk - zend) * t
            x = x0 + (x1 - x0) * t
            y = front_y(z, x) - 0.020 + 0.004 * math.sin(t * math.pi)
            w = wmax * math.sin(min(t * 1.25, 1.0) * math.pi * 0.5) * (1.0 - 0.88 * float(smoothstep(0.55, 1.0, t))) + 0.006
            row = (b.verts.new(Vector((x - w / 2, y, z))), b.verts.new(Vector((x + w / 2, y, z))))
            if prev is not None:
                b.faces.new((prev[0], prev[1], row[1], row[0]))
            prev = row
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    new_object("ScarfTails", b, {"spine_03": 1.0}, [("SOLIDIFY", {"thickness": 0.004, "offset": 0.0}), SUB1])


SOLE_T = 0.032  # sole thickness (the side view: about 0.03 m)


def hug(points, centre, axis_a, axis_b, angles, pad):
    """Points round a cross-section: for each angle the farthest point that way, pushed out by pad."""
    out = []
    for th in angles:
        d = axis_a * math.cos(th) + axis_b * math.sin(th)
        rel = points - centre
        proj = rel @ np.array(d)
        side = rel - np.outer(proj, np.array(d))
        near = np.linalg.norm(side, axis=1) < 0.012
        r = float(proj[near].max()) if near.any() else float(proj.max())
        out.append(centre + np.array(d) * (r + pad))
    return out


def strap_band(b, ring_pts, axis, half):
    """A band of width 2*half along `axis` through the ring points (open ring)."""
    prev = None
    for p in ring_pts:
        row = (b.verts.new(Vector(p - axis * half)), b.verts.new(Vector(p + axis * half)))
        if prev is not None:
            b.faces.new((prev[0], prev[1], row[1], row[0]))
        prev = row


def build_sandals():
    v = np.array([list(p.co) for p in body.data.vertices])
    for side, bone in ((1, "foot_l"), (-1, "foot_r")):
        foot = v[(v[:, 2] < 0.13) & (v[:, 0] * side > 0.02)]
        low = foot[foot[:, 2] < 0.05]
        x0, x1 = low[:, 0].min(), low[:, 0].max()
        y0, y1 = low[:, 1].min(), low[:, 1].max()
        cx = (x0 + x1) / 2
        tag = "L" if side > 0 else "R"
        ymid = (y0 + y1) / 2
        for pv in body.data.vertices:
            if pv.co.x * side > 0.02 and pv.co.z < 0.10:
                t = float(smoothstep(ymid + 0.02, y0, pv.co.y))  # 0 at mid foot, 1 at the toes
                pv.co.x = cx + (pv.co.x - cx) * (1.0 + 0.30 * t)
                pv.co.z = pv.co.z + 0.010 * t * float(smoothstep(0.0, 0.03, pv.co.z))
        # the feet stand on the sole: lift them by its thickness
        for pv in body.data.vertices:
            if pv.co.x * side > 0.02 and pv.co.z < 0.16:
                pv.co.z += SOLE_T * (1.0 - float(smoothstep(0.10, 0.16, pv.co.z)))
        b = bmesh.new()
        res = bmesh.ops.create_cone(b, cap_ends=True, segments=40, radius1=1.0, radius2=1.0, depth=1.0)
        L = (y1 - y0) / 2 + 0.014
        W = (x1 - x0) / 2 + 0.017
        for p in res["verts"]:
            t = p.co.y  # -1 toe .. +1 heel
            w = W * (1.0 - 0.10 * max(t, 0.0))
            toe = 0.006 * max(-t - 0.4, 0.0) / 0.6  # a little toe spring
            p.co = Vector((cx + p.co.x * w, (y0 + y1) / 2 + t * L, SOLE_T / 2 + p.co.z * SOLE_T + (toe if p.co.z > 0 else toe * 0.5)))
        new_object("SandalSole_" + tag, b, {bone: 1.0}, [("BEVEL", {"width": 0.008, "segments": 3}), SUB1])
        lifted = foot.copy()
        lifted[:, 2] += SOLE_T * (1.0 - smoothstep(0.10, 0.16, lifted[:, 2]))
        b = bmesh.new()
        angles = [math.pi * k / 16 for k in range(17)]
        X = np.array([1.0, 0.0, 0.0]); Z = np.array([0.0, 0.0, 1.0]); Y = np.array([0.0, 1.0, 0.0])
        # toe strap and the wide instep strap: arcs over the foot from sole edge to sole edge
        for frac, half in ((0.22, 0.016), (0.50, 0.022)):
            yc = y0 + frac * (y1 - y0)
            sl = lifted[np.abs(lifted[:, 1] - yc) < 0.012]
            if len(sl) < 4:
                continue
            c = np.array([cx, yc, SOLE_T])
            pts = hug(sl, c, X, Z, angles, 0.006)
            strap_band(b, pts, Y, half)
        # the ankle strap: a ring round the ankle, and the heel strap down to the sole
        ank = lifted[(lifted[:, 2] > 0.085) & (lifted[:, 2] < 0.12)]
        if len(ank) > 4:
            c = np.array([(ank[:, 0].min() + ank[:, 0].max()) / 2, (ank[:, 1].min() + ank[:, 1].max()) / 2, 0.100])
            # behind the ankle only (from one side of the instep strap round the heel to the other)
            back_angles = [math.pi * (-0.15 + 1.3 * k / 16) for k in range(17)]
            ring = hug(ank, c, X, Y, back_angles, 0.006)
            strap_band(b, ring, Z, 0.012)
            hb = np.array([c[0], ank[:, 1].max() + 0.006, 0.100])
            heel = [hb + np.array([0.0, 0.006 * t, -t * (0.100 - SOLE_T)]) for t in np.linspace(0, 1, 6)]
            strap_band(b, heel, X, 0.016)
        bmesh.ops.recalc_face_normals(b, faces=b.faces)
        new_object("SandalStraps_" + tag, b, {bone: 1.0}, [("SOLIDIFY", {"thickness": 0.009, "offset": 0.0}), SUB1])
    body.data.update()


build_collar()
build_scarf()
build_sandals()

# ------------------------------------------------------------------ colour: the views, by visibility
MESHES = [o for o in bpy.data.objects if o.type == "MESH"]
dg = bpy.context.evaluated_depsgraph_get()
allv, allf = [], []
for o in MESHES:
    base = len(allv)
    allv.extend([o.matrix_world @ v.co for v in o.data.vertices])
    allf.extend([[base + i for i in p.vertices] for p in o.data.polygons])
BVH = BVHTree.FromPolygons(allv, allf)
PROJECTED = {"HeadMesh", "Ears", "Shirt", "Shorts"}  # the body is plain matte skin
TEX_VIEWS = ("front", "left", "back", "right")  # the colour sources; the 3/4 views only check


def visibility(o):
    vis = np.zeros((len(o.data.vertices), 6), np.float32)
    for vi, v in enumerate(o.data.vertices):
        co = o.matrix_world @ v.co
        nrm = (o.matrix_world.to_3x3() @ v.normal).normalized()
        for k, n in enumerate(ORDER):
            p = PDIR[n]
            d = Vector((p[0], p[1], 0.0))
            if nrm.dot(d) <= 0.02:
                continue
            hit = BVH.ray_cast(co + d * 0.004 + nrm * 0.001, d, 2.0)
            vis[vi, k] = 0.0 if hit[0] is not None else 1.0
    return vis


images = {n: bpy.data.images.load(VD + r"\%s_rgb3x.png" % n) for n in ORDER}


def projection_material(name, top=None, top_noise=True, imgs=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N = nt.nodes
    L = nt.links
    bsdf = N["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.85
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.05
    tc = N.new("ShaderNodeTexCoord")
    geo = N.new("ShaderNodeNewGeometry")
    sep = N.new("ShaderNodeSeparateXYZ")
    L.new(tc.outputs["Object"], sep.inputs["Vector"])
    va = N.new("ShaderNodeVertexColor"); va.layer_name = "visA"
    vb = N.new("ShaderNodeVertexColor"); vb.layer_name = "visB"
    sa = N.new("ShaderNodeSeparateColor"); L.new(va.outputs["Color"], sa.inputs["Color"])
    sb = N.new("ShaderNodeSeparateColor"); L.new(vb.outputs["Color"], sb.inputs["Color"])
    visout = [sa.outputs[0], sa.outputs[1], sa.outputs[2], sb.outputs[0], sb.outputs[1], sb.outputs[2]]
    acc_c = None
    acc_w = None

    def math_node(op, a, b=None, val=None):
        mn = N.new("ShaderNodeMath")
        mn.operation = op
        if isinstance(a, float):
            mn.inputs[0].default_value = a
        else:
            L.new(a, mn.inputs[0])
        if b is not None:
            if isinstance(b, float):
                mn.inputs[1].default_value = b
            else:
                L.new(b, mn.inputs[1])
        return mn.outputs[0]

    for k, n in enumerate(ORDER):
        if n not in TEX_VIEWS:
            continue
        v = VIEWS[n]
        p = PDIR[n]
        r = rvec(p)
        c = Y_TC * r[1]
        # u = (u0 + (x r0 + y r1 - c)/s) / w ; v = 1 - (bottom - z/s)/h
        ux = math_node("MULTIPLY", sep.outputs["X"], r[0] / v["s"] / v["w"])
        uy = math_node("MULTIPLY", sep.outputs["Y"], r[1] / v["s"] / v["w"])
        uu = math_node("ADD", ux, uy)
        uu = math_node("ADD", uu, (v["u0"] - c / v["s"]) / v["w"])
        vv = math_node("MULTIPLY", sep.outputs["Z"], 1.0 / v["s"] / v["h"])
        vv = math_node("ADD", vv, 1.0 - v["bottom"] / v["h"])
        comb = N.new("ShaderNodeCombineXYZ")
        L.new(uu, comb.inputs["X"])
        L.new(vv, comb.inputs["Y"])
        img = N.new("ShaderNodeTexImage")
        img.image = (imgs or images)[n]
        img.extension = "EXTEND"
        L.new(comb.outputs["Vector"], img.inputs["Vector"])
        dot = N.new("ShaderNodeVectorMath")
        dot.operation = "DOT_PRODUCT"
        L.new(geo.outputs["Normal"], dot.inputs[0])
        dot.inputs[1].default_value = (p[0], p[1], 0.0)
        wgt = math_node("MAXIMUM", dot.outputs["Value"], 0.0)
        wgt = math_node("POWER", wgt, 16.0)  # one view per region: no profile eye ghosting on the cheeks
        wfb = math_node("MULTIPLY", wgt, 0.004)  # a faint fallback where no view can see the surface
        wgt = math_node("MULTIPLY", wgt, visout[k])
        wgt = math_node("ADD", wgt, wfb)
        mix = N.new("ShaderNodeVectorMath")
        mix.operation = "SCALE"
        L.new(img.outputs["Color"], mix.inputs[0])
        L.new(wgt, mix.inputs["Scale"])
        if acc_c is None:
            acc_c, acc_w = mix.outputs["Vector"], wgt
        else:
            addc = N.new("ShaderNodeVectorMath")
            addc.operation = "ADD"
            L.new(acc_c, addc.inputs[0])
            L.new(mix.outputs["Vector"], addc.inputs[1])
            acc_c = addc.outputs["Vector"]
            acc_w = math_node("ADD", acc_w, wgt)
    # the crown, which no view sees: hair colour with a strand-like noise
    nz = N.new("ShaderNodeSeparateXYZ")
    L.new(geo.outputs["Normal"], nz.inputs["Vector"])
    wtop = math_node("MAXIMUM", nz.outputs["Z"], 0.0)
    wtop = math_node("POWER", wtop, 3.0)
    wtop = math_node("MULTIPLY", wtop, 0.02 if top is None else 0.25)
    noise = N.new("ShaderNodeTexWave")
    noise.wave_type = "RINGS"
    noise.inputs["Scale"].default_value = 18.0
    noise.inputs["Distortion"].default_value = 6.0
    noise.inputs["Detail"].default_value = 3.0
    L.new(tc.outputs["Object"], noise.inputs["Vector"])
    ramp = N.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = lin(top if top else (22, 14, 14))
    ramp.color_ramp.elements[1].color = lin(top if top else (70, 46, 38))
    L.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    topc = N.new("ShaderNodeVectorMath")
    topc.operation = "SCALE"
    L.new(ramp.outputs["Color"], topc.inputs[0])
    L.new(wtop, topc.inputs["Scale"])
    addt = N.new("ShaderNodeVectorMath")
    addt.operation = "ADD"
    L.new(acc_c, addt.inputs[0])
    L.new(topc.outputs["Vector"], addt.inputs[1])
    acc_c = addt.outputs["Vector"]
    acc_w = math_node("ADD", acc_w, wtop)
    wsafe = math_node("MAXIMUM", acc_w, 1e-6)
    inv = math_node("DIVIDE", 1.0, wsafe)
    fin = N.new("ShaderNodeVectorMath")
    fin.operation = "SCALE"
    L.new(acc_c, fin.inputs[0])
    L.new(inv, fin.inputs["Scale"])
    L.new(fin.outputs["Vector"], bsdf.inputs["Base Color"])
    m.diffuse_color = (0.8, 0.8, 0.8, 1.0)
    return m


def flat(name, colour, rough=0.85):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = lin(colour)
    bsdf.inputs["Roughness"].default_value = rough
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.05
    m.diffuse_color = lin(colour)
    return m


proj = projection_material("BoyProjected")
shirt_images = {n: bpy.data.images.load(VD + r"\%s_shirt3x.png" % n) for n in ORDER}
proj_cloth = projection_material("BoyProjectedShirt", top=(236, 236, 242), top_noise=False, imgs=shirt_images)
proj_shorts = projection_material("BoyProjectedShorts", top=(30, 36, 86), top_noise=False)
skin = flat("BoySkin", (250, 196, 160), 0.8)
red = flat("BoyScarf", (220, 20, 30), 0.85)
navy = flat("BoySandal", (30, 38, 92), 0.8)
white = flat("BoyCollar", (238, 238, 244), 0.85)
for o in MESHES:
    o.data.materials.clear()
    if o.name in PROJECTED:
        vis = visibility(o)
        if o.name == "HeadMesh":
            # the face (front half of the head, below the hairline) is the front view's alone: a side view
            # would paint its profile eye onto the cheeks
            co = np.array([list(v.co) for v in o.data.vertices])
            cyz = {}
            for kz in np.unique(np.round(co[:, 2], 2)):
                sel = co[np.abs(co[:, 2] - kz) < 0.006]
                cyz[kz] = (sel[:, 1].min() + sel[:, 1].max()) / 2
            cy = np.array([cyz[k] for k in np.round(co[:, 2], 2)])
            face = (1.0 - smoothstep(-0.07, -0.035, co[:, 1] - cy)) * (1.0 - smoothstep(1.13, 1.17, co[:, 2]))  # the front of the face and the fringe
            for k, n in enumerate(ORDER):
                if n != "front":
                    vis[:, k] *= (1.0 - face)
            vis[:, ORDER.index("front")] = np.maximum(vis[:, ORDER.index("front")], face)
            # the face's edge in the front picture is the drawn outline and the sideburns: the cheeks'
            # sides take the side views instead
            edge = smoothstep(0.080, 0.100, np.abs(co[:, 0])) * (1.0 - smoothstep(1.05, 1.08, co[:, 2]))
            vis[:, ORDER.index("front")] *= (1.0 - edge)
        for nm, cols in (("visA", vis[:, 0:3]), ("visB", vis[:, 3:6])):
            ca = o.data.color_attributes.new(nm, "FLOAT_COLOR", "POINT")
            data = np.concatenate([cols, np.ones((len(cols), 1), np.float32)], 1)
            ca.data.foreach_set("color", data.ravel())
        o.data.materials.append(proj if o.name in ("HeadMesh", "Ears") else (proj_shorts if o.name == "Shorts" else proj_cloth))
    elif False:
        pass
    elif o.name.startswith("Collar"):
        o.data.materials.append(white)
    elif o.name.startswith("Scarf"):
        o.data.materials.append(red)
    elif o.name.startswith("Sandal"):
        o.data.materials.append(navy)
    else:
        o.data.materials.append(skin)
print("materials set")

# ------------------------------------------------------------------ reference views around the model, parts, export
refcol = bpy.data.collections.new("Reference")
bpy.context.scene.collection.children.link(refcol)
for n in ORDER:
    v = VIEWS[n]
    p = PDIR[n]
    r = rvec(p)
    e = bpy.data.objects.new("Ref_" + n, None)
    e.empty_display_type = "IMAGE"
    e.data = bpy.data.images.load(VD + r"\%s.png" % n)
    size = v["h"] * v["s"]
    e.empty_display_size = max(v["w"], v["h"]) * v["s"]
    ang = math.atan2(p[0], -p[1])
    e.rotation_euler = (math.pi / 2, 0, ang)
    cu = (v["w"] / 2 - v["u0"]) * v["s"] + Y_TC * r[1]
    e.location = (r[0] * cu - p[0] * 0.6, r[1] * cu - p[1] * 0.6 + 0 * Y_TC, (v["bottom"] - v["h"] / 2) * v["s"])
    e.empty_image_side = "FRONT"
    e.show_empty_image_only_axis_aligned = True
    e.color = (1, 1, 1, 0.6)
    refcol.objects.link(e)

PARTS = {
    "Boy_Body": ["Body", "HeadMesh", "Ears"],
    "Outfit_School": ["Shirt", "Shorts", "CollarBand", "CollarFlaps", "ScarfKnot", "ScarfTails",
                      "SandalSole_L", "SandalSole_R", "SandalStraps_L", "SandalStraps_R"],
}
SLOTS = {"Shirt": "top", "CollarBand": "top", "CollarFlaps": "top", "ScarfKnot": "neck", "ScarfTails": "neck",
         "Shorts": "bottom", "SandalSole_L": "feet", "SandalSole_R": "feet", "SandalStraps_L": "feet", "SandalStraps_R": "feet"}
for cname, nms in PARTS.items():
    col = bpy.data.collections.new(cname)
    bpy.context.scene.collection.children.link(col)
    for n in nms:
        o = bpy.data.objects[n]
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
        if n in SLOTS:
            o["slot"] = SLOTS[n]
rigc = bpy.data.collections.new("Rig")
bpy.context.scene.collection.children.link(rigc)
for c in list(arm.users_collection):
    c.objects.unlink(arm)
rigc.objects.link(arm)
bpy.context.scene["Y_TC"] = Y_TC
bpy.context.scene["views"] = json.dumps({n: {"p": PDIR[n], "u0": VIEWS[n]["u0"]} for n in ORDER})
bpy.ops.wm.save_as_mainfile(filepath=ART + r"\boy2.blend")
tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH"}
print("TRIS", tris, "total", sum(tris.values()))
print("BUILD DONE")
