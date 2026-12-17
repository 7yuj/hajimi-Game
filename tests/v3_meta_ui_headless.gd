extends Node
## V3 主副武器与永久解锁独立 UI 无头回归测试（零改正式存档，零写冲突）：
## 校验全部 4 套新建 UI 组件的契约、状态边界、意图信号、默认不预选、不发空券与触控零重叠几何约束。

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const DualLoadoutPanel := preload("res://scripts/ui/dual_weapon_loadout_panel.gd")
const FirstClearPicker := preload("res://scripts/ui/first_clear_weapon_picker.gd")
const UnlockTasksPanel := preload("res://scripts/ui/weapon_unlock_tasks_panel.gd")
const DualHudWidget := preload("res://scripts/ui/dual_weapon_hud_widget.gd")
const TouchControlsScript := preload("res://scripts/ui/touch_controls.gd")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	call_deferred("_run")


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _run() -> void:
	await _test_dual_loadout_panel()
	await _test_first_clear_picker()
	await _test_unlock_tasks_panel()
	await _test_dual_hud_and_touch_geometry()

	print("V3MetaUiHeadless: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _test_dual_loadout_panel() -> void:
	var panel := DualLoadoutPanel.new()
	add_child(panel)
	await get_tree().process_frame

	var changed_events: Array = []
	var counts := {"unlock": 0}
	var detail_ids: Array[String] = []
	var confirm_events: Array = []
	panel.loadout_changed.connect(func(p: String, s: String): changed_events.append([p, s]))
	panel.unlock_tasks_requested.connect(func(): counts["unlock"] += 1)
	panel.skill_detail_requested.connect(func(wid: String): detail_ids.append(wid))
	panel.confirm_requested.connect(func(p: String, s: String): confirm_events.append([p, s]))

	# 1) 新档仅持有脉冲突击：副槽自动置空，无法编辑副槽，点击锁住武器仅发 unlock_tasks_requested
	panel.configure({
		"owned_weapons": ["pulse_assault"],
		"primary_weapon_id": "pulse_assault",
		"secondary_weapon_id": "light_sniper",
	})
	var l0: Dictionary = panel.get_loadout()
	_expect(l0["primary_weapon_id"] == "pulse_assault", "fresh save primary is pulse_assault")
	_expect(l0["secondary_weapon_id"] == "", "fresh save forces empty secondary slot")
	panel.set_editing_slot("secondary")
	_expect(panel.get_loadout()["editing_slot"] == "primary", "cannot edit secondary slot when only 1 weapon owned")
	panel.select_weapon("light_sniper")
	_expect(counts["unlock"] == 1, "clicking locked weapon emits unlock_tasks_requested")
	_expect(panel.get_loadout()["primary_weapon_id"] == "pulse_assault", "locked weapon cannot be equipped")

	# 2) 多武器持有：主副装配、点击另一槽自动互换防重复、互换与清空副槽
	panel.configure({
		"owned_weapons": ["pulse_assault", "floating_sentry", "sophon_scatter"],
		"primary_weapon_id": "pulse_assault",
		"secondary_weapon_id": "floating_sentry",
		"editing_slot": "primary",
	})
	panel.select_weapon("floating_sentry")
	var l1: Dictionary = panel.get_loadout()
	_expect(l1["primary_weapon_id"] == "floating_sentry" and l1["secondary_weapon_id"] == "pulse_assault", "selecting secondary into primary auto-swaps without duplication")
	_expect(l1["primary_weapon_id"] != l1["secondary_weapon_id"], "primary and secondary can never be identical")
	_expect(changed_events.size() == 1, "loadout_changed emitted once on swap")

	panel.set_editing_slot("secondary")
	panel.select_weapon("sophon_scatter")
	var l2: Dictionary = panel.get_loadout()
	_expect(l2["secondary_weapon_id"] == "sophon_scatter", "secondary slot updated to sophon_scatter")

	panel.swap_slots()
	var l3: Dictionary = panel.get_loadout()
	_expect(l3["primary_weapon_id"] == "sophon_scatter" and l3["secondary_weapon_id"] == "floating_sentry", "swap_slots swaps primary and secondary")

	panel.clear_secondary()
	var l4: Dictionary = panel.get_loadout()
	_expect(l4["secondary_weapon_id"] == "", "clear_secondary empties secondary slot")

	for wid in Catalog.weapon_ids():
		_expect(panel.get_weapon_button(wid) != null, "weapon tile exists for %s" % wid)

	panel.queue_free()
	await get_tree().process_frame


func _test_first_clear_picker() -> void:
	var picker := FirstClearPicker.new()
	add_child(picker)
	await get_tree().process_frame

	var chosen_list: Array[String] = []
	var counts := {"deferred": 0}
	picker.weapon_chosen.connect(func(wid: String): chosen_list.append(wid))
	picker.deferred_requested.connect(func(): counts["deferred"] += 1)

	# 1) 首通默认七选一：不预选、不随机、推荐三把严格顺序、全部七把可选
	picker.show_picker({"mode": "first_clear"})
	picker.finish_transition()
	_expect(picker.visible, "picker becomes visible")
	_expect(picker.get_selected_weapon() == "", "no weapon pre-selected by default")
	_expect(picker.get_available_weapons().size() == 7, "7 unowned weapons offered on first clear")
	var rec := picker.get_recommended_weapons()
	_expect(rec == ["floating_sentry", "sophon_scatter", "light_sniper"], "recommended order matches spec (sentry, sophon, sniper)")

	# 未选时确认不触发任何解锁
	picker.confirm_selection()
	_expect(chosen_list.is_empty(), "confirm ignored while no weapon selected")

	# 稍后再选不发射 weapon_chosen
	picker.defer_selection()
	_expect(counts["deferred"] == 1 and chosen_list.is_empty() and not picker.visible, "defer_selection emits deferred_requested without choosing")

	# 重新打开选择下排非推荐武器也可正常永久解锁
	picker.show_picker({"mode": "first_clear"})
	picker.finish_transition()
	picker.select_weapon("dimensional_blockade")
	_expect(picker.get_selected_weapon() == "dimensional_blockade", "non-recommended weapon selectable on same screen")
	picker.confirm_selection()
	_expect(chosen_list.size() == 1 and chosen_list[0] == "dimensional_blockade", "confirm_selection emits chosen weapon_id")

	# 非法/已持有武器被忽略
	picker.show_picker({"mode": "task_reward", "unowned_weapons": ["light_sniper", "curvature_laser"]})
	picker.finish_transition()
	picker.select_weapon("pulse_assault")
	_expect(picker.get_selected_weapon() == "", "already-owned weapon cannot be selected")

	picker.queue_free()
	await get_tree().process_frame


func _test_unlock_tasks_panel() -> void:
	var panel := UnlockTasksPanel.new()
	add_child(panel)
	await get_tree().process_frame

	var claimed_requests: Array[String] = []
	var counts := {"open_picker": 0}
	panel.claim_task_requested.connect(func(tid: String): claimed_requests.append(tid))
	panel.open_weapon_picker_requested.connect(func(): counts["open_picker"] += 1)

	# 1) 未首通但累计进度已达标：记录保留，但暂不开放领取按钮
	panel.configure({
		"owned_weapons": ["pulse_assault"],
		"first_clear_completed": false,
		"first_clear_rewarded": false,
		"pending_weapon_picks": 0,
		"claimed_tasks": [],
		"stats": {
			"clears_total": 0,
			"engineer_deliveries": 5,
			"engineer_delivery_runs": 3,
			"tech_spent": 40,
			"ch2_cleared_weapons": ["pulse_assault"],
		},
	})
	var rows0 := panel.get_task_rows()
	_expect(rows0.size() == 6, "all 6 parallel permanent tasks rendered")
	_expect(panel.get_claim_button("research_permit") == null, "cannot claim task before first clear")
	_expect(panel.get_claim_button("engineer_gift") == null, "engineer_gift waits for first clear before claimable")

	# 2) 首通后：已达标未领取项出现领取按钮，双轨 OR 与跨局要求精确判定
	panel.configure({
		"owned_weapons": ["pulse_assault", "floating_sentry", "sophon_scatter"],
		"first_clear_completed": true,
		"first_clear_rewarded": true,
		"pending_weapon_picks": 1,
		"claimed_tasks": ["restart_voyage"],
		"stats": {
			"clears_total": 7,
			"final_gold_or_red_clears": 0,
			"engineer_deliveries": 5,
			"engineer_delivery_runs": 2, # 仅 2 局未达 3 局门槛
			"tech_spent": 42,
			"ch2_cleared_weapons": ["pulse_assault"],
		},
	})
	_expect(panel.get_claim_button("restart_voyage") == null, "already claimed task has no claim button")
	_expect(panel.get_claim_button("engineer_gift") == null, "engineer_gift requires >=3 distinct runs even with 5 deliveries")
	var research_btn := panel.get_claim_button("research_permit")
	var tri_btn := panel.get_claim_button("tri_path_synergy")
	_expect(research_btn != null, "research_permit claimable at 42 tech_spent")
	_expect(tri_btn != null, "tri_path_synergy claimable via OR branch (7 clears)")
	if research_btn != null:
		research_btn.pressed.emit()
	_expect(claimed_requests == ["research_permit"], "clicking claim emits claim_task_requested intent")
	var pick_btn := panel.get_open_picker_button()
	_expect(pick_btn != null, "pending pick button visible when pending_weapon_picks > 0")
	if pick_btn != null:
		pick_btn.pressed.emit()
	_expect(counts["open_picker"] == 1, "pending pick button emits open_weapon_picker_requested")

	# 3) 全 8 把已集齐（含旧档兼容）：不展示空券按钮、不给任务领取按钮
	panel.configure({
		"owned_weapons": Catalog.weapon_ids(),
		"first_clear_completed": true,
		"first_clear_rewarded": true,
		"pending_weapon_picks": 3,
		"claimed_tasks": [],
		"stats": {"clears_total": 20, "final_gold_or_red_clears": 5, "engineer_deliveries": 10, "engineer_delivery_runs": 6, "tech_spent": 120, "ch2_cleared_weapons": ["pulse_assault", "light_sniper", "floating_sentry"]},
	})
	_expect(panel.get_open_picker_button() == null, "no empty pick button when all 8 weapons owned")
	_expect(panel.get_claim_button("restart_voyage") == null, "no task claim buttons when all 8 weapons owned")

	panel.queue_free()
	await get_tree().process_frame


func _test_dual_hud_and_touch_geometry() -> void:
	var hud := DualHudWidget.new()
	var touch := TouchControlsScript.new()
	add_child(touch)
	add_child(hud)
	await get_tree().process_frame

	var counts := {"swap": 0}
	hud.swap_weapon_requested.connect(func(): counts["swap"] += 1)

	# 1) 默认隐藏；副槽为空时保持隐藏（正式局单枪零干扰）
	_expect(not hud.visible, "dual HUD hidden by default")
	hud.apply_state({"enabled": true, "primary_weapon_id": "pulse_assault", "secondary_weapon_id": ""})
	_expect(not hud.visible, "dual HUD stays hidden when secondary_weapon_id is empty")
	hud.trigger_swap_request()
	_expect(counts["swap"] == 0, "hidden dual HUD emits no swap intent")

	# 2) 有副武器且 enabled=true 时显现并响应意图
	hud.apply_state({
		"enabled": true,
		"primary_weapon_id": "pulse_assault",
		"secondary_weapon_id": "floating_sentry",
		"secondary_ult_energy": 100.0,
		"secondary_ult_ready": true,
		"escort_drone_active": true,
		"escort_damage_scale": 0.4,
	})
	_expect(hud.visible, "dual HUD visible when enabled with secondary weapon")
	hud.trigger_swap_request()
	_expect(counts["swap"] == 1, "visible dual HUD emits swap_weapon_requested")

	# 3) 桌面与触控 1280×720 零重叠几何断言（含与正式局 SkillHudBar 像素级底边齐平检验）
	var vp := Vector2(1280.0, 720.0)
	hud.set_touch_mode_override(0)
	var desk_rect := hud.get_secondary_card_rect(vp)
	var skill_bar_rect := Rect2((vp.x - 516.0) * 0.5, vp.y - 20.0 - 74.0, 516.0, 74.0)
	_expect(not desk_rect.intersects(skill_bar_rect), "desktop secondary card does not overlap SkillHudBar")
	_expect(skill_bar_rect.position.x - desk_rect.end.x >= 12.0, "desktop secondary card has >=12px gap from SkillHudBar")
	_expect(absf(desk_rect.end.y - skill_bar_rect.end.y) <= 0.5, "desktop secondary card bottom aligns flush with SkillHudBar")
	_expect(absf(desk_rect.size.y - skill_bar_rect.size.y) <= 0.5, "desktop secondary card height matches SkillHudBar")
	_expect(desk_rect.position.x >= 8.0 and desk_rect.end.y <= vp.y - 12.0, "desktop secondary card stays within 1280x720 safe bottom margin")

	hud.set_touch_mode_override(1)
	var touch_card := hud.get_secondary_card_rect(vp)
	var left_stick_center := Vector2(140.0, vp.y - 120.0)
	var left_stick_top := left_stick_center.y - TouchControlsScript.STICK_RADIUS
	_expect(left_stick_top - touch_card.end.y >= 20.0, "touch secondary card sits >=20px above left joystick")
	_expect(touch_card.position.x >= 12.0 and touch_card.position.y >= 120.0, "touch secondary card clears top HUD and left edge")

	var swap_c := hud.get_touch_swap_center(vp)
	var swap_r := DualHudWidget.SWAP_BTN_RADIUS
	_expect(swap_r * 2.0 >= 64.0, "touch swap button diameter >= 64px minimum target")
	_expect(swap_c.x + swap_r <= vp.x - 12.0 and swap_c.y - swap_r >= 80.0, "touch swap button stays within viewport safe margins")

	var right_stick_c := Vector2(vp.x - 140.0, vp.y - 110.0)
	var stick_gap := swap_c.distance_to(right_stick_c) - swap_r - TouchControlsScript.STICK_RADIUS
	_expect(stick_gap >= 20.0, "touch swap button >=20px clear of right joystick (actual: %.1f)" % stick_gap)

	var skill_centers: Dictionary = touch.get_skill_button_centers(vp)
	var existing_btns := [
		["dash", Vector2(vp.x - 110.0, vp.y - 230.0), TouchControlsScript.BTN_RADIUS],
		["reload", Vector2(vp.x - 260.0, vp.y - 175.0), TouchControlsScript.BTN_RADIUS],
		["interact", Vector2(vp.x - 210.0, vp.y - 255.0), TouchControlsScript.BTN_RADIUS],
		["active", skill_centers["active"], TouchControlsScript.SKILL_BTN_RADIUS],
		["ultimate", skill_centers["ultimate"], TouchControlsScript.ULT_BTN_RADIUS],
	]
	for b_raw in existing_btns:
		var b: Array = b_raw
		var gap := swap_c.distance_to(b[1] as Vector2) - swap_r - float(b[2])
		_expect(gap >= 16.0, "touch swap button >=16px clear of %s button (actual: %.1f)" % [String(b[0]), gap])

	hud.clear_state()
	_expect(not hud.visible, "clear_state hides dual HUD cleanly")

	hud.queue_free()
	touch.queue_free()
	await get_tree().process_frame
