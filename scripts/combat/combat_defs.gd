extends RefCounted

const Balance = preload("res://scripts/systems/balance_config.gd")
## 战斗数值聚合与碰撞层常量。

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
	var global_stats := TechTree.global_stats(branch_nodes)
	var char_milestones := TechTree.character_milestones(branch_nodes)
	var weapon_id := String(run_state.get("weapon_id", "pulse_assault"))
	var weapon_def := _find_weapon(content, weapon_id)
	if weapon_def != null:
		weapon_id = weapon_def.id

	var effects := _gold_card_effects(content, run_state.get("selected_cards", []), weapon_id)
	if weapon_def != null:
		var milestones := TechTree.weapon_milestones(branch_nodes, weapon_id).size()
		for index in mini(milestones, weapon_def.milestone_bonuses.size()):
			var bonuses := weapon_def.milestone_bonuses[index]
			for key in bonuses:
				effects[key] = float(effects.get(key, 0.0)) + float(bonuses[key])
		weapon_def = _effective_weapon(weapon_def, effects)

	var upgrade_steps := int(run_state.get("upgrade_steps", 0))
	var rank: Dictionary = content.weapon_quality.rank(upgrade_steps)
	var tier_idx := int(rank.get("tier", 0))
	var overflow := float(rank.get("overflow_damage_percent", 0.0))
	var capped_steps := clampi(upgrade_steps, 0, content.weapon_quality.max_upgrade_steps())
	var weapon_tier_mult := 1.0 + capped_steps * float(Balance.growth.upgrade.step) + tier_idx * float(Balance.growth.upgrade.tier) + overflow / 100.0
	var dash_cdr := float(effects.get("dash_cooldown_reduction", 0.0))
	if "dash_recovery" in char_milestones:
		dash_cdr += float(Balance.units.player.dash_bonus)

	var damage_bonus := float(global_stats.get("damage_percent", 0.0)) / 100.0
	damage_bonus += float(effects.get("damage_bonus", 0.0))
	var crit_chance := float(Balance.units.player.crit) + float(global_stats.get("crit_chance_percent", 0.0)) / 100.0
	crit_chance += float(effects.get("crit_chance_bonus", 0.0))

	return {
		"weapon_id": weapon_id,
		"threat_level": int(run_state.get("threat_level", 0)),
		"battle_number": int(run_state["effective_clears"]) + 1 if run_state.has("effective_clears") else 0,
		"weapon_def": weapon_def,
		"weapon_effects": effects,
		"weapon_tier_label": content.weapon_quality.label(upgrade_steps),
		"bonus_hp": float(global_stats.get("max_health", 0.0)) + float(effects.get("max_health_bonus", 0.0)),
		"bonus_shield": float(global_stats.get("max_shield", 0.0)) + float(effects.get("max_shield_bonus", 0.0)),
		"move_speed_percent": float(global_stats.get("move_speed_percent", 0.0)) + float(effects.get("move_speed_bonus", 0.0)) * 100.0,
		"damage_mult": weapon_tier_mult * (1.0 + damage_bonus),
		"crit_chance": clampf(crit_chance, 0.0, Balance.units.player.crit_cap),
		"has_double_dash": "double_dash" in char_milestones,
		"has_emergency_shield": "emergency_shield" in char_milestones,
		"has_hazard_resistance": "hazard_resistance" in char_milestones,
		"has_shield_recovery": "shield_recovery" in char_milestones,
		"char_milestones": char_milestones,
		"dash_cdr": clampf(dash_cdr, 0.0, Balance.units.player.dash_cap),
		"shield_on_kill_ratio": float(effects.get("shield_on_kill", 0.0)),
		"env_damage_mult": float(effects.get("environment_damage_multiplier", 0.0)),
		"chain_ratio": float(effects.get("critical_chain", 0.0)),
		"echo_ratio": float(effects.get("singularity_echo", 0.0)),
	}


static func _find_weapon(content: Resource, weapon_id: String) -> WeaponDefinition:
	for weapon in content.weapons:
		if weapon.id == weapon_id:
			return weapon
	if not content.weapons.is_empty():
		return content.weapons[0]
	return null


static func _gold_card_effects(content: Resource, selected: Array, weapon_id: String) -> Dictionary:
	var effects := {}
	for card in content.gold_cards:
		if not card.weapon_id.is_empty() and card.weapon_id != weapon_id:
			continue
		var count := selected.count(card.id)
		if card.max_copies > 0:
			count = mini(count, card.max_copies)
		if count > 0:
			effects[card.effect_id] = float(effects.get(card.effect_id, 0.0)) + count * card.magnitude
	return effects


static func _effective_weapon(base: WeaponDefinition, effects: Dictionary) -> WeaponDefinition:
	var runtime := base.duplicate() as WeaponDefinition
	runtime.shots_per_second *= 1.0 + float(effects.get("fire_rate_bonus", 0.0))
	runtime.magazine_size += int(effects.get("magazine_bonus", 0))
	runtime.pull_radius += float(effects.get("pull_radius_bonus", 0.0))
	return runtime
