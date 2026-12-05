extends RefCounted

const BRANCHES := [
	"pulse_assault", "light_sniper", "sophon_scatter", "curvature_laser",
	"gravity_collapse", "droplet_resonance", "floating_sentry", "dimensional_blockade",
]
const NODES_PER_BRANCH := 20
const WEAPON_MILESTONES := [5, 10, 15, 20]
const CHARACTER_INTERVAL := 15
const CHARACTER_MECHANISMS := [
	"double_dash", "emergency_shield", "hazard_resistance", "shield_recovery",
	"dash_recovery", "second_wind", "status_resistance", "phase_step",
	"adaptive_armor", "survival_instinct",
]

enum Stat { HEALTH, DAMAGE, MOVE, CRIT, SHIELD }

const STAT_KEYS := ["max_health", "damage_percent", "move_speed_percent", "crit_chance_percent", "max_shield"]
const NODE_COSTS := [1, 2, 3, 4]

# Each row is one five-node band. Node IDs are the existing branch and position.
const NODE_VALUES := {
	"pulse_assault": [
		[Stat.HEALTH, 2.0], [Stat.DAMAGE, 1.0], [Stat.MOVE, 0.5], [Stat.CRIT, 0.5], [Stat.SHIELD, 2.0],
		[Stat.DAMAGE, 1.2], [Stat.SHIELD, 2.0], [Stat.HEALTH, 3.0], [Stat.CRIT, 0.7], [Stat.MOVE, 0.6],
		[Stat.DAMAGE, 1.4], [Stat.CRIT, 0.8], [Stat.SHIELD, 2.5], [Stat.HEALTH, 3.0], [Stat.MOVE, 0.7],
		[Stat.DAMAGE, 1.6], [Stat.CRIT, 1.0], [Stat.SHIELD, 3.0], [Stat.HEALTH, 4.0], [Stat.MOVE, 0.8],
	],
	"light_sniper": [
		[Stat.CRIT, 0.7], [Stat.DAMAGE, 1.0], [Stat.HEALTH, 2.0], [Stat.MOVE, 0.4], [Stat.SHIELD, 2.0],
		[Stat.CRIT, 0.9], [Stat.DAMAGE, 1.2], [Stat.SHIELD, 2.0], [Stat.HEALTH, 2.5], [Stat.MOVE, 0.5],
		[Stat.CRIT, 1.1], [Stat.DAMAGE, 1.4], [Stat.MOVE, 0.6], [Stat.HEALTH, 3.0], [Stat.SHIELD, 2.5],
		[Stat.CRIT, 1.3], [Stat.DAMAGE, 1.6], [Stat.SHIELD, 3.0], [Stat.HEALTH, 3.5], [Stat.MOVE, 0.6],
	],
	"sophon_scatter": [
		[Stat.HEALTH, 2.5], [Stat.MOVE, 0.7], [Stat.SHIELD, 2.0], [Stat.DAMAGE, 0.9], [Stat.CRIT, 0.4],
		[Stat.HEALTH, 3.0], [Stat.MOVE, 0.9], [Stat.SHIELD, 2.5], [Stat.DAMAGE, 1.1], [Stat.CRIT, 0.5],
		[Stat.HEALTH, 3.5], [Stat.MOVE, 1.0], [Stat.SHIELD, 3.0], [Stat.DAMAGE, 1.3], [Stat.CRIT, 0.6],
		[Stat.HEALTH, 4.0], [Stat.MOVE, 1.1], [Stat.SHIELD, 3.5], [Stat.DAMAGE, 1.5], [Stat.CRIT, 0.7],
	],
	"curvature_laser": [
		[Stat.DAMAGE, 1.1], [Stat.SHIELD, 2.5], [Stat.CRIT, 0.5], [Stat.HEALTH, 2.0], [Stat.MOVE, 0.4],
		[Stat.DAMAGE, 1.3], [Stat.SHIELD, 3.0], [Stat.HEALTH, 2.5], [Stat.CRIT, 0.6], [Stat.MOVE, 0.5],
		[Stat.DAMAGE, 1.5], [Stat.SHIELD, 3.5], [Stat.HEALTH, 3.0], [Stat.CRIT, 0.7], [Stat.MOVE, 0.6],
		[Stat.DAMAGE, 1.7], [Stat.SHIELD, 4.0], [Stat.HEALTH, 3.5], [Stat.CRIT, 0.8], [Stat.MOVE, 0.7],
	],
	"gravity_collapse": [
		[Stat.SHIELD, 2.5], [Stat.HEALTH, 2.5], [Stat.DAMAGE, 0.9], [Stat.CRIT, 0.4], [Stat.MOVE, 0.4],
		[Stat.SHIELD, 3.0], [Stat.HEALTH, 3.0], [Stat.DAMAGE, 1.1], [Stat.MOVE, 0.5], [Stat.CRIT, 0.5],
		[Stat.SHIELD, 3.5], [Stat.HEALTH, 3.5], [Stat.DAMAGE, 1.3], [Stat.MOVE, 0.6], [Stat.CRIT, 0.6],
		[Stat.SHIELD, 4.0], [Stat.HEALTH, 4.0], [Stat.DAMAGE, 1.5], [Stat.MOVE, 0.7], [Stat.CRIT, 0.7],
	],
	"droplet_resonance": [
		[Stat.MOVE, 0.7], [Stat.CRIT, 0.6], [Stat.DAMAGE, 0.9], [Stat.HEALTH, 2.0], [Stat.SHIELD, 2.0],
		[Stat.MOVE, 0.8], [Stat.DAMAGE, 1.1], [Stat.CRIT, 0.7], [Stat.HEALTH, 2.5], [Stat.SHIELD, 2.5],
		[Stat.MOVE, 0.9], [Stat.CRIT, 0.8], [Stat.DAMAGE, 1.3], [Stat.SHIELD, 3.0], [Stat.HEALTH, 3.0],
		[Stat.MOVE, 1.0], [Stat.CRIT, 0.9], [Stat.DAMAGE, 1.5], [Stat.SHIELD, 3.5], [Stat.HEALTH, 3.5],
	],
	"floating_sentry": [
		[Stat.SHIELD, 2.5], [Stat.DAMAGE, 1.0], [Stat.HEALTH, 2.0], [Stat.CRIT, 0.4], [Stat.MOVE, 0.5],
		[Stat.SHIELD, 3.0], [Stat.DAMAGE, 1.2], [Stat.HEALTH, 2.5], [Stat.CRIT, 0.5], [Stat.MOVE, 0.6],
		[Stat.SHIELD, 3.5], [Stat.DAMAGE, 1.4], [Stat.HEALTH, 3.0], [Stat.CRIT, 0.6], [Stat.MOVE, 0.7],
		[Stat.SHIELD, 4.0], [Stat.DAMAGE, 1.6], [Stat.HEALTH, 3.5], [Stat.CRIT, 0.7], [Stat.MOVE, 0.8],
	],
	"dimensional_blockade": [
		[Stat.HEALTH, 3.0], [Stat.SHIELD, 2.5], [Stat.MOVE, 0.4], [Stat.DAMAGE, 0.8], [Stat.CRIT, 0.4],
		[Stat.HEALTH, 3.5], [Stat.SHIELD, 3.0], [Stat.MOVE, 0.5], [Stat.DAMAGE, 1.0], [Stat.CRIT, 0.5],
		[Stat.HEALTH, 4.0], [Stat.SHIELD, 3.5], [Stat.MOVE, 0.6], [Stat.DAMAGE, 1.2], [Stat.CRIT, 0.6],
		[Stat.HEALTH, 4.5], [Stat.SHIELD, 4.0], [Stat.MOVE, 0.7], [Stat.DAMAGE, 1.4], [Stat.CRIT, 0.7],
	],
}


static func node_definition(branch_id: String, node_number: int) -> Dictionary:
	if branch_id not in BRANCHES or node_number < 1 or node_number > NODES_PER_BRANCH:
		return {}
	var index := node_number - 1
	var stat: Array = NODE_VALUES[branch_id][index]
	return {
		"id": "%s:%d" % [branch_id, node_number],
		"cost": NODE_COSTS[floori(index / 5.0)],
		"stat": STAT_KEYS[stat[0]],
		"amount": stat[1],
	}


static func total_nodes(branch_counts: Dictionary) -> int:
	var total := 0
	for branch in BRANCHES:
		total += purchased_count(branch_counts, branch)
	return total


static func purchased_count(branch_counts: Dictionary, branch: String) -> int:
	if branch not in BRANCHES:
		return 0
	return clampi(int(branch_counts.get(branch, 0)), 0, NODES_PER_BRANCH)


static func global_stats(branch_counts: Dictionary) -> Dictionary:
	var stats: Dictionary = {}
	for branch in BRANCHES:
		for node_number in range(1, purchased_count(branch_counts, branch) + 1):
			var definition := node_definition(branch, node_number)
			var stat: String = definition["stat"]
			stats[stat] = float(stats.get(stat, 0.0)) + float(definition["amount"])
	return stats


static func weapon_milestones(branch_counts: Dictionary, branch: String) -> Array[String]:
	var unlocked: Array[String] = []
	var count := purchased_count(branch_counts, branch)
	for threshold in WEAPON_MILESTONES:
		if count >= threshold:
			unlocked.append("%s:%d" % [branch, threshold])
	return unlocked


static func character_milestones(branch_counts: Dictionary) -> Array[String]:
	var count := floori(total_nodes(branch_counts) / float(CHARACTER_INTERVAL))
	var unlocked: Array[String] = []
	for index in count:
		unlocked.append(CHARACTER_MECHANISMS[index])
	return unlocked


static func purchase(meta: Dictionary, branch: String) -> Dictionary:
	var counts: Dictionary = meta["branch_nodes"]
	var next := purchased_count(counts, branch) + 1
	var definition := node_definition(branch, next)
	if definition.is_empty() or int(meta["tech_points"]) < int(definition["cost"]):
		return {}

	var total := total_nodes(counts) + 1
	meta["tech_points"] -= definition["cost"]
	counts[branch] = next
	var weapon_unlock := ""
	if next in WEAPON_MILESTONES:
		weapon_unlock = "%s:%d" % [branch, next]
	var character_unlock := ""
	if total % CHARACTER_INTERVAL == 0:
		character_unlock = CHARACTER_MECHANISMS[floori(total / float(CHARACTER_INTERVAL)) - 1]
	return {
		"node": definition,
		"weapon_milestone": weapon_unlock,
		"character_milestone": character_unlock,
	}
