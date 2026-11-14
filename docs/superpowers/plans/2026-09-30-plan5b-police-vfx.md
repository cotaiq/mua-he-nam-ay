# Kế hoạch 5b: Công an đi xe Minsk, áp giải, hiệu ứng đòn kết

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Công an tới bằng xe Minsk khi đường cho phép (đỗ ở chỗ gần nhất xe vào được rồi đi bộ), còng tay và dẫn kẻ gian lên xe chở đi; đòn kết có rung màn hình, chậm lại, kẻ gian bay vào đống rơm hoặc ao bèo gần đó.

**Architecture:** Thêm vào `game/life/Police.gd` một chặng "xe" trước chặng đi bộ hiện có: `game/combat_fx/Minsk.gd` dựng xe (mesh thủ tục) và lái theo đường dẫn tính từ `game.traffic`/đường làng. Hiệu ứng đòn kết ở `game/combat_fx/Finisher.gd` (rung camera, slow-motion bằng `Engine.time_scale` có giới hạn, quỹ đạo bay vào chỗ đáp mềm tìm bởi `game/combat_fx/SoftLanding.gd`).

**Tech Stack:** Godot 4.7.2 GDScript.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §7 (bước 4 công an, hiệu ứng). Kế hoạch 5 phải xong trước (Police.gd, SubdueRules, Fx.confetti).

## Global Constraints

- Không phải git repo: **không commit**. Parse check (grep `SCRIPT ERROR|Parse Error`) + unit test `--only=` mỗi task.
- Không máu. Học sinh, bạn bè là trẻ con. Công an lịch sự ("Cảm ơn cháu!"), còng tay nhẹ nhàng, không đánh.
- Slow-motion: `Engine.time_scale` không dưới 0.35 và luôn trả về 1.0 (kể cả khi cảnh bị giải phóng giữa chừng: dùng timer `ignore_time_scale`); không đổi time_scale khi game đang tạm dừng hay khi đang mở panel.
- Xe Minsk chỉ chạy trên đường (transit, đường làng, đường world). Nơi không có đường trong 60 m (hang, đỉnh núi, rừng): giữ nguyên hành vi đi bộ hiện có của Police.gd.
- Mọi phương tiện di chuyển đăng ký footprint vào `game.traffic` (`game/world/Traffic.gd`) như tàu và xe buýt.
- GPU: `--position -4000,-4000`, không `--headless`, khóa `mkdir D:/game/.superpowers/gpu.lock`/`rmdir`; thoát 127 chạy lại một lần.
- File chung (`SceneRebuilder.gd`, `game/Combat.gd`, `CLAUDE.md`, `VerifyGame.gd`) chỉ sửa đúng hàm nêu tên, đọc lại ngay trước khi sửa. Script mới không dùng `class_name`.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `game/combat_fx/Minsk.gd` | mesh xe Minsk (thân đỏ sẫm, bình xăng, yên đen, đèn tròn, biển trắng), lái theo polyline, footprint traffic | V1 |
| `game/combat_fx/RoadPath.gd` | tìm điểm đường gần nhất và polyline từ mép bản đồ/đồn công an tới đó | V1 |
| `game/life/Police.gd` | chặng xe: chạy tới, đỗ, đi bộ, còng, dẫn về xe, chở đi | V2 |
| `game/combat_fx/Finisher.gd`, `SoftLanding.gd`, `game/Combat.gd` | rung, chậm, bay vào đống rơm/ao bèo | V3 |

---

### Task V1: Xe Minsk và đường đi

**Files:** Create `game/combat_fx/Minsk.gd`, `game/combat_fx/RoadPath.gd`; Test `tests/test_minsk_path.gd`.

**Interfaces:**
- `RoadPath` (RefCounted): `setup(g)`; `nearest_road(p: Vector3, max_dist := 60.0) -> Dictionary` (`{}` nếu không có; không thì `{"point": Vector3, "dir": Vector3}`), nguồn điểm: `game.transit` (các polyline đường; xem `game/world/Transit.gd`), đường làng (`VillageNav` nếu có hàm lấy làn), đường world (`game.world_town`/bake `meta` roads nếu có hàm công khai; nếu không có hàm công khai thì chỉ transit + làng và ghi rõ trong báo cáo). `route_to(target: Vector3, from_dist := 120.0) -> PackedVector3Array`: lấy polyline đường chứa điểm gần nhất, đi ngược `from_dist` m dọc đường làm điểm xuất phát; trả mảng điểm cách nhau ≤ 4 m, đã đặt y theo `game._ground_height`.
- `Minsk` (Node3D): `build() -> Node3D` (mesh thủ tục ~2.0×0.7×1.1 m, có `Rider` Marker3D và `Pillion` Marker3D); `drive(path: PackedVector3Array, speed := 9.0) -> void`; `signal arrived`; `is_driving() -> bool`; trong `_process` chạy theo path, nghiêng nhẹ khi rẽ, bánh quay; đăng ký/cập nhật/hủy footprint trong `game.traffic` (xem cách `Railway.gd` gọi).
- [ ] Test: `RoadPath` với FakeGame có một transit polyline thẳng: `nearest_road` trả điểm trên đường trong 60 m, `{}` khi xa; `route_to` trả điểm cuối cách đích < 4 m và các bước ≤ 4 m. `Minsk.build()` có 2 marker.
- [ ] Kiểm tra: `--only=minsk`, parse check.

### Task V2: Chặng xe trong Police.gd

**Files:** Modify `game/life/Police.gd` (`dispatch`, `_step`, `_finish`, thêm stage); Test `tests/test_police_minsk.gd`; `tools/CapturePolice.gd` (thêm shot xe đỗ và lúc chở đi).

**Interfaces:**
- `dispatch(enemy)`: nếu không ở hang và `RoadPath.nearest_road(enemy_pos)` có kết quả → stage `"ride_in"`: xe chạy `route_to(road_point)`; tới nơi đỗ bên lề (lệch 2 m khỏi tim đường), công an xuống, stage `"walk_in"` (hành vi đi bộ hiện có, điểm xuất phát là xe). Sau "Cảm ơn cháu!" và còng tay (hai vòng torus bạc nhỏ gắn cổ tay kẻ gian, bone `hand_l`/`hand_r` nếu có, không thì trước bụng), cả hai đi về xe, kẻ gian ngồi `Pillion`, công an `Rider`, xe chạy tiếp theo đường 80 m rồi mờ dần (FADE_TIME), `_finish` như cũ (trả thưởng một lần).
- Không có đường: giữ nguyên đường đi bộ hiện có (không đổi hành vi, test cũ vẫn đạt).
- `GIVE_UP` áp cho cả chặng xe: kẹt quá 25 s thì đặt xe cạnh kẻ gian.
- [ ] Test: FakeGame có đường → stage đầu `ride_in`; không đường → `walk_in`; job kết thúc gọi `_pay` đúng một lần (đếm bằng fake service).
- [ ] Kiểm tra: `--only=police`, parse check; chụp `CapturePolice.gd` (GPU lock) và xem ảnh xe, còng, chở đi.

### Task V3: Đòn kết

**Files:** Create `game/combat_fx/Finisher.gd`, `game/combat_fx/SoftLanding.gd`; Modify `game/Combat.gd` (chỉ chỗ đòn kết đã có `confetti` + `_hitstop` từ kế hoạch 5), `CLAUDE.md`; Test `tests/test_finisher.gd`.

**Interfaces:**
- `Finisher` (Node, `process_mode = PROCESS_MODE_ALWAYS`): `play(pos: Vector3, strength := 1.0)`: rung camera (offset ngẫu nhiên giảm dần 0.35 s, biên 0.12 m × strength, áp lên `game.camera.h_offset/v_offset` rồi trả về 0), slow-motion `Engine.time_scale = 0.4` trong 0.45 s thật rồi trả 1.0; bỏ qua nếu `get_tree().paused`; gọi chồng thì kéo dài, không lồng.
- `SoftLanding` (RefCounted): `find(g, from: Vector3, dir: Vector3) -> Dictionary` tìm trong 12 m theo hướng đòn: đống rơm (các prop có tên chứa "haystack"/"rom" trong `game.village`/ruộng — dò nhóm node `soft_landing` nếu có; M1 thêm group `soft_landing` cho các đống rơm có sẵn nếu tìm thấy), mặt ao/kênh (`game.valley_dressing.is_water` hoặc water map làng). Trả `{"pos", "kind": "rom"|"ao"}` hoặc `{}`.
- Đòn kết với kẻ gian (outcome `arrest`): nếu `SoftLanding.find` có kết quả, kẻ gian bay theo parabol 0.9 s tới đó (đỉnh 3 m) rồi mới choáng; `ao` thì `game.fx.splash`, chữ "TÕM!"; `rom` thì bụi rơm vàng, chữ "PHỊCH!". Không có chỗ mềm thì như cũ.
- [ ] Test: time_scale về 1.0 sau `play` (mô phỏng bằng cách gọi hàm kết thúc; không cần chờ thật); không đổi khi paused; `SoftLanding.find` với fake water trả `ao`.
- [ ] `CLAUDE.md`: một dòng về Minsk (`game/combat_fx/`), Finisher và SoftLanding.
- [ ] Kiểm tra: toàn bộ unit test, parse check; chụp một đòn kết (GPU lock).
