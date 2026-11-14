extends SceneTree
## Isolated menu preview; never loads or writes the player's save.

class PreviewCombat:
	extends RefCounted
	signal player_hurt(amount)
	signal fainted
	signal respawned

class PreviewGame:
	extends Node3D
	var stats = preload("res://game/PlayerStats.gd").new()
	var skills = preload("res://game/Skills.gd").new()
	var inventory = preload("res://game/life/shops/Inventory.gd").new()
	var core = null
	var audio = null
	var realism = null
	var clock = null
	var player = null
	var combat = PreviewCombat.new()
	var service = null
	var summits = null
	var dragging := false
	var night := false
	var cam_distance := 9.0
	func save_now() -> void:
		pass
	func _set_time(value: bool) -> void:
		night = value
	func _toast(_text: String) -> void:
		pass
	func use_item(id: String) -> void:
		inventory.remove(id, 1)

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = Vector2i(1280, 720)
	var game := PreviewGame.new()
	root.add_child(game)
	game.inventory.add("banh_mi", 4)
	game.inventory.add("ca_ro", 12)
	game.inventory.add("cung", 1)
	game.inventory.add("hat_lua", 8)
	game.stats.points = 2
	for id in game.skills.DEFS:
		game.skills.ranks[id] = 3
	game.inventory.add("quat_ba_tieu", 1)
	var hud = load("res://GameHUD.gd").new()
	root.add_child(hud)
	hud.set_process(false)
	hud.game = game
	hud.bag_page.game = game
	hud.skill_panel = load("res://game/SkillTreePanel.gd").new()
	hud.tabs.get_child(3).get_child(0).add_child(hud.skill_panel)
	hud.skill_panel.setup(game)
	DirAccess.make_dir_recursive_absolute("res://artifacts/menu_ui")
	for page in [2, 1, 3]:
		hud.open_menu(page)
		if page == 1:
			hud.bag_page._select(0)
		for frame in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "res://artifacts/menu_ui/%s.png" % ["journal", "inventory", "settings", "skills"][page]
		root.get_texture().get_image().save_png(path)
		print("CAPTURE ", path)
		hud.close_menu()
	hud.open_journal()
	for frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://artifacts/menu_ui/journal.png")
	print("CAPTURE journal")
	hud.journal.close()
	var combat_ui = load("res://game/CombatHUD.gd").new()
	combat_ui.process_mode = Node.PROCESS_MODE_DISABLED
	combat_ui.hud = hud
	combat_ui.status_parent = hud.status_panel
	hud.root.add_child(combat_ui)
	hud.root.move_child(combat_ui, 0)
	combat_ui.setup(game)
	for slot in combat_ui.slots:
		slot[0].set_state(false, false)
	for frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://artifacts/menu_ui/combat_arcs.png")
	print("CAPTURE combat tray")
	quit()
