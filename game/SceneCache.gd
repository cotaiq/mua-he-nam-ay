extends RefCounted
# game/SceneCache.gd — PackedScenes kept loaded for things built during play
# (a police officer, a camera man, a crook's body). A plain load() of a GLB
# nothing else holds parses it again each time (~150-300 ms on the main
# thread: a visible hitch every time one spawns).

static var _scenes := {}


static func get_scene(path: String) -> PackedScene:
	var s: PackedScene = _scenes.get(path)
	if s == null:
		s = load(path) as PackedScene
		if s != null:
			_scenes[path] = s
	return s
