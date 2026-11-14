extends RefCounted
# game/quest/HintProvider.gd (plan 3, Q5): where ông trưởng thôn's hints come
# from. `ask` is a COROUTINE by contract: a scripted provider answers at once,
# a future AI agent may take a while, so every caller does
# `var line: String = await provider.ask(topic, state)`.
#
# state (a Dictionary the Elder builds; only what a provider may look at):
#   flags       profile/flags (asked_<topic> = how many times this topic was asked)
#   quests      quests/ (id -> {s: "active"|"done", ...})
#   level       the player's level
#   bike_hint   text about where the bike is (Q7), or missing
# The answer only ever hints: no ids, no numbers, no coordinates.

const DataStore = preload("res://game/core/DataStore.gd")


func ask(_topic: String, _state: Dictionary) -> String:
	return ""


# The topics ông can be asked about, in file order: [{id, title}].
func topics() -> Array:
	var out: Array = []
	var t = DataStore.table("hints").get("topics", {})
	if t is Dictionary:
		for id in t:
			var d = t[id]
			if d is Dictionary:
				out.append({"id": str(id), "title": str(d.get("title", id))})
	return out
