# Kế hoạch 4b: Khung mini-game, 4 mini-game, hòm trong Hang Bí Mật, bí kíp đầu tiên

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Năm hòm ở các neo `anchors.chests` của `assets/cave2/floor1_meta.json` (c1…c5) được khóa bằng mini-game; giải đúng thì mở hòm và nhận đồ theo `LootRules.roll_for`; giải sai thì hòm khóa 60 giây và đổi đề. Có 4 loại mini-game: Khóa số xoay, Khóa ổ canh nhịp, Chuông đá nhớ nhịp, Nối ống dẫn nước. Trang bí kíp đủ số thì mở Định thân pháp và Quạt Ba Tiêu.

**Architecture:** Mỗi loại mini-game là một cặp: luật thuần `game/core/puzzles/<Loai>.gd` (`generate(params, seed) -> Dictionary`, `verify(puzzle, answer) -> bool`) và cảnh chơi `game/puzzle/<Loai>Scene.gd` (Control, phát `submitted(answer)` / `cancelled`). `game/core/PuzzleRules.gd` là sổ đăng ký loại. Handler `game/core/actions/ChestActions.gd` (`chest_puzzle` trả đề, `chest_try` kiểm đáp án, `chest_key` dùng Chìa vạn năng) tự sinh lại đề từ seed trong state, không tin đề từ client. `game/puzzle/PuzzleHost.gd` mở cảnh, khóa điều khiển, gửi đáp án qua service. `game/cave2/CaveChests.gd` dựng hòm và manh mối trong hang.

**Tech Stack:** Godot 4.7.2 GDScript.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §6 (hòm, khung mini-game, lối thoát cho người nhỏ tuổi, vũ khí, bí kíp). Bản đồ hang: `docs/superpowers/plans/notes/cave-map.md`.

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check (grep `SCRIPT ERROR|Parse Error`) và unit test `--only=`.
- Luật mini-game **thuần và tất định**: cùng `params` + `seed` thì cùng đề; không dùng `randi()`/`randf()` toàn cục, chỉ `SeededRng` (`game/core/SeededRng.gd`).
- Handler (CONTRACTS.md): không tin đề hay trạng thái hòm từ params; đề sinh lại từ state (`seed`, `attempt`); thưởng qua `LootRules.roll_for(svc, "cave_chest", chest_id)` + `Events`; trạng thái hòm ở `profile/flags/chests/<id>` = `{"opened": bool, "attempt": int, "locked_until": int}`.
- Thời gian khóa dùng `svc.now.call()` (giây unix; thêm vào GameService ở M3) để test giả được.
- Độ khó theo độ hiếm (`thuong` < `tot` < `hiem`), đọc từ `assets/data/puzzles.json`, không viết số trong code.
- UI: panel tạm dừng game (`get_tree().paused = true`, `process_mode = PROCESS_MODE_ALWAYS`) như `game/life/ShopPanel.gd`; Esc = bỏ cuộc (không phạt); chơi được cả chuột lẫn bàn phím.
- Coroutine: `interact()` đăng ký qua `register_interactable` phải **đồng bộ** (bắt đầu coroutine rồi trả true); không biến `_physics_process` hay handler input thành coroutine.
- Chữ cho người chơi tiếng Việt có dấu. Không `class_name` cho script mới.
- GPU: `--position -4000,-4000`, không `--headless`, khóa `mkdir D:/game/.superpowers/gpu.lock` / `rmdir`; thoát 127 chạy lại một lần.
- Làn này chạy song song với kế hoạch 3 và 5b. File chung (`SceneRebuilder.gd`, `VerifyGame.gd`, `CLAUDE.md`, `game/core/GameService.gd`, `LocalService.gd`) chỉ sửa đúng chỗ nêu tên, đọc lại ngay trước khi sửa.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `game/core/PuzzleRules.gd`, `game/core/puzzles/KhoaSo.gd`, `CanhNhip.gd`, `assets/data/puzzles.json` | sổ đăng ký + 2 luật đầu | M1 |
| `game/core/puzzles/ChuongDa.gd`, `NoiOng.gd` | 2 luật sau | M2 |
| `assets/data/chests.json`, `assets/data/pages.json`, `game/core/actions/ChestActions.gd`, `GameService.gd`/`LocalService.gd` (`now`) | trạng thái hòm, thử đáp án, khóa 60 s, trang bí kíp → mở khóa | M3 |
| `game/puzzle/PuzzleHost.gd`, `game/puzzle/PuzzlePanel.gd`, `KhoaSoScene.gd`, `CanhNhipScene.gd`, `ChuongDaScene.gd`, `NoiOngScene.gd` | UI chơi | M4 |
| `game/cave2/CaveChests.gd`, `SceneRebuilder.gd`, `game/life/Items.gd` (`chia_van_nang`) | hòm và manh mối trong hang, nối vào cảnh | M5 |
| `game/PlayerSkills.gd`/`game/Weapons.gd`/`game/WeaponMeshes.gd`, `CLAUDE.md`, `VerifyGame.gd` | Định thân pháp, Quạt Ba Tiêu, tài liệu, kiểm tra cuối | M6 |

---

### Task M1: PuzzleRules, Khóa số xoay, Khóa ổ canh nhịp

**Files:**
- Create: `game/core/PuzzleRules.gd`, `game/core/puzzles/KhoaSo.gd`, `game/core/puzzles/CanhNhip.gd`, `assets/data/puzzles.json`
- Test: `tests/core/test_puzzles.gd`

**Interfaces:**
- `puzzles.json`:

```json
{
	"version": 1,
	"kinds": {
		"khoa_so": {"name": "Khóa số xoay", "tiers": {
			"thuong": {"digits": 3, "false_clues": 0},
			"tot": {"digits": 4, "false_clues": 1},
			"hiem": {"digits": 5, "false_clues": 2}}},
		"canh_nhip": {"name": "Khóa ổ canh nhịp", "tiers": {
			"thuong": {"pins": 3, "speed": 0.6, "window": 0.16},
			"tot": {"pins": 4, "speed": 0.85, "window": 0.12},
			"hiem": {"pins": 5, "speed": 1.1, "window": 0.09}}},
		"chuong_da": {"name": "Chuông đá nhớ nhịp", "tiers": {
			"thuong": {"bells": 4, "length": 4},
			"tot": {"bells": 5, "length": 6},
			"hiem": {"bells": 6, "length": 8}}},
		"noi_ong": {"name": "Nối ống dẫn nước", "tiers": {
			"thuong": {"size": 4},
			"tot": {"size": 5},
			"hiem": {"size": 6}}}
	}
}
```

- `PuzzleRules` (static): `const KINDS := {"khoa_so": preload(".../KhoaSo.gd"), ...}` (M1 đăng ký 2 loại; M2 thêm 2); `params(kind: String, tier: String) -> Dictionary` (đọc `DataStore.table("puzzles")`, thiếu tier thì lấy tier thấp nhất); `generate(kind, tier, seed_parts: Array) -> Dictionary` (thêm `"kind"`, `"tier"` vào đề); `verify(puzzle: Dictionary, answer) -> bool` (loại không biết → false; đáp án sai kiểu → false, không crash); `kinds() -> Array`.
- Mọi luật: `static func generate(p: Dictionary, rng) -> Dictionary` (rng là `SeededRng.new(seed_parts)`) và `static func verify(puzzle: Dictionary, answer) -> bool`. Đề chứa đủ để UI vẽ **nhưng không chứa lời giải ở dạng UI dễ đọc** khi không cần: lời giải lưu ở khóa `"_solution"`; handler loại bỏ các khóa bắt đầu `_` trước khi gửi đề cho UI.
- **KhoaSo**: đề `{"digits": n, "clues": [{"text": "...", "true": bool}], "_solution": [d0…]}`. Sinh mã n chữ số; mỗi chữ số có một manh mối thật dạng câu (ví dụ "Số con dơi trên vách phía đông", "Số giọt nước rơi giữa hai tiếng chuông") mang `"value"`, cộng `false_clues` manh mối giả gắn nhãn chỗ khác. Manh mối là **dữ liệu** để CaveChests (M5) đặt vật trong phòng (`"prop": "bat"|"drip"|"notch"|"pebble"`, `"count": d`, `"order": i`). `verify`: answer là mảng int độ dài n bằng `_solution`.
- **CanhNhip**: đề `{"pins": n, "speed": s, "window": w, "marks": [t0…], "_targets": [t0…]}` với mỗi `t` ∈ [0.15, 0.85] (vị trí vạch vàng trên thanh chạy qua lại; `marks` là bản công khai để UI vẽ vạch, vì đây là trò khéo tay chứ không phải trò đoán). Answer = mảng float thời điểm dừng (vị trí 0..1) cho từng chốt; `verify` đúng khi mỗi `abs(a[i] - t[i]) <= w`. (Đây là mini-game khéo tay; UI gửi vị trí con trỏ lúc bấm.)

- [ ] **Step 1: Test (đỏ)** — `tests/core/test_puzzles.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const PuzzleRules = preload("res://game/core/PuzzleRules.gd")


func test_deterministic() -> void:
	for kind in ["khoa_so", "canh_nhip"]:
		var a := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var b := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var c := PuzzleRules.generate(kind, "tot", [7, "c1", 1])
		check(a == b, "%s same seed same puzzle" % kind)
		check(a != c, "%s new attempt new puzzle" % kind)


func test_khoa_so() -> void:
	var p := PuzzleRules.generate("khoa_so", "tot", [1, "c2", 0])
	check(int(p.digits) == 4 and p._solution.size() == 4, "4 digits at tot")
	var truth := 0
	for c in p.clues:
		if c["true"]:
			truth += 1
	check(truth == 4 and p.clues.size() == 5, "4 true clues + 1 false")
	check(PuzzleRules.verify(p, p._solution.duplicate()), "solution opens")
	var wrong: Array = p._solution.duplicate()
	wrong[0] = (int(wrong[0]) + 1) % 10
	check(not PuzzleRules.verify(p, wrong), "wrong code")
	check(not PuzzleRules.verify(p, "1234"), "wrong type does not crash")


func test_canh_nhip() -> void:
	var p := PuzzleRules.generate("canh_nhip", "thuong", [3, "c1", 0])
	check(int(p.pins) == 3 and p._targets.size() == 3, "3 pins")
	var near: Array = []
	var far: Array = []
	for t in p._targets:
		near.append(float(t) + float(p.window) * 0.5)
		far.append(float(t) + float(p.window) * 2.0)
	check(PuzzleRules.verify(p, near), "within window")
	check(not PuzzleRules.verify(p, far), "outside window")
	check(not PuzzleRules.verify(p, [0.5]), "too few answers")


func test_harder_tiers() -> void:
	check(int(PuzzleRules.params("khoa_so", "hiem").digits) > int(PuzzleRules.params("khoa_so", "thuong").digits), "hiem longer")
	check(float(PuzzleRules.params("canh_nhip", "hiem").window) < float(PuzzleRules.params("canh_nhip", "thuong").window), "hiem tighter")
	check(not PuzzleRules.verify({"kind": "khong_co"}, []), "unknown kind")
```

- [ ] **Step 2:** chạy `--only=test_puzzles` → lỗi (chưa có file).
- [ ] **Step 3:** viết `puzzles.json`, `PuzzleRules.gd`, `KhoaSo.gd`, `CanhNhip.gd` theo Interfaces. Câu manh mối tiếng Việt, ít nhất 6 mẫu cho KhoaSo (mỗi mẫu một `prop`).
- [ ] **Step 4:** `--only=test_puzzles` → `TESTS PASSED`; `--only=data_store` đạt (thêm kiểm `puzzles.json` vào `DataStore.problems()`: mỗi kind có tier `thuong`); parse check sạch.

---

### Task M2: Chuông đá nhớ nhịp, Nối ống dẫn nước

**Files:**
- Create: `game/core/puzzles/ChuongDa.gd`, `game/core/puzzles/NoiOng.gd`
- Modify: `game/core/PuzzleRules.gd` (đăng ký 2 loại)
- Test: `tests/core/test_puzzles_more.gd`

**Interfaces:**
- **ChuongDa**: đề `{"bells": b, "length": L, "_sequence": [i…]}` (i ∈ 0..b-1, không lặp một chuông ba lần liền). UI phát chuỗi (cần biết chuỗi để phát): handler **gửi** `sequence` cho UI (đây là trò nhớ, không phải bí mật); `verify(answer)` = mảng int bằng `_sequence`. `generate` đặt cả `"sequence"` (bản sao công khai).
- **NoiOng**: lưới `size×size`; mỗi ô là một mảnh ống `{"shape": "I"|"L"|"T"|"X"|"-", "rot": 0..3}`; nguồn ở cạnh trái hàng `src`, đích ở cạnh phải hàng `dst`. Sinh: đi ngẫu nhiên (seeded) một đường từ nguồn tới đích không tự cắt, đặt mảnh đúng hình cho đường, ô còn lại mảnh ngẫu nhiên; rồi xoay ngẫu nhiên mọi ô (lưu `rot` ban đầu). Answer = mảng `size*size` số lần xoay thêm (0..3) cho từng ô; `verify` xoay lưới rồi dò nước từ nguồn (BFS qua các cổng nối khớp hai phía) và đúng khi tới đích. Không cần trùng với lời giải gốc.
  - Cổng của mảnh ở `rot = 0` (bit N=1, E=2, S=4, W=8): `I` = N|S, `L` = N|E, `T` = N|E|S, `X` = 15, `-` = 0 (ô đá, không xoay được ý nghĩa). Xoay 1 lần = theo chiều kim đồng hồ.
- [ ] **Test** `tests/core/test_puzzles_more.gd`: tất định theo seed; ChuongDa: độ dài theo tier, `verify` đúng/sai, không có 3 chuông giống liền nhau; NoiOng: với 30 seed, `verify(p, <lời giải gốc>)` đúng (`generate` lưu `"_solution"` = số xoay đưa về lưới gốc); lưới xoay ngẫu nhiên ban đầu (answer toàn 0) **không** đúng với ít nhất 28/30 seed (sinh lại nếu đề bắt đầu đã thông); answer sai độ dài → false.
- [ ] Kiểm tra: `--only=test_puzzles` (cả hai file) đạt, parse check sạch.

---

### Task M3: Hòm, trang bí kíp, handler

**Files:**
- Create: `assets/data/chests.json`, `assets/data/pages.json`, `game/core/actions/ChestActions.gd`
- Modify: `game/core/GameService.gd` (thêm `var now: Callable = func() -> int: return int(Time.get_unix_time_from_system())`), `game/core/DataStore.gd` (kiểm 2 bảng mới), `game/core/CONTRACTS.md` (mục ChestActions), `SceneRebuilder.gd` (`_setup_combat`: `ChestActions.register(service)` cạnh các register khác)
- Test: `tests/core/test_chest_actions.gd`

**Interfaces:**
- `chests.json` `{"version": 1, "lock_seconds": 60, "chests": {"c1": {"puzzle": "chuong_da", "tier": "thuong"}, "c2": {"puzzle": "khoa_so", "tier": "tot"}, "c3": {"puzzle": "noi_ong", "tier": "tot"}, "c4": {"puzzle": "canh_nhip", "tier": "thuong"}, "c5": {"puzzle": "noi_ong", "tier": "hiem"}}}` (tier trùng `anchors.chests[].tier` trong meta; DataStore kiểm id có trong `floor1_meta.json` nếu đọc được).
- `pages.json` `{"version": 1, "pages": {"dinh_than": {"name": "Định thân pháp", "need": 3, "unlock": "skill_dinh_than"}, "quat_ba_tieu": {"name": "Quạt Ba Tiêu", "need": 1, "unlock": "weapon_quat_ba_tieu"}}}`.
- Actions:
  - `chest_puzzle` `{id}` → `{ok, puzzle}` (đề sinh từ `[profile/seed, id, attempt]`, đã bỏ khóa `_`), lỗi `bad_chest` / `opened` / `locked` (kèm `"wait": giây còn lại`). Không có events.
  - `chest_try` `{id, answer}`: sinh lại đề từ state, `PuzzleRules.verify`. Đúng → events: `put profile/flags/chests/<id>` `{opened: true, attempt, locked_until: 0}` + `LootRules.roll_for(svc, "cave_chest", id)` với **tier của hòm** (thêm tham số `tier_override` cho `roll_for`: nếu cho thì dùng tier đó thay vì tier quay; pity vẫn nâng lên `hiem` khi tới ngưỡng) + toast tên từng đồ ("Nhận: 2 × Đá màu", với trang: "Nhặt được một trang Định thân pháp (2/3)") + (nếu trang đủ `need` sau lượt này) `Events.unlock(unlock_id)` và toast "Lĩnh hội Định thân pháp!". Sai → `put` `{opened: false, attempt: attempt + 1, locked_until: now + lock_seconds}`, `ok: false`, `error: "wrong"` — **lỗi nhưng vẫn ghi state**: LocalService hiện chỉ áp events khi ok; thêm quy ước: handler trả `{"ok": false, "error": ..., "events": [...], "apply": true}` và LocalService áp events khi `apply == true` (sửa `request_now` đúng một chỗ, có test).
  - `chest_key` `{id}`: hòm tier `thuong`/`tot`, người chơi có item `chia_van_nang` → spend item + mở như giải đúng; tier cao hơn → `error: "key_too_weak"`.
- [ ] **Test** `tests/core/test_chest_actions.gd` (LocalService + CoreState + Inventory, `s.now = func() -> int: return fake_time`): đề giống nhau giữa hai lần `chest_puzzle`; `chest_try` với `_solution` lấy từ `PuzzleRules.generate` cùng seed → mở, có thưởng, lần hai `opened`; sai → `wrong`, `chest_puzzle` trả `locked` với `wait` ≤ 60, sau khi tăng giờ 61 s thì đề mới khác đề cũ; đáp án giả trong params (`solution`, `opened`) bị bỏ qua; `chest_key` trên hòm `hiem` → `key_too_weak`, trên hòm `tot` có chìa → mở và mất chìa; trang: đặt `profile/pages/dinh_than` = 2, mở hòm được 1 trang → có `unlock skill_dinh_than` trong `profile/unlocks`.
- [ ] Kiểm tra: `--only=chest`, `--only=loot`, `--only=service`, parse check sạch.

---

### Task M4: PuzzleHost và 4 cảnh chơi

**Files:**
- Create: `game/puzzle/PuzzleHost.gd`, `game/puzzle/PuzzlePanel.gd` (khung chung: tiêu đề, độ hiếm, nút "Bỏ", vùng nội dung, dòng trạng thái), `game/puzzle/KhoaSoScene.gd`, `CanhNhipScene.gd`, `ChuongDaScene.gd`, `NoiOngScene.gd`
- Test: `tests/test_puzzle_scenes.gd`

**Interfaces:**
- Mỗi cảnh: `extends Control`; `signal submitted(answer)`, `signal cancelled`; `func setup(puzzle: Dictionary) -> void`; `func demo_answer(solution) -> void` (chỉ cho test: điền đáp án rồi phát `submitted`).
  - KhoaSo: n bánh số (lăn chuột / ↑↓ đổi số, ←→ đổi bánh, Enter thử); hiển thị "Manh mối ở trong phòng" — **không** in manh mối (chúng là vật trong hang).
  - CanhNhip: thanh ngang, kim chạy qua lại với `speed`, vạch vàng ở mục tiêu chốt hiện tại (vẽ từ `marks`). Space/click để dừng; mỗi chốt sai thì rung và làm lại chốt đó (không gửi); đủ chốt thì gửi mảng vị trí.
  - ChuongDa: b chuông đá (nút tròn, màu và âm khác nhau: dùng `game.audio` nếu có, không thì chỉ sáng); phát chuỗi 0.6 s/nốt; người chơi bấm lại; bấm sai thì báo và cho nghe lại (chưa gửi); đủ thì gửi.
  - NoiOng: lưới ô vuông vẽ bằng `_draw()`; click xoay; nước (màu xanh ngọc) tô các ô đã thông từ nguồn theo thời gian thực (dùng lại hàm dò của `NoiOng.gd`); nút "Mở van" gửi số lần xoay.
- `PuzzleHost` (Node): `func open(game, chest_id: String) -> void` (coroutine: `await service.request("chest_puzzle", {id})`; lỗi `locked` → toast "Hòm đang khóa, chờ %d giây"; tạo PuzzlePanel + cảnh theo `puzzle.kind`; tạm dừng game; `submitted` → `await service.request("chest_try", {id, answer})`; đúng → đóng, phát signal `opened(chest_id)`; sai → toast "Sai rồi! Hòm khóa lại 60 giây." và đóng; `cancelled` → đóng, không phạt).
- [ ] **Test** `tests/test_puzzle_scenes.gd`: với mỗi loại, `setup(PuzzleRules.generate(...))` không lỗi trong cây (add_child vào root của test), `demo_answer(_solution)` phát `submitted` với đáp án mà `PuzzleRules.verify` chấp nhận; NoiOng: sau `demo_answer`, ô đích được tô nước.
- [ ] Kiểm tra: `--only=puzzle`, parse check; chụp 4 cảnh (script chụp nhỏ `tools/CapturePuzzles.gd` dựng từng cảnh trên nền xám và lưu `artifacts/puzzle/<kind>.png`, GPU lock) và xem ảnh: chữ đọc được, không tràn.

---

### Task M5: Hòm và manh mối trong hang

**Files:**
- Create: `game/cave2/CaveChests.gd`
- Modify: `SceneRebuilder.gd` (tạo `cave_chests` sau `secret_cave` trong `_cave_setup`, `register_interactable`), `game/life/Items.gd` (`chia_van_nang`: "Chìa vạn năng", stack 3, price 150, kind "tool", desc "Mở ngay một hòm Thường hoặc Tốt."; bán ở tiệm tạp hóa làng qua `Shops.gd` DEFS nếu tiệm có danh sách `sells`), `SaveGame.gd` (không cần: trạng thái hòm ở core)
- Test: `tests/cave2/test_cave_chests.gd`

**Interfaces:**
- `CaveChests` (Node3D): `setup(g) -> Node3D`: với mỗi `anchors.chests` trong meta, dựng hòm bằng `game.treasure._build_chest(pos, facing)` (facing về tâm phòng: `meta.rooms` là **mảng** `{id, c: [x, z], ...}`, tìm phòng theo `id` = `anchors.chests[].room`, tâm = `Vector3(c[0], sàn, c[1])` với sàn = `secret_cave.floor_at(c[0], c[1])`; lưng hòm quay vào vách), gắn khóa đồng nhỏ phát sáng theo màu độ hiếm (`DataStore.table("rarity")`); hòm đã mở (`profile/flags/chests/<id>/opened`) thì nắp mở sẵn, không khóa.
  - Manh mối KhoaSo (c2): đọc đề qua `service.request_now("chest_puzzle", {id})` **không**: đề không chứa `value`. Thay vào đó CaveChests gọi `PuzzleRules.generate` cục bộ với cùng seed parts `[profile/seed, id, attempt]` để đặt vật trong phòng (đây là hiển thị; handler vẫn tự kiểm). Mỗi manh mối thật đặt `count` vật theo `prop` (dơi treo = hình nêm tối nhỏ, giọt nước = hạt sáng rơi theo nhịp, vết khắc = vạch trên đá, sỏi trắng = cục tròn), kèm số thứ tự khắc mờ (La Mã I–V) để biết thứ tự chữ số; manh mối giả đặt ở phòng khác. Khi `attempt` đổi (sai), dựng lại manh mối.
  - `prompt()`: "E · Mở khóa hòm (<tên mini-game>)" trong 2 m; hòm khóa: "Hòm đang khóa (<n> giây)"; có Chìa vạn năng và hòm thuong/tot: thêm " · F · Dùng Chìa vạn năng".
  - `interact()` (đồng bộ): gọi `game.puzzle_host.open(game, id)` kiểu bắn rồi quên; `opened` → `treasure.open_chest`-kiểu animate nắp (dùng lại logic nắp của Treasure: hàm tách `animate_lid(chest_node)` nếu cần, sửa Treasure.gd tối thiểu) + `game.fx` burst + sfx `chest_open`.
- [ ] Test: với FakeGame chứa service thật + meta thật, `CaveChests` tạo đúng 5 hòm ở đúng tọa độ neo (sai số < 0.05); hòm đã mở trong state thì nắp mở; manh mối c2 có số vật = tổng chữ số của mã (không tính giả).
- [ ] Kiểm tra: toàn bộ unit test; parse check; chụp trong hang (dùng `tools/CaptureSecretCave.gd` thêm các shot trước hòm c1, c2, c5 và một shot đang mở PuzzlePanel; GPU lock) rồi xem ảnh.

---

### Task M6: Định thân pháp, Quạt Ba Tiêu, tài liệu, kiểm tra

**Files:**
- Modify: `game/PlayerSkills.gd` (Định thân pháp), `game/Weapons.gd` + `game/WeaponMeshes.gd` (Quạt Ba Tiêu), `game/Combat.gd` (chỉ hàm xử lý trúng đòn cho `quat_ba_tieu`), `CLAUDE.md`, `VerifyGame.gd`
- Test: `tests/test_dinh_than.gd`

**Interfaces:**
- Định thân pháp: có khi `"skill_dinh_than" in core.data.profile.unlocks`; phím **G**; tốn 30 thể lực, hồi 20 s; kẻ gian gần nhất trong 8 m trước mặt: `enemy.stun()` rồi `enemy.tie()` ngay (bỏ qua bước choáng), hiệu ứng vòng chữ vàng quanh chân (`game.fx.ring` màu vàng) và chữ "ĐỨNG IM!" (dùng hệ chữ tượng thanh nếu kế hoạch 5 đã có, không thì Label3D 1.2 s). Không tác dụng với dân làng/bạn bè/vật nuôi (dùng hàm lọc của kế hoạch 5).
- Quạt Ba Tiêu: vũ khí cận chiến mới `quat_ba_tieu` (có khi `"weapon_quat_ba_tieu"` mở khóa; tự vào túi đồ khi mở khóa), mesh quạt lá chuối lớn (WeaponMeshes); đòn quạt: nón 70°, 6 m; kẻ gian/động vật trúng bị hất lên cao 6 m và rơi xuống sau 1.6 s (nội suy parabol, không vật lý), khi rơi thì `stun()`; hiệu ứng lốc xoáy (hạt lá + bụi, `game.fx`).
- [ ] Test: với FakeGame, kỹ năng khóa khi chưa có unlock; có unlock thì trói kẻ gian gần nhất và bỏ qua dân làng; hồi chiêu chặn lần thứ hai.
- [ ] `CLAUDE.md`: một mục "Cave chests and puzzles (plan 4b)": dữ liệu `puzzles.json`/`chests.json`/`pages.json`, cách thêm một loại mini-game (Rules + Scene + dòng trong `PuzzleRules.KINDS`), khóa 60 s, Chìa vạn năng, G = Định thân pháp.
- [ ] `VerifyGame.gd`: một khối "Cave chests": gọi `chest_try` với lời giải đúng cho c1 và kiểm có thưởng; sai cho c4 thì khóa.
- [ ] Kiểm tra: toàn bộ unit test, parse check; một lượt VerifyGame (GPU lock) và báo kết quả.
