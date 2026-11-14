# Đợt 1 — Bản đồ triển khai (dự án con 1–6)

> **For agentic workers:** mỗi kế hoạch con dùng superpowers:subagent-driven-development hoặc superpowers:executing-plans. Tối đa **3 agent cùng lúc**, mỗi agent một **làn**. Kế hoạch được viết để Sonnet 5.5 làm được: mỗi task có file, giao diện, code, test và điều kiện đạt.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md`

## Quy tắc chung cho mọi agent (bắt buộc)

- Dự án Godot 4.7.2 ở `D:\game`, GDScript có kiểu. **Không phải git repo: không commit.** Xong mỗi task thì chạy parse check và unit test.
- Lệnh:
  - Parse check: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd`. ParseCheck in `failures: 0` ngay cả khi có script lỗi, nên **phải grep thêm `SCRIPT ERROR` và `Parse Error`**; có dòng nào là chưa đạt.
  - Unit test: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tests/run_tests.gd -- --only=<chuỗi trong đường dẫn test>`. Bỏ `--only` để chạy tất cả. Đạt khi dòng cuối là `TESTS PASSED`.
  - Nếu có MCP `godot` thì dùng `parse_check`, `run_tests`, `run_gdscript`, `capture` thay cho lệnh tay.
- Cửa sổ GPU (capture, VerifyGame) luôn có `--position -4000,-4000`, không bao giờ kèm `--headless`. Thoát im lặng mã 127 là driver NVIDIA crash: chạy lại. **Không chạy hai tiến trình GPU cùng lúc.**
- Mỗi làn **chỉ sửa các file liệt kê trong task của mình**. Cần sửa file của làn khác thì dừng lại và báo agent điều phối.
- Test mới đặt trong `tests/core/` (hoặc thư mục con khác của `tests/`), tên `test_*.gd`, kế thừa `res://tests/TestCase.gd`. Runner tự tìm, **không sửa `tests/run_tests.gd`** (trừ Task 0).
- Không dùng `class_name` cho script mới trong `game/core/` (tránh đụng tên toàn cục); nạp bằng `preload("res://game/core/X.gd")`.
- Học sinh và bạn bè trong game là trẻ con. Không máu me. Không có đòn nào tác động lên dân làng.
- Chữ hiển thị cho người chơi bằng tiếng Việt có dấu.

## Thứ tự và làn

```
Kế hoạch 1  Xương sống          Task 0 (1 agent) ─▶ Làn A | Làn B | Làn C ─▶ Task tích hợp (1 agent)
Kế hoạch 2  Kinh tế             ┐
Kế hoạch 4a Hang: hình và bẫy    ├ chạy song song sau kế hoạch 1 (3 làn)
Kế hoạch 5  Chiến đấu tinh nghịch┘
Kế hoạch 3  Nhiệm vụ + trưởng thôn + xe đạp ┐
Kế hoạch 4b Hang: khung mini-game + 4 game + hòm ├ song song sau khi kế hoạch 2 xong (3 làn)
Kế hoạch 5b Hiệu ứng và công an áp giải      ┘
Kế hoạch 6  Kể chuyện + chương 1: 6a Dialogue/Cutscene | 6b Mở đầu, tạo nhân vật, Bà nội, hội bạn | 6c dữ liệu 3 truyền thuyết
```

| Kế hoạch | Làn | Phụ thuộc | Tệp chính (mỗi làn sở hữu riêng) |
|---|---|---|---|
| 1 Xương sống | Task 0 | — | `tests/run_tests.gd`, `game/core/CoreState.gd`, `game/core/SeededRng.gd`, `game/core/CONTRACTS.md` |
| | A | Task 0 | `game/core/Events.gd`, `GameService.gd`, `LocalService.gd`, `game/SaveGame.gd`, `SceneRebuilder.gd` (chỉ khối nối service) |
| | B | Task 0 | `game/core/DataStore.gd`, `assets/data/rarity.json` |
| | C | Task 0 | `game/core/SeasonRules.gd`, `game/core/DailyRules.gd`, `assets/data/seasons.json`, `game/life/GameClock.gd` |
| | Tích hợp | A, B, C | `SceneRebuilder.gd` (mùa trên HUD, lật ngày), `CLAUDE.md` |
| 2 Kinh tế | 1 làn | 1 | `game/core/LootRules.gd`, `PriceRules.gd`, `assets/data/items_meta.json`, `loot_tables.json`, sửa `Shops.gd` giá bán |
| 4a Hang hình và bẫy | 1 làn | 1 | `game/cave2/*` (thư mục mới), `assets/data/cave_rooms.json` |
| 5 Chiến đấu | 1 làn | 1 | `game/core/SubdueRules.gd`, `game/Enemy.gd`, `game/Combat.gd`, `game/EnemyTypes.gd` |
| 3 Nhiệm vụ | 1 làn | 2 | `game/core/QuestRules.gd`, `game/quest/*`, `assets/data/quests/*.json`, `assets/data/hints.json`, `GameHUD.gd` (bỏ danh sách cũ) |
| 4b Mini-game và hòm | 1 làn | 2, 4a | `game/core/PuzzleRules.gd`, `game/puzzle/*`, `assets/data/chests.json`, `puzzles.json` |
| 5b Hiệu ứng, công an | 1 làn | 5 | `game/combat_fx/*`, `game/life/Police.gd` |
| 6 Kể chuyện | 3 làn | 3, 5 | xem kế hoạch 6 |

Kế hoạch 1 được viết chi tiết (file `2026-09-29-plan1-backbone.md`). Các kế hoạch 2–6 được viết chi tiết **sau khi kế hoạch 1 xong**, vì code của chúng gọi API thật của kế hoạch 1. Hợp đồng dưới đây đã chốt để các kế hoạch sau dựa vào.

## Hợp đồng giao diện (chốt từ kế hoạch 1)

```gdscript
# game/core/CoreState.gd       (RefCounted, dữ liệu thuần JSON)
var data: Dictionary                       # xem CONTRACTS.md cho cấu trúc
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void      # tự nâng version và bù khóa thiếu
func get_at(path: String, fallback = null) # "profile/materials/tre"
func set_at(path: String, value) -> void
func add_int(path: String, delta: int) -> int

# game/core/Events.gd          (static)
static func grant(kind: String, id: String, n: int) -> Dictionary   # kind: xu|item|material|page|stamp|xp
static func spend(kind: String, id: String, n: int) -> Dictionary
static func unlock(id: String) -> Dictionary
static func flag(id: String, value) -> Dictionary
static func toast(text: String) -> Dictionary
static func custom(type: String, payload: Dictionary) -> Dictionary

# game/core/GameService.gd / LocalService.gd
signal events_emitted(events: Array)
func register(action: String, handler: Callable) -> void   # handler(service, params: Dictionary) -> Dictionary {ok, events, error}
func request_now(action: String, params := {}) -> Dictionary # đồng bộ (Local, test)
func request(action: String, params := {}) -> Dictionary     # UI luôn gọi bằng: var r = await service.request(...)
func can_afford(kind: String, id: String, n: int) -> bool
var state        # CoreState
var inventory    # game/life/Inventory.gd hoặc null
var on_xp: Callable   # (amount: int, reason: String)
var today: Callable   # () -> int  (ngày thật)

# game/core/SeededRng.gd       (static)
static func fnv1a(s: String) -> int
static func seed_of(parts: Array) -> int
static func rng(parts: Array) -> RandomNumberGenerator
static func pick_weighted(r: RandomNumberGenerator, weights: Array) -> int

# game/core/DataStore.gd       (static)
static func table(name: String) -> Dictionary     # "rarity" -> res://assets/data/rarity.json
static func clear_cache() -> void
static func problems() -> Array[String]           # kiểm tra toàn bộ dữ liệu

# game/core/SeasonRules.gd     (static)
static func info(cfg: Dictionary, real_day: int) -> Dictionary
# {index, cycle, id, name, day, length, festival, market, full_moon, storm, weather}

# game/core/DailyRules.gd      (static, thao tác trên state.data["daily"])
static func roll(daily: Dictionary, today: int) -> bool
static func used(daily: Dictionary, key: String) -> int
static func try_consume(daily: Dictionary, today: int, key: String, cap: int, n := 1) -> bool
```

## Kế hoạch chi tiết (cập nhật 2026-09-30)

| Kế hoạch | File | Trạng thái |
|---|---|---|
| 1 Xương sống | `2026-09-29-plan1-backbone.md` | xong, đã review |
| 2 Kinh tế | `2026-09-30-plan2-economy.md` | xong, đã review |
| 4a Hang: hình và bẫy | `2026-09-30-plan4a-secret-cave.md` | xong, đã review |
| 5 Chiến đấu tinh nghịch | `2026-09-30-plan5-playful-combat.md` | xong, đã review |
| 3 Nhiệm vụ, trưởng thôn, xe đạp | `2026-09-30-plan3-quests.md` | xong, đã review |
| 4b Mini-game và hòm | `2026-09-30-plan4b-puzzles-chests.md` | xong, đã review |
| 5b Công an đi Minsk, đòn kết | `2026-09-30-plan5b-police-vfx.md` | xong, đã review |
| 6 Kể chuyện, chương 1 | `2026-09-30-plan6-story.md` | đang làm |
