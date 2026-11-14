"""Build the player's model from Meshy files: the rigged mesh plus every clip, on
Meshy's own skeleton (no retargeting, no Quaternius bones).

    python tools/player3/build_player.py            # the game file, clips from CLIPS
    python tools/player3/build_player.py --raw      # every source clip as-is (for picking windows)

Sources live in artifacts/player3/ (rigged.glb, walk.glb, run.glb, anim_*.glb, all from
the rig task in NOTES). All share one node list, so channels copy across by node name.
Each CLIPS row: game name -> (file, source clip, options):
  a, b      : source seconds to keep (default the whole clip)
  len       : retime the kept part to this many seconds (the game plays a one-shot for
              a fixed time, see PlayerSkills._play callers)
  inplace   : hips X/Z held at their first value (locomotion; the controller moves the body)
  noxz      : hips X/Z travel removed but kept relative to the start (jumps, slams, knock-downs
              keep their shape, end where they started)
  hold      : a still pose at source time `hold` (2 keys, 1 s)
  loop      : the clip loops (listed in player3.json beside the .glb)
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from pygltflib import GLTF2, Accessor, Animation, AnimationChannel, AnimationChannelTarget, AnimationSampler, BufferView

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "artifacts" / "player3"
OUT = ROOT / "assets" / "characters" / "player3" / "player3.glb"
FPS = 30.0

CLIPS = {
    # locomotion
    # standing: breathes and looks round; every 7-14 s one of the variants plays once
    # (SceneRebuilder._idle_variety). The first pick, Idle_3, barely moved.
    "Idle": ("anim_idle.glb", "Long_Breathe_and_Look_Around", {"loop": True, "inplace": True}),
    "Idle_Fidget": ("anim_idle.glb", "Idle_15", {"inplace": True}),
    "Idle_Stretch": ("anim_idle.glb", "Idle_03", {"inplace": True}),
    "Idle_LookAround": ("anim_idle.glb", "Look_Around_Dumbfounded", {"inplace": True}),
    "Walk": ("walk.glb", None, {"loop": True, "inplace": True}),
    "Player_Jog": ("run.glb", None, {"loop": True, "inplace": True}),
    "Player_Sprint": ("anim_b1.glb", "RunFast", {"loop": True, "inplace": True}),
    "Jump": ("anim_b1.glb", "Regular_Jump", {"noxz": True}),
    "Crouch_Fwd": ("anim_b1.glb", "Sneaky_Walk", {"loop": True, "inplace": True}),
    "Crouch_Idle": ("anim_b1.glb", "Sneaky_Walk", {"hold": 0.0}),
    "Swim_Idle": ("anim_b1.glb", "Swim_Idle", {"loop": True, "inplace": True}),
    "Swim_Fwd": ("anim_b1.glb", "Swim_Forward", {"loop": True, "inplace": True}),
    "Sitting_Idle": ("anim_b1.glb", "Chair_Sit_Idle_M", {"loop": True}),
    # hits and falls
    "Hit_Chest": ("anim_b1.glb", "Hit_Reaction", {"noxz": True}),
    "Hit_Knockback": ("anim_b1.glb", "Knock_Down", {"noxz": True}),
    "Death01": ("anim_b1.glb", "Knock_Down", {"hold": 2.45}),
    "LayToIdle": ("anim_b1.glb", "Stand_Up1", {"noxz": True}),
    # daily actions
    "Consume": ("anim_b2.glb", "Stand_and_Drink", {}),
    "OverhandThrow": ("anim_b2.glb", "Over_Shoulder_Throw", {"noxz": True}),
    "Chest_Open": ("anim_b2.glb", "Male_Bend_Over_Pick_Up", {"noxz": True}),
    "Farm_Harvest": ("anim_b2.glb", "Female_Crouch_Pick_Fruit_Basket_Stand", {"noxz": True}),
    "Farm_PlantSeed": ("anim_b2.glb", "Female_Crouch_Pick_Up_Place_Side", {"noxz": True}),
    "Farm_Watering": ("anim_water.glb", None, {"noxz": True}),
    "Rod_Hold": ("anim_rod.glb", None, {"loop": True, "inplace": True}),
    # Meshy's text-to-motion bike clip stands up on the pedals (no bike under it); the
    # player's riding pose is BikePose's, so Driving is only the seated fallback
    "Driving": ("anim_b1.glb", "Chair_Sit_Idle_M", {"loop": True}),
    # fighting and skills
    "Punch_Cross": ("anim_b2.glb", "Right_Jab_from_Guard", {"noxz": True}),
    "Sword_Attack": ("anim_b2.glb", "Right_Hand_Sword_Slash", {"noxz": True}),
    "Kame_Charge": ("anim_b2.glb", "Charged_Spell_Cast", {"noxz": True}),
    "Kame_Push": ("anim_b2.glb", "Punch_Forward_with_Both_Fists", {"noxz": True}),
    "Spell_Simple_Shoot": ("anim_b3.glb", "mage_soell_cast", {"noxz": True}),
    "Spell_Simple_Idle": ("anim_b2.glb", "Charged_Spell_Cast", {"noxz": True}),
    "Skill_Guard": ("anim_b3.glb", "Block1", {"noxz": True}),
    "Skill_Raise": ("anim_b3.glb", "mage_soell_cast_8", {"noxz": True}),
    "Skill_Summon": ("anim_b3.glb", "mage_soell_cast", {"noxz": True}),
    # arms out; PlayerSkills turns the body itself (the spin-dodge clip turned it twice)
    "Skill_Spin": ("anim_b3.glb", "mage_soell_cast_4", {"noxz": True}),
    # both arms up, then down into a crouch with the hands at the ground (the library's
    # "Jump and Slam" is a backflip)
    "Skill_Slam": ("anim_b3.glb", "mage_soell_cast_2", {"noxz": True}),
    "Bow_Draw": ("anim_bow.glb", None, {"noxz": True}),
    "Bow_Hold": ("anim_bow.glb", None, {"hold": 2.0}),
    "Bow_Release": ("anim_bow.glb", None, {"noxz": True}),
    # paint marker (Phần 2, súng sơn): library actions on the same rig (anim_gun.glb, 12 credits).
    # Gun_Aim is a still frame of the walking-shoot loop (no recoil while only aiming);
    # the upper body takes them through UpperBodyOverlay, the legs keep walking.
    "Gun_Aim": ("anim_gun.glb", "Walk_Forward_While_Shooting_inplace", {"hold": 0.4}),
    "Gun_Fire": ("anim_gun.glb", "Walk_Forward_While_Shooting_inplace", {"loop": True, "inplace": True}),
    "Gun_Reload": ("anim_gun.glb", "Standing_Reload", {"noxz": True}),
    "Gun_Hit": ("anim_gun.glb", "Gunshot_Reaction", {"noxz": True}),
    "Hands_Up": ("anim_gun.glb", "Cheer_with_Both_Hands_Up", {"loop": True, "inplace": True}),
}
WINDOWS_FILE = Path(__file__).with_name("windows.json") # optional per-clip a/b/len overrides (picked from the contact sheet)


def read(g: GLTF2, acc_i: int) -> np.ndarray:
    acc = g.accessors[acc_i]
    bv = g.bufferViews[acc.bufferView]
    blob = g.binary_blob()
    n = {"SCALAR": 1, "VEC3": 3, "VEC4": 4, "MAT4": 16}[acc.type]
    start = (bv.byteOffset or 0) + (acc.byteOffset or 0)
    stride = bv.byteStride or 4 * n
    raw = np.frombuffer(blob, dtype=np.uint8, count=stride * (acc.count - 1) + 4 * n, offset=start)
    if stride == 4 * n:
        return np.frombuffer(raw.tobytes(), dtype=np.float32).reshape(acc.count, n).astype(np.float64)
    out = np.zeros((acc.count, n))
    for i in range(acc.count):
        out[i] = struct.unpack_from("<%df" % n, raw, i * stride)
    return out


def sample(times: np.ndarray, vals: np.ndarray, t: np.ndarray, rot: bool) -> np.ndarray:
    t = np.clip(t, times[0], times[-1])
    j = np.clip(np.searchsorted(times, t, side="right") - 1, 0, len(times) - 1)
    k = np.minimum(j + 1, len(times) - 1)
    span = np.where(times[k] > times[j], times[k] - times[j], 1.0)
    f = ((t - times[j]) / span)[:, None]
    a, b = vals[j], vals[k]
    if rot:
        b = np.where((np.sum(a * b, axis=1) < 0.0)[:, None], -b, b)
        q = a * (1.0 - f) + b * f
        return q / np.linalg.norm(q, axis=1, keepdims=True)
    return a * (1.0 - f) + b * f


def source_tracks(g: GLTF2, clip: str | None):
    anims = g.animations if clip is None else [a for a in g.animations if a.name == clip]
    if not anims:
        raise SystemExit("no clip %r in source (has %s)" % (clip, [a.name for a in g.animations]))
    an = anims[0]
    tracks = {}
    for ch in an.channels:
        s = an.samplers[ch.sampler]
        tracks[(g.nodes[ch.target.node].name, ch.target.path)] = (read(g, s.input)[:, 0], read(g, s.output))
    end = max(float(v[0][-1]) for v in tracks.values())
    return tracks, end


def make_clip(tracks: dict, end: float, opt: dict):
    if "hold" in opt:
        t_src = np.array([opt["hold"], opt["hold"]])
        t_out = np.array([0.0, 1.0])
    else:
        a = float(opt.get("a", 0.0))
        b = float(opt.get("b", end))
        if b == 0.0 and a > 0.0: # a reversed span: "a" back to the start
            b = 0.0
        length = abs(b - a)
        n = max(2, int(round(length * FPS)) + 1)
        t_src = np.linspace(a, b, n)
        dur = float(opt.get("len", length))
        t_out = np.linspace(0.0, dur, n)
    out = {}
    for (bone, path), (times, vals) in tracks.items():
        if path == "scale":
            continue # Meshy keys a constant 1 scale on every bone: drop it
        v = sample(times, vals, t_src, path == "rotation")
        if bone == "Hips" and path == "translation":
            if opt.get("inplace"):
                v[:, 0] = v[0, 0]
                v[:, 2] = v[0, 2]
            elif opt.get("noxz"):
                rest_x, rest_z = vals[0, 0], vals[0, 2]
                v[:, 0] = rest_x + (v[:, 0] - v[0, 0]) * 0.0
                v[:, 2] = rest_z + (v[:, 2] - v[0, 2]) * 0.0
        if path == "translation":
            v = v * UNIT
        out[(bone, path)] = v
    if opt.get("arms_in") or opt.get("elbows"):
        _arms_in(out, float(opt.get("arms_in", 0.0)), float(opt.get("elbows", 0.0)))
    return t_out, out


# Rest-pose global rotations of the rig's nodes (filled by main from rigged.glb).
REST_GLOBAL = {}


def _qmul(a, b):
    x1, y1, z1, w1 = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    x2, y2, z2, w2 = b[..., 0], b[..., 1], b[..., 2], b[..., 3]
    return np.stack([w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
                     w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2,
                     w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2,
                     w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2], axis=-1)


def _qrot(q, v):
    qv = np.array([v[0], v[1], v[2], 0.0])
    qc = q * np.array([-1, -1, -1, 1])
    return _qmul(_qmul(q, qv), qc)[:3]


def _axis_angle(axis, deg):
    axis = np.asarray(axis, float) / np.linalg.norm(axis)
    h = np.radians(deg) * 0.5
    return np.array([axis[0] * np.sin(h), axis[1] * np.sin(h), axis[2] * np.sin(h), np.cos(h)])


# Brings the upper arms `deg` toward the body (about the body's forward axis, taken
# in each arm's parent frame at rest) and bends the elbows `elbows` degrees forward
# (the hinge is vertical in the T-pose the frames are measured in):
# Meshy's idle holds the arms out from the child's wide shorts like a scarecrow.
def _arms_in(tracks, deg, elbows):
    for side, sign in (("Left", -1.0), ("Right", 1.0)):
        for bone, parent, axis_w, angle in ((side + "Arm", side + "Shoulder", (0.0, 0.0, 1.0), sign * deg),
                                            (side + "ForeArm", side + "Arm", (0.0, 1.0, 0.0), sign * elbows)):
            key = (bone, "rotation")
            if key not in tracks or angle == 0.0 or parent not in REST_GLOBAL:
                continue
            pg = REST_GLOBAL[parent]
            axis_p = _qrot(pg * np.array([-1, -1, -1, 1]), axis_w) # world axis into the parent frame
            r = _axis_angle(axis_p, angle)
            tracks[key] = _qmul(np.broadcast_to(r, tracks[key].shape), tracks[key])


# Meshy rigs in centimetres under an Armature scaled 0.01. The game's skeleton code
# (FootIK soles, BikePose leg lengths, held tools) works in metres, so the scale is
# baked out: bone offsets x0.01, Armature scale 1, inverse binds S(0.01) * IBM.
UNIT = 0.01


def to_metres(g: GLTF2, w) -> None:
    arm = next(n for n in g.nodes if n.name == "Armature")
    arm.scale = [1.0, 1.0, 1.0]
    joints = set(g.skins[0].joints)
    for i, n in enumerate(g.nodes):
        if i in joints and n.translation:
            n.translation = [c * UNIT for c in n.translation]
    for skin in g.skins:
        ibm = read(g, skin.inverseBindMatrices).reshape(-1, 4, 4) # column-major rows = columns
        m = np.transpose(ibm, (0, 2, 1)) # to row-major
        m = np.einsum("ij,njk->nik", np.diag([UNIT, UNIT, UNIT, 1.0]), m)
        skin.inverseBindMatrices = w.add(np.transpose(m, (0, 2, 1)).reshape(-1, 16), "MAT4")


class Writer:
    def __init__(self, g: GLTF2):
        self.g = g
        self.blob = bytearray(g.binary_blob())

    def add(self, arr: np.ndarray, typ: str, minmax=False) -> int:
        data = arr.astype(np.float32).tobytes()
        while len(self.blob) % 4:
            self.blob.append(0)
        off = len(self.blob)
        self.blob += data
        self.g.bufferViews.append(BufferView(buffer=0, byteOffset=off, byteLength=len(data)))
        acc = Accessor(bufferView=len(self.g.bufferViews) - 1, componentType=5126, count=len(arr), type=typ)
        if minmax:
            acc.min = [float(arr.min())]
            acc.max = [float(arr.max())]
        self.g.accessors.append(acc)
        return len(self.g.accessors) - 1

    def finish(self, path: Path) -> None:
        self.g.buffers[0].byteLength = len(self.blob)
        self.g.set_binary_blob(bytes(self.blob))
        path.parent.mkdir(parents=True, exist_ok=True)
        self.g.save_binary(str(path))


def main() -> None:
    raw = "--raw" in sys.argv
    base = GLTF2().load(str(SRC / "rigged.glb"))
    base.animations = []
    node_of = {n.name: i for i, n in enumerate(base.nodes)}
    w = Writer(base)
    to_metres(base, w)
    # rest global rotations (the arms' tweak needs each parent's frame)
    parent_of = {c: i for i, n in enumerate(base.nodes) for c in (n.children or [])}
    def rest_global(i):
        n = base.nodes[i]
        q = np.array(n.rotation if n.rotation else [0.0, 0.0, 0.0, 1.0])
        return _qmul(rest_global(parent_of[i]), q) if i in parent_of else q
    for i, n in enumerate(base.nodes):
        REST_GLOBAL[n.name] = rest_global(i)
    windows = json.loads(WINDOWS_FILE.read_text()) if WINDOWS_FILE.exists() and not raw else {}
    cache = {}

    def src(f):
        if f not in cache:
            cache[f] = GLTF2().load(str(SRC / f))
        return cache[f]

    jobs = []
    if raw:
        for f in sorted({c[0] for c in CLIPS.values()}):
            for an in src(f).animations:
                jobs.append(("SRC_%s_%s" % (f[:-4], an.name.replace("|", "_")), f, an.name, {}))
    else:
        for name, (f, clip, opt) in CLIPS.items():
            o = dict(opt)
            o.update(windows.get(name, {}))
            jobs.append((name, f, clip, o))
    report = []
    for name, f, clip, opt in jobs:
        tracks, end = source_tracks(src(f), clip)
        t, vals = make_clip(tracks, end, opt)
        an = Animation(name=name, channels=[], samplers=[])
        ti = w.add(t, "SCALAR", minmax=True)
        for (bone, path), v in vals.items():
            if bone not in node_of:
                continue
            oi = w.add(v, "VEC4" if path == "rotation" else "VEC3")
            an.samplers.append(AnimationSampler(input=ti, output=oi, interpolation="LINEAR"))
            an.channels.append(AnimationChannel(sampler=len(an.samplers) - 1, target=AnimationChannelTarget(node=node_of[bone], path=path)))
        base.animations.append(an)
        report.append("%-40s %5.2fs  (src %s %s %.2fs)" % (name, t[-1], f, clip or "", end))
    out = SRC / "player3_raw.glb" if raw else OUT
    w.finish(out)
    if not raw: # which clips loop: RealismCharacters._build_player3 reads it (names stay plain)
        loops = sorted(n for n, f, c, o in jobs if o.get("loop"))
        OUT.with_suffix(".json").write_text(json.dumps({"loops": loops}, indent=1))
    print("\n".join(report))
    print("wrote", out, "%.1f MB" % (out.stat().st_size / 1e6))


if __name__ == "__main__":
    main()
