extends Node

const Balance = preload("res://scripts/systems/balance_config.gd")
## Scene-facing entry points for chapter, node, quest and card transitions.

const Map = preload("res://scripts/systems/star_map.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")
const Content = preload("res://scripts/resources/run_content.gd")
const Store = preload("res://scripts/autoload/save_manager.gd")

enum StarMapTier { WHITE, GREEN, GOLD, RED }

static var GOLD_CARD_INTERVAL := int(Balance.growth.cards.interval)

@export var content: Content = preload("res://scripts/resources/mvp/run_content.tres")

var state_store: Store
var _run: Dictionary = {}

var current_chapter: int:
	get:
		return maxi(_run.get("maps", []).size(), 1)

var current_map_tier: StarMapTier:
	get:
		return int(_map().get("tier", StarMapTier.WHITE)) as StarMapTier

var valid_clears_count: int:
	get:
		return _run.get("effective_clears", 0)

var weapon_upgrade_steps: int:
	get:
		return _run.get("upgrade_steps", 0)

var red_map_unlocked: bool:
	get:
		return state_store != null and state_store.meta_data["red_map_unlocked"]


func _ready() -> void:
	if (content.map_qualities.size() != StarMapTier.size() or content.weapon_quality == null
			or content.weapon_quality.names.size() != content.weapon_quality.subtiers.size()
			or content.weapon_quality.max_upgrade_steps() < 0):
		push_error("Invalid V3 map or weapon quality resources")
		get_tree().quit(1)
		return
	for quality in content.map_qualities:
		for id in quality.enemy_affix_weights:
			if id not in Balance.units.affixes or quality.enemy_affix_weights[id] <= 0:
				push_error("Invalid affix pool: " + str(id))
				get_tree().quit(1)
				return
		if quality.enemy_strength_percent <= 0 or quality.enemy_damage_percent <= 0:
			push_error("Missing V3 map multipliers: " + quality.display_name)
			get_tree().quit(1)
			return
	if state_store == null:
		state_store = get_node("/root/SaveManager") as Store
	restore_run()


func restore_run() -> void:
	_run = state_store.active_run()


func get_run_state() -> Dictionary:
	return _run.duplicate(true)


func get_weapon_tier_label(steps: int = weapon_upgrade_steps) -> String:
	return content.weapon_quality.label(steps)


func should_trigger_gold_card(clears: int = valid_clears_count) -> bool:
	return clears > 0 and clears % GOLD_CARD_INTERVAL == 0


func start_choices(seed_value: int) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	for tier in Map.start_options():
		choices.append(Map.generate(content, seed_value, 1, tier))
	return choices


func begin_run(seed_value: int, tier: int, weapon_id: String, secondary_weapon_id: String = "") -> Error:
	if not _run.is_empty():
		return ERR_ALREADY_IN_USE
	if tier not in Map.start_options() or not content.has_weapon(weapon_id):
		return ERR_INVALID_PARAMETER
	var owned: Array = state_store.meta_data.owned_weapons
	if weapon_id not in owned or (not secondary_weapon_id.is_empty() and (
			secondary_weapon_id == weapon_id or secondary_weapon_id not in owned or not content.has_weapon(secondary_weapon_id))):
		return ERR_INVALID_PARAMETER
	var map := Map.generate(content, seed_value, 1, tier)
	if map.is_empty():
		return ERR_INVALID_DATA
	var next := {
		"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"seed": seed_value,
		"started_at_unix": int(Time.get_unix_time_from_system()),
		"weapon_id": weapon_id,
		"secondary_weapon_id": secondary_weapon_id,
		"active_slot": "primary",
		"chapter2_secondary_hit": false,
		"threat_level": Balance.threat_level(state_store.meta_data["tech_spent"]),
		"maps": [map],
		"red_eligible": red_map_unlocked,
		"cleared_nodes": [],
		"quest_states": {},
		"completed_quests_total": 0,
		"effective_clears": 0,
		"upgrade_steps": 0,
		"earned_tech_points": 0,
		"pending_cards": [],
		"selected_cards": [],
	}
	return _commit(next)


# Older expeditions catch up missing chapter choices before entering the map.
func leap_choices() -> Array:
	if _run.is_empty() or not _run.pending_cards.is_empty():
		return []
	var earned := mini(2, current_chapter - 1 + int(Map.BOSS in _run.cleared_nodes))
	var selected: Array = _run.get("skills", {}).get("leaps", [])
	if selected.size() >= earned:
		return []
	return ["passive", "active", "ultimate"].filter(func(slot): return slot not in selected)


func choose_leap(slot: String) -> Error:
	if slot not in leap_choices():
		return ERR_UNAVAILABLE
	var next := get_run_state()
	var state: Dictionary = next.get("skills", {})
	var slots: Array = state.get("leaps", [])
	slots.append(slot)
	state.leaps = slots
	if slot == "active":
		if state.has("primary"):
			_grant_leaped_capacity(state.primary, next.weapon_id)
			var secondary: String = next.get("secondary_weapon_id", "")
			if not secondary.is_empty():
				_grant_leaped_capacity(state.secondary, secondary)
		else:
			_grant_leaped_capacity(state, next.weapon_id)
	next.skills = state
	return _commit(next)


static func _grant_leaped_capacity(slot: Dictionary, id: String) -> void:
	if slot.has("charges"):
		slot.charges += Balance.skill_capacity(id, true) - Balance.skill_capacity(id, false)


func checkpoint_awakening(state: Dictionary) -> Error:
	if current_chapter != 3 or not can_enter_node(Map.BOSS) or not state.get("awakened", false):
		return ERR_UNAVAILABLE
	return checkpoint_combat(state, true)


func checkpoint_combat(state: Dictionary, immediate := false) -> Error:
	if not _can_progress():
		return ERR_UNAVAILABLE
	var next := get_run_state()
	_apply_combat_state(next, state)
	if immediate:
		return _commit(next)
	var error := state_store.queue_combat_checkpoint(next)
	if error == OK:
		_run = next
	return error


static func _apply_combat_state(run: Dictionary, state: Dictionary) -> void:
	run.skills = state.duplicate(true)
	run.active_slot = run.skills.get("active_slot", run.get("active_slot", "primary"))
	run.chapter2_secondary_hit = run.get("chapter2_secondary_hit", false) or run.skills.get("chapter2_secondary_hit", false)
	run.skills.erase("active_slot")
	run.skills.erase("chapter2_secondary_hit")


func next_chapter_choices() -> Array[int]:
	if _run.is_empty() or Map.BOSS not in _run["cleared_nodes"] or not _run["pending_cards"].is_empty():
		return []
	return Map.next_options(current_chapter, current_map_tier, _run["red_eligible"])


func advance_chapter(tier: int) -> Error:
	if not leap_choices().is_empty() or tier not in next_chapter_choices():
		return ERR_UNAVAILABLE
	var map := Map.generate(content, _run["seed"], current_chapter + 1, tier)
	if map.is_empty():
		return ERR_INVALID_DATA
	var next := get_run_state()
	next["maps"].append(map)
	next["cleared_nodes"] = []
	next["completed_quests_total"] = completed_quest_count(_run)
	next["quest_states"] = {}
	return _commit(next)


func can_enter_node(node_id: String) -> bool:
	if _run.is_empty():
		return false
	return Map.can_enter(_map(), _run["cleared_nodes"], node_id)


func clear_node(node_id: String, skill_state: Dictionary = {}) -> Error:
	if not _can_progress():
		return ERR_UNAVAILABLE
	if node_id in _run["cleared_nodes"]:
		return ERR_ALREADY_EXISTS
	if not can_enter_node(node_id):
		return ERR_UNAVAILABLE
	var map := _map()
	var kind: String = map["nodes"][node_id]["kind"]
	if kind in [Map.START, Map.NPC_OFFER, Map.NPC_TURN_IN]:
		return ERR_INVALID_PARAMETER

	var next := get_run_state()
	if not skill_state.is_empty():
		_apply_combat_state(next, skill_state)
	next["cleared_nodes"].append(node_id)
	next["earned_tech_points"] += Rewards.clear_points(map, kind)
	if kind == Map.BOSS and current_chapter == Map.ELITE_COUNTS.size():
		next["earned_tech_points"] += Rewards.completion_points(next["maps"])
	if Map.is_effective(kind):
		next["effective_clears"] += 1
		next["upgrade_steps"] += _upgrade_for(kind)
		if should_trigger_gold_card(next["effective_clears"]):
			if not _offer_card(next, "clear:%d" % next["effective_clears"]):
				return ERR_INVALID_DATA
	var unlock_red := kind == Map.BOSS and current_map_tier == StarMapTier.GOLD
	return _commit(next, unlock_red)


func accept_quest(quest_id: String) -> Error:
	if not _can_progress():
		return ERR_UNAVAILABLE
	var quest: Dictionary = _map()["quests"].get(quest_id, {})
	if quest.is_empty() or not can_enter_node(quest["offer"]):
		return ERR_UNAVAILABLE
	if _run["quest_states"].has(quest_id):
		return ERR_ALREADY_EXISTS
	var next := get_run_state()
	next["quest_states"][quest_id] = {"status": "accepted", "materials": []}
	next["cleared_nodes"].append(quest["offer"])
	return _commit(next)


func collect_quest_material(quest_id: String, node_id: String) -> Error:
	if not _can_progress():
		return ERR_UNAVAILABLE
	var state: Dictionary = _run["quest_states"].get(quest_id, {})
	var quest: Dictionary = _map()["quests"].get(quest_id, {})
	if state.get("status") != "accepted" or node_id not in quest.get("materials", []):
		return ERR_UNAVAILABLE
	if node_id not in _run["cleared_nodes"]:
		return ERR_UNAVAILABLE
	if node_id in state["materials"]:
		return ERR_ALREADY_EXISTS
	var next := get_run_state()
	next["quest_states"][quest_id]["materials"].append(node_id)
	return _commit(next)


func turn_in_quest(quest_id: String) -> Error:
	if not _can_progress():
		return ERR_UNAVAILABLE
	var state: Dictionary = _run["quest_states"].get(quest_id, {})
	var map := _map()
	var quest: Dictionary = map["quests"].get(quest_id, {})
	if state.get("status") != "accepted" or not can_enter_node(quest.get("turn_in", "")):
		return ERR_UNAVAILABLE
	for node_id in quest["materials"]:
		if node_id not in state["materials"]:
			return ERR_UNAVAILABLE
	var next := get_run_state()
	next["completed_quests_total"] = completed_quest_count(_run) + 1
	next["quest_states"][quest_id]["status"] = "completed"
	next["cleared_nodes"].append(quest["turn_in"])
	if quest["grants_gold_card"] and not _offer_card(next, "npc:%d:%s" % [current_chapter, quest_id]):
		return ERR_INVALID_DATA
	return _commit(next)


func abandon_quest(quest_id: String) -> Error:
	if not _can_progress() or _run["quest_states"].get(quest_id, {}).get("status") != "accepted":
		return ERR_UNAVAILABLE
	var next := get_run_state()
	next["quest_states"][quest_id]["status"] = "abandoned"
	return _commit(next)


func completed_quest_count(run: Dictionary) -> int:
	if run.has("completed_quests_total"):
		return int(run["completed_quests_total"])
	var completed := 0
	var states: Dictionary = run.get("quest_states", {})
	for state in states.values():
		if state.get("status") == "completed":
			completed += 1
	return completed


func unfinished_quests() -> Array[String]:
	var pending: Array[String] = []
	var quests: Dictionary = _run.get("quest_states", {})
	for id in quests:
		if quests[id]["status"] == "accepted":
			pending.append(id)
	return pending


func choose_gold_card(card_id: String) -> Error:
	if _run.is_empty() or _run["pending_cards"].is_empty():
		return ERR_UNAVAILABLE
	if card_id not in _run["pending_cards"][0]["choices"]:
		return ERR_INVALID_PARAMETER
	var next := get_run_state()
	next["pending_cards"].pop_front()
	next["selected_cards"].append(card_id)
	return _commit(next)


func finish_run(won: bool) -> Error:
	if _run.is_empty():
		return ERR_DOES_NOT_EXIST
	if won and (
		current_chapter != Map.ELITE_COUNTS.size() or Map.BOSS not in _run["cleared_nodes"]
		or not _run["pending_cards"].is_empty()
	):
		return ERR_UNAVAILABLE
	var error := state_store.settle_active_run(_run["id"], won)
	if error == OK:
		_run = {}
	return error


func _map() -> Dictionary:
	var maps: Array = _run.get("maps", [])
	return {} if maps.is_empty() else maps.back()


func _can_progress() -> bool:
	return (
		not _run.is_empty() and _run["pending_cards"].is_empty()
		and Map.BOSS not in _run["cleared_nodes"]
	)


func _upgrade_for(kind: String) -> int:
	if (
		(kind == Map.ELITE and content.bonus_elites)
		or (kind == Map.BOSS and content.bonus_bosses)
		or (current_map_tier == StarMapTier.RED and content.bonus_red_maps)
	):
		return 2
	return 1


func _offer_card(run: Dictionary, source: String) -> bool:
	var seed_value := hash([run["seed"], source])
	var choices := content.card_choices(run["weapon_id"], run["selected_cards"], seed_value, run.get("secondary_weapon_id", ""))
	if choices.size() != 3:
		return false
	run["pending_cards"].append({"source": source, "choices": choices})
	return true


func _commit(next: Dictionary, unlock_red: bool = false) -> Error:
	var error := state_store.commit_run_boundary(next, unlock_red)
	if error == OK:
		_run = next
	return error
