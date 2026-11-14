extends RefCounted
# What the player changed out in the streamed world (Outer World phase 1).
#
# Per cell ("cx_cz"): {removed: [id], changed: {id: data}, spawned: [record]}
#  * removed: stable scatter ids ("%d_%d_%d" % [cx, cz, index]) that are gone
#    (a picked seashell, ...);
#  * changed: per-id state (a resort gate open/closed, ...);
#  * spawned: things the player left there, re-created when the cell loads
#    again: {type: String, pos: [x, y, z], yaw: float, data: Dictionary}.
# A cell applies its delta after building its own objects and writes it back
# (WorldStreamer.cell_freeing / builder.save) before its node is freed.
# to_dict() is JSON-safe; SaveGame v3 stores it under "world_state".

var cells := {} # String "cx_cz" -> Dictionary


static func key_str(key: Vector2i) -> String:
	return "%d_%d" % [key.x, key.y]


func _entry(key: Vector2i) -> Dictionary:
	var k := key_str(key)
	if not cells.has(k):
		cells[k] = {"removed": [], "changed": {}, "spawned": []}
	return cells[k]


# A copy of the cell's delta (empty lists when nothing changed there).
func delta(key: Vector2i) -> Dictionary:
	var removed: Array[String] = []
	var changed := {}
	var spawned: Array = []
	var k := key_str(key)
	if cells.has(k):
		var e: Dictionary = cells[k]
		for id: Variant in e.get("removed", []):
			removed.append(str(id))
		changed = (e.get("changed", {}) as Dictionary).duplicate(true)
		spawned = (e.get("spawned", []) as Array).duplicate(true)
	return {"removed": removed, "changed": changed, "spawned": spawned}


func mark_removed(key: Vector2i, id: String) -> void:
	var removed: Array = _entry(key).removed
	if not id in removed:
		removed.append(id)


func is_removed(key: Vector2i, id: String) -> bool:
	var k := key_str(key)
	return cells.has(k) and id in (cells[k] as Dictionary).get("removed", [])


func set_changed(key: Vector2i, id: String, data: Dictionary) -> void:
	var changed: Dictionary = _entry(key).changed
	changed[id] = data.duplicate(true)


func add_spawned(key: Vector2i, record: Dictionary) -> void:
	var spawned: Array = _entry(key).spawned
	spawned.append(_clean_record(record))


# Removes and returns the cell's spawned records (the builder re-creates them
# as live objects; they go back in via add_spawned when the cell is freed).
func take_spawned(key: Vector2i) -> Array:
	var k := key_str(key)
	if not cells.has(k):
		return []
	var e: Dictionary = cells[k]
	var out: Array = e.get("spawned", [])
	e["spawned"] = []
	_prune(k)
	return out


func clear() -> void:
	cells.clear()


func to_dict() -> Dictionary:
	var out := {}
	for k: String in cells.keys():
		_prune(k)
	for k: String in cells:
		var e: Dictionary = cells[k]
		var removed: Array = []
		for id: Variant in e.get("removed", []):
			removed.append(str(id))
		var spawned: Array = []
		for r: Variant in e.get("spawned", []):
			if r is Dictionary:
				spawned.append(_clean_record(r))
		out[k] = {"removed": removed, "changed": _json_safe(e.get("changed", {})), "spawned": spawned}
	return {"v": 1, "cells": out}


func from_dict(d: Dictionary) -> void:
	cells.clear()
	var src: Variant = d.get("cells", {})
	if not (src is Dictionary):
		return
	for k: Variant in src:
		var e: Variant = (src as Dictionary)[k]
		if not (e is Dictionary):
			continue
		var ed: Dictionary = e
		var removed: Array = []
		var rv: Variant = ed.get("removed", [])
		if rv is Array:
			for id: Variant in rv:
				removed.append(str(id))
		var changed := {}
		var cv: Variant = ed.get("changed", {})
		if cv is Dictionary:
			for id: Variant in cv:
				var data: Variant = (cv as Dictionary)[id]
				changed[str(id)] = (data as Dictionary).duplicate(true) if data is Dictionary else {}
		var spawned: Array = []
		var sv: Variant = ed.get("spawned", [])
		if sv is Array:
			for r: Variant in sv:
				if r is Dictionary:
					spawned.append(_clean_record(r))
		cells[str(k)] = {"removed": removed, "changed": changed, "spawned": spawned}
		_prune(str(k))


func _prune(k: String) -> void:
	var e: Dictionary = cells[k]
	if (e.removed as Array).is_empty() and (e.changed as Dictionary).is_empty() and (e.spawned as Array).is_empty():
		cells.erase(k)


static func _clean_record(r: Dictionary) -> Dictionary:
	var pos: Array = [0.0, 0.0, 0.0]
	var p: Variant = r.get("pos", [])
	if p is Vector3:
		var v: Vector3 = p
		pos = [v.x, v.y, v.z]
	elif p is Array and (p as Array).size() == 3:
		pos = [float(p[0]), float(p[1]), float(p[2])]
	var data: Variant = r.get("data", {})
	return {"type": str(r.get("type", "")), "pos": pos, "yaw": float(r.get("yaw", 0.0)), "data": _json_safe(data if data is Dictionary else {})}


# Vectors become arrays, keys become strings, everything else stays plain.
static func _json_safe(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var out := {}
			for k: Variant in v:
				out[str(k)] = _json_safe((v as Dictionary)[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for x: Variant in v:
				arr.append(_json_safe(x))
			return arr
		TYPE_VECTOR2:
			return [v.x, v.y]
		TYPE_VECTOR3:
			return [v.x, v.y, v.z]
		TYPE_VECTOR2I:
			return [v.x, v.y]
		TYPE_VECTOR3I:
			return [v.x, v.y, v.z]
		TYPE_INT, TYPE_FLOAT, TYPE_BOOL, TYPE_STRING, TYPE_NIL:
			return v
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return Array(v)
	return str(v)
