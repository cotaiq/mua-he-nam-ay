extends RefCounted
# game/core/SubdueRules.gd: what happens when an opponent's "Lì" bar runs out
# (playful, non-violent combat). Nobody is hurt for real: a thief is arrested,
# an animal is scared off, a crab is caught, a ghost is unmasked. Rules here
# are pure; the reward handlers live in game/core/actions/CombatActions.gd.

const EnemyTypes = preload("res://game/EnemyTypes.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")

const OUTCOMES := ["arrest", "scare", "catch", "disperse", "release", "unmask", "free", "flush", "wilt"]
const STUN_TIME := 8.0 # seconds an opponent stays dazed and can be tied up
const TIE_RANGE := 1.8 # how close the player must be to tie up / arrest
const RECOVER_LI := 0.4 # share of the Lì bar an opponent wakes up with
const BOUNTY_CAP := 5 # arrest bounties per day (daily/counters/bounty)

const WORDS_STICK := ["BỤP!", "BỐP!", "CHÁT!"]
const WORDS_ENERGY := ["ÙM!", "XOẸT!"]
const WORDS_STONE := ["CỐC!", "BỐC!"]
const WORDS_ARROW := ["PHẬP!", "VÚT!"]


static func outcome(type_id: String) -> String:
	return str(EnemyTypes.DATA.get(type_id, {}).get("outcome", "scare"))


static func bounty(type_id: String) -> int:
	match type_id:
		"thief":
			return 25
		"ghost_crook":
			return 30
	return 20


# Coins that spill out of the pouch when the player faints.
static func faint_drop(coins: int) -> int:
	if coins <= 0:
		return 0
	return mini(coins, clampi(int(round(coins * 0.1)), 5, 30))


# The comic word shown on a hit; `seed` makes it repeatable.
static func word(tags: Dictionary, seed: int) -> String:
	var list: Array = ["BỤP!"]
	if tags.get("stick", false):
		list = WORDS_STICK
	elif tags.get("energy", false):
		list = WORDS_ENERGY
	elif tags.get("stone", false):
		list = WORDS_STONE
	elif tags.get("arrow", false):
		list = ["TRÚNG ĐẦU!"] if tags.get("head", false) else WORDS_ARROW
	return str(list[SeededRng.rng(["word", seed]).randi() % list.size()])
