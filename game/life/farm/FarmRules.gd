extends RefCounted
# Pure farming rules (spec 3c task 1): tile lifecycle, growth integration,
# action preconditions/mutations and harvest yield rolls. No scene nodes;
# time is passed in (unix seconds) and randomness comes from a passed-in
# RandomNumberGenerator, so this stays deterministic and offline-safe.

# id -> {seed, grow_s, bed}
const CROPS := {
	"rau_muong": {"seed": "hat_rau_muong", "grow_s": 7200, "bed": "bed"},
	"cai": {"seed": "hat_cai", "grow_s": 10800, "bed": "bed"},
	"bi_ngo": {"seed": "hat_bi_ngo", "grow_s": 18000, "bed": "bed"},
	"lua": {"seed": "hat_lua", "grow_s": 21600, "bed": "paddy"},
}

const WATER_S := 10800
const DRY_RATE := 0.4


# Tile dict shape: {kind: "bed"|"paddy", state: "wild"|"tilled"|"planted",
# crop: "", planted_unix: 0, water_unix: 0, progress: 0.0, last_unix: 0}


static func _crop_id_for_seed(seed_id: String) -> String:
	for crop_id in CROPS:
		var def: Dictionary = CROPS[crop_id]
		if def.seed == seed_id:
			return crop_id
	return ""


# Integrates progress from tile.last_unix to now, split exactly at the
# water-expiry boundary (last_unix .. water_unix + WATER_S at full rate,
# the rest at DRY_RATE). Clamps to 1.0 and updates last_unix.
static func advance(tile: Dictionary, now_unix: int) -> void:
	if tile.state != "planted":
		tile.last_unix = now_unix
		return
	var crop_id: String = tile.crop
	if not CROPS.has(crop_id):
		tile.last_unix = now_unix
		return
	var grow_s: int = CROPS[crop_id].grow_s
	var start: int = tile.last_unix
	var end: int = now_unix
	if end <= start:
		tile.last_unix = now_unix
		return
	var wet_until: int = tile.water_unix + WATER_S
	var progress: float = tile.progress
	if start < wet_until:
		var wet_end: int = mini(end, wet_until)
		var wet_span: int = wet_end - start
		if wet_span > 0:
			progress += float(wet_span) / float(grow_s)
	if end > wet_until:
		var dry_start: int = maxi(start, wet_until)
		var dry_span: int = end - dry_start
		if dry_span > 0:
			progress += (float(dry_span) / float(grow_s)) * DRY_RATE
	tile.progress = clampf(progress, 0.0, 1.0)
	tile.last_unix = now_unix


static func stage(tile: Dictionary) -> int:
	var p: float = tile.progress
	if p < 0.25:
		return 0
	if p < 0.6:
		return 1
	if p < 1.0:
		return 2
	return 3


static func can(tile: Dictionary, action: String, item_or_tool: String) -> bool:
	match action:
		"hoe":
			return tile.state == "wild" and item_or_tool == "cuoc"
		"plant":
			if tile.state != "tilled":
				return false
			var crop_id: String = _crop_id_for_seed(item_or_tool)
			if crop_id == "":
				return false
			return CROPS[crop_id].bed == tile.kind
		"water":
			return tile.state == "planted" and stage(tile) < 3 and item_or_tool == "binh_tuoi"
		"harvest":
			return tile.state == "planted" and stage(tile) == 3
	return false


static func apply(tile: Dictionary, action: String, id: String, now_unix: int) -> Dictionary:
	advance(tile, now_unix)
	if not can(tile, action, id):
		return {"ok": false, "msg": "Không thể làm việc này."}
	match action:
		"hoe":
			tile.state = "tilled"
			return {"ok": true, "msg": "Đã cuốc đất."}
		"plant":
			var crop_id: String = _crop_id_for_seed(id)
			tile.state = "planted"
			tile.crop = crop_id
			tile.planted_unix = now_unix
			tile.water_unix = 0
			tile.progress = 0.0
			tile.last_unix = now_unix
			return {"ok": true, "msg": "Đã gieo hạt."}
		"water":
			tile.water_unix = now_unix
			return {"ok": true, "msg": "Đã tưới nước."}
		"harvest":
			tile.state = "tilled"
			tile.crop = ""
			tile.planted_unix = 0
			tile.water_unix = 0
			tile.progress = 0.0
			tile.last_unix = now_unix
			return {"ok": true, "msg": "Đã thu hoạch."}
	return {"ok": false, "msg": "Hành động không hợp lệ."}


static func harvest_yield(rng: RandomNumberGenerator) -> Dictionary:
	return {
		"count": rng.randi_range(2, 4),
		"seed_back": rng.randf() < 0.25,
	}
