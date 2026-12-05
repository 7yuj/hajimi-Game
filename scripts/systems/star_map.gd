extends RefCounted

const Content = preload("res://scripts/resources/run_content.gd")
const Encounters = preload("res://scripts/combat/encounter_catalog.gd")

enum Tier { WHITE, GREEN, GOLD, RED }

const START := "start"
const BOSS := "boss"
const BATTLE := "battle"
const ELITE := "elite"
const PUZZLE := "puzzle"
const RESOURCE := "resource"
const NPC_OFFER := "npc_offer"
const NPC_TURN_IN := "npc_turn_in"

const NORMAL_COUNT := 4
const ELITE_COUNTS := [1, 1, 2]
const MAX_NPCS := 2


static func start_options() -> Array[int]:
	return [Tier.WHITE, Tier.GREEN, Tier.GOLD]


static func next_options(chapter: int, tier: int, red_eligible: bool) -> Array[int]:
	if chapter < 1 or chapter >= ELITE_COUNTS.size() or tier < Tier.WHITE or tier > Tier.RED:
		return []
	var options: Array[int] = [tier]
	if tier < Tier.GOLD or (tier == Tier.GOLD and red_eligible):
		options.append(tier + 1)
	return options


static func generate(content: Content, seed_value: int, chapter: int, tier: int) -> Dictionary:
	if chapter < 1 or chapter > ELITE_COUNTS.size() or tier < Tier.WHITE or tier > Tier.RED:
		return {}
	if chapter == 1 and tier == Tier.RED:
		return {}

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, chapter, tier])
	var profile := content.map_qualities[tier]
	var pool := Array(profile.affix_pool)
	var affixes: Array[String] = []
	for _index in mini(profile.elite_affix_count, pool.size()):
		affixes.append(String(pool.pop_at(rng.randi_range(0, pool.size() - 1))))

	var nodes := {START: {"kind": START, "links": []}}
	var normals: Array[String] = []
	for index in range(1, NORMAL_COUNT + 1):
		var id := "battle_%d" % index
		_add_node(nodes, id, BATTLE, START)
		normals.append(id)

	var ordered_normals := normals.duplicate()
	for index in range(ordered_normals.size() - 1, 0, -1):
		var swap_index := rng.randi_range(0, index)
		var previous: String = ordered_normals[index]
		ordered_normals[index] = ordered_normals[swap_index]
		ordered_normals[swap_index] = previous

	for index in ELITE_COUNTS[chapter - 1]:
		var elite_id := "elite_%d" % (index + 1)
		_add_node(nodes, elite_id, ELITE, ordered_normals[index * 2])
		_connect(nodes, elite_id, ordered_normals[index * 2 + 1])
	_add_node(nodes, BOSS, BOSS, "elite_1")
	if ELITE_COUNTS[chapter - 1] > 1:
		_connect(nodes, BOSS, "elite_2")

	_add_node(nodes, "resupply", RESOURCE, ordered_normals[0])
	_add_node(nodes, "puzzle", PUZZLE, ordered_normals[1])

	var quests: Dictionary = {}
	var quest_pool := content.npc_quests.duplicate()
	var npc_count := mini(quest_pool.size(), MAX_NPCS)
	if chapter > 1:
		npc_count = rng.randi_range(0, npc_count)
	for index in npc_count:
		var quest = quest_pool.pop_at(rng.randi_range(0, quest_pool.size() - 1))
		var offer := "npc_offer_%d" % (index + 1)
		var turn_in := "npc_turn_in_%d" % (index + 1)
		_add_node(nodes, offer, NPC_OFFER, START)
		_add_node(nodes, turn_in, NPC_TURN_IN, "elite_1")
		var materials: Array[String] = []
		for material_index in quest.material_count:
			materials.append(ordered_normals[(index + material_index) % NORMAL_COUNT])
		quests[quest.id] = {
			"offer": offer,
			"materials": materials,
			"turn_in": turn_in,
			"material_id": quest.material_id,
			"reward_weight": quest.reward_weight,
			"grants_gold_card": quest.grants_gold_card and tier >= Tier.GOLD,
		}

	var map := {
		"chapter": chapter,
		"tier": tier,
		"tier_name": profile.display_name,
		"region_name": Encounters.region_name(chapter),
		"enemy_affixes": _roll_enemy_affixes(profile.enemy_affix_weights, profile.elite_affix_count, hash([seed_value, chapter, tier, "enemy"])),
		"reward_percent": profile.reward_percent,
		"enemy_strength_percent": profile.enemy_strength_percent,
		"simultaneous_hazards": profile.simultaneous_hazards,
		"affixes": affixes,
		"nodes": nodes,
		"quests": quests,
	}
	if not validate(map).is_empty():
		return {}
	return map


static func _roll_enemy_affixes(weights: Dictionary, limit: int, seed_value: int) -> Array[String]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pool := weights.keys()
	pool.sort()
	var selected: Array[String] = []
	for _pick in mini(limit, pool.size()):
		var total := 0
		for id in pool:
			total += maxi(int(weights[id]), 0)
		if total == 0:
			break
		var roll := rng.randi_range(1, total)
		for index in pool.size():
			roll -= maxi(int(weights[pool[index]]), 0)
			if roll <= 0:
				selected.append(String(pool.pop_at(index)))
				break
	return selected


static func is_effective(kind: String) -> bool:
	return kind == BATTLE or kind == ELITE or kind == BOSS


static func can_enter(map: Dictionary, cleared: Array, id: String) -> bool:
	var nodes: Dictionary = map.get("nodes", {})
	if not nodes.has(id):
		return false
	if id in cleared or id == START:
		return true
	if id == BOSS:
		for node_id in nodes:
			if node_id != BOSS and is_effective(nodes[node_id]["kind"]) and node_id not in cleared:
				return false
	for neighbor in nodes[id]["links"]:
		if neighbor == START or neighbor in cleared:
			return true
	return false


static func validate(map: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	var chapter := int(map.get("chapter", 0))
	var nodes: Dictionary = map.get("nodes", {})
	var quests: Dictionary = map.get("quests", {})
	if chapter < 1 or chapter > ELITE_COUNTS.size() or not nodes.has(START) or not nodes.has(BOSS):
		errors.append("Missing start, Boss, or valid chapter.")
		return errors
	if nodes[START]["kind"] != START or nodes[BOSS]["kind"] != BOSS:
		errors.append("Invalid start or Boss node kind.")

	var normal_count := 0
	var elite_count := 0
	var boss_count := 0
	for id in nodes:
		var node: Dictionary = nodes[id]
		match node["kind"]:
			BATTLE:
				normal_count += 1
			ELITE:
				elite_count += 1
			BOSS:
				boss_count += 1
		var seen: Dictionary = {}
		for neighbor in node["links"]:
			if neighbor == id or seen.has(neighbor) or not nodes.has(neighbor):
				errors.append("Invalid link from %s to %s." % [id, neighbor])
			elif id not in nodes[neighbor]["links"]:
				errors.append("Link from %s to %s has no return route." % [id, neighbor])
			seen[neighbor] = true
	if normal_count != NORMAL_COUNT or elite_count != ELITE_COUNTS[chapter - 1] or boss_count != 1:
		errors.append("Incorrect battle counts for chapter %d." % chapter)

	# Removing the Boss from traversal proves that optional tasks and mandatory fights
	# never need to pass through the chapter exit first.
	var reached := {START: true}
	var queue: Array = [START]
	while not queue.is_empty():
		var current: String = queue.pop_front()
		for neighbor in nodes[current]["links"]:
			if neighbor != BOSS and nodes.has(neighbor) and not reached.has(neighbor):
				reached[neighbor] = true
				queue.append(neighbor)
	if reached.size() != nodes.size() - 1:
		errors.append("Some nodes cannot be reached before the Boss.")
	var boss_reachable := false
	for neighbor in nodes[BOSS]["links"]:
		if reached.has(neighbor):
			boss_reachable = true
	if not boss_reachable:
		errors.append("Boss is unreachable.")

	if quests.size() > MAX_NPCS:
		errors.append("Too many NPC quests.")
	for id in quests:
		var quest: Dictionary = quests[id]
		var offer: String = quest["offer"]
		var turn_in: String = quest["turn_in"]
		var materials: Array = quest["materials"]
		if not reached.has(offer) or nodes[offer]["kind"] != NPC_OFFER:
			errors.append("Quest %s has no reachable offer." % id)
		if not reached.has(turn_in) or nodes[turn_in]["kind"] != NPC_TURN_IN:
			errors.append("Quest %s has no reachable hand-in." % id)
		var unique: Dictionary = {}
		for material in materials:
			if unique.has(material) or not reached.has(material) or nodes[material]["kind"] != BATTLE:
				errors.append("Quest %s has an invalid material node." % id)
			unique[material] = true
		if materials.is_empty():
			errors.append("Quest %s has no materials." % id)
	return errors


static func _add_node(nodes: Dictionary, id: String, kind: String, parent: String) -> void:
	nodes[id] = {"kind": kind, "links": []}
	_connect(nodes, id, parent)


static func _connect(nodes: Dictionary, first: String, second: String) -> void:
	nodes[first]["links"].append(second)
	nodes[second]["links"].append(first)
