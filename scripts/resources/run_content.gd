extends Resource

const Balance = preload("res://scripts/systems/balance_config.gd")

const WeaponDefinition = preload("res://scripts/resources/weapon_definition.gd")
const WeaponQuality = preload("res://scripts/resources/weapon_quality.gd")
const GoldCard = preload("res://scripts/resources/gold_card.gd")
const MapQuality = preload("res://scripts/resources/map_quality.gd")
const NpcQuest = preload("res://scripts/resources/npc_quest.gd")

@export var weapons: Array[WeaponDefinition]
@export var weapon_quality: WeaponQuality
@export var gold_cards: Array[GoldCard]
@export var map_qualities: Array[MapQuality]
@export var npc_quests: Array[NpcQuest]

## Optional +2 steps count as one clear and never stack together.
@export var bonus_elites: bool = false
@export var bonus_bosses: bool = false
@export var bonus_red_maps: bool = false


func has_weapon(weapon_id: String) -> bool:
	for weapon in weapons:
		if weapon.id == weapon_id:
			return true
	return false


func card_choices(weapon_id: String, selected: Array, seed_value: int, secondary_weapon_id: String = "") -> Array[String]:
	var candidates: Array[GoldCard] = []
	for card in gold_cards:
		if not card.weapon_id.is_empty() and card.weapon_id not in [weapon_id, secondary_weapon_id]:
			continue
		if card.max_copies == 0 or selected.count(card.id) < card.max_copies:
			candidates.append(card)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var choices: Array[String] = []
	var specials: Array[String] = []
	if Balance.growth.cards.guarantee_special:
		for card in candidates:
			if not card.weapon_id.is_empty() and card.weapon_id in [weapon_id, secondary_weapon_id]:
				specials.append(card.id)
	for _index in mini(3, candidates.size()):
		var index := rng.randi_range(0, candidates.size() - 1)
		choices.append(candidates[index].id)
		candidates.remove_at(index)
	if not specials.is_empty() and not choices.any(func(id: String): return id in specials):
		choices[rng.randi_range(0, choices.size() - 1)] = specials[rng.randi_range(0, specials.size() - 1)]
	return choices
