extends RefCounted

const Balance = preload("res://scripts/systems/balance_config.gd")

static var REGIONS: Array = Balance.encounters.regions
static var ENEMY_AFFIXES: Dictionary = Balance.units.affixes


static func region_name(chapter: int) -> String:
	return String(_region(chapter).get("name", ""))


static func waves(chapter: int, node_id: String, battle_number: int = 0) -> Array:
	var base: Array = _region(chapter).get("nodes", {}).get(node_id, [])
	if base.is_empty():
		return []
	var result := base.duplicate(true)
	var support: Array = Balance.encounters.reinforcements.duplicate()
	if node_id.begins_with("elite_"):
		for i in int(Balance.encounters.extra_elites):
			support.append("elite")
	elif _battle_index(chapter, node_id, battle_number) >= Balance.encounters.elite_from and not base.any(func(w): return "elite" in w):
		support.append("elite")
	if node_id == "boss":
		result[0].append_array(support)
	else:
		result.append(support)
	return result


# Preview scenes omit a live counter. Only these use canonical encounter order.
static func _battle_index(chapter: int, node_id: String, battle_number: int) -> int:
	if battle_number > 0:
		return battle_number
	var prior := 0
	for i in chapter - 1:
		prior += REGIONS[i].nodes.size()
	return prior + _region(chapter).nodes.keys().find(node_id) + 1


static func boss_id(chapter: int) -> String:
	return String(_region(chapter).get("boss", ""))


static func affix_modifiers(ids: Array) -> Dictionary:
	var modifiers := {
		"health": 1.0,
		"movement": 1.0,
		"damage": 1.0,
		"cadence": 1.0,
		"damage_taken": 1.0,
		"control_taken": 1.0,
		"hazard_taken": 1.0,
	}
	for id in ids:
		var effects: Dictionary = ENEMY_AFFIXES.get(id, {})
		for key in effects:
			modifiers[key] *= effects[key]
	return modifiers


static func _region(chapter: int) -> Dictionary:
	if chapter < 1 or chapter > REGIONS.size():
		return {}
	return REGIONS[chapter - 1]
