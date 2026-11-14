# Kế hoạch 3: Nhiệm vụ, nơi giao nhiệm vụ, Sổ tay, trưởng thôn, nhập môn, thu hồi xe đạp

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nhiệm vụ đến từ những nơi có thật trong làng (bảng tin, trưởng thôn, đồn công an, trạm thú y, trạm kiểm lâm, bưu điện, nhà văn hóa, Mẹ). Người chơi mới được dẫn dắt từng bước. Trưởng thôn trả lời mọi câu hỏi bằng gợi ý. Sổ tay (J) thay danh sách "MỘT NGÀY Ở LÀNG". Xe đạp không bao giờ mất.

**Architecture:** Nhiệm vụ là dữ liệu (`assets/data/quests/*.json`). Luật thuần `game/core/QuestRules.gd` quyết định nhận, tiến, xong; handler `game/core/actions/QuestActions.gd` (`quest_accept`, `quest_event`, `quest_abandon`, `bike_recall`) trả events (state ở `quests/<id>`). Cảnh báo sự kiện qua `game/quest/QuestTracker.gd` (nói chuyện, đi tới, đồ trong túi, vô hiệu hóa kẻ gian…). Nơi giao nhiệm vụ: `assets/data/givers.json` + `game/quest/Givers.gd` (biển, người đứng, bảng tin). Trưởng thôn: `game/quest/Elder.gd` + `HintProvider` bất đồng bộ (`ScriptedHints` đọc `hints.json`). UI: `game/quest/JournalPanel.gd` (J) và dòng theo dõi + la bàn trên HUD.

**Tech Stack:** Godot 4.7.2 GDScript.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §5 (nhiệm vụ), §2, §3. Bản đồ code: `docs/superpowers/plans/notes/quest-map.md` (đọc trước mọi task).

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check và unit test (`C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|PARSE CHECK"`; `... --script res://tests/run_tests.gd -- --only=<chuỗi>`).
- **Handler thuần** (CONTRACTS.md): đọc state (và đọc `svc.inventory` chỉ để xem), trả events; tiến độ/khóa không bao giờ lấy từ params; thưởng qua `Events.grant`; bộ đếm ngày là khóa phẳng (`daily/counters/board`).
- Đường ghi được: `quests/`, `story/`, `daily/counters/`, `profile/pity/`, `season/claimed/`, `profile/flags/`, `profile/mailbox/`, `profile/reputation`.
- Coroutine: `_physics_process` và handler input không bao giờ là coroutine; từ đó gọi coroutine kiểu "bắn rồi quên" (như `_interact()`); đối tượng đăng ký `register_interactable` có `interact()` **đồng bộ** (bắt đầu coroutine bên trong rồi trả true).
- Học sinh, bạn bè là trẻ con. Không máu me. Chữ cho người chơi tiếng Việt có dấu.
- Script mới trong `game/core/` và `game/quest/` không dùng `class_name`.
- GPU (game, capture, VerifyGame): `--position -4000,-4000`, không `--headless`, lấy khóa `mkdir D:/game/.superpowers/gpu.lock` trước và `rmdir` sau; thoát 127 thì chạy lại một lần.
- Làn này có thể chạy song song với làn khác. Chỉ sửa file liệt kê; file chung (`SceneRebuilder.gd`, `GameHUD.gd`, `VerifyGame.gd`, `CLAUDE.md`) chỉ sửa đúng hàm nêu tên và đọc lại ngay trước khi sửa.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `game/core/QuestRules.gd`, `assets/data/quests/*.json` | định nghĩa, nhận, tiến bước, xong, thưởng | Q1 |
| `game/core/actions/QuestActions.gd` | `quest_accept`, `quest_event`, `quest_abandon` | Q1 |
| `game/quest/QuestTracker.gd` | chuyển sự việc trong cảnh thành `quest_event` | Q2 |
| `assets/data/givers.json`, `game/quest/Givers.gd` | nơi giao nhiệm vụ: biển, người, bảng tin, lời mời | Q3 |
| `game/quest/JournalPanel.gd`, `game/quest/QuestHud.gd`, `GameHUD.gd` | Sổ tay (J), dòng theo dõi + la bàn; bỏ danh sách cũ | Q4 |
| `game/quest/HintProvider.gd`, `game/quest/ScriptedHints.gd`, `assets/data/hints.json`, `game/quest/Elder.gd` | trưởng thôn và gợi ý | Q5 |
| `assets/data/quests/intro.json`, `board.json`, `stations.json`, `game/life/VillageJobs.gd` | nhập môn, việc bảng tin (từ JobRules), nhiệm vụ các trạm; trả thưởng việc làng qua service | Q6 |
| `game/core/actions/QuestActions.gd` (`bike_recall`), `game/life/Bicycle.gd`, `SceneRebuilder.gd` | xe đạp không bao giờ mất | Q7 |

---

### Task Q1: QuestRules, dữ liệu nhiệm vụ, handler

**Files:**
- Create: `game/core/QuestRules.gd`, `game/core/actions/QuestActions.gd`, `assets/data/quests/test_fixture.json` (chỉ dùng cho test, `"test_only": true`)
- Modify: `game/core/DataStore.gd` (`problems()` kiểm mọi bảng `quests/*`)
- Test: `tests/core/test_quest_rules.gd`

**Interfaces:**
- Định nghĩa nhiệm vụ (mỗi file `assets/data/quests/<nhóm>.json` là `{"version": 1, "quests": [ ... ]}`):

```json
{
	"id": "vd_nhat_rac", "title": "Nhặt rác bờ suối", "giver": "kiem_lam",
	"desc": "Chú kiểm lâm nhờ nhặt 5 túi rác dọc bờ suối.",
	"repeat": "once",
	"requires": {"done": ["vd_truoc"], "level": 1},
	"auto": false,
	"marker": "coarse",
	"steps": [
		{"type": "collect", "item": "rac", "n": 5, "text": "Nhặt 5 túi rác ở bờ suối", "at": "bo_suoi"},
		{"type": "talk", "target": "kiem_lam", "text": "Báo lại chú kiểm lâm"}
	],
	"rewards": [{"kind": "xu", "id": "", "n": 30}, {"kind": "xp", "id": "", "n": 60}, {"kind": "stamp", "id": "", "n": 1}]
}
```

  - `type` ∈ `talk` (target = id người/nơi), `go_to` (target = id nơi trong `givers.json` hoặc `places.json`, `radius` m), `collect` (item, n: xong khi túi có ≥ n), `deliver` (item, n, target: xong khi nói chuyện với target và túi có ≥ n; **trừ** đồ), `subdue` (kind = loại đối thủ như `thief`, n), `solve` (target = id câu đố), `win` (target = id hoạt động).
  - `repeat` ∈ `once`, `daily` (làm lại mỗi ngày 6:00; bảng tin), `season`.
  - `requires`: `done` (nhiệm vụ đã xong), `level` (cấp tối thiểu), `flags` ({id: giá trị}), `giver_open` (không bắt buộc).
  - `auto`: true thì tự vào sổ khi đủ điều kiện (nhập môn), không cần tới nơi giao.
  - `marker`: `exact` (la bàn chỉ đúng) hoặc `coarse` (chỉ hướng chung).
- State: `quests/<id>` = `{"s": "active"|"done", "step": int, "n": int, "day": int}`.
- `QuestRules` (thuần):
  - `defs() -> Dictionary` (id → def, gộp mọi bảng `quests/*` trừ bảng có `"test_only": true`, trừ khi `include_test := true`)
  - `can_accept(def, qstates: Dictionary, level: int, flags: Dictionary, day: int) -> String` ("" nếu được, không thì lý do: `"active"`, `"done"`, `"locked"`, `"level"`)
  - `offers(giver: String, qstates, level, flags, day, include_test := false) -> Array[String]` (id theo thứ tự trong file)
  - `advance(def, q: Dictionary, event: Dictionary, have: Callable) -> Dictionary` trả `{"q": q_mới, "changed": bool, "done": bool, "spend": Array[{item, n}]}`; `event` là `{"type", "target", "kind", "item"}`; `have.call(item) -> int` (số trong túi).
  - `reward_events(def) -> Array` (các `Events.grant`, cộng `Events.toast("Xong nhiệm vụ: <title>")`)
- Actions (`QuestActions.register(service)`):
  - `quest_accept` `{id}`: lỗi `"no_quest"`, lý do của `can_accept`, `"board_full"` (giver `bang_tin` và `DailyRules.used(daily, "board") >= PriceRules.cap("board", 3)`); events `put quests/<id>` = `{s: "active", step: 0, n: 0, day}`, (bảng tin) `add daily/counters/board 1`, toast "Nhận nhiệm vụ: <title>".
  - `quest_event` `{type, target?, kind?, item?}`: với mỗi nhiệm vụ active mà `advance` báo `changed`, phát `put quests/<id>` = q mới; `spend` → `Events.spend("item", item, n)`; `done` → `put` với `s: "done"` + `reward_events`. Ok với events rỗng nếu không có gì khớp.
  - `quest_abandon` `{id}`: chỉ nhiệm vụ active và không phải `auto`; `put quests/<id>` = `{}` (xóa).
  - Nhiệm vụ `daily` đã `done` hôm trước coi như chưa làm khi `q.day != day` (can_accept kiểm).

- [ ] **Step 1: `assets/data/quests/test_fixture.json`**

```json
{
	"version": 1,
	"test_only": true,
	"quests": [
		{"id": "t_a", "title": "Thử A", "giver": "truong_thon", "repeat": "once", "requires": {}, "auto": false, "marker": "exact",
			"steps": [{"type": "talk", "target": "me", "text": "Nói với Mẹ"}, {"type": "collect", "item": "xoai", "n": 3, "text": "Hái 3 xoài"}, {"type": "deliver", "item": "xoai", "n": 3, "target": "me", "text": "Đưa Mẹ"}],
			"rewards": [{"kind": "xu", "id": "", "n": 20}, {"kind": "xp", "id": "", "n": 30}]},
		{"id": "t_b", "title": "Thử B", "giver": "truong_thon", "repeat": "once", "requires": {"done": ["t_a"], "level": 2}, "auto": false, "marker": "coarse",
			"steps": [{"type": "subdue", "kind": "thief", "n": 2, "text": "Bắt 2 kẻ móc túi"}],
			"rewards": [{"kind": "xu", "id": "", "n": 50}]},
		{"id": "t_daily", "title": "Thử bảng tin", "giver": "bang_tin", "repeat": "daily", "requires": {}, "auto": false, "marker": "exact",
			"steps": [{"type": "go_to", "target": "cho", "radius": 5, "text": "Ra chợ"}],
			"rewards": [{"kind": "xu", "id": "", "n": 15}]}
	]
}
```

- [ ] **Step 2: Test (đỏ)** — `tests/core/test_quest_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const QuestRules = preload("res://game/core/QuestRules.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/Inventory.gd")


func _svc():
	var inv = Inventory.new()
	inv.coins = 0
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 10
	QuestActions.register(s)
	s.set_meta("include_test", true)
	return s


func _defs() -> Dictionary:
	return QuestRules.defs(true)


func test_defs_and_offers() -> void:
	var d := _defs()
	check(d.has("t_a") and d.has("t_b"), "fixture loaded")
	check(not QuestRules.defs().has("t_a"), "test quests hidden by default")
	var offers := QuestRules.offers("truong_thon", {}, 1, {}, 10, true)
	check(offers == ["t_a"], "only t_a open at level 1 (%s)" % str(offers))
	check(QuestRules.can_accept(d.t_b, {"t_a": {"s": "done"}}, 1, {}, 10) == "level", "level gate")
	check(QuestRules.can_accept(d.t_b, {}, 5, {}, 10) == "locked", "needs t_a")


func test_advance_steps() -> void:
	var d := _defs()
	var q := {"s": "active", "step": 0, "n": 0, "day": 10}
	var have := func(_item: String) -> int: return 0
	var r := QuestRules.advance(d.t_a, q, {"type": "talk", "target": "khac"}, have)
	check(not r.changed, "wrong person")
	r = QuestRules.advance(d.t_a, q, {"type": "talk", "target": "me"}, have)
	check(r.changed and int(r.q.step) == 1, "talked")
	var three := func(_item: String) -> int: return 3
	r = QuestRules.advance(d.t_a, r.q, {"type": "collect", "item": "xoai"}, three)
	check(r.changed and int(r.q.step) == 2, "collected")
	r = QuestRules.advance(d.t_a, r.q, {"type": "talk", "target": "me"}, three)
	check(r.done and r.spend == [{"item": "xoai", "n": 3}], "delivered, spends the mangoes")


func test_subdue_counts() -> void:
	var d := _defs()
	var q := {"s": "active", "step": 0, "n": 0, "day": 10}
	var none := func(_i: String) -> int: return 0
	var r := QuestRules.advance(d.t_b, q, {"type": "subdue", "kind": "thief"}, none)
	check(r.changed and not r.done and int(r.q.n) == 1, "one of two")
	r = QuestRules.advance(d.t_b, r.q, {"type": "subdue", "kind": "dog"}, none)
	check(not r.changed, "a dog is not a thief")
	r = QuestRules.advance(d.t_b, r.q, {"type": "subdue", "kind": "thief"}, none)
	check(r.done, "two")


func test_service_flow() -> void:
	var s = _svc()
	check((await s.request("quest_accept", {"id": "t_a"})).ok, "accepted")
	check((await s.request("quest_accept", {"id": "t_a"})).error == "active", "not twice")
	await s.request("quest_event", {"type": "talk", "target": "me"})
	s.inventory.add("xoai", 3)
	await s.request("quest_event", {"type": "collect", "item": "xoai"})
	var r: Dictionary = await s.request("quest_event", {"type": "talk", "target": "me"})
	check(r.ok and s.inventory.count("xoai") == 0 and s.inventory.coins == 20, "done: mangoes given, 20 xu")
	check(str(s.state.get_at("quests/t_a/s")) == "done", "marked done")


func test_daily_board_cap_and_reset() -> void:
	var s = _svc()
	check((await s.request("quest_accept", {"id": "t_daily"})).ok, "board job taken")
	await s.request("quest_event", {"type": "go_to", "target": "cho"})
	check(str(s.state.get_at("quests/t_daily/s")) == "done", "done today")
	check((await s.request("quest_accept", {"id": "t_daily"})).error == "done", "not again today")
	s.today = func() -> int: return 11
	check((await s.request("quest_accept", {"id": "t_daily"})).ok, "again tomorrow")


func test_no_progress_from_params() -> void:
	var s = _svc()
	await s.request("quest_accept", {"id": "t_b"})
	check(s.state.get_at("quests/t_b") == null, "locked quest not accepted")
	var r: Dictionary = await s.request("quest_event", {"type": "subdue", "kind": "thief", "n": 99})
	check(r.ok and r.events.is_empty(), "no active quest, nothing happens")
```

  (`QuestActions` đọc `svc.get_meta("include_test", false)` để dùng nhiệm vụ thử trong test; trong game không có meta này.)

- [ ] **Step 3: Viết `QuestRules.gd` và `QuestActions.gd`** theo Interfaces. `advance` chỉ xét bước hiện tại (`def.steps[q.step]`): `talk`/`go_to`/`solve`/`win` khớp `target`; `subdue` khớp `kind` và tăng `n`, đủ `step.n` thì sang bước; `collect` khớp `item` và xong khi `have.call(item) >= step.n`; `deliver` xong khi event là `talk` với `target` của bước và `have.call(item) >= n` (trả `spend`). Qua bước thì `n = 0`. Qua bước cuối thì `done = true`. Một event có thể làm xong nhiều nhiệm vụ khác nhau nhưng mỗi nhiệm vụ chỉ tiến một bước mỗi event. **Sau khi sang bước `collect`, kiểm tra ngay** (đồ có sẵn trong túi thì xong luôn bước đó).
- [ ] **Step 4: DataStore** — trong `problems()`: mỗi bảng tên bắt đầu `quests/` phải có `quests` là mảng; mỗi nhiệm vụ có `id` duy nhất toàn cục, `title`, `giver`, `steps` không rỗng với `type` hợp lệ, `rewards` là mảng; `requires.done` chỉ trỏ tới id có thật.
- [ ] **Step 5: Kiểm tra** — `--only=quest_rules` → `TESTS PASSED`; `--only=data_store` đạt; parse check sạch.

---

### Task Q2: QuestTracker — nối sự việc trong cảnh vào nhiệm vụ

**Files:**
- Create: `game/quest/QuestTracker.gd`
- Modify: `SceneRebuilder.gd` (`_setup_combat`: `QuestActions.register(service)`; tạo `quest_tracker` sau `police`; khai báo `var quest_tracker = null`)
- Test: `tests/test_quest_tracker.gd`

**Interfaces:**
- Consumes: `QuestActions` (Q1), `combat.enemy_killed(enemy)` (có `enemy.kind`; với kẻ gian chỉ phát khi đã bị dẫn đi), `inventory.changed`, vị trí `game.player`, `givers.json` / `Places` (Q3 sẽ thêm; Q2 đọc qua hàm `place_pos(id) -> Vector3` tra `DataStore.table("givers")` rồi `Places.point`).
- Produces (`QuestTracker`, `extends Node`):
  - `setup(g) -> Node`
  - `notify(event: Dictionary) -> void`: gửi `quest_event` (bắn rồi quên, không chờ), gom các event trùng trong cùng khung hình.
  - Tự phát: `subdue` khi `combat.enemy_killed` (kind = `enemy.kind`); `collect` khi `inventory.changed` (một event mỗi item của các bước collect đang mở, tối đa 4 lần/giây); `go_to` khi người chơi vào bán kính của mục tiêu bước `go_to` đang mở (kiểm mỗi 0.5 s).
  - Các hệ thống khác gọi `game.quest_tracker.notify({"type": "talk", "target": id})` khi người chơi nói chuyện (Q3, Q5, Mẹ ở `Home.talk_mother`), `{"type": "solve", "target": id}` (kế hoạch 4b), `{"type": "win", "target": id}` (đua xe, bóng đá, sau này).
  - `active_steps() -> Array[Dictionary]` (mỗi phần tử `{id, title, step, text, target, marker, pos}`) để HUD và la bàn đọc.

- [ ] **Step 1: Test (đỏ)** — `tests/test_quest_tracker.gd` với FakeGame có `service` (LocalService + QuestActions + meta include_test), `inventory`, `player` (Node3D), `combat` (có signal `enemy_killed`): nhận `t_b` (đặt thẳng state `quests/t_a/s = done` và `stats.level` 2 trong fake), phát `combat.enemy_killed` hai lần với fake enemy `kind = "thief"` → nhiệm vụ `t_b` xong; `inventory.add("xoai", 3)` khi đang ở bước collect của `t_a` → sang bước deliver; `active_steps()` trả đúng text bước hiện tại.
- [ ] **Step 2: Viết QuestTracker** theo Interfaces.
- [ ] **Step 3: Nối** vào `SceneRebuilder._setup_combat` (đọc lại file trước khi sửa). Trong `Home.talk_mother()` (sau khi trả lời): `if game.get("quest_tracker") != null: game.quest_tracker.notify({"type": "talk", "target": "me"})`.
- [ ] **Step 4: Kiểm tra** — `--only=quest` đạt; parse check sạch.

---

### Task Q3: Nơi giao nhiệm vụ trong làng

**Files:**
- Create: `assets/data/givers.json`, `game/quest/Givers.gd`
- Modify: `SceneRebuilder.gd` (tạo `givers` sau `quest_tracker`, `register_interactable`), `assets/places.json` (thêm `bo_suoi`, `cho`, `bai_rac` nếu cần)
- Test: `tests/test_givers.gd`

**Interfaces:**
- `givers.json` `{version, givers: [{id, name, kind: "board"|"person"|"station", pos: [x, y, z], yaw, sign: "ĐỒN CÔNG AN" | null, npc: {outfit…} | null, greet: "..."}]}`. Chọn vị trí theo bảng trong `notes/quest-map.md` §5:
  - `bang_tin` (bảng tin): cạnh chỗ xuất phát, ~(3.5, 0, 19), quay mặt về đường.
  - `truong_thon`: một nhà "V" gần xuất phát, ví dụ cửa `V10_4` (-7.0, 8.3) (Elder.gd ở Q5 dựng người; Q3 chỉ đặt biển "NHÀ TRƯỞNG THÔN").
  - `cong_an` "ĐỒN CÔNG AN": cửa `V23_12` (-20.2, 12).
  - `thu_y` "TRẠM THÚ Y": cửa `V12_16` (-8.7, -16).
  - `kiem_lam` "TRẠM KIỂM LÂM": gần chân núi phía bắc làng, cửa `V10_35` (-6.6, -35).
  - `buu_dien` "BƯU ĐIỆN": nhà khối phố `H57_*` gần bến xe (-50, 12) (chọn cửa gần nhất từ `VillageNav.houses()`).
  - `nha_van_hoa` "NHÀ VĂN HÓA": `S23` (z 31.3).
  - `me`: Mẹ (đã có, `home.mother`) — mục `me` chỉ khai báo `kind: "person"`, không dựng gì.
  Chụp một ảnh bằng `tools/CaptureViews.gd`/`CaptureValley.gd` quanh mỗi chỗ để chắc không cắm vào tường; chỉnh tọa độ trong JSON nếu cần.
- `Givers.gd` (`extends Node3D`): `setup(g)`; dựng: bảng tin (khung gỗ 1.6×1.1 m, 2 cột, mái nhỏ, 3 tờ giấy trắng có thể ẩn/hiện theo số việc còn nhận được hôm nay), biển trên cửa (dùng `WorldSigns` helper như biển cửa hàng), người đứng ở cửa (`realism.characters.build` như Thief.gd, trang phục theo `npc.outfit`: công an áo xanh ô liu, thú y áo blouse trắng, kiểm lâm áo xanh lá sẫm, bưu điện áo xanh lam); `prompt()` = "E · Xem bảng tin" / "E · Nói chuyện với <name>" (< 2.5 m); `interact()` (đồng bộ): gửi `quest_tracker.notify({"type": "talk", "target": id})`, rồi mở danh sách lời mời bằng một panel nhỏ không tạm dừng game (theo mẫu `Transit._open_panel`) liệt kê `QuestRules.offers(id, ...)` ("Nhận" gửi `quest_accept`); nếu không có gì thì toast câu `greet`.
- [ ] Test: `tests/test_givers.gd` kiểm `givers.json`: id duy nhất, có đủ 8 id (`bang_tin`, `truong_thon`, `cong_an`, `thu_y`, `kiem_lam`, `buu_dien`, `nha_van_hoa`, `me`), `kind` hợp lệ, mọi `giver` trong `quests/*` (trừ test) có trong `givers.json`.
- [ ] Kiểm tra: `--only=givers`, parse check; chụp ảnh mỗi nơi (GPU lock) và xem.

---

### Task Q4: Sổ tay (J), dòng theo dõi và la bàn; bỏ danh sách cũ

**Files:**
- Create: `game/quest/JournalPanel.gd`, `game/quest/QuestHud.gd`
- Modify: `GameHUD.gd` (bỏ `quest_panel`, "MỘT NGÀY Ở LÀNG", `_rebuild_quests`, cài đặt thu gọn; thêm phím J trong `_unhandled_input`), `SceneRebuilder.gd` (`quest_label`, `quests`/`quest_totals`/`quest_names`, `_update_quest`, `_refresh_quests`, `_jobs_quest_lines`, `_summit_quest_lines` và các chỗ gọi), `game/life/SchoolDay.gd` (mũi tên cửa 3A đọc state nhiệm vụ thay cho `quests.lessonTask`), các test và `VerifyGame.gd`/`tools/CaptureViews.gd` tham chiếu danh sách cũ (xem `notes/quest-map.md` §1)
- Test: `tests/test_journal.gd`

**Interfaces:**
- `JournalPanel` (Control, `PROCESS_MODE_ALWAYS`, tạm dừng game khi mở như ShopPanel): tab "Đang làm" (từng nhiệm vụ: tiêu đề, người giao, các bước với dấu ✓ cho bước xong, bước hiện tại in đậm; nút "Ghim" / "Bỏ"), tab "Đã xong", tab "Bộ sưu tập" (vật liệu từ `profile.materials`; chỗ trống cho kế hoạch 11). Mở/đóng bằng J và Esc.
- `QuestHud` (trên HUD root): một dòng "📜 <tiêu đề> — <bước hiện tại>" của nhiệm vụ đang ghim (`profile/flags/pinned_quest`, ghim qua action `quest_pin` {id} — thêm vào QuestActions) và la bàn (dùng lại `TreasureCompass.set_bearing(angle, dist, near)` với nhãn tham số hóa): `marker exact` chỉ đúng vị trí; `coarse` làm lệch ±25° theo seed nhiệm vụ và chỉ hiện "gần/xa".
- Phần thưởng 120 KN "Hoàn thành nhiệm vụ" cũ và +10 KN chào hỏi (`_greet_nearest`) bỏ đi; KN giờ đến từ phần thưởng nhiệm vụ.
- [ ] Test: panel dựng được với FakeGame (không cần scene), liệt kê đúng nhiệm vụ active/done từ state; `quest_pin` ghi cờ.
- [ ] Sửa mọi test cũ đọc `quests`/`quest_totals` (4 file theo notes) cho khớp; `--only=` các file đó đạt.
- [ ] Kiểm tra: toàn bộ unit test; parse check; chụp HUD và Sổ tay (GPU lock).

---

### Task Q5: Trưởng thôn và gợi ý

**Files:**
- Create: `game/quest/HintProvider.gd`, `game/quest/ScriptedHints.gd`, `assets/data/hints.json`, `game/quest/Elder.gd`
- Modify: `SceneRebuilder.gd` (tạo `elder`, `register_interactable`)
- Test: `tests/test_hints.gd`

**Interfaces:**
- `HintProvider` (RefCounted): `func ask(topic: String, state: Dictionary) -> String` — **coroutine** (lớp con có thể `await`). `ScriptedHints` extends nó: đọc `hints.json` `{version, topics: {topic_id: {title, tiers: [{when: {...}, lines: [..]}]}}}`; chọn tầng đầu tiên mà `when` khớp state (điều kiện: `quest_active`, `quest_done`, `flag`, `level_min`, `asked_min` = số lần đã hỏi chủ đề này, ghi ở `profile/flags/asked_<topic>` qua action `hint_asked`), rồi chọn một câu theo `SeededRng([topic, asked])`. Câu **chỉ gợi ý**, không nói thẳng; lần hỏi thứ 3 trở đi rõ hơn một chút.
- Chủ đề tối thiểu: `tim_nhiem_vu` (chỉ tới bảng tin và các trạm), `choi_the_nao` (phím, Sổ tay, trại, nhắc hỏi lại), `xe_dap` (dựa vào `bike_hint` trong state: khu vực gần nhất theo `givers`/`places` hoặc "gần chỗ nước chảy mạnh" nếu ở gần thác/sông), `hang_bi_mat` (tầng: chưa vào hang → "sau tấm rèm nước…", đã vào → "đèn pin và trại nghỉ"), `truyen_thuyet` (chờ kế hoạch 6: câu chung chung ma mị).
- `Elder.gd` (Node3D): người già (áo nâu, râu bạc: `characters.build` với outfit; nếu rig có "Sitting_Idle" thì ngồi ghế tre trước nhà) ở vị trí `truong_thon`; `prompt()` "E · Hỏi ông trưởng thôn"; `interact()` (đồng bộ): notify talk, rồi mở panel chọn chủ đề (danh sách tiêu đề chủ đề), khi chọn: hiện "Ông ngẫm nghĩ…" rồi `await hints.ask(topic, state)` và hiện câu trả lời trong khung thoại (panel có chân dung đơn giản: vòng tròn màu + tên "Ông trưởng thôn"), gửi `hint_asked`.
- [ ] Test: `ScriptedHints` chọn đúng tầng theo state và tăng độ rõ theo `asked_min`; mọi chủ đề có ít nhất 1 tầng không điều kiện; câu trả lời không rỗng; không chứa id nội bộ.
- [ ] Kiểm tra: `--only=hints`, parse check; chụp cảnh hỏi ông (GPU lock).

---

### Task Q6: Nội dung — nhập môn, bảng tin, các trạm

**Files:**
- Create: `assets/data/quests/intro.json`, `assets/data/quests/board.json`, `assets/data/quests/stations.json`, item `rac` (thêm vào `game/life/Items.gd`: `"rac": {"name": "Túi rác", "stack": 10, "price": 0, "kind": "quest", "sellable": false, "desc": "Rác nhặt ở bờ suối, mang về trạm kiểm lâm."}`), `game/quest/Litter.gd` (rải 5 túi rác dọc suối cho nhiệm vụ kiểm lâm, nhặt bằng F)
- Modify: `game/life/VillageJobs.gd` (việc làng hằng ngày thành nhiệm vụ bảng tin: `JobRules.daily_jobs` sinh 3 nhiệm vụ `daily` động id `job_<ngày>_<i>` ghi vào `quests/…` qua action `board_post` {day} chạy lúc `new_day`; trả thưởng qua `quest_event` thay cho `inventory.add_coins`/`stats.add_xp` trực tiếp)
- Test: `tests/test_quest_content.gd`

**Nội dung tối thiểu:**
- `intro.json` (`auto: true`, `marker: exact`, nối nhau bằng `requires.done`):
  1. `nm_1` "Chào ông trưởng thôn": talk `me` (Mẹ dặn sang chào ông), talk `truong_thon`.
  2. `nm_2` "Bảng tin đầu làng": go_to `bang_tin`, talk `bang_tin` (xem bảng), rồi `win` target `nhan_viec` (QuestActions phát event này khi người chơi nhận việc đầu tiên ở bảng tin).
  3. `nm_3` "Làm xong một việc": `win` target `xong_viec_bang_tin` (phát khi một nhiệm vụ `bang_tin` xong), talk `truong_thon`.
  4. `nm_4` "Những người cần giúp": talk `cong_an`, talk `thu_y`; thưởng 30 xu, 60 KN, toast của ông "Có gì chưa biết cứ sang hỏi ông."
- `stations.json`: một nhiệm vụ cho mỗi trạm (`requires.done: ["nm_4"]`):
  - `ca_bat_moc_tui` (cong_an) "Kẻ móc túi ở chợ": subdue `thief` 1 (ở thành phố), talk `cong_an`.
  - `ty_cho_lac` (thu_y) "Chó lạc": go_to `cho_lac` (một điểm mới trong places.json ở ruộng, coarse), talk `thu_y`.
  - `kl_nhat_rac` (kiem_lam) "Nhặt rác bờ suối": collect `rac` 5 (Litter.gd rải ở bờ suối từ thác về làng, dùng `valley_dressing` water map để đặt sát nước), deliver `rac` 5 cho `kiem_lam`.
  - `bd_thu_len_pho` (buu_dien) "Thư lên phố": deliver `thu` 1 tới `cho_tp` (giver mới ở chợ thành phố, pos (-3.7, 0, -959.3), kind person) — bưu điện đưa `thu` khi nhận (grant item trong `quest_accept` qua trường `on_accept` của def).
  - `nvh_treo_co` (nha_van_hoa) "Chuẩn bị hội làng": talk `truong_thon`, talk `nha_van_hoa` (khung cho kế hoạch 11).
- [ ] Test: mọi nhiệm vụ trong các file hợp lệ (DataStore.problems rỗng); chuỗi nhập môn nối liền (mỗi `requires.done` trỏ nhiệm vụ trước); mô phỏng bằng LocalService: đi hết `nm_1`…`nm_4` với các event tương ứng thì đều `done` và nhận đúng thưởng.
- [ ] Kiểm tra: toàn bộ unit test; parse check; chạy game mới (`-- --fresh`, GPU lock) 3 phút bằng một script tự động nói chuyện theo chuỗi (dùng `quest_tracker.notify`) và in trạng thái nhiệm vụ.

---

### Task Q7: Xe đạp không bao giờ mất

**Files:**
- Modify: `game/core/actions/QuestActions.gd` (thêm `bike_recall`), `game/life/Bicycle.gd`, `SceneRebuilder.gd` (nghe `new_day`), `game/quest/ScriptedHints.gd` (điền `bike_hint` vào state gửi cho `ask`)
- Test: `tests/test_bike_recovery.gd`

**Interfaces:**
- `Bicycle.gd`: `func lost() -> bool` (cách nhà > 400 m theo mặt phẳng, hoặc đang ở nước: `game.valley_dressing.is_water(x, z)` hay `game.world_ocean.is_sea(x, z)`); `func bring_home() -> void` (`place(home.bike_point(), yaw)`); `func where_hint() -> String` (tên nơi gần nhất trong `givers.json`/`places.json`, hoặc "gần chỗ nước chảy mạnh" khi ở cạnh thác/suối, "ngoài phố" khi ở thành phố).
- Mỗi `new_day`: nếu `bike.lost()` và người chơi không đang cưỡi → `bring_home()` và toast lúc sáng "Chú công an mang xe đạp của con về sân nhà rồi đấy." (qua Mẹ).
- Action `bike_recall` {}: spend xu 10 → events thành công; scene (bến xe `Bến xe Làng` (-50.2, 12.0) có thêm prompt "E · Gọi xe đạp về (10 xu)" khi xe không ở gần) gọi action rồi `bring_home()`.
- [ ] Test: `lost()` theo khoảng cách và nước (fake water); `bike_recall` trừ 10 xu, thiếu xu thì `cannot_afford`.
- [ ] Kiểm tra: `--only=bike`, toàn bộ unit test, parse check; thêm một khối VerifyGame: đặt xe cách nhà 500 m, phát `new_day`, xe ở sân nhà; cập nhật `CLAUDE.md` (một mục "Quests (plan 3)": dữ liệu nhiệm vụ, loại bước, cách thêm nhiệm vụ, nơi giao, trưởng thôn, Sổ tay J, xe đạp).
