extends RefCounted

const REGIONS := [
	{
		"name": "掩体边缘星域",
		"boss": "shelter_guardian",
		"nodes": {
			"battle_1": [["rusher", "rusher", "sentinel"], ["rusher", "sentinel", "sentinel"]],
			"battle_2": [["rusher", "rusher", "rusher"], ["interceptor", "rusher", "sentinel"]],
			"battle_3": [["sentinel", "sentinel", "rusher"], ["warden", "sentinel", "rusher"]],
			"battle_4": [["interceptor", "interceptor", "sentinel"], ["interceptor", "rusher", "rusher", "sentinel"]],
			"elite_1": [["warden", "rusher", "sentinel"], ["elite", "interceptor", "sentinel", "sentinel"]],
			"boss": [["boss", "sentinel", "sentinel"]],
		},
	},
	{
		"name": "广播与暗森航道",
		"boss": "broadcast_warden",
		"nodes": {
			"battle_1": [["sentinel", "interceptor", "rusher"], ["artillery", "rusher", "sentinel"]],
			"battle_2": [["warden", "interceptor", "interceptor"], ["warden", "sentinel", "sentinel"]],
			"battle_3": [["artillery", "sentinel", "sentinel"], ["artillery", "interceptor", "rusher", "rusher"]],
			"battle_4": [["interceptor", "interceptor", "rusher", "sentinel"], ["warden", "artillery", "interceptor"]],
			"elite_1": [["warden", "artillery", "sentinel"], ["elite", "artillery", "interceptor", "sentinel"]],
			"boss": [["boss", "artillery", "interceptor"]],
		},
	},
	{
		"name": "银河纪元深空",
		"boss": "deadline_sentinel",
		"nodes": {
			"battle_1": [["interceptor", "interceptor", "warden"], ["artillery", "warden", "interceptor", "sentinel"]],
			"battle_2": [["artillery", "artillery", "rusher"], ["interceptor", "interceptor", "warden", "sentinel"], ["artillery", "sentinel", "interceptor"]],
			"battle_3": [["warden", "warden", "sentinel"], ["artillery", "interceptor", "interceptor", "sentinel"]],
			"battle_4": [["interceptor", "interceptor", "interceptor", "sentinel"], ["artillery", "warden", "rusher", "sentinel"]],
			"elite_1": [["warden", "artillery", "interceptor"], ["elite", "elite", "interceptor", "sentinel"]],
			"elite_2": [["artillery", "artillery", "warden"], ["elite", "artillery", "interceptor", "interceptor"], ["elite", "warden", "artillery", "sentinel"]],
			"boss": [["boss", "warden", "interceptor", "artillery"]],
		},
	},
]

const ENEMY_AFFIXES := {
	"reinforced": {"health": 1.22},
	"accelerated": {"movement": 1.16},
	"overcharged": {"damage": 1.15, "cadence": 1.14},
	"phase_guard": {"damage_taken": 0.86},
	"void_tempered": {"control_taken": 0.78, "hazard_taken": 0.72},
}


static func region_name(chapter: int) -> String:
	return String(_region(chapter).get("name", ""))


static func waves(chapter: int, node_id: String) -> Array:
	return _region(chapter).get("nodes", {}).get(node_id, [])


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
