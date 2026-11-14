extends RefCounted
# No wings under rock (plan 4a final fix, I3): taking off inside Hang Dơi or
# Hang Bí Mật would put the child at the mountain's surface height, through
# the roof. SceneRebuilder asks before it spends the take-off's stamina.

const TEXT := "Trong hang chật quá, không bay được!"


# True when the game's player stands in a cave. game needs .player, .cave and
# .secret_cave (either may be null); the caves answer inside(p).
static func blocked(game) -> bool:
	if game == null or game.player == null:
		return false
	var p: Vector3 = game.player.global_position
	for c in [game.cave, game.secret_cave]:
		if c != null and c.inside(p):
			return true
	return false
