extends Node
## Commits account and run state together at a node boundary.

const Tech = preload("res://scripts/systems/tech_tree.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")
const SAVE_VERSION := 2
const META_PATH := "user://save_meta.json"
const RUN_PATH := "user://save_run.json"
const SAVE_PATH := "user://save_state.dat"
const MAGIC := "HGM2"
const HEADER_SIZE := 36

@export var save_path := SAVE_PATH

var meta_data: Dictionary:
	get:
		return _state["meta"].duplicate(true)

var _state := _empty_state()
var _load_error: Error = OK
var _live_path := ""


func _ready() -> void:
	var error := load_state()
	if error != OK:
		push_error("Save state could not be loaded: %s" % error_string(error))


func get_total_tech_nodes() -> int:
	return Tech.total_nodes(_state["meta"]["branch_nodes"])


func get_unlocked_character_milestones() -> int:
	return Tech.character_milestones(_state["meta"]["branch_nodes"]).size()


func get_character_mechanisms() -> Array[String]:
	return Tech.character_milestones(_state["meta"]["branch_nodes"])


func get_weapon_mechanisms(branch_id: String) -> Array[String]:
	return Tech.weapon_milestones(_state["meta"]["branch_nodes"], branch_id)


func buy_tech_node(branch_id: String) -> Dictionary:
	var next := _state.duplicate(true)
	var purchase := Tech.purchase(next["meta"], branch_id)
	if purchase.is_empty():
		return {"error": ERR_UNAVAILABLE}
	var error := _commit(next)
	if error != OK:
		return {"error": error}
	purchase["error"] = OK
	return purchase


func active_run() -> Dictionary:
	return _state["run"].duplicate(true)


func load_state() -> Error:
	_state = _empty_state()
	_live_path = ""
	for path in [save_path, save_path + ".alt"]:
		if not FileAccess.file_exists(path):
			continue
		var result := _read_snapshot(path)
		if result["error"] != OK:
			_load_error = result["error"]
			return _load_error
		var snapshot: Dictionary = result["state"]
		if snapshot["generation"] > _state["generation"]:
			_state = snapshot
			_live_path = path

	if _live_path.is_empty() and save_path == SAVE_PATH and FileAccess.file_exists(META_PATH):
		var legacy: Variant = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
		if legacy is not Dictionary or int(legacy.get("version", 0)) != 1:
			_load_error = ERR_FILE_CORRUPT
			return _load_error
		_state["meta"].merge(legacy, true)
		_state["meta"]["version"] = SAVE_VERSION
		if not _is_valid_state(_state):
			_load_error = ERR_FILE_CORRUPT
			return _load_error
	_load_error = OK
	return OK


func _read_snapshot(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error()}
	var data := file.get_buffer(file.get_length())
	file.close()
	if data.size() <= HEADER_SIZE or data.slice(0, 4).get_string_from_ascii() != MAGIC:
		return {"error": ERR_FILE_CORRUPT}
	var payload := data.slice(HEADER_SIZE)
	if data.slice(4, HEADER_SIZE) != _digest(payload):
		return {"error": ERR_FILE_CORRUPT}
	var decoded: Variant = bytes_to_var(payload)
	if not _is_valid_state(decoded) or decoded["generation"] < 1:
		return {"error": ERR_FILE_CORRUPT}
	return {"error": OK, "state": decoded}


func load_meta() -> void:
	load_state()


func save_meta() -> Error:
	return _commit(_state.duplicate(true))


func commit_run_boundary(run: Dictionary, unlock_red: bool = false) -> Error:
	var run_id: String = run.get("id", "")
	var current_id: String = _state["run"].get("id", "")
	if run_id.is_empty() or run_id in _state["meta"]["settled_run_ids"]:
		return ERR_INVALID_PARAMETER
	if not current_id.is_empty() and current_id != run_id:
		return ERR_ALREADY_IN_USE
	var next := _state.duplicate(true)
	next["run"] = run.duplicate(true)
	if unlock_red:
		next["meta"]["red_map_unlocked"] = true
	return _commit(next)


func settle_active_run(run_id: String) -> Error:
	var run: Dictionary = _state["run"]
	if run_id.is_empty():
		return ERR_INVALID_PARAMETER
	if run_id in _state["meta"]["settled_run_ids"]:
		return ERR_ALREADY_EXISTS
	if run.get("id") != run_id:
		return ERR_DOES_NOT_EXIST
	var next := _state.duplicate(true)
	next["meta"]["tech_points"] = int(next["meta"]["tech_points"]) + Rewards.settlement_points(run)
	next["meta"]["settled_run_ids"].append(run_id)
	next["run"] = {}
	return _commit(next)


func settle_run_tech_points(run_id: String, earned_points: int) -> bool:
	var run: Dictionary = _state["run"]
	if run.get("id") != run_id or Rewards.settlement_points(run) != earned_points:
		return false
	return settle_active_run(run_id) == OK


func _commit(next: Dictionary) -> Error:
	if _load_error != OK:
		return _load_error
	if not _is_valid_state(next):
		return ERR_INVALID_DATA
	next["generation"] = _state["generation"] + 1
	var target := save_path + ".alt" if _live_path == save_path else save_path
	var payload := var_to_bytes(next)
	var temp_path := save_path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_buffer(MAGIC.to_ascii_buffer() + _digest(payload) + payload)
	file.flush()
	var error := file.get_error()
	file.close()
	if not written or error != OK:
		return error if error != OK else ERR_FILE_CANT_WRITE

	# Godot on Windows can remove an existing destination before renaming. Replace
	# only the inactive slot so the last successful commit survives that window.
	error = DirAccess.rename_absolute(temp_path, target)
	if error == OK:
		_state = next
		_live_path = target
	return error


func _empty_state() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": 0,
		"meta": {
			"version": SAVE_VERSION,
			"tech_points": 0,
			"red_map_unlocked": false,
			"branch_nodes": {},
			"settled_run_ids": [],
		},
		"run": {},
	}


func _is_valid_state(state: Variant) -> bool:
	if state is not Dictionary or state.get("version") != SAVE_VERSION:
		return false
	if state.get("generation") is not int or int(state["generation"]) < 0:
		return false
	var meta: Variant = state.get("meta")
	var run: Variant = state.get("run")
	if meta is not Dictionary or run is not Dictionary:
		return false
	if meta.get("branch_nodes") is not Dictionary or meta.get("settled_run_ids") is not Array:
		return false
	if typeof(meta.get("tech_points")) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	if int(meta["tech_points"]) < 0 or typeof(meta.get("red_map_unlocked")) != TYPE_BOOL:
		return false
	for count in meta["branch_nodes"].values():
		if typeof(count) not in [TYPE_INT, TYPE_FLOAT] or int(count) < 0 or int(count) > Tech.NODES_PER_BRANCH:
			return false
	var settled: Array = meta["settled_run_ids"]
	for id in settled:
		if id is not String or id.is_empty():
			return false
	if run.is_empty():
		return true
	var run_id: Variant = run.get("id")
	if run_id is not String or run_id.is_empty() or run_id in settled:
		return false
	return (
		run.get("seed") is int and run.get("maps") is Array and not run["maps"].is_empty()
		and run.get("cleared_nodes") is Array and run.get("quest_states") is Dictionary
		and run.get("pending_cards") is Array and run.get("selected_cards") is Array
		and run.get("effective_clears") is int and run.get("earned_tech_points") is int
		and run.get("upgrade_steps") is int and run.get("weapon_id") is String
		and run.get("red_eligible") is bool
	)


func _digest(payload: PackedByteArray) -> PackedByteArray:
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(payload)
	return hash_context.finish()
