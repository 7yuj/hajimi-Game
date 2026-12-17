extends RefCounted
## Permanent progress is advanced in the same save transaction as its run boundary.
const Balance = preload("res://scripts/systems/balance_config.gd")

const COUNTERS := ["clears_total", "final_gold_or_red_clears", "engineer_deliveries", "engineer_delivery_runs"]


static func defaults(legacy := false) -> Dictionary:
	return {
		"owned_weapons": Balance.BRANCHES.duplicate() if legacy else [Balance.unlocks.initial_weapon],
		"first_clear_completed": legacy,
		"first_clear_rewarded": legacy,
		"pending_weapon_picks": 0,
		"claimed_tasks": [],
		"unlock_stats": {
			"clears_total": 0,
			"final_gold_or_red_clears": 0,
			"engineer_deliveries": 0,
			"engineer_delivery_runs": 0,
			"ch2_cleared_weapons": [],
		},
	}


static func valid(meta: Dictionary) -> bool:
	var owned: Variant = meta.get("owned_weapons")
	if not valid_weapon_ids(owned) or Balance.unlocks.initial_weapon not in owned:
		return false
	var tickets: Variant = meta.get("pending_weapon_picks")
	if tickets is not int or tickets < 0 or tickets > Balance.BRANCHES.size() - owned.size():
		return false
	if meta.get("first_clear_completed") is not bool or meta.get("first_clear_rewarded") is not bool:
		return false
	if meta.first_clear_rewarded and not meta.first_clear_completed:
		return false
	if not meta.first_clear_rewarded and meta.first_clear_completed and tickets == 0:
		return false
	var claimed: Variant = meta.get("claimed_tasks")
	if claimed is not Array or (not meta.first_clear_completed and (not claimed.is_empty() or tickets > 0)):
		return false
	for id in claimed:
		if task_by_id(id).is_empty() or claimed.count(id) != 1:
			return false
	var stats: Variant = meta.get("unlock_stats")
	if stats is not Dictionary or not valid_weapon_ids(stats.get("ch2_cleared_weapons")):
		return false
	for key in COUNTERS:
		var value: Variant = stats.get(key)
		if value is not int or value < 0:
			return false
	return stats.final_gold_or_red_clears <= stats.clears_total and stats.engineer_delivery_runs <= stats.engineer_deliveries


static func valid_weapon_ids(ids: Variant) -> bool:
	if ids is not Array:
		return false
	for id in ids:
		if id not in Balance.BRANCHES or ids.count(id) != 1:
			return false
	return true


static func task_by_id(id: Variant) -> Dictionary:
	for task in Balance.unlocks.tasks:
		if task.id == id:
			return task
	return {}


static func record_boundary(meta: Dictionary, run: Dictionary, previous: Dictionary) -> void:
	var stats: Dictionary = meta.unlock_stats
	var chapter: int = run.maps.size()
	# Use only the committed log to decide whether this is a new progress event.
	var deliveries: Array = previous.get("unlock_deliveries", []).duplicate()
	var quest: Variant = run.quest_states.get(Balance.unlocks.engineer_quest)
	if quest is Dictionary and quest.get("status") == "completed" and chapter not in deliveries:
		if deliveries.is_empty():
			stats.engineer_delivery_runs += 1
		stats.engineer_deliveries += 1
		deliveries.append(chapter)
	run.unlock_deliveries = deliveries
	var recorded: bool = previous.get("unlock_ch2_recorded", false)
	if not recorded and chapter == 2 and "boss" in run.cleared_nodes:
		recorded = true
		var slots: Array = [run.weapon_id]
		if run.get("chapter2_secondary_hit", false):
			slots.append(run.get("secondary_weapon_id", ""))
		for id in slots:
			if id in Balance.BRANCHES and id not in stats.ch2_cleared_weapons:
				stats.ch2_cleared_weapons.append(id)
	run.unlock_ch2_recorded = recorded


static func record_victory(meta: Dictionary, final_tier: int) -> void:
	meta.unlock_stats.clears_total += 1
	if final_tier in Balance.unlocks.final_high_tiers:
		meta.unlock_stats.final_gold_or_red_clears += 1
	if not meta.first_clear_completed:
		meta.first_clear_completed = true
		meta.pending_weapon_picks += 1


static func redeem(meta: Dictionary, id: String) -> Error:
	if id not in Balance.BRANCHES:
		return ERR_INVALID_PARAMETER
	if id in meta.owned_weapons:
		return ERR_ALREADY_EXISTS
	if meta.pending_weapon_picks <= 0:
		return ERR_UNAVAILABLE
	meta.owned_weapons.append(id)
	meta.pending_weapon_picks -= 1
	if not meta.first_clear_rewarded:
		meta.first_clear_rewarded = true
	return OK


static func claim(meta: Dictionary, id: String) -> Error:
	var task := task_by_id(id)
	if task.is_empty():
		return ERR_INVALID_PARAMETER
	if id in meta.claimed_tasks:
		return ERR_ALREADY_EXISTS
	if not meta.first_clear_completed or meta.pending_weapon_picks >= Balance.BRANCHES.size() - meta.owned_weapons.size():
		return ERR_UNAVAILABLE
	if not _progress(meta, task).completed:
		return ERR_UNAVAILABLE
	meta.claimed_tasks.append(id)
	meta.pending_weapon_picks += 1
	return OK


static func ui_snapshot(meta: Dictionary) -> Dictionary:
	var snapshot := {
		"owned_weapons": meta.owned_weapons,
		"first_clear_completed": meta.first_clear_completed,
		"first_clear_rewarded": meta.first_clear_rewarded,
		"pending_weapon_picks": meta.pending_weapon_picks,
		"claimed_tasks": meta.claimed_tasks,
		"tasks": [],
	}
	for task in Balance.unlocks.tasks:
		snapshot.tasks.append(_progress(meta, task))
	return snapshot


static func _progress(meta: Dictionary, task: Dictionary) -> Dictionary:
	var stats: Dictionary = meta.unlock_stats
	var clears: int = stats.clears_total
	var row := {
		"id": task.id, "title": task.title, "reason": task.reason,
		"condition": "", "completed": false, "claimed": task.id in meta.claimed_tasks,
		"progress_text": "", "progress_ratio": 0.0, "alt_ratio": -1.0, "alt_text": "", "badges": [],
	}
	match task.type:
		"clears":
			row.condition = "任意路线通关 %d 局" % task.target
			_track(row, "累计通关", clears, task.target, " 局")
			row.completed = clears >= task.target
		"engineer":
			row.condition = "交付委托 %d 次，跨至少 %d 局" % [task.target_deliveries, task.target_runs]
			_track(row, "有效交付", stats.engineer_deliveries, task.target_deliveries, " 次")
			_track(row, "不同远征", stats.engineer_delivery_runs, task.target_runs, " 局", true)
			row.completed = stats.engineer_deliveries >= task.target_deliveries and stats.engineer_delivery_runs >= task.target_runs
		"tech_spent":
			row.condition = "科技树实付累计 %d 点" % task.target
			_track(row, "科技树实付", int(meta.tech_spent), task.target, " 点")
			row.completed = meta.tech_spent >= task.target
		"ch2_or_clears":
			var count: int = stats.ch2_cleared_weapons.size()
			row.condition = "%d 把不同武器过第二章，或通关 %d 局" % [task.target_weapons, task.target_clears]
			_track(row, "不同武器过第 2 章", count, task.target_weapons, " 把")
			_track(row, "或 累计通关", clears, task.target_clears, " 局", true)
			row.badges = stats.ch2_cleared_weapons.duplicate()
			row.completed = count >= task.target_weapons or clears >= task.target_clears
		"collector":
			var high: int = stats.final_gold_or_red_clears
			row.condition = "通关 %d 局且含 %d 次末章金/红，或通关 %d 局" % [task.target_high_clears, task.target_high_finales, task.target_any_clears]
			row.progress_text = "通关 %d/%d 局 · 末章金/红 %d/%d 次" % [
				mini(clears, task.target_high_clears), task.target_high_clears, mini(high, task.target_high_finales), task.target_high_finales]
			row.progress_ratio = 0.8 * _ratio(clears, task.target_high_clears) + 0.2 * _ratio(high, task.target_high_finales)
			_track(row, "或 累计通关", clears, task.target_any_clears, " 局", true)
			row.completed = (clears >= task.target_high_clears and high >= task.target_high_finales) or clears >= task.target_any_clears
	return row


static func _ratio(amount: int, target: int) -> float:
	return clampf(float(amount) / target, 0.0, 1.0)


static func _track(row: Dictionary, label: String, amount: int, target: int, unit: String, alternate := false) -> void:
	row["alt_text" if alternate else "progress_text"] = "%s：%d / %d%s" % [label, mini(amount, target), target, unit]
	row["alt_ratio" if alternate else "progress_ratio"] = _ratio(amount, target)
