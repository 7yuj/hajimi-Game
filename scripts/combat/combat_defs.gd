extends RefCounted
## 战斗数值聚合与碰撞层常量：将 RunContent、WeaponQuality、TechTree 与金卡效果统一为运行时字典。

const TechTree = preload("res://scripts/systems/tech_tree.gd")
const WeaponDefinition = preload("res://scripts/resources/weapon_definition.gd")

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 4
const LAYER_PLAYER_PROJ := 8
const LAYER_ENEMY_PROJ := 16
const LAYER_INTERACT := 32


static func build_combat_modifiers(content: Resource, run_state: Dictionary, meta_data: Dictionary) -> Dictionary:
	var branch_nodes: Dictionary = meta_data.get("branch_nodes", {})
	var global_stats: Dictionary = TechTree.global_stats(branch_nodes)
	var char_milestones: Array[String] = TechTree.character_milestones(branch_nodes)

	var weapon_id: String = String(run_state.get("weapon_id", "pulse_assault"))
	var upgrade_steps: int = int(run_state.get("upgrade_steps", 0))
	var rank: Dictionary = content.weapon_quality.rank(upgrade_steps)
	var tier_idx: int = int(rank.get("tier", 0))
	var overflow_pct: float = float(rank.get("overflow_damage_percent", 0.0))
	var weapon_tier_mult: float = 1.0 + float(upgrade_steps) * 0.08 + float(tier_idx) * 0.10 + overflow_pct / 100.0

	var shield_on_kill_ratio: float = 0.0
	var dash_cdr: float = 0.0
	var env_damage_mult: float = 0.0
	var chain_ratio: float = 0.0
	var echo_ratio: float = 0.0

	var selected_cards: Array = run_state.get("selected_cards", [])
	for card_id_var in selected_cards:
		var cid: String = String(card_id_var)
		for card in content.gold_cards:
			if card.id == cid:
				match card.effect_id:
					"shield_on_kill":
						shield_on_kill_ratio += card.magnitude
					"dash_cooldown_reduction":
						dash_cdr += card.magnitude
					"environment_damage_multiplier":
						env_damage_mult += card.magnitude
					"critical_chain":
						chain_ratio += card.magnitude
					"singularity_echo":
						echo_ratio += card.magnitude

	if "dash_recovery" in char_milestones:
		dash_cdr += 0.12
	dash_cdr = clampf(dash_cdr, 0.0, 0.60)

	var weapon_def: WeaponDefinition = null
	for w in content.weapons:
		if w.id == weapon_id:
			weapon_def = w
			break
	if weapon_def == null and content.weapons.size() > 0:
		weapon_def = content.weapons[0]
		weapon_id = weapon_def.id

	var damage_mult: float = weapon_tier_mult * (1.0 + float(global_stats.get("damage_percent", 0.0)) / 100.0)
	var crit_chance: float = clampf(0.08 + float(global_stats.get("crit_chance_percent", 0.0)) / 100.0, 0.0, 0.75)

	return {
		"weapon_id": weapon_id,
		"weapon_def": weapon_def,
		"weapon_tier_label": content.weapon_quality.label(upgrade_steps),
		"bonus_hp": float(global_stats.get("max_health", 0.0)),
		"bonus_shield": float(global_stats.get("max_shield", 0.0)),
		"move_speed_percent": float(global_stats.get("move_speed_percent", 0.0)),
		"damage_mult": damage_mult,
		"crit_chance": crit_chance,
		"has_double_dash": "double_dash" in char_milestones,
		"has_emergency_shield": "emergency_shield" in char_milestones,
		"has_hazard_resistance": "hazard_resistance" in char_milestones,
		"has_shield_recovery": "shield_recovery" in char_milestones,
		"dash_cdr": dash_cdr,
		"shield_on_kill_ratio": shield_on_kill_ratio,
		"env_damage_mult": env_damage_mult,
		"chain_ratio": chain_ratio,
		"echo_ratio": echo_ratio,
	}
