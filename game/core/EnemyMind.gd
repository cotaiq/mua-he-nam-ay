extends RefCounted
# game/core/EnemyMind.gd: what an enemy chooses to do, as a pure function of
# what it knows (spec: systemic pass 2026-10-28). game/Enemy.gd fills a context
# from its own senses (sight cone + line of sight, the stimuli it heard, its
# Lì, its fear, its pack mates) and moves by the answer; the same context gives
# the same answer, so the choices are unit-tested headless and printable
# (Enemy.last_decision). The temperament of each kind is data:
# assets/data/temperaments.json (stance, courage, flee_hp, fov, hearing,
# territory, flight, standoff, pack, call, notice).
#
# Stances:
#   hostile      attacks what it sees (village dogs, ghosts, the toilet)
#   territorial  warns, then defends the ground round its home (stag, snake, crab)
#   skittish     bolts from a loud child, bites only when cornered or hurt (field rat)
#   sly          curious: creeps closer to a quiet child, flees a loud one,
#                nips when cornered or close (fox)
#   crook        sidles up to steal, keeps away from a child it fears (pickpockets)
#
# Acts: attack, flee, hold (pack: wait for the others at a distance),
#       stalk (sly: creep to its standoff), watch (stand and face), investigate
#       (go to what it heard), return (back inside its leash), patrol.

const DataStore = preload("res://game/core/DataStore.gd")

const ACTS := ["attack", "flee", "hold", "stalk", "watch", "investigate", "return", "patrol"]
const FEAR_DECAY := 0.12 # fear lost a second
const HURT_FEAR := 1.2 # fear per Lì fraction taken in one blow
const BLAST_FEAR := 0.7 # fear from a blast at its source (power 1)
const PANIC_FEAR := 0.4 # a mate of the same kind routed or beaten nearby
const CROWD_FEAR := 0.12 # a second, per extra foe close by, while it sees them
const LOW_HP_FEAR := 0.6 # added once the Lì is under flee_hp

const DEFAULT := {
	"stance": "hostile", "courage": 99.0, "flee_hp": 0.0, "fov": 360.0, "hearing": 1.0,
	"territory": 0.0, "flight": 0.0, "standoff": 0.0, "pack": false, "call": 0.0, "notice": 0.0,
}


# The temperament of `kind`: the table's row over DEFAULT (an unknown kind is a
# plain hostile enemy that never flees: the old behaviour).
static func temper(kind: String) -> Dictionary:
	var out := DEFAULT.duplicate()
	var rows = DataStore.table("temperaments").get("kinds", {})
	if rows is Dictionary and rows.get(kind) is Dictionary:
		for k in rows[kind]:
			out[k] = rows[kind][k]
	return out


# Fear after dt seconds with these inputs (all optional):
#   hurt   Lì fraction taken this tick, blast  sum of blast strength * power,
#   panic  number of mates routed/beaten nearby, crowd  extra foes seen close.
static func fear_step(fear: float, dt: float, inputs := {}) -> float:
	var f := maxf(0.0, fear - FEAR_DECAY * dt)
	f += float(inputs.get("hurt", 0.0)) * HURT_FEAR
	f += float(inputs.get("blast", 0.0)) * BLAST_FEAR
	f += float(inputs.get("panic", 0.0)) * PANIC_FEAR
	f += float(inputs.get("crowd", 0.0)) * CROWD_FEAR * dt
	return clampf(f, 0.0, 4.0)


# Fear as the choice sees it: its own fear, plus how hurt and how wary it is,
# plus the child's name for a crook.
static func felt_fear(t: Dictionary, c: Dictionary) -> float:
	var f := float(c.get("fear", 0.0)) + float(c.get("wary", 0.0)) * 0.25
	if float(c.get("hp_frac", 1.0)) < float(t.get("flee_hp", 0.0)):
		f += LOW_HP_FEAR
	if str(t.get("stance", "")) == "crook":
		f += float(c.get("notoriety", 0.0)) * 0.8
	return f


# How near a loud / quiet child a skittish or sly one lets come before it bolts
# (a wary one bolts sooner).
static func flight_range(t: Dictionary, c: Dictionary) -> float:
	var f := float(t.get("flight", 0.0))
	if not bool(c.get("loud", false)):
		f *= 0.5
	return f * (1.0 + float(c.get("wary", 0.0)) * 0.6)


# Context keys (missing = harmless default):
#   aware        sees the child now          dist           metres to the child
#   suspect      heard / remembers something home_dist      its own metres from home
#   player_home  the child's metres from its home            leash
#   hp_frac, fear, wary (0..1), notoriety (0..1, crooks), loud (the child runs)
#   provoked     hit in the last few seconds cornered       its way out is blocked
#   allies_close alerted mates within 6 m    allies_coming  a mate's call was heard
# Returns {"act", "scores": {act: score}, "why": String}.
static func decide(t: Dictionary, c: Dictionary) -> Dictionary:
	var stance := str(t.get("stance", "hostile"))
	var aware := bool(c.get("aware", false))
	var suspect := bool(c.get("suspect", false))
	var provoked := bool(c.get("provoked", false))
	var cornered := bool(c.get("cornered", false))
	var dist := float(c.get("dist", 999.0))
	var s := {}
	for a in ACTS:
		s[a] = 0.0
	s.patrol = 0.1
	var why := ""
	# ---- fear
	var fear := felt_fear(t, c)
	s.flee = (fear - float(t.get("courage", 99.0))) * 2.0
	if (stance == "skittish" or stance == "sly") and aware and dist < flight_range(t, c):
		s.flee = maxf(s.flee, 1.2)
		why = "too close"
	# ---- fight
	match stance:
		"hostile":
			if aware:
				s.attack = 1.0
			elif suspect and provoked:
				s.attack = 0.7
		"territorial":
			if aware and (float(c.get("player_home", 999.0)) < float(t.get("territory", 0.0)) or provoked):
				s.attack = 1.0
			elif aware:
				s.watch = 0.6
		"skittish":
			if aware and (provoked or cornered) and dist < 2.5:
				s.attack = 0.9
			elif aware:
				s.watch = 0.4
		"sly":
			if aware and (cornered or (provoked and dist < 3.0)):
				s.attack = 0.9
			elif aware and dist < 2.0 and not bool(c.get("loud", false)):
				s.attack = 0.6 # a cheeky nip at a child standing still
			elif aware and not bool(c.get("loud", false)) and dist > float(t.get("standoff", 5.0)) + 1.0:
				s.stalk = 0.7
			elif aware:
				s.watch = 0.4
		"crook":
			if aware: # a child known for catching crooks is not worth the risk: it only eyes them
				s.attack = 0.9 * (1.0 - float(c.get("notoriety", 0.0)))
				s.watch = 0.3
	# ---- the pack waits for the others before it closes in
	if bool(t.get("pack", false)) and s.attack > 0.0 and not provoked and bool(c.get("allies_coming", false)) \
			and int(c.get("allies_close", 0)) == 0 and dist > 3.5:
		s.hold = s.attack + 0.2
	# ---- what it heard
	if suspect and not aware:
		if stance == "skittish":
			s.watch = maxf(s.watch, 0.4)
		else:
			s.investigate = 0.6
	# ---- too far from home: back, unless it has to fight its way out
	if float(c.get("home_dist", 0.0)) > float(c.get("leash", 1e9)) and not provoked:
		s["return"] = 1.5
	# ---- a cornered animal fights
	if cornered:
		s.flee = -1.0
		if aware:
			s.attack = maxf(s.attack, 1.1)
			why = "cornered"
	var best := "patrol"
	for a in ACTS:
		if float(s[a]) > float(s[best]):
			best = a
	if why == "":
		why = "%s %.2f" % [best, float(s[best])]
	return {"act": best, "scores": s, "why": why}
