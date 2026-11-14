extends RefCounted
# Player vitals, level, XP and skill points. Pure rules, no scene access.

signal changed
signal leveled_up(level: int)
signal died

const MAX_LEVEL := 20
const DIFFICULTY_NAMES := ["Dễ", "Thường", "Khó"]
const ENEMY_DAMAGE := [0.6, 1.0, 1.5]
const ENEMY_HP := [0.7, 1.0, 1.3]
const DEATH_XP_LOSS := [0.0, 0.0, 0.0] # fainting costs no KN (kept so old saves read)

var level := 1
var xp := 0
var points := 0
var hp := 100.0
var stamina := 100.0
var chi := 60.0
# New games start on Thường (feedback 2026-09-27); saves keep their own value.
const DEFAULT_DIFFICULTY := 1
var difficulty := DEFAULT_DIFFICULTY
var dead := false
var since_damage := 99.0
var since_stamina := 99.0
var meditate_chi := 0.0
var meditate_hp := 0.0


func max_hp() -> float:
	return 100.0 + 12.0 * (level - 1)


func max_stamina() -> float:
	return 100.0 + 10.0 * (level - 1)


func max_chi() -> float:
	return 60.0 + 5.0 * (level - 1)


static func xp_to_next(for_level: int) -> int:
	return int(round(60.0 * pow(float(for_level), 1.6)))


# Returns the number of levels gained.
func add_xp(amount: int) -> int:
	if amount <= 0 or level >= MAX_LEVEL:
		return 0
	xp += amount
	var gained := 0
	while level < MAX_LEVEL and xp >= xp_to_next(level):
		xp -= xp_to_next(level)
		level += 1
		points += 2 if level in [5, 10, 15] else 1
		gained += 1
		hp = max_hp()
		stamina = max_stamina()
		chi = max_chi()
		leveled_up.emit(level)
	if level >= MAX_LEVEL:
		xp = 0
	changed.emit()
	return gained


func spend_stamina(amount: float) -> bool:
	if stamina < amount:
		return false
	stamina -= amount
	since_stamina = 0.0
	changed.emit()
	return true


func drain_stamina(rate: float, delta: float) -> bool:
	stamina = maxf(0.0, stamina - rate * delta)
	since_stamina = 0.0
	return stamina > 0.0


func spend_chi(amount: float) -> bool:
	if chi < amount:
		return false
	chi -= amount
	changed.emit()
	return true


func add_chi(amount: float) -> void:
	chi = minf(max_chi(), chi + amount)
	changed.emit()


func heal(amount: float) -> void:
	if not dead:
		hp = minf(max_hp(), hp + amount)
		changed.emit()


func take_damage(amount: float) -> float:
	if dead or amount <= 0.0:
		return 0.0
	var dealt := minf(hp, amount)
	hp -= dealt
	since_damage = 0.0
	if hp <= 0.0:
		hp = 0.0
		dead = true
		died.emit()
	changed.emit()
	return dealt


# Regen tuning (feedback 2026-09-27: "flying for a moment drains all stamina").
const STAMINA_DELAY := 0.6
const STAMINA_EASE := 0.5
const STAMINA_REGEN_STAND := 30.0
const STAMINA_REGEN_WALK := 18.0
const STAMINA_REGEN_AIR := 6.0
const HP_REGEN_DELAY := 4.0


func hp_regen_rate() -> float:
	return 3.0 + 0.3 * float(level)


# Stamina regained per second `since` seconds after the last spend: nothing
# for STAMINA_DELAY, then the rate eases in over STAMINA_EASE seconds.
static func stamina_regen_rate(since: float, walking: bool, airborne: bool) -> float:
	if since <= STAMINA_DELAY:
		return 0.0
	var full := STAMINA_REGEN_AIR if airborne else (STAMINA_REGEN_WALK if walking else STAMINA_REGEN_STAND)
	return full * clampf((since - STAMINA_DELAY) / STAMINA_EASE, 0.0, 1.0)


# airborne: in the air without flapping (a jump, a fall, a tired glide).
func tick(delta: float, walking: bool, meditating: bool, airborne := false) -> void:
	since_damage += delta
	since_stamina += delta
	if dead:
		return
	if since_damage > HP_REGEN_DELAY:
		hp = minf(max_hp(), hp + hp_regen_rate() * delta)
	if meditating:
		hp = minf(max_hp(), hp + meditate_hp * delta)
	var regen := stamina_regen_rate(since_stamina, walking, airborne)
	if regen > 0.0:
		stamina = minf(max_stamina(), stamina + regen * delta)
	chi = minf(max_chi(), chi + (1.5 + (meditate_chi if meditating else 0.0)) * delta)


# Faint penalty: lose part of the XP gathered toward the next level.
func revive() -> void:
	xp -= int(float(xp) * DEATH_XP_LOSS[difficulty])
	dead = false
	hp = max_hp()
	stamina = max_stamina()
	chi = max_chi() * 0.5
	since_damage = 99.0
	changed.emit()


func enemy_damage(base: float) -> float:
	return base * ENEMY_DAMAGE[difficulty]


func enemy_hp(base: float) -> float:
	return base * ENEMY_HP[difficulty]


func to_dict() -> Dictionary:
	return {"level": level, "xp": xp, "points": points, "hp": hp, "stamina": stamina, "chi": chi, "difficulty": difficulty}


func from_dict(d: Dictionary) -> void:
	level = clampi(int(d.get("level", 1)), 1, MAX_LEVEL)
	xp = maxi(0, int(d.get("xp", 0)))
	points = maxi(0, int(d.get("points", 0)))
	difficulty = clampi(int(d.get("difficulty", DEFAULT_DIFFICULTY)), 0, 2)
	hp = clampf(float(d.get("hp", max_hp())), 1.0, max_hp())
	stamina = clampf(float(d.get("stamina", max_stamina())), 0.0, max_stamina())
	chi = clampf(float(d.get("chi", max_chi())), 0.0, max_chi())
	dead = false
	changed.emit()
