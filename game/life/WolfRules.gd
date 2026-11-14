extends RefCounted
# Wave 4, Task 5: the rules of the mountain wolf pack and of Sói đầu đàn,
# the cave's guardian (pure data and maths, headless tested).
#
# Pack: at night two packs of 3-4 wolves live on the mountain slopes, never
# in the village. When one spots the player the pack howls, then circles the
# player 6-8 m out. One wolf at a time lunges from the flank (never from in
# front of the player's eyes) while the others hold the ring. Once half the
# pack is down, the rest flee.
#
# Sói đầu đàn guards Hang Dơi's big chamber day and night. It leap-slams,
# bites in combos and howls for help (2 wolves at most alive at a time).
# Beaten, it stays dead for 3 real days.

const PACK_COUNT := 2
const PACK_MIN := 3
const PACK_MAX := 4
const RING_MIN := 6.0 # m from the player
const RING_MAX := 8.0
const ORBIT_SPEED := 0.32 # rad/s the ring slides round the player
const FLEE_SHARE := 0.5 # the pack flees once this share of it is down
const FRONT_HALF_DEG := 55.0 # a wolf within this of the player's facing doesn't lunge
const FLANK_BEST_DEG := 100.0 # the ideal lunge angle off the player's facing
const HOWL_S := 2.2
const SIGHT := 24.0 # m: a roaming wolf notices the player
const ESCAPE := 48.0 # m: the hunt is off when the player gets this far from every wolf

const ALPHA_RESPAWN_S := 3.0 * 86400.0 # 3 real days
const PACK_RESPAWN_S := 3.0 * 3600.0 # a scattered pack comes back after 3 real hours
const SUMMON_CAP := 2 # wolves the alpha's howl keeps alive at most
const SUMMON_HP_FRAC := 0.8 # the alpha only howls for help once hurt this much
const ALPHA_AGGRO := 20.0 # m, and only while the player is inside the cave
const ALPHA_LEASH := 8.5 # m from the middle of the big chamber

# The village: the mountain zone (RealismMountains.ZONE_R) starts 118 m from
# its centre; wolves keep a wider berth than that.
const VILLAGE_CENTRE := Vector2(-8.0, -25.0)
const VILLAGE_CLEAR_R := 150.0
const MIN_HEIGHT := 5.0 # m: on the slopes, off the valley floor and the rivers
const MAX_SLOPE := 0.7 # tan 35 deg: somewhere a wolf can stand


static func pack_size(seed_value: int) -> int:
	return PACK_MIN + absi(seed_value) % (PACK_MAX - PACK_MIN + 1)


# The ring radius of member idx of count: spread over 6-8 m.
static func ring_radius(idx: int, count: int) -> float:
	if count <= 1:
		return (RING_MIN + RING_MAX) * 0.5
	return RING_MIN + (RING_MAX - RING_MIN) * float(idx % count) / float(count - 1)


static func slot_angle(idx: int, count: int, orbit: float) -> float:
	return orbit + TAU * float(idx) / float(maxi(count, 1))


# Where member idx holds the ring around the player (y left at the player's).
static func slot_point(centre: Vector3, idx: int, count: int, orbit: float) -> Vector3:
	var a := slot_angle(idx, count, orbit)
	var r := ring_radius(idx, count)
	return centre + Vector3(cos(a) * r, 0.0, sin(a) * r)


static func should_flee(total: int, down: int) -> bool:
	return total > 0 and float(down) >= float(total) * FLEE_SHARE - 0.001


# Degrees (0-180) between where the player faces and the wolf.
static func flank_angle(player: Vector3, facing: Vector3, wolf: Vector3) -> float:
	var f := Vector2(facing.x, facing.z)
	var d := Vector2(wolf.x - player.x, wolf.z - player.z)
	if f.length() < 0.001 or d.length() < 0.001:
		return 0.0
	return rad_to_deg(absf(f.angle_to(d)))


# Which wolf lunges next: the ready one nearest the ideal flank angle, never
# one in front of the player unless allow_front (the player kept turning to
# face them for too long). -1 when none may.
static func pick_lunger(player: Vector3, facing: Vector3, wolves: Array, ready: Array, allow_front := false) -> int:
	var best := -1
	var best_score := INF
	for i in wolves.size():
		if i < ready.size() and not bool(ready[i]):
			continue
		var ang := flank_angle(player, facing, wolves[i])
		if ang < FRONT_HALF_DEG and not allow_front:
			continue
		var score := absf(ang - FLANK_BEST_DEG)
		if score < best_score:
			best_score = score
			best = i
	return best


# A pack may stand here: in the mountain zone, well clear of the village,
# up on the slope and not on a cliff.
static func is_mountain_spawn(x: float, z: float, height: float, slope: float, in_zone: bool) -> bool:
	if not in_zone:
		return false
	if Vector2(x, z).distance_to(VILLAGE_CENTRE) < VILLAGE_CLEAR_R:
		return false
	return height >= MIN_HEIGHT and slope <= MAX_SLOPE


# Seconds until a timer set at `since_unix` (-1 = never set) has run `length`.
static func time_left(since_unix: float, now_unix: float, length: float) -> float:
	if since_unix < 0.0:
		return 0.0
	return maxf(0.0, since_unix + length - now_unix)


static func alpha_alive_at(defeated_unix: float, now_unix: float) -> bool:
	return time_left(defeated_unix, now_unix, ALPHA_RESPAWN_S) <= 0.0


static func alpha_back_in(defeated_unix: float, now_unix: float) -> float:
	return time_left(defeated_unix, now_unix, ALPHA_RESPAWN_S)


static func pack_ready(cleared_unix: float, now_unix: float) -> bool:
	return time_left(cleared_unix, now_unix, PACK_RESPAWN_S) <= 0.0


# How many wolves a summon howl calls now.
static func summon_count(alive_summons: int) -> int:
	return maxi(0, SUMMON_CAP - alive_summons)


# Sói đầu đàn's next move: "howl" (call the pack), "combo" (bites up
# close), "leap" (a leap slam from mid range) or "" (keep stalking).
static func alpha_move(dist: float, cooldowns: Dictionary, hp_frac: float, alive_summons: int) -> String:
	var ready := func(id: String) -> bool: return float(cooldowns.get(id, 0.0)) <= 0.0
	if hp_frac <= SUMMON_HP_FRAC and summon_count(alive_summons) > 0 and ready.call("howl") and dist <= 14.0:
		return "howl"
	if dist <= 2.4 and ready.call("combo"):
		return "combo"
	if dist >= 3.5 and dist <= 10.0 and ready.call("leap"):
		return "leap"
	return ""


static func to_dict(defeated_unix: float) -> Dictionary:
	return {"alpha_defeated_unix": defeated_unix}


# Older saves have no "wolves" key: the alpha has never been beaten.
static func defeated_from(d: Dictionary) -> float:
	return float(d.get("alpha_defeated_unix", -1.0))
