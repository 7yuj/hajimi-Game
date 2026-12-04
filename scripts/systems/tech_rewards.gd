extends RefCounted

const Map = preload("res://scripts/systems/star_map.gd")

const BATTLE_WEIGHT := 2
const ELITE_WEIGHT := 4
const BOSS_WEIGHT := 7
const PUZZLE_WEIGHT := 2


static func clear_points(map: Dictionary, kind: String) -> int:
	var base := 0
	match kind:
		Map.BATTLE:
			base = BATTLE_WEIGHT
		Map.ELITE:
			base = ELITE_WEIGHT
		Map.BOSS:
			base = BOSS_WEIGHT
		Map.PUZZLE:
			return challenge_points(map, PUZZLE_WEIGHT)
		_:
			return 0
	return _weighted(base + int(map["chapter"]) - 1, int(map["reward_percent"]))


static func challenge_points(map: Dictionary, weight: int) -> int:
	return _weighted(weight, int(map["reward_percent"]))


static func settlement_points(run: Dictionary) -> int:
	if int(run.get("effective_clears", 0)) < 1:
		return 0
	return maxi(int(run.get("earned_tech_points", 0)), 0)


static func _weighted(base: int, percent: int) -> int:
	return floori(maxi(base, 0) * percent / 100.0)
