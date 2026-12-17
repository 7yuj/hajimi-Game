extends RefCounted
## Read-only L4 tables. Invalid configuration must stop startup, including release builds.

const ROOT := "res://data/balance/"
const BRANCHES := ["pulse_assault", "light_sniper", "sophon_scatter", "curvature_laser",
	"gravity_collapse", "droplet_resonance", "floating_sentry", "dimensional_blockade"]
const STATS := ["max_health", "damage_percent", "move_speed_percent", "crit_chance_percent", "max_shield"]
const NODES := 20
const KINDS := ["rusher", "sentinel", "interceptor", "warden", "artillery", "elite", "boss"]
const MODE_FIELDS := {
	"pulse_assault": "hit_padding knockback projectile_speed lifetime chain_radius",
	"light_sniper": "charge_seconds hit_padding pierce_count projectile_speed lifetime min_charge charge_floor knockback",
	"sophon_scatter": "hit_padding pellet_count spread_degrees range knockback projectile_speed lifetime",
	"curvature_laser": "range heat_ramp_seconds max_heat_damage_bonus ramp_decay",
	"gravity_collapse": "contact_radius pull_dead_zone projectile_speed lifetime vortex_seconds tick_interval tick_ratio pull_speed echo_delay blast_scale push range",
	"droplet_resonance": "hit_padding knockback bounce_count bounce_radius bounce_damage_retention projectile_speed lifetime bounce_lifetime",
	"floating_sentry": "hit_padding knockback max_drones drone_rate mark_seconds drone_damage_ratio projectile_speed lifetime seek_radius initial_stagger",
	"dimensional_blockade": "wave_half_depth wave_width range trap_seconds trap_radius slow_ratio projectile_speed lifetime push",
}
const MILESTONE_KEYS := {
	"pulse_assault": ["fire_rate_bonus", "critical_chain", "magazine_bonus"],
	"light_sniper": ["charge_speed_bonus", "pierce_bonus", "crit_chance_bonus"],
	"sophon_scatter": ["pellet_bonus", "spread_reduction", "knockback_bonus"],
	"curvature_laser": ["beam_range_bonus", "heat_ramp_speed_bonus", "heat_damage_bonus"],
	"gravity_collapse": ["pull_radius_bonus", "singularity_echo"],
	"droplet_resonance": ["bounce_bonus", "bounce_radius_bonus", "bounce_retention_bonus"],
	"floating_sentry": ["drone_bonus", "mark_seconds_bonus", "drone_rate_bonus"],
	"dimensional_blockade": ["wave_width_bonus", "trap_radius_bonus", "trap_seconds_bonus", "trap_slow_bonus"],
}


static var growth := _load_table("growth_curve")
static var tree := _load_table("tech_tree")
static var weapons := _load_table("weapons")
static var skills := _load_table("weapon_skills")
static var unlocks := _load_table("weapon_unlocks")
static var rewards := _load_table("tech_rewards")
static var units := _load_table("units_balance")
static var encounters := _load_table("encounters")


static func _load_table(id: String) -> Dictionary:
	var path := ROOT + id + ".json"
	var json := JSON.new()
	var file := FileAccess.open(path, FileAccess.READ)
	var issue := "unreadable"
	if file != null:
		if json.parse(file.get_as_text()) == OK:
			issue = validate(id, json.data)
			if issue.is_empty():
				_freeze(json.data)
				return json.data
		else:
			issue = "%d: %s" % [json.get_error_line(), json.get_error_message()]
	var message := path + " · invalid " + issue
	push_error(message)
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null:
		loop.quit(1)
	assert(false, message)
	return {}


static func _freeze(value: Variant) -> void:
	if value is Dictionary or value is Array:
		for key in value:
			_freeze(value[key] if value is Dictionary else key)
		value.make_read_only()


static func _positive(n: Variant, whole := false) -> bool:
	return (n is float or n is int) and is_finite(n) and n > 0 and (not whole or int(n) == n)


static func _fields(d: Variant, keys: String) -> bool:
	if d is not Dictionary:
		return false
	for key in keys.split(" "):
		if not _positive(d.get(key)):
			return false
	return true


static func _list(v: Variant, size := -1) -> bool:
	return v is Array and not v.is_empty() and (size < 0 or v.size() == size)


static func validate(id: String, d: Variant) -> String:
	if d is not Dictionary:
		return "root"
	match id:
		"growth_curve":
			if not _list(d.get("chapters"), 3):
				return "chapters"
			for ch in d.chapters:
				if not _fields(ch, "hp damage"):
					return "chapter multipliers"
			if not _fields(d.get("upgrade"), "step tier overflow_percent"):
				return "upgrade"
			if d.get("cards") is not Dictionary or not _positive(d.cards.get("interval"), true) or d.cards.get("guarantee_special") is not bool:
				return "cards"
			if d.get("threat") is not Dictionary or not _positive(d.threat.get("step"), true) or not _list(d.threat.get("levels"), 27):
				return "threat"
			var last := [0.0, 0.0]
			for row in d.threat.levels:
				if not _list(row, 2) or not _positive(row[0]) or not _positive(row[1]) or row[0] < last[0] or row[1] < last[1]:
					return "threat.levels"
				last = row
		"tech_tree":
			if not _list(d.get("costs"), NODES) or d.get("branches") is not Dictionary or d.branches.size() != BRANCHES.size():
				return "costs or branches"
			if not _list(d.get("weapon_milestones"), 4) or not _positive(d.get("character_interval"), true) or floori(NODES * BRANCHES.size() / float(d.character_interval)) != 10:
				return "milestones"
			if d.weapon_milestones.back() != NODES:
				return "final weapon milestone"
			var previous := 0
			for threshold in d.weapon_milestones:
				if not _positive(threshold, true) or threshold <= previous or threshold > NODES:
					return "weapon_milestones"
				previous = int(threshold)
			for price in d.costs:
				if not _positive(price, true):
					return "costs"
			for branch in BRANCHES:
				if not _list(d.branches.get(branch), NODES):
					return branch
				for row in d.branches[branch]:
					if not _list(row, 2) or row[0] not in STATS or not _positive(row[1]):
						return branch + " node"
		"tech_rewards":
			for key in ["chapter", "completion"]:
				if not _list(d.get(key), 4):
					return key
				for value in d[key]:
					if not _positive(value, true):
						return key
			if not _positive(d.get("red_route_bonus"), true):
				return "red_route_bonus"
		"weapons":
			return _validate_weapons(d)
		"weapon_skills":
			return _validate_skills(d)
		"weapon_unlocks":
			return _validate_unlocks(d)
		"units_balance":
			if not _fields(d.get("enemy_orb"), "projectile_speed lifetime"):
				return "enemy_orb"
			return _validate_units(d)
		"encounters":
			if not _list(d.get("regions"), 3) or not _positive(d.get("elite_from"), true) or not _positive(d.get("extra_elites"), true):
				return "regions / elite policy"
			if not _list(d.get("reinforcements")) or d.reinforcements.size() + d.extra_elites > 3:
				return "reinforcements / spawn capacity"
			for kind in d.reinforcements:
				if kind not in KINDS or kind in ["boss", "elite"]:
					return "reinforcements"
			for i in d.regions.size():
				var region: Variant = d.regions[i]
				if region is not Dictionary or region.get("name") is not String or region.get("boss") not in units.boss_profiles or region.get("nodes") is not Dictionary:
					return "region %d" % i
				var ids := ["battle_1", "battle_2", "battle_3", "battle_4", "elite_1", "boss"]
				if i == 2:
					ids.append("elite_2")
				for node in ids:
					if not _list(region.nodes.get(node)):
						return node
					var bosses := 0
					var elites := 0
					for wave in region.nodes[node]:
						if not _list(wave) or wave.size() > 7:
							return node + " wave"
						for kind in wave:
							if kind not in KINDS:
								return node + " archetype"
						bosses += wave.count("boss")
						elites += wave.count("elite")
					if bosses != int(node == "boss") or (node.begins_with("elite") and elites == 0):
						return node + " composition"
					if node == "boss" and (region.nodes[node].size() != 1 or region.nodes[node][0].size() + d.reinforcements.size() + 1 > 7):
						return "boss support"
		_:
			return "unknown table"
	return ""


static func _validate_units(d: Dictionary) -> String:
	if not _fields(d.get("melee"), "windup_seconds total_cycle start_reach hit_reach arc_half_angle_deg"):
		return "melee"
	if not _fields(d, "base_hp contact_damage boss_contact_damage"):
		return "base_hp / contact_damage"
	for key in ["enemies", "boss_profiles", "attacks", "affixes", "ranged"]:
		if d.get(key) is not Dictionary or d[key].is_empty():
			return key
	if not _fields(d.get("player"), "hp shield speed crit crit_cap crit_mult dash_cd dash_duration dash_speed dash_bonus dash_cap dash_invuln phase_invuln hazard_scale status_scale armor_scale second_wind second_invuln emergency_limit emergency_shield emergency_invuln hit_protect status_protect shield_recovery survival_limit survival_speed"):
		return "player"
	for name in ["reinforced", "accelerated", "overcharged", "phase_guard", "void_tempered"]:
		if name not in d.affixes:
			return "affixes." + name
	for kind in KINDS:
		if not _fields(d.enemies.get(kind), "hp_ratio radius pull knockback") or (kind != "boss" and not _fields(d.enemies[kind], "speed")):
			return "enemies." + kind
	for kind in ["sentinel", "elite", "warden", "artillery"]:
		if not _fields(d.ranged.get(kind), "orbs damage cycle windup") or not _positive(d.ranged[kind].orbs, true) or not _positive(d.ranged[kind].get("arc")) and d.ranged[kind].get("arc") != 0:
			return "ranged." + kind
	for id in d.boss_profiles:
		var profile: Variant = d.boss_profiles[id]
		if not _fields(profile, "speed phase_at") or profile.phase_at >= 1 or profile.get("name") is not String:
			return id
		for key in ["windup", "cooldown", "pull", "knockback", "hazard", "slow", "patterns"]:
			if not _list(profile.get(key), 2):
				return id + "." + key
			for item in profile[key]:
				if key != "patterns":
					if not _positive(item):
						return id + "." + key
				elif not _list(item):
					return id + ".patterns"
				else:
					for pattern in item:
						if not _fields(d.attacks.get(pattern), "orbs arc damage") or not _positive(d.attacks[pattern].orbs, true):
							return "attacks." + str(pattern)
	for id in d.affixes:
		if d.affixes[id] is not Dictionary or d.affixes[id].is_empty():
			return id
		for key in d.affixes[id]:
			if key not in ["health","movement","damage","damage_taken","control_taken","cadence","hazard_taken"] or not _positive(d.affixes[id][key]):
				return id + "." + key
	return ""


static func threat_level(spent: int) -> int:
	return mini(floori(spent / float(growth.threat.step)), growth.threat.levels.size() - 1)


static func scaling(chapter: int, level: int, hp_percent: int, damage_percent: int) -> Vector2:
	var row: Array = growth.threat.levels[level]
	var ch: Dictionary = growth.chapters[chapter - 1]
	return Vector2(ch.hp * row[0] * hp_percent / 100.0, ch.damage * row[1] * damage_percent / 100.0)


static func _validate_weapons(rows: Dictionary) -> String:
	if rows.size() != BRANCHES.size():
		return "weapon count"
	for id in BRANCHES:
		var w: Variant = rows.get(id)
		if not _fields(w, "damage shots_per_second reload_seconds recovery_seconds") or not _positive(w.get("magazine_size"), true):
			return id + ".base"
		if id == "gravity_collapse" and not _positive(w.get("pull_radius")):
			return id + ".pull_radius"
		if not _fields(w.get("mode_parameters"), MODE_FIELDS[id]):
			return id + ".mode_parameters"
		for key in w.mode_parameters:
			var value: Variant = w.mode_parameters[key]
			if key not in MODE_FIELDS[id].split(" ") or not _positive(value, key in ["pierce_count", "pellet_count", "bounce_count", "max_drones"]):
				return id + "." + key
			if key in ["min_charge", "charge_floor", "bounce_damage_retention", "slow_ratio"] and value > 1:
				return id + "." + key
		if not _list(w.get("milestone_bonuses"), tree.weapon_milestones.size()):
			return id + ".milestones"
		for effect in w.milestone_bonuses:
			if effect is not Dictionary or effect.is_empty():
				return id + ".milestone"
			for key in effect:
				if key not in MILESTONE_KEYS[id] or not _positive(effect[key], key in ["magazine_bonus","pierce_bonus","pellet_bonus","bounce_bonus","drone_bonus"]):
					return id + "." + key
	return ""


# Required field names only. ? denotes a Boolean switch.
const SKILL_FIELDS := {
	"pulse_assault": {
		"geometry": "passive_arc_radius active_shock_radius ultimate_radius",
		"passive_base": "window radius hits overload_seconds rate_bonus arc_every arc_targets arc_damage solo_damage",
		"passive_leap": "refresh_seconds refund interval refund_cap",
		"active_base": "angle range damage push shock_seconds arc_damage interval hit_cap",
		"active_leap": "?refill shots duration targets bonus_damage",
		"ultimate_base": "duration arcs_per_second damage",
		"ultimate_leap": "linked_damage interval round_cap final_damage"
	},
	"light_sniper": {
		"geometry": "active_anchor_radius active_beam_range ultimate_length ultimate_width weak_radius_ratio pierce_retention",
		"passive_base": "weak_bonus charge_reduction energy stack_cap",
		"passive_leap": "width_bonus reduction_ignore instant_window instant_shots",
		"active_base": "slide duration beams damage trigger_cap",
		"active_leap": "charges anchor_cap push_radius push anchors_per_shot",
		"ultimate_base": "lock_seconds damage rift_damage interval ticks execute_normal execute_elite",
		"ultimate_leap": "delay radius blast_damage rift_burst"
	},
	"sophon_scatter": {
		"geometry": "active_counter_range",
		"passive_base": "range hits shield shield_cap duration collision_damage stagger",
		"passive_leap": "damage radius hit_cap refund refund_cap",
		"active_base": "angle range damage erase_cap push window targets bonus_damage",
		"active_leap": "dash evade_seconds counter_damage hit_cap",
		"ultimate_base": "radius duration orb_slow windup_bonus bounces damage hit_cap",
		"ultimate_leap": "radius final_damage"
	},
	"curvature_laser": {
		"geometry": "active_sub_range active_link_max_dist ultimate_width normal_vent_seconds overheat_lock_seconds prism_radius",
		"passive_base": "min_heat max_heat damage_bonus shield_per_second perfect_low perfect_high vent_seconds boost_seconds rate_bonus",
		"passive_leap": "radius damage push retain_seconds",
		"active_base": "duration beams interval damage per_second_cap",
		"active_leap": "charges prism_cap link_dps heat_reduction range_bonus",
		"ultimate_base": "duration width_bonus ?piercing trail_damage interval ticks",
		"ultimate_leap": "?side_beam_piercing ?clear_heat final_damage"
	},
	"gravity_collapse": {
		"geometry": "active_link_max_dist active_channel_width active_mirror_offset ultimate_wave_radius",
		"passive_base": "damage_bonus radius_bonus stack_cap resist_damage interval hit_cap vulnerability duration vulnerability_cap",
		"passive_leap": "count radius delay damage interval",
		"active_base": "damage radius duration rift_damage",
		"active_leap": "link_seconds link_damage mirror_points extra_damage_cap",
		"ultimate_base": "radius duration interval damage final_damage damage_per_orb radius_per_orb orb_cap",
		"ultimate_leap": "wave_damage wave_cap slow slow_seconds"
	},
	"droplet_resonance": {
		"geometry": "passive_slash_width ultimate_orbit_radius ultimate_trail_width",
		"passive_base": "speed_bonus crit_bonus stack_cap refund_bounces refund energy refund_cap",
		"passive_leap": "trail_seconds damage hit_cap return_damage",
		"active_base": "count duration radius return_cap",
		"active_leap": "charges beacon_cap split_damage split_cap extra_damage_cap",
		"ultimate_base": "count duration hits damage",
		"ultimate_leap": "trail_damage hit_cap"
	},
	"floating_sentry": {
		"geometry": "active_angle_deg active_range active_defense_radius active_mark_radius ultimate_fence_radius ultimate_outer_range",
		"passive_base": "interval stack_cap rate_bonus reduction_ignore transfer_radius transfer_interval",
		"passive_leap": "min_drones group_damage interval",
		"active_base": "damage defense_seconds interval intercept_cap",
		"active_leap": "count duration dps mark_cap",
		"ultimate_base": "count duration group_dps extra_targets peripheral_dps rate_bonus",
		"ultimate_leap": "field_dps ?full_mark final_damage"
	},
	"dimensional_blockade": {
		"geometry": "active_wave_width active_wave_range active_zone_radius",
		"passive_base": "interval stack_cap delay_bonus damage_per_stack extend_seconds extend_cap",
		"passive_leap": "move_bonus dash_recovery_bonus",
		"active_base": "push damage collapse_damage root_seconds layers duration",
		"active_leap": "delay damage new_layers damage_cap",
		"ultimate_base": "radius duration slow interval damage final_damage execute_normal",
		"ultimate_leap": "elite_boss_bonus vulnerability duration"
	}
}

# Capacity is shared by combat, chapter rewards, save validation and the HUD.
static func skill_capacity(id: String, leaped: bool) -> int:
	var base := int(skills.rules.base_charges)
	return int(skills.weapons[id].active.leap.get("charges", base)) if leaped else base


const SKILL_COUNTS := [
	"hits", "count", "charges", "arc_every", "arc_targets", "beams", "ticks", "targets", "shots",
	"refund", "refund_cap", "arcs_per_second", "instant_shots", "anchors_per_shot", "erase_cap",
	"bounces", "mirror_points", "refund_bounces", "min_drones", "extra_targets", "layers", "new_layers",
]


static func _skill_fields(values: Variant, spec: String) -> bool:
	if values is not Dictionary:
		return false
	var fields := spec.split(" ")
	if values.size() != fields.size():
		return false
	for key in fields:
		if key.begins_with("?"):
			if values.get(key.substr(1)) is not bool:
				return false
		elif not _positive(values.get(key), key in SKILL_COUNTS or (key.ends_with("_cap") and key not in ["shield_cap", "damage_cap", "extra_damage_cap", "extend_cap", "per_second_cap"])):
			return false
		elif key in ["execute_normal", "execute_elite", "weak_radius_ratio", "pierce_retention",
				"reduction_ignore", "orb_slow", "slow", "heat_reduction"] and values[key] > 1:
			return false
		elif key in ["angle", "active_angle_deg"] and values[key] > 360:
			return false
	return true


static func _validate_skills(d: Dictionary) -> String:
	var dual: Variant = d.get("dual_weapon")
	if not _fields(dual, "swap_cooldown escort_drone_damage_scale stowed_heat_decay_per_second burst_checkpoint_seconds sustain_checkpoint_seconds") or dual.escort_drone_damage_scale > 1:
		return "dual_weapon"
	var required := "energy_cap ultimate_cost energy_per_hit_window hit_window_seconds extra_energy_cap default_target_distance aim_width base_charges awakening_hp_ratio burst_seconds burst_multiplier sustain_multiplier"
	if not _fields(d.get("rules"), required) or d.rules.size() != required.split(" ").size() + 1:
		return "rules"
	var initial: Variant = d.rules.get("initial_energy")
	if not (initial is float or initial is int) or not is_finite(initial) or initial < 0 or initial > d.rules.energy_cap:
		return "rules.initial_energy"
	if not _positive(d.rules.base_charges, true) or not _positive(d.rules.energy_cap, true):
		return "rules.base_charges / energy_cap"
	if d.rules.energy_cap != d.rules.ultimate_cost or d.rules.awakening_hp_ratio > 1:
		return "energy / awakening"
	if d.get("weapons") is not Dictionary or d.weapons.size() != BRANCHES.size():
		return "weapons"
	for id in BRANCHES:
		var row: Variant = d.weapons.get(id)
		if row is not Dictionary or not _named(row.get("awakening_name")):
			return id
		if not _skill_fields(row.get("geometry"), SKILL_FIELDS[id].geometry):
			return id + ".geometry"
		for slot in ["passive", "active", "ultimate"]:
			var skill: Variant = row.get(slot)
			if skill is not Dictionary or not _named(skill.get("name")) or not _named(skill.get("leap_name")):
				return id + "." + slot
			if slot == "active" and not _positive(skill.get("cooldown")):
				return id + ".cooldown"
			for stage in ["base", "leap"]:
				var params: Variant = skill.get(stage)
				if not _skill_fields(params, SKILL_FIELDS[id][slot + "_" + stage]):
					return id + "." + slot + "." + stage
		if row.active.leap.get("charges", d.rules.base_charges) < d.rules.base_charges:
			return id + ".active.leap.charges"
		var p: Dictionary = row.passive.base
		if id == "curvature_laser":
			if not (p.min_heat <= p.perfect_low and p.perfect_low < p.perfect_high and p.perfect_high <= p.max_heat and p.max_heat <= 1.0):
				return id + ".passive.base.heat_window"
			var u: Dictionary = row.ultimate.base
			if u.ticks * u.interval > u.duration + 0.000001:
				return id + ".ultimate.base.ticks"
		if id == "light_sniper" and p.charge_reduction * p.stack_cap >= 1:
			return id + ".passive.base.charge_reduction"
	return ""


const UNLOCK_TASK_FIELDS := {
	"restart_voyage": ["clears", "target"],
	"engineer_gift": ["engineer", "target_deliveries", "target_runs"],
	"research_permit": ["tech_spent", "target"],
	"tri_path_synergy": ["ch2_or_clears", "target_weapons", "target_clears"],
	"expedition_veteran": ["clears", "target"],
	"starmap_collector": ["collector", "target_high_clears", "target_high_finales", "target_any_clears"],
}


static func _validate_unlocks(d: Dictionary) -> String:
	if d.get("initial_weapon") not in BRANCHES or not _named(d.get("engineer_quest")):
		return "initial weapon / engineer quest"
	if not _list(d.get("recommended_weapons"), 3) or not _list(d.get("final_high_tiers"), 2):
		return "recommended weapons / final tiers"
	for key in d.recommended_weapons:
		if key not in BRANCHES or key == d.initial_weapon or d.recommended_weapons.count(key) != 1:
			return "recommended weapons"
	for tier in d.final_high_tiers:
		if not _positive(tier, true) or tier >= 4 or d.final_high_tiers.count(tier) != 1:
			return "final tiers"
	if not _list(d.get("tasks"), UNLOCK_TASK_FIELDS.size()):
		return "tasks"
	var ids := {}
	for task in d.tasks:
		if task is not Dictionary:
			return "task"
		var id: Variant = task.get("id")
		if not UNLOCK_TASK_FIELDS.has(id) or ids.has(id) or not _named(task.get("title")) or not _named(task.get("reason")):
			return "task identity"
		ids[id] = true
		var fields: Array = UNLOCK_TASK_FIELDS[id]
		if task.get("type") != fields[0] or task.size() != fields.size() + 3:
			return str(id) + ".type / fields"
		for key in fields.slice(1):
			if not _positive(task.get(key), true):
				return str(id) + "." + key
		match task.type:
			"engineer":
				if task.target_runs > task.target_deliveries:
					return str(id) + ".target_runs"
			"ch2_or_clears":
				if task.target_weapons > BRANCHES.size():
					return str(id) + ".target_weapons"
			"collector":
				if task.target_high_finales > task.target_high_clears or task.target_high_clears >= task.target_any_clears:
					return str(id) + ".targets"
	return ""


static func _named(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()
