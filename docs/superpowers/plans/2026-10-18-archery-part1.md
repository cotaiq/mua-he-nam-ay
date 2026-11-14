# Bắn cung mới (Phần 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ngắm/bắn cung khi đi, chạy, bay; ngắm chuẩn có đường bay dự đoán; Bãi tập cung với 4 thử thách, huy chương, kỷ lục, Cung sừng.

**Architecture:** Luật thuần (`ArcheryRules`) + handler service (`ArcheryActions`) có unit test; scene: `UpperBodyOverlay` (thân trên từ clip cung đè lên clip di chuyển), `Archery` sửa để không khóa chân, `ArcheryAim` (dải chấm dự đoán), `ArcheryRange` (khu tập, bia, thử thách).

**Tech Stack:** Godot 4.7.2 GDScript, test runner `tests/run_tests.gd` (TestCase `check()`), MCP `godot` (parse_check, run_tests, run_gdscript headless).

**Spec:** `docs/superpowers/specs/2026-10-18-archery-paintball-design.md` (Phần 1 + Chung)

## Global Constraints

- D:\game không commit (CLAUDE.md: "no commit step"); bước commit = chạy parse_check + test liên quan.
- Mọi phần thưởng / kỷ lục / unlock qua `service.request(action, params)`; handler chỉ trả events; đường ghi trong `WRITABLE` (`profile/flags/`, `daily/counters/`).
- Tọa độ trong `assets/places.json`, ngưỡng điểm trong `assets/data/archery.json`, không số cứng trong code luật.
- Xương: luôn qua `PlayerBones.find(skel, role)` (player là Meshy player3).
- Không chạy cửa sổ Godot khi game người chơi đang mở; kiểm tra bằng headless, ảnh chụp 1 lượt cuối.
- Không giới hạn thời gian ngắm, không run tay; tốc độ khi ngắm không đổi.

---

### Task 1: ArcheryRules + archery.json

**Files:**
- Create: `game/core/ArcheryRules.gd`, `assets/data/archery.json`
- Test: `tests/core/test_archery_rules.gd`

**Interfaces:**
- Produces: `ArcheryRules.ring_score(dist: float, radius: float) -> int` (10/8/6/4/2/0 theo 5 vòng đều), `ArcheryRules.medal(challenge: String, score: int) -> String` ("", "dong", "bac", "vang"), `ArcheryRules.max_score(challenge) -> int`, `ArcheryRules.CHALLENGES: Array[String] = ["tinh", "lac", "bong", "gio"]`, `ArcheryRules.wind_push(wind: Vector3, t: float) -> Vector3` (dịch chuyển do gió sau t giây, hệ số `WIND_K = 0.35`).

- [ ] **Step 1: test** — vòng: dist 0 → 10, 0.19r → 10, 0.21r → 8, 0.99r → 2, 1.01r → 0; medal tinh: 59 → "", 60 → "dong", 75 → "bac", 90 → "vang"; max_score tinh = 100, bong = 8 + 45; wind_push(Vector3(2,0,0), 1.0) = (0.7, 0, 0).
- [ ] **Step 2:** chạy `run_tests` filter `test_archery_rules` → FAIL (thiếu file).
- [ ] **Step 3: code**

```gdscript
extends RefCounted
# game/core/ArcheryRules.gd — pure rules of the archery range: ring scores,
# medals (thresholds in assets/data/archery.json), wind drift.
const DataStore = preload("res://game/core/DataStore.gd")
const CHALLENGES := ["tinh", "lac", "bong", "gio"]
const RINGS := [10, 8, 6, 4, 2]
const WIND_K := 0.35

static func table() -> Dictionary:
	return DataStore.table("archery")

static func ring_score(dist: float, radius: float) -> int:
	if radius <= 0.0 or dist > radius:
		return 0
	return RINGS[mini(int(dist / radius * 5.0), 4)]

static func max_score(challenge: String) -> int:
	return int(table().get("challenges", {}).get(challenge, {}).get("max", 0))

static func medal(challenge: String, score: int) -> String:
	var th: Array = table().get("challenges", {}).get(challenge, {}).get("medals", [])
	if th.size() < 3:
		return ""
	if score >= int(th[2]): return "vang"
	if score >= int(th[1]): return "bac"
	if score >= int(th[0]): return "dong"
	return ""

static func wind_push(wind: Vector3, t: float) -> Vector3:
	return wind * WIND_K * t
```

`assets/data/archery.json`:
```json
{"version": 1,
 "challenges": {
  "tinh": {"name": "Bia tĩnh", "shots": 10, "max": 100, "medals": [60, 75, 90]},
  "lac":  {"name": "Bia lắc", "shots": 10, "max": 100, "medals": [40, 60, 80]},
  "bong": {"name": "Bóng bay", "balloons": 8, "time": 45, "max": 53, "medals": [6, 8, 20]},
  "gio":  {"name": "Bia gió", "shots": 10, "max": 100, "medals": [40, 60, 80]}
 },
 "rewards": {"dong": 10, "bac": 20, "vang": 40},
 "xp": {"dong": 10, "bac": 20, "vang": 40}
}
```
(Kiểm tra `DataStore.table(name)` có đúng chữ ký; nếu DataStore đọc theo danh sách tên cố định thì thêm "archery" vào danh sách đó.)
- [ ] **Step 4:** test PASS; `parse_check` OK.

### Task 2: ArcheryActions (archery_result) + Cung sừng

**Files:**
- Create: `game/core/actions/ArcheryActions.gd`
- Modify: `SceneRebuilder.gd:498-503` (register), `game/life/shops/Items.gd:24` (thêm `cung_sung`)
- Test: `tests/core/test_archery_actions.gd`

**Interfaces:**
- Consumes: `ArcheryRules.medal/max_score/CHALLENGES`.
- Produces: action `archery_result {challenge: String, score: int}` → events; state `profile/flags/archery/<challenge> = {best: int, medal: String}`; unlock `cung_sung` + grant item `cung_sung` khi cả 4 có "vang" (một lần). `ArcheryActions.best(svc, challenge) -> Dictionary`.

- [ ] **Step 1: test** — điểm bị kẹp vào [0, max]; lần đầu "bac" trả grant xu 20 + 20 xp (đồng chưa trả thì trả cả đồng: tổng 10+20); lần sau cùng "bac" không trả xu; kỷ lục chỉ tăng; đủ 4 vàng → `unlock cung_sung` + grant item một lần; challenge lạ → `bad_challenge`.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: code**

```gdscript
extends RefCounted
# game/core/actions/ArcheryActions.gd: archery_result — the range reports a
# finished challenge; the score is clamped to what that challenge can give,
# the record kept, medal rewards paid the first time each medal is reached,
# and four golds unlock the horn bow (cung_sung).
const Events = preload("res://game/core/Events.gd")
const ArcheryRules = preload("res://game/core/ArcheryRules.gd")
const ORDER := ["dong", "bac", "vang"]

static func register(service) -> void:
	service.register("archery_result", Callable(load("res://game/core/actions/ArcheryActions.gd"), "_archery_result"))

static func best(svc, challenge: String) -> Dictionary:
	var r = svc.state.get_at("profile/flags/archery/" + challenge, {})
	return r if r is Dictionary else {}

static func _archery_result(svc, params: Dictionary) -> Dictionary:
	var c := str(params.get("challenge", ""))
	if not (c in ArcheryRules.CHALLENGES):
		return {"ok": false, "error": "bad_challenge"}
	var score := clampi(int(params.get("score", 0)), 0, ArcheryRules.max_score(c))
	var old := best(svc, c)
	var old_medal := str(old.get("medal", ""))
	var medal := ArcheryRules.medal(c, score)
	var events: Array = []
	var t: Dictionary = ArcheryRules.table()
	var from := ORDER.find(old_medal) + 1
	var to := ORDER.find(medal)
	for i in range(from, to + 1):
		var m: String = ORDER[i]
		events.append(Events.grant("xu", "xu", int(t.rewards[m]), "archery"))
		events.append(Events.grant("xp", "xp", int(t.xp[m]), "Bắn cung"))
	var new_medal := medal if to > ORDER.find(old_medal) else old_medal
	var new_best := maxi(score, int(old.get("best", 0)))
	events.append(Events.put("profile/flags/archery/" + c, {"best": new_best, "medal": new_medal}))
	if new_medal == "vang" and old_medal != "vang":
		var golds := 1
		for o in ArcheryRules.CHALLENGES:
			if o != c and str(best(svc, o).get("medal", "")) == "vang":
				golds += 1
		var unlocks = svc.state.get_at("profile/unlocks", [])
		if golds == ArcheryRules.CHALLENGES.size() and not ("cung_sung" in unlocks):
			events.append(Events.unlock("cung_sung"))
			events.append(Events.grant("item", "cung_sung", 1, "Cung sừng"))
			events.append(Events.toast("Vàng cả bốn bài! Thầy tặng con Cung sừng."))
	events.append(Events.toast("%s: %d điểm%s" % [t.challenges[c].name, score, (" · " + {"dong": "Đồng", "bac": "Bạc", "vang": "Vàng"}[medal]) if medal != "" else ""]))
	return {"ok": true, "events": events, "medal": medal, "best": new_best, "new_record": score > int(old.get("best", 0))}
```
Items: `"cung_sung": {"name": "Cung sừng", "stack": 1, "price": 0, "kind": "tool", "keep": true, "desc": "Kéo nhanh, bắn xa. Giữ chuột phải để giương, chuột trái để bắn."}`. Archery: `game.equipped in ["cung", "cung_sung"]`; `ArrowRules.DRAW_TIME` → `draw_time()` = 0.6 với cung_sung, speed ×1.2 (hàm `Archery._bow_stats()`).
Register: thêm dòng `preload("res://game/core/actions/ArcheryActions.gd").register(service) # archery_result` sau dòng 503.
- [ ] **Step 4:** test PASS, parse_check OK; chạy cả `test_bow`/`test_archery` hiện có (filter "arch", "bow") vẫn PASS.

### Task 3: Ngắm khi đi / chạy / bay (UpperBodyOverlay)

**Files:**
- Create: `game/UpperBodyOverlay.gd`
- Modify: `game/life/activities/Archery.gd` (`_can_bow`, `begin_draw/shoot/_update_input` không gọi `play_clip` cho clip Bow_*; theo dõi `clip_name`, `clip_time`; `_ensure_rig` tạo overlay trước BowAim), `SceneRebuilder.gd:412` (`_archery_hold_still` chỉ quay người khi không di chuyển), `game/PlayerController.gd:137` (không xóa `dir`), `game/life/activities/BowAimModifier.gd` (thêm xoay yaw cột sống)
- Test: `tests/test_upper_body_overlay.gd`

**Interfaces:**
- Produces: `UpperBodyOverlay` (SkeletonModifier3D) với `source: Object` có `overlay_clip() -> String`, `overlay_time() -> float`, `overlay_weight() -> float`; `anim: AnimationPlayer`; `UPPER_ROLES := ["spine_01","spine_02","spine_03","neck_01","Head","clavicle_l","upperarm_l","lowerarm_l","hand_l","clavicle_r","upperarm_r","lowerarm_r","hand_r"]` (qua `PlayerBones.find`, bỏ qua -1). Archery thêm `overlay_clip()/overlay_time()/overlay_weight()`, `aim_twist() -> float` (rad, hướng ngắm − hướng thân, kẹp ±100°).

- [ ] **Step 1: test** — dựng skeleton nhỏ (Hips→Spine→Arm, Hips→UpLeg) + Animation "A" xoay Arm 90° tại t=0 và Animation "B" xoay UpLeg 45°: AnimationPlayer chơi "B", overlay chép "A" với weight 1 → UpLeg giữ 45° (thân dưới từ B), Arm = 90° (từ A); weight 0 → Arm không đổi.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: code** `UpperBodyOverlay._process_modification_with_delta`: với mỗi role → bone b; tìm track rotation `"%s:%s" % [skel_path, bone_name]` trong `anim.get_animation(clip)` (cache theo clip: bone → track index, tìm qua `track_get_path` kết thúc bằng `:<bone>`); `q := anim_res.rotation_track_interpolate(track, t)`; `skel.set_bone_pose_rotation(b, skel.get_bone_pose_rotation(b).slerp(q, w))`. Spine gốc (`spine_01`) chỉ xoay, không dịch.
  Archery: `overlay_clip()` = "Bow_Draw" khi DRAW và held < draw_time, "Bow_Hold" khi DRAW đầy lực (`clip_time = fmod(held - draw_time, len)`), "Bow_Release" khi RELEASE; `overlay_weight()` = `aim_blend`. Không gọi `player_skills.play_clip("Bow_*")` nữa và `_clear_bow_clip` thành no-op cho Bow_*.
  Hướng thân: `SceneRebuilder._archery_hold_still()` → `if not moving: heading_angle = aim_heading(); return false` (không bao giờ chặn chân); PlayerController bỏ dòng `dir = Vector3.ZERO` của archery, khi `archery.aiming()` và đang di chuyển: nếu `absf(angle_difference(move_yaw, aim_yaw)) > deg_to_rad(110)` thì `g.heading_angle = archery.aim_heading()` và gán `g.walk_backward = true` (SceneRebuilder `_player_anim` chơi "Walk" với speed −1 qua `realism.animate(rig, "Walk", -1.0)`), ngược lại heading theo hướng đi như thường.
  BowAimModifier: sau pitch, xoay thêm `archery.aim_twist() * w` quanh trục UP (không gian skeleton) chia đều cho SPINE + spine_01.
  `_can_bow`: bỏ `game.flying` khỏi điều kiện. Phát tên khi bay dùng cùng `_launch_point()` (đã theo vị trí thật).
- [ ] **Step 4:** test PASS; thăm dò headless (`run_gdscript load_scene`): cầm cung, giữ ngắm, ép input đi tới (Input.action_press move_forward) 2 s → người di chuyển > 3 m, `archery.aiming()` vẫn true; `draw_and_shoot` khi đang chạy và khi `scene.flying = true` → mũi tên bay (flying.size() > 0). parse_check OK.

### Task 4: Cảm giác ngắm (bù trọng lực, dải chấm, tâm co, báo trúng, chậm hồng tâm)

**Files:**
- Create: `game/life/activities/ArcheryAim.gd` (dải chấm)
- Modify: `game/life/activities/Archery.gd` (`shoot`, hit hooks), `game/CombatHUD.gd:308` (tâm ngắm co, dấu trúng)
- Test: `tests/test_archery_aim.gd`

**Interfaces:**
- Produces: `ArcheryAim.predict(from: Vector3, vel: Vector3, space, exclude: Array, steps := 24, dt := 0.05) -> PackedVector3Array` (điểm tới chỗ chạm đầu tiên, điểm cuối = chỗ chạm), `ArcheryAim.update(points, full: bool)`; `Archery.target_hit` signal `(score_info: Dictionary)` dùng bởi Task 6; `Archery.hit_marker_t`, `Archery.hit_marker_gold: bool` cho HUD.

- [ ] **Step 1: test** — `predict` trên mặt phẳng y=0 (StaticBody), bắn ngang 30 m/s từ y=1.5: điểm cuối y≈0, x ≈ 30·sqrt(2·1.5/9.8) ±0.5 m; `ArrowRules.aim_for` + mô phỏng `step` từ (0,1.4,0) tới (0,1.2,30) với speed 42 → điểm gần nhất tới target < 0.15 m.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: code** — `shoot()`: `dir = ArrowRules.aim_for(from, target, speed)` thay cho đường thẳng (ngoài tầm thì aim_for đã trả 45°). Mỗi frame khi DRAW và draw > 0.3: tính `vel = ArrowRules.aim_for(from, crosshair, speed) * speed`, `ArcheryAim.predict(...)`, hiện 24 chấm khi `game.archery_range != null and game.archery_range.inside(player_pos)` else 8 chấm (MultiMeshInstance3D, sphere 0.03 m unshaded, alpha giảm dần, vòng tròn ở điểm cuối). Ẩn khi IDLE.
  HUD: bán kính vòng tâm `lerp(28, 8, draw)` px, chấm giữa vàng khi draw ≥ 0.95; dấu "X" 0.4 s khi `archery.hit_marker_t > 0` (đỏ nếu `hit_marker_gold`).
  Âm thanh: "phập" (`arrow_hit` sfx nếu có, không có thì dùng `bow_release` pitch 0.6) khi mũi tên cắm.
  Chậm hồng tâm: khi Task 6 báo trúng 10 điểm ở khoảng cách ≥ 20 m và `not get_tree().paused`: `Engine.time_scale = 0.35`, timer real-time 0.3 s (`get_tree().create_timer(0.3, true, false, true)`) trả về 1.0; camera theo mũi tên (Archery `follow_arrow` 0.6 s: `camera_blend` nhìn vào mũi tên).
- [ ] **Step 4:** test PASS; parse_check OK.

### Task 5: Tư thế cầm cung

**Files:**
- Modify: `game/life/activities/Archery.gd:769-827` (`on_pose`), `BowAimModifier.gd` nếu cần
- Kiểm tra: headless `run_gdscript` đo, rồi 1 ảnh chụp ở Task 7

- [ ] **Step 1:** đo headless khi Bow_Hold đầy lực: khoảng cách lòng bàn tay trái (`PlayerBones.palm(skel,"l")` trong không gian tay) tới tâm tay cầm cung (`bow_root.origin`) — mục tiêu < 0.03 m; khoảng cách điểm nock tới ngón phải < 0.03 m; góc khuỷu phải (upperarm_r / lowerarm_r) và độ cao khuỷu so với vai (mục tiêu |Δy| < 0.08 m).
- [ ] **Step 2:** sửa: đặt `grip` = palm trái (thay vì trung điểm middle_01/03), nếu khuỷu phải thấp thì xoay `upperarm_r` lên trong `BowAimModifier` (sau overlay) tới ngang vai.
- [ ] **Step 3:** đo lại đạt mục tiêu. Nếu clip vẫn xấu ở ảnh Task 7 → hỏi người chơi về Meshy (10–20 credit), không tự tiêu.

### Task 6: Bãi tập cung (ArcheryRange)

**Files:**
- Create: `game/life/activities/ArcheryRange.gd`, `game/life/activities/ArcheryTarget.gd`
- Modify: `assets/places.json` (`bai_tap_cung`, `bai_tap_cung_vach`, hướng bắn), `SceneRebuilder.gd` (tạo `archery_range` cạnh `archery`), `game/life/activities/Archery.gd` (`_update_arrows`: hỏi `game.archery_range.on_arrow(prev, pos, vel, node)` trước khi cắm; không trừ `mui_ten` khi `archery_range.free_ammo(from)`)
- Test: `tests/test_archery_range.gd`

**Interfaces:**
- Consumes: `ArcheryRules`, action `archery_result`, `Archery.target_hit`.
- Produces: `game.archery_range` với `inside(p: Vector3) -> bool`, `free_ammo(p) -> bool`, `on_arrow(a: Vector3, b: Vector3, vel: Vector3, arrow: Node3D) -> bool` (true = trúng bia/bóng, mũi tên cắm vào bia), `start(challenge: String) -> bool`, `running() -> String`, `score: int`, `wind: Vector3`; interactable (priority 10) ở bảng: prompt "E · Bãi tập cung", E mở chọn thử thách (dùng `UiKit` list như PuzzleHost/Shops).

- [ ] **Step 1: chọn đất** — headless: quét lưới 1 m quanh (32, −115) bán kính 20 m: độ dốc (`_ground_height`), `transit.on_road`, `valley_dressing.is_water`, va chạm (shape cast hộp 0.5 m), khoảng cách tới đường đua (`races.courses[*].gates`) và đường mòn núi x≈20 > 4 m. Chọn hình chữ nhật 10 × 36 m đủ sạch; ghi vào places.json (`bai_tap_cung` = tâm vạch đứng, `bai_tap_cung_dir` = yaw bắn).
- [ ] **Step 2: test** — `ArcheryTarget.score_point(local_hit: Vector3, radius)` dùng `ArcheryRules.ring_score`; `ArcheryRange` không cần scene: `_finish()` gửi đúng `archery_result {challenge, score}` (service giả ghi lại request); bóng bay: điểm = số bóng + giây thừa; bia gió: `wind` đổi sau mỗi phát trong ±3 m/s.
- [ ] **Step 3: code**
  - Dựng: vạch đứng (sàn tre 6 × 2 m, mái tre lá cọ 4 cột), 3 bia rơm (CylinderMesh r 0.6, dày 0.25, mặt trước shader/ texture 5 vòng vàng-đỏ-xanh-đen-trắng, chân gỗ chữ A) ở 10/20/30 m, lưới chắn sau 2.5 m cao, cờ gió (`ClothFlag` đã có) trên cột ở 15 m, bảng kỷ lục gỗ cạnh vạch. Collider hộp cho bia, chân, mái, bảng.
  - Bia lắc: bia 20 m trượt ±2.5 m sin 0.8 rad/s khi chạy "lac". Bóng bay: 8 bóng (sphere r 0.25 màu, dây line) lơ lửng nhấp nhô ở 12–28 m, trúng → nổ (Fx confetti nhỏ + tiếng bụp), hết 45 s hoặc hết bóng thì xong. Gió: `wind` ngang, cờ theo `wind` (ghi đè `game.wind` chỉ cho cờ này), mũi tên trong khu tập cộng `ArcheryRules.wind_push` vào vận tốc mỗi bước (`Archery._update_arrows` hỏi `archery_range.wind_at(pos)`).
  - Đếm phát: mỗi `shoot()` trong khu khi đang thi → `shots_left -= 1`; hết phát và mũi tên cuối đã cắm/rơi → `_finish()` → `await game.service.request("archery_result", {...})`, toast từ service, bảng kỷ lục cập nhật (Label3D trên bảng: 4 dòng best + huy chương).
  - Tập tự do: luôn bật trong khu; mũi tên cắm bia biến mất sau 3 s, không trừ tên. Người chơi đi ra khỏi vùng vạch (6 m) khi đang thi → hủy thử thách, toast.
- [ ] **Step 4:** test PASS; headless: `archery_range.start("tinh")`, 10 × `archery.draw_and_shoot(tâm bia 10 m)` → `score >= 90`, request `archery_result` thành công, `profile/flags/archery/tinh.medal == "vang"`. parse_check OK.

### Task 7: Nhiệm vụ ngày, tài liệu, kiểm tra cuối

**Files:**
- Modify: `assets/data/quests/challenges.json` (quest `th_cung`), `assets/data/givers.json` (giver `bai_tap_cung` = bảng kỷ lục, nếu format cho phép giver không người: dùng như notice board), `CLAUDE.md`, `tests/test_quest_content.gd` (dòng cho th_cung)
- [ ] **Step 1:** quest `th_cung`: daily, requires nm_4, steps `[{"type":"win","target":"archery_any","text":"Hoàn thành một bài thi ở Bãi tập cung"}]`, rewards xu 15 + xp 20; ArcheryRange gửi `quest_tracker.notify({"type": "win", "target": "archery_any"})` khi xong bài.
- [ ] **Step 2:** `run_tests` toàn bộ PASS, parse_check OK.
- [ ] **Step 3:** kiểm tra game người chơi đã tắt (Get-Process Godot) → một lượt chụp ngoài màn hình (`--position -4000,-4000`): khu tập toàn cảnh, tư thế giương cung đứng / chạy / bay, dải chấm, bóng bay. Nếu game đang mở: bỏ ảnh, báo người chơi.
- [ ] **Step 4:** CLAUDE.md thêm mục "Archery v2 (2026-10-18)" (overlay, range, actions, json, quest, cách chụp).
