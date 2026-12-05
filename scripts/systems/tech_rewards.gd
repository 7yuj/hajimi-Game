extends RefCounted

const Map = preload("res://scripts/systems/star_map.gd")

# Base rewards before the map-quality percentage and integer rounding.
const CHAPTER_WEIGHTS := [
	{Map.BATTLE: 2, Map.ELITE: 4, Map.BOSS: 7, Map.PUZZLE: 2},
	{Map.BATTLE: 3, Map.ELITE: 5, Map.BOSS: 8, Map.PUZZLE: 2},
	{Map.BATTLE: 4, Map.ELITE: 6, Map.BOSS: 9, Map.PUZZLE: 2},
]


static func clear_points(map: Dictionary, kind: String) -> int:
	var chapter := int(map["chapter"])
	if chapter < 1 or chapter > CHAPTER_WEIGHTS.size():
		return 0
	var weight := int(CHAPTER_WEIGHTS[chapter - 1].get(kind, 0))
	return _weighted(weight, int(map["reward_percent"]))


static func challenge_points(map: Dictionary, weight: int) -> int:
	return _weighted(weight, int(map["reward_percent"]))


static func settlement_points(run: Dictionary) -> int:
	if int(run.get("effective_clears", 0)) < 1:
		return 0
	return maxi(int(run.get("earned_tech_points", 0)), 0)


static func _weighted(base: int, percent: int) -> int:
	return floori(maxi(base, 0) * percent / 100.0)
