extends Node

const Balance = preload("res://scripts/systems/balance_config.gd")
## Commits account and run state together at a node boundary.

const Content = preload("res://scripts/resources/mvp/run_content.tres")
const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const Tech = preload("res://scripts/systems/tech_tree.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")
const Unlocks = preload("res://scripts/systems/weapon_unlock_progress.gd")
const Map = preload("res://scripts/systems/star_map.gd")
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

# One worker owns the inactive snapshot. Never overlap it with a synchronous
# account transaction, and coalesce combat samples while storage is busy.
var _checkpoint_worker: Thread
var _checkpoint_candidate: Dictionary = {}
var _checkpoint_queued: Dictionary = {}
var _checkpoint_target := ""
var _checkpoint_path := ""
var combat_save_error: Error = OK
var last_save_io_usec := 0
var peak_save_io_usec := 0


func _ready() -> void:
	var error := load_state()
	if error != OK:
		push_error("Save state could not be loaded: %s" % error_string(error))


func _process(_delta: float) -> void:
	if _checkpoint_worker != null and not _checkpoint_worker.is_alive():
		_finish_combat_worker()
	_start_combat_worker()


func _exit_tree() -> void:
	flush_combat_checkpoints()


func flush_combat_checkpoints() -> void:
	if _checkpoint_worker != null:
		_finish_combat_worker()
	if not _checkpoint_queued.is_empty():
		_start_combat_worker()
		if _checkpoint_worker != null:
			_finish_combat_worker()


func queue_combat_checkpoint(run: Dictionary) -> Error:
	if _load_error != OK:
		return _load_error
	if _state.run.is_empty() or run.get("id") != _state.run.get("id"):
		return ERR_UNAVAILABLE
	var next := {
		"version": _state["version"],
		"generation": _state["generation"],
		"meta": _state["meta"].duplicate(true),
		"run": run.duplicate(true),
	}
	if not _is_valid_state(next):
		return ERR_INVALID_DATA
	_strip_baselines(next.run)
	_checkpoint_queued = next
	_start_combat_worker()
	return OK


func _start_combat_worker() -> void:
	if _checkpoint_worker != null or _checkpoint_queued.is_empty():
		return
	_checkpoint_candidate = _checkpoint_queued
	_checkpoint_queued = {}
	_checkpoint_candidate.generation = _state.generation + 1
	_checkpoint_path = save_path
	_checkpoint_target = save_path + ".alt" if _live_path == save_path else save_path
	_checkpoint_worker = Thread.new()
	var error := _checkpoint_worker.start(_write_snapshot.bind(_checkpoint_candidate, _checkpoint_target, save_path + ".tmp"))
	if error != OK:
		combat_save_error = error
		_checkpoint_worker = null
		_checkpoint_candidate = {}


func _finish_combat_worker() -> void:
	var result: Vector2i = _checkpoint_worker.wait_to_finish()
	_checkpoint_worker = null
	_note_write(result)
	combat_save_error = result.x as Error
	if combat_save_error == OK and _checkpoint_path == save_path:
		_state = _checkpoint_candidate
		_live_path = _checkpoint_target
	_checkpoint_candidate = {}


func get_total_tech_nodes() -> int:
	return Tech.total_nodes(_state["meta"]["branch_nodes"])


func get_unlocked_character_milestones() -> int:
	return Tech.character_milestones(_state["meta"]["branch_nodes"]).size()


func get_character_mechanisms() -> Array[String]:
	return Tech.character_milestones(_state["meta"]["branch_nodes"])


func get_weapon_mechanisms(branch_id: String) -> Array[String]:
	return Tech.weapon_milestones(_state["meta"]["branch_nodes"], branch_id)


func buy_tech_node(branch_id: String) -> Dictionary:
	flush_combat_checkpoints()
	var next := _state.duplicate(true)
	var purchase := Tech.purchase(next["meta"], branch_id)
	if purchase.is_empty():
		return {"error": ERR_UNAVAILABLE}
	var error := _commit(next)
	if error != OK:
		return {"error": error}
	purchase["error"] = OK
	return purchase


func claim_weapon_task(id: String) -> Error:
	flush_combat_checkpoints()
	var next := _state.duplicate(true)
	var error := Unlocks.claim(next.meta, id)
	return _commit(next) if error == OK else error


func redeem_weapon_pick(id: String) -> Error:
	flush_combat_checkpoints()
	var next := _state.duplicate(true)
	var error := Unlocks.redeem(next.meta, id)
	return _commit(next) if error == OK else error


func weapon_unlock_snapshot() -> Dictionary:
	return Unlocks.ui_snapshot(meta_data)


func active_run() -> Dictionary:
	var run: Dictionary = _state["run"].duplicate(true)
	if run.is_empty():
		return run
	# Rehydrate presentation and balance data from IDs after reading either V2 or V3.
	for map in run["maps"]:
		var profile = Content.map_qualities[map["tier"]]
		map["tier_name"] = profile.display_name
		map["region_name"] = Encounters.region_name(map["chapter"])
		map["enemy_strength_percent"] = profile.enemy_strength_percent
		map["enemy_damage_percent"] = profile.enemy_damage_percent
		map["simultaneous_hazards"] = profile.simultaneous_hazards
	return run


func load_state() -> Error:
	flush_combat_checkpoints()
	combat_save_error = OK
	_state = _empty_state()
	_live_path = ""
	var last_error := OK
	for path in [save_path, save_path + ".alt"]:
		if not FileAccess.file_exists(path):
			continue
		var result := _read_snapshot(path)
		if result["error"] != OK:
			last_error = result["error"]
			continue
		var snapshot: Dictionary = result["state"]
		if snapshot["generation"] > _state["generation"]:
			_state = snapshot
			_live_path = path
	if _live_path.is_empty() and last_error != OK:
		_load_error = last_error
		return _load_error

	if _live_path.is_empty() and save_path == SAVE_PATH and FileAccess.file_exists(META_PATH):
		var legacy: Variant = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
		if legacy is not Dictionary or int(legacy.get("version", 0)) != 1:
			_load_error = ERR_FILE_CORRUPT
			return _load_error
		_state["meta"].erase("tech_spent")
		_state.meta.merge(Unlocks.defaults(true), true)
		_state["meta"].merge(legacy, true)
		_state["meta"]["version"] = SAVE_VERSION
		if not _is_valid_state(_state):
			_load_error = ERR_FILE_CORRUPT
			return _load_error
	var meta: Dictionary = _state["meta"]
	if not meta.has("owned_weapons"):
		meta.merge(Unlocks.defaults(true), true)
	if not meta.has("tech_spent"):
		meta["tech_spent"] = Tech.legacy_spent(meta["branch_nodes"])
	if not _state.run.is_empty():
		_state.run.merge({"threat_level": 0, "secondary_weapon_id": "", "active_slot": "primary", "chapter2_secondary_hit": false})
	_strip_baselines(_state["run"])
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
	if not _is_valid_state(decoded, true) or decoded["generation"] < 1:
		return {"error": ERR_FILE_CORRUPT}
	return {"error": OK, "state": decoded}


func load_meta() -> void:
	load_state()


func save_meta() -> Error:
	flush_combat_checkpoints()
	return _commit(_state.duplicate(true))


func commit_run_boundary(run: Dictionary, unlock_red: bool = false) -> Error:
	flush_combat_checkpoints()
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
	if not _is_valid_state(next):
		return ERR_INVALID_DATA
	Unlocks.record_boundary(next.meta, next.run, _state.run)
	var error := _commit(next)
	if error == OK:
		run.unlock_deliveries = next.run.unlock_deliveries.duplicate()
		run.unlock_ch2_recorded = next.run.unlock_ch2_recorded
	return error


func settle_active_run(run_id: String, won := false) -> Error:
	flush_combat_checkpoints()
	var run: Dictionary = _state["run"]
	if run_id.is_empty():
		return ERR_INVALID_PARAMETER
	if run_id in _state["meta"]["settled_run_ids"]:
		return ERR_ALREADY_EXISTS
	if run.get("id") != run_id:
		return ERR_DOES_NOT_EXIST
	if won and (run.maps.size() != Balance.growth.chapters.size() or Map.BOSS not in run.cleared_nodes or not run.pending_cards.is_empty()):
		return ERR_UNAVAILABLE
	var next := _state.duplicate(true)
	if won:
		Unlocks.record_victory(next.meta, run.maps.back().tier)
	next["meta"]["tech_points"] = int(next["meta"]["tech_points"]) + Rewards.settlement_points(run)
	next["meta"]["settled_run_ids"].append(run_id)
	next["run"] = {}
	return _commit(next)


func settle_run_tech_points(run_id: String, earned_points: int) -> bool:
	var run: Dictionary = _state["run"]
	if run.get("id") != run_id or Rewards.settlement_points(run) != earned_points:
		return false
	return settle_active_run(run_id) == OK


static func _strip_baselines(run: Dictionary) -> void:
	if run.is_empty():
		return
	if run.has("skills"):
		for key in run.skills.keys():
			if key not in ["leaps", "charges", "cooldown", "energy", "bonus", "awakened", "burst", "boss_ratio",
					"primary", "secondary", "swap_remaining", "checkpoint_chapter", "checkpoint_node_id"]:
				run.skills.erase(key)
	for map in run["maps"]:
		for key in ["tier_name", "region_name", "enemy_strength_percent", "enemy_damage_percent",
				"reward_percent", "simultaneous_hazards"]:
			map.erase(key)
		for quest in map["quests"].values():
			quest.erase("reward_weight")


func _commit(next: Dictionary) -> Error:
	if _load_error != OK:
		return _load_error
	if not _is_valid_state(next):
		return ERR_INVALID_DATA
	_strip_baselines(next["run"])
	next["generation"] = _state["generation"] + 1
	var target := save_path + ".alt" if _live_path == save_path else save_path
	var result := _write_snapshot(next, target, save_path + ".tmp")
	_note_write(result)
	var error := result.x as Error
	if error == OK:
		_state = next
		_live_path = target
		combat_save_error = OK
	return error


func _note_write(result: Vector2i) -> void:
	last_save_io_usec = result.y
	peak_save_io_usec = maxi(peak_save_io_usec, result.y)


static func _write_snapshot(next: Dictionary, target: String, temp_path: String) -> Vector2i:
	var started := Time.get_ticks_usec()
	var payload := var_to_bytes(next)
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return Vector2i(FileAccess.get_open_error(), Time.get_ticks_usec() - started)
	var written := file.store_buffer(MAGIC.to_ascii_buffer() + _digest(payload) + payload)
	file.flush()
	var error := file.get_error()
	file.close()
	if not written and error == OK:
		error = ERR_FILE_CANT_WRITE
	# Replace only the inactive slot: Windows may unlink a destination on rename.
	if error == OK:
		error = DirAccess.rename_absolute(temp_path, target)
	return Vector2i(error, Time.get_ticks_usec() - started)


func _empty_state() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": 0,
		"meta": {
			"version": SAVE_VERSION,
			"tech_points": 0,
			"tech_spent": 0,
			"red_map_unlocked": false,
			"branch_nodes": {},
			"settled_run_ids": [],
		}.merged(Unlocks.defaults()),
		"run": {},
	}


func _is_valid_state(state: Variant, reading := false) -> bool:
	if state is not Dictionary or state.get("version") != SAVE_VERSION:
		return false
	if state.get("generation") is not int or int(state["generation"]) < 0:
		return false
	var meta: Variant = state.get("meta")
	var run: Variant = state.get("run")
	if meta is not Dictionary or run is not Dictionary:
		return false
	if (not reading or meta.has("owned_weapons")) and not Unlocks.valid(meta):
		return false
	if meta.get("branch_nodes") is not Dictionary or meta.get("settled_run_ids") is not Array:
		return false
	if typeof(meta.get("tech_points")) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	if int(meta["tech_points"]) < 0 or typeof(meta.get("red_map_unlocked")) != TYPE_BOOL:
		return false
	if meta.has("tech_spent") and (meta["tech_spent"] is not int or meta["tech_spent"] < 0):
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
	if run.has("threat_level") and (run.threat_level is not int or run.threat_level < 0 or run.threat_level >= Balance.growth.threat.levels.size()):
		return false
	var qualified: Variant = run.get("chapter2_secondary_hit", false)
	if run.get("maps") is not Array or run.maps.size() > Balance.growth.chapters.size() or (qualified is bool and qualified and run.maps.size() < 2):
		return false
	for i in run.maps.size():
		var map: Variant = run.maps[i]
		if map is not Dictionary or map.get("chapter") != i + 1 or map.get("tier") is not int or map.tier < 0 or map.tier >= Content.map_qualities.size():
			return false
		if map.get("quests") is not Dictionary or map.get("nodes") is not Dictionary:
			return false
		for quest in map.quests.values():
			if quest is not Dictionary:
				return false
	var secondary: Variant = run.get("secondary_weapon_id", "")
	var slot: Variant = run.get("active_slot", "primary")
	if secondary is not String or (secondary != "" and (secondary not in Balance.BRANCHES or secondary == run.get("weapon_id"))):
		return false
	if slot not in ["primary", "secondary"] or (slot == "secondary" and secondary.is_empty()):
		return false
	if qualified is not bool or (qualified and secondary.is_empty()):
		return false
	if meta.has("owned_weapons") and (run.get("weapon_id") not in meta.owned_weapons or (secondary != "" and secondary not in meta.owned_weapons)):
		return false
	var deliveries: Variant = run.get("unlock_deliveries", [])
	if deliveries is not Array or run.get("unlock_ch2_recorded", false) is not bool:
		return false
	for ch in deliveries:
		if ch is not int or ch < 1 or ch > run.maps.size() or deliveries.count(ch) != 1:
			return false
	if run.has("skills") and not _valid_skills(run.skills, run, reading):
		return false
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


func _valid_skills(state: Variant, run: Dictionary, reading := false) -> bool:
	if state is not Dictionary or state.get("leaps", []) is not Array or run.get("weapon_id") not in Balance.BRANCHES:
		return false
	var slots: Array = state.get("leaps", [])
	for slot in slots:
		if slot not in ["passive", "active", "ultimate"] or slots.count(slot) != 1:
			return false
	if state.get("awakened", false) is not bool:
		return false
	var awake: bool = state.get("awakened", false)
	if awake != (slots.size() == 3) or (awake and run.maps.size() != 3):
		return false
	var rules: Dictionary = Balance.skills.rules
	if not _bounded(state, "burst", rules.burst_seconds if awake else 0.0, reading and awake):
		return false
	if not _bounded(state, "boss_ratio", 1.0, false):
		return false
	if not _bounded(state, "swap_remaining", Balance.skills.dual_weapon.swap_cooldown, reading):
		return false
	if state.has("checkpoint_chapter"):
		var cp_chapter: Variant = state.get("checkpoint_chapter")
		if cp_chapter is not int or cp_chapter < 0 or cp_chapter > Balance.growth.chapters.size():
			return false
	if state.has("checkpoint_node_id") and state.get("checkpoint_node_id") is not String:
		return false
	if not state.has("primary"):
		return not state.has("secondary") and _valid_skill_slot(state, run.weapon_id, slots, reading)
	if not _valid_skill_slot(state.primary, run.weapon_id, slots, reading):
		return false
	var secondary: String = run.get("secondary_weapon_id", "")
	var stowed: Variant = state.get("secondary", {})
	if secondary.is_empty():
		return stowed == {}
	return _valid_skill_slot(stowed, secondary, slots, reading)


func _valid_skill_slot(state: Variant, id: String, slots: Array, reading: bool) -> bool:
	if state is not Dictionary:
		return false
	var row: Dictionary = Balance.skills.weapons[id]
	var cap := Balance.skill_capacity(id, "active" in slots)
	if state.get("charges", cap) is not int or state.get("charges", cap) < 0:
		return false
	if reading and state.has("charges"):
		state.charges = mini(state.charges, cap)
	if state.get("charges", cap) > cap:
		return false
	var limits := {
		"energy": Balance.skills.rules.energy_cap, "bonus": Balance.skills.rules.extra_energy_cap,
		"cooldown": row.active.cooldown, "heat": 1.0, "beam_ramp": 1.0,
		"reload_progress": 1.0, "reload_span": 60.0, "fire_cooldown": 60.0, "fire_recovery": 60.0,
	}
	for key in limits:
		if not _bounded(state, key, limits[key], reading):
			return false
	if state.get("ammo", 0) is not int or state.get("ammo", 0) < 0 or state.get("reloading", false) is not bool or state.get("drones_deployed", false) is not bool or state.get("hot_lock", false) is not bool:
		return false
	var pending_ult: Variant = state.get("pending_ult_end", "")
	if pending_ult is not String or pending_ult not in ["", "overheat", "clear"]:
		return false
	if reading and state.get("charges", cap) == cap and state.has("cooldown"):
		state.cooldown = 0.0
	return true


static func _bounded(data: Dictionary, key: String, maximum: float, clamp_legacy: bool) -> bool:
	var value: Variant = data.get(key, 0.0)
	if not (value is int or value is float) or not is_finite(value) or value < 0:
		return false
	if value > maximum:
		if not clamp_legacy:
			return false
		data[key] = maximum
	return true


static func _digest(payload: PackedByteArray) -> PackedByteArray:
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(payload)
	return hash_context.finish()
