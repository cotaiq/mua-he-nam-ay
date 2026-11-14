extends RefCounted
# game/core/Events.gd: what the GameService reports back (spec §2). Plain
# dictionaries, so the same list can come from a server later.
# kind: "xu" | "item" | "material" | "page" | "stamp" | "xp"


static func grant(kind: String, id: String, n: int, reason := "") -> Dictionary:
	return {"type": "grant", "kind": kind, "id": id, "n": n, "reason": reason}


static func spend(kind: String, id: String, n: int) -> Dictionary:
	return {"type": "spend", "kind": kind, "id": id, "n": n}


static func unlock(id: String) -> Dictionary:
	return {"type": "unlock", "id": id}


static func flag(id: String, value) -> Dictionary:
	return {"type": "flag", "id": id, "value": value}


# State writes (paths are checked by LocalService against its WRITABLE list).
static func add(path: String, n: int) -> Dictionary:
	return {"type": "add", "path": path, "n": n}


static func put(path: String, value) -> Dictionary:
	return {"type": "set", "path": path, "value": value}


static func toast(text: String) -> Dictionary:
	return {"type": "toast", "text": text}


static func custom(type: String, payload: Dictionary) -> Dictionary:
	var d := payload.duplicate(true)
	d["type"] = type
	return d
