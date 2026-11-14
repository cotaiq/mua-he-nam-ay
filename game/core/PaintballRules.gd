extends RefCounted
# game/core/PaintballRules.gd — pure rules of the paintball field (Sân súng
# sơn): one paint hit takes a player out, a match lasts `time` s, and three
# modes decide the winner (numbers in assets/data/paintball.json):
#   loai  the team with players left wins; at the bell the team with more
#   co    one flag in the middle: carry it to the other team's base; a carrier
#         who is hit drops it where he stands
#   doi   standing in the middle ring with no opponent in it scores 1/s;
#         hill_win points wins; a hit player comes back after `respawn` s
# A match is a Dictionary so it saves and tests easily. Team 0 = đỏ (the
# player's), 1 = xanh. winner(): -1 still playing, 0 / 1 a team, 2 a draw.

const DataStore = preload("res://game/core/DataStore.gd")

const MODES := ["loai", "co", "doi"]


static func table() -> Dictionary:
	return DataStore.table("paintball")


static func new_match(mode: String, red: Array, blue: Array) -> Dictionary:
	var t := table()
	var m := {"mode": mode, "t": float(t.get("time", 180)), "alive": {}, "team": {}, "back_in": {},
		"flag": {"holder": "", "at_base": -1}, "hill": [0.0, 0.0], "over": false, "win": -1, "hits": {}}
	for id in red:
		m.alive[str(id)] = true
		m.team[str(id)] = 0
	for id in blue:
		m.alive[str(id)] = true
		m.team[str(id)] = 1
	return m


static func alive_count(m: Dictionary, team: int) -> int:
	var n := 0
	for id in m.alive:
		if bool(m.alive[id]) and int(m.team[id]) == team:
			n += 1
	return n


# The clock runs down; respawns come due (Giữ đồi); the winner is settled.
static func tick(m: Dictionary, dt: float) -> Array:
	var back: Array = []
	if bool(m.over):
		return back
	m.t = maxf(0.0, float(m.t) - dt)
	for id in m.back_in.keys():
		m.back_in[id] = float(m.back_in[id]) - dt
		if float(m.back_in[id]) <= 0.0:
			m.back_in.erase(id)
			m.alive[id] = true
			back.append(id)
	_settle(m)
	return back


# `id` was hit by `by` (a paint break on him).
static func hit(m: Dictionary, id: String, by := "") -> void:
	if bool(m.over) or not bool(m.alive.get(id, false)):
		return
	m.alive[id] = false
	if by != "" and m.team.has(by) and int(m.team[by]) != int(m.team[id]):
		m.hits[by] = int(m.hits.get(by, 0)) + 1
	if str(m.flag.holder) == id:
		m.flag.holder = ""
	if str(m.mode) == "doi":
		m.back_in[id] = float(table().get("respawn", 5))
	_settle(m)


static func flag_pick(m: Dictionary, id: String) -> bool:
	if str(m.mode) != "co" or bool(m.over) or str(m.flag.holder) != "" or not bool(m.alive.get(id, false)):
		return false
	m.flag.holder = id
	return true


# The carrier reached the other team's base.
static func flag_score(m: Dictionary, id: String) -> bool:
	if str(m.mode) != "co" or str(m.flag.holder) != id or bool(m.over):
		return false
	m.flag.at_base = int(m.team[id])
	_settle(m)
	return true


# in_ring: id -> true for everyone standing in the hill ring this tick.
static func hill_tick(m: Dictionary, in_ring: Dictionary, dt: float) -> void:
	if str(m.mode) != "doi" or bool(m.over):
		return
	var teams := {}
	for id in in_ring:
		if bool(in_ring[id]) and bool(m.alive.get(id, false)):
			teams[int(m.team[id])] = true
	if teams.size() == 1:
		var tm: int = teams.keys()[0]
		m.hill[tm] = float(m.hill[tm]) + dt
	_settle(m)


static func hill_points(m: Dictionary, team: int) -> int:
	return int(float(m.hill[team]))


static func winner(m: Dictionary) -> int:
	return int(m.win)


static func _settle(m: Dictionary) -> void:
	if bool(m.over):
		return
	var w := -1
	match str(m.mode):
		"loai", "co":
			if str(m.mode) == "co" and int(m.flag.at_base) >= 0:
				w = int(m.flag.at_base)
			else:
				var r := alive_count(m, 0)
				var b := alive_count(m, 1)
				if r == 0 and b == 0:
					w = 2
				elif b == 0:
					w = 0
				elif r == 0:
					w = 1
				elif float(m.t) <= 0.0:
					w = 0 if r > b else (1 if b > r else 2)
		"doi":
			var goal := float(table().get("hill_win", 60))
			if float(m.hill[0]) >= goal:
				w = 0
			elif float(m.hill[1]) >= goal:
				w = 1
			elif float(m.t) <= 0.0:
				w = 0 if m.hill[0] > m.hill[1] else (1 if m.hill[1] > m.hill[0] else 2)
	if w >= 0:
		m.win = w
		m.over = true
