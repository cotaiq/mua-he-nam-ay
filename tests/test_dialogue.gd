extends "res://tests/TestCase.gd"
# Plan 6, Task S2: the shared Dialogue box (game/story/Dialogue.gd). Driven
# without frames: tick() moves the typewriter, press() is what E / Space / a
# click / a touch call, and _input() gets real events.

const Dialogue = preload("res://game/story/Dialogue.gd")
const CoreState = preload("res://game/core/CoreState.gd")


class FakeGame:
	extends Node
	var movement_locked := false
	var core = CoreState.new()


func _make(game = null):
	var d = Dialogue.new()
	Engine.get_main_loop().root.add_child(d)
	if game != null:
		d.setup(game)
	return d


func _lines3() -> Array:
	return [
		{"who": "me", "text": "Con ơi, về ăn cơm."},
		{"who": "ba", "text": "Ngày xưa ở làng có một gốc cây to."},
		{"who": "narrator", "text": "Gió thổi qua sân."},
	]


func _finish(d) -> void:
	d.free()


func test_three_lines_end_after_six_presses() -> void:
	var d = _make()
	d.call("play", _lines3())
	check(d.is_playing(), "playing after play()")
	check(d.line_index() == 0, "starts on the first line")
	for i in 5:
		d.press()
		check(d.is_playing(), "still playing after press %d" % (i + 1))
	d.press()
	check(not d.is_playing(), "finished after 6 presses")
	_finish(d)


func test_first_press_completes_the_text() -> void:
	var d = _make()
	d.call("play", [{"who": "me", "text": "Con ơi, về ăn cơm."}])
	d.tick(0.05)
	check(d.shown_chars() < "Con ơi, về ăn cơm.".length(), "typing is not instant")
	d.press()
	check(d.shown_chars() == "Con ơi, về ăn cơm.".length(), "first press shows the whole line")
	check(d.is_playing(), "and does not end the passage")
	d.press()
	check(not d.is_playing(), "second press moves on (last line: ends)")
	_finish(d)


func test_typewriter_speed_is_forty_chars_per_second() -> void:
	var d = _make()
	d.call("play", [{"who": "me", "text": "a".repeat(100)}])
	d.tick(0.5)
	check(d.shown_chars() == 20, "0.5 s shows 20 chars (got %d)" % d.shown_chars())
	d.tick(1.0)
	check(d.shown_chars() == 60, "1.5 s shows 60 chars (got %d)" % d.shown_chars())
	d.tick(5.0)
	check(d.shown_chars() == 100, "never past the end")
	d.press()
	d.press()
	_finish(d)


func test_escape_skips_the_whole_passage() -> void:
	var d = _make()
	d.call("play", _lines3())
	d.press()
	d.skip()
	check(not d.is_playing(), "Esc ends the passage at once")
	_finish(d)


func test_player_name_replaced() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	check(d.resolve("Chào {player}!") == "Chào cháu!", "no profile name: cháu")
	g.core.set_at("profile/name", "Nam")
	check(d.resolve("Chào {player}!") == "Chào Nam!", "profile/name is used")
	d.call("play", [{"who": "ba", "text": "Đi đâu đấy {player}?"}])
	check(d.current_text() == "Đi đâu đấy Nam?", "play() shows the resolved text (got '%s')" % d.current_text())
	d.skip()
	check(d.resolve("không có gì") == "không có gì", "text without the token is untouched")
	_finish(d)
	g.free()


func test_narrator_is_italic_on_a_dimmed_screen() -> void:
	var d = _make()
	d.call("play", _lines3())
	check(not d.is_narrator(), "line 0 is not narrator")
	check(not d.text_is_italic(), "spoken text is not italic")
	check(d.portrait_visible(), "spoken line has a portrait")
	check(d.dim_alpha() < 0.05, "no dimming on a spoken line")
	d.press()
	d.press()
	d.press()
	d.press()
	check(d.line_index() == 2, "on the narrator line")
	check(d.is_narrator(), "narrator line")
	check(d.text_is_italic(), "narrator text uses an italic font")
	check(not d.portrait_visible(), "narrator has no portrait")
	check(d.dim_alpha() > 0.3, "narrator dims the whole screen")
	d.skip()
	_finish(d)


func test_speaker_colours_and_names() -> void:
	var d = _make()
	var seen := {}
	for who in ["me", "ba", "ti", "hoa", "teo", "truong_thon"]:
		var c: Color = d.speaker_color(who)
		check(not seen.has(c), "%s has its own colour" % who)
		seen[c] = true
		check(d.speaker_name(who) != "", "%s has a name" % who)
	check(d.speaker_color("me").r > d.speaker_color("me").g, "Mẹ is pink")
	check(d.speaker_color("ti").r > d.speaker_color("ti").b, "Tí is orange")
	check(d.speaker_color("hoa").g > d.speaker_color("hoa").r, "Hoa is green")
	check(d.speaker_color("teo").b > d.speaker_color("teo").r, "Tèo is blue")
	var cast := {"co_giao": {"name": "Cô Lan", "color": "#3366ff"}, "chu_ba": {"name": "Chú Ba"}}
	check(d.speaker_name("co_giao", cast) == "Cô Lan", "cast name")
	check(d.speaker_color("co_giao", cast).is_equal_approx(Color("#3366ff")), "cast colour")
	check(d.speaker_name("chu_ba", cast) == "Chú Ba", "cast without a colour still has a name")
	_finish(d)


func test_initial_letter_on_the_portrait() -> void:
	var d = _make()
	d.call("play", [{"who": "ti", "text": "Đi thôi!"}], {})
	check(d.portrait_letter() == d.speaker_name("ti").substr(0, 1).to_upper(), "portrait shows the initial (got '%s')" % d.portrait_letter())
	d.skip()
	_finish(d)


func test_movement_lock_ownership() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	d.call("play", _lines3())
	check(g.movement_locked, "movement locked while playing")
	d.skip()
	check(g.movement_locked, "still held right after the last press (the world polls later this frame)")
	d.tick(0.016)
	check(g.movement_locked, "and one frame later")
	d.tick(0.016)
	check(not g.movement_locked, "released a couple of frames after the end")
	# somebody else already holds the lock: keep hands off
	g.movement_locked = true
	d.call("play", _lines3())
	check(g.movement_locked, "still locked (theirs)")
	d.skip()
	d.tick(0.016)
	d.tick(0.016)
	d.tick(0.016)
	check(g.movement_locked, "not released: it was not ours")
	g.movement_locked = false
	# we took it, then somebody else let go: we do not touch it again
	d.call("play", _lines3())
	g.movement_locked = false
	d.tick(0.01)
	g.movement_locked = true # a third party took it after
	d.skip()
	d.tick(0.016)
	d.tick(0.016)
	d.tick(0.016)
	check(g.movement_locked, "we no longer own it: not released")
	_finish(d)
	g.free()


func test_freed_while_playing_releases_the_lock() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	d.call("play", _lines3())
	check(g.movement_locked, "locked")
	d.free()
	check(not g.movement_locked, "a freed Dialogue never leaves the player locked")
	g.free()


func test_second_play_waits_for_the_first() -> void:
	var d = _make()
	d.call("play", [{"who": "me", "text": "Một."}])
	d.call("play", [{"who": "ba", "text": "Hai."}])
	check(d.current_text() == "Một.", "the second play() does not replace the first")
	d.press()
	d.press()
	check(d.is_playing(), "the queued passage starts when the first ends")
	check(d.current_text() == "Hai.", "second passage shown (got '%s')" % d.current_text())
	d.skip()
	check(not d.is_playing(), "done")
	_finish(d)


func test_input_events_advance_and_are_consumed() -> void:
	var d = _make()
	d.call("play", _lines3())
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.physical_keycode = KEY_E
	ev.keycode = KEY_E
	check(d.handle_input(ev), "E is consumed")
	check(d.line_index() == 0 and d.shown_chars() == d.current_text().length(), "E completes the text")
	ev.physical_keycode = KEY_SPACE
	ev.keycode = KEY_SPACE
	check(d.handle_input(ev), "Space is consumed")
	check(d.line_index() == 1, "Space moves to the next line")
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	check(d.handle_input(click), "left click is consumed")
	var rel := InputEventMouseButton.new()
	rel.pressed = false
	rel.button_index = MOUSE_BUTTON_LEFT
	check(d.handle_input(rel), "the click's release is swallowed too")
	check(d.line_index() == 1, "release does not advance")
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	check(d.handle_input(esc), "Esc is consumed")
	check(not d.is_playing(), "Esc ends the passage")
	var other := InputEventKey.new()
	other.pressed = true
	other.physical_keycode = KEY_W
	check(not d.handle_input(other), "no passage: nothing consumed")
	_finish(d)


func test_other_keys_are_swallowed_while_open_but_not_advancing() -> void:
	var d = _make()
	d.call("play", _lines3())
	var w := InputEventKey.new()
	w.pressed = true
	w.physical_keycode = KEY_W
	w.keycode = KEY_W
	check(not d.handle_input(w), "movement keys pass through (movement is locked elsewhere)")
	check(d.line_index() == 0, "and do not advance")
	d.skip()
	_finish(d)


func test_empty_lines_finish_at_once() -> void:
	var d = _make()
	d.call("play", [])
	check(not d.is_playing(), "nothing to say: nothing shown")
	d.call("play", [{"who": "me", "text": ""}, {"who": "ba", "text": "Còn đây."}])
	check(d.current_text() == "Còn đây.", "lines without text are skipped")
	d.skip()
	_finish(d)


func test_unknown_speaker_still_shows() -> void:
	var d = _make()
	d.call("play", [{"who": "ai_do", "text": "Ai đó nói."}])
	check(d.is_playing(), "an unknown speaker does not crash or end")
	check(d.speaker_name("ai_do") != "", "it has some name (the id)")
	d.skip()
	_finish(d)


func test_fonts_come_from_the_hud_style() -> void:
	var d = _make()
	d.call("play", _lines3())
	var f = d.text_font()
	check(f is SystemFont, "text uses a SystemFont like GameHUD's labels")
	if f is SystemFont:
		check("Segoe UI" in (f as SystemFont).font_names, "same font family as GameHUD")
	d.skip()
	_finish(d)


func test_last_press_keeps_the_lock_then_releases() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	d.call("play", [{"who": "me", "text": "Một."}])
	d.press()
	d.press()
	check(not d.is_playing(), "passage over")
	check(g.movement_locked, "lock still held right after the final press")
	d.tick(0.016)
	d.tick(0.016)
	check(not g.movement_locked, "released two frames later")
	_finish(d)
	g.free()


func test_back_to_back_passages_keep_the_lock() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	d.call("play", [{"who": "me", "text": "Một."}])
	d.call("play", [{"who": "ba", "text": "Hai."}])
	d.press()
	d.press() # first ends, the queued one starts at once
	check(g.movement_locked, "locked between the two")
	for i in 5:
		d.tick(0.016)
	check(g.movement_locked, "the pending release was cancelled by the new passage")
	d.skip()
	d.tick(0.016)
	d.tick(0.016)
	check(not g.movement_locked, "released after the second")
	_finish(d)
	g.free()


class Flags:
	extends RefCounted
	var first := false
	var second := false
	var third := false

	func run(d, which: int) -> void:
		await d.play([{"who": "me", "text": "Đang nói."}])
		match which:
			1: first = true
			2: second = true
			3: third = true


func test_freed_with_a_queued_passage_resumes_both_awaiters() -> void:
	var g = FakeGame.new()
	var d = _make(g)
	var f := Flags.new()
	f.run(d, 1)
	f.run(d, 2)
	check(d.is_playing() and not f.first and not f.second, "both waiting")
	d.free()
	check(f.first, "the running play() returned")
	check(f.second, "the queued play() returned")
	check(not g.movement_locked, "lock released")
	g.free()


func test_removed_from_tree_ends_the_passage_and_refuses_new_ones() -> void:
	var g = FakeGame.new()
	var d = Dialogue.new()
	d.setup(g)
	var f := Flags.new()
	f.run(d, 1)
	f.run(d, 2)
	d._exit_tree() # what leaving the tree does
	check(f.first and f.second, "both awaiters returned")
	check(not d.is_playing(), "no queued passage was started on the leaving node")
	check(not g.movement_locked, "lock released at once")
	f.run(d, 3)
	check(f.third and not d.is_playing(), "play() on a closing dialogue returns immediately")
	d._enter_tree()
	f.third = false
	f.run(d, 3)
	check(d.is_playing(), "back in the tree it plays again")
	d.skip()
	d.free()
	g.free()


func test_narrator_dim_can_be_lowered() -> void:
	var d = _make()
	check(is_equal_approx(d.narrator_dim, d.DIM_NARRATOR), "default dim is the narrator dim")
	d.narrator_dim = 0.1
	d.call("play", [{"who": "narrator", "text": "Gió thổi qua sân."}])
	check(is_equal_approx(d.dim_alpha(), 0.1), "a narrator line uses narrator_dim (got %s)" % str(d.dim_alpha()))
	d.skip()
	_finish(d)
