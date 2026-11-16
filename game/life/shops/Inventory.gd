extends RefCounted
# The player's bag: ordered slots of {id, n}, stack limits from Items, and
# coins (xu).

signal changed
signal coins_gained(n: int) # add_coins() with n > 0, for AudioManager's coin sfx

const Items = preload("res://game/life/shops/Items.gd")

var coins := 120
var max_slots := 30
var slots_data: Array = []


func _stack(id: String) -> int:
	return int(Items.DATA[id].stack)


func add(id: String, n: int) -> int:
	if not Items.has(id) or n <= 0:
		return 0
	var left := n
	for s in slots_data:
		if s.id == id and s.n < _stack(id):
			var put := mini(left, _stack(id) - int(s.n))
			s.n += put
			left -= put
			if left == 0:
				break
	while left > 0 and slots_data.size() < max_slots:
		var put := mini(left, _stack(id))
		slots_data.append({"id": id, "n": put})
		left -= put
	if left != n:
		changed.emit()
	return n - left


# How many of the item the bag could take right now: the room in this item's
# unfilled stacks plus one full stack per free slot, capped at n. base_craft
# refuses with bag_full before spending anything when this comes up short
# (R2-G2, AR2), so a craft never half-lands in the mailbox.
func space_for(id: String, n: int) -> int:
	if not Items.has(id) or n <= 0:
		return 0
	var room := 0
	for s in slots_data:
		if s.id == id and int(s.n) < _stack(id):
			room += _stack(id) - int(s.n)
	room += maxi(0, max_slots - slots_data.size()) * _stack(id)
	return mini(room, n)


func count(id: String) -> int:
	var total := 0
	for s in slots_data:
		if s.id == id:
			total += int(s.n)
	return total


func has(id: String) -> bool:
	return count(id) > 0


func remove(id: String, n: int) -> bool:
	if n <= 0 or count(id) < n:
		return false
	var left := n
	for i in range(slots_data.size() - 1, -1, -1):
		var s: Dictionary = slots_data[i]
		if s.id != id:
			continue
		var take := mini(left, int(s.n))
		s.n -= take
		left -= take
		if s.n <= 0:
			slots_data.remove_at(i)
		if left == 0:
			break
	changed.emit()
	return true


func slots() -> Array:
	return slots_data


func add_coins(n: int) -> void:
	coins = maxi(0, coins + n)
	if n > 0:
		coins_gained.emit(n)
	changed.emit()


func spend_coins(n: int) -> bool:
	if n < 0 or coins < n:
		return false
	coins -= n
	changed.emit()
	return true


func to_dict() -> Dictionary:
	return {"coins": coins, "slots": slots_data.duplicate(true)}


func from_dict(d: Dictionary) -> void:
	coins = maxi(0, int(d.get("coins", 120)))
	slots_data.clear()
	for s in d.get("slots", []):
		var id := str(s.get("id", ""))
		if Items.has(id):
			add(id, int(s.get("n", 0)))
	changed.emit()
