extends "res://tests/TestCase.gd"

const Police = preload("res://game/life/village/Police.gd")


func test_arrival_behind_the_crook() -> void:
	var crook := Vector3(0, 0, 0)
	var cam := Vector3(0, 2, 10)
	var p := Police.arrival_point(crook, cam, 22.0)
	check(p.z < -20.0 and absf(p.x) < 0.01, "behind the crook, away from the camera (%s)" % p)
	check(absf(Vector2(p.x, p.z).length() - 22.0) < 0.01, "at the distance")


func test_arrival_keeps_the_crook_height_and_handles_a_camera_above() -> void:
	var p := Police.arrival_point(Vector3(5, 3, 5), Vector3(5, 20, 5), 6.0)
	check(is_equal_approx(p.y, 3.0), "same height as the crook")
	check(absf(Vector2(p.x - 5.0, p.z - 5.0).length() - 6.0) < 0.01, "still 6 m away when the camera is straight above")


func test_only_a_dazed_crook_is_tied() -> void:
	check(Police.should_dispatch("STUNNED"), "stunned is tied")
	for s in ["IDLE", "CHASE", "TIED", "DEAD", "STAGGER"]:
		check(not Police.should_dispatch(s), "%s is not tied" % s)
