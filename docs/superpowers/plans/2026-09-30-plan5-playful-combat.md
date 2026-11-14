# Kế hoạch 5: Chiến đấu tinh nghịch (Lì, choáng, trói, công an, dọa chạy, không đánh dân làng, ngất hài hước)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Không ai "chết" nữa. Đòn đánh làm giảm thanh **Lì**; hết Lì thì mỗi loại đối thủ có một kết cục vui: kẻ gian choáng → bị trói → công an tới dẫn đi; chó, sói, rắn bị dọa chạy; cua bị bắt; ong tản đi; hồn ma nhỏ được siêu thoát; "Ma đêm" bị lột mặt nạ ra là kẻ gian; Oan hồn dinh thự được giải thoát. Đòn của người chơi không bao giờ tác động lên dân làng. Người chơi hết thể lực thì ngất hài hước, không mất KN, chỉ rơi túi xu (nhặt lại được). Mỗi cú đánh bật chữ tượng thanh.

**Architecture:** Luật thuần `game/core/SubdueRules.gd` (kết cục theo loại, thời gian choáng, tiền thưởng, túi xu, chữ tượng thanh) và handler `game/core/actions/CombatActions.gd` (`arrest_reward`, `faint_drop`, `pouch_pickup`). `Enemy.gd` giữ số `hp` làm Lì (để không vỡ các hệ thống đọc `hp`), đổi `_die()` thành `_defeat()` phân nhánh theo kết cục, vẫn phát `died`/`enemy_killed` để bầy sói, boss, spawner chạy như cũ. Thanh Lì dùng chung `game/EnemyBar.gd`. Bắt giữ do `game/life/Police.gd` điều phối (trói bằng E, công an đi bộ tới, còng, dẫn đi).

**Tech Stack:** Godot 4.7.2 GDScript.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §7. Bản đồ code: `docs/superpowers/plans/notes/combat-map.md` (đọc trước).

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check và unit test (lệnh như các kế hoạch khác: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|PARSE CHECK"`; `... --script res://tests/run_tests.gd -- --only=<chuỗi>`).
- Không máu, không xác, không từ "chết/giết/hạ" trong chữ cho người chơi. Người chơi và bạn bè là trẻ con.
- **Không đòn nào của người chơi tác động lên dân làng.**
- Tiền thưởng và túi xu đi qua `game.service.request` (handler thuần trả events; trần 5 lần thưởng bắt giữ mỗi ngày qua `daily/counters/bounty`). KN khi vô hiệu hóa đối thủ thường vẫn do Combat cộng như cũ (PlayerStats giữ KN; đã ghi trong CONTRACTS là giới hạn đã biết).
- Giữ nguyên các khóa bắt buộc của `EnemyTypes.DATA` (tests/test_arsenal.gd); thêm khóa `outcome`.
- Hàm có `await` là coroutine: mọi nơi gọi phải `await`.
- Script mới không dùng `class_name`. Chữ cho người chơi tiếng Việt có dấu.
- Làn này chạy song song với kế hoạch 2 và 4a. **Chỉ sửa file liệt kê trong task.** `SceneRebuilder.gd` chỉ sửa đúng các hàm nêu tên; đọc lại file ngay trước khi sửa. GPU chỉ chạy khi không agent nào khác chạy GPU.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `game/core/SubdueRules.gd` | kết cục, thời gian, tiền thưởng, túi xu, chữ tượng thanh | P1 |
| `game/core/actions/CombatActions.gd` | `arrest_reward`, `faint_drop`, `pouch_pickup` | P1 |
| `game/EnemyTypes.gd` | thêm `outcome` từng loại | P1 |
| `game/EnemyBar.gd` | thanh Lì dùng chung | P2 |
| `game/Enemy.gd`, `game/Thief.gd`, `game/mountain/Wolf.gd`, `game/mountain/WolfAlpha.gd`, `game/mountain/WolfPack.gd`, `game/Boss.gd`, `game/Enemies.gd` | kết cục thay cho chết | P2 |
| `game/life/Police.gd` | trói, gọi công an, áp giải, thưởng | P3 |
| `SceneRebuilder.gd` (`_stick_swing`, `_fire_kame`, `_aff_hit`, `_setup_combat` khối service, `_pickup`, `_prompt`, `_interact`), `game/Combat.gd` (`_on_died`, `_respawn`, `_apply`), `game/PlayerStats.gd` (`DEATH_XP_LOSS`), `game/life/Affinity.gd` (`HIT`) | dân làng, ngất, túi xu | P4 |
| `game/Fx.gd`, `game/Combat.gd` (`_apply`) | chữ tượng thanh, sao choáng, pháo giấy | P5 |

---

### Task P1: SubdueRules, handler, outcome trong EnemyTypes

**Files:**
- Create: `game/core/SubdueRules.gd`, `game/core/actions/CombatActions.gd`
- Modify: `game/EnemyTypes.gd` (thêm `"outcome"` vào mỗi mục của `DATA`), `tests/test_arsenal.gd` (thêm kiểm tra `outcome` hợp lệ)
- Test: `tests/core/test_subdue_rules.gd`

**Interfaces:**
- Consumes: `Events`, `DailyRules.used`, `SeededRng`.
- Produces:
  - `SubdueRules.OUTCOMES := ["arrest", "scare", "catch", "disperse", "release", "unmask", "free"]`
  - `SubdueRules.STUN_TIME := 8.0`, `TIE_RANGE := 1.8`, `RECOVER_LI := 0.4`, `BOUNTY_CAP := 5`
  - `SubdueRules.outcome(type_id: String) -> String` (đọc `EnemyTypes.DATA[type_id].outcome`, mặc định `"scare"`)
  - `SubdueRules.bounty(type_id: String) -> int` (thief 25, ghost_crook 30, mặc định 20)
  - `SubdueRules.faint_drop(coins: int) -> int` = `mini(coins, clampi(int(round(coins * 0.1)), 5, 30))` (0 nếu coins 0)
  - `SubdueRules.word(tags: Dictionary, seed: int) -> String`: stick → một trong ["BỤP!", "BỐP!", "CHÁT!"], energy → ["ÙM!", "XOẸT!"], stone → ["CỐC!", "BỐC!"], khác → "BỤP!"; chọn bằng `SeededRng.rng(["word", seed]).randi()`.
  - action `"arrest_reward"` params `{type: String, stolen: int}`: nếu `DailyRules.used(daily, "bounty") < BOUNTY_CAP` → events grant xu `bounty(type)` + add `daily/counters/bounty` 1 + grant xu `stolen` (nếu > 0, trả lại tiền bị móc) + grant xp 45 + add `profile/reputation` 2 + toast "Công an thưởng %d xu. Cháu dũng cảm lắm!"; nếu đã đủ trần: chỉ trả `stolen` + xp + toast "Cảm ơn cháu! (Hôm nay chú đã thưởng đủ rồi)". Lỗi `"bad_type"` nếu type không có trong EnemyTypes.
  - action `"faint_drop"` params `{pos: [x, y, z]}`: `n = faint_drop(coins)` (coins đọc từ `svc.inventory.coins`); nếu n > 0: spend xu n + put `profile/flags/pouch` = `{"n": n, "pos": pos}`; nếu n == 0 thì ok với events rỗng.
  - action `"pouch_pickup"` params `{}`: nếu `profile/flags/pouch` có `n > 0` → grant xu n + put `profile/flags/pouch` = `{}` + toast "Nhặt lại túi xu: +%d xu"; không thì lỗi `"no_pouch"`.
  - `CombatActions.register(service)`.

- [ ] **Step 1: `outcome` trong `game/EnemyTypes.gd`** — thêm vào từng mục: dog `"scare"`, swarm `"disperse"`, ghost `"unmask"`, wisp `"release"`, boss `"free"`, wolf `"scare"`, wolf_alpha `"scare"`, stray `"scare"`, crab `"catch"`, snake `"scare"`, thief `"arrest"`. Thêm mục mới `ghost_crook` (kẻ gian đội lốt ma, xuất hiện khi lột mặt nạ Ma đêm): sao chép các trường của `thief` và đổi `name` "Kẻ giả ma", `hp` 40, `xp` 50, bỏ `steal`, `outcome` "arrest", `sight` 10.
  Trong `tests/test_arsenal.gd` ở test kiểm các khóa của EnemyTypes, thêm: mỗi mục có `outcome` nằm trong `SubdueRules.OUTCOMES`.

- [ ] **Step 2: Test (đỏ)** — `tests/core/test_subdue_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const SubdueRules = preload("res://game/core/SubdueRules.gd")
const CombatActions = preload("res://game/core/actions/CombatActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/Inventory.gd")


func _svc(coins := 100):
	var inv = Inventory.new()
	inv.coins = coins
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 1
	CombatActions.register(s)
	return s


func test_outcomes() -> void:
	check(SubdueRules.outcome("thief") == "arrest", "thief arrested")
	check(SubdueRules.outcome("dog") == "scare" and SubdueRules.outcome("wolf_alpha") == "scare", "animals scared")
	check(SubdueRules.outcome("crab") == "catch" and SubdueRules.outcome("wisp") == "release", "crab caught, wisp released")
	check(SubdueRules.outcome("ghost") == "unmask" and SubdueRules.outcome("ghost_crook") == "arrest", "ghost unmasked")


func test_faint_drop() -> void:
	check(SubdueRules.faint_drop(0) == 0, "nothing to drop")
	check(SubdueRules.faint_drop(3) == 3, "all of a tiny purse")
	check(SubdueRules.faint_drop(100) == 10, "10 %")
	check(SubdueRules.faint_drop(1000) == 30, "at most 30")
	check(SubdueRules.faint_drop(20) == 5, "at least 5")


func test_words() -> void:
	check(SubdueRules.word({"stick": true}, 3) in ["BỤP!", "BỐP!", "CHÁT!"], "stick word")
	check(SubdueRules.word({"energy": true}, 3) in ["ÙM!", "XOẸT!"], "energy word")
	check(SubdueRules.word({"stick": true}, 3) == SubdueRules.word({"stick": true}, 3), "seeded")


func test_arrest_reward_and_cap() -> void:
	var s = _svc(0)
	var r: Dictionary = await s.request("arrest_reward", {"type": "thief", "stolen": 12})
	check(r.ok and s.inventory.coins == 25 + 12, "bounty + the stolen coins back")
	for i in 4:
		await s.request("arrest_reward", {"type": "thief", "stolen": 0})
	var before: int = s.inventory.coins
	await s.request("arrest_reward", {"type": "thief", "stolen": 7})
	check(s.inventory.coins - before == 7, "6th of the day: only the stolen coins")
	check((await s.request("arrest_reward", {"type": "khong_co", "stolen": 0})).error == "bad_type", "unknown type")


func test_pouch() -> void:
	var s = _svc(100)
	var r: Dictionary = await s.request("faint_drop", {"pos": [1.0, 2.0, 3.0]})
	check(r.ok and s.inventory.coins == 90, "10 dropped")
	var pouch = s.state.get_at("profile/flags/pouch")
	check(int(pouch.n) == 10, "pouch remembered")
	check((await s.request("pouch_pickup")).ok and s.inventory.coins == 100, "picked up again")
	check((await s.request("pouch_pickup")).error == "no_pouch", "only once")
```

- [ ] **Step 3: `game/core/SubdueRules.gd`** và **`game/core/actions/CombatActions.gd`** — viết theo đúng Interfaces (handler thuần, chỉ trả events). `outcome()` đọc `preload("res://game/EnemyTypes.gd").DATA`.

- [ ] **Step 4: Kiểm tra** — `--only=subdue_rules` → `TESTS PASSED: 5 run`; `--only=arsenal`, `--only=combat_tuning` đạt. Parse check sạch.

---

### Task P2: Thanh Lì và kết cục thay cho "chết"

**Files:**
- Create: `game/EnemyBar.gd`
- Modify: `game/Enemy.gd`, `game/Thief.gd`, `game/mountain/Wolf.gd`, `game/mountain/WolfAlpha.gd`, `game/mountain/WolfPack.gd`, `game/Boss.gd`, `game/Enemies.gd`, `tests/test_wolves.gd` (kiểm tra đồ rơi của sói đầu đàn)
- Test: `tests/test_enemy_outcomes.gd`

**Interfaces:**
- Consumes: `SubdueRules.outcome/STUN_TIME` (P1), `Enemies.spawn(type_id, pos)`.
- Produces:
  - `EnemyBar.build(host: Node3D, y: float) -> Dictionary` (trả `{back: Label3D, fill: Label3D}`; nền tối, lấp màu cam vàng `Color(1.0, 0.72, 0.2)`, chữ "LÌ" nhỏ bên trái), `EnemyBar.update(bar: Dictionary, ratio: float, visible: bool) -> void`. Enemy, Wolf, Thief dùng hàm này thay cho code thanh máu chép 3 lần.
  - `Enemy.outcome: String` (gán trong `setup` từ `SubdueRules.outcome(kind)`).
  - `enum State` thêm `STUNNED` và `TIED` **ở cuối** (sau DEAD).
  - `Enemy._defeat()` thay cho thân `_die()` cũ (giữ tên `_die()` làm hàm gọi `_defeat()` để lớp con override vẫn chạy): theo `outcome`:
    - `"scare"`: bỏ đăng ký combat, phát `died`, chữ "CHẠY MẤT!", chạy ra xa người chơi với tốc độ `run` trong 3 giây (dùng `_move_toward` điểm cách người chơi 30 m) rồi `visible = false`; loài fauna không phát clip "Death" mà phát "Gallop". Sói: `set_role("flee")` (đã có). Không rơi đồ (trừ sói đầu đàn: xem dưới).
    - `"catch"`: bỏ đăng ký, `_drop_loot()` (cua vào túi), chữ "BẮT ĐƯỢC!", thu nhỏ nhanh (0.3 s) rồi ẩn, phát `died`.
    - `"disperse"`: bầy ong tản ra xa (các con ong bay theo hướng ngẫu nhiên và mờ dần 1.5 s), phát `died`.
    - `"release"`: như hiện tại (tan thành hạt sáng) + `_drop_loot()` (tinh hồn) + chữ "SIÊU THOÁT", phát `died`.
    - `"unmask"`: chữ "LỘ MẶT!", tan lốt ma (dissolve như hiện tại, không rơi đồ), gọi `spawner.spawn("ghost_crook", global_position)` rồi đưa kẻ mới vào trạng thái choáng (`crook.stun()`), phát `died`.
    - `"free"`: (Boss) như hiện tại nhưng chữ "GIẢI THOÁT"; toast của Enemies đổi thành "Oan hồn dinh thự đã được giải thoát! Nhận bí kíp Khiên khí."
    - `"arrest"`: **không** phát `died`; gọi `stun()`.
  - `Enemy.stun() -> void`: `state = STUNNED`, `state_time = 0`, bỏ đăng ký combat (không bị đánh tiếp), dừng di chuyển, bật vòng sao quay trên đầu (3 Label3D "★" billboard quay quanh trục y, màu vàng), phát tín hiệu mới `signal stunned(enemy)`. Trong `_physics_process`, STUNNED kéo dài `SubdueRules.STUN_TIME`; hết thời gian mà chưa bị trói → `recover()`.
  - `Enemy.tie() -> void`: `state = TIED`, tắt sao, thêm dây trói (TorusMesh màu nâu quanh thân), phát `signal tied(enemy)`.
  - `Enemy.recover() -> void`: `hp = max_hp * SubdueRules.RECOVER_LI`, tắt sao, đăng ký combat lại, chạy trốn (Thief: `fleeing = true`; ghost_crook dùng Thief script nên giống hệt).
  - `Enemy.release_arrested() -> void` (gọi bởi Police khi đã dẫn đi): `state = DEAD`, `died.emit(self)`, `combat.enemy_killed.emit(self)` (để spawner đếm như cũ).
  - `is_alive()` trả false cho DEAD, STUNNED, TIED (Combat không nhắm vào nữa). Vì Combat cộng KN khi `not is_alive()` sau cú đánh, việc cộng KN diễn ra đúng lúc Lì về 0; `Combat._apply` **không** phát `enemy_killed` cho `outcome == "arrest"` (thêm điều kiện), để spawner không xóa kẻ gian đang choáng; `release_arrested()` phát nó sau.
  - `Enemies._on_killed(e)`: giữ nguyên (4 s rồi despawn) — với kẻ gian nó chỉ nhận `enemy_killed` sau khi đã bị dẫn đi.
  - Thief: bỏ `inv.add_coins(stolen)` trong `_die` (tiền trả qua `arrest_reward`); thêm `var stolen` vẫn giữ để Police đọc. `Thief.gd` dùng `EnemyBar`; khi STUNNED/TIED phát clip "Sitting_Idle" nếu rig có, không thì "Idle".
  - Sói đầu đàn (WolfPack `_alpha_defeated`): kết cục là rút lui về hang cùng bầy (đã có `flee`); đổi `REWARDS` thành `{"nanh_soi": 1}` và toast "Sói đầu đàn đã rút lui vào rừng. Nó để lại một chiếc nanh gãy." (bỏ da sói). `tests/test_wolves.gd`: sửa kiểm tra REWARDS theo mới.

- [ ] **Step 1: Test (đỏ)** — `tests/test_enemy_outcomes.gd` (dùng lớp giả tối thiểu cho `game`/`combat` như các test hiện có của Enemy nếu có; nếu dựng Enemy thật cần scene, thì test ở mức thuần: `EnemyBar` và bảng outcome):

```gdscript
extends "res://tests/TestCase.gd"

const EnemyBar = preload("res://game/EnemyBar.gd")
const Types = preload("res://game/EnemyTypes.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")


func test_bar() -> void:
	var host := Node3D.new()
	var bar := EnemyBar.build(host, 1.6)
	EnemyBar.update(bar, 0.5, true)
	check(bar.fill.text.length() == 6 and bar.fill.visible, "half of 12 blocks, shown")
	EnemyBar.update(bar, 0.0, false)
	check(not bar.fill.visible and not bar.back.visible, "hidden")
	host.free()


func test_every_type_has_an_outcome_and_no_death_words() -> void:
	for id in Types.DATA:
		check(SubdueRules.outcome(id) in SubdueRules.OUTCOMES, "%s outcome" % id)
	check(Types.DATA.has("ghost_crook") and Types.DATA.ghost_crook.outcome == "arrest", "the ghost's crook")
```

- [ ] **Step 2: Làm theo Interfaces** — sửa các file đã liệt kê. Đọc `docs/superpowers/plans/notes/combat-map.md` trước. Giữ nguyên các signal và biến mà file khác đọc (`hp`, `max_hp`, `xp`, `is_alive()`, `died`, `state`, `despawn()`, `reset_to_home()`, `boss.phase`). Chỗ nào chép code thanh máu thì thay bằng `EnemyBar`.

- [ ] **Step 3: Kiểm tra** — `--only=enemy_outcomes`, `--only=arsenal`, `--only=wolves`, `--only=combat_tuning`, `--only=manor` đều `TESTS PASSED`. Parse check sạch.

---

### Task P3: Trói và công an áp giải

**Files:**
- Create: `game/life/Police.gd`
- Modify: `SceneRebuilder.gd` (khối service trong `_setup_combat`: đăng ký `CombatActions`; tạo `police` sau khi `enemies` có; thêm `register_interactable(police)`)
- Test: `tests/test_police_rules.gd`

**Interfaces:**
- Consumes: `Enemy.stunned/tied` signals, `Enemy.tie()`, `Enemy.release_arrested()`, `Thief.stolen`, `SubdueRules.TIE_RANGE`, `game.service.request("arrest_reward", {type, stolen})`, `game.realism.characters.build(body, false, seed, outfit)` và `characters.play(rig, clip, speed)` (như Thief.gd), `game._ground_height(x, z)`, `game.camera`, `game.enemies.enemies` (mảng Enemy đang có).
- Produces (`Police.gd`, `extends Node3D`):
  - `setup(g) -> Node3D`
  - `prompt() -> String`: "E · Trói lại" khi có kẻ gian STUNNED cách người chơi < `TIE_RANGE`; "" nếu không.
  - `interact() -> bool`: trói kẻ gần nhất (`enemy.tie()`), toast "Đã trói! Công an đang tới.", gọi `dispatch(enemy)`; trả true.
  - `dispatch(enemy) -> void`: tạo một chú công an (người lớn, `outfit = {"shirt": Color(0.36, 0.42, 0.24), "sleeve": 1, "pants": Color(0.16, 0.18, 0.14), "pants_len": 1, "scarf": false, "female": false}` + một chiếc mũ kêpi đơn giản: CylinderMesh màu xanh ô liu có vành đỏ gắn vào xương đầu nếu tìm được `BoneAttachment3D`, không thì bỏ mũ); điểm xuất hiện: `static func arrival_point(crook: Vector3, cam: Vector3, dist := 22.0) -> Vector3` = điểm cách kẻ gian `dist` m theo hướng từ camera đi qua kẻ gian (sau lưng kẻ gian nhìn từ camera), đặt lên mặt đất; nếu kẻ gian ở trong hang (`game.cave`/`game.secret_cave` `.inside`) thì `dist = 6`. Chú đi bộ tới (clip "Walk", 2.2 m/s, quay mặt theo hướng đi); tới gần 1.2 m thì đứng 1.5 s (clip "Idle"), toast "Chú công an: Cảm ơn cháu! Để chú lo."; rồi cả hai đi ngược lại 14 m (kẻ gian đi trước, clip "Walk"), mờ dần 0.8 s, `enemy.release_arrested()`, xóa chú công an; sau đó `await game.service.request("arrest_reward", {"type": enemy.kind, "stolen": int(enemy.get("stolen") if "stolen" in enemy else 0)})`.
  - Không tới được trong 25 s (vướng) thì dịch chuyển chú tới cạnh kẻ gian.
  - `static func should_dispatch(state_name: String) -> bool` và `arrival_point` là hàm thuần để test.

- [ ] **Step 1: Test (đỏ)** — `tests/test_police_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const Police = preload("res://game/life/Police.gd")


func test_arrival_behind_the_crook() -> void:
	var crook := Vector3(0, 0, 0)
	var cam := Vector3(0, 2, 10)
	var p := Police.arrival_point(crook, cam, 22.0)
	check(p.z < -20.0 and absf(p.x) < 0.01, "behind the crook, away from the camera (%s)" % p)
	check(absf(Vector2(p.x, p.z).length() - 22.0) < 0.01, "at the distance")
```

- [ ] **Step 2: Police.gd** — theo Interfaces. Nối các tín hiệu: khi `enemies.spawn` tạo kẻ gian mới, Police không cần biết; `prompt()`/`interact()` tự duyệt `game.enemies.enemies` tìm `state == Enemy.State.STUNNED` và `outcome == "arrest"`.

- [ ] **Step 3: Nối** — `SceneRebuilder._setup_combat()`: sau các dòng đăng ký action hiện có (hoặc ngay sau `service.events_emitted.connect(_on_core_events)` nếu chưa có dòng nào), thêm `preload("res://game/core/actions/CombatActions.gd").register(service)`. Sau khi `enemies` được tạo: `police = preload("res://game/life/Police.gd").new().setup(self); add_child(police); register_interactable(police)` (khai báo `var police = null`).

- [ ] **Step 4: Kiểm tra** — `--only=police_rules` đạt; parse check sạch. Kiểm tra trong game bằng một công cụ nhỏ `tools/CapturePolice.gd` (chép khung `tools/CaptureValley.gd`): sinh một kẻ gian gần người chơi (`scene.enemies.spawn("thief", p)`), đánh hết Lì (`e.take_hit(999, Vector3.ZERO, {"stick": true})`), chụp ảnh sao choáng; gọi `police.interact()` khi người chơi đứng cạnh; chờ 8 s chụp ảnh chú công an đang tới; chờ tới khi xong, in số xu trước/sau (phải +25 cộng tiền bị móc).

---

### Task P4: Dân làng không bị đánh, ngất hài hước, túi xu

**Files:**
- Modify: `SceneRebuilder.gd` (`_stick_swing`, `_fire_kame`, `_aff_hit`, `_pickup`, `_prompt` — thêm dòng nhặt túi xu), `game/Combat.gd` (`_on_died`, `_respawn`), `game/PlayerStats.gd` (`DEATH_XP_LOSS`), `game/life/Affinity.gd` (bỏ `hit`), `tests/test_affinity.gd` (bỏ các kiểm tra `hit`), `tests/test_player_stats.gd` (revive không mất KN), `VerifyGame.gd` (các khối nêu trong combat-map: chó bị đánh 9999 giờ "chạy mất", ngất không mất KN, sói đầu đàn chỉ rơi 1 nanh, ma/hồn ma)
- Test: các test sửa ở trên

**Interfaces:**
- Consumes: `CombatActions` (`faint_drop`, `pouch_pickup`).
- Produces:
  - `_stick_swing()` và `_fire_kame()`: không còn làm ngã người, không gọi `_aff_hit`. Người đứng gần đòn (cùng khoảng cách cũ) chỉ "né": hiện bóng chữ trên đầu 1.2 s ("Ơ kìa!", "Cẩn thận chứ cháu!", "Úi!" — chọn theo `SeededRng` với tên người) bằng một `Label3D` billboard tạm thời gắn vào node người; không đổi trạng thái NPC.
  - `_aff_hit` bị xóa (và mọi chỗ gọi). `Affinity.HIT` và `hit()` bị xóa; `tests/test_affinity.gd` bỏ các kiểm tra dùng `hit` (giữ các kiểm tra khác, điều chỉnh giá trị kỳ vọng nếu chúng dựa trên một lần `hit`).
  - `PlayerStats.DEATH_XP_LOSS := [0.0, 0.0, 0.0]` (giữ hằng để save cũ đọc được); `tests/test_player_stats.gd` kỳ vọng revive không mất KN.
  - `Combat._on_died()`: toast "Oái… choáng quá!", gọi `game.service.request("faint_drop", {"pos": [p.x, p.y, p.z]})` bằng `call_deferred` hoặc một hàm coroutine riêng (không chặn); `_respawn()`: toast "Tỉnh dậy ở nhà. Mẹ lo lắm đấy! Túi xu con làm rơi còn ở chỗ con ngất." (nếu túi có xu) hoặc "Tỉnh dậy ở nhà. Mẹ dặn con cẩn thận hơn." (nếu không).
  - Túi xu trong thế giới: một `MeshInstance3D` nhỏ (túi vải màu nâu, SphereMesh dẹt) tại `profile/flags/pouch.pos` khi có; `_prompt()` hiện "F · Nhặt túi xu" khi cách < 1.8 m; `_pickup()` gọi `await service.request("pouch_pickup")` rồi xóa mesh. Khi vào game mà cờ còn túi thì dựng lại mesh.

- [ ] **Step 1: Sửa test trước (đỏ)** — `tests/test_player_stats.gd`: revive ở độ khó 2 giữ nguyên KN (xp 50 → 50). `tests/test_affinity.gd`: xóa kiểm tra `hit`. Chạy `--only=player_stats` thấy đỏ.
- [ ] **Step 2: Làm theo Interfaces.**
- [ ] **Step 3: VerifyGame** — sửa đúng các khối nêu trong `notes/combat-map.md` để khớp hành vi mới (chó hết Lì → `not is_alive()` và đã chạy mất khỏi vị trí > 5 m sau 3 s; ngất → KN không đổi, túi xu xuất hiện nếu có xu; sói đầu đàn → `nanh_soi` +1, không có `da_soi`; ma → có một `ghost_crook` đang choáng ở gần; hồn ma → +1 `tinh_hon`). Mỗi khối vẫn in PASS/FAIL như cũ.
- [ ] **Step 4: Kiểm tra** — `--only=player_stats`, `--only=affinity`, `--only=home`, `--only=farming` đạt; parse check sạch.

---

### Task P5: Chữ tượng thanh, sao choáng, pháo giấy; tài liệu

**Files:**
- Modify: `game/Fx.gd` (thêm `confetti(pos, k := 1.0)`), `game/Combat.gd` (`_apply`: chữ tượng thanh thay số sát thương), `CLAUDE.md`
- Test: `tests/test_fx_words.gd`

**Interfaces:**
- Consumes: `SubdueRules.word(tags, seed)`, `Combat._float_text`.
- Produces: `Fx.confetti(pos: Vector3, k := 1.0)` — pool 4 `CPUParticles3D`, 40 mảnh giấy màu (đỏ, vàng, xanh lá, xanh dương, hồng; quad 0.06 m, rơi chậm, xoay), dùng khi một đối thủ hết Lì (mọi kết cục trừ "scare" dùng `dust`). `Combat._apply`: thay `_number(...)` bằng `_float_text(pos, SubdueRules.word(tags, randi()), Color(1.0, 0.88, 0.35))` (chữ to hơn số cũ 1.4 lần); đòn kết liễu (Lì về 0) thêm `game.fx.confetti(pos)` và `_hitstop(0.14)`.

- [ ] **Step 1: Test** — `tests/test_fx_words.gd`: tạo `Fx` headless (`Fx.new()`; nếu `setup` cần scene thì chỉ kiểm tra `has_method("confetti")`) và kiểm tra `SubdueRules.word` cho mọi loại tag trả chuỗi không rỗng.
- [ ] **Step 2: Làm theo Interfaces.**
- [ ] **Step 3: Tài liệu** — thêm vào cuối `CLAUDE.md`:

```markdown
- Playful combat (plan 5): enemies have a Lì bar (`hp` is the Lì; `game/EnemyBar.gd`), and at 0 each kind meets its `outcome` (EnemyTypes `outcome`, rules in `game/core/SubdueRules.gd`): crooks (thief, ghost_crook) are stunned 8 s, E ties them, `game/life/Police.gd` sends an officer who leads them away and the `arrest_reward` action pays the bounty (5 a day) plus the stolen coins; dogs, strays, wolves, snakes are scared off; crabs caught; bees dispersed; wisps released (tinh hồn); Ma đêm unmasked into a ghost_crook; the manor boss freed. `died`/`enemy_killed` still fire (for crooks only after the arrest). The player's attacks never touch villagers (they just dodge with a line). Fainting costs no KN: a coin pouch (≤ 30 xu) drops where you fell, F picks it up (`faint_drop`/`pouch_pickup` actions). Hits pop words (SubdueRules.word), finishers throw confetti (`Fx.confetti`).
```

- [ ] **Step 4: Kiểm tra cuối** — toàn bộ unit test (suite của làn khác đỏ thì ghi báo cáo, không sửa); parse check sạch; chạy `tools/CapturePolice.gd` một lần (khi không agent nào chạy GPU) và xem ảnh.
