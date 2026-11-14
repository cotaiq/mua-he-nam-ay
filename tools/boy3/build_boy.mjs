// The player boy, sculpted in code with three.js and exported as a skinned GLB.
//
//   node tools/boy3/build_boy.mjs            -> assets/characters/boy3/boy3.glb
//
// One signed-distance field describes the whole child (realistic 9-year-old
// proportions on the pupils' skeleton: Quaternius rig + CHILD_FRAME, dumped by
// Godot to artifacts/boy3/bones.json). Body parts are blended with smooth
// unions, so shoulders, neck, elbows and knees flow like skin. The face has
// eyeballs set into carved sockets, a small nose, lips, ears with a hollow.
// Clothes are offset shells of the body (shirt, shorts, scarf, sandals).
// The field is meshed with surface nets (4 mm for the body, 1.6 mm for the
// head), coloured per vertex (skin, cloth, iris, brows, lips...) and skinned
// by distance to the bone segments, smoothed over the surface.
// Units: built in metres at 1.3 m, written in the skeleton's bind units.

import fs from 'node:fs';
import path from 'node:path';
import * as THREE from 'three';
import { GLTFExporter } from 'three/examples/jsm/exporters/GLTFExporter.js';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '../..');
const bonesFile = JSON.parse(fs.readFileSync(path.join(ROOT, 'artifacts/boy3/bones.json'), 'utf8'));
const H = 1.3;
const S = H / bonesFile.bind_height; // metres per bind unit
const BONES = bonesFile.bones;
const BI = {};
BONES.forEach((b, i) => { BI[b.name] = i; });
const J = (n) => { const p = BONES[BI[n]].pos; return [p[0] * S, p[1] * S, p[2] * S]; };

// ------------------------------------------------------------------ math
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const mul = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const len = (a) => Math.hypot(a[0], a[1], a[2]);
const nrm = (a) => mul(a, 1 / (len(a) || 1));
const lerp = (a, b, t) => add(a, mul(sub(b, a), t));
const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const smoothstep = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
function smin(a, b, k) { if (k <= 0) return Math.min(a, b); const h = Math.max(k - Math.abs(a - b), 0) / k; return Math.min(a, b) - h * h * k * 0.25; }
function smax(a, b, k) { return -smin(-a, -b, k); }

// rotation matrices (row-major 3x3) for local frames
function rotY(a) { const c = Math.cos(a), s = Math.sin(a); return [c, 0, s, 0, 1, 0, -s, 0, c]; }
function rotX(a) { const c = Math.cos(a), s = Math.sin(a); return [1, 0, 0, 0, c, -s, 0, s, c]; }
function rotZ(a) { const c = Math.cos(a), s = Math.sin(a); return [c, -s, 0, s, c, 0, 0, 0, 1]; }
function mmul(A, B) { const R = new Array(9); for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) R[i * 3 + j] = A[i * 3] * B[j] + A[i * 3 + 1] * B[3 + j] + A[i * 3 + 2] * B[6 + j]; return R; }
// world -> local: R^T (p - c)
function toLocal(R, c, x, y, z) {
  const px = x - c[0], py = y - c[1], pz = z - c[2];
  return [R[0] * px + R[3] * py + R[6] * pz, R[1] * px + R[4] * py + R[7] * pz, R[2] * px + R[5] * py + R[8] * pz];
}

// ------------------------------------------------------------------ primitives
function ellipsoid(c, r, R = null) {
  return (x, y, z) => {
    let px, py, pz;
    if (R) [px, py, pz] = toLocal(R, c, x, y, z); else { px = x - c[0]; py = y - c[1]; pz = z - c[2]; }
    const k0 = Math.hypot(px / r[0], py / r[1], pz / r[2]);
    const k1 = Math.hypot(px / (r[0] * r[0]), py / (r[1] * r[1]), pz / (r[2] * r[2]));
    return k1 > 1e-12 ? k0 * (k0 - 1) / k1 : -Math.min(r[0], r[1], r[2]);
  };
}
// iq's round cone between two points
function roundCone(a, b, r1, r2) {
  const ba = sub(b, a), l2 = dot(ba, ba), rr = r1 - r2, a2 = l2 - rr * rr, il2 = 1 / l2;
  return (x, y, z) => {
    const pax = x - a[0], pay = y - a[1], paz = z - a[2];
    const yy = pax * ba[0] + pay * ba[1] + paz * ba[2];
    const zz = yy - l2;
    const qx = pax * l2 - ba[0] * yy, qy = pay * l2 - ba[1] * yy, qz = paz * l2 - ba[2] * yy;
    const x2 = qx * qx + qy * qy + qz * qz, y2 = yy * yy * l2, z2 = zz * zz * l2;
    const k = Math.sign(rr) * rr * rr * x2;
    if (Math.sign(zz) * a2 * z2 > k) return Math.sqrt(x2 + z2) * il2 - r2;
    if (Math.sign(yy) * a2 * y2 < k) return Math.sqrt(x2 + y2) * il2 - r1;
    return (Math.sqrt(x2 * a2 * il2) + yy * rr) * il2 - r1;
  };
}
// a chain of round cones, smoothly joined
function chain(pts, radii, k = 0.004) {
  const parts = [];
  for (let i = 0; i < pts.length - 1; i++) parts.push(roundCone(pts[i], pts[i + 1], radii[i], radii[i + 1]));
  return (x, y, z) => { let d = parts[0](x, y, z); for (let i = 1; i < parts.length; i++) d = smin(d, parts[i](x, y, z), k); return d; };
}
// squash a field along a local axis (thin ribbons); the zero set is exact
function squashed(f, c, R, sz) {
  return (x, y, z) => {
    const [lx, ly, lz] = toLocal(R, c, x, y, z);
    const wx = c[0] + R[0] * lx + R[1] * ly + R[2] * lz * sz;
    const wy = c[1] + R[3] * lx + R[4] * ly + R[5] * lz * sz;
    const wz = c[2] + R[6] * lx + R[7] * ly + R[8] * lz * sz;
    return f(wx, wy, wz) / sz;
  };
}
function torus(c, R, maj, tube) {
  return (x, y, z) => { const [lx, ly, lz] = toLocal(R, c, x, y, z); const q = Math.hypot(lx, lz) - maj; return Math.hypot(q, ly) - tube; };
}
function roundBox(c, half, rad, R = null) {
  return (x, y, z) => {
    let px, py, pz;
    if (R) [px, py, pz] = toLocal(R, c, x, y, z); else { px = x - c[0]; py = y - c[1]; pz = z - c[2]; }
    const qx = Math.abs(px) - half[0] + rad, qy = Math.abs(py) - half[1] + rad, qz = Math.abs(pz) - half[2] + rad;
    return Math.hypot(Math.max(qx, 0), Math.max(qy, 0), Math.max(qz, 0)) + Math.min(Math.max(qx, qy, qz), 0) - rad;
  };
}
// value noise
function hash(i, j, k) { let h = i * 374761393 + j * 668265263 + k * 1274126177; h = (h ^ (h >>> 13)) * 1274126177; return ((h ^ (h >>> 16)) >>> 0) / 4294967295; }
function vnoise(x, y, z) {
  const i = Math.floor(x), j = Math.floor(y), k = Math.floor(z);
  const fx = x - i, fy = y - j, fz = z - k;
  const u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy), w = fz * fz * (3 - 2 * fz);
  let r = 0;
  for (let a = 0; a < 2; a++) for (let b = 0; b < 2; b++) for (let c = 0; c < 2; c++)
    r += hash(i + a, j + b, k + c) * (a ? u : 1 - u) * (b ? v : 1 - v) * (c ? w : 1 - w);
  return r;
}

// ------------------------------------------------------------------ skeleton points
const P = {};
for (const b of BONES) P[b.name] = J(b.name);
const pel = P.pelvis, sp1 = P.spine_01, sp2 = P.spine_02, sp3 = P.spine_03, neck = P.neck_01, head = P.Head;

// ------------------------------------------------------------------ head
const headBase = (() => {
  const cran = ellipsoid([0, 1.218, -0.012], [0.071, 0.087, 0.089]);
  const face = ellipsoid([0, 1.168, 0.016], [0.061, 0.078, 0.071]);
  const chin = ellipsoid([0, 1.103, 0.046], [0.022, 0.016, 0.019]);
  const jawL = ellipsoid([0.034, 1.13, 0.006], [0.018, 0.026, 0.034]);
  const jawR = ellipsoid([-0.034, 1.13, 0.006], [0.018, 0.026, 0.034]);
  return (x, y, z) => {
    let d = smin(cran(x, y, z), face(x, y, z), 0.03);
    d = smin(d, chin(x, y, z), 0.016);
    d = smin(d, smin(jawL(x, y, z), jawR(x, y, z), 0.01), 0.02);
    return d;
  };
})();

// march a ray from the front to find the face surface z at (x, y)
function frontZ(f, x, y, z0 = 0.3) {
  let z = z0;
  for (let i = 0; i < 400; i++) { const d = f(x, y, z); if (d < 1e-5) break; z -= Math.max(d, 1e-4); }
  return z;
}

const EYE_Y = 1.19, EYE_X = 0.0305, EYE_R = 0.0112;
const eyeC = [-1, 1].map((sx) => { const zf = frontZ(headBase, sx * EYE_X, EYE_Y); return [sx * EYE_X, EYE_Y, zf - EYE_R + 0.0016]; });
const EYE_FWD = [-1, 1].map((sx) => nrm([sx * 0.1, 0, 1]));
const MOUTH_Y = 1.128;
const zMouth = frontZ(headBase, 0, MOUTH_Y);
const zNoseTop = frontZ(headBase, 0, 1.183);
const zNose = frontZ(headBase, 0, 1.152);
const zBrow = frontZ(headBase, 0, 1.21);

const headDetail = (() => {
  const nose = roundCone([0, 1.184, zNoseTop - 0.005], [0, 1.154, zNose + 0.0095], 0.0045, 0.0078);
  const alaL = ellipsoid([0.0095, 1.149, zNose + 0.0035], [0.0062, 0.0052, 0.006]);
  const alaR = ellipsoid([-0.0095, 1.149, zNose + 0.0035], [0.0062, 0.0052, 0.006]);
  const lipU = ellipsoid([0, MOUTH_Y + 0.004, zMouth - 0.0012], [0.02, 0.0048, 0.0072]);
  const lipL = ellipsoid([0, MOUTH_Y - 0.0042, zMouth - 0.0018], [0.0172, 0.0055, 0.0075]);
  const cheekL = ellipsoid([0.032, 1.155, frontZ(headBase, 0.032, 1.155) - 0.016], [0.022, 0.02, 0.018]);
  const cheekR = ellipsoid([-0.032, 1.155, frontZ(headBase, -0.032, 1.155) - 0.016], [0.022, 0.02, 0.018]);
  const brow = ellipsoid([0, 1.207, zBrow - 0.012], [0.052, 0.009, 0.016]);
  const ears = [-1, 1].map((sx) => {
    const c = [sx * 0.07, 1.177, -0.013];
    const R = mmul(rotY(sx * 0.32), rotZ(sx * -0.08));
    const outer = ellipsoid(c, [0.0085, 0.027, 0.017], R);
    const hollow = ellipsoid(add(c, [sx * 0.006, -0.002, 0.003]), [0.0055, 0.016, 0.0095], R);
    return (x, y, z) => smax(outer(x, y, z), -hollow(x, y, z), 0.002);
  });
  const sockets = eyeC.map((c) => ellipsoid(add(c, [0, 0.0004, 0.0095]), [0.0136, 0.0057, 0.0095]));
  const lidUp = eyeC.map((c) => ellipsoid(add(c, [0, 0.0105, 0.0035]), [0.0152, 0.0052, 0.0105]));
  return (x, y, z) => {
    let d = headBase(x, y, z);
    d = smin(d, brow(x, y, z), 0.012);
    d = smin(d, smin(cheekL(x, y, z), cheekR(x, y, z), 0.01), 0.012);
    d = smin(d, nose(x, y, z), 0.007);
    d = smin(d, smin(alaL(x, y, z), alaR(x, y, z), 0.003), 0.004);
    d = smin(d, smin(lipU(x, y, z), lipL(x, y, z), 0.0015), 0.0035);
    d = smin(d, smin(ears[0](x, y, z), ears[1](x, y, z), 0.0), 0.006);
    // upper lid fold, then the eye openings
    d = smin(d, smin(lidUp[0](x, y, z), lidUp[1](x, y, z), 0.0), 0.004);
    d = smax(d, -sockets[0](x, y, z), 0.0018);
    d = smax(d, -sockets[1](x, y, z), 0.0018);
    // the mouth line: a shallow groove between the lips
    const gm = Math.hypot(Math.max(Math.abs(x) - 0.0165, 0), (y - MOUTH_Y) * 1.0) - 0.00035;
    if (z > zMouth - 0.01) d = smax(d, -gm, 0.0012);
    return d;
  };
})();
const eyeballs = eyeC.map((c) => ellipsoid(c, [EYE_R, EYE_R, EYE_R]));

// hair: an offset shell of the skull, cut along a hairline
function hairline(x, z) {
  const phi = Math.abs(Math.atan2(x, z - 0.0)); // 0 front .. PI back
  const knots = [[0, 1.252], [0.45, 1.25], [0.95, 1.222], [1.3, 1.192], [1.55, 1.172], [1.68, 1.2], [1.95, 1.205], [2.2, 1.152], [2.6, 1.12], [Math.PI, 1.112]];
  for (let i = 0; i < knots.length - 1; i++) {
    const [a, ya] = knots[i], [b, yb] = knots[i + 1];
    if (phi <= b) { const t = smoothstep(0, 1, (phi - a) / (b - a)); return ya + (yb - ya) * t; }
  }
  return 1.112;
}
const hair = (x, y, z) => {
  const top = smoothstep(1.2, 1.3, y);
  const thick = 0.0068 + 0.0085 * top + 0.002 * smoothstep(0.0, 0.08, z) * top;
  const strands = 0.0007 * (vnoise(x * 260 + z * 40, y * 90, z * 260) - 0.5) + 0.0005 * Math.sin((Math.atan2(x, z) * 30) + vnoise(x * 50, y * 50, z * 50) * 6);
  let d = headBase(x, y, z) - thick - strands;
  // keep only above the hairline (soft edge), never over the ears or the face
  d = smax(d, hairline(x, z) - y, 0.004);
  return d;
};

// ------------------------------------------------------------------ body
const sideParts = (s) => {
  const sx = s === 'l' ? 1 : -1;
  const ua = P['upperarm_' + s], la = P['lowerarm_' + s], hd = P['hand_' + s];
  const th = P['thigh_' + s], ca = P['calf_' + s], ft = P['foot_' + s], ball = P['ball_' + s];
  const arm = chain([add(ua, [-sx * 0.012, 0.0, 0]), lerp(ua, la, 0.45), la, lerp(la, hd, 0.35), hd], [0.037, 0.032, 0.0285, 0.0285, 0.0215], 0.01);
  const deltoid = ellipsoid(add(ua, [sx * 0.004, 0.006, 0.002]), [0.045, 0.04, 0.042]);
  const palmC = lerp(hd, P['middle_01_' + s], 0.55);
  const palm = ellipsoid(add(palmC, [0, -0.002, 0.002]), [0.042, 0.0125, 0.034], rotY(0));
  const fingers = ['index', 'middle', 'ring', 'pinky'].map((f) => {
    const r = f === 'pinky' ? 0.0064 : f === 'middle' ? 0.0078 : 0.0074;
    return chain([P[f + '_01_' + s], P[f + '_02_' + s], P[f + '_03_' + s], P[f + '_04_leaf_' + s]], [r, r * 0.95, r * 0.88, r * 0.8], 0.003);
  });
  const thumb = chain([lerp(hd, P['thumb_01_' + s], 0.5), P['thumb_01_' + s], P['thumb_02_' + s], P['thumb_03_' + s], P['thumb_04_leaf_' + s]], [0.011, 0.0095, 0.0088, 0.008, 0.0072], 0.004);
  const leg = chain([add(th, [0, 0.01, 0]), lerp(th, ca, 0.5), ca, lerp(ca, ft, 0.35), add(ft, [0, -0.002, 0.004])], [0.06, 0.05, 0.039, 0.039, 0.026], 0.012);
  const calf = ellipsoid(add(lerp(ca, ft, 0.3), [0, 0, -0.012]), [0.036, 0.07, 0.036]);
  const knee = ellipsoid(add(ca, [0, 0.004, 0.01]), [0.036, 0.04, 0.034]);
  const heel = ellipsoid([ft[0], 0.03, ft[2] - 0.012], [0.027, 0.03, 0.034]);
  const footBody = ellipsoid([ft[0] + sx * 0.002, 0.026, (ft[2] + ball[2]) * 0.5 + 0.012], [0.033, 0.024, 0.075]);
  const toes = ellipsoid([ball[0] + sx * 0.004, 0.017, ball[2] + 0.045], [0.037, 0.0135, 0.03]);
  return {
    skin: (x, y, z) => {
      let d = smin(arm(x, y, z), deltoid(x, y, z), 0.02);
      let h = palm(x, y, z);
      for (const f of fingers) h = smin(h, f(x, y, z), 0.006);
      h = smin(h, thumb(x, y, z), 0.008);
      d = smin(d, h, 0.012);
      let l = smin(leg(x, y, z), calf(x, y, z), 0.03);
      l = smin(l, knee(x, y, z), 0.02);
      let f2 = smin(heel(x, y, z), footBody(x, y, z), 0.02);
      f2 = smin(f2, toes(x, y, z), 0.012);
      l = smin(l, f2, 0.022);
      return Math.min(d, l);
    },
    ua, la, hd, th, ca, ft, ball, sx,
  };
};
const L = sideParts('l'), R = sideParts('r');

const chest = ellipsoid([0, 0.94, -0.014], [0.108, 0.098, 0.074]);
const belly = ellipsoid([0, 0.80, -0.006], [0.099, 0.1, 0.071]);
const hips = ellipsoid([0, 0.68, -0.026], [0.108, 0.085, 0.079]);
const trap = chain([[0, 1.045, -0.036], [0.085, 1.03, -0.042]], [0.034, 0.03], 0);
const trapR = chain([[0, 1.045, -0.036], [-0.085, 1.03, -0.042]], [0.034, 0.03], 0);
const neckF = roundCone([0, 1.02, -0.03], [0, 1.135, -0.016], 0.034, 0.03);
const butt = ellipsoid([0, 0.67, -0.05], [0.095, 0.065, 0.045]);

const torsoSkin = (x, y, z) => {
  let d = smin(chest(x, y, z), belly(x, y, z), 0.06);
  d = smin(d, hips(x, y, z), 0.05);
  d = smin(d, butt(x, y, z), 0.03);
  d = smin(d, smin(trap(x, y, z), trapR(x, y, z), 0.02), 0.04);
  return d;
};
const skinBody = (x, y, z) => {
  let d = torsoSkin(x, y, z);
  d = smin(d, L.skin(x, y, z), 0.03);
  d = smin(d, R.skin(x, y, z), 0.03);
  d = smin(d, neckF(x, y, z), 0.025);
  return d;
};

// ------------------------------------------------------------------ clothes
const sleeve = [L, R].map((S_) => {
  const dir = nrm(sub(S_.la, S_.ua));
  const end = lerp(S_.ua, S_.la, 0.5);
  const tube = roundCone(add(S_.ua, mul(dir, -0.03)), end, 0.05, 0.046);
  return (x, y, z) => smax(tube(x, y, z), dot(sub([x, y, z], end), dir), 0.002);
});
const shirt = (x, y, z) => {
  let d = smin(torsoSkin(x, y, z) - 0.011, Math.min(sleeve[0](x, y, z), sleeve[1](x, y, z)), 0.03);
  d = smax(d, 0.7 - y, 0.0); // tucked into the shorts
  // neck opening
  const nr = Math.hypot(x, (z + 0.026) * 0.95) - 0.045;
  d = smax(d, -nr, 0.006);
  d = smax(d, y - 1.07, 0.006);
  return d;
};
const shortLegs = [L, R].map((S_) => {
  const top = [S_.sx * 0.06, 0.69, -0.026];
  const hem = [S_.th[0] * 1.05, 0.455, S_.th[2] + 0.002];
  const t = roundCone(top, hem, 0.074, 0.068);
  return (x, y, z) => smax(t(x, y, z), 0.452 - y, 0.0);
});
const shorts = (x, y, z) => {
  let d = smin(hips(x, y, z) - 0.02, butt(x, y, z) - 0.01, 0.03);
  d = smin(d, Math.min(shortLegs[0](x, y, z), shortLegs[1](x, y, z)), 0.03);
  const legs = Math.min(L.skin(x, y, z), R.skin(x, y, z)) - 0.014;
  d = Math.min(d, smax(legs, 0.452 - y, 0.0));
  d = smax(d, y - 0.742, 0.0);
  return d;
};
// scarf: a band round the collar, a knot, two tails
const chestFront = frontZ(torsoSkin, 0, 1.0) + 0.011;
const scarfBand = torus([0, 1.05, -0.022], rotX(0.3), 0.044, 0.0085);
const knotC = [0, 1.0, chestFront + 0.01];
const knot = ellipsoid(knotC, [0.013, 0.012, 0.009]);
const tails = [-1, 1].map((sx) => {
  const tip = [sx * 0.03, 0.9, frontZ(torsoSkin, sx * 0.03, 0.9) + 0.016];
  const mid = lerp(knotC, tip, 0.5);
  const f = chain([knotC, add(mid, [0, 0, 0.002]), tip], [0.011, 0.0095, 0.0025], 0.004);
  const dir = nrm(sub(tip, knotC));
  const side = nrm([dir[1], -dir[0], 0]);
  const Rm = [side[0], dir[0], 0, side[1], dir[1], 0, 0, 0, 1]; // columns: side, dir, z
  return squashed(f, mid, Rm, 4.5);
});
const scarf = (x, y, z) => {
  let d = scarfBand(x, y, z);
  d = smin(d, knot(x, y, z), 0.006);
  d = smin(d, Math.min(tails[0](x, y, z), tails[1](x, y, z)), 0.004);
  return d;
};
// collar flaps (thin plates over the scarf band)
const collar = [-1, 1].map((sx) => roundBox([sx * 0.03, 1.052, chestFront - 0.008], [0.026, 0.014, 0.0028], 0.0026, mmul(rotZ(sx * 0.55), rotX(-0.55))));
const collarF = (x, y, z) => Math.min(collar[0](x, y, z), collar[1](x, y, z));
// sandals
const sandal = [L, R].map((S_) => {
  const ft = S_.ft, ball = S_.ball;
  const zc = (ft[2] + ball[2]) * 0.5 + 0.012;
  const sole = roundBox([ft[0] + S_.sx * 0.002, 0.007, zc], [0.039, 0.0075, 0.107], 0.006);
  const s1 = torus([ft[0], 0.012, ball[2] + 0.012], rotX(Math.PI / 2), 0.036, 0.0045);
  const s2 = torus([ft[0], 0.018, ft[2] + 0.03], rotX(Math.PI / 2), 0.035, 0.0045);
  const heel = torus([ft[0], 0.035, ft[2] - 0.012], rotZ(Math.PI / 2), 0.03, 0.0042);
  return (x, y, z) => {
    let d = sole(x, y, z);
    const st = Math.min(s1(x, y, z), s2(x, y, z));
    d = Math.min(d, smax(st, 0.008 - y, 0));
    d = Math.min(d, smax(heel(x, y, z), z - (ft[2] - 0.004), 0));
    return d;
  };
});
const sandals = (x, y, z) => Math.min(sandal[0](x, y, z), sandal[1](x, y, z));

// ------------------------------------------------------------------ the field
const skin = (x, y, z) => (y > 1.06 ? smin(skinBody(x, y, z), headDetail(x, y, z), 0.02) : (y > 0.98 ? smin(skinBody(x, y, z), headDetail(x, y, z), 0.02) : skinBody(x, y, z)));
const COMPONENTS = [
  ['skin', skin], ['shirt', shirt], ['shorts', shorts], ['scarf', scarf], ['collar', collarF],
  ['sandal', sandals], ['hair', hair], ['eyeL', eyeballs[0]], ['eyeR', eyeballs[1]],
];
function field(x, y, z) {
  let d = 1e9;
  for (const [, f] of COMPONENTS) { const v = f(x, y, z); if (v < d) d = v; }
  return d;
}
function component(x, y, z) {
  let best = 0, d = 1e9;
  for (let i = 0; i < COMPONENTS.length; i++) { const v = COMPONENTS[i][1](x, y, z); if (v < d) { d = v; best = i; } }
  return COMPONENTS[best][0];
}

// ------------------------------------------------------------------ surface nets
function mesh(box, h, yKeep) {
  const [x0, y0, z0] = box[0], [x1, y1, z1] = box[1];
  const nx = Math.ceil((x1 - x0) / h), ny = Math.ceil((y1 - y0) / h), nz = Math.ceil((z1 - z0) / h);
  const sx = nx + 1, sy = ny + 1, sz = nz + 1;
  const vals = new Float32Array(sx * sy * sz).fill(NaN);
  const C = 4; // coarse factor
  const band = h * C * 1.0 + h * 2;
  const idx = (i, j, k) => (k * sy + j) * sx + i;
  let evals = 0;
  for (let K = 0; K < nz; K += C) for (let Jj = 0; Jj < ny; Jj += C) for (let I = 0; I < nx; I += C) {
    const cx = x0 + (I + C / 2) * h, cy = y0 + (Jj + C / 2) * h, cz = z0 + (K + C / 2) * h;
    const d = field(cx, cy, cz); evals++;
    if (Math.abs(d) > band) continue;
    for (let k = K; k <= Math.min(K + C, nz); k++) for (let j = Jj; j <= Math.min(Jj + C, ny); j++) for (let i = I; i <= Math.min(I + C, nx); i++) {
      const q = idx(i, j, k);
      if (Number.isNaN(vals[q])) { vals[q] = field(x0 + i * h, y0 + j * h, z0 + k * h); evals++; }
    }
  }
  const cellV = new Int32Array(nx * ny * nz).fill(-1);
  const cidx = (i, j, k) => (k * ny + j) * nx + i;
  const pos = [];
  const corners = [[0, 0, 0], [1, 0, 0], [0, 1, 0], [1, 1, 0], [0, 0, 1], [1, 0, 1], [0, 1, 1], [1, 1, 1]];
  const edges = [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]];
  for (let k = 0; k < nz; k++) for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
    const v = new Array(8);
    let neg = 0, ok = true;
    for (let c = 0; c < 8; c++) {
      const val = vals[idx(i + corners[c][0], j + corners[c][1], k + corners[c][2])];
      if (Number.isNaN(val)) { ok = false; break; }
      v[c] = val; if (val < 0) neg++;
    }
    if (!ok || neg === 0 || neg === 8) continue;
    let px = 0, py = 0, pz = 0, n = 0;
    for (const [a, b] of edges) {
      if ((v[a] < 0) === (v[b] < 0)) continue;
      const t = v[a] / (v[a] - v[b]);
      px += corners[a][0] + (corners[b][0] - corners[a][0]) * t;
      py += corners[a][1] + (corners[b][1] - corners[a][1]) * t;
      pz += corners[a][2] + (corners[b][2] - corners[a][2]) * t;
      n++;
    }
    const wy = y0 + (j + py / n) * h;
    if (wy < yKeep[0] || wy > yKeep[1]) continue;
    cellV[cidx(i, j, k)] = pos.length / 3;
    pos.push(x0 + (i + px / n) * h, wy, z0 + (k + pz / n) * h);
  }
  const tris = [];
  const quad = (a, b, c, d, flip) => {
    if (a < 0 || b < 0 || c < 0 || d < 0) return;
    if (flip) tris.push(a, b, c, a, c, d); else tris.push(a, c, b, a, d, c);
  };
  for (let k = 1; k < nz; k++) for (let j = 1; j < ny; j++) for (let i = 0; i < nx; i++) {
    // x edge from (i,j,k) to (i+1,j,k)
    const a = vals[idx(i, j, k)], b = vals[idx(i + 1, j, k)];
    if (Number.isNaN(a) || Number.isNaN(b) || (a < 0) === (b < 0)) continue;
    quad(cellV[cidx(i, j - 1, k - 1)], cellV[cidx(i, j, k - 1)], cellV[cidx(i, j, k)], cellV[cidx(i, j - 1, k)], a < 0);
  }
  for (let k = 1; k < nz; k++) for (let j = 0; j < ny; j++) for (let i = 1; i < nx; i++) {
    const a = vals[idx(i, j, k)], b = vals[idx(i, j + 1, k)];
    if (Number.isNaN(a) || Number.isNaN(b) || (a < 0) === (b < 0)) continue;
    quad(cellV[cidx(i - 1, j, k - 1)], cellV[cidx(i - 1, j, k)], cellV[cidx(i, j, k)], cellV[cidx(i, j, k - 1)], a < 0);
  }
  for (let k = 0; k < nz; k++) for (let j = 1; j < ny; j++) for (let i = 1; i < nx; i++) {
    const a = vals[idx(i, j, k)], b = vals[idx(i, j, k + 1)];
    if (Number.isNaN(a) || Number.isNaN(b) || (a < 0) === (b < 0)) continue;
    quad(cellV[cidx(i - 1, j - 1, k)], cellV[cidx(i, j - 1, k)], cellV[cidx(i, j, k)], cellV[cidx(i - 1, j, k)], a < 0);
  }
  console.log(`  grid ${nx}x${ny}x${nz} h=${h * 1000} mm: ${evals} evals, ${pos.length / 3} verts, ${tris.length / 3} tris`);
  return { pos, tris };
}

function grad(x, y, z, e = 0.0004) {
  return nrm([field(x + e, y, z) - field(x - e, y, z), field(x, y + e, z) - field(x, y - e, z), field(x, y, z + e) - field(x, y, z - e)]);
}
function relax(pos) {
  for (let v = 0; v < pos.length; v += 3) {
    let x = pos[v], y = pos[v + 1], z = pos[v + 2];
    for (let it = 0; it < 2; it++) { const d = field(x, y, z); const g = grad(x, y, z); x -= g[0] * d; y -= g[1] * d; z -= g[2] * d; }
    pos[v] = x; pos[v + 1] = y; pos[v + 2] = z;
  }
}

// ------------------------------------------------------------------ colours
const C_ = (r, g, b) => [r, g, b];
const SKIN = C_(0.78, 0.6, 0.48), SKIN_SHADE = C_(0.7, 0.5, 0.4), LIP = C_(0.68, 0.44, 0.39);
const HAIR = C_(0.07, 0.055, 0.045), BROW = C_(0.16, 0.11, 0.08), LASH = C_(0.08, 0.06, 0.05);
const SHIRT = C_(0.93, 0.93, 0.91), SHORTS = C_(0.1, 0.13, 0.28), SCARF = C_(0.78, 0.07, 0.07), SANDAL = C_(0.1, 0.1, 0.13);
const SCLERA = C_(0.92, 0.9, 0.86), IRIS = C_(0.24, 0.13, 0.06), PUPIL = C_(0.02, 0.015, 0.012);
const mix = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];

function colour(x, y, z) {
  const comp = component(x, y, z);
  const n = vnoise(x * 60, y * 60, z * 60);
  if (comp === 'eyeL' || comp === 'eyeR') {
    const e = comp === 'eyeL' ? 0 : 1;
    const d = nrm(sub([x, y, z], eyeC[e]));
    const ang = Math.acos(clamp(dot(d, EYE_FWD[e]), -1, 1));
    const IR = 0.5, PU = 0.2;
    if (ang < PU) return PUPIL;
    if (ang < IR) {
      const t = (ang - PU) / (IR - PU);
      let c = mix(IRIS, mix(IRIS, C_(0.12, 0.06, 0.03), 0.8), smoothstep(0.75, 1.0, t));
      return mix(c, C_(0.36, 0.22, 0.1), 0.25 * vnoise(Math.atan2(d[0], d[1]) * 8, t * 3, 0));
    }
    return mix(SCLERA, C_(0.8, 0.72, 0.68), smoothstep(1.2, 1.45, ang));
  }
  if (comp === 'hair') return mix(HAIR, C_(0.13, 0.1, 0.08), 0.6 * vnoise(x * 400, y * 120, z * 400));
  if (comp === 'shirt' || comp === 'collar') {
    let c = mix(SHIRT, C_(0.84, 0.85, 0.86), 0.35 * n);
    // buttons and placket down the front, a pocket on the left chest
    if (z > 0 && Math.abs(x) < 0.004 && y > 0.68 && y < 1.0) c = mix(c, C_(0.8, 0.8, 0.8), 0.6);
    for (const by of [0.97, 0.9, 0.83, 0.76]) if (z > 0 && Math.hypot(x, y - by) < 0.0042) c = C_(0.86, 0.86, 0.84);
    if (z > 0 && x > 0.03 && x < 0.075 && y > 0.86 && y < 0.92) {
      const edge = Math.min(x - 0.03, 0.075 - x, y - 0.86, 0.92 - y);
      if (edge < 0.0025 || Math.abs(y - 0.905) < 0.0015) c = mix(c, C_(0.75, 0.76, 0.78), 0.7);
    }
    return c;
  }
  if (comp === 'shorts') {
    let c = mix(SHORTS, C_(0.07, 0.09, 0.2), 0.4 * n);
    if (y > 0.715) c = mix(c, C_(0.07, 0.09, 0.2), 0.5); // waistband
    if (y < 0.468) c = mix(c, C_(0.14, 0.17, 0.34), 0.5); // cuff
    return c;
  }
  if (comp === 'scarf') return mix(SCARF, C_(0.6, 0.04, 0.05), 0.4 * n);
  if (comp === 'sandal') return mix(SANDAL, C_(0.16, 0.16, 0.2), 0.3 * n);
  // skin, with the painted bits of the face
  let c = mix(SKIN, SKIN_SHADE, 0.35 * n);
  if (y > 1.09) {
    // brows: an arch above each eye, soft edged
    for (const sx of [-1, 1]) {
      const bx = (x * sx - 0.012) / 0.039; // 0 at the inner end .. 1 at the outer end
      if (bx > -0.1 && bx < 1.1 && z > 0.03) {
        const by = 1.2085 + 0.0045 * Math.sin(Math.PI * clamp(bx, 0, 1)) - 0.002 * bx;
        const half = 0.0034 * (1 - 0.45 * clamp(bx, 0, 1));
        const dv = Math.abs(y - by) - half;
        const t = smoothstep(0.0012, -0.0006, dv) * smoothstep(-0.1, 0.08, bx) * smoothstep(1.1, 0.9, bx);
        c = mix(c, BROW, t * (0.75 + 0.25 * vnoise(x * 900, y * 900, 0)));
      }
    }
    // lash line along the upper rim of each opening, lighter along the lower rim
    for (let e = 0; e < 2; e++) {
      const de = len(sub([x, y, z], eyeC[e])) - EYE_R;
      const dy = y - eyeC[e][1];
      if (de < 0.0022 && Math.abs(x - eyeC[e][0]) < 0.016 && z > eyeC[e][2]) {
        if (dy > 0.0015) c = mix(c, LASH, smoothstep(0.0022, 0.0008, de));
        else if (dy < -0.002) c = mix(c, SKIN_SHADE, 0.6 * smoothstep(0.0022, 0.0008, de));
      }
    }
    // lips and the mouth line
    const lx = Math.abs(x) / 0.021, ly = (y - MOUTH_Y) / 0.0105;
    if (lx < 1.2 && Math.abs(ly) < 1.2 && z > zMouth - 0.012) {
      c = mix(c, LIP, smoothstep(1.05, 0.75, Math.hypot(lx, ly)) * 0.85);
      if (Math.abs(y - MOUTH_Y) < 0.0012 && Math.abs(x) < 0.0175) c = mix(c, C_(0.3, 0.14, 0.12), 0.8);
    }
    // nostrils
    for (const sx of [-1, 1]) if (Math.hypot(x - sx * 0.0058, (y - 1.1455) * 1.6) < 0.0028 && z > zNose) c = mix(c, C_(0.35, 0.2, 0.16), 0.75);
  }
  return c;
}

// ------------------------------------------------------------------ skin weights
const SEGS = [];
const segOf = (bone, a, b) => SEGS.push({ b: BI[bone], a, c: b });
segOf('pelvis', [0, 0.62, -0.03], sp1);
segOf('spine_01', sp1, sp2); segOf('spine_02', sp2, sp3); segOf('spine_03', sp3, [0, 1.04, -0.02]);
segOf('neck_01', neck, head); segOf('Head', head, [0, 1.3, 0]);
for (const s of ['l', 'r']) {
  segOf('clavicle_' + s, P['clavicle_' + s], P['upperarm_' + s]);
  segOf('upperarm_' + s, P['upperarm_' + s], P['lowerarm_' + s]);
  segOf('lowerarm_' + s, P['lowerarm_' + s], P['hand_' + s]);
  segOf('hand_' + s, P['hand_' + s], lerp(P['hand_' + s], P['middle_01_' + s], 0.9));
  for (const f of ['index', 'middle', 'ring', 'pinky', 'thumb']) {
    segOf(f + '_01_' + s, P[f + '_01_' + s], P[f + '_02_' + s]);
    segOf(f + '_02_' + s, P[f + '_02_' + s], P[f + '_03_' + s]);
    segOf(f + '_03_' + s, P[f + '_03_' + s], P[f + '_04_leaf_' + s]);
  }
  segOf('thigh_' + s, P['thigh_' + s], P['calf_' + s]);
  segOf('calf_' + s, P['calf_' + s], P['foot_' + s]);
  segOf('foot_' + s, P['foot_' + s], P['ball_' + s]);
  segOf('ball_' + s, P['ball_' + s], P['ball_leaf_' + s]);
}
const sideOf = (name) => (name.endsWith('_l') ? 1 : name.endsWith('_r') ? -1 : 0);
SEGS.forEach((s) => { s.side = sideOf(BONES[s.b].name); s.name = BONES[s.b].name; });

function segDist(p, s) {
  const ab = sub(s.c, s.a); const t = clamp(dot(sub(p, s.a), ab) / dot(ab, ab), 0, 1);
  return len(sub(p, add(s.a, mul(ab, t))));
}
function weightsFor(p, comp) {
  const px = p[0];
  const isHand = Math.abs(px) > 0.42;
  const ws = [];
  for (const s of SEGS) {
    if (s.side !== 0 && Math.sign(px) !== s.side && Math.abs(px) > 0.015) continue;
    if (!isHand && /^(index|middle|ring|pinky|thumb)/.test(s.name)) continue;
    const d = segDist(p, s);
    ws.push([s.b, 1 / Math.pow(d + (isHand ? 0.004 : 0.012), 4)]);
  }
  // the head and everything on it ride the Head bone alone
  if (comp === 'hair' || comp === 'eyeL' || comp === 'eyeR' || (p[1] > 1.115 && Math.abs(px) < 0.12)) return [[BI.Head, 1]];
  ws.sort((a, b) => b[1] - a[1]);
  const top = ws.slice(0, 4);
  const tot = top.reduce((a, w) => a + w[1], 0);
  return top.map((w) => [w[0], w[1] / tot]);
}

// ------------------------------------------------------------------ build
console.log('surface nets...');
const body = mesh([[-0.64, -0.004, -0.17], [0.64, 1.07, 0.17]], 0.005, [-1, 1.052]);
const headM = mesh([[-0.1, 1.035, -0.125], [0.1, 1.33, 0.13]], 0.0019, [1.046, 2]);
console.log('relaxing onto the surface...');
relax(body.pos); relax(headM.pos);

function finish(m) {
  const n = m.pos.length / 3;
  const normals = new Float32Array(n * 3), colors = new Float32Array(n * 3);
  const comps = new Array(n);
  for (let v = 0; v < n; v++) {
    const x = m.pos[v * 3], y = m.pos[v * 3 + 1], z = m.pos[v * 3 + 2];
    const g = grad(x, y, z, 0.0003);
    normals.set(g, v * 3);
    comps[v] = component(x, y, z);
    colors.set(colour(x, y, z), v * 3);
  }
  return { normals, colors, comps };
}
console.log('colours and normals...');
const fb = finish(body), fh = finish(headM);

function skinWeights(m, comps) {
  const n = m.pos.length / 3;
  const nb = BONES.length;
  let W = new Float32Array(n * nb);
  for (let v = 0; v < n; v++) for (const [b, w] of weightsFor([m.pos[v * 3], m.pos[v * 3 + 1], m.pos[v * 3 + 2]], comps[v])) W[v * nb + b] = w;
  // smooth over the surface (not across the hands' fingers, not the head)
  const adj = Array.from({ length: n }, () => new Set());
  for (let t = 0; t < m.tris.length; t += 3) {
    const [a, b, c] = [m.tris[t], m.tris[t + 1], m.tris[t + 2]];
    adj[a].add(b).add(c); adj[b].add(a).add(c); adj[c].add(a).add(b);
  }
  for (let it = 0; it < 4; it++) {
    const W2 = new Float32Array(W);
    for (let v = 0; v < n; v++) {
      const ax = Math.abs(m.pos[v * 3]);
      if (ax > 0.43 || m.pos[v * 3 + 1] > 1.115) continue;
      const nb_ = adj[v]; if (!nb_.size) continue;
      for (let b = 0; b < nb; b++) {
        let s = 0; for (const u of nb_) s += W[u * nb + b];
        W2[v * nb + b] = 0.5 * W[v * nb + b] + 0.5 * s / nb_.size;
      }
    }
    W = W2;
  }
  const idx = new Uint16Array(n * 4), wts = new Float32Array(n * 4);
  for (let v = 0; v < n; v++) {
    const row = [];
    for (let b = 0; b < nb; b++) if (W[v * nb + b] > 1e-4) row.push([b, W[v * nb + b]]);
    row.sort((a, b) => b[1] - a[1]);
    const top = row.slice(0, 4); const tot = top.reduce((a, w) => a + w[1], 0) || 1;
    top.forEach(([b, w], i) => { idx[v * 4 + i] = b; wts[v * 4 + i] = w / tot; });
  }
  return { idx, wts };
}
console.log('skin weights...');
const wb = skinWeights(body, fb.comps), wh = skinWeights(headM, fh.comps);

// merge the two meshes, convert to bind units
const nB = body.pos.length / 3, nH = headM.pos.length / 3;
const posAll = new Float32Array((nB + nH) * 3);
for (let i = 0; i < nB * 3; i++) posAll[i] = body.pos[i] / S;
for (let i = 0; i < nH * 3; i++) posAll[nB * 3 + i] = headM.pos[i] / S;
const nrmAll = new Float32Array([...fb.normals, ...fh.normals]);
const colAll = new Float32Array([...fb.colors, ...fh.colors]);
const idxAll = new Uint16Array([...wb.idx, ...wh.idx]);
const wtsAll = new Float32Array([...wb.wts, ...wh.wts]);
const triAll = new Uint32Array(body.tris.length + headM.tris.length);
triAll.set(body.tris); for (let i = 0; i < headM.tris.length; i++) triAll[body.tris.length + i] = headM.tris[i] + nB;

const geo = new THREE.BufferGeometry();
geo.setAttribute('position', new THREE.BufferAttribute(posAll, 3));
geo.setAttribute('normal', new THREE.BufferAttribute(nrmAll, 3));
geo.setAttribute('color', new THREE.BufferAttribute(colAll, 3));
geo.setAttribute('skinIndex', new THREE.BufferAttribute(idxAll, 4));
geo.setAttribute('skinWeight', new THREE.BufferAttribute(wtsAll, 4));
geo.setIndex(new THREE.BufferAttribute(triAll, 1));

// bones: names and rest positions (bind units); Godot re-binds them to the real rig
const bones = BONES.map((b) => { const o = new THREE.Bone(); o.name = b.name; return o; });
BONES.forEach((b, i) => {
  const p = new THREE.Vector3(...b.pos);
  if (b.parent >= 0) { bones[b.parent].add(bones[i]); p.sub(new THREE.Vector3(...BONES[b.parent].pos)); }
  bones[i].position.copy(p);
});
const mat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.7, metalness: 0 });
mat.name = 'Boy3';
const sm = new THREE.SkinnedMesh(geo, mat);
sm.name = 'Boy3Body';
const roots = bones.filter((_, i) => BONES[i].parent < 0);
const scene = new THREE.Scene();
const armature = new THREE.Group(); armature.name = 'Boy3Rig';
roots.forEach((r) => armature.add(r));
armature.add(sm);
scene.add(armature);
scene.updateMatrixWorld(true);
sm.bind(new THREE.Skeleton(bones));

// Node has no FileReader: the exporter only needs readAsArrayBuffer / readAsDataURL
globalThis.FileReader = class {
  readAsArrayBuffer(blob) { blob.arrayBuffer().then((ab) => { this.result = ab; this.onloadend && this.onloadend(); this.onload && this.onload({ target: this }); }); }
  readAsDataURL(blob) { blob.arrayBuffer().then((ab) => { this.result = 'data:' + (blob.type || 'application/octet-stream') + ';base64,' + Buffer.from(ab).toString('base64'); this.onloadend && this.onloadend(); this.onload && this.onload({ target: this }); }); }
};
const out = path.join(ROOT, 'assets/characters/boy3/boy3.glb');
fs.mkdirSync(path.dirname(out), { recursive: true });
new GLTFExporter().parse(scene, (glb) => {
  fs.writeFileSync(out, Buffer.from(glb));
  console.log('wrote', out, Math.round(fs.statSync(out).size / 1024), 'KB,', (nB + nH), 'verts,', triAll.length / 3, 'tris');
}, (e) => { console.error(e); process.exit(1); }, { binary: true });
