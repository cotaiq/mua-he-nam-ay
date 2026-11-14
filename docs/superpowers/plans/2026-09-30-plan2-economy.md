# Kế hoạch 2: Kinh tế (giá, bán giảm dần, loot và bảo hiểm, tiền qua GameService)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Đưa mua bán, tiền tiêu vặt, rương báu và vật liệu qua GameService; giá ổn định giữa các máy (không dùng `hash()`); bán cùng một món trong ngày giảm dần; bảng loot có độ hiếm và bảo hiểm cho các hòm của kế hoạch 4b.

**Architecture:** Luật thuần mới trong `game/core/` (PriceRules, LootRules) và các "action" đăng ký handler vào `game.service` (`game/core/actions/*.gd`). UI (ShopPanel, Home, Treasure) gửi `await game.service.request(...)`. Số liệu nằm trong `assets/data/economy.json`, `loot_tables.json`, `materials.json`.

**Tech Stack:** Godot 4.7.2 GDScript, test headless.

**Spec:** `docs/superpowers/specs/2026-09-29-gameplay-design.md` §4 (kinh tế), §2 (một cổng, seed). Hợp đồng lõi: `game/core/CONTRACTS.md`.

## Global Constraints

- Không phải git repo: **không commit**. Mỗi task kết thúc bằng parse check và unit test.
- Parse check: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tools/ParseCheck.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|PARSE CHECK"`; đạt khi chỉ có dòng `PARSE CHECK done`.
- Unit test: `C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path D:/game --script res://tests/run_tests.gd -- --only=<chuỗi>`; đạt khi dòng cuối `TESTS PASSED`.
- **Handler thuần** (CONTRACTS.md): đọc state, trả events; không gọi `set_at`/`add_int`/`inventory.*`/`randi()`; mọi thay đổi là `Events.grant/spend/add/put`. Đường ghi được phép: `quests/`, `story/`, `daily/counters/`, `profile/pity/`, `season/claimed/`, `profile/flags/`, `profile/reputation`.
- **Hàm có `await` là coroutine**: Godot 4.7 báo lỗi parse nếu gọi nó không có `await`. Mọi nơi gọi phải thêm `await`. Test gọi được bằng `await` trong hàm test (LocalService trả ngay nên test vẫn chạy tuần tự).
- Ngày của kinh tế là `service.day()` (ngày bắt đầu 6:00, `GameClock.core_day_index()`); không dùng `hash()` mà dùng `SeededRng`.
- Script mới trong `game/core/` không dùng `class_name`.
- Chữ cho người chơi bằng tiếng Việt có dấu.
- Làn này chạy song song với kế hoạch 4a (hang) và 5 (chiến đấu). **Chỉ sửa file liệt kê trong task.** `SceneRebuilder.gd` chỉ được sửa đúng chỗ nêu tên; đọc lại file ngay trước khi sửa vì làn khác cũng có thể sửa chỗ khác.

## Cấu trúc file

| File | Trách nhiệm | Task |
|---|---|---|
| `assets/data/economy.json` | tỉ lệ bán, dải giá theo ngày, giảm dần, trần ngày, tiền tiêu vặt, độ hiếm từng món | E1 |
| `game/core/PriceRules.gd` | giá mua, giá bán từng đơn vị có giảm dần, tổng tiền bán n món | E1 |
| `game/life/Prices.gd` | giữ API cũ, chuyển sang PriceRules | E1 |
| `game/life/Items.gd` | hạ giá nanh sói 150 → 60, da sói 250 → 90 | E1 |
| `game/core/actions/ShopActions.gd` | handler `shop_buy`, `shop_sell` | E2 |
| `game/life/ShopPanel.gd` | mua bán qua service | E2 |
| `game/core/LootRules.gd`, `assets/data/loot_tables.json` | quay loot theo độ hiếm, bảo hiểm | E3 |
| `game/core/actions/HomeActions.gd` | handler `pocket_money`, `mailbox_claim` | E4 |
| `game/core/actions/TreasureActions.gd` | handler `treasure_open` | E4 |
| `game/life/Home.gd`, `game/mountain/Treasure.gd` | gọi service | E4 |
| `assets/data/materials.json`, `game/life/BagPage.gd`, `SceneRebuilder.gd` (`_on_core_events`, `_setup_combat` khối service) | tên vật liệu, trang túi, đăng ký action | E5 |

---

### Task E1: Bảng kinh tế, PriceRules, giá ổn định

**Files:**
- Create: `assets/data/economy.json`, `game/core/PriceRules.gd`
- Modify: `game/life/Prices.gd` (viết lại, giữ tên hàm), `game/life/Items.gd` (2 giá), `tests/test_wolves.gd` (dòng khẳng định giá nanh/da sói ≥ 80)
- Test: `tests/core/test_price_rules.gd`

**Interfaces:**
- Consumes: `SeededRng.rng(parts)`, `DataStore.table("economy")`, `Items.DATA`.
- Produces: `PriceRules.cfg() -> Dictionary`; `PriceRules.daily_factor(id: String, day: int) -> float`; `PriceRules.buy(id, day, discount := 1.0) -> int`; `PriceRules.sell_unit(id, day, sold_before: int) -> int`; `PriceRules.sell_total(id, day, sold_before: int, n: int) -> int`; `PriceRules.rarity(id) -> String`.

- [ ] **Step 1: `assets/data/economy.json`**

```json
{
	"version": 1,
	"sell_ratio": 0.6,
	"daily_band": 0.1,
	"saturation_step": 0.1,
	"saturation_floor": 0.4,
	"caps": {"board": 3, "pocket": 1, "bounty": 5},
	"pocket_money": 10,
	"rarity": {
		"ca_loc": "tot", "ca_chep": "tot", "linh_chi": "hiem", "lan_rung": "tot",
		"nanh_soi": "hiem", "da_soi": "hiem", "tinh_hon": "tot", "mu_coi": "huyen_thoai",
		"cung": "tot", "kiem_go": "tot", "gay_tam_vong": "tot"
	}
}
```

(Món không có trong `rarity` là `thuong`.)

- [ ] **Step 2: Test (đỏ)** — `tests/core/test_price_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const PriceRules = preload("res://game/core/PriceRules.gd")
const Items = preload("res://game/life/Items.gd")


func test_daily_factor_band_and_stable() -> void:
	for d in 30:
		var f := PriceRules.daily_factor("ca_chep", d)
		check(f >= 0.9 and f <= 1.1, "band (day %d: %s)" % [d, f])
		check(f == PriceRules.daily_factor("ca_chep", d), "stable")
	var differs := false
	for d in 10:
		if PriceRules.daily_factor("ca_chep", d) != PriceRules.daily_factor("ca_chep", d + 1):
			differs = true
	check(differs, "changes from day to day")


func test_buy_and_sell_unit() -> void:
	var b := PriceRules.buy("can_cau", 3)
	check(b >= 40 and b <= 50, "buy near 45 (%d)" % b)
	check(PriceRules.buy("cung", 5, 0.9) < PriceRules.buy("cung", 5), "discount")
	var s := PriceRules.sell_unit("ca_chep", 3, 0)
	check(absi(s - int(round(PriceRules.buy("ca_chep", 3) * 0.6))) <= 1, "sell = 60% of buy (%d)" % s)
	check(PriceRules.buy("khong_co", 1) == 0 and PriceRules.sell_unit("khong_co", 1, 0) == 0, "unknown -> 0")


func test_saturation() -> void:
	var first := PriceRules.sell_unit("ca_chep", 3, 0)
	var fifth := PriceRules.sell_unit("ca_chep", 3, 4)
	check(fifth < first, "falls with each sold")
	var deep := PriceRules.sell_unit("ca_chep", 3, 50)
	check(deep >= int(floor(first * 0.4)) - 1 and deep <= int(ceil(first * 0.4)) + 1, "floor 40%% (%d vs %d)" % [deep, first])
	check(PriceRules.sell_total("ca_chep", 3, 0, 3) == first + PriceRules.sell_unit("ca_chep", 3, 1) + PriceRules.sell_unit("ca_chep", 3, 2), "total = sum of units")
	check(PriceRules.sell_unit("moi_giun", 3, 20) >= 1, "never below 1")


func test_rarity_lookup() -> void:
	check(PriceRules.rarity("linh_chi") == "hiem", "listed")
	check(PriceRules.rarity("ca_ro") == "thuong", "default thuong")


func test_wolf_prices_lowered() -> void:
	check(int(Items.DATA.nanh_soi.price) == 60 and int(Items.DATA.da_soi.price) == 90, "spec §4: wolf items repriced")
```

- [ ] **Step 3: Chạy thấy đỏ** — `--only=price_rules`: FAIL (thiếu PriceRules).

- [ ] **Step 4: `game/core/PriceRules.gd`**

```gdscript
extends RefCounted
# game/core/PriceRules.gd: shop prices (spec §4). Buy = base price x a daily
# factor (±daily_band, seeded per item and day, the same on every machine)
# x the clerk discount. Sell = sell_ratio of that, falling saturation_step for
# every unit of the same item already sold today, never under
# saturation_floor of the first unit, never under 1 xu. Numbers live in
# assets/data/economy.json.

const DataStore = preload("res://game/core/DataStore.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")
const Items = preload("res://game/life/Items.gd")


static func cfg() -> Dictionary:
	return DataStore.table("economy")


static func daily_factor(id: String, day: int) -> float:
	var band := float(cfg().get("daily_band", 0.1))
	return 1.0 - band + SeededRng.rng(["price", id, day]).randf() * band * 2.0


static func _base(id: String) -> float:
	return float(Items.DATA[id].price) if Items.has(id) else 0.0


static func buy(id: String, day: int, discount := 1.0) -> int:
	if not Items.has(id):
		return 0
	return maxi(1, int(round(_base(id) * daily_factor(id, day) * discount)))


static func sell_unit(id: String, day: int, sold_before: int) -> int:
	if not Items.has(id):
		return 0
	var c := cfg()
	var first := _base(id) * daily_factor(id, day) * float(c.get("sell_ratio", 0.6))
	var k := maxf(float(c.get("saturation_floor", 0.4)), 1.0 - float(c.get("saturation_step", 0.1)) * float(maxi(sold_before, 0)))
	return maxi(1, int(round(first * k)))


static func sell_total(id: String, day: int, sold_before: int, n: int) -> int:
	var total := 0
	for i in maxi(n, 0):
		total += sell_unit(id, day, sold_before + i)
	return total


static func rarity(id: String) -> String:
	return str(cfg().get("rarity", {}).get(id, "thuong"))
```

- [ ] **Step 5: Viết lại `game/life/Prices.gd`** (giữ API cho code cũ):

```gdscript
extends RefCounted
# Shop prices (spec A3, now game/core/PriceRules.gd): kept for the callers
# that only need today's first-unit prices.

const PriceRules = preload("res://game/core/PriceRules.gd")
const SELL_RATIO := 0.6


static func daily_factor(id: String, day: int) -> float:
	return PriceRules.daily_factor(id, day)


static func buy(id: String, day: int, discount := 1.0) -> int:
	return PriceRules.buy(id, day, discount)


static func sell(id: String, day: int) -> int:
	return PriceRules.sell_unit(id, day, 0)
```

- [ ] **Step 6: Giá sói** — trong `game/life/Items.gd`, đổi `"price": 150` của `nanh_soi` thành `60` và `"price": 250` của `da_soi` thành `90` (giữ nguyên các trường khác, sửa mô tả "Tạp hóa Cô Lan mua giá cao" / "trả giá rất hời" thành "Tạp hóa Cô Lan mua lại."). Trong `tests/test_wolves.gd` (khối kiểm giá nanh/da sói, khoảng dòng 130–135): bỏ khẳng định "giá > giá linh chi" và đổi `Prices.sell(id, 100) >= 80` thành `Prices.sell(id, 100) >= 30`.

- [ ] **Step 7: Chạy** — `--only=price_rules` → `TESTS PASSED: 5 run`. Rồi `--only=prices`, `--only=wolves`, `--only=shop_panel`, `--only=affinity`, `--only=combat_tuning` đều `TESTS PASSED`. Parse check sạch.

---

### Task E2: Mua bán qua GameService

**Files:**
- Create: `game/core/actions/ShopActions.gd`
- Modify: `game/life/ShopPanel.gd` (`buy`, `sell` và mọi chỗ gọi chúng trong file), `tests/test_shop_panel.gd`, `tests/test_affinity.gd` (dòng gọi `panel.buy`), `VerifyGame.gd` (dòng ~854, ~861 gọi `panel.buy/sell`)
- Test: `tests/core/test_shop_actions.gd`

**Interfaces:**
- Consumes: `PriceRules` (E1), `Shops.DEFS/WORLD/buys_item`, `Items`, `Events`, `DailyRules.used`, `GameService.day()`.
- Produces: `ShopActions.register(service) -> void` đăng ký `"shop_buy"` params `{shop: String (id của Shops), id: String, n: int, discount: float}` và `"shop_sell"` params `{shop, id, n}`. Lỗi: `"no_shop"`, `"not_sold_here"`, `"not_bought_here"`, `"owned"`, `"bad_qty"`, `"not_enough"`, `"bag_full"`; bán tăng `daily/counters/sold/<id>`. `ShopPanel.buy(id, n) -> bool` và `sell(id, n) -> bool` giờ là **coroutine** (gọi bằng `await`).

- [ ] **Step 1: Test (đỏ)** — `tests/core/test_shop_actions.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ShopActions = preload("res://game/core/actions/ShopActions.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const Inventory = preload("res://game/life/Inventory.gd")


func _svc(coins := 500):
	var inv = Inventory.new()
	inv.coins = coins
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 7
	ShopActions.register(s)
	return s


func test_buy() -> void:
	var s = _svc()
	var price := PriceRules.buy("moi_giun", 7)
	var r: Dictionary = await s.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 3, "discount": 1.0})
	check(r.ok, "bought")
	check(s.inventory.count("moi_giun") == 3 and s.inventory.coins == 500 - price * 3, "paid %d" % (price * 3))


func test_buy_refusals() -> void:
	var s = _svc(0)
	check((await s.request("shop_buy", {"shop": "tap_hoa", "id": "cung", "n": 1})).error == "cannot_afford", "no money")
	var s2 = _svc()
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "lua", "n": 1})).error == "not_sold_here", "not in sells")
	check((await s2.request("shop_buy", {"shop": "nope", "id": "lua", "n": 1})).error == "no_shop", "unknown shop")
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 0})).error == "bad_qty", "zero qty")
	s2.inventory.add("can_cau", 1)
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 1})).error == "owned", "tool owned")
	var s3 = _svc()
	s3.inventory.max_slots = 0
	check((await s3.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 1})).error == "bag_full", "bag full")
	check(s3.inventory.coins == 500, "nothing paid")


func test_sell_saturates_through_the_day() -> void:
	var s = _svc(0)
	s.inventory.add("ca_chep", 5)
	var r1: Dictionary = await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 2})
	check(r1.ok and s.inventory.coins == PriceRules.sell_total("ca_chep", 7, 0, 2), "first two")
	var before: int = s.inventory.coins
	await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 1})
	check(s.inventory.coins - before == PriceRules.sell_unit("ca_chep", 7, 2), "third at the lower price")
	s.today = func() -> int: return 8
	before = s.inventory.coins
	await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 1})
	check(s.inventory.coins - before == PriceRules.sell_unit("ca_chep", 8, 0), "new day resets")


func test_sell_refusals() -> void:
	var s = _svc()
	s.inventory.add("lua", 2)
	check((await s.request("shop_sell", {"shop": "tap_hoa", "id": "lua", "n": 1})).error == "not_bought_here", "tap hoa does not buy rice")
	check((await s.request("shop_sell", {"shop": "nong_san", "id": "lua", "n": 3})).error == "not_enough", "only 2 held")
```

- [ ] **Step 2: Chạy thấy đỏ** — `--only=shop_actions`: FAIL.

- [ ] **Step 3: `game/core/actions/ShopActions.gd`**

```gdscript
extends RefCounted
# game/core/actions/ShopActions.gd: buying and selling at the village counters
# and the city stalls (spec §4) as GameService handlers. Prices: PriceRules;
# every unit of the same item sold today pays a little less
# (daily/counters/sold/<id>).

const Events = preload("res://game/core/Events.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const Shops = preload("res://game/life/Shops.gd")
const Items = preload("res://game/life/Items.gd")


static func register(service) -> void:
	service.register("shop_buy", _buy)
	service.register("shop_sell", _sell)


static func shop(id: String) -> Dictionary:
	for d in Shops.DEFS + Shops.WORLD:
		if str(d.id) == id:
			return d
	return {}


static func _fits(inv, id: String, n: int) -> bool:
	if inv == null:
		return true
	var room := 0
	var stack := int(Items.DATA[id].stack)
	for s in inv.slots():
		if s.id == id:
			room += stack - int(s.n)
	room += (int(inv.max_slots) - inv.slots().size()) * stack
	return room >= n


static func _buy(svc, p: Dictionary) -> Dictionary:
	var def := shop(str(p.get("shop", "")))
	var id := str(p.get("id", ""))
	var n := int(p.get("n", 0))
	if def.is_empty():
		return {"ok": false, "error": "no_shop"}
	if n <= 0:
		return {"ok": false, "error": "bad_qty"}
	if not Items.has(id) or not (id in def.sells):
		return {"ok": false, "error": "not_sold_here"}
	if str(Items.DATA[id].kind) == "tool" and svc.inventory != null and svc.inventory.count(id) > 0:
		return {"ok": false, "error": "owned"}
	if not _fits(svc.inventory, id, n):
		return {"ok": false, "error": "bag_full"}
	var discount := clampf(float(p.get("discount", 1.0)), 0.5, 1.0)
	var total := PriceRules.buy(id, svc.day(), discount) * n
	return {"ok": true, "events": [Events.spend("xu", "", total), Events.grant("item", id, n),
		Events.toast("Đã mua %d %s  −%d xu" % [n, Items.name_of(id), total])]}


static func _sell(svc, p: Dictionary) -> Dictionary:
	var def := shop(str(p.get("shop", "")))
	var id := str(p.get("id", ""))
	var n := int(p.get("n", 0))
	if def.is_empty():
		return {"ok": false, "error": "no_shop"}
	if n <= 0:
		return {"ok": false, "error": "bad_qty"}
	if not Shops.buys_item(def, id):
		return {"ok": false, "error": "not_bought_here"}
	if svc.inventory == null or svc.inventory.count(id) < n:
		return {"ok": false, "error": "not_enough"}
	var sold := DailyRules.used(svc.state.data["daily"], "sold/" + id)
	var total := PriceRules.sell_total(id, svc.day(), sold, n)
	return {"ok": true, "events": [Events.spend("item", id, n), Events.grant("xu", "", total),
		Events.add("daily/counters/sold/" + id, n),
		Events.toast("Đã bán %d %s  +%d xu" % [n, Items.name_of(id), total])]}
```

(Lưu ý: `_valid_path` của LocalService chấp nhận `daily/counters/sold/<id>` vì tiền tố `daily/counters/` và `n > 0`.)

- [ ] **Step 4: Chạy lại** — `--only=shop_actions` → `TESTS PASSED: 4 run`.

- [ ] **Step 5: ShopPanel qua service** — trong `game/life/ShopPanel.gd` thay thân `buy()` và `sell()` bằng:

```gdscript
func buy(id: String, n: int) -> bool:
	if game == null or game.get("service") == null:
		return false
	var r: Dictionary = await game.service.request("shop_buy", {"shop": str(def.get("id", "")), "id": id, "n": n, "discount": _discount()})
	if not r.ok:
		_refused(str(r.error), id)
		return false
	refresh()
	return true


func sell(id: String, n: int) -> bool:
	if game == null or game.get("service") == null:
		return false
	var r: Dictionary = await game.service.request("shop_sell", {"shop": str(def.get("id", "")), "id": id, "n": n})
	if not r.ok:
		_refused(str(r.error), id)
		return false
	refresh()
	return true


# Why the counter said no, in words (the success toast comes with the events).
func _refused(error: String, id: String) -> void:
	if not game.has_method("_toast"):
		return
	match error:
		"owned":
			game._toast("Em có %s rồi, không cần mua thêm." % Items.name_of(id))
		"bag_full":
			game._toast("Túi đầy!")
		"cannot_afford":
			game._toast("Không đủ xu.")
```

  Tìm mọi chỗ trong ShopPanel.gd gọi `buy(` hoặc `sell(` (các nút Mua/Bán, `pressed.connect`): nút phải gọi qua hàm lambda có `await`, ví dụ `btn.pressed.connect(func() -> void: await buy(id, qty))`. Không còn dùng `Prices.buy/sell` cho việc trả tiền trong panel; dòng hiển thị giá vẫn dùng `Prices.buy(...)` và thêm giá bán thật: `PriceRules.sell_unit(id, day, DailyRules.used(game.core.data.daily, "sold/" + id))` nếu `game.get("core") != null`.

  Vì toast thành công giờ đến qua sự kiện, `SceneRebuilder._on_core_events` đã hiện `toast`. Không toast thêm trong panel.

- [ ] **Step 6: Sửa test cũ** —
  - `tests/test_shop_panel.gd`: `FakeGame` thêm `var core = CoreState.new()` và `var service` = `LocalService.new().setup(core, inventory)` với `service.today = func() -> int: return 5` và `ShopActions.register(service)`; `service.events_emitted.connect(func(ev): for e in ev: if e.type == "toast": _toast(e.text))` để các kiểm tra toast cũ vẫn chạy. Mọi `panel.buy(...)`/`panel.sell(...)` thành `await panel.buy(...)`/`await panel.sell(...)`. Giá mong đợi: mua dùng `Prices.buy(id, 5)`; bán dùng `PriceRules.sell_total(id, 5, 0, n)`.
  - `tests/test_affinity.gd` dòng ~213: `await panel.buy("cung", 1)`; FakeGame của test đó cần `service` như trên (thêm tương tự).
  - `VerifyGame.gd` dòng ~854, ~861: thêm `await` trước `panel.buy`/`panel.sell`.

- [ ] **Step 7: Kiểm tra** — `--only=shop`, `--only=affinity`, `--only=prices` đều `TESTS PASSED`; parse check sạch.

---

### Task E3: LootRules và bảng loot

**Files:**
- Create: `game/core/LootRules.gd`, `assets/data/loot_tables.json`
- Test: `tests/core/test_loot_rules.gd`

**Interfaces:**
- Consumes: `DataStore.table("loot_tables")`, `DataStore.table("rarity")`, `DataStore.tier_ids()`, `SeededRng`, `Events`.
- Produces: `LootRules.roll(table_id: String, parts: Array, pity: int) -> Dictionary` trả `{"tier": String, "grants": Array[{kind, id, n}], "pity": int}` (pity mới: 0 nếu ra từ `min_tier` trở lên, không thì cũ + 1); `LootRules.events(table_id: String, result: Dictionary) -> Array` (các `Events.grant` + `Events.put("profile/pity/<table_id>", result.pity)`); `LootRules.tier_rank(tier: String) -> int`.

- [ ] **Step 1: `assets/data/loot_tables.json`**

```json
{
	"version": 1,
	"tables": {
		"cave_chest": {
			"tiers": {
				"thuong": [{"kind": "xu", "id": "", "min": 20, "max": 40}, {"kind": "material", "id": "da_mau", "min": 1, "max": 2}],
				"tot": [{"kind": "xu", "id": "", "min": 40, "max": 70}, {"kind": "material", "id": "day_thung", "min": 1, "max": 2}, {"kind": "item", "id": "keo_lac", "min": 2, "max": 3}],
				"hiem": [{"kind": "xu", "id": "", "min": 70, "max": 120}, {"kind": "material", "id": "ngoc_hang", "min": 1, "max": 1}, {"kind": "page", "id": "dinh_than", "min": 1, "max": 1}],
				"quy": [{"kind": "xu", "id": "", "min": 120, "max": 200}, {"kind": "page", "id": "dinh_than", "min": 2, "max": 2}, {"kind": "material", "id": "ngoc_hang", "min": 2, "max": 3}],
				"huyen_thoai": [{"kind": "xu", "id": "", "min": 200, "max": 300}, {"kind": "page", "id": "quat_ba_tieu", "min": 1, "max": 1}]
			}
		}
	}
}
```

- [ ] **Step 2: Test (đỏ)** — `tests/core/test_loot_rules.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const LootRules = preload("res://game/core/LootRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")


func test_deterministic() -> void:
	check(LootRules.roll("cave_chest", ["c", 1, 7], 0) == LootRules.roll("cave_chest", ["c", 1, 7], 0), "same parts, same loot")


func test_grants_come_from_the_tier() -> void:
	var tiers: Dictionary = DataStore.table("loot_tables").tables.cave_chest.tiers
	for i in 50:
		var r := LootRules.roll("cave_chest", ["c", i], 0)
		check(tiers.has(r.tier), "known tier %s" % r.tier)
		for g in r.grants:
			var ok := false
			for e in tiers[r.tier]:
				if e.kind == g.kind and e.id == g.id and g.n >= int(e.min) and g.n <= int(e.max):
					ok = true
			check(ok, "grant %s in its tier" % str(g))


func test_pity_guarantees_the_ninth() -> void:
	# after 8 misses the next roll is at least hiem, whatever the dice say
	for i in 40:
		var r := LootRules.roll("cave_chest", ["pity", i], 8)
		check(LootRules.tier_rank(r.tier) >= LootRules.tier_rank("hiem"), "pity (got %s)" % r.tier)
		check(r.pity == 0, "pity resets")


func test_pity_counts_misses() -> void:
	var seen_miss := false
	for i in 60:
		var r := LootRules.roll("cave_chest", ["m", i], 3)
		if LootRules.tier_rank(r.tier) < LootRules.tier_rank("hiem"):
			seen_miss = true
			check(r.pity == 4, "miss adds one")
		else:
			check(r.pity == 0, "hit resets")
	check(seen_miss, "some misses happen")


func test_events() -> void:
	var r := LootRules.roll("cave_chest", ["e", 1], 2)
	var ev := LootRules.events("cave_chest", r)
	var put := ev.filter(func(e): return e.type == "set")
	check(put.size() == 1 and put[0].path == "profile/pity/cave_chest" and int(put[0].value) == r.pity, "pity written")
	check(ev.filter(func(e): return e.type == "grant").size() == r.grants.size(), "one grant each")
```

- [ ] **Step 3: Chạy thấy đỏ** — `--only=loot_rules`: FAIL.

- [ ] **Step 4: `game/core/LootRules.gd`**

```gdscript
extends RefCounted
# game/core/LootRules.gd: what a chest (or any loot source) gives (spec §4):
# a rarity tier by the weights of assets/data/rarity.json, then each entry of
# that tier in assets/data/loot_tables.json with an amount between min and
# max. Pity: after rarity.pity.after rolls under pity.min_tier the next one is
# at least that tier. Seeded (SeededRng parts), so a server can check it.

const DataStore = preload("res://game/core/DataStore.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")
const Events = preload("res://game/core/Events.gd")


static func tier_rank(tier: String) -> int:
	return DataStore.tier_ids().find(tier)


static func roll(table_id: String, parts: Array, pity: int) -> Dictionary:
	var table: Dictionary = DataStore.table("loot_tables").get("tables", {}).get(table_id, {})
	var tiers_data: Dictionary = table.get("tiers", {})
	var rarity := DataStore.table("rarity")
	var pity_cfg: Dictionary = rarity.get("pity", {})
	var min_rank := tier_rank(str(pity_cfg.get("min_tier", "hiem")))
	var ids: Array[String] = DataStore.tier_ids()
	var weights: Array = []
	var forced := pity >= int(pity_cfg.get("after", 8))
	for t in rarity.get("tiers", []):
		var rank := ids.find(str(t.id))
		var ok := tiers_data.has(str(t.id)) and (not forced or rank >= min_rank)
		weights.append(float(t.weight) if ok else 0.0)
	var r := SeededRng.rng(["loot", table_id] + parts)
	var pick := SeededRng.pick_weighted(r, weights)
	var tier: String = ids[maxi(pick, 0)]
	var grants: Array = []
	for e in tiers_data.get(tier, []):
		grants.append({"kind": str(e.kind), "id": str(e.id), "n": r.randi_range(int(e.min), int(e.max))})
	return {"tier": tier, "grants": grants, "pity": 0 if tier_rank(tier) >= min_rank else pity + 1}


static func events(table_id: String, result: Dictionary) -> Array:
	var out: Array = []
	for g in result.get("grants", []):
		out.append(Events.grant(str(g.kind), str(g.id), int(g.n)))
	out.append(Events.put("profile/pity/" + table_id, int(result.get("pity", 0))))
	return out
```

- [ ] **Step 5: Chạy lại** — `--only=loot_rules` → `TESTS PASSED: 5 run`. Chạy `--only=data_store` (DataStore.problems kiểm mọi JSON). Parse check sạch.

---

### Task E4: Tiền tiêu vặt, hộp thư, rương báu qua service

**Files:**
- Create: `game/core/actions/HomeActions.gd`, `game/core/actions/TreasureActions.gd`
- Modify: `game/life/Home.gd` (`talk_mother`, và chỗ gọi nó ở dòng ~156 thêm `await`), `game/mountain/Treasure.gd` (`open_chest`, chỗ gọi ~445 thêm `await`), `tools/CaptureViews.gd:1468` (thêm `await`), `tests/test_home.gd`, `tests/test_treasure.gd`
- Test: `tests/core/test_home_treasure_actions.gd`

**Interfaces:**
- Consumes: `Events`, `DailyRules`, `PriceRules.cfg()` (economy.json `pocket_money`, `caps.pocket`), `TreasureRules.open(opened, i)`, `Items`.
- Produces: action `"pocket_money"` (params `{}`; lỗi `"already_today"`; grant xu `pocket_money`, add `daily/counters/pocket`); action `"mailbox_claim"` (params `{}`; chuyển được bao nhiêu thì chuyển `profile/mailbox` vào túi: events `grant item` + `put profile/mailbox/<id>` phần còn lại; lỗi `"empty"`); action `"treasure_open"` params `{"i": int, "opened": Array[bool]}` (lỗi `"locked"`; events grant xu + items + xp `30 + 20*i` + `custom("treasure_opened", {i, hint, last})`). `HomeActions.register(service)`, `TreasureActions.register(service)`.

  Ghi chú thiết kế: `profile/mailbox` không nằm trong danh sách ghi được. **Mở rộng `LocalService.WRITABLE` thêm `"profile/mailbox/"`** là việc của task này (một dòng trong `game/core/LocalService.gd`, kèm cập nhật `CONTRACTS.md` danh sách đường ghi).

- [ ] **Step 1: Test (đỏ)** — `tests/core/test_home_treasure_actions.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const HomeActions = preload("res://game/core/actions/HomeActions.gd")
const TreasureActions = preload("res://game/core/actions/TreasureActions.gd")
const Inventory = preload("res://game/life/Inventory.gd")


func _svc():
	var inv = Inventory.new()
	inv.coins = 0
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 3
	HomeActions.register(s)
	TreasureActions.register(s)
	return s


func test_pocket_money_once_per_day() -> void:
	var s = _svc()
	check((await s.request("pocket_money")).ok and s.inventory.coins == 10, "10 xu")
	check((await s.request("pocket_money")).error == "already_today", "once")
	s.today = func() -> int: return 4
	check((await s.request("pocket_money")).ok and s.inventory.coins == 20, "next day")


func test_mailbox_claim() -> void:
	var s = _svc()
	s.state.set_at("profile/mailbox/ca_chep", 15)
	s.inventory.max_slots = 1
	var r: Dictionary = await s.request("mailbox_claim")
	check(r.ok and s.inventory.count("ca_chep") == 10, "fills the bag")
	check(int(s.state.get_at("profile/mailbox/ca_chep")) == 5, "rest stays")
	s.state.set_at("profile/mailbox/ca_chep", 0)
	check((await s.request("mailbox_claim")).error == "empty", "nothing waiting")


func test_treasure() -> void:
	var s = _svc()
	check((await s.request("treasure_open", {"i": 1, "opened": [false, false, false]})).error == "locked", "in order")
	var r: Dictionary = await s.request("treasure_open", {"i": 0, "opened": [false, false, false]})
	check(r.ok and s.inventory.coins == 60, "chest 1 pays 60")
	var custom := r.events.filter(func(e): return e.type == "treasure_opened")
	check(custom.size() == 1 and int(custom[0].i) == 0, "tells the scene")
	check((await s.request("treasure_open", {"i": 0, "opened": [true, false, false]})).error == "locked", "no double pay")
```

- [ ] **Step 2: Chạy thấy đỏ** — `--only=home_treasure`: FAIL.

- [ ] **Step 3: `game/core/actions/HomeActions.gd`**

```gdscript
extends RefCounted
# game/core/actions/HomeActions.gd: Mẹ's pocket money (once per 6:00 day,
# spec §4) and the home mailbox (what a full bag sent home).

const Events = preload("res://game/core/Events.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const Items = preload("res://game/life/Items.gd")


static func register(service) -> void:
	service.register("pocket_money", _pocket)
	service.register("mailbox_claim", _mailbox)


static func _pocket(svc, _p: Dictionary) -> Dictionary:
	var c := PriceRules.cfg()
	var cap := int(c.get("caps", {}).get("pocket", 1))
	if DailyRules.used(svc.state.data["daily"], "pocket") >= cap:
		return {"ok": false, "error": "already_today"}
	return {"ok": true, "events": [Events.grant("xu", "", int(c.get("pocket_money", 10))), Events.add("daily/counters/pocket", 1)]}


static func _mailbox(svc, _p: Dictionary) -> Dictionary:
	var box: Dictionary = svc.state.get_at("profile/mailbox", {})
	var events: Array = []
	for id in box:
		var n := int(box[id])
		if n <= 0 or not Items.has(id):
			continue
		var room := _room(svc.inventory, id)
		var take := mini(n, room)
		if take > 0:
			events.append(Events.grant("item", id, take))
			events.append(Events.put("profile/mailbox/" + id, n - take))
	if events.is_empty():
		return {"ok": false, "error": "empty"}
	return {"ok": true, "events": events}


static func _room(inv, id: String) -> int:
	if inv == null:
		return 0
	var stack := int(Items.DATA[id].stack)
	var room := (int(inv.max_slots) - inv.slots().size()) * stack
	for s in inv.slots():
		if s.id == id:
			room += stack - int(s.n)
	return room
```

- [ ] **Step 4: `game/core/actions/TreasureActions.gd`**

```gdscript
extends RefCounted
# game/core/actions/TreasureActions.gd: opening the three treasure chests
# (game/mountain/Treasure.gd) through the GameService. The chain order and the
# loot stay in TreasureRules; the scene animates on the "treasure_opened" event.

const Events = preload("res://game/core/Events.gd")
const TreasureRules = preload("res://game/life/TreasureRules.gd")


static func register(service) -> void:
	service.register("treasure_open", _open)


static func _open(_svc, p: Dictionary) -> Dictionary:
	var i := int(p.get("i", -1))
	var opened: Array = p.get("opened", [])
	var reward := TreasureRules.open(opened.duplicate(), i)
	if reward.is_empty():
		return {"ok": false, "error": "locked"}
	var events: Array = [Events.grant("xu", "", int(reward.coins))]
	for id in reward.get("items", {}):
		events.append(Events.grant("item", str(id), int(reward.items[id])))
	events.append(Events.grant("xp", "", 30 + 20 * i, "Tìm thấy rương báu"))
	events.append(Events.custom("treasure_opened", {"i": i, "hint": str(reward.get("hint", "")), "last": bool(reward.get("last", false))}))
	return {"ok": true, "events": events}
```

  (Mở `game/life/TreasureRules.gd` kiểm tra `open(opened, i)` trả `{coins, items, hint, last}` và nhận mảng `opened`; nếu nó sửa mảng thì `duplicate()` ở trên giữ an toàn.)

- [ ] **Step 5: Mở rộng đường ghi** — `game/core/LocalService.gd`: thêm `"profile/mailbox/"` vào `WRITABLE`; `game/core/CONTRACTS.md`: thêm vào danh sách đường ghi. Chạy `--only=service_guards` vẫn đạt.

- [ ] **Step 6: Nối Home và Treasure**
  - `Home.talk_mother()` thành coroutine: thay khối trả tiền (so `_mother_last_day`) bằng:

```gdscript
	var line: String
	var paid := false
	if game != null and game.get("service") != null:
		var r: Dictionary = await game.service.request("pocket_money")
		paid = r.ok
	if paid:
		line = "Mẹ cho con 10 xu mua quà sáng."
	else:
		line = MOTHER_LINES[randi() % MOTHER_LINES.size()]
```

    Bỏ biến `_mother_last_day` khỏi logic trả tiền (giữ trong `to_dict/from_dict` để đọc save cũ nhưng không dùng). Dòng ~156 gọi `talk_mother()` thêm `await` (hàm chứa nó cũng thành coroutine; lần ngược lên và thêm `await` ở mọi chỗ gọi cho tới handler input).
  - Khi người chơi nói chuyện với Mẹ, cũng nhận hộp thư: sau khi trả tiền, gọi `var m: Dictionary = await game.service.request("mailbox_claim")`; nếu `m.ok` thì thêm vào `line` một dòng "\nMẹ đưa con mấy thứ để quên ở nhà."
  - `Treasure.open_chest(i)` thành coroutine: thay phần trả tiền (`Rules.open`, `inventory.add_coins`, `give_item`, `award_xp`) bằng `var r: Dictionary = await game.service.request("treasure_open", {"i": i, "opened": opened})`; nếu `not r.ok` trả `{}`; lấy `hint/last` từ sự kiện `treasure_opened` trong `r.events`; đánh dấu `opened[i] = true` rồi chạy tiếp animation nắp, ánh sáng, toast gợi ý và `save_now()` như cũ; trả về dictionary giống trước (`{coins, items, hint, last}` dựng lại từ các sự kiện grant) để caller cũ vẫn dùng được.
  - `tools/CaptureViews.gd:1468`: `await tr.open_chest(i)`.

- [ ] **Step 7: Sửa test cũ** —
  - `tests/test_home.gd`: FakeGame thêm `core` + `service` (LocalService, `today` trả `clock.core_day_index()` nếu fake clock có hàm đó, không thì `clock.real_day_index()`), `HomeActions.register(service)`, và nối `events_emitted` để gọi `inventory` qua LocalService (LocalService tự áp vào inventory nên không cần thêm gì). Mọi `home.talk_mother()` → `await home.talk_mother()`. Ý nghĩa test giữ nguyên: một lần mỗi ngày, đổi chế độ đồng hồ không trả lại.
  - `tests/test_treasure.gd`: FakeGame thêm `core` + `service` + `TreasureActions.register`; `t.open_chest(...)` → `await t.open_chest(...)`. Giữ các kiểm tra 60 xu, không trả hai lần, khóa theo thứ tự.

- [ ] **Step 8: Kiểm tra** — `--only=home`, `--only=treasure`, `--only=home_treasure`, `--only=service` đều `TESTS PASSED`. Parse check sạch.

---

### Task E5: Vật liệu, trang túi, đăng ký action trong game

**Files:**
- Create: `assets/data/materials.json`
- Modify: `SceneRebuilder.gd` (khối service trong `_setup_combat`: đăng ký các action; `_on_core_events`: tên vật liệu), `game/life/BagPage.gd` (mục "Vật liệu"), `game/core/DataStore.gd` (kiểm materials trong `problems()`)
- Test: `tests/core/test_materials.gd`

**Interfaces:**
- Consumes: `DataStore.table("materials")`, `ShopActions/HomeActions/TreasureActions.register`, `game.core.data.profile.materials`.
- Produces: `materials.json` `{version, items: {id: {name, desc, rarity}}}`; `DataStore.material_name(id) -> String` (tên, hoặc id nếu thiếu); `game.service` có sẵn các action của kế hoạch này khi vào game.

- [ ] **Step 1: `assets/data/materials.json`**

```json
{
	"version": 1,
	"items": {
		"tre": {"name": "Tre", "desc": "Cây tre thẳng, dùng dựng chòi và làm cần.", "rarity": "thuong"},
		"go": {"name": "Gỗ", "desc": "Tấm gỗ nhặt ở bờ suối.", "rarity": "thuong"},
		"day_thung": {"name": "Dây thừng", "desc": "Cuộn dây gai chắc.", "rarity": "tot"},
		"sat_vun": {"name": "Sắt vụn", "desc": "Đinh, bản lề, lò xo cũ.", "rarity": "tot"},
		"da_mau": {"name": "Đá màu", "desc": "Viên đá có vân đỏ vàng trong hang.", "rarity": "thuong"},
		"ngoc_hang": {"name": "Ngọc hang", "desc": "Viên đá trong như thủy tinh, sáng lên dưới đèn pin.", "rarity": "hiem"}
	}
}
```

- [ ] **Step 2: Test (đỏ)** — `tests/core/test_materials.gd`:

```gdscript
extends "res://tests/TestCase.gd"

const DataStore = preload("res://game/core/DataStore.gd")


func test_names() -> void:
	DataStore.clear_cache()
	check(DataStore.material_name("ngoc_hang") == "Ngọc hang", "named")
	check(DataStore.material_name("khong_co") == "khong_co", "falls back to the id")


func test_loot_materials_exist() -> void:
	var mats: Dictionary = DataStore.table("materials").items
	for tier in DataStore.table("loot_tables").tables.cave_chest.tiers.values():
		for e in tier:
			if e.kind == "material":
				check(mats.has(e.id), "loot material %s is defined" % e.id)


func test_problems_check_materials() -> void:
	DataStore.clear_cache()
	check(DataStore.problems().is_empty(), "no data problems: %s" % str(DataStore.problems()))
```

- [ ] **Step 3: DataStore** — thêm vào `game/core/DataStore.gd`:

```gdscript
static func material_name(id: String) -> String:
	return str(table("materials").get("items", {}).get(id, {}).get("name", id))
```

  và trong `problems()` trước `return out`:

```gdscript
	for id in table("materials").get("items", {}):
		var m: Dictionary = table("materials").items[id]
		if str(m.get("name", "")) == "" or not (str(m.get("rarity", "")) in TIERS):
			out.append("materials: %s needs a name and a known rarity" % id)
```

- [ ] **Step 4: Đăng ký action khi vào game** — trong `SceneRebuilder._setup_combat()`, ngay sau dòng `service.events_emitted.connect(_on_core_events)`:

```gdscript
	preload("res://game/core/actions/ShopActions.gd").register(service)
	preload("res://game/core/actions/HomeActions.gd").register(service)
	preload("res://game/core/actions/TreasureActions.gd").register(service)
```

  Trong `_on_core_events`, nhánh `"material", "page"`: dùng tên: với `material` là `preload("res://game/core/DataStore.gd").material_name(str(e.id))`; `page` giữ id (tên bí kíp đến ở kế hoạch 5).

- [ ] **Step 5: Trang túi** — đọc `game/life/BagPage.gd`, thêm một mục "Vật liệu" dưới lưới đồ (hoặc ở cuối trang) liệt kê `game.core.data.profile.materials` có số > 0: "Tên × số" (tên từ `DataStore.material_name`), và "Hộp thư ở nhà: N món" nếu `profile.mailbox` còn đồ. Nếu `game.get("core") == null` thì bỏ qua mục này. Không thay đổi cách hiển thị đồ trong túi.

- [ ] **Step 6: Kiểm tra** — `--only=materials`, `--only=data_store` → `TESTS PASSED`. Toàn bộ unit test `TESTS PASSED` (làn khác có thể đang sửa file của họ: nếu một suite của làn khác đỏ, ghi vào báo cáo, không sửa). Parse check sạch. Chạy game off-screen 60 giây (`C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe --position -4000,-4000 --path D:/game -- --fresh`, chạy nền, rồi `taskkill //F //IM Godot_v4.7.2-stable_win64_console.exe`; không kèm `--headless`; thoát 127 là driver crash thì chạy lại một lần; **chỉ chạy khi không có agent nào khác đang chạy game hoặc capture**): log không có `SCRIPT ERROR`.
