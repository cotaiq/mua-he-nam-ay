# Kế hoạch 4a: Hang Bí Mật — tầng 1 (hình khối, cửa sau thác, bẫy, trại nghỉ)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tầng 1 của Hang Bí Mật sau màn thác: 7 phòng nối bằng hành lang (có vòng lặp), sàn phẳng đi được, cửa hang cắt vào vách núi sau thác, tối như Hang Dơi (cần đèn pin), 4 loại bẫy hài không máu, một trại nghỉ (hồi sức, lưu, hồi sinh ở trại). Chừa sẵn vị trí 5 hòm cho kế hoạch 4b.

**Architecture:** Hình hang nướng offline bằng Python (`tools/gen_secret_cave.py`): trường khoảng cách (SDF) gồm phòng hình elipsoit và hành lang hình capsule, cắt sàn phẳng, thêm nhiễu cho vách, rồi dựng lưới bằng "surface nets". Kết quả là mesh nhị phân cộng bản đồ sàn/trần/độ sâu. Khi chạy, `game/cave2/SecretCave.gd` nạp mesh, tạo va chạm trimesh, trả lời `inside()`/`ground_at()`/`darkness_at()`, và cắt lỗ vào địa hình núi theo đúng công thức của `game/mountain/Cave.gd`. Bẫy: luật thuần `TrapRules.gd` và cảnh `Traps.gd`. Trại: `Camp.gd`.

**Tech Stack:** Python 3.14 + numpy + scipy (đã có), Godot 4.7.2 GDScript.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §6 (Hang Bí Mật), §7 (không máu me). Bản đồ code: `docs/superpowers/plans/notes/cave-map.md` (tóm tắt Cave.gd, thác, địa hình; agent điều phối tạo file này từ báo cáo khảo sát).

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check và unit test.
- Parse check: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|PARSE CHECK"`; đạt khi chỉ có dòng `PARSE CHECK done`.
- Unit test: `... --headless --path D:/game --script res://tests/run_tests.gd -- --only=<chuỗi>`; đạt khi dòng cuối `TESTS PASSED`.
- Chạy GPU (game, capture) luôn `--position -4000,-4000`, không kèm `--headless`; thoát 127 là driver crash, chạy lại một lần; **không chạy GPU khi agent khác đang chạy GPU** (hỏi agent điều phối nếu cần).
- Không sửa `game/mountain/Cave.gd` ngoài đúng chỗ task K2 cho phép (một biến và một dòng `maxf`).
- Tọa độ chốt: chân thác (43.0, 0.48, -213.04), nước chảy về +z, đá núi ở phía -z. Vách địa hình tại x=43: y≈0 ở z=-213, y≈33 ở z=-214. Hang Dơi kết thúc ở (43, 20.8, -294): **toàn bộ hang mới giữ z ≥ -285**; tránh vùng đất thấp x ≥ 58, z -225..-240.
- Không máu me: bẫy chỉ đẩy lùi, làm choáng, bẫy lưới giữ chân; dính bẫy mất một ít thể lực/máu qua `combat.hurt_player` (có đẩy lùi) và hiện chữ tượng thanh.
- Mọi phần thưởng và cờ (trại đã ghé) đi qua `game.service.request` với sự kiện `Events.flag`; không ghi thẳng vào `core.data`.
- Script mới không dùng `class_name`. Chữ cho người chơi bằng tiếng Việt có dấu.
- Làn này chạy song song với kế hoạch 2 và 5. **Chỉ sửa file liệt kê trong task.** `SceneRebuilder.gd` chỉ sửa đúng các hàm nêu tên; đọc lại file ngay trước khi sửa.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `assets/data/cave_rooms.json` | bố cục tầng 1: phòng, hành lang, hồ, hốc tránh, vị trí hòm/bẫy/trại | K1 |
| `tools/gen_secret_cave.py` | nướng SDF → mesh + bản đồ sàn/trần/độ sâu | K1 |
| `assets/cave2/floor1_mesh.bin`, `assets/cave2/floor1_meta.json` | kết quả nướng | K1 |
| `game/cave2/SecretCave.gd` | nạp, vật liệu, va chạm, truy vấn, ánh sáng, đèn lồng | K2 |
| `game/cave2/TerrainHole.gd` | cắt lỗ địa hình (chép công thức Cave._cut_terrain) | K2 |
| `SceneRebuilder.gd` (`_cave_setup`, `_cave_ground`, `_cave_camera`, `_cave_update`, `respawn_point`), `game/AudioManager.gd` (2 chỗ `game.cave.inside`), `game/mountain/Cave.gd` (`extra_darkness`) | nối vào game | K2, K4 |
| `game/cave2/TrapRules.gd`, `game/cave2/Traps.gd` | 4 bẫy | K3 |
| `game/cave2/Camp.gd` | trại nghỉ | K4 |
| `tools/CaptureSecretCave.gd` | ảnh kiểm tra | K2 |

---

### Task K1: Bố cục và công cụ nướng hang

**Files:**
- Create: `assets/data/cave_rooms.json`, `tools/gen_secret_cave.py`, `assets/cave2/floor1_mesh.bin`, `assets/cave2/floor1_meta.json` (do công cụ tạo)
- Test: `tests/cave2/test_secret_cave_bake.gd`

**Interfaces:**
- Consumes: `assets/mountains/height.bin` + `meta.json` (lưới 1 m, x0 -424, z0 -441, n 833, float32 hàng theo z).
- Produces: `floor1_meta.json` có các khóa: `origin` [x0, y0, z0] của lưới, `res` 0.5, `size` [nx, ny, nz], `map` {`x0`, `z0`, `res`, `nx`, `nz`} cho bản đồ 2D, `counts` {`verts`, `tris`}, `offsets` (byte) {`pos`, `nrm`, `col`, `idx`, `floor`, `ceil`, `depth`}, `mouth` [x, y, z], `rooms` (chép từ layout, thêm `id`), `anchors` (chép từ layout), `pool` {`c`: [x, z], `r`: [rx, rz], `y`}, `min_cover` (m đá nhỏ nhất trên trần). `floor1_mesh.bin`: float32 pos (verts×3), float32 nrm (verts×3), float32 col (verts×4: r độ sâu, g ẩm, b rêu, a 1), int32 idx (tris×3, **đã xếp chiều kim đồng hồ nhìn từ trong hang**), float32 floor (nz×nx, NaN = không phải hang), float32 ceil (nz×nx), float32 depth (nz×nx, mét theo đường đi từ cửa).

- [ ] **Step 1: `assets/data/cave_rooms.json`**

```json
{
	"version": 1,
	"mouth": [43.0, 0.45, -212.6],
	"clip_z": -213.9,
	"rooms": [
		{"id": "cua_hang", "name": "Cửa hang", "c": [43.0, -219.0], "floor": 0.5, "size": [7.0, 6.0], "h": 4.2},
		{"id": "trai", "name": "Trại nghỉ", "c": [43.0, -232.0], "floor": 1.0, "size": [9.0, 8.0], "h": 5.0},
		{"id": "chuong_da", "name": "Phòng chuông đá", "c": [32.5, -246.0], "floor": 1.2, "size": [8.0, 8.0], "h": 5.0},
		{"id": "kho_nho", "name": "Kho nhỏ", "c": [34.0, -268.0], "floor": 1.5, "size": [6.0, 6.0], "h": 4.0},
		{"id": "sanh_lon", "name": "Sảnh lớn", "c": [44.5, -261.0], "floor": 3.0, "size": [13.0, 11.0], "h": 7.0},
		{"id": "da_khac", "name": "Phòng đá khắc", "c": [51.0, -279.0], "floor": 3.5, "size": [7.0, 7.0], "h": 4.5},
		{"id": "hang_doi_nho", "name": "Hốc dơi", "c": [54.0, -244.0], "floor": 1.0, "size": [7.0, 6.0], "h": 4.5}
	],
	"corridors": [
		{"a": [43.0, -211.5], "b": [43.0, -219.0], "fa": 0.45, "fb": 0.5, "r": 1.6},
		{"a": [43.0, -219.0], "b": [43.0, -232.0], "fa": 0.5, "fb": 1.0, "r": 1.6},
		{"a": [43.0, -232.0], "b": [32.5, -246.0], "fa": 1.0, "fb": 1.2, "r": 1.5},
		{"a": [32.5, -246.0], "b": [34.0, -268.0], "fa": 1.2, "fb": 1.5, "r": 1.4, "trap": "phi_tieu"},
		{"a": [43.0, -232.0], "b": [44.0, -255.0], "fa": 1.0, "fb": 3.0, "r": 1.7, "trap": "da_lan"},
		{"a": [44.5, -261.0], "b": [51.0, -279.0], "fa": 3.0, "fb": 3.5, "r": 1.5, "trap": "luoi"},
		{"a": [43.0, -232.0], "b": [54.0, -244.0], "fa": 1.0, "fb": 1.0, "r": 1.5},
		{"a": [54.0, -244.0], "b": [48.0, -258.0], "fa": 1.0, "fb": 3.0, "r": 1.4}
	],
	"alcoves": [
		{"c": [41.2, -241.0], "floor": 1.85, "r": 1.3},
		{"c": [45.6, -247.5], "floor": 2.4, "r": 1.3}
	],
	"pool": {"c": [47.5, -264.0], "r": [3.2, 2.2], "depth": 0.7},
	"anchors": {
		"camp": [43.0, 1.0, -232.0],
		"lantern": [45.5, 1.0, -229.5],
		"chests": [
			{"id": "c1", "room": "chuong_da", "p": [30.0, 1.2, -248.5], "tier": "thuong"},
			{"id": "c2", "room": "kho_nho", "p": [34.0, 1.5, -270.2], "tier": "tot"},
			{"id": "c3", "room": "sanh_lon", "p": [40.0, 3.0, -265.5], "tier": "tot"},
			{"id": "c4", "room": "hang_doi_nho", "p": [56.3, 1.0, -245.5], "tier": "thuong"},
			{"id": "c5", "room": "da_khac", "p": [52.5, 3.5, -281.5], "tier": "hiem"}
		],
		"traps": [
			{"id": "phi_tieu", "kind": "darts", "trigger": [33.3, 1.35, -257.0], "r": 1.6, "wall": [31.6, 2.1, -257.0], "dir": [1.0, 0.0, 0.0]},
			{"id": "da_lan", "kind": "boulder", "trigger": [43.4, 1.6, -239.0], "r": 1.4, "start": [44.0, 4.2, -255.0], "end": [43.0, 1.4, -233.5]},
			{"id": "luoi", "kind": "net", "trigger": [47.5, 3.2, -270.0], "r": 1.3},
			{"id": "doi", "kind": "bats", "trigger": [54.0, 1.2, -244.0], "r": 3.0}
		]
	}
}
```

- [ ] **Step 2: `tools/gen_secret_cave.py`**

```python
"""Bakes the Secret Cave floor 1 (spec §6) from assets/data/cave_rooms.json.

Signed distance field (negative = open cave): rooms are ellipsoids, corridors
capsules (a little taller than wide), side alcoves spheres; every shape is cut
flat at its own floor (corridor floors ramp between their ends), a pool is
sunk into the big hall, walls and roof get two octaves of value noise (the
floor stays flat for walking). The surface is meshed with naive surface nets
(one vertex per cell = the mean of the edge crossings, one quad per crossed
grid edge), normals from the SDF gradient, triangles wound clockwise seen
from inside (Godot front faces). Faces in front of the cliff (z > clip_z) are
dropped: the mouth is an open end that the terrain hole shows.

Also writes, on the 2D map grid: the floor and roof heights (NaN outside) and
the walking distance from the mouth (depth). Vertex colour: r = depth / 35 m,
g = wetness (spray at the mouth, the pool), b = moss patches, a = 1.

    python tools/gen_secret_cave.py
Writes assets/cave2/floor1_mesh.bin and floor1_meta.json; prints a check.
"""
import json
import math
import os
import sys

import numpy as np
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LAYOUT = os.path.join(ROOT, "assets", "data", "cave_rooms.json")
OUT_DIR = os.path.join(ROOT, "assets", "cave2")
RES = 0.5
BOUNDS = ((22.0, 64.0), (-1.5, 12.0), (-290.0, -209.0))  # x, y, z
SEED = 19910


def value_noise(shape, cell, rng):
    """Smooth 3D value noise in [-1, 1] on a grid of `shape`, lattice every `cell` samples."""
    lat = [int(math.ceil(s / cell)) + 2 for s in shape]
    g = rng.uniform(-1.0, 1.0, lat).astype(np.float32)
    coords = np.meshgrid(*[np.arange(s, dtype=np.float32) / cell for s in shape], indexing="ij")
    return ndimage.map_coordinates(g, coords, order=3, mode="nearest")


def build_sdf(layout):
    (x0, x1), (y0, y1), (z0, z1) = BOUNDS
    xs = np.arange(x0, x1 + 1e-6, RES, dtype=np.float32)
    ys = np.arange(y0, y1 + 1e-6, RES, dtype=np.float32)
    zs = np.arange(z0, z1 + 1e-6, RES, dtype=np.float32)
    X, Y, Z = np.meshgrid(xs, ys, zs, indexing="ij")
    best = np.full(X.shape, 1e9, dtype=np.float32)   # union of the floor-cut shapes (picks the nearest shape)
    raw = np.full(X.shape, 1e9, dtype=np.float32)    # that shape's own distance, before its floor cut
    floor = np.full(X.shape, 0.0, dtype=np.float32)  # that shape's floor

    def take(d, fl):
        cut = np.maximum(d, fl - Y)          # flat floor
        m = cut < best
        best[m] = cut[m]
        raw[m] = d[m]
        floor[m] = fl[m]

    for room in layout["rooms"]:
        cx, cz = room["c"]
        sx, sz = room["size"]
        fl = float(room["floor"])
        h = float(room["h"])
        cy = fl + h * 0.38
        hx, hy, hz = sx * 0.5, h * 0.62 + 0.4, sz * 0.5
        q = np.sqrt(((X - cx) / hx) ** 2 + ((Y - cy) / hy) ** 2 + ((Z - cz) / hz) ** 2)
        d = (q - 1.0) * min(hx, hy, hz)
        take(d, np.full(X.shape, fl, dtype=np.float32))

    for c in layout["corridors"]:
        ax, az = c["a"]
        bx, bz = c["b"]
        fa, fb, r = float(c["fa"]), float(c["fb"]), float(c["r"])
        dx, dz = bx - ax, bz - az
        L2 = dx * dx + dz * dz
        t = np.clip(((X - ax) * dx + (Z - az) * dz) / max(L2, 1e-6), 0.0, 1.0)
        fl = (fa + (fb - fa) * t).astype(np.float32)
        px, pz = ax + dx * t, az + dz * t
        py = fl + 1.25
        d = np.sqrt((X - px) ** 2 + ((Y - py) / 1.3) ** 2 + (Z - pz) ** 2) - r
        take(d, fl)

    for a in layout.get("alcoves", []):
        cx, cz = a["c"]
        fl = float(a["floor"])
        d = np.sqrt((X - cx) ** 2 + ((Y - fl - 1.0) / 1.2) ** 2 + (Z - cz) ** 2) - float(a["r"])
        take(d, np.full(X.shape, fl, dtype=np.float32))

    pool = layout.get("pool")
    if pool:
        px, pz = pool["c"]
        rx, rz = pool["r"]
        e = ((X - px) / rx) ** 2 + ((Z - pz) / rz) ** 2
        sink = (float(pool["depth"]) * np.sqrt(np.clip(1.0 - e, 0.0, None))).astype(np.float32)
        floor = floor - sink  # the floor cut below is re-applied, so the pool is carved

    rng = np.random.default_rng(SEED)
    n = value_noise(raw.shape, 3.2, rng) * 0.35 + value_noise(raw.shape, 1.4, rng) * 0.12
    above = np.clip((Y - floor - 0.25) / 0.9, 0.0, 1.0)
    sdf = np.maximum(raw + n * above, floor - Y)
    return sdf, floor, (xs, ys, zs)


def surface_nets(sdf, axes):
    xs, ys, zs = axes
    nx, ny, nz = sdf.shape
    inside = sdf < 0.0
    corners = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
    edges = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
    cs = [sdf[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k] for (i, j, k) in corners]
    acc = np.zeros((nx - 1, ny - 1, nz - 1, 3), dtype=np.float32)
    cnt = np.zeros((nx - 1, ny - 1, nz - 1), dtype=np.float32)
    for a, b in edges:
        va, vb = cs[a], cs[b]
        cross = (va < 0) != (vb < 0)
        t = np.where(cross, va / np.where(va - vb == 0, 1e-9, va - vb), 0.0)
        pa, pb = np.array(corners[a], np.float32), np.array(corners[b], np.float32)
        for ax in range(3):
            acc[..., ax] += np.where(cross, pa[ax] + (pb[ax] - pa[ax]) * t, 0.0)
        cnt += cross
    active = cnt > 0
    vid = np.full(active.shape, -1, dtype=np.int64)
    vid[active] = np.arange(int(active.sum()))
    ii, jj, kk = np.nonzero(active)
    local = acc[active] / cnt[active][:, None]
    pos = np.stack([xs[0] + (ii + local[:, 0]) * RES, ys[0] + (jj + local[:, 1]) * RES, zs[0] + (kk + local[:, 2]) * RES], axis=1)

    quads = []
    # x edges: cells (i, j-1..j, k-1..k)
    s0, s1 = inside[:-1, 1:-1, 1:-1], inside[1:, 1:-1, 1:-1]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        j, k = j + 1, k + 1
        quads.append((vid[i, j - 1, k - 1], vid[i, j, k - 1], vid[i, j, k], vid[i, j - 1, k]))
    s0, s1 = inside[1:-1, :-1, 1:-1], inside[1:-1, 1:, 1:-1]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        i, k = i + 1, k + 1
        quads.append((vid[i - 1, j, k - 1], vid[i - 1, j, k], vid[i, j, k], vid[i, j, k - 1]))
    s0, s1 = inside[1:-1, 1:-1, :-1], inside[1:-1, 1:-1, 1:]
    for i, j, k in zip(*np.nonzero(s0 != s1)):
        i, j = i + 1, j + 1
        quads.append((vid[i - 1, j - 1, k], vid[i, j - 1, k], vid[i, j, k], vid[i - 1, j, k]))
    q = np.array([qq for qq in quads if min(qq) >= 0], dtype=np.int64)
    tris = np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]], axis=0)
    return pos.astype(np.float32), tris


def gradient_at(sdf, axes, pos):
    xs, ys, zs = axes
    g = np.gradient(sdf, RES)
    coords = [(pos[:, 0] - xs[0]) / RES, (pos[:, 1] - ys[0]) / RES, (pos[:, 2] - zs[0]) / RES]
    out = np.stack([ndimage.map_coordinates(gi, coords, order=1, mode="nearest") for gi in g], axis=1)
    n = np.linalg.norm(out, axis=1, keepdims=True)
    return out / np.maximum(n, 1e-6)


def mountain_height():
    meta = json.load(open(os.path.join(ROOT, "assets", "mountains", "meta.json")))
    n = int(meta["n"])
    h = np.fromfile(os.path.join(ROOT, "assets", "mountains", "height.bin"), dtype=np.float32).reshape(n, n)
    return h, float(meta["x0"]), float(meta["z0"])


def main():
    layout = json.load(open(LAYOUT, encoding="utf-8"))
    sdf, floor_field, axes = build_sdf(layout)
    xs, ys, zs = axes
    pos, tris = surface_nets(sdf, axes)
    normals = -gradient_at(sdf, axes, pos)  # into the open cave
    # clockwise seen from the cave side: cross(b-a, c-a) must point away from the normal
    a, b, c = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
    fn = np.cross(b - a, c - a)
    avg_n = (normals[tris[:, 0]] + normals[tris[:, 1]] + normals[tris[:, 2]])
    flip = np.einsum("ij,ij->i", fn, avg_n) > 0
    tris[flip] = tris[flip][:, [0, 2, 1]]
    # the open mouth: drop faces in front of the cliff
    cz = (a[:, 2] + b[:, 2] + c[:, 2]) / 3.0
    tris = tris[cz <= float(layout["clip_z"])]

    # 2D maps: floor and roof of the open column, walking depth from the mouth
    inside = sdf < 0.0
    has = inside.any(axis=1)
    first = np.argmax(inside, axis=1)
    last = inside.shape[1] - 1 - np.argmax(inside[:, ::-1, :], axis=1)
    fl = np.where(has, ys[0] + first * RES, np.nan).astype(np.float32)
    ce = np.where(has, ys[0] + last * RES, np.nan).astype(np.float32)
    # the floor to walk on is the flat cut, not the first sample above it
    fl_exact = np.take_along_axis(floor_field, first[:, None, :], axis=1)[:, 0, :]
    fl = np.where(has, fl_exact, np.nan).astype(np.float32)
    walk = has & (np.nan_to_num(ce) - np.nan_to_num(fl) > 1.9)
    mx, my, mz = layout["mouth"]
    mi, mk = int(round((mx - xs[0]) / RES)), int(round((layout["clip_z"] - 0.5 - zs[0]) / RES))
    depth = np.full(walk.shape, np.inf, dtype=np.float32)
    depth[mi, mk] = 0.0
    frontier = [(mi, mk)]
    while frontier:  # 4-neighbour BFS in metres (small grid: fast enough)
        nxt = []
        for i, k in frontier:
            d = depth[i, k] + RES
            for di, dk in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                p, q2 = i + di, k + dk
                if 0 <= p < walk.shape[0] and 0 <= q2 < walk.shape[1] and walk[p, q2] and depth[p, q2] > d:
                    if abs(float(fl[p, q2]) - float(fl[i, k])) < 0.45:
                        depth[p, q2] = d
                        nxt.append((p, q2))
        frontier = nxt
    depth_out = np.where(np.isfinite(depth), depth, np.nan).astype(np.float32)

    # vertex colours
    vi = np.clip(np.round((pos[:, 0] - xs[0]) / RES).astype(int), 0, walk.shape[0] - 1)
    vk = np.clip(np.round((pos[:, 2] - zs[0]) / RES).astype(int), 0, walk.shape[1] - 1)
    dv = np.nan_to_num(depth_out[vi, vk], nan=35.0)
    wet = np.clip(np.exp(-np.maximum(0.0, dv) / 6.0), 0, 1)
    pool = layout["pool"]
    e = ((pos[:, 0] - pool["c"][0]) / (pool["r"][0] + 2.0)) ** 2 + ((pos[:, 2] - pool["c"][1]) / (pool["r"][1] + 2.0)) ** 2
    wet = np.maximum(wet, np.clip(1.0 - e, 0, 1))
    moss_n = value_noise((len(xs), len(ys), len(zs)), 5.0, np.random.default_rng(SEED + 1))
    mv = ndimage.map_coordinates(moss_n, [(pos[:, 0] - xs[0]) / RES, (pos[:, 1] - ys[0]) / RES, (pos[:, 2] - zs[0]) / RES], order=1)
    moss = np.clip((mv - 0.35) / 0.3, 0, 1) * np.clip(dv / 8.0, 0, 1)
    col = np.stack([np.clip(dv / 35.0, 0, 1), wet, moss, np.ones_like(wet)], axis=1).astype(np.float32)

    # rock cover over the roof
    h, hx0, hz0 = mountain_height()
    cover = []
    for i in range(0, walk.shape[0], 2):
        for k in range(0, walk.shape[1], 2):
            if has[i, k] and xs[i] > 0 and zs[k] < float(layout["clip_z"]) - 1.5:
                gx, gz = int(round(xs[i] - hx0)), int(round(zs[k] - hz0))
                cover.append(float(h[gz, gx]) - float(ce[i, k]))
    min_cover = min(cover) if cover else 0.0

    os.makedirs(OUT_DIR, exist_ok=True)
    fl_t = np.ascontiguousarray(fl.T)      # (nz, nx), row = z
    ce_t = np.ascontiguousarray(ce.T)
    dp_t = np.ascontiguousarray(depth_out.T)
    blobs = [pos.astype(np.float32), normals.astype(np.float32), col, tris.astype(np.int32), fl_t, ce_t, dp_t]
    names = ["pos", "nrm", "col", "idx", "floor", "ceil", "depth"]
    offsets, off = {}, 0
    with open(os.path.join(OUT_DIR, "floor1_mesh.bin"), "wb") as f:
        for name, arr in zip(names, blobs):
            offsets[name] = off
            data = np.ascontiguousarray(arr).tobytes()
            f.write(data)
            off += len(data)
    meta = {
        "version": 1,
        "origin": [float(xs[0]), float(ys[0]), float(zs[0])],
        "res": RES,
        "size": [len(xs), len(ys), len(zs)],
        "map": {"x0": float(xs[0]), "z0": float(zs[0]), "res": RES, "nx": len(xs), "nz": len(zs)},
        "counts": {"verts": int(len(pos)), "tris": int(len(tris))},
        "offsets": offsets,
        "mouth": layout["mouth"],
        "clip_z": layout["clip_z"],
        "rooms": layout["rooms"],
        "anchors": layout["anchors"],
        "pool": {"c": pool["c"], "r": pool["r"], "y": 0.0},
        "min_cover": min_cover,
    }
    # the pool surface: the hall floor minus a little
    hall = next(r for r in layout["rooms"] if r["id"] == "sanh_lon")
    meta["pool"]["y"] = float(hall["floor"]) - 0.12
    json.dump(meta, open(os.path.join(OUT_DIR, "floor1_meta.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    reach = {r["id"]: bool(np.isfinite(depth[int(round((r["c"][0] - xs[0]) / RES)), int(round((r["c"][1] - zs[0]) / RES))])) for r in layout["rooms"]}
    print("SECRET CAVE: %d verts, %d tris, min rock cover %.1f m, rooms reachable %s" % (len(pos), len(tris), min_cover, reach))
    if min_cover < 5.0 or not all(reach.values()):
        print("SECRET CAVE CHECK FAILED")
        sys.exit(1)


if __name__ == "__main__":
    main()
```

  Ghi chú cho người thực hiện: nếu bước BFS báo phòng không tới được, thường là chênh sàn giữa hai ô > 0.45 m ở một đoạn dốc (hành lang dốc 2 m trên 23 m là 0.043 m/ô nên không vướng). Đừng nới 0.45 quá 0.6 (người chơi không leo được bậc cao hơn). Nếu `min_cover < 5`, hạ `h` của phòng gây ra (in ra tọa độ cột có cover nhỏ nhất để tìm) thay vì đổi vị trí.

- [ ] **Step 3: Chạy công cụ** — `python tools/gen_secret_cave.py`. Expected: dòng `SECRET CAVE: N verts, M tris, min rock cover X m, rooms reachable {...}` với mọi phòng `True`, `X ≥ 5`, và hai file trong `assets/cave2/`. Thời gian chạy nên dưới 60 giây; nếu chậm hơn nhiều, báo cáo.

- [ ] **Step 4: Test Godot (đỏ trước khi có file thì FAIL, sau khi nướng thì đạt)** — `tests/cave2/test_secret_cave_bake.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const META := "res://assets/cave2/floor1_meta.json"
const BIN := "res://assets/cave2/floor1_mesh.bin"


func _meta() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(META))


func _map(name: String, m: Dictionary) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(BIN)
	var n: int = int(m.map.nx) * int(m.map.nz)
	var off := int(m.offsets[name])
	return bytes.slice(off, off + n * 4).to_float32_array()


func _at(arr: PackedFloat32Array, m: Dictionary, x: float, z: float) -> float:
	var i := int(round((x - float(m.map.x0)) / float(m.map.res)))
	var k := int(round((z - float(m.map.z0)) / float(m.map.res)))
	return arr[k * int(m.map.nx) + i]


func test_files_and_counts() -> void:
	check(FileAccess.file_exists(META) and FileAccess.file_exists(BIN), "baked files exist (run python tools/gen_secret_cave.py)")
	var m := _meta()
	check(int(m.counts.verts) > 2000 and int(m.counts.tris) > 4000, "a real mesh")
	check(float(m.min_cover) >= 5.0, "at least 5 m of rock over the roof (%s)" % m.min_cover)


func test_rooms_have_floor_and_depth() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	var dp := _map("depth", m)
	for r in m.rooms:
		var f := _at(fl, m, float(r.c[0]), float(r.c[1]))
		check(not is_nan(f) and absf(f - float(r.floor)) < 0.3, "%s floor %.2f ~ %.2f" % [r.id, f, float(r.floor)])
		check(not is_nan(_at(dp, m, float(r.c[0]), float(r.c[1]))), "%s reachable from the mouth" % r.id)


func test_anchors_are_inside() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	for c in m.anchors.chests:
		var f := _at(fl, m, float(c.p[0]), float(c.p[2]))
		check(not is_nan(f) and absf(f - float(c.p[1])) < 0.5, "chest %s on the floor" % c.id)
	for t in m.anchors.traps:
		check(not is_nan(_at(fl, m, float(t.trigger[0]), float(t.trigger[2]))), "trap %s inside" % t.id)


func test_stays_clear_of_hang_doi() -> void:
	var m := _meta()
	var fl := _map("floor", m)
	var nx := int(m.map.nx)
	var deepest := 0.0
	for k in int(m.map.nz):
		var z := float(m.map.z0) + k * float(m.map.res)
		for i in nx:
			if not is_nan(fl[k * nx + i]):
				deepest = minf(deepest, z)
	check(deepest >= -285.0, "cave reaches z %.1f (limit -285)" % deepest)
```

- [ ] **Step 5: Chạy** — `--only=secret_cave_bake` → `TESTS PASSED: 4 run`. Parse check sạch.

---

### Task K2: SecretCave trong game — nạp, va chạm, truy vấn, cửa hang, bóng tối

**Files:**
- Create: `game/cave2/SecretCave.gd`, `game/cave2/TerrainHole.gd`, `tools/CaptureSecretCave.gd`
- Modify: `SceneRebuilder.gd` (thêm `var secret_cave = null`; trong `_cave_setup()` tạo nó; `_cave_ground`, `_cave_camera`, `_cave_update` hỏi thêm secret_cave), `game/AudioManager.gd` (2 chỗ `game.cave.inside(`), `game/mountain/Cave.gd` (thêm `var extra_darkness := 0.0` và trong `update_environment` dùng `maxf(darkness_at(cam_pos), extra_darkness)` thay cho `darkness_at(cam_pos)`)
- Test: `tests/cave2/test_secret_cave_queries.gd`

**Interfaces:**
- Consumes: `floor1_meta.json`, `floor1_mesh.bin` (K1); `RealismMountains` (`game.mountains`: `heights`, `n`, `x0`, `z0`, `material`, `CHUNK`, node "Mountain ground", "Mountain collision"); công thức trong `game/mountain/Cave.gd`: `_cut_terrain` (~dòng 1068–1150), `_cell_blocks` (~1152), `hole_factor` (~522), `_rock_material` (~454), hằng `DARK_LAYER = 1 << 19`, `CAVE_LAYER = 1 << 10`.
- Produces (SecretCave, `extends Node3D`):
  - `ok: bool`, `meta: Dictionary`, `mouth: Vector3`
  - `load_data() -> bool` (thuần, không cần scene: đọc meta và 3 bản đồ; dùng được trong test headless)
  - `setup(g) -> void` (dựng mesh, va chạm, cắt lỗ, đèn)
  - `floor_at(x, z) -> float` (NaN ngoài hang), `ceil_at(x, z) -> float`, `depth_at(x, z) -> float` (NaN ngoài)
  - `inside(p: Vector3, margin := 0.0) -> bool` (cột có sàn và `floor - 0.6 - margin ≤ p.y ≤ ceil + margin`, và `p.z ≤ clip_z + 0.3`)
  - `ground_at(x, z, ref_y) -> float` (sàn nếu `inside(Vector3(x, ref_y, z), 1.5)`, không thì `-INF`)
  - `darkness_at(p) -> float` (0 ngoài; trong hang `smoothstep(2.0, 12.0, depth)`)
  - `anchor(name) -> Variant` (đọc `meta.anchors`)

- [ ] **Step 1: Test truy vấn (đỏ)** — `tests/cave2/test_secret_cave_queries.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const SecretCave = preload("res://game/cave2/SecretCave.gd")


func _cave():
	var c = SecretCave.new()
	check(c.load_data(), "loads the bake")
	return c


func test_floor_and_inside() -> void:
	var c = _cave()
	var f: float = c.floor_at(43.0, -232.0)
	check(absf(f - 1.0) < 0.3, "camp floor ~1.0 (%s)" % f)
	check(c.inside(Vector3(43.0, f + 1.0, -232.0)), "standing in the camp is inside")
	check(not c.inside(Vector3(43.0, 30.0, -232.0)), "the hillside above is not")
	check(not c.inside(Vector3(0.0, 1.0, 0.0)), "the village is not")
	check(is_nan(c.floor_at(10.0, -230.0)), "outside the map -> NaN")
	c.free()


func test_ground_at() -> void:
	var c = _cave()
	check(absf(c.ground_at(43.0, -232.0, 1.5) - c.floor_at(43.0, -232.0)) < 0.01, "floor under the player")
	check(c.ground_at(43.0, -232.0, 31.0) == -INF, "on the mountain above: not the cave")
	c.free()


func test_darkness() -> void:
	var c = _cave()
	check(c.darkness_at(Vector3(43.0, 1.0, -215.0)) < 0.3, "light at the mouth")
	check(c.darkness_at(Vector3(44.5, 4.0, -261.0)) > 0.9, "dark in the big hall")
	check(c.darkness_at(Vector3(0.0, 1.0, 0.0)) == 0.0, "no darkness outside")
	c.free()
```

- [ ] **Step 2: `game/cave2/SecretCave.gd`** — viết với các phần sau (theo đúng Interfaces):
  1. `load_data()`: đọc `floor1_meta.json`; `FileAccess.get_file_as_bytes(BIN)`; cắt ba bản đồ `floor`, `ceil`, `depth` bằng `offsets` (mỗi bản `nx*nz` float32) thành `PackedFloat32Array`; `mouth = Vector3(meta.mouth[0], meta.mouth[1], meta.mouth[2])`; `ok = true`. Hàm `_map_index(x, z)` làm tròn về ô gần nhất (`res` 0.5), trả -1 ngoài lưới. `floor_at` trả `NAN` nếu -1 hoặc giá trị NaN; lấy mẫu song tuyến giữa 4 ô khi cả 4 đều có sàn (để đi mượt trên dốc), không thì ô gần nhất.
  2. `setup(g)`: `game = g`; `load_data()`; dựng `ArrayMesh` từ `pos`, `nrm`, `col` (`PackedColorArray` từ 4 float mỗi đỉnh), `idx`; vật liệu theo đúng công thức `Cave._rock_material(realism)` (nạp `res://shaders/realism_cave.gdshader`, đặt `albedo_layers`, `pack_layers`, `noise_tex`, `luma_rock = realism.layer_luma[8]`, `luma_dirt = realism.layer_luma[1]`); `MeshInstance3D` "Secret cave rock" với `layers = DARK_LAYER` cho phần sâu. Để đơn giản: một mesh, `layers = 1 | DARK_LAYER`, `cast_shadow = SHADOW_CASTING_SETTING_DOUBLE_SIDED`; va chạm: `StaticBody3D` "Secret cave collision" `collision_layer = 1 | CAVE_LAYER`, một `ConcavePolygonShape3D` với `backface_collision = true`, faces là các tam giác theo `idx` (mảng `PackedVector3Array` 3 đỉnh mỗi tam giác).
  3. Hồ nước: `MeshInstance3D` phẳng hình elip (`meta.pool.c`, `meta.pool.r`, `meta.pool.y`) dùng lại shader nước đen của Cave (`Cave._build_puddle` — chép đoạn shader inline) hoặc `game.realism.water_shader` nếu có; không va chạm.
  4. Cửa hang: `TerrainHole.cut(game.mountains, origin, dir2, half_w, half_h, span, wobble)` với `origin = mouth + Vector3(0, -0.15, -1.0)`, `dir2 = Vector2(0, -1)`, `half_w 2.4`, `half_h 2.9`, `span Vector2(-1.3, 3.5)`, `wobble 0.1`.
  5. Ánh sáng: `SpotLight3D` "Secret cave mouth light" tại `mouth + Vector3(0, 2.5, 1.5)` chiếu vào trong (-z), `spot_range 12`, `spot_angle 55`, `light_energy 1.2` ngày / 0.1 đêm (đọc `game.night`), `light_cull_mask = 0xFFFFF`, không bóng. Đom đóm rêu: các vùng rêu phát sáng đã có trong shader (COLOR.b).
  6. `game.realism.sun.light_cull_mask &= ~DARK_LAYER` (giống Cave, để mặt trời không rọi vào vách sâu).

- [ ] **Step 3: `game/cave2/TerrainHole.gd`** — `extends RefCounted`, một hàm `static func cut(mtn, origin: Vector3, dir2: Vector2, half_w: float, half_h: float, span: Vector2, wobble: float) -> int` chép logic của `Cave._cut_terrain` và `_cell_blocks` (đọc Cave.gd dòng ~1068–1170 và `hole_factor` ~522). Thay mọi tham chiếu thuộc tính của Cave (`mouth`, `fwd`, `profile(...)`, `K_CUT`, `HOLE_*`) bằng tham số của hàm: `cave_origin = origin`, `cave_dir = dir2`, `cave_hole = Vector3(half_w, half_h, 0.55 * half_h)`, `cave_span = span`, `cave_wobble = wobble`. Các chunk bị chạm dùng một **bản sao riêng** của vật liệu núi có `#define CAVE_HOLE` (không dùng chung bản sao của Hang Dơi); dựng lại va chạm của đúng các chunk đó bỏ các ô bị cắt. Trả về số ô đã cắt. Không sửa Cave.gd để làm việc này.

- [ ] **Step 4: Nối vào game** —
  - `SceneRebuilder.gd`: khai báo `var secret_cave = null # game/cave2/SecretCave.gd: Hang Bí Mật behind the waterfall` cạnh `var cave`. Cuối `_cave_setup()`: 

```gdscript
	secret_cave = preload("res://game/cave2/SecretCave.gd").new()
	add_child(secret_cave)
	secret_cave.setup(self)
	if not secret_cave.ok:
		secret_cave.queue_free()
		secret_cave = null
```

  - `_cave_ground(x, z, ref_y)`: nếu kết quả của Hang Dơi là `-INF` và `secret_cave != null`, trả `secret_cave.ground_at(x, z, ref_y)`.
  - `_cave_camera(look, desired)`: điều kiện raycast `CAVE_LAYER` là `cave.inside(look, 0.3) or (secret_cave != null and secret_cave.inside(look, 0.3))`.
  - `_cave_update(delta)`: trước khi gọi `cave.update_environment(...)`, đặt `cave.extra_darkness = secret_cave.darkness_at(camera.global_position) if secret_cave != null else 0.0`; tiếng dơi ngẫu nhiên cũng phát khi ở trong secret_cave.
  - `game/AudioManager.gd`: hai chỗ `game.cave.inside(p, 1.0)` (khoảng dòng 473 và 560) thành `(game.cave != null and game.cave.inside(p, 1.0)) or (game.get("secret_cave") != null and game.secret_cave.inside(p, 1.0))`.
  - `game/mountain/Cave.gd`: thêm `var extra_darkness := 0.0` và trong `update_environment` thay `darkness_at(cam_pos)` bằng `maxf(darkness_at(cam_pos), extra_darkness)`. Không sửa gì khác trong Cave.gd.

- [ ] **Step 5: Công cụ ảnh** — `tools/CaptureSecretCave.gd`: chép khung của `tools/CaptureValley.gd` (nạp Main.tscn, ẩn HUD, ghim giờ 10:00 và `clock.free_minute`), đặt người chơi ở `mouth + (0, 0.3, -3)` rồi chụp: `mouth_out` (camera ngoài thác nhìn vào cửa: pos `(43, 3, -200)`, look `(43, 2, -214)`), `camp` (camera trong trại, đèn pin bật: `game.equipped = "den_pin"`, `cave.flashlight_on = true`), `hall` (sảnh lớn), `corridor` (hành lang dốc có hốc tránh). Ghi vào `artifacts/cave2/<tag>_<shot>.png`.

- [ ] **Step 6: Kiểm tra** — `--only=secret_cave` → `TESTS PASSED`; `--only=cave_jungle`, `--only=treasure`, `--only=audio`, `--only=mountains` vẫn đạt. Parse check sạch. Chạy `tools/CaptureSecretCave.gd` một lần (GPU, `--position -4000,-4000`, khi không agent nào chạy GPU), nhìn 4 ảnh: cửa hang lộ ra sau màn nước (không có mảng địa hình che), trong hang thấy vách đá, sàn phẳng, không có lỗ thủng nhìn ra trời ngoài cửa. Nếu có lỗ thủng trên trần, tăng `min_cover` bằng cách hạ `h` phòng đó và nướng lại (K1).

---

### Task K3: Bốn loại bẫy

**Files:**
- Create: `game/cave2/TrapRules.gd`, `game/cave2/Traps.gd`
- Modify: `game/cave2/SecretCave.gd` (tạo Traps trong `setup`, gọi `traps.update(delta)` từ `_process`)
- Test: `tests/cave2/test_trap_rules.gd`

**Interfaces:**
- Consumes: `meta.anchors.traps` (K1); `game.combat.hurt_player(amount, from, source=null, melee=true)`; `game.combat._float_text(pos, text, color)` (chữ bay); `game.fx.ring(pos, radius, color, life)`, `game.fx.dust(pos, k)`; `game.player`; `game.movement_locked` (khóa di chuyển, đã có: PlayerController chế độ LOCKED); `game.cave.flashlight_lit()`; `game.audio.play_sfx(name, pos)`.
- Produces: `TrapRules` (thuần):
  - `const COOLDOWN := {"darts": 6.0, "boulder": 20.0, "net": 15.0, "bats": 25.0}`
  - `static func triggered(trap: Dictionary, p: Vector3) -> bool` (khoảng cách ngang tới `trigger` < `r` và `|p.y - trigger.y| < 1.8`)
  - `static func ready(last_fire: float, now: float, kind: String) -> bool`
  - `static func boulder_pos(start: Vector3, end: Vector3, t: float, speed := 6.0) -> Vector3` (dọc đoạn thẳng, dừng ở `end`; t là giây)
  - `static func boulder_hits(bpos: Vector3, p: Vector3) -> bool` (khoảng cách < 1.25)
  - `static func net_escaped(presses: int) -> bool` (≥ 8)
  - `static func dart_times() -> Array` ([0.35, 0.55, 0.75] giây sau khi kích hoạt)
  `Traps.gd` (`extends Node3D`): `setup(g, cave, traps_data)`, `update(delta)`.

- [ ] **Step 1: Test (đỏ)** — `tests/cave2/test_trap_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const R = preload("res://game/cave2/TrapRules.gd")


func test_trigger() -> void:
	var t := {"trigger": [10.0, 1.0, -5.0], "r": 1.5}
	check(R.triggered(t, Vector3(10.5, 1.2, -5.5)), "inside the radius")
	check(not R.triggered(t, Vector3(13.0, 1.0, -5.0)), "outside")
	check(not R.triggered(t, Vector3(10.0, 5.0, -5.0)), "on a ledge above")


func test_cooldowns() -> void:
	check(R.ready(-100.0, 0.0, "darts"), "never fired")
	check(not R.ready(10.0, 14.0, "darts") and R.ready(10.0, 16.1, "darts"), "6 s")
	check(not R.ready(0.0, 19.0, "boulder") and R.ready(0.0, 20.1, "boulder"), "20 s")


func test_boulder_path() -> void:
	var a := Vector3(0, 4, 0)
	var b := Vector3(0, 1, 18)
	check(R.boulder_pos(a, b, 0.0) == a, "starts at the top")
	check(R.boulder_pos(a, b, 10.0).distance_to(b) < 0.01, "stops at the end")
	var mid := R.boulder_pos(a, b, 1.5)
	check(absf(mid.distance_to(a) - 9.0) < 0.6, "6 m/s")
	check(R.boulder_hits(mid, mid + Vector3(1.0, 0, 0)) and not R.boulder_hits(mid, mid + Vector3(2.0, 0, 0)), "hit radius")


func test_net_and_darts() -> void:
	check(not R.net_escaped(7) and R.net_escaped(8), "8 presses")
	check(R.dart_times().size() == 3, "three darts")
```

- [ ] **Step 2: `game/cave2/TrapRules.gd`** — hàm thuần đúng như Interfaces; `boulder_pos` = `start.move_toward(end, speed * t)`.

- [ ] **Step 3: `game/cave2/Traps.gd`** — mỗi bẫy trong `meta.anchors.traps` là một bản ghi `{data, last_fire, state}`; `update(delta)` lấy vị trí người chơi, với mỗi bẫy `TrapRules.triggered` và `TrapRules.ready` thì kích hoạt:
  - **darts** (mũi tên tre bịt bông): lưu thời điểm, sau mỗi mốc `dart_times()` bắn một mũi từ `wall` theo `dir` bằng `game.combat.spawn_projectile(from, dir, 14.0, 5.0, false, false, Color(0.85, 0.75, 0.5), {"solid": true})`; mũi trúng thì Combat tự gọi `hurt_player` (đẩy lùi). Khi bắn mũi đầu, hiện chữ "VÈO!" ở `wall`. Âm thanh `stick_swing`.
  - **boulder** (đá lăn): tạo một tảng đá (mesh `game.mountains._boulder_mesh(7, 0.55)` scale 1.1, vật liệu `RealismWaterfall` đá Rock062 qua `preload("res://RealismWaterfall.gd").new(game.realism, game)._scanned_rock()`), di chuyển theo `boulder_pos(start, end, t)`, quay quanh trục ngang theo quãng đường (`rotation.x = -dist / 1.1`), `game.cam_shake = maxf(game.cam_shake, 0.15)` khi đang lăn gần người chơi (< 10 m); nếu `boulder_hits` → `game.combat.hurt_player(8.0, bpos, null, false)`, chữ "BỤP!" và `game.fx.dust`; tới `end` thì tan dần (scale → 0 trong 0.6 s) rồi xóa. Trước khi lăn 0.8 s: bụi rơi ở `start` và tiếng `boulder_rumble` nếu có (thiếu âm thanh thì bỏ qua, không lỗi).
  - **net** (lưới): tạo một lưới (mesh lưới đơn giản: `PlaneMesh` 3×3 m với `StandardMaterial3D` trong suốt vân ô vuông bằng `GradientTexture2D` hoặc `ImageTexture` tự vẽ các sợi dây), rơi từ trần (`ceil_at`) xuống trùm người chơi trong 0.3 s; đặt `game.movement_locked = true`, toast "Bị lưới trùm! Bấm Space liên tục để thoát"; đếm số lần nhấn `move_jump` trong `_unhandled_input` (chỉ khi đang mắc lưới); `net_escaped` → mở khóa, lưới văng lên và tan, chữ "PHÙ!". Nếu người chơi ngất (`game.combat.fainted`) thì mở khóa ngay.
  - **bats** (đàn dơi): nếu đèn pin **tắt** khi bước vào, tạo `GPUParticles3D` 60 con dơi (quad nhỏ màu đen, billboard, bay vòng quanh camera trong bán kính 2 m) trong 6 giây; toast "Dơi bay ra! Bật đèn pin để đuổi chúng"; nếu người chơi bật đèn (`game.cave.flashlight_lit()`), dơi bay đi hết trong 1 giây; âm thanh `bat_flutter`. Không gây sát thương.
  - Chữ tượng thanh: `game.combat._float_text(pos, text, Color(1.0, 0.85, 0.3))`.
  - Không bẫy nào kích hoạt khi `game.stats.dead`.

- [ ] **Step 4: Nối** — trong `SecretCave.setup`, sau khi dựng mesh: `traps = preload("res://game/cave2/Traps.gd").new(); add_child(traps); traps.setup(game, self, meta.anchors.traps)`; `_process(delta)` của SecretCave gọi `traps.update(delta)` chỉ khi `inside(game.player.global_position, 4.0)`.

- [ ] **Step 5: Kiểm tra** — `--only=trap_rules` → `TESTS PASSED: 4 run`; parse check sạch. Thêm vào `tools/CaptureSecretCave.gd` một ảnh `boulder` (đặt người chơi ở trigger `da_lan`, chờ 1.5 s, chụp từ hốc tránh nhìn lên dốc) và `net` (đứng ở trigger `luoi`, chờ 0.6 s). Chạy công cụ một lần và xem ảnh.

---

### Task K4: Trại nghỉ, hồi sinh ở trại, kiểm tra trong game, tài liệu

**Files:**
- Create: `game/cave2/Camp.gd`
- Modify: `game/cave2/SecretCave.gd` (tạo Camp, đăng ký với `game.register_interactable`), `SceneRebuilder.gd` (`respawn_point()`), `VerifyGame.gd` (thêm một khối kiểm tra), `CLAUDE.md`
- Test: `tests/cave2/test_camp.gd`

**Interfaces:**
- Consumes: `game.service.request("cave2_camp", {})` (Camp tự đăng ký action này), `Events.flag`, `game.stats` (`hp`, `max_hp()`, `stamina`, `max_stamina()`), `game.save_now()`, `game.register_interactable(o)` (đối tượng cần `prompt() -> String` và `interact() -> bool`, tự đo khoảng cách tới `game.player`).
- Produces: action `"cave2_camp"` (params `{}`; events `Events.flag("cave2_camp", true)` và `Events.toast("Nghỉ ở trại. Sức khỏe hồi đầy, đã lưu.")`); `Camp.prompt()` = "E · Nghỉ ở trại" khi cách đèn lồng < 2.5 m; `Camp.interact()` → coroutine: `await game.service.request("cave2_camp")`, hồi đầy máu và thể lực (`game.stats.hp = game.stats.max_hp()` như `Home.gd:248`), `game.save_now()`, trả true. `SecretCave.camp_point() -> Vector3`. `respawn_point()` trả `secret_cave.camp_point()` khi người chơi ngất trong hang và cờ `cave2_camp` đã có.

- [ ] **Step 1: Test (đỏ)** — `tests/cave2/test_camp.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Camp = preload("res://game/cave2/Camp.gd")


func test_camp_action_sets_the_flag() -> void:
	var s = LocalService.new().setup(CoreState.new(), null)
	Camp.register(s)
	var r: Dictionary = await s.request("cave2_camp")
	check(r.ok, "ok")
	check(s.state.get_at("profile/flags/cave2_camp") == true, "camp remembered")
```

- [ ] **Step 2: `game/cave2/Camp.gd`** — `extends Node3D`; `static func register(service)` đăng ký `"cave2_camp"`; `setup(g, cave)`: dựng đèn lồng (`OmniLight3D` màu `Color(1.0, 0.72, 0.4)`, `omni_range 7`, `light_energy 1.6`, nhấp nháy nhẹ trong `_process` bằng `sin`), một thân đèn (CylinderMesh + SphereMesh phát sáng) trên một phiến đá, tấm chiếu (BoxMesh mỏng màu cói) và vài hòn đá xếp bếp; đặt tại `meta.anchors.lantern` và `meta.anchors.camp`; `layers` cùng mesh hang để ánh đèn lồng rọi vách (`light_cull_mask = 0xFFFFF`). `prompt()`/`interact()` như Interfaces.

- [ ] **Step 3: Nối** — trong `SecretCave.setup`: `camp = preload("res://game/cave2/Camp.gd").new(); add_child(camp); camp.setup(game, self); game.register_interactable(camp)`; và `Camp.register(game.service)` nếu `game.get("service") != null`. `camp_point()` trả `anchors.camp` + (0, 0.3, 0).
  `SceneRebuilder.respawn_point()`: ở đầu hàm:

```gdscript
	if secret_cave != null and combat != null and secret_cave.inside(combat._faint_pos, 2.0):
		if core != null and core.get_at("profile/flags/cave2_camp", false) == true:
			return secret_cave.camp_point()
```

  (`combat._faint_pos` là nơi ngất, đã có trong Combat.gd.)

- [ ] **Step 4: VerifyGame** — thêm một khối kiểm tra (theo kiểu các khối khác trong VerifyGame.gd): nếu `scene.secret_cave != null`: (a) `secret_cave.ok`; (b) dịch chuyển người chơi vào trại (`player.global_position = camp_point()`, `notify_teleport()`), chờ 1 giây, kiểm tra `player.global_position.y` cách sàn < 0.5 m (không bị kéo lên mặt núi); (c) `await camp.interact()` và cờ `cave2_camp` đúng; (d) đứng trên trigger `da_lan`, chờ 5 giây, kiểm tra tảng đá đã lăn và biến mất, người chơi không chết. In PASS/FAIL như các khối khác.

- [ ] **Step 5: Tài liệu** — thêm vào cuối `CLAUDE.md`:

```markdown
- Hang Bí Mật (plan 4a): `game/cave2/`. Floor 1 is baked offline: edit `assets/data/cave_rooms.json`, run `python tools/gen_secret_cave.py` (writes `assets/cave2/floor1_mesh.bin` + `floor1_meta.json`; fails if a room is unreachable or the roof has < 5 m of rock). `SecretCave.gd` loads it (trimesh collision, `inside`/`ground_at`/`darkness_at`, a terrain hole behind the waterfall through `TerrainHole.gd`), `Traps.gd` (darts, boulder, net, bats; rules in `TrapRules.gd`), `Camp.gd` (rest: heal, save, respawn there after fainting in the cave; flag `cave2_camp` via the service). Chest spots for plan 4b are in `meta.anchors.chests`. Shots: `tools/CaptureSecretCave.gd`.
```

- [ ] **Step 6: Kiểm tra** — `--only=cave2` → `TESTS PASSED`; toàn bộ unit test đạt (suite của làn khác đỏ thì ghi báo cáo, không sửa); parse check sạch; chạy lại `tools/CaptureSecretCave.gd` và kiểm tra ảnh `camp` thấy đèn lồng.
