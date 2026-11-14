# tools/blender/build_boy2.py: the player's boy rebuilt from the six-view turnaround
# (artifacts/blender/turnaround.webp, cut by prep_views.py, measured by prep_targets.py).
# - Body: the Quaternius male (same skeleton, bone names, orientations), its proportions mapped to the
#   turnaround and then fitted band by band to the front and side silhouettes (clothes thickness taken off).
# - Head and hair: carved from all six silhouettes on a voxel grid (visual hull), remeshed and smoothed.
# - Colour: clean matte materials, one colour per part (medians of the front view); the face is a drawn
#   decal (paint_face.py) projected from the front; the hair is the carved head's hair region (hair masks
#   of prep_hair.py) plus tapered clumps flowing from the crown, kept inside the outlines.
#   (The old photo projection, which smeared, is in build_boy2_v1_projection.py.)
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
    # the toes: the superhero's separate toes smoothed into a soft child's foot
    bm_ = bmesh.new()
    bm_.from_mesh(body.data)
    bm_.verts.ensure_lookup_table()
    for side in (1, -1):
        fv = [v for v in bm_.verts if v.co.x * side > 0.02 and v.co.z < 0.13]
        ymid = (min(v.co.y for v in fv) + max(v.co.y for v in fv)) / 2
        toes = [v for v in fv if v.co.z < 0.07 and v.co.y < ymid]
        for _ in range(14):
            bmesh.ops.smooth_vert(bm_, verts=toes, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm_.to_mesh(body.data)
    bm_.free()
    v = np.array([list(p.co) for p in body.data.vertices])
    for side, bone in ((1, "foot_l"), (-1, "foot_r")):
        foot = v[(v[:, 2] < 0.13) & (v[:, 0] * side > 0.02)]
        low = foot[foot[:, 2] < 0.05]
        x0, x1 = low[:, 0].min(), low[:, 0].max()
        y0, y1 = low[:, 1].min(), low[:, 1].max()
        cx = (x0 + x1) / 2
        tag = "L" if side > 0 else "R"
        # the feet stand on the sole: lift them by its thickness
        for pv in body.data.vertices:
            if pv.co.x * side > 0.02 and pv.co.z < 0.16:
                pv.co.z += SOLE_T * (1.0 - float(smoothstep(0.10, 0.16, pv.co.z)))
        b = bmesh.new()
        res = bmesh.ops.create_cone(b, cap_ends=True, segments=40, radius1=1.0, radius2=1.0, depth=1.0)
        L = (y1 - y0) / 2 + 0.014
        W = (x1 - x0) / 2 + 0.015
        for p in res["verts"]:
            t = p.co.y  # -1 toe .. +1 heel
            w = W * (1.0 - 0.10 * max(t, 0.0))
            toe = 0.006 * max(-t - 0.4, 0.0) / 0.6  # a little toe spring
            p.co = Vector((cx + p.co.x * w, (y0 + y1) / 2 + t * L, SOLE_T / 2 + p.co.z * SOLE_T + (toe if p.co.z > 0 else toe * 0.5)))
        new_object("SandalSole_" + tag, b, {bone: 1.0}, [("BEVEL", {"width": 0.009, "segments": 3}), SUB1])
        lifted = foot.copy()
        lifted[:, 2] += SOLE_T * (1.0 - smoothstep(0.10, 0.16, lifted[:, 2]))
        b = bmesh.new()
        X = np.array([1.0, 0.0, 0.0]); Y = np.array([0.0, 1.0, 0.0]); Zv = np.array([0.0, 0.0, 1.0])
        arc = [math.pi * k / 18 for k in range(19)]
        # the turnaround's side views: a toe strap, a wide instep strap, an ankle strap rising from the sole
        # behind the instep over the front of the ankle, and a low strap round the back of the heel
        for frac, half in ((0.20, 0.014), (0.46, 0.019)):
            yc = y0 + frac * (y1 - y0)
            sl = lifted[np.abs(lifted[:, 1] - yc) < 0.012]
            if len(sl) < 4:
                continue
            pts = hug(sl, np.array([cx, yc, SOLE_T]), X, Zv, arc, 0.005)
            strap_band(b, pts, Y, half)
        ya = y0 + 0.74 * (y1 - y0)
        U = np.array([0.0, -0.55, 1.0]); U /= np.linalg.norm(U)  # leans forward at the top
        Nrm = np.cross(X, U)
        up = lifted[lifted[:, 2] < 0.14]
        pts = hug(up, np.array([cx, ya, SOLE_T]), X, U, arc, 0.005)
        strap_band(b, pts, Nrm, 0.011)
        zh = SOLE_T + 0.026
        heel = lifted[np.abs(lifted[:, 2] - zh) < 0.012]
        if len(heel) > 4:
            ring = hug(heel, np.array([cx, ya, zh]), X, Y, [math.pi * k / 18 for k in range(19)], 0.005)
            strap_band(b, ring, Zv, 0.010)
        bmesh.ops.recalc_face_normals(b, faces=b.faces)
        new_object("SandalStraps_" + tag, b, {bone: 1.0}, [("SOLIDIFY", {"thickness": 0.008, "offset": 0.0}), SUB1])
        # the round buckle on the outer side of the ankle strap
        b = bmesh.new()
        q = pts[3] if side > 0 else pts[-4]
        res = bmesh.ops.create_cone(b, cap_ends=True, segments=16, radius1=0.0085, radius2=0.0085, depth=0.005)
        for p in res["verts"]:
            p.co = Vector((q[0] + side * (p.co.z + 0.006), q[1] + p.co.x, q[2] + p.co.y))
        new_object("SandalBuckle_" + tag, b, {bone: 1.0}, [("BEVEL", {"width": 0.0015, "segments": 2})])
    body.data.update()


build_collar()
build_scarf()
build_sandals()

# ------------------------------------------------------------------ hair: which part of the carved head is hair
# Each head vertex reads the hair mask (prep_hair.py) of the axis view that faces it most; the face (front,
# below the fringe) is skin, the crown that no view sees is hair. Smoothed over the mesh, so the hairline is clean.
HAIR = {n: np.load(VD + r"\%s_hair.npy" % n) for n in ("front", "back", "left", "right")}
FACE_BOX = (-0.13, 0.13, 0.89, 1.15)  # x0, x1, z0, z1 of the face decal (paint_face.py)


def neighbours(me_):
    nb = [[] for _ in me_.vertices]
    for e in me_.edges:
        a, c = e.vertices
        nb[a].append(c)
        nb[c].append(a)
    return nb


def head_hair_weights():
    me_ = head.data
    co = np.array([list(v.co) for v in me_.vertices])
    nr = np.array([list(v.normal) for v in me_.vertices])
    best = np.full(len(co), -2.0)
    val = np.zeros(len(co))
    for n, m in HAIR.items():
        p = PDIR[n]
        dot = nr[:, 0] * p[0] + nr[:, 1] * p[1]
        u, w = view_px(n, co)
        ui = np.clip(np.round(u).astype(int), 0, m.shape[1] - 1)
        wi = np.clip(np.round(w).astype(int), 0, m.shape[0] - 1)
        # a vertex on the outline reads a pixel or two inside it
        h = np.zeros(len(co))
        for du in (-2, 0, 2):
            h = np.maximum(h, m[wi, np.clip(ui + du, 0, m.shape[1] - 1)])
        take = dot > best
        val[take] = h[take]
        best[take] = dot[take]
    val[nr[:, 2] > 0.55] = 1.0  # the crown
    front = nr[:, 1] < -0.35
    val[front & (co[:, 2] < 1.072) & (np.abs(co[:, 0]) < 0.105)] = 0.0  # the face (its eyes and brows are dark too)
    val[front & (co[:, 2] > 1.115)] = 1.0  # above the fringe
    val[co[:, 2] < 0.95] = 0.0  # jaw and neck
    nb = neighbours(me_)
    for _ in range(6):
        val = np.array([0.5 * val[i] + 0.5 * (np.mean(val[nb[i]]) if nb[i] else val[i]) for i in range(len(val))])
    return co, nr, val


hco, hnr, hval = head_hair_weights()
# the hair's own surface sits a little inside the outline: the clumps on it reach out to the outline
HAIR_IN = 0.011
sh = smoothstep(0.35, 0.75, hval)
for v in head.data.vertices:
    v.co -= v.normal * float(HAIR_IN * sh[v.index])
head.data.update()
hair_face = [float(np.mean(hval[list(p.vertices)])) > 0.5 for p in head.data.polygons]

# the face decal: a front projection inside FACE_BOX; faces turned away read the empty corner
uvl = head.data.uv_layers.new(name="UVMap")
x0, x1, z0, z1 = FACE_BOX
for p in head.data.polygons:
    turned = p.normal.y > -0.2 or hair_face[p.index]
    for li in p.loop_indices:
        c = head.data.vertices[head.data.loops[li].vertex_index].co
        uvl.data[li].uv = (0.0005, 0.0005) if turned else ((c.x - x0) / (x1 - x0), (c.z - z0) / (z1 - z0))


# ---- the clumps: tapered, flattened, slightly bent spikes laid along the head, flowing away from the crown
# whorl (back of the crown), the fringe falling over the forehead; each tip kept inside the outlines
OUTLINE = {n: dilate(MASK[n], 2) for n in ("front", "back", "left", "right")}
CROWN = Vector((0.0, Y_TC + 0.07, 1.33))
rng = np.random.default_rng(7)


def inside_outline(pt):
    P_ = np.array([list(pt)])
    for n, m in OUTLINE.items():
        u, w = view_px(n, P_)
        ui, wi = int(round(u[0])), int(round(w[0]))
        if not (0 <= ui < m.shape[1] and 0 <= wi < m.shape[0]) or not m[wi, ui]:
            return False
    return True


def spike(b, cols, base, d, up, L, w, th, droop, shade):
    side = d.cross(up).normalized()
    up = side.cross(d).normalized()
    NR, SEG = 6, 6
    rings = []
    for i in range(NR):
        t = i / NR
        c = base + d * (L * t) - up * (L * droop * t * t)
        r = (1.0 - t) ** 0.8
        ring = []
        for k in range(SEG):
            a = math.tau * k / SEG
            ring.append(b.verts.new(c + side * (math.cos(a) * w / 2 * r) + up * (math.sin(a) * th / 2 * r)))
            cols.append(t)
        rings.append(ring)
    tip = b.verts.new(base + d * L - up * (L * droop))
    cols.append(1.0)
    for i in range(NR - 1):
        for k in range(SEG):
            b.faces.new((rings[i][k], rings[i][(k + 1) % SEG], rings[i + 1][(k + 1) % SEG], rings[i + 1][k]))
    for k in range(SEG):
        b.faces.new((rings[-1][k], rings[-1][(k + 1) % SEG], tip))
    return shade


def build_hair_clumps():
    me_ = head.data
    idx = [i for i in rng.permutation(len(me_.vertices)) if hval[i] > 0.6]
    picked = []
    cell = {}
    MIN_D = 0.021
    for i in idx:
        p = me_.vertices[i].co
        key = (int(p.x // MIN_D), int(p.y // MIN_D), int(p.z // MIN_D))
        near = False
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for q in cell.get((key[0] + dx, key[1] + dy, key[2] + dz), ()):
                        if (q - p).length < MIN_D:
                            near = True
                            break
        if not near:
            picked.append(i)
            cell.setdefault(key, []).append(p.copy())
    b = bmesh.new()
    tcol, shades, counts = [], [], []
    for i in picked:
        v = me_.vertices[i]
        p, n = v.co.copy(), v.normal.copy()
        f = (p - CROWN)
        f = f - n * f.dot(n)
        if f.length < 1e-4:
            f = n.orthogonal()
        f.normalize()
        ang = float(rng.uniform(-0.35, 0.35))
        f = (f * math.cos(ang) + n.cross(f) * math.sin(ang)).normalized()
        fringe = n.y < -0.4 and p.z < 1.20
        crown = n.z > 0.7
        lift = 0.55 if crown else (0.04 if fringe else 0.14)
        d = (f + n * lift).normalized()
        L = float(rng.uniform(0.048, 0.080)) * (0.85 if fringe else 1.0)
        w = float(rng.uniform(0.020, 0.030))
        base = p - n * 0.005
        droop = 0.0 if crown else 0.14
        # the tip stays inside the four outlines and the fringe off the eyes
        for _ in range(6):
            tip = base + d * L - n * (L * droop)
            if inside_outline(tip) and not (fringe and tip.z < 1.075):
                break
            L *= 0.82
        n0 = len(tcol)
        spike(b, tcol, base, d, n, L, w, w * 0.45, droop, None)
        shades.append(float(rng.uniform(0.82, 1.15)))
        counts.append(len(tcol) - n0)
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    me2 = bpy.data.meshes.new("HairClumps")
    b.to_mesh(me2)
    b.free()
    # the colour: dark at the root, lighter towards the tip, each clump its own shade
    t = np.array(tcol)
    sh_ = np.repeat(np.array(shades), counts)
    root, midc, tipc = np.array([26, 17, 19.]), np.array([56, 39, 43.]), np.array([96, 74, 80.])
    c = np.where(t[:, None] < 0.5, root + (midc - root) * (t[:, None] / 0.5), midc + (tipc - midc) * ((t[:, None] - 0.5) / 0.5))
    c = np.clip(c * sh_[:, None], 0, 255) / 255.0
    ca = me2.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    data = np.concatenate([c ** 2.2, np.ones((len(c), 1))], 1)
    ca.data.foreach_set("color", data.ravel().astype(np.float32))
    o = bpy.data.objects.new("HairClumps", me2)
    bpy.context.scene.collection.objects.link(o)
    for p in me2.polygons:
        p.use_smooth = True
    print("HAIR clumps", len(picked))
    return rig(o, {"Head": 1.0})


hair_obj = build_hair_clumps()


# ------------------------------------------------------------------ materials: clean, matte, one colour each
# (colours: medians of clean patches of the front view; the face is the decal)
def flat(name, colour, rough=0.8, spec=0.12):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = lin(colour)
    bsdf.inputs["Roughness"].default_value = rough
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = spec
    m.diffuse_color = lin(colour)
    return m


SKIN = (250, 192, 155)
skin = flat("BoySkin", SKIN, 0.7)
face_mat = flat("BoyFace", SKIN, 0.7)
nt = face_mat.node_tree
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(ART + r"\boy2_face.png")
tex.extension = "CLIP"
mix = nt.nodes.new("ShaderNodeMix")
mix.data_type = "RGBA"
mix.inputs["A"].default_value = lin(SKIN)
nt.links.new(tex.outputs["Color"], mix.inputs["B"])
nt.links.new(tex.outputs["Alpha"], mix.inputs["Factor"])
nt.links.new(mix.outputs["Result"], nt.nodes["Principled BSDF"].inputs["Base Color"])
hair_cap = flat("BoyHairCap", (34, 23, 26), 0.6, 0.25)
hair_mat = flat("BoyHair", (56, 39, 43), 0.55, 0.25)
attr = hair_mat.node_tree.nodes.new("ShaderNodeVertexColor")
attr.layer_name = "Col"
hair_mat.node_tree.links.new(attr.outputs["Color"], hair_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
shirt_m = flat("BoyShirt", (240, 238, 248), 0.9, 0.08)
shorts_m = flat("BoyShorts", (32, 42, 104), 0.9, 0.08)
red = flat("BoyScarf", (232, 22, 36), 0.85, 0.1)
navy = flat("BoySandal", (30, 38, 94), 0.75, 0.12)
white = shirt_m
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    o.data.materials.clear()
    n = o.name
    if n == "HeadMesh":
        o.data.materials.append(face_mat)
        o.data.materials.append(hair_cap)
        for p in o.data.polygons:
            p.material_index = 1 if hair_face[p.index] else 0
    elif n == "HairClumps":
        o.data.materials.append(hair_mat)
    elif n.startswith("Collar") or n == "Shirt":
        o.data.materials.append(shirt_m)
    elif n == "Shorts":
        o.data.materials.append(shorts_m)
    elif n.startswith("Scarf"):
        o.data.materials.append(red)
    elif n.startswith("Sandal"):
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
    "Boy_Body": ["Body", "HeadMesh", "Ears", "HairClumps"],
    "Outfit_School": ["Shirt", "Shorts", "CollarBand", "CollarFlaps", "ScarfKnot", "ScarfTails",
                      "SandalSole_L", "SandalSole_R", "SandalStraps_L", "SandalStraps_R", "SandalBuckle_L", "SandalBuckle_R"],
}
SLOTS = {"Shirt": "top", "CollarBand": "top", "CollarFlaps": "top", "ScarfKnot": "neck", "ScarfTails": "neck",
         "Shorts": "bottom", "SandalSole_L": "feet", "SandalSole_R": "feet", "SandalStraps_L": "feet", "SandalStraps_R": "feet",
         "SandalBuckle_L": "feet", "SandalBuckle_R": "feet", "HairClumps": "hair"}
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
