# tools/blender/build_boy.py: the player's new boy, built from the Quaternius male
# (same skeleton, same bone names and orientations, so every game clip still plays)
# and reshaped to the reference picture (artifacts/blender/reference_front.png):
# a big round head, short body and legs, thin arms, soft hair, ears, a shirt and
# shorts as real garments, red scarf, navy sandals; the picture is projected onto
# everything as its texture. Matte materials, smooth surfaces, no spikes.
#   blender -b --python tools/blender/build_boy.py
# Writes artifacts/blender/boy.blend and artifacts/blender/boy.glb.

import bpy, bmesh, json, math, random
from mathutils import Vector

ART = r"D:\game\artifacts\blender"
SRC = r"D:\game\assets\thirdparty\quaternius\characters\Superhero_Male_FullBody.gltf"
COL = json.load(open(ART + r"\boy_colours.json"))

# reference picture: 1086 x 1448 px, figure 1321 px tall (rows 67..1388) = 1.30 m
IMG_W, IMG_H = 1086, 1448
GROUND_ROW = 1388
CX = 541.0
S = 1.30 / 1321.0  # metres per pixel


def lin(c):
    return [(x / 255.0) ** 2.2 for x in c] + [1.0]


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def interp(anchors, v):
    if v <= anchors[0][0]:
        (a0, b0), (a1, b1) = anchors[0], anchors[1]
    elif v >= anchors[-1][0]:
        (a0, b0), (a1, b1) = anchors[-2], anchors[-1]
    else:
        for i in range(len(anchors) - 1):
            if anchors[i][0] <= v <= anchors[i + 1][0]:
                (a0, b0), (a1, b1) = anchors[i], anchors[i + 1]
                break
    return b0 + (b1 - b0) * (v - a0) / (a1 - a0)


# ------------------------------------------------------------------ the map
# original z -> new z (metres, 1.30 m tall with the hair); crotch ends at 0.50, knee 0.27
ZMAP = [(-0.0095, 0.0), (0.09, 0.10), (0.54, 0.27), (0.97, 0.57), (1.10, 0.66), (1.18, 0.72), (1.31, 0.79),
        (1.4555, 0.865), (1.52, 0.90), (1.628, 0.956), (1.644, 0.985), (1.656, 1.012), (1.698, 1.056), (1.81, 1.20), (2.0, 1.47)]
# x scale of torso / head by original z (the torso is boxy, like the picture's shirt)
SX = [(-0.0095, 1.14), (0.09, 1.14), (0.3, 0.95), (0.54, 0.84), (0.97, 0.90), (1.07, 0.92), (1.20, 0.92),
      (1.31, 0.74), (1.4555, 0.68), (1.52, 0.72), (1.60, 0.74), (1.635, 0.86), (1.665, 1.10), (1.70, 1.40), (1.81, 1.40)]
SY = [(-0.0095, 0.80), (0.12, 0.80), (0.3, 0.70), (0.97, 0.65), (1.31, 0.62), (1.52, 0.65), (1.60, 0.70), (1.68, 1.25), (1.81, 1.25)]
YC = 0.02
ARM_X = 0.19  # beyond this |x| the arm starts
ARM_K = 0.51  # arm and hand length scale
LEG_C = [(-0.0095, 0.13), (0.09, 0.13), (0.3, 0.112), (0.54, 0.098), (0.97, 0.105)]  # leg centre x
LEG_W = [(-0.0095, 0.80), (0.09, 0.75), (0.54, 0.72), (0.97, 0.85)]  # leg width scale
LEG_X0 = 0.1143  # the original leg centre


def fmap(p):
    z = p[2]
    sx = interp(SX, z)
    ax = abs(p[0])
    xa = min(ax, ARM_X) * sx + max(ax - ARM_X, 0.0) * ARM_K
    lw = 1.0 - smoothstep(0.92, 1.08, z)
    if lw > 0.0:
        leg = max(interp(LEG_C, z) + (ax - LEG_X0) * interp(LEG_W, z), 0.0)
        xa = xa + (leg - xa) * lw
    x = xa * (1.0 if p[0] >= 0 else -1.0)
    y = YC + (p[1] - YC) * interp(SY, z)
    zz = interp(ZMAP, z)
    # arms are thicker than the torso map would leave them
    band = smoothstep(1.25, 1.38, z) * (1.0 - smoothstep(1.6, 1.7, z)) * smoothstep(0.17, 0.26, ax)
    zz += (zz - 0.865) * 0.5 * band
    # the upper arm (under the sleeve) is fuller; the forearm keeps its size
    upper = smoothstep(0.17, 0.24, ax) * (1.0 - smoothstep(0.34, 0.52, ax)) * smoothstep(1.25, 1.38, z) * (1.0 - smoothstep(1.6, 1.7, z))
    k = 1.0 + 0.32 * upper
    zz = 0.865 + (zz - 0.865) * k
    y = 0.051 + (y - 0.051) * k
    return Vector((x, y, zz))


# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
for n in ("Icosphere", "Eyebrows", "Eyes"):
    if n in bpy.data.objects:
        bpy.data.objects.remove(bpy.data.objects[n])
arm = bpy.data.objects["Armature"]
body = bpy.data.objects["SuperHero_Male"]
for o in (arm, body):
    assert o.matrix_world.is_identity, o.name
# the importer splits vertices along UV / normal seams; smoothing would tear the body apart there
_bm = bmesh.new()
_bm.from_mesh(body.data)
bmesh.ops.remove_doubles(_bm, verts=_bm.verts, dist=1e-5)
_bm.to_mesh(body.data)
_bm.free()
body.data.update()
GROUPS = [g.name for g in body.vertex_groups]
HEAD_IDX = GROUPS.index("Head")

# ---- skeleton: heads moved by the map, orientation of every bone kept
orig = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in arm.data.bones}
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for eb in arm.data.edit_bones:
    eb.use_connect = False
for eb in arm.data.edit_bones:
    h0, t0 = orig[eb.name]
    d = (t0 - h0).normalized()
    h1 = fmap(h0)
    length = max((fmap(t0) - h1).length, 0.004)
    roll = eb.roll
    eb.head = h1
    eb.tail = h1 + d * length
    eb.roll = roll
bpy.ops.object.mode_set(mode="OBJECT")


def head_vertices(obj):
    out = set()
    for v in obj.data.vertices:
        if v.groups:
            g = max(v.groups, key=lambda x: x.weight)
            if g.group == HEAD_IDX:
                out.add(v.index)
    return out


HEAD = head_vertices(body)  # by weight, taken before anything moves

# ---- meshes through the same map
for v in body.data.vertices:
    v.co = fmap(v.co)
body.data.update()

# ---- the muscle relief of the superhero is smoothed away (face and feet stay)
bm = bmesh.new()
bm.from_mesh(body.data)
bm.verts.ensure_lookup_table()
soft = [v for v in bm.verts if v.index not in HEAD and v.co.z > 0.115]
for _ in range(10):
    bmesh.ops.smooth_vert(bm, verts=soft, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
# the superhero's head goes (a new one is built below); what is left is the neck
bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[f for f in bm.faces if any(v.index in HEAD for v in f.verts)], context="FACES")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
_top = max(v.co.z for v in bm.verts if abs(v.co.x) < 0.08 and v.co.z > 0.8)
_ring = [v.co for v in bm.verts if abs(v.co.x) < 0.07 and 0.885 <= v.co.z <= 0.905]
_stub = [f for f in bm.faces if f.calc_center_median().z > 0.895 and abs(f.calc_center_median().x) < 0.09]
bmesh.ops.delete(bm, geom=_stub, context="FACES")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
NECK_TOP = _top
NECK_CY = (max(p.y for p in _ring) + min(p.y for p in _ring)) / 2
NECK_HW = max(abs(p.x) for p in _ring)
NECK_D = (max(p.y for p in _ring) - min(p.y for p in _ring)) / 2
print("NECK top %.3f cy %.3f hw %.3f d %.3f" % (NECK_TOP, NECK_CY, NECK_HW, NECK_D))
bm.to_mesh(body.data)
bm.free()
for me in (body.data,):
    for uv in list(me.uv_layers):
        me.uv_layers.remove(uv)
    try:
        me.free_normals_split()
    except Exception:
        pass
    for p in me.polygons:
        p.use_smooth = True
    me.update()

# ---- materials (all matte: fabric and skin, nothing like glazed clay)
atlas_img = bpy.data.images.load(ART + r"\boy_atlas.png")
atlas_img.colorspace_settings.name = "sRGB"


def matte(m, rough):
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.0
    for k in ("Coat Weight", "Sheen Weight"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.0
    m.roughness = rough
    m.metallic = 0.0
    return bsdf


def flat(name, colour, rough=0.9):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    matte(m, rough).inputs["Base Color"].default_value = lin(colour)
    m.diffuse_color = lin(colour)
    m.use_backface_culling = False
    return m


def atlas_material(name, bump=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    ntree = m.node_tree
    tex = ntree.nodes.new("ShaderNodeTexImage")
    tex.image = atlas_img
    bsdf = matte(m, 0.92)
    ntree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if bump > 0.0:  # a faint woven grain so cloth does not look moulded
        noise = ntree.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 900.0
        noise.inputs["Detail"].default_value = 2.0
        coord = ntree.nodes.new("ShaderNodeTexCoord")
        ntree.links.new(coord.outputs["Object"], noise.inputs["Vector"])
        b = ntree.nodes.new("ShaderNodeBump")
        b.inputs["Strength"].default_value = bump
        b.inputs["Distance"].default_value = 0.002
        ntree.links.new(noise.outputs["Fac"], b.inputs["Height"])
        ntree.links.new(b.outputs["Normal"], bsdf.inputs["Normal"])
    m.diffuse_color = lin(COL["skin"])
    return m


mat_body = atlas_material("BoyBody")
mat_cloth = atlas_material("BoyCloth", bump=0.35)
mat_skin = flat("BoySkin", COL.get("body_skin", COL["skin"]), 0.85)
mat_hair = flat("BoyHair", [30, 20, 21], 0.8)
mat_hair2 = flat("BoyHair2", [50, 33, 29], 0.78)
mat_hair3 = flat("BoyHair3", [84, 56, 44], 0.75)
mat_red = flat("BoyScarf", COL["red"], 0.9)
mat_navy = flat("BoySandal", [26, 32, 78], 0.85)

body.data.materials.clear()
body.data.materials.append(mat_skin)  # the body is a plain matte skin; the picture paints the head and the clothes


# ---- the picture projected from the front; the back of the body reads the right half
HEAD_YC = 0.004  # the new head's centre, front to back


def project_uv(obj, zmin=None, head=False, hair=False):
    me = obj.data
    layer = me.uv_layers.new(name="Projected")
    for poly in me.polygons:
        if head:
            # only what lies well behind the head's centre reads the back of the picture
            back = poly.center.y > HEAD_YC + 0.065 and poly.center.z > 0.985
        else:
            back = poly.normal.y > 0.15
        # the hair is two halves: the front reads the picture exactly (outline, fringe); behind the head's
        # middle the sides read their own mapping and the back reads the back of the atlas
        back_part = hair and poly.center.y > HEAD_YC + 0.015
        if hair and not back_part:
            back = False
        side_face = back_part and abs(poly.normal.x) > 0.6
        for li in poly.loop_indices:
            vtx = me.vertices[me.loops[li].vertex_index]
            co = vtx.co
            px = CX + co.x / S + (IMG_W if back else 0)
            if side_face:  # above the ear line: a patch inside the hair mass where the picture is all hair; below it: clear
                if poly.center.z > hair_threshold(poly.center) + 0.004:
                    # the hair seen from the side: the picture's own outline and strands, front to back
                    pxs = CX + math.copysign(1.0, co.x) * (-(co.y - HEAD_YC)) / S
                    pys = GROUND_ROW - max(co.z, 1.0) / S
                    layer.data[li].uv = (pxs / (2 * IMG_W), 1.0 - pys / IMG_H)
                else:
                    layer.data[li].uv = (100 / (2 * IMG_W), 1.0 - 1300 / IMG_H)  # the empty corner of the picture
                continue
            zq = co.z if zmin is None else co.z + zmin
            if zmin is not None:  # hair: toward the crown, front to back reads the hair rows from the fringe up to the top
                wt = smoothstep(0.2, 0.7, vtx.normal.z)
                ztop = 1.285 - max(0.0, min(1.0, (co.y - HEAD_YC + 0.11) / 0.22)) * 0.16
                zq = zq + (ztop - zq) * wt
            zq = min(zq, 1.27)  # nothing reads above the top of the picture
            if head:
                zq = max(zq, 0.962)  # below the chin the picture shows the collar: read the chin row instead
                hwc = interp([(0.945, 0.038), (0.962, 0.050), (0.99, 0.075), (1.03, 0.096), (1.05, 0.2)], zq)
                px = CX + max(-hwc, min(hwc, co.x)) / S + (IMG_W if back else 0)
                lat = smoothstep(0.45, 0.85, abs(vtx.normal.x)) * (1.0 - smoothstep(1.03, 1.075, co.z))
                if lat > 0.0 and not back:  # the cheek and jaw sides: plain cheek skin, not the picture's silhouette edge
                    px += (CX + math.copysign(0.07, co.x) / S - px) * lat
                    zq += (1.005 - zq) * lat
            py = GROUND_ROW - zq / S
            layer.data[li].uv = (px / (2 * IMG_W), 1.0 - py / IMG_H)
    me.uv_layers.active = layer


# ------------------------------------------------------------------ helpers for the extra parts
def new_object(name, bm, mat, groups, modifiers=()):
    """bm -> object under the armature. groups: {bone: weight} for every vertex, or None to keep the
    deform weights already in bm (the body's groups). modifiers: [(type, params)] applied before the
    armature modifier is added."""
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    me.materials.append(mat)
    if groups is None:
        for g in GROUPS:
            obj.vertex_groups.new(name=g)
    else:
        for bone, w in groups.items():
            obj.vertex_groups.new(name=bone).add([v.index for v in me.vertices], w, "REPLACE")
    for kind, params in modifiers:
        m = obj.modifiers.new(kind.title(), kind)
        for k, v in params.items():
            setattr(m, k, v)
    if modifiers:
        dg = bpy.context.evaluated_depsgraph_get()
        ev = obj.evaluated_get(dg)
        new_me = bpy.data.meshes.new_from_object(ev)
        old = obj.data
        obj.data = new_me
        bpy.data.meshes.remove(old)
        for m in list(obj.modifiers):
            obj.modifiers.remove(m)
        new_me.materials.clear()
        new_me.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.parent = arm
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return obj


SUBSURF1 = ("SUBSURF", {"levels": 1, "render_levels": 1})
SUBSURF2 = ("SUBSURF", {"levels": 2, "render_levels": 2})


def body_bm():
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    return bm


def keep_faces(bm, pred):
    drop = [f for f in bm.faces if not pred(f)]
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()


def cut(bm, plane_co, plane_no):
    geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=plane_co, plane_no=plane_no, clear_outer=True, clear_inner=False)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()


def garment(name, pred, offset_fn, thickness, cuts=(), fit=None, dense=0):
    bm = body_bm()
    keep_faces(bm, pred)
    if dense:  # the body's rows are far apart: more of them so a per-height fit can shape the silhouette
        bmesh.ops.subdivide_edges(bm, edges=list(bm.edges), cuts=dense, use_grid_fill=True)
        bm.normal_update()
    for v in bm.verts:
        v.co = offset_fn(v)
    bm.normal_update()
    if fit is not None:
        fit(bm)
    for co, no in cuts:  # straight hems: keep what lies on the side the normal points away from
        cut(bm, co, no)
    obj = new_object(name, bm, mat_cloth, None, [("SOLIDIFY", {"thickness": thickness, "offset": -1.0, "use_even_offset": True})])
    project_uv(obj)
    # the weights came with the copied body vertices
    return obj


# ---- shirt: torso and short sleeves; shorts: hips and thighs; both loose, with a hem
def shirt_pred(f):
    c = f.calc_center_median()
    top = 0.90 + 0.045 * smoothstep(0.05, 0.12, abs(c.x))
    return 0.60 <= c.z <= top and abs(c.x) <= 0.30


def shirt_off(v):
    return v.co + v.normal * (0.012 + 0.006 * smoothstep(0.76, 0.66, v.co.z))


def shorts_pred(f):
    c = f.calc_center_median()
    return 0.30 <= c.z <= 0.74


# the picture's shorts: outer and inner edge of each leg by height
SHORTS_OUT = [(0.365, 0.175), (0.41, 0.168), (0.47, 0.156), (0.53, 0.145), (0.59, 0.132), (0.65, 0.117), (0.70, 0.115)]
SHORTS_IN = [(0.365, 0.016), (0.45, 0.008), (0.51, 0.0), (0.70, 0.0)]


def fit_shorts(bm):
    """One smooth sideways scale per height so the outer edge of the shorts lands on the picture's."""
    bins = {}
    for v in body.data.vertices:
        if 0.28 < v.co.z < 0.76 and 0.0 < abs(v.co.x) < 0.25:
            k = round(v.co.z / 0.01)
            bins[k] = max(bins.get(k, 0.0), abs(v.co.x))
    keys = sorted(bins)
    zs = [(k * 0.01, bins[k]) for k in keys]
    smooth = []
    for i, (z, _) in enumerate(zs):
        win = [zs[j][1] for j in range(max(0, i - 3), min(len(zs), i + 4))]
        smooth.append((z, sum(win) / len(win)))
    for v in bm.verts:
        z = v.co.z
        hi = interp(smooth, min(max(z, smooth[0][0]), smooth[-1][0]))
        t = smoothstep(0.62, 0.365, z)
        k = interp(SHORTS_OUT, z) / (hi + 0.011 + 0.009 * t)
        v.co.x *= min(max(k, 0.85), 1.45)
    # second pass: measure the shell's own outer edge and land it on the picture's
    bins2 = {}
    for v in bm.verts:
        k2 = round(v.co.z / 0.01)
        bins2[k2] = max(bins2.get(k2, 0.0), abs(v.co.x))
    z2 = [(k2 * 0.01, bins2[k2]) for k2 in sorted(bins2)]
    sm2 = []
    for i, (z, _) in enumerate(z2):
        win = [z2[j][1] for j in range(max(0, i - 2), min(len(z2), i + 3))]
        sm2.append((z, sum(win) / len(win)))
    for v in bm.verts:
        hi2 = interp(sm2, min(max(v.co.z, sm2[0][0]), sm2[-1][0]))
        v.co.x *= min(max(interp(SHORTS_OUT, v.co.z) / hi2, 0.8), 1.25)


def shorts_off(v):
    t = smoothstep(0.62, 0.365, v.co.z)  # 0 at the waist, 1 at the hem
    waist = smoothstep(0.64, 0.70, v.co.z)  # tucked under the shirt at the top
    return v.co + v.normal * (0.012 + 0.012 * t - 0.006 * waist)


# a cut plane keeps the side its normal points away from
garment("Shirt", shirt_pred, shirt_off, 0.008,
        cuts=[(Vector((0, 0, 0.66)), Vector((0, 0, -1))), (Vector((0.246, 0, 0)), Vector((1, 0, 0))), (Vector((-0.246, 0, 0)), Vector((-1, 0, 0)))])
garment("Shorts", shorts_pred, shorts_off, 0.008,
        cuts=[(Vector((0, 0, 0.365)), Vector((0, 0, -1))), (Vector((0, 0, 0.70)), Vector((0, 0, 1)))])


# ---- the head: a smooth skull and face lofted ring by ring (z, half width, depth, centre y)
def crom(p0, p1, p2, p3, t):
    return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)


def head_bm(seg=56):
    rings = [(0.930, 0.0, 0.0, -0.016), (0.945, 0.046, 0.062, -0.016), (0.962, 0.062, 0.080, -0.010),
             (0.985, 0.083, 0.096, -0.004), (1.010, 0.100, 0.106, 0.001), (1.040, 0.112, 0.112, 0.003),
             (1.075, 0.117, 0.113, 0.004), (1.110, 0.116, 0.114, 0.005), (1.145, 0.109, 0.111, 0.006),
             (1.175, 0.092, 0.098, 0.008), (1.200, 0.065, 0.075, 0.010), (1.218, 0.035, 0.045, 0.011),
             (1.226, 0.0, 0.0, 0.011)]
    samples = []
    n = len(rings)
    for i in range(n - 1):
        r0, r1, r2, r3 = rings[max(i - 1, 0)], rings[i], rings[i + 1], rings[min(i + 2, n - 1)]
        for k in range(3):
            t = k / 3
            samples.append(tuple(crom(r0[q], r1[q], r2[q], r3[q], t) for q in range(4)))
    samples.append(rings[-1])
    bm = bmesh.new()
    rows = []
    for (z, hw, d, yc) in samples:
        hw, d = max(hw, 0.0), max(d, 0.0)
        row = []
        for j in range(seg):
            a = j / seg * math.tau
            x, y = hw * math.cos(a), yc + d * math.sin(a)
            if y < yc:  # a small nose, lips, and a brow
                x2 = x * x + (z - 1.027) ** 2
                y -= 0.016 * math.exp(-x2 / (2 * 0.013 ** 2))
                y -= 0.005 * math.exp(-(x * x / (2 * 0.020 ** 2) + (z - 0.993) ** 2 / (2 * 0.010 ** 2)))
                y -= 0.004 * math.exp(-(z - 1.082) ** 2 / (2 * 0.010 ** 2)) * math.exp(-(x * x) / (2 * 0.06 ** 2))
            row.append(bm.verts.new(Vector((x, y, z))))
        rows.append(row)
    for i in range(len(rows) - 1):
        for j in range(seg):
            bm.faces.new((rows[i][j], rows[i][(j + 1) % seg], rows[i + 1][(j + 1) % seg], rows[i + 1][j]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    return bm


def build_neck():
    bm = bmesh.new()
    seg = 32
    zs = [0.885 + 0.012 * i for i in range(7)]  # 0.885 .. 0.957, ends inside the shirt and inside the head
    rows = []
    for i, z in enumerate(zs):
        t = i / (len(zs) - 1)
        k = smoothstep(0.0, 0.85, t)  # a soft cone from the shoulders into a slim neck
        hw = (NECK_HW + 0.004) * (1 - k) + 0.043 * k
        d = (NECK_D + 0.004) * (1 - k) + 0.046 * k
        yc = NECK_CY + (-0.008 - NECK_CY) * smoothstep(0.0, 1.0, t)  # leans from the shoulders to under the head
        row = []
        for j in range(seg):
            a = j / seg * math.tau
            row.append(bm.verts.new(Vector((hw * math.cos(a), yc + d * math.sin(a), z))))
        rows.append(row)
    for i in range(len(rows) - 1):
        for j in range(seg):
            bm.faces.new((rows[i][j], rows[i][(j + 1) % seg], rows[i + 1][(j + 1) % seg], rows[i + 1][j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = new_object("Neck", bm, mat_skin, {"neck_01": 1.0})
    vg = obj.vertex_groups.new(name="Head")
    nk = obj.vertex_groups["neck_01"]
    for v in obj.data.vertices:
        wh = smoothstep(0.915, 0.945, v.co.z)
        vg.add([v.index], wh, "REPLACE")
        nk.add([v.index], 1.0 - wh, "REPLACE")
    return obj


build_neck()
head_obj = new_object("HeadMesh", head_bm(), mat_body, {"Head": 1.0})  # not "Head": that is a bone name
project_uv(head_obj, head=True)
HEAD_CY = HEAD_YC


# ---- hair: a dark core under many overlapping soft locks that follow the skull from the crown to the hairline
def hair_threshold(c):
    dy = c.y - HEAD_YC
    front = max(0.0, min(1.0, -dy / 0.10))
    # the ears stay clear; behind them the hair runs down to the nape
    return 1.07 + 0.03 * front - 0.085 * smoothstep(0.03, 0.075, dy)


def build_core():
    bm = head_bm()
    keep_faces(bm, lambda f: f.calc_center_median().z > hair_threshold(f.calc_center_median()) + 0.03)
    for v in bm.verts:
        v.co += v.normal * 0.014
    for _ in range(3):
        bmesh.ops.smooth_vert(bm, verts=list(bm.verts), factor=0.4, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    return bm


HAIR_C = Vector((0.0, HEAD_YC, 1.100))
HAIR_R = (0.114, 0.114, 0.122)  # the skull as an ellipsoid


def skull_point(theta, phi, off):
    """Point `off` above the skull; theta from the crown, phi 0 = right, -pi/2 = front."""
    st, ct = math.sin(theta), math.cos(theta)
    q = Vector((HAIR_R[0] * st * math.cos(phi), HAIR_R[1] * st * math.sin(phi), HAIR_R[2] * ct))
    n = Vector((q.x / HAIR_R[0] ** 2, q.y / HAIR_R[1] ** 2, q.z / HAIR_R[2] ** 2)).normalized()
    side = Vector((-HAIR_R[0] * st * math.sin(phi), HAIR_R[1] * st * math.cos(phi), 0.0))
    side = side.normalized() if side.length > 1e-6 else Vector((1, 0, 0))
    return HAIR_C + q + n * off, n, side


def hairline_theta(phi):
    s_ = math.sin(phi)  # -1 at the front, +1 at the back
    return math.radians(interp([(-1.0, 90), (-0.75, 92), (-0.25, 98), (0.2, 102), (0.6, 117), (1.0, 136)], s_))


HAIR_ROOT = (22, 14, 14)
HAIR_MID = (38, 25, 23)
HAIR_TIP = (70, 46, 36)


def build_locks(count=115, spikes=12, fringe=46):
    rng = random.Random(21)
    bm = bmesh.new()
    cl = bm.loops.layers.float_color.new("Col")
    vcol = {}
    sides, steps = 6, 4
    PART = -math.pi / 2 - 0.22  # the fringe parts a little off centre
    for i in range(count + spikes + fringe):
        spike = count <= i < count + spikes
        bang = i >= count + spikes
        phi0 = rng.uniform(-math.pi, math.pi)
        if bang:
            phi0 = rng.uniform(-math.pi * 0.70, -math.pi * 0.30)
        if spike:  # short pointed tufts standing up on the top front
            phi0 = rng.uniform(-math.pi * 0.95, -math.pi * 0.05)
        th_h = hairline_theta(phi0)
        if bang:
            th_r = rng.uniform(0.55, 0.95)
            th_t = th_h + rng.uniform(-0.05, 0.03)
            w0, lift = rng.uniform(0.018, 0.026), 0.0
            drift = 0.5 * (1.0 if phi0 > PART else -1.0) * rng.uniform(0.4, 1.0)
        elif spike:
            th_r = rng.uniform(0.25, 0.85)
            th_t = th_r + rng.uniform(0.18, 0.32)
            w0, lift, drift = rng.uniform(0.018, 0.026), rng.uniform(0.018, 0.034), rng.uniform(-0.2, 0.2)
        else:
            th_r = rng.uniform(0.0, max(th_h - 0.80, 0.25))
            th_t = th_h + rng.uniform(-0.07, 0.02)
            w0, lift = rng.uniform(0.022, 0.032), rng.uniform(0.0, 0.008)
            drift = rng.uniform(-0.20, 0.20)
            if math.sin(phi0) < -0.55:  # fringe: sweeps away from the parting
                drift += 0.45 * (1.0 if phi0 > PART else -1.0)
        base_off = 0.018 + rng.uniform(0.0, 0.008)
        shade = rng.uniform(0.85, 1.2)
        rings = []
        for k in range(steps + 1):
            t = k / steps
            th = th_r + (th_t - th_r) * t
            ph = phi0 + drift * t
            if spike:
                off = base_off + lift * math.sin(t * math.pi * 0.5)
            else:
                off = base_off + lift * (1.0 - t) + 0.014 * t * t + 0.030 * math.sin(th)  # full round the sides
            pt, n, side = skull_point(th, ph, off)
            w = w0 * ((1.0 - 0.80 * t ** 1.2) if not spike else (1.0 - 0.9 * t))
            ring = []
            for j in range(sides):
                a = j / sides * math.tau
                v = bm.verts.new(pt + side * math.cos(a) * w + n * math.sin(a) * w * 0.5)
                tt = t ** 1.4
                c0, c1 = (HAIR_ROOT, HAIR_MID) if tt < 0.5 else (HAIR_MID, HAIR_TIP)
                u = tt * 2.0 if tt < 0.5 else (tt - 0.5) * 2.0
                vcol[v] = lin([(c0[q] + (c1[q] - c0[q]) * u) * shade for q in range(3)])[:3]
                ring.append(v)
            rings.append(ring)
        for k in range(steps):
            for j in range(sides):
                bm.faces.new((rings[k][j], rings[k][(j + 1) % sides], rings[k + 1][(j + 1) % sides], rings[k + 1][j]))
        c_last = sum((v.co for v in rings[-1]), Vector()) / sides
        c_prev = sum((v.co for v in rings[-2]), Vector()) / sides
        tip = bm.verts.new(c_last + (c_last - c_prev).normalized() * (w0 * 0.7))
        vcol[tip] = vcol[rings[-1][0]]
        for j in range(sides):
            bm.faces.new((rings[-1][j], rings[-1][(j + 1) % sides], tip))
        bm.faces.new(list(reversed(rings[0])))
    for f in bm.faces:
        for l in f.loops:
            c = vcol[l.vert]
            l[cl] = (c[0], c[1], c[2], 1.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def hair_material():
    m = bpy.data.materials.new("BoyHairLocks")
    m.use_nodes = True
    ntree = m.node_tree
    attr = ntree.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    bsdf = matte(m, 0.5)
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.3
    ntree.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    m.diffuse_color = lin(HAIR_MID)
    return m


hair_img = bpy.data.images.load(ART + r"\boy_hair_atlas.png")
hair_img.alpha_mode = "STRAIGHT"


def hair_shell_material(name, tint):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    ntree = m.node_tree
    tex = ntree.nodes.new("ShaderNodeTexImage")
    tex.image = hair_img
    tex.interpolation = "Linear"
    hs = ntree.nodes.new("ShaderNodeHueSaturation")
    hs.inputs["Value"].default_value = tint
    ntree.links.new(tex.outputs["Color"], hs.inputs["Color"])
    bsdf = matte(m, 0.5)
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.3
    ntree.links.new(hs.outputs["Color"], bsdf.inputs["Base Color"])
    gt = ntree.nodes.new("ShaderNodeMath")
    gt.operation = "GREATER_THAN"
    gt.inputs[1].default_value = 0.5
    ntree.links.new(tex.outputs["Alpha"], gt.inputs[0])
    ntree.links.new(gt.outputs["Value"], bsdf.inputs["Alpha"])
    for attr, val in (("blend_method", "CLIP"), ("surface_render_method", "DITHERED")):
        try:
            setattr(m, attr, val)
        except Exception:
            pass
    m.use_backface_culling = False
    m.diffuse_color = lin(HAIR_MID)
    return m


def hair_shell_bm(scale):
    """The skull's upper part grown into a shell; the picture's hair outline cuts it to shape."""
    bm = head_bm()
    keep_faces(bm, lambda f: f.calc_center_median().z > 0.985)
    c0 = Vector((0.0, HEAD_YC, 1.09))
    for v in bm.verts:
        d = v.co - c0
        v.co = c0 + Vector((d.x * scale[0], d.y * scale[1], d.z * scale[2]))
    for _ in range(2):
        bmesh.ops.smooth_vert(bm, verts=list(bm.verts), factor=0.3, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    return bm


for nm, sc_, tint in (("HairShellOuter", (1.44, 1.22, 1.42), 1.0), ("HairShellInner", (1.30, 1.12, 1.28), 0.62)):
    ho = new_object(nm, hair_shell_bm(sc_), hair_shell_material(nm + "Mat", tint), {"Head": 1.0})
    project_uv(ho, hair=True)


# ---- ears
def build_ears():
    bm = bmesh.new()
    wide = 0.113
    for s in (-1, 1):
        res = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=1.0)
        for v in res["verts"]:
            v.co = Vector((v.co.x * 0.016 + s * (wide + 0.003), v.co.y * 0.028 + HEAD_YC + 0.008, v.co.z * 0.038 + 1.030))
    ears = new_object("Ears", bm, mat_body, {"Head": 1.0})
    project_uv(ears)
    return ears


build_ears()


# ---- scarf: neck ring, knot, two tails
def body_verts_near(zmin, zmax, xmax=0.12):
    return [v.co for v in body.data.vertices if zmin <= v.co.z <= zmax and abs(v.co.x) <= xmax]


def front_y(z, x, win=0.012, xw=0.035):
    ys = [p.y for p in body_verts_near(z - win, z + win, 0.3) if abs(p.x - x) < xw]
    return min(ys) if ys else HEAD_CY - 0.07


def build_scarf():
    # (the red ring round the neck is gone: only the knot and the two tails)
    bm = bmesh.new()
    zk = 0.872
    yk = front_y(zk, 0.0) - 0.013
    res = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=12, radius=1.0)
    for v in res["verts"]:
        v.co = Vector((v.co.x * 0.026, v.co.y * 0.020 + yk, v.co.z * 0.022 + zk))
    new_object("ScarfKnot", bm, mat_red, {"spine_03": 1.0})

    bm = bmesh.new()
    for (x0, x1, zend, wmax) in ((-0.012, -0.050, 0.724, 0.046), (0.014, 0.043, 0.738, 0.042)):
        n = 14
        prev = None
        for i in range(n + 1):
            t = i / n
            z = zk - 0.006 - (zk - zend) * t
            x = x0 + (x1 - x0) * t
            y = front_y(z, x) - 0.012 + 0.005 * math.sin(t * math.pi)
            w = wmax * (math.sin(min(t * 1.25, 1.0) * math.pi * 0.5)) * (1.0 - 0.88 * smoothstep(0.55, 1.0, t)) + 0.006
            row = (bm.verts.new(Vector((x - w / 2, y, z))), bm.verts.new(Vector((x + w / 2, y, z))))
            if prev is not None:
                bm.faces.new((prev[0], prev[1], row[1], row[0]))
            prev = row
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_object("ScarfTails", bm, mat_red, {"spine_03": 1.0}, [("SOLIDIFY", {"thickness": 0.005, "offset": 0.0}), SUBSURF1])


build_scarf()


def neck_dims(z):
    t = max(0.0, min(1.0, (z - 0.885) / 0.072))
    k = smoothstep(0.0, 0.85, t)
    hw = (NECK_HW + 0.004) * (1 - k) + 0.043 * k
    d = (NECK_D + 0.004) * (1 - k) + 0.046 * k
    yc = NECK_CY + (-0.008 - NECK_CY) * smoothstep(0.0, 1.0, t)
    return hw, d, yc


def build_collar():
    white = flat("BoyCollar", (238, 236, 244), 0.9)
    # the band round the neck, open at the front
    bm = bmesh.new()
    profile = [(0.934, 0.002), (0.921, 0.008), (0.908, 0.010), (0.897, 0.005)]  # (z, outward)
    seg = 44
    gap = math.radians(24)
    cols = []
    for i in range(seg + 1):
        a = math.pi / 2 + i / seg * math.tau  # start at the back-left, going round
        ang = a % math.tau
        if abs(ang - 1.5 * math.pi) < gap:  # the front opening (-y)
            cols.append(None)
            continue
        col = []
        for (z, off) in profile:
            hw, d, yc = neck_dims(z)
            col.append(bm.verts.new(Vector(((hw + off) * math.cos(a), yc + (d + off) * math.sin(a), z))))
        cols.append(col)
    for i in range(seg):
        c0, c1 = cols[i], cols[i + 1]
        if c0 is None or c1 is None:
            continue
        for k in range(len(profile) - 1):
            bm.faces.new((c0[k], c1[k], c1[k + 1], c0[k + 1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_object("CollarBand", bm, white, {"neck_01": 1.0}, [("SOLIDIFY", {"thickness": 0.006, "offset": 0.0}), SUBSURF1])

    # the two flaps lying on the chest
    bm = bmesh.new()
    for sgn in (-1, 1):
        hw, d, yc = neck_dims(0.93)
        a_in = 1.5 * math.pi + sgn * math.radians(17)
        a_out = 1.5 * math.pi + sgn * math.radians(78)
        A = Vector(((hw + 0.012) * math.cos(a_in), yc + (d + 0.012) * math.sin(a_in), 0.936))
        B = Vector(((hw + 0.012) * math.cos(a_out), yc + (d + 0.012) * math.sin(a_out), 0.922))
        zc = 0.852
        C = Vector((sgn * 0.040, front_y(zc, sgn * 0.040) - 0.024, zc))
        n = 6
        grid = {}
        for iu in range(n + 1):
            for iv in range(n + 1 - iu):
                u, v = iu / n, iv / n
                pt = A + (C - A) * u + (B - A) * v
                if pt.z < 0.915:  # lie on the chest below the neck
                    pt.y = front_y(pt.z, pt.x) - 0.024 - 0.004 * math.sin(math.pi * u)
                grid[(iu, iv)] = bm.verts.new(pt)
        for iu in range(n):
            for iv in range(n - iu):
                bm.faces.new((grid[(iu, iv)], grid[(iu + 1, iv)], grid[(iu, iv + 1)]))
                if iv < n - iu - 1:
                    bm.faces.new((grid[(iu + 1, iv)], grid[(iu + 1, iv + 1)], grid[(iu, iv + 1)]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_object("CollarFlaps", bm, white, {"spine_03": 1.0}, [("SOLIDIFY", {"thickness": 0.006, "offset": 0.0}), SUBSURF1])


build_collar()


# ---- sandals: a soft sole and three curved straps
def build_sandals():
    for side, bone in ((1, "foot_l"), (-1, "foot_r")):
        foot = [v.co for v in body.data.vertices if v.co.z < 0.075 and v.co.x * side > 0.03]
        x0, x1 = min(p.x for p in foot), max(p.x for p in foot)
        y0, y1 = min(p.y for p in foot), max(p.y for p in foot)
        cx = (x0 + x1) / 2
        tag = "L" if side > 0 else "R"
        bm = bmesh.new()
        res = bmesh.ops.create_cone(bm, cap_ends=True, segments=32, radius1=1.0, radius2=1.0, depth=1.0)
        for v in res["verts"]:
            v.co = Vector((cx + v.co.x * ((x1 - x0) / 2 + 0.018), (y0 + y1) / 2 + v.co.y * ((y1 - y0) / 2 + 0.026) * (1.0 + 0.12 * v.co.y), 0.017 + v.co.z * 0.034))
        new_object("SandalSole_" + tag, bm, mat_navy, {bone: 1.0}, [("BEVEL", {"width": 0.011, "segments": 3}), SUBSURF1])
        bm = bmesh.new()
        for (frac, half, lift) in ((0.16, 0.022, 0.004), (0.46, 0.030, 0.004), (0.90, 0.022, 0.008)):
            yc = y0 + frac * (y1 - y0)
            slab = [p for p in foot if abs(p.y - yc) < 0.02]
            if not slab:
                continue
            sx0, sx1 = min(p.x for p in slab), max(p.x for p in slab)
            top = max(p.z for p in slab)
            scx, hw = (sx0 + sx1) / 2, (sx1 - sx0) / 2 + 0.010
            hh = max(top - 0.034, 0.02) + 0.012 + lift
            prev = None
            for k in range(0, 21):
                th = math.pi * (1.0 - k / 20.0)
                px, pz = scx + hw * math.cos(th), math.sin(th) * hh + 0.034
                row = (bm.verts.new(Vector((px, yc - half, pz))), bm.verts.new(Vector((px, yc + half, pz))))
                if prev is not None:
                    bm.faces.new((prev[0], prev[1], row[1], row[0]))
                prev = row
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        new_object("SandalStraps_" + tag, bm, mat_navy, {bone: 1.0}, [("SOLIDIFY", {"thickness": 0.013, "offset": 0.0}), SUBSURF1])


build_sandals()

# ------------------------------------------------------------------ reference image
ref = bpy.data.images.load(ART + r"\reference_front.png")
empty = bpy.data.objects.new("Reference_front", None)
empty.empty_display_type = "IMAGE"
empty.data = ref
empty.empty_display_size = IMG_H * S
empty.rotation_euler = (math.pi / 2, 0, 0)
empty.location = (0.0, 0.32, IMG_H * S / 2 - (IMG_H - GROUND_ROW) * S)
empty.color = (1, 1, 1, 0.55)
empty.show_empty_image_perspective = True
empty.show_empty_image_orthographic = True
bpy.context.scene.collection.objects.link(empty)

bpy.context.scene.unit_settings.system = "METRIC"

# ------------------------------------------------------------------ parts, so the clothes can be swapped later
# Every garment is its own object on the same skeleton (bone names of the Quaternius rig), the body under
# it is a complete matte-skin body. `slot` says what a garment replaces; `outfit` groups a set.
PARTS = {
    "Boy_Body": ["SuperHero_Male", "Neck", "HeadMesh", "Ears"],
    "Boy_Hair": ["HairShellOuter", "HairShellInner"],
    "Outfit_School": ["Shirt", "Shorts", "CollarBand", "CollarFlaps", "ScarfKnot", "ScarfTails",
                      "SandalSole_L", "SandalSole_R", "SandalStraps_L", "SandalStraps_R"],
}
SLOTS = {"Shirt": "top", "CollarBand": "top", "CollarFlaps": "top", "ScarfKnot": "neck", "ScarfTails": "neck",
         "Shorts": "bottom", "SandalSole_L": "feet", "SandalSole_R": "feet", "SandalStraps_L": "feet", "SandalStraps_R": "feet",
         "HairShellOuter": "hair", "HairShellInner": "hair"}
body.name = "Body"
PARTS["Boy_Body"][0] = "Body"
for cname, names in PARTS.items():
    col = bpy.data.collections.new(cname)
    bpy.context.scene.collection.children.link(col)
    for n in names:
        o = bpy.data.objects[n]
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
        if n in SLOTS:
            o["slot"] = SLOTS[n]
            o["outfit"] = cname if cname.startswith("Outfit") else ""
rig = bpy.data.collections.new("Rig")
bpy.context.scene.collection.children.link(rig)
for c in list(arm.users_collection):
    c.objects.unlink(arm)
rig.objects.link(arm)
refcol = bpy.data.collections.new("Reference")
bpy.context.scene.collection.children.link(refcol)
bpy.context.scene.collection.objects.unlink(empty)
refcol.objects.link(empty)

bpy.ops.wm.save_as_mainfile(filepath=ART + r"\boy.blend")


def export(path, names):
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for n in names:
        bpy.data.objects[n].select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_animations=False, export_skins=True, export_materials="EXPORT")


allnames = [n for names in PARTS.values() for n in names]
export(ART + r"\boy.glb", allnames)
export(ART + r"\boy_base.glb", PARTS["Boy_Body"] + PARTS["Boy_Hair"])
export(ART + r"\outfit_school.glb", PARTS["Outfit_School"])
import json as _json
manifest = {"skeleton": "Quaternius Universal Base Character (bone names kept)", "height_m": 1.30,
            "base": {"file": "boy_base.glb", "meshes": PARTS["Boy_Body"] + PARTS["Boy_Hair"]},
            "outfits": {"school": {"file": "outfit_school.glb", "meshes": {n: SLOTS[n] for n in PARTS["Outfit_School"]}}},
            "note": "each outfit mesh is skinned to the same skeleton; load outfit_*.glb and bind its meshes to the character's Skeleton3D by bone name"}
_json.dump(manifest, open(ART + r"\boy_parts.json", "w"), indent=1)
tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH"}
print("TRIS", tris, "total", sum(tris.values()))
print("BUILD DONE")
