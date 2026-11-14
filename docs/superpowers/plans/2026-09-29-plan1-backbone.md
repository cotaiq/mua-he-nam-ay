# Kế hoạch 1: Xương sống gameplay (GameService, State, dữ liệu, mùa)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dựng lớp lõi mà mọi tính năng gameplay sau này dùng chung: trạng thái thuần JSON có version, một cổng `GameService` duy nhất cho mọi thay đổi có giá trị, dữ liệu JSON, ngẫu nhiên có seed, lịch mùa và trần theo ngày thật.

**Architecture:** Script thuần trong `game/core/` (không truy cập scene, test headless được). `LocalService` chạy các handler đã đăng ký, kiểm tra chi phí, áp sự kiện vào `CoreState` và `Inventory` sẵn có, rồi phát `events_emitted` cho UI. Save lên v4 thêm khóa `core`. `GameClock` biết mùa qua `SeasonRules` và `seasons.json`.

**Tech Stack:** Godot 4.7.2, GDScript có kiểu, test headless bằng `tests/run_tests.gd` và `tests/TestCase.gd`.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` (mục 2, 3, 4, 11). Bản đồ đợt: `docs/superpowers/plans/2026-09-29-wave1-overview.md`.

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check và unit test.
- Parse check: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|PARSE CHECK"`. Đạt khi chỉ có dòng `PARSE CHECK done`.
- Unit test: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tests/run_tests.gd -- --only=<chuỗi>`. Đạt khi dòng cuối là `TESTS PASSED: N run, 0 failed`.
- Script mới trong `game/core/` **không dùng `class_name`**; nạp bằng `preload`.
- Mọi dữ liệu trong State là kiểu JSON (Dictionary, Array, String, int/float, bool). Số đọc từ JSON là float: luôn ép `int()` khi so sánh.
- Không dùng `hash()` cho ngẫu nhiên có seed (không ổn định giữa các bản engine); dùng `SeededRng`.
- Mỗi làn chỉ sửa đúng các file liệt kê trong task của mình.
- Chữ cho người chơi bằng tiếng Việt có dấu.

## Làn và thứ tự

| Bước | Ai | Task |
|---|---|---|
| 1 | 1 agent | Task 0 |
| 2 | 3 agent song song | Làn A: Task A1 → A2 · Làn B: Task B1 · Làn C: Task C1 → C2 |
| 3 | 1 agent | Task T (tích hợp) |

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `tests/run_tests.gd` | tự tìm `tests/**/test_*.gd`, lọc `--only=` | 0 |
| `game/core/CoreState.gd` | dữ liệu người chơi và mùa, nâng version, đọc ghi theo đường dẫn | 0 |
| `game/core/SeededRng.gd` | băm FNV-1a, RNG có seed, chọn theo trọng số | 0 |
| `game/core/CONTRACTS.md` | cấu trúc State, luật ghi | 0 |
| `game/core/Events.gd` | tạo sự kiện | A1 |
| `game/core/GameService.gd` | lớp cơ sở cổng dịch vụ | A1 |
| `game/core/LocalService.gd` | chạy handler, kiểm chi phí, áp sự kiện | A1 |
| `game/SaveGame.gd` | save v4 với khóa `core` | A2 |
| `SceneRebuilder.gd` | tạo `core` và `service`, hiện sự kiện | A2 |
| `game/core/DataStore.gd` | nạp và cache `assets/data/*.json`, kiểm dữ liệu | B1 |
| `assets/data/rarity.json` | 5 bậc hiếm, bảo hiểm | B1 |
| `game/core/SeasonRules.gd` | mùa, ngày trong mùa, chợ, rằm, bão, thời tiết | C1 |
| `assets/data/seasons.json` | cấu hình mùa | C1 |
| `game/life/GameClock.gd` | thêm `season_info()` | C1 |
| `game/core/DailyRules.gd` | trần theo ngày thật | C2 |
| `SceneRebuilder.gd`, `CLAUDE.md` | lật ngày, mùa trên HUD, tài liệu | T |

---

### Task 0: Runner tự tìm test, CoreState, SeededRng, hợp đồng

**Files:**
- Modify: `tests/run_tests.gd` (viết lại toàn bộ)
- Create: `game/core/CoreState.gd`, `game/core/SeededRng.gd`, `game/core/CONTRACTS.md`
- Test: `tests/core/test_core_state.gd`, `tests/core/test_seeded_rng.gd`

**Interfaces:**
- Consumes: không có.
- Produces: `CoreState.new()`, `.data`, `.to_dict()`, `.from_dict(d)`, `static upgrade(d) -> Dictionary`, `static default_data() -> Dictionary`, `.get_at(path, fallback)`, `.set_at(path, value)`, `.add_int(path, delta) -> int`, `.ensure_seed(seed := 0) -> int`; `SeededRng.fnv1a(s) -> int`, `.seed_of(parts) -> int`, `.rng(parts) -> RandomNumberGenerator`, `.pick_weighted(r, weights) -> int`.

- [ ] **Step 1: Viết lại runner** — `tests/run_tests.gd`:

```gdscript
extends SceneTree
# Headless unit test runner. Finds every tests/**/test_*.gd by itself, so
# several people can add suites without editing this file.
# godot --headless --path . --script res://tests/run_tests.gd [-- --only=substring]


func _suites() -> Array[String]:
	var out: Array[String] = []
	_scan("res://tests", out)
	out.sort()
	return out


func _scan(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_scan(dir_path.path_join(sub), out)


func _initialize() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	var failed: Array[String] = []
	var count := 0
	for path in _suites():
		if only != "" and not (only in path):
			continue
		var script: GDScript = load(path)
		# a suite with a parse error loads but has no methods: count it as a failure
		if script == null or not script.can_instantiate():
			failed.append(path + " (failed to load / parse error)")
			continue
		for m in script.get_script_method_list():
			var name: String = m.name
			if not name.begins_with("test_"):
				continue
			var t = script.new()
			t.current = path.get_file() + "::" + name
			t.call(name)
			count += 1
			failed.append_array(t.failures)
	for f in failed:
		print("FAIL ", f)
	print("TESTS %s: %d run, %d failed" % ["PASSED" if failed.is_empty() else "FAILED", count, failed.size()])
	quit(0 if failed.is_empty() else 1)
```

- [ ] **Step 2: Chạy toàn bộ test, phải bằng số cũ** — Run: lệnh unit test không có `--only`. Expected: `TESTS PASSED: 316 run, 0 failed` (số test phải giữ nguyên 316 như trước khi sửa).

- [ ] **Step 3: Viết test CoreState (chạy sẽ đỏ)** — `tests/core/test_core_state.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")


func test_default_layout() -> void:
	var s = CoreState.new()
	check(int(s.data.version) == CoreState.VERSION, "version")
	for key in ["profile", "season", "daily", "quests", "story"]:
		check(s.data.has(key), "has " + key)
	check(s.data.profile.materials is Dictionary, "materials dict")
	check(int(s.data.daily.day) == -1, "daily day starts at -1")


func test_upgrade_fills_missing_and_keeps_values() -> void:
	var d := CoreState.upgrade({"profile": {"materials": {"tre": 3}}, "extra": 7})
	check(int(d.profile.materials.tre) == 3, "keeps materials")
	check(d.profile.has("flags"), "fills flags")
	check(int(d.extra) == 7, "keeps unknown keys")
	check(int(d.version) == CoreState.VERSION, "version bumped")
	var empty := CoreState.upgrade({})
	check(empty == CoreState.default_data(), "empty -> default")


func test_paths() -> void:
	var s = CoreState.new()
	check(s.get_at("profile/materials/tre", 0) == 0, "missing -> fallback")
	s.set_at("profile/materials/tre", 2)
	check(int(s.get_at("profile/materials/tre")) == 2, "set/get")
	s.set_at("a/b/c", "x")
	check(s.get_at("a/b/c") == "x", "creates nested dicts")
	check(s.add_int("profile/materials/tre", 5) == 7, "add_int returns new value")
	check(s.add_int("profile/pages/dinh_than", 1) == 1, "add_int from missing")


func test_to_dict_is_a_copy() -> void:
	var s = CoreState.new()
	var d: Dictionary = s.to_dict()
	d.profile.materials["tre"] = 99
	check(s.get_at("profile/materials/tre", 0) == 0, "deep copy")


func test_from_dict_round_trip() -> void:
	var a = CoreState.new()
	a.set_at("profile/flags/intro_done", true)
	var b = CoreState.new()
	b.from_dict(JSON.parse_string(JSON.stringify(a.to_dict())))
	check(b.get_at("profile/flags/intro_done") == true, "survives JSON")


func test_ensure_seed() -> void:
	var s = CoreState.new()
	var seed1: int = s.ensure_seed()
	check(seed1 != 0, "seed set")
	check(s.ensure_seed() == seed1, "seed stable")
	var t = CoreState.new()
	check(t.ensure_seed(12345) == 12345, "explicit seed")
```

- [ ] **Step 4: Chạy để thấy đỏ** — Run: unit test `--only=core_state`. Expected: FAIL (suite không nạp được vì chưa có `CoreState.gd`).

- [ ] **Step 5: Viết `game/core/CoreState.gd`**:

```gdscript
extends RefCounted
# game/core/CoreState.gd: the player's long-term and season state as plain
# JSON data (spec §2). Only the GameService (LocalService.apply) writes it;
# everything else reads. Older saves are upgraded on load. Layout: see
# game/core/CONTRACTS.md.

const VERSION := 1

var data: Dictionary = {}


func _init() -> void:
	data = default_data()


static func default_data() -> Dictionary:
	return {
		"version": VERSION,
		"profile": {
			"name": "",
			"gender": "",
			"seed": 0,
			"xu": 0, # only used when there is no Inventory (tests, server)
			"flags": {},
			"unlocks": [],
			"materials": {},
			"pages": {},
			"pity": {},
			"mailbox": {},
			"reputation": 0,
		},
		"season": {"id": "", "stamps": 0, "claimed": {}},
		"daily": {"day": -1, "counters": {}},
		"quests": {},
		"story": {},
	}


func to_dict() -> Dictionary:
	return data.duplicate(true)


func from_dict(d: Dictionary) -> void:
	data = upgrade(d)


# Any older or partial dictionary -> the current layout: every key missing
# from default_data() is filled in; nothing the save already has is dropped.
static func upgrade(d: Dictionary) -> Dictionary:
	var out := default_data()
	_merge(out, d)
	out["version"] = VERSION
	return out


static func _merge(into: Dictionary, src: Dictionary) -> void:
	for k in src:
		var v = src[k]
		if into.has(k) and into[k] is Dictionary and v is Dictionary:
			_merge(into[k], v)
		elif v is Dictionary or v is Array:
			into[k] = v.duplicate(true)
		else:
			into[k] = v


# "profile/materials/tre" -> the value, or `fallback` when any key is missing.
func get_at(path: String, fallback = null):
	var cur = data
	for key in path.split("/", false):
		if not (cur is Dictionary) or not (cur as Dictionary).has(key):
			return fallback
		cur = cur[key]
	return cur


func set_at(path: String, value) -> void:
	var keys := path.split("/", false)
	var cur: Dictionary = data
	for i in keys.size() - 1:
		if not (cur.get(keys[i]) is Dictionary):
			cur[keys[i]] = {}
		cur = cur[keys[i]]
	cur[keys[keys.size() - 1]] = value


func add_int(path: String, delta: int) -> int:
	var v := int(get_at(path, 0)) + delta
	set_at(path, v)
	return v


# The player's own seed for everything random that is theirs (cave layout,
# chest puzzles). Set once, never changed.
func ensure_seed(seed := 0) -> int:
	var p: Dictionary = data["profile"]
	if int(p.get("seed", 0)) == 0:
		p["seed"] = seed if seed != 0 else (randi() | 1)
	return int(p["seed"])
```

- [ ] **Step 6: Chạy lại** — Run: unit test `--only=core_state`. Expected: `TESTS PASSED: 6 run, 0 failed`.

- [ ] **Step 7: Viết test SeededRng (chạy sẽ đỏ)** — `tests/core/test_seeded_rng.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const SeededRng = preload("res://game/core/SeededRng.gd")


func test_fnv1a_known_values() -> void:
	check(SeededRng.fnv1a("") == 2166136261, "empty")
	check(SeededRng.fnv1a("a") == 0xE40C292C, "a")
	check(SeededRng.fnv1a("foobar") == 0xBF9CF968, "foobar")


func test_seed_of_joins_parts() -> void:
	check(SeededRng.seed_of(["a"]) == SeededRng.fnv1a("a"), "single part")
	check(SeededRng.seed_of(["chest", 3, 7]) == SeededRng.fnv1a("chest|3|7"), "joined with |")


func test_rng_is_deterministic() -> void:
	var a := SeededRng.rng(["cave", 42, 1])
	var b := SeededRng.rng(["cave", 42, 1])
	var c := SeededRng.rng(["cave", 42, 2])
	var same := true
	var differs := false
	for i in 20:
		var x := a.randi()
		if x != b.randi():
			same = false
		if x != c.randi():
			differs = true
	check(same, "same parts -> same sequence")
	check(differs, "different parts -> different sequence")


func test_pick_weighted() -> void:
	var r := SeededRng.rng(["w"])
	check(SeededRng.pick_weighted(r, []) == -1, "empty -> -1")
	check(SeededRng.pick_weighted(r, [0, 0]) == -1, "all zero -> -1")
	for i in 20:
		check(SeededRng.pick_weighted(r, [0, 5, 0]) == 1, "only index 1 has weight")
	var hits := 0
	for i in 2000:
		if SeededRng.pick_weighted(r, [1, 3]) == 1:
			hits += 1
	check(hits > 1350 and hits < 1650, "about 3/4 (got %d)" % hits)
```

- [ ] **Step 8: Viết `game/core/SeededRng.gd`**:

```gdscript
extends RefCounted
# game/core/SeededRng.gd: deterministic randomness (spec §2). The same parts
# give the same numbers on every machine and on a future server. Never use
# hash() for this: it is not guaranteed stable across engine versions.
# Parts should be Strings and ints (floats print differently per locale).


static func fnv1a(s: String) -> int:
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h


static func seed_of(parts: Array) -> int:
	var keys := PackedStringArray()
	for p in parts:
		keys.append(str(p))
	return fnv1a("|".join(keys))


static func rng(parts: Array) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_of(parts)
	return r


# Index picked with probability weight / total; -1 when nothing has weight.
static func pick_weighted(r: RandomNumberGenerator, weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += maxf(float(w), 0.0)
	if total <= 0.0:
		return -1
	var x := r.randf() * total
	for i in weights.size():
		x -= maxf(float(weights[i]), 0.0)
		if x < 0.0:
			return i
	return weights.size() - 1
```

- [ ] **Step 9: Viết `game/core/CONTRACTS.md`**:

```markdown
# game/core contracts

State (`CoreState.data`, JSON only):

    version: int
    profile:  name, gender ("nam"|"nu"|""), seed (int, set once), xu (int, only without Inventory),
              flags {id: value}, unlocks [id], materials {id: int}, pages {id: int},
              pity {table_id: int}, mailbox {item_id: int}, reputation (int)
    season:   id (String), stamps (int), claimed {reward_id: true}
    daily:    day (real day index, int), counters {key: int}
    quests:   {quest_id: {...}}   (owned by QuestRules, plan 3)
    story:    {story_id: {...}}   (owned by StoryRules, plan 6)

Rules:
- Only LocalService.apply() (plan 1) and the Rules functions it calls write State.
- Xu and items live in game/life/Inventory.gd while there is one; LocalService is the adapter.
- Random that must be reproducible uses SeededRng with parts [purpose, player seed or season index, object id].
- Day boundaries use GameClock.real_day_index(), never the in-game minute.
```

- [ ] **Step 10: Chạy test lõi và toàn bộ** — Run: unit test `--only=core`, rồi không `--only`. Expected: `--only=core` → `TESTS PASSED: 10 run, 0 failed`; toàn bộ → `TESTS PASSED: 326 run, 0 failed`. Parse check sạch.

---

### Task A1 (làn A): Events, GameService, LocalService

**Files:**
- Create: `game/core/Events.gd`, `game/core/GameService.gd`, `game/core/LocalService.gd`
- Test: `tests/core/test_local_service.gd`

**Interfaces:**
- Consumes: `CoreState` (Task 0), `game/life/Inventory.gd` (`add(id, n) -> int` trả **số món đã thêm**, `count(id) -> int`, `remove(id, n) -> bool`, `add_coins(n)`, `spend_coins(n) -> bool`, `coins`, `max_slots`), `game/life/Items.gd` (`DATA`, `has(id)`).
- Produces: xem "Hợp đồng giao diện" trong bản đồ đợt. Handler: `func(service, params: Dictionary) -> Dictionary` trả `{"ok": bool, "events": Array, "error": String}`.

- [ ] **Step 1: Viết test (chạy sẽ đỏ)** — `tests/core/test_local_service.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Events = preload("res://game/core/Events.gd")
const Inventory = preload("res://game/life/Inventory.gd")


func _svc(inv = null):
	return LocalService.new().setup(CoreState.new(), inv)


func test_unknown_action() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("nope", {})
	check(not r.ok and r.error == "unknown_action", "unknown action refused")


func test_grant_xu_and_item_into_inventory() -> void:
	var inv = Inventory.new()
	var start: int = inv.coins
	var s = _svc(inv)
	var got: Array = []
	s.events_emitted.connect(func(ev: Array) -> void: got.append_array(ev))
	s.register("reward", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xu", "", 40), Events.grant("item", "xoai", 2)]})
	var r: Dictionary = s.request_now("reward", {})
	check(r.ok, "ok")
	check(inv.coins == start + 40, "coins added")
	check(inv.count("xoai") == 2, "item added")
	check(got.size() == 2, "events emitted (%d)" % got.size())


func test_material_page_stamp_unlock_flag() -> void:
	var s = _svc()
	s.register("r", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("material", "tre", 3), Events.grant("page", "dinh_than", 1),
			Events.grant("stamp", "", 5), Events.unlock("can_dau_van"), Events.unlock("can_dau_van"), Events.flag("met_elder", true)]})
	s.request_now("r")
	check(int(s.state.get_at("profile/materials/tre")) == 3, "material")
	check(int(s.state.get_at("profile/pages/dinh_than")) == 1, "page")
	check(int(s.state.get_at("season/stamps")) == 5, "stamps")
	check((s.state.get_at("profile/unlocks") as Array).count("can_dau_van") == 1, "unlock once")
	check(s.state.get_at("profile/flags/met_elder") == true, "flag")


func test_spend_must_be_affordable() -> void:
	var inv = Inventory.new()
	inv.coins = 10
	var s = _svc(inv)
	s.state.set_at("profile/materials/tre", 2)
	s.register("buy", func(_svc, p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.spend("xu", "", int(p.xu)), Events.spend("material", "tre", int(p.tre)), Events.grant("item", "banh_mi", 1)]})
	var bad: Dictionary = s.request_now("buy", {"xu": 50, "tre": 1})
	check(not bad.ok and bad.error == "cannot_afford", "too dear")
	check(inv.coins == 10 and inv.count("banh_mi") == 0, "nothing changed")
	var bad2: Dictionary = s.request_now("buy", {"xu": 5, "tre": 3})
	check(not bad2.ok, "not enough material")
	var good: Dictionary = s.request_now("buy", {"xu": 5, "tre": 2})
	check(good.ok, "affordable")
	check(inv.coins == 5 and int(s.state.get_at("profile/materials/tre")) == 0 and inv.count("banh_mi") == 1, "applied")


func test_two_spends_of_same_thing_add_up() -> void:
	var inv = Inventory.new()
	inv.coins = 10
	var s = _svc(inv)
	s.register("double", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.spend("xu", "", 6), Events.spend("xu", "", 6)]})
	check(not s.request_now("double").ok, "6 + 6 > 10")
	check(inv.coins == 10, "unchanged")


func test_handler_refusal() -> void:
	var s = _svc()
	s.register("no", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "locked"})
	var r: Dictionary = s.request_now("no")
	check(not r.ok and r.error == "locked", "handler error passed on")


func test_full_bag_goes_to_mailbox() -> void:
	var inv = Inventory.new()
	inv.max_slots = 1
	var s = _svc(inv)
	s.register("fish", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("item", "ca_chep", 15)]}) # stack 10
	var r: Dictionary = s.request_now("fish")
	check(inv.count("ca_chep") == 10, "bag holds 10")
	check(int(s.state.get_at("profile/mailbox/ca_chep")) == 5, "5 to the mailbox")
	var toasts := 0
	for e in r.events:
		if e.type == "toast":
			toasts += 1
	check(toasts == 1, "player is told")


func test_xp_goes_to_callback() -> void:
	var s = _svc()
	var total := [0]
	s.on_xp = func(n: int, _reason: String) -> void: total[0] += n
	s.register("xp", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xp", "", 30)]})
	s.request_now("xp")
	check(total[0] == 30, "xp callback")


func test_without_inventory_xu_lives_in_state() -> void:
	var s = _svc()
	s.register("x", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xu", "", 7)]})
	s.request_now("x")
	check(int(s.state.get_at("profile/xu")) == 7, "state xu")
	check(s.can_afford("xu", "", 7) and not s.can_afford("xu", "", 8), "can_afford reads state")


func test_request_matches_request_now() -> void:
	var s = _svc()
	s.register("ping", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": true, "events": []})
	var r: Dictionary = s.request("ping")
	check(r.ok and r.events.is_empty(), "request() returns the same shape")
```

- [ ] **Step 2: Chạy để thấy đỏ** — Run: unit test `--only=local_service`. Expected: FAIL (thiếu script).

- [ ] **Step 3: Viết `game/core/Events.gd`**:

```gdscript
extends RefCounted
# game/core/Events.gd: what the GameService reports back (spec §2). Plain
# dictionaries, so the same list can come from a server later.
# kind: "xu" | "item" | "material" | "page" | "stamp" | "xp"


static func grant(kind: String, id: String, n: int, reason := "") -> Dictionary:
	return {"type": "grant", "kind": kind, "id": id, "n": n, "reason": reason}


static func spend(kind: String, id: String, n: int) -> Dictionary:
	return {"type": "spend", "kind": kind, "id": id, "n": n}


static func unlock(id: String) -> Dictionary:
	return {"type": "unlock", "id": id}


static func flag(id: String, value) -> Dictionary:
	return {"type": "flag", "id": id, "value": value}


static func toast(text: String) -> Dictionary:
	return {"type": "toast", "text": text}


static func custom(type: String, payload: Dictionary) -> Dictionary:
	var d := payload.duplicate(true)
	d["type"] = type
	return d
```

- [ ] **Step 4: Viết `game/core/GameService.gd`**:

```gdscript
extends RefCounted
# game/core/GameService.gd: the one door every valuable change goes through
# (spec §2). LocalService runs the rules on this machine; a NetService will
# send the same requests to a server (a headless Godot running the same
# Rules). Callers always write
#     var r: Dictionary = await service.request("open_chest", {"id": "c1"})
# and get {ok: bool, events: Array, error: String}; UI shows a waiting state
# until it returns and handles ok == false.

signal events_emitted(events: Array)

var state # game/core/CoreState.gd
var inventory # game/life/Inventory.gd, or null
var on_xp: Callable # (amount: int, reason: String) -> void
var today: Callable # () -> int: the real day index (GameClock.real_day_index)


func request_now(_action: String, _params := {}) -> Dictionary:
	return result(false, [], "not_supported")


func request(action: String, params := {}) -> Dictionary:
	return request_now(action, params)


func can_afford(_kind: String, _id: String, _n: int) -> bool:
	return false


func day() -> int:
	return int(today.call()) if today.is_valid() else 0


static func result(ok: bool, events: Array = [], error := "") -> Dictionary:
	return {"ok": ok, "events": events, "error": error}
```

- [ ] **Step 5: Viết `game/core/LocalService.gd`**:

```gdscript
extends "res://game/core/GameService.gd"
# game/core/LocalService.gd: the offline GameService. Actions are registered
# by the systems that own them (quests, chests, shops ...): a handler reads
# the state and returns the events it wants; this checks every spend is
# affordable (all of them together), applies the events to CoreState and the
# Inventory, and emits them for the UI. Handlers never write state themselves.

const Events = preload("res://game/core/Events.gd")
const Items = preload("res://game/life/Items.gd")

var _handlers: Dictionary = {} # action -> Callable(service, params) -> Dictionary
var history: Array = [] # the last 50 requests: [action, ok, error]


func setup(core_state, inv = null):
	state = core_state
	inventory = inv
	return self


func register(action: String, handler: Callable) -> void:
	_handlers[action] = handler


func has_action(action: String) -> bool:
	return _handlers.has(action)


func request_now(action: String, params := {}) -> Dictionary:
	if not _handlers.has(action):
		return _done(action, result(false, [], "unknown_action"))
	var r = (_handlers[action] as Callable).call(self, params)
	if not (r is Dictionary):
		return _done(action, result(false, [], "bad_handler_result"))
	if not bool(r.get("ok", false)):
		return _done(action, result(false, [], str(r.get("error", "refused"))))
	var events: Array = r.get("events", [])
	if not _affordable(events):
		return _done(action, result(false, [], "cannot_afford"))
	var applied := apply(events)
	if not applied.is_empty():
		events_emitted.emit(applied)
	return _done(action, result(true, applied))


func _done(action: String, r: Dictionary) -> Dictionary:
	history.append([action, r.ok, r.error])
	if history.size() > 50:
		history.pop_front()
	return r


# Every spend in the list, summed per thing, must be payable at once.
func _affordable(events: Array) -> bool:
	var need := {} # "kind|id" -> n
	for e in events:
		if str(e.get("type", "")) == "spend":
			var key := "%s|%s" % [e.kind, e.id]
			need[key] = int(need.get(key, 0)) + int(e.n)
	for key: String in need:
		var parts := key.split("|")
		if not can_afford(parts[0], parts[1], int(need[key])):
			return false
	return true


func can_afford(kind: String, id: String, n: int) -> bool:
	match kind:
		"xu":
			return (int(inventory.coins) if inventory != null else int(state.get_at("profile/xu", 0))) >= n
		"item":
			return inventory != null and int(inventory.count(id)) >= n
		"material":
			return int(state.get_at("profile/materials/" + id, 0)) >= n
		"page":
			return int(state.get_at("profile/pages/" + id, 0)) >= n
		"stamp":
			return int(state.get_at("season/stamps", 0)) >= n
	return false


# Applies events in order; returns what the UI should see (a full bag adds
# a toast). Unknown types (toast, custom) pass straight through.
func apply(events: Array) -> Array:
	var out: Array = []
	for e in events:
		match str(e.get("type", "")):
			"grant":
				out.append_array(_grant(e))
			"spend":
				_spend(e)
				out.append(e)
			"unlock":
				var u: Array = state.data["profile"]["unlocks"]
				if not u.has(e.id):
					u.append(e.id)
					out.append(e)
			"flag":
				state.data["profile"]["flags"][e.id] = e.value
				out.append(e)
			_:
				out.append(e)
	return out


func _grant(e: Dictionary) -> Array:
	var n := int(e.n)
	if n <= 0:
		return []
	match str(e.kind):
		"xu":
			if inventory != null:
				inventory.add_coins(n)
			else:
				state.add_int("profile/xu", n)
		"item":
			var added := int(inventory.add(e.id, n)) if inventory != null else 0
			var left := n - added
			if left > 0:
				state.add_int("profile/mailbox/" + str(e.id), left)
				var name := str(Items.DATA.get(e.id, {}).get("name", e.id))
				return [e, Events.toast("Túi đầy: %d %s gửi về nhà" % [left, name])]
		"material":
			state.add_int("profile/materials/" + str(e.id), n)
		"page":
			state.add_int("profile/pages/" + str(e.id), n)
		"stamp":
			state.add_int("season/stamps", n)
		"xp":
			if on_xp.is_valid():
				on_xp.call(n, str(e.get("reason", "")))
	return [e]


func _spend(e: Dictionary) -> void:
	var n := int(e.n)
	match str(e.kind):
		"xu":
			if inventory != null:
				inventory.spend_coins(n)
			else:
				state.add_int("profile/xu", -n)
		"item":
			if inventory != null:
				inventory.remove(e.id, n)
		"material":
			state.add_int("profile/materials/" + str(e.id), -n)
		"page":
			state.add_int("profile/pages/" + str(e.id), -n)
		"stamp":
			state.add_int("season/stamps", -n)
```

- [ ] **Step 6: Chạy lại** — Run: unit test `--only=local_service`. Expected: `TESTS PASSED: 10 run, 0 failed`. Parse check sạch.

---

### Task A2 (làn A): Save v4 và nối service vào game

**Files:**
- Modify: `game/SaveGame.gd` (hằng `VERSION`, hàm `read`, `collect`, `apply`, thêm `_migrate_v3`)
- Modify: `tests/test_save_v2.gd:124` (đổi kỳ vọng version)
- Modify: `SceneRebuilder.gd` (khối biến ở dòng ~50, `_setup_combat` ngay sau khi tạo `inventory`, thêm hàm `_on_core_events`)
- Test: `tests/core/test_save_v4.gd`

**Interfaces:**
- Consumes: `CoreState`, `LocalService` (Task 0, A1); `SceneRebuilder.award_xp(amount: int, reason: String)`, `SceneRebuilder._toast(message: String, priority := false)`, `clock.real_day_index()`.
- Produces: `game.core` (CoreState), `game.service` (LocalService) có sẵn sau `_setup_combat()`; save có khóa `"core"`, `"v": 4`.

- [ ] **Step 1: Viết test (chạy sẽ đỏ)** — `tests/core/test_save_v4.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const PATH := "user://test_save_v4.json"


func test_version_is_4() -> void:
	check(SaveGame.VERSION == 4, "save version 4")


func test_v3_gains_core() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 3, "stats": {"level": 5}, "minute": 400.0, "world_state": {}}))
	f.close()
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 4, "upgraded to v4")
	check(d.get("core") is Dictionary, "core added")
	check(int(d.core.version) == CoreState.VERSION, "core has version")
	check(int(d.stats.level) == 5, "keeps v3 data")


func test_v1_goes_all_the_way() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 1, "stats": {"level": 2}}))
	f.close()
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 4 and d.get("core") is Dictionary, "v1 -> v4")


func test_v4_core_round_trip_through_apply() -> void:
	var g := _StubGame.new()
	g.core.set_at("profile/materials/tre", 4)
	var data := {"v": 4, "core": g.core.to_dict()}
	var g2 := _StubGame.new()
	SaveGame._apply_core(g2, data)
	check(int(g2.core.get_at("profile/materials/tre")) == 4, "core restored")
	check(int(g2.core.get_at("profile/seed")) != 0, "seed ensured")


class _StubGame:
	var core = preload("res://game/core/CoreState.gd").new()
```

- [ ] **Step 2: Chạy để thấy đỏ** — Run: unit test `--only=save_v4`. Expected: FAIL (`VERSION` còn là 3, chưa có `_apply_core`).

- [ ] **Step 3: Sửa `game/SaveGame.gd`**:
  - Đổi `const VERSION := 3` thành `const VERSION := 4`.
  - Thêm dưới `_migrate_v2`:

```gdscript
# v4 (gameplay backbone): the core state (game/core/CoreState.gd). Older saves
# get the default one; its seed is filled in when the save is applied.
static func _migrate_v3(parsed: Dictionary) -> void:
	parsed["v"] = 4
	if not (parsed.get("core", null) is Dictionary):
		parsed["core"] = preload("res://game/core/CoreState.gd").default_data()


static func _apply_core(game, d: Dictionary) -> void:
	var core = game.get("core")
	if core == null:
		return
	var c = d.get("core", {})
	core.from_dict(c if c is Dictionary else {})
	core.ensure_seed()
```

  - Trong `read()`, thay khối chọn version bằng:

```gdscript
	var v: int = int(parsed.get("v", -1))
	if v < 1 or v > VERSION:
		return {}
	if v <= 1:
		_migrate_v1(parsed)
	if v <= 2:
		_migrate_v2(parsed)
	if v <= 3:
		_migrate_v3(parsed)
	return parsed
```

  - Trong `collect()`, ngay trước `return result` cuối hàm, thêm:

```gdscript
	var core = game.get("core")
	if core != null:
		result["core"] = core.to_dict()
```

  - Trong `apply()`, ngay sau dòng `game.skills.from_dict(d.get("skills", {}))`, thêm `_apply_core(game, d)`.

- [ ] **Step 4: Sửa kỳ vọng cũ** — `tests/test_save_v2.gd` dòng 124: đổi thành

```gdscript
	check(int(d.get("v", 0)) == SaveGame.VERSION, "upgraded to the current version (via v2)")
```

- [ ] **Step 5: Chạy test save** — Run: unit test `--only=save`. Expected: `TESTS PASSED`, 0 failed.

- [ ] **Step 6: Nối vào `SceneRebuilder.gd`**:
  - Ở khối biến (ngay dưới `var inventory`), thêm:

```gdscript
var core = null # game/core/CoreState.gd: the gameplay state (spec §2)
var service = null # game/core/LocalService.gd: every valuable change goes through it
```

  - Trong `_setup_combat()`, ngay sau dòng `inventory = preload("res://game/life/Inventory.gd").new()`, thêm:

```gdscript
	core = preload("res://game/core/CoreState.gd").new()
	core.ensure_seed()
	service = preload("res://game/core/LocalService.gd").new().setup(core, inventory)
	service.on_xp = func(n: int, reason: String) -> void: award_xp(n, reason)
	service.today = func() -> int: return clock.real_day_index()
	service.events_emitted.connect(_on_core_events)
```

  - Thêm hàm mới ngay trên `func _toast(`:

```gdscript
# What the GameService did, told to the player: toasts as they are, and the
# new kinds of reward the old HUD does not show (coins and items already
# make their own sound and bag update).
func _on_core_events(events: Array) -> void:
	for e in events:
		match str(e.get("type", "")):
			"toast":
				_toast(str(e.text))
			"grant":
				match str(e.kind):
					"material", "page":
						_toast("+%d %s" % [int(e.n), str(e.id)])
					"stamp":
						_toast("+%d tem mùa" % int(e.n))
			"unlock":
				_toast("Mở khóa: %s" % str(e.id), true)
```

- [ ] **Step 7: Kiểm tra** — Parse check sạch. Unit test toàn bộ: `TESTS PASSED`. Mở game ngắn (off-screen) để chắc không lỗi khi khởi động: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --position -4000,-4000 --path D:/game -- --fresh` chạy 60 giây rồi đóng (hoặc MCP `game_launch(offscreen=true, args=["--fresh"])` rồi `game_log(grep="SCRIPT ERROR|ERROR")`, sau đó `game_stop`). Expected: không có `SCRIPT ERROR`.

---

### Task B1 (làn B): DataStore và bảng độ hiếm

**Files:**
- Create: `game/core/DataStore.gd`, `assets/data/rarity.json`
- Test: `tests/core/test_data_store.gd`

**Interfaces:**
- Consumes: không có (chỉ Task 0 cho runner).
- Produces: `DataStore.table(name) -> Dictionary`, `DataStore.clear_cache()`, `DataStore.names() -> Array[String]` (mọi file json dưới `assets/data/`, không đuôi, có thư mục con), `DataStore.problems() -> Array[String]`, `DataStore.tier_ids() -> Array[String]`.

- [ ] **Step 1: Viết `assets/data/rarity.json`**:

```json
{
	"version": 1,
	"tiers": [
		{"id": "thuong", "name": "Thường", "color": "#e8e8e8", "weight": 60, "sell_mult": 1.0, "xp": 10},
		{"id": "tot", "name": "Tốt", "color": "#6fcf5a", "weight": 25, "sell_mult": 1.5, "xp": 20},
		{"id": "hiem", "name": "Hiếm", "color": "#4aa3ff", "weight": 10, "sell_mult": 2.5, "xp": 40},
		{"id": "quy", "name": "Quý", "color": "#b36bff", "weight": 4, "sell_mult": 4.0, "xp": 80},
		{"id": "huyen_thoai", "name": "Huyền thoại", "color": "#ffc933", "weight": 1, "sell_mult": 8.0, "xp": 160}
	],
	"pity": {"after": 8, "min_tier": "hiem"}
}
```

- [ ] **Step 2: Viết test (chạy sẽ đỏ)** — `tests/core/test_data_store.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const DataStore = preload("res://game/core/DataStore.gd")


func test_rarity_table() -> void:
	DataStore.clear_cache()
	var t := DataStore.table("rarity")
	check(DataStore.tier_ids() == ["thuong", "tot", "hiem", "quy", "huyen_thoai"], "five tiers in order")
	check(int(t.pity.after) == 8 and str(t.pity.min_tier) == "hiem", "pity after 8, at least hiem (spec §4)")


func test_cache_returns_same_table() -> void:
	DataStore.clear_cache()
	var a := DataStore.table("rarity")
	a["_marker"] = true
	check(DataStore.table("rarity").has("_marker"), "cached")
	DataStore.clear_cache()
	check(not DataStore.table("rarity").has("_marker"), "cleared")


func test_missing_table_is_empty() -> void:
	check(DataStore.table("no_such_table_xyz").is_empty(), "missing -> {}")


func test_names_lists_files() -> void:
	check("rarity" in DataStore.names(), "rarity listed")


func test_no_data_problems() -> void:
	DataStore.clear_cache()
	var p := DataStore.problems()
	check(p.is_empty(), "data problems: %s" % str(p))
```

- [ ] **Step 3: Chạy để thấy đỏ** — Run: unit test `--only=data_store`. Expected: FAIL.

- [ ] **Step 4: Viết `game/core/DataStore.gd`**:

```gdscript
extends RefCounted
# game/core/DataStore.gd: the game's content as data (spec §2): JSON tables
# under res://assets/data/ ("quests/intro" -> assets/data/quests/intro.json),
# loaded once and cached. Each later system validates its own tables in its
# own tests; problems() checks what every table must satisfy plus rarity.

const ROOT := "res://assets/data/"
const TIERS := ["thuong", "tot", "hiem", "quy", "huyen_thoai"]

static var _cache: Dictionary = {}


static func table(name: String) -> Dictionary:
	if _cache.has(name):
		return _cache[name]
	var path := ROOT + name + ".json"
	var out: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			out = parsed
		else:
			push_error("DataStore: %s is not a JSON object" % path)
	_cache[name] = out
	return out


static func clear_cache() -> void:
	_cache.clear()


static func names() -> Array[String]:
	var out: Array[String] = []
	_scan("", out)
	out.sort()
	return out


static func _scan(sub: String, out: Array[String]) -> void:
	var d := DirAccess.open(ROOT + sub)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".json"):
			out.append(sub + f.get_basename())
	for dir in d.get_directories():
		_scan(sub + dir + "/", out)


static func tier_ids() -> Array[String]:
	var out: Array[String] = []
	for t in table("rarity").get("tiers", []):
		out.append(str(t.get("id", "")))
	return out


static func problems() -> Array[String]:
	var out: Array[String] = []
	for n in names():
		var path := ROOT + n + ".json"
		if not (JSON.parse_string(FileAccess.get_file_as_string(path)) is Dictionary):
			out.append("%s: not a JSON object" % path)
	if tier_ids() != TIERS:
		out.append("rarity: tiers must be %s" % str(TIERS))
	for t in table("rarity").get("tiers", []):
		if float(t.get("weight", 0)) <= 0.0:
			out.append("rarity: %s has no weight" % str(t.get("id")))
		if not Color.html_is_valid(str(t.get("color", ""))):
			out.append("rarity: %s colour %s" % [str(t.get("id")), str(t.get("color"))])
	var pity: Dictionary = table("rarity").get("pity", {})
	if int(pity.get("after", 0)) <= 0 or not (str(pity.get("min_tier", "")) in TIERS):
		out.append("rarity: pity needs after > 0 and a known min_tier")
	return out
```

- [ ] **Step 5: Chạy lại** — Run: unit test `--only=data_store`. Expected: `TESTS PASSED: 5 run, 0 failed`. Parse check sạch.

---

### Task C1 (làn C): SeasonRules, seasons.json, GameClock.season_info

**Files:**
- Create: `game/core/SeasonRules.gd`, `assets/data/seasons.json`
- Modify: `game/life/GameClock.gd` (thêm hằng preload, biến `season_cfg`, hàm `season_info()`)
- Test: `tests/core/test_season_rules.gd`

**Interfaces:**
- Consumes: `SeededRng` (Task 0); `GameClock.real_day_index()` (có sẵn).
- Produces: `SeasonRules.load_config(path := PATH) -> Dictionary`, `SeasonRules.info(cfg, real_day) -> Dictionary` với các khóa `index:int, cycle:int, id:String, name:String, day:int (1..length), length:int, festival:bool, market:bool, full_moon:bool, storm:bool, weather:String ("nang"|"mua"|"nom"|"bao")`; `SeasonRules.storm_day(cfg, index) -> int`; `GameClock.season_info() -> Dictionary`.

- [ ] **Step 1: Viết `assets/data/seasons.json`** (mùa 1 bắt đầu 2026-09-29 = ngày thật 271 tính từ 2026-01-01):

```json
{
	"version": 1,
	"epoch_day": 271,
	"length_days": 35,
	"festival_from_day": 29,
	"market_days": [5, 10, 15, 20, 25],
	"full_moon_day": 15,
	"storm_window": [6, 26],
	"weather_weights": {"nang": 6, "mua": 3, "nom": 1},
	"rotation": [
		{"id": "mua_he", "name": "Mùa hè năm ấy"},
		{"id": "mua_mua_bao", "name": "Mùa mưa bão"},
		{"id": "trung_thu", "name": "Trung thu"},
		{"id": "tet", "name": "Tết"},
		{"id": "lua_chin", "name": "Mùa lúa chín"},
		{"id": "mua_dieu", "name": "Mùa diều"}
	]
}
```

- [ ] **Step 2: Viết test (chạy sẽ đỏ)** — `tests/core/test_season_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const SeasonRules = preload("res://game/core/SeasonRules.gd")
const Clock = preload("res://game/life/GameClock.gd")

const CFG := {
	"epoch_day": 100, "length_days": 35, "festival_from_day": 29,
	"market_days": [5, 10, 15, 20, 25], "full_moon_day": 15, "storm_window": [6, 26],
	"weather_weights": {"nang": 6, "mua": 3, "nom": 1},
	"rotation": [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}, {"id": "c", "name": "C"}],
}


func test_first_day_and_rotation() -> void:
	var i := SeasonRules.info(CFG, 100)
	check(i.index == 0 and i.day == 1 and i.id == "a", "epoch is season 0 day 1")
	var last := SeasonRules.info(CFG, 134)
	check(last.day == 35 and last.festival, "day 35 is in the festival week")
	check(not SeasonRules.info(CFG, 127).festival and SeasonRules.info(CFG, 128).festival, "festival from day 29")
	var next := SeasonRules.info(CFG, 135)
	check(next.index == 1 and next.day == 1 and next.id == "b", "next season")
	var wrap := SeasonRules.info(CFG, 100 + 35 * 3)
	check(wrap.id == "a" and wrap.cycle == 1, "rotation wraps, cycle counts")


func test_before_epoch_is_first_day() -> void:
	var i := SeasonRules.info(CFG, 40)
	check(i.index == 0 and i.day == 1, "clamped to the start")


func test_markets_and_full_moon() -> void:
	check(SeasonRules.info(CFG, 104).market, "day 5 market")
	check(not SeasonRules.info(CFG, 105).market, "day 6 no market")
	check(SeasonRules.info(CFG, 114).full_moon, "day 15 full moon")


func test_one_storm_per_season() -> void:
	for s in 3:
		var storms := 0
		var storm_day := -1
		for d in 35:
			var i := SeasonRules.info(CFG, 100 + s * 35 + d)
			if i.storm:
				storms += 1
				storm_day = i.day
				check(i.weather == "bao", "storm weather")
			else:
				check(i.weather in ["nang", "mua", "nom"], "weather known (%s)" % i.weather)
		check(storms == 1, "exactly one storm (season %d)" % s)
		check(storm_day >= 6 and storm_day <= 26, "inside the window")
		check(not (storm_day in [5, 10, 15, 20, 25]), "not on a market or full moon")


func test_deterministic() -> void:
	check(SeasonRules.info(CFG, 150) == SeasonRules.info(CFG, 150), "same day, same info")


func test_real_config_and_clock() -> void:
	var cfg := SeasonRules.load_config()
	check(int(cfg.get("length_days", 0)) == 35, "seasons.json loads")
	var c = Clock.new()
	c.override_unix = Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 9, "day": 29, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	var i: Dictionary = c.season_info()
	check(i.id == "mua_he" and i.day == 1, "2026-09-29 is Mùa hè day 1 (got %s day %s)" % [i.id, i.day])
```

- [ ] **Step 3: Chạy để thấy đỏ** — Run: unit test `--only=season_rules`. Expected: FAIL.

- [ ] **Step 4: Viết `game/core/SeasonRules.gd`**:

```gdscript
extends RefCounted
# game/core/SeasonRules.gd: which season and which day of it a real day is
# (spec §3), and that day's calendar: the market days, the full moon, the
# one storm day (seeded per season), the festival week and the weather.
# The same for every player on the same real day.

const SeededRng = preload("res://game/core/SeededRng.gd")
const PATH := "res://assets/data/seasons.json"
const WEATHERS := ["nang", "mua", "nom"]


static func load_config(path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var p = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if p is Dictionary else {}


static func _ints(a) -> Array[int]:
	var out: Array[int] = []
	if a is Array:
		for v in a:
			out.append(int(v))
	return out


static func info(cfg: Dictionary, real_day: int) -> Dictionary:
	var length := maxi(1, int(cfg.get("length_days", 35)))
	var rot: Array = cfg.get("rotation", [])
	var since := maxi(0, real_day - int(cfg.get("epoch_day", 0)))
	var index := since / length
	var day := since % length + 1
	var entry: Dictionary = rot[index % rot.size()] if not rot.is_empty() else {"id": "mua_he", "name": "Mùa hè năm ấy"}
	var storm := storm_day(cfg, index)
	return {
		"index": index,
		"cycle": index / maxi(rot.size(), 1),
		"id": str(entry.get("id", "")),
		"name": str(entry.get("name", "")),
		"day": day,
		"length": length,
		"festival": day >= int(cfg.get("festival_from_day", 29)),
		"market": day in _ints(cfg.get("market_days", [])),
		"full_moon": day == int(cfg.get("full_moon_day", 15)),
		"storm": day == storm,
		"weather": weather(cfg, index, day, storm),
	}


# The season's storm day: seeded, inside storm_window, never on a market day
# or the full moon.
static func storm_day(cfg: Dictionary, index: int) -> int:
	var win := _ints(cfg.get("storm_window", [6, 26]))
	var lo := win[0] if win.size() > 0 else 6
	var hi := win[1] if win.size() > 1 else 26
	var busy := _ints(cfg.get("market_days", []))
	busy.append(int(cfg.get("full_moon_day", 15)))
	var r := SeededRng.rng(["storm", index])
	var d := r.randi_range(lo, hi)
	for i in hi - lo + 1:
		if not (d in busy):
			return d
		d = lo + (d - lo + 1) % (hi - lo + 1)
	return d


static func weather(cfg: Dictionary, index: int, day: int, storm: int) -> String:
	if day == storm:
		return "bao"
	var w: Dictionary = cfg.get("weather_weights", {"nang": 6, "mua": 3, "nom": 1})
	var weights: Array = []
	for k in WEATHERS:
		weights.append(float(w.get(k, 0)))
	var pick := SeededRng.pick_weighted(SeededRng.rng(["weather", index, day]), weights)
	return WEATHERS[maxi(pick, 0)]
```

- [ ] **Step 5: Sửa `game/life/GameClock.gd`** — thêm ngay dưới `const EPOCH := ...`:

```gdscript
const SeasonRules = preload("res://game/core/SeasonRules.gd")
```

  và dưới khối biến (`var free_day := 0`):

```gdscript
var season_cfg: Dictionary = {} # assets/data/seasons.json, loaded on first use
```

  và cuối file:

```gdscript
# The season and its calendar for today's real date (spec §3): always the
# real day, whatever the clock mode, so switching modes gains nothing.
func season_info() -> Dictionary:
	if season_cfg.is_empty():
		season_cfg = SeasonRules.load_config()
	return SeasonRules.info(season_cfg, real_day_index())
```

- [ ] **Step 6: Chạy lại** — Run: unit test `--only=season_rules`, rồi `--only=clock`. Expected: cả hai `TESTS PASSED`. Parse check sạch.

---

### Task C2 (làn C): DailyRules

**Files:**
- Create: `game/core/DailyRules.gd`
- Test: `tests/core/test_daily_rules.gd`

**Interfaces:**
- Consumes: không có (làm việc trên Dictionary `{"day": int, "counters": {}}`, chính là `CoreState.data["daily"]`).
- Produces: `DailyRules.roll(daily, today) -> bool`, `DailyRules.used(daily, key) -> int`, `DailyRules.remaining(daily, today, key, cap) -> int`, `DailyRules.try_consume(daily, today, key, cap, n := 1) -> bool`.

- [ ] **Step 1: Viết test (chạy sẽ đỏ)** — `tests/core/test_daily_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const DailyRules = preload("res://game/core/DailyRules.gd")


func test_roll() -> void:
	var d := {"day": -1, "counters": {"x": 3}}
	check(DailyRules.roll(d, 10), "new day rolls")
	check(int(d.day) == 10 and d.counters.is_empty(), "counters reset")
	check(not DailyRules.roll(d, 10), "same day does not roll")


func test_cap() -> void:
	var d := {"day": -1, "counters": {}}
	for i in 3:
		check(DailyRules.try_consume(d, 5, "board", 3), "use %d of 3" % (i + 1))
	check(not DailyRules.try_consume(d, 5, "board", 3), "4th refused")
	check(DailyRules.used(d, "board") == 3, "used 3")
	check(DailyRules.remaining(d, 5, "board", 3) == 0, "none left")
	check(DailyRules.try_consume(d, 6, "board", 3), "next day allowed again")
	check(DailyRules.remaining(d, 6, "board", 3) == 2, "two left")


func test_bulk_and_keys_are_separate() -> void:
	var d := {"day": 1, "counters": {}}
	check(DailyRules.try_consume(d, 1, "bounty", 5, 4), "4 of 5")
	check(not DailyRules.try_consume(d, 1, "bounty", 5, 2), "4 + 2 > 5")
	check(DailyRules.try_consume(d, 1, "board", 3), "other key untouched")


func test_json_floats() -> void:
	var d: Dictionary = JSON.parse_string('{"day": 7, "counters": {"board": 2}}')
	check(not DailyRules.roll(d, 7), "7.0 == 7")
	check(DailyRules.used(d, "board") == 2, "float counter read as int")
```

- [ ] **Step 2: Chạy để thấy đỏ** — Run: unit test `--only=daily_rules`. Expected: FAIL.

- [ ] **Step 3: Viết `game/core/DailyRules.gd`**:

```gdscript
extends RefCounted
# game/core/DailyRules.gd: daily caps on repeatable income (spec §4: 3 board
# jobs, 1 pocket money, 5 bounties a day). Works on CoreState.data["daily"]
# ({day, counters}); the day is the real day index, so the caps reset at the
# real date change whatever the clock mode. Only LocalService handlers call
# the writing functions.


static func roll(daily: Dictionary, today: int) -> bool:
	if int(daily.get("day", -1)) == today:
		return false
	daily["day"] = today
	daily["counters"] = {}
	return true


static func used(daily: Dictionary, key: String) -> int:
	var c = daily.get("counters", {})
	return int(c.get(key, 0)) if c is Dictionary else 0


static func remaining(daily: Dictionary, today: int, key: String, cap: int) -> int:
	roll(daily, today)
	return maxi(0, cap - used(daily, key))


static func try_consume(daily: Dictionary, today: int, key: String, cap: int, n := 1) -> bool:
	roll(daily, today)
	var u := used(daily, key)
	if u + n > cap:
		return false
	if not (daily.get("counters") is Dictionary):
		daily["counters"] = {}
	daily["counters"][key] = u + n
	return true
```

- [ ] **Step 4: Chạy lại** — Run: unit test `--only=daily_rules`. Expected: `TESTS PASSED: 4 run, 0 failed`. Parse check sạch.

---

### Task T (tích hợp, sau khi A, B, C xong): lật ngày, mùa trên HUD, tài liệu

**Files:**
- Modify: `SceneRebuilder.gd` (hàm `_load_save` và khối cập nhật `clock_label` ở dòng ~3648; thêm biến `_core_day` và hàm `_core_day_check`)
- Modify: `CLAUDE.md` (thêm mục "Gameplay core")
- Test: toàn bộ unit test; một lần chạy game off-screen

**Interfaces:**
- Consumes: `game.core`, `game.service` (A2), `DailyRules.roll` (C2), `clock.season_info()` (C1), `DataStore.problems()` (B1).
- Produces: `game.season: Dictionary` (thông tin mùa của hôm nay, cập nhật khi đổi ngày); signal `new_day(season: Dictionary)` trên SceneRebuilder cho các kế hoạch sau.

- [ ] **Step 1: Thêm vào `SceneRebuilder.gd`** — ngay dưới hai biến `core`/`service` đã thêm ở A2:

```gdscript
signal new_day(season: Dictionary) # the real date changed (or the game started): daily content resets
var season: Dictionary = {} # clock.season_info() for today
var _core_day := -2
```

  và hàm mới ngay trên `func _on_core_events(`:

```gdscript
# Once per real day (and at start): roll the daily counters and tell every
# system that listens that today's board, pocket money, chests ... reset.
func _core_day_check() -> void:
	if clock == null or core == null:
		return
	var today: int = clock.real_day_index()
	if today == _core_day:
		return
	var first := _core_day == -2
	_core_day = today
	season = clock.season_info()
	preload("res://game/core/DailyRules.gd").roll(core.data["daily"], today)
	new_day.emit(season)
	if not first:
		_toast("Ngày mới · %s, ngày %d" % [season.get("name", ""), int(season.get("day", 1))], true)
```

- [ ] **Step 2: Gọi nó** — cuối hàm `_load_save()` (sau dòng `apply(...)`, và cả nhánh `--fresh` trước `return`): thêm `_core_day_check()`. Cụ thể thay thân hàm bằng:

```gdscript
func _load_save() -> void:
	if not ("--fresh" in OS.get_cmdline_user_args()):
		preload("res://game/SaveGame.gd").apply(self, preload("res://game/SaveGame.gd").read())
	_core_day_check()
```

  (giữ nguyên chú thích "test/dev runs must never touch the real save file" phía trên nhánh `if`).

  Trong khối `if clock_label != null:` (dòng ~3648), sau dòng gán `clock_label.text`, thêm:

```gdscript
			_core_day_check()
			if not season.is_empty():
				clock_label.text += "  ·  %s %d" % [str(season.get("name", "")), int(season.get("day", 1))]
```

- [ ] **Step 3: Kiểm dữ liệu khi chạy** — trong `_core_day_check()`, ở nhánh `first`, thêm trước `new_day.emit`:

```gdscript
	if first:
		for p in preload("res://game/core/DataStore.gd").problems():
			push_warning("DATA: " + p)
```

- [ ] **Step 4: Tài liệu** — thêm vào cuối `CLAUDE.md`:

```markdown
- Gameplay core (plan 1, `docs/superpowers/plans/2026-09-29-plan1-backbone.md`): `game/core/` holds pure scripts (no class_name, preload them). `game.core` (CoreState, JSON state, saved as `core` in save v4) and `game.service` (LocalService). Every valuable change (xu, items, materials, pages, stamps, unlocks, flags, quest/story state) goes through `service.request(action, params)` with a registered handler that returns events; never write `core.data` or give rewards directly. Data tables live in `assets/data/*.json` (DataStore). Seasons: `assets/data/seasons.json` + `clock.season_info()`; daily caps: DailyRules on `core.data.daily`, real day index only. `game.new_day` fires once per real day. Tests: `tests/core/`, the runner finds `tests/**/test_*.gd` itself and takes `-- --only=substring`.
```

- [ ] **Step 5: Kiểm tra toàn bộ** — Parse check sạch. Unit test toàn bộ: `TESTS PASSED` (khoảng 355 test, 0 failed). Chạy game off-screen 60 giây với `-- --fresh` (hoặc MCP `game_launch(offscreen=true, args=["--fresh"])`), đọc log: không có `SCRIPT ERROR`, không có `DATA:`; nhãn đồng hồ có dạng `10:05  ·  Mùa hè năm ấy 1`. Chụp một ảnh HUD (MCP `capture` với `pos` và `look` gần nhà, `hour` 10) để xem nhãn.

---

## Self-review (đã làm)

- Độ phủ spec cho kế hoạch 1:
  - §2: GameService bất đồng bộ, Rules thuần, JSON, seed, save có version, Events đều có task.
  - §3: mùa, ngày thật, chợ, rằm, bão, thời tiết, lễ hội đã có; tổng kết mùa và cửa hàng tem để cho kế hoạch 2 và 11.
  - §4: trần ngày (DailyRules) và độ hiếm (rarity.json) đã có; loot và giá là kế hoạch 2.
  - §11: save cũ lên v4 đã có; các mục nâng cấp khác thuộc kế hoạch sở hữu hệ thống đó.
- Không có placeholder; mọi bước code đều có code đầy đủ.
- Tên thống nhất: `request_now`/`request`, `get_at`/`set_at`/`add_int`, `season_info`, `try_consume` dùng giống nhau giữa các task và bản đồ đợt.
