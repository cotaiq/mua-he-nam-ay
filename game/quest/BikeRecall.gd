extends Node3D
# game/quest/BikeRecall.gd (plan 3, Q7): at the village bus stop ("Bến xe Làng") the
# player can pay 10 xu to have the bicycle brought home now (the police bring a lost
# one home in the night anyway; see Bicycle.on_new_day). A small post with a board
# stands a few metres along the pavement from the shelter's ticket sign, so the two
# prompts never fight: E at the board says "E · Gọi xe đạp về (10 xu)" only when the
# bike is farther than 30 m from the stop and nobody is riding it.
# interact() is synchronous (E is asked every frame); the coroutine inside is
# fire-and-forget. The money goes through the `bike_recall` action; the bike is
# brought home by Bicycle.bring_home() once the service said yes.
# Registered with register_interactable; priority() puts it before Transit's ticket sign (no reordering of game.interactables by hand).

signal finished

const STOP_NAME := "Bến xe Làng"
const ALONG := 4.5 # m from the shelter's sign, along the road
const REACH := 1.8 # m from the board: the prompt shows
const FAR := 30.0 # m the bike must be from the stop
const COST := 10
const PROMPT := "E · Gọi xe đạp về (10 xu)"
const POOR := "Con chưa đủ 10 xu để nhờ người mang xe về."

var game
var transit_override = null # tests
var service_override = null # tests
var _spot := Vector3.INF
var _stop := Vector3.INF
var _side := Vector2.ZERO
var _sign_built := false
var _busy := false


func setup(g) -> Node3D:
	game = g
	name = "BikeRecall"
	return self


func _transit():
	if transit_override != null:
		return transit_override
	return game.get("transit") if game != null else null


func _resolve() -> void:
	if _spot != Vector3.INF:
		return
	var t = _transit()
	if t == null:
		return
	for st in t.stops:
		if str(st.name) != STOP_NAME:
			continue
		_stop = st.pos
		_side = st.side
		var along := Vector2(_side.y, -_side.x) # the way the road runs
		_spot = Vector3(_stop.x + along.x * ALONG, _stop.y, _stop.z + along.y * ALONG)
		if game != null and game.has_method("_ground_height") and transit_override == null:
			_spot.y = game._ground_height(_spot.x, _spot.z)
		return


# The board's foot; INF while the bus stop is not built.
func spot() -> Vector3:
	_resolve()
	return _spot


func _process(_delta: float) -> void:
	if _sign_built or transit_override != null:
		return
	if spot() != Vector3.INF:
		_build_sign()


func _build_sign() -> void:
	_sign_built = true
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.29, 0.17)
	wood.roughness = 0.9
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.1, 1.9, 0.1)
	post.mesh = pm
	post.material_override = wood
	post.position = Vector3(0.0, 0.95, 0.0)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.95, 0.42, 0.04)
	board.mesh = bm
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.93, 0.9, 0.78)
	paint.roughness = 0.85
	board.material_override = paint
	board.position = Vector3(0.0, 1.62, 0.0)
	var text := Label3D.new()
	text.text = "GỌI XE ĐẠP VỀ\n10 xu"
	text.font_size = 40
	text.pixel_size = 0.0035
	text.modulate = Color(0.16, 0.12, 0.08)
	text.outline_size = 0
	text.double_sided = true
	text.position = Vector3(0.0, 1.62, 0.025)
	var holder := Node3D.new()
	holder.name = "BikeRecallSign"
	holder.position = _spot
	var face := -_side # towards the road
	holder.rotation.y = atan2(face.x, face.y)
	holder.add_child(post)
	holder.add_child(board)
	holder.add_child(text)
	add_child(holder)
	holder.top_level = true
	holder.global_position = _spot


# ------------------------------------------------------------ interactable

func _ready_to_call() -> bool:
	if game == null or _busy:
		return false
	var bike = game.get("bike")
	var pl = game.get("player")
	if bike == null or pl == null or spot() == Vector3.INF:
		return false
	if bike.riding_or_mounting():
		return false
	var t = _transit()
	var trip = t.get("trip") if t != null else null
	if trip != null and str(trip) != "":
		return false # waiting for a bus or riding one
	var pp: Vector3 = pl.global_position if pl.is_inside_tree() else pl.position
	if Vector2(pp.x - _spot.x, pp.z - _spot.z).length() > REACH:
		return false
	var bp: Vector3 = bike.global_position if bike.is_inside_tree() else bike.position
	return Vector2(bp.x - _stop.x, bp.z - _stop.z).length() > FAR


# Higher than Transit's sign (the board stands 4.5 m from it, its reach is 1.8 m).
func priority() -> int:
	return 20


func prompt() -> String:
	return PROMPT if _ready_to_call() else ""


func interact() -> bool:
	if not _ready_to_call():
		return false
	_run()
	return true


func _run() -> void:
	_busy = true
	var svc = service_override if service_override != null else game.get("service")
	var r: Dictionary = await svc.request("bike_recall")
	if bool(r.get("ok", false)):
		var bike = game.get("bike")
		if bike != null:
			bike.bring_home()
	elif str(r.get("error", "")) == "cannot_afford" and game.has_method("_toast"):
		game._toast(POOR)
	_busy = false
	finished.emit()


func wait_idle() -> void:
	if _busy:
		await finished
