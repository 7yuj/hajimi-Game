extends Resource

const Balance = preload("res://scripts/systems/balance_config.gd")

@export var names: PackedStringArray
@export var subtiers: PackedInt32Array


func max_upgrade_steps() -> int:
	var states := 0
	for size in subtiers:
		states += size
	return states - 1


func rank(upgrade_steps: int) -> Dictionary:
	var limit := max_upgrade_steps()
	var overflow := maxi(upgrade_steps - limit, 0)
	var remaining := clampi(upgrade_steps, 0, limit)
	for index in subtiers.size():
		if remaining < subtiers[index]:
			return {
				"tier": index,
				"name": names[index],
				"subtier": remaining + 1,
				"overflow": overflow,
				"overflow_damage_percent": overflow * float(Balance.growth.upgrade.overflow_percent),
			}
		remaining -= subtiers[index]
	return {}


func label(upgrade_steps: int) -> String:
	var current := rank(upgrade_steps)
	var result := "%s-%d" % [current["name"], current["subtier"]]
	if current["overflow"] > 0:
		result += "（超限 +%d）" % current["overflow"]
	return result
