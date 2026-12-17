extends SceneTree
const Balance := preload("res://scripts/systems/balance_config.gd")
const Content := preload("res://scripts/resources/mvp/run_content.tres")

var _bad := 0
var _count := 0


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	if str(ProjectSettings.get_setting("application/config/name", "")).is_empty():
		_bad += 1
		printerr("FAIL: package project settings missing application/config/name")
	for autoload_name in ["SaveManager", "GameManager", "InputRouter", "VfxManager"]:
		var raw_path: String = str(ProjectSettings.get_setting("autoload/" + autoload_name, ""))
		var script_path := raw_path.trim_prefix("*")
		if script_path.is_empty():
			_bad += 1
			printerr("FAIL: missing autoload " + autoload_name)
		else:
			_check_script(script_path)
	for core_script in [
		"res://scripts/main/main.gd",
		"res://scripts/player/player_controller.gd",
		"res://scripts/combat/dual_weapon_runtime.gd",
		"res://scripts/weapons/weapon_controller.gd",
		"res://scripts/combat/skill_runtime.gd",
		"res://scripts/combat/arena_stage.gd",
	]:
		_check_script(core_script)
	var tables := ["encounters", "growth_curve", "tech_rewards", "tech_tree",
		"units_balance", "weapons", "weapon_skills", "weapon_unlocks"]
	for table in tables:
		var path: String = Balance.ROOT + table + ".json"
		if not FileAccess.file_exists(path) or not Balance.validate(table, JSON.parse_string(FileAccess.get_file_as_string(path))).is_empty():
			_bad += 1
			printerr("FAIL: package table " + path)
	_check_dir("res://scenes/")
	_check_dir("res://tests/")
	for weapon in Content.weapons:
		var path: String = weapon.model_path
		if not ResourceLoader.exists(path, "PackedScene") or load(path) == null:
			_bad += 1
			printerr("FAIL: package model " + path)
	if _count == 0:
		_bad += 1
	print("PCK: %d balance tables, %d loadable scenes, %d weapon models, %d errors" % [tables.size(), _count, Balance.BRANCHES.size(), _bad])
	quit(0 if _bad == 0 else 1)


func _check_dir(dir: String) -> void:
	for item in ResourceLoader.list_directory(dir):
		if item.ends_with("/"):
			_check_dir(dir + item)
		elif item.ends_with(".tscn"):
			var packed := load(dir + item) as PackedScene
			if packed == null or not packed.can_instantiate():
				printerr("FAIL: package scene " + dir + item)
				_bad += 1
			else:
				_check_scene_scripts(packed, dir + item)
				var instance := packed.instantiate()
				if instance == null:
					_bad += 1
					printerr("FAIL: instantiate package scene " + dir + item)
				else:
					_check_node_scripts(instance, dir + item)
					instance.free()
					_count += 1


func _check_script(path: String) -> void:
	var scr := load(path) as Script
	if scr == null or not scr.can_instantiate():
		_bad += 1
		printerr("FAIL: package script " + path)


func _check_scene_scripts(packed: PackedScene, scene_path: String) -> void:
	var state := packed.get_state()
	for node_idx in state.get_node_count():
		for prop_idx in state.get_node_property_count(node_idx):
			if state.get_node_property_name(node_idx, prop_idx) == &"script":
				var val: Variant = state.get_node_property_value(node_idx, prop_idx)
				if val != null and (not (val is Script) or not (val as Script).can_instantiate()):
					_bad += 1
					printerr("FAIL: broken script in scene " + scene_path)


func _check_node_scripts(node: Node, scene_path: String) -> void:
	var scr: Variant = node.get_script()
	if scr != null and (not (scr is Script) or not (scr as Script).can_instantiate()):
		_bad += 1
		printerr("FAIL: invalid runtime script in scene " + scene_path)
	for child in node.get_children():
		_check_node_scripts(child, scene_path)
