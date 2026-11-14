extends "res://tests/TestCase.gd"

const AutoQuality = preload("res://game/AutoQuality.gd")


# The render scale floor keeps a 1080p screen sharp and lets a big screen
# (3440 x 1440, 4K) render about as many pixels as 1080p at its floor.
func test_scale_floor_follows_the_screen() -> void:
	var hd := 1920.0 * 1080.0
	for level in 4:
		check(is_equal_approx(AutoQuality.floor_for(level, hd), AutoQuality.SCALE_FLOOR[level]), "1080p keeps the level's floor (%d)" % level)
	var wide := AutoQuality.floor_for(0, 3440.0 * 1440.0)
	check(wide < 0.6 and wide >= AutoQuality.ABS_FLOOR, "3440 x 1440 may go down to ~0.5 (%.2f)" % wide)
	var rendered := 3440.0 * 1440.0 * wide * wide
	check(rendered >= hd * 0.78 * 0.78 * 0.95, "it still renders as many pixels as 1080p at its floor")
	check(is_equal_approx(AutoQuality.floor_for(0, 3840.0 * 2160.0), AutoQuality.ABS_FLOOR), "4K stops at the absolute floor")
	check(is_equal_approx(AutoQuality.floor_for(0, 1280.0 * 720.0), AutoQuality.SCALE_FLOOR[0]), "a small window never goes above the level's floor")
