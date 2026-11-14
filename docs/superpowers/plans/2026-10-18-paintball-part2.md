# Trường súng sơn (Phần 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sân súng sơn: người chơi + Cu Tí, Cái Hoa, Thằng Tèo (đỏ) đấu 4 trẻ làng (xanh) bằng marker paintball, ba luật (loại trực tiếp, cướp cờ, giữ đồi), AI nấp-nhô-bắn, thưởng qua service.

**Architecture:** Luật thuần `PaintballRules` + `PaintballActions` (test). Súng của người chơi `PaintballGun` dùng chung bộ ngắm khi di chuyển của Phần 1 (UpperBodyOverlay + BowAimModifier + steer_body) qua `SceneRebuilder.aim_source()`. Đạn `PaintballShots` (pool bóng sơn, va chạm, vết sơn Decal). Sân `PaintballArena` (dựng sân, trọng tài, điều phối trận, HUD) và bot `PaintballBot` (thân Meshy trẻ con + clip UAL Pistol/Crouch).

**Tech Stack:** Godot 4.7.2 GDScript; tests `tests/run_tests.gd`; MCP godot (headless, game người chơi đang mở → không chạy cửa sổ).

**Spec:** `docs/superpowers/specs/2026-10-18-archery-paintball-design.md` (Phần 2)

## Global Constraints

- Mọi phần thưởng / kỷ lục qua `service.request("paintball_result", …)`; đường ghi `profile/flags/paintball/…`, `daily/counters/paintball`.
- Vị trí trong `assets/places.json` (`san_sung_son`, `san_sung_son_huong`), bố cục và số liệu trong `assets/data/paintball_arena.json` + `assets/data/paintball.json`.
- Trúng 1 phát = loại; trận 3 phút; giữ đồi hồi sinh 5 s, 60 điểm thắng; cướp cờ: cờ giữa sân, mang về trại đối phương.
- Đạn 60 m/s, rơi theo trọng lực, tầm hữu ích ~35 m; 100 viên, R nạp ở trại.
- Clip người chơi: Gun_Aim / Gun_Fire / Gun_Reload / Gun_Hit / Hands_Up (đã có trong player3.glb, 12 credit đã tiêu). Bot: clip UAL (Pistol_*, Crouch_*, Jog, Sprint, Hit_Chest).
- Mặt nạ + áo giáp chỉ trong trận (spec đã duyệt), gỡ khi hết trận.
- Không commit (D:\game không có bước commit). Không chạy cửa sổ Godot khi game người chơi mở.

---

### Task 1: PaintballRules + paintball.json + PaintballActions
**Files:** Create `game/core/PaintballRules.gd`, `assets/data/paintball.json`, `game/core/actions/PaintballActions.gd`; Modify `SceneRebuilder.gd` (register); Test `tests/core/test_paintball_rules.gd`.
**Produces:** `PaintballRules.MODES = ["loai", "co", "doi"]`, `new_match(mode, red: Array[String], blue: Array[String]) -> Dictionary` ({mode, t, alive{id: bool}, team{id: 0|1}, flag{holder, pos_s}, hill{0,1}, over, winner}), `tick(m, dt) -> void` (time), `hit(m, id) -> void` (loại / chờ hồi sinh), `respawn(m, id)`, `hill_tick(m, in_ring: Dictionary, dt)`, `flag_pick(m, id)`, `flag_drop(m)`, `flag_score(m, id)`, `winner(m) -> int` (-1 chưa, 0 đỏ, 1 xanh, 2 hòa), `alive_count(m, team)`. Action `paintball_result {mode, won: bool, hits: int}` → xu/xp khi thắng (≤ 3 lần/ngày, `daily/counters/paintball`), `profile/flags/paintball/<mode> = {wins, best_hits}`.
- [ ] test (loại: hết đội xanh → đỏ thắng; hết giờ → đội đông hơn; cờ: cầm cờ bị loại thì rơi; giữ đồi: một đội trong vòng tích điểm, cả hai thì không; 60 điểm thắng; action: kẹp hits 0..20, thắng trả xu, ngày thứ 4 không trả, kỷ lục) → FAIL → code → PASS.

### Task 2: Ngắm dùng chung (aim_source)
**Files:** Modify `SceneRebuilder.gd` (`aim_source()`, các chỗ gọi archery camera/fov/free-look/_player_anim), `game/PlayerController.gd` (steer_body qua aim_source), `game/UpperBodyOverlay.gd` (`source_fn: Callable`), `game/life/activities/BowAimModifier.gd` (hỏi `archery.game.aim_source()`), `game/CombatHUD.gd` (tâm ngắm của nguồn đang dùng).
**Produces:** giao diện nguồn ngắm (Archery đã có): `aiming()`, `aim_blend`, `aim_dir()`, `aim_pitch()`, `aim_heading()`, `pitch_trim()`, `note_twist(need)`, `on_pose(skel)`, `overlay_clip()/overlay_time()/overlay_weights()`, `steer_body(moving, dir)`, `camera_blend(pos, look)`, `fov_offset()`, `backpedal`, `draw` (0..1, HUD), `hit_marker_t`, `hit_marker_gold`.
- [ ] parse + test cũ (archery) vẫn PASS.

### Task 3: PaintballShots + PaintballMeshes
**Files:** Create `game/life/activities/paintball/PaintballShots.gd`, `PaintballMeshes.gd`; Test `tests/test_paintball_shots.gd`.
**Produces:** `PaintballShots.fire(from: Vector3, vel: Vector3, team: int, shooter: String)`, signal `ball_hit(info: Dictionary)` ({pos, normal, team, shooter, target_id or ""}), `targets: Dictionary` id -> {node: Node3D, radius, height, team} (capsule thử), `splat(pos, normal, team, parent)`, `SPEED = 60.0`, `LIFE = 0.9`. `PaintballMeshes.marker() -> Node3D` (thân, phễu đạn, bình CO2, nòng; có `Muzzle` Marker3D), `mask() -> Node3D`, `vest(colour) -> Node3D`, `bunker(kind, size) -> Node3D` (thùng phuy, lốp, tường ván, ụ hơi), `flag(colour) -> Node3D`.
- [ ] test: bóng bay 60 m/s rơi đúng; trúng capsule đối thủ → ball_hit có target_id; không trúng đồng đội của người bắn; trúng vật cản (StaticBody) → target_id "".

### Task 4: PaintballGun (súng người chơi)
**Files:** Create `game/life/activities/paintball/PaintballGun.gd`; Modify `SceneRebuilder.gd` (tạo `paintball_gun`), `game/life/shops/Items.gd` + `game/life/Tools.gd` (item `sung_son`, keep, không bán), `game/PlayerSkills.gd` (không chém khi cầm súng).
**Produces:** `PaintballGun.active() -> bool` (cầm `sung_son`), `ammo`, `ammo_max = 100`, `reload() -> bool` (chỉ trong trại khi `game.paintball_arena.at_base(p, team)`), `fire_rate = 5/s`, giao diện nguồn ngắm Task 2; súng nằm trong tay (on_pose: báng ở tay phải, nòng theo tay trái), clip Gun_Aim / Gun_Fire khi bắn / Gun_Reload; bắn qua `PaintballShots.fire` từ `Muzzle` tới điểm tâm ngắm (bù rơi bằng `ArrowRules.aim_for`).
- [ ] thăm dò headless: cầm súng, ngắm, bắn khi đứng / chạy → bóng bay, đạn giảm; R ngoài trại không nạp.

### Task 5: PaintballArena (sân, trọng tài, trận, HUD) + PaintballBot
**Files:** Create `game/life/activities/paintball/PaintballArena.gd`, `PaintballBot.gd`, `PaintballPanel.gd`, `assets/data/paintball_arena.json`; Modify `assets/places.json`, `SceneRebuilder.gd`; Test `tests/test_paintball_arena.gd`.
**Produces:** `game.paintball_arena`: `start(mode, difficulty) -> bool`, `running() -> String`, `at_base(p, team) -> bool`, `inside(p)`, `hill_centre()`, `cover_spots(team) -> Array` (sau mỗi vật nấp, phía an toàn với trại đối phương), interactable trọng tài (E → `PaintballPanel`), HUD dòng trên (đội còn / điểm đồi / ai cầm cờ / thời gian / đạn). Bot: `PaintballBot.new(arena, id, team, kind, seed)`, `tick(dt)`, trạng thái MOVE → COVER → PEEK (bắn loạt) → MOVE; mục tiêu theo luật; tầm nhìn bằng raycast; độ chính xác/phản ứng theo `paintball.json` difficulty.
- [ ] chọn đất xong (tâm (90, −110), yaw 45°); test: cover_spots nằm sau vật nấp so với hướng địch; một trận giả lập (bots cả hai đội, người chơi đứng ngoài) kết thúc có người thắng trong ≤ 180 s mỗi luật; kết quả gửi `paintball_result`.

### Task 6: Hoàn thiện
**Files:** `assets/data/quests/challenges.json` (`th_sung_son` daily auto: go_to `san_sung_son`, win `paintball_win`), `assets/data/givers.json` (giver kind place `san_sung_son`), `CLAUDE.md`, test quest content.
- [ ] toàn bộ test PASS, parse sạch; ảnh chụp một lượt khi game người chơi đã tắt (nếu đang mở: báo, không chụp).
