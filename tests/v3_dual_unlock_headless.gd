extends Node
const Main := preload("res://scenes/main/main.tscn")
const Map := preload("res://scripts/systems/star_map.gd")
const Balance := preload("res://scripts/systems/balance_config.gd")
const Store := preload("res://scripts/autoload/save_manager.gd")
const Unlocks := preload("res://scripts/systems/weapon_unlock_progress.gd")
const Combat := preload("res://scripts/combat/combat_defs.gd")

var temp: DirAccess
var checks := 0
var failures := 0


func _ready() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", label)
	return ok


func run() -> void:
	temp = DirAccess.create_temp("hajimi-v3-dual")
	if temp == null:
		get_tree().quit(1)
		return
	await _account()
	await _dual_combat()
	await _escort()
	await _audit_regressions()
	print("V3DualUnlock headless: %d checks, %d failures" % [checks, failures])
	SaveManager.flush_combat_checkpoints()
	temp = null
	get_tree().quit(0 if failures == 0 else 1)


func _reset(name: String, legacy := false) -> void:
	SaveManager.flush_combat_checkpoints()
	SaveManager.save_path = temp.get_current_dir().path_join(name)
	if legacy:
		var old: Dictionary = SaveManager._empty_state()
		old.generation = 1
		for key in Unlocks.defaults():
			old.meta.erase(key)
		var saved := Store._write_snapshot(old, SaveManager.save_path, SaveManager.save_path + ".tmp")
		check(saved.x == OK, "write old snapshot without owned_weapons")
	check(SaveManager.load_state() == OK, "isolated snapshot opens")
	GameManager.restore_run()


func _drain() -> void:
	while not GameManager.get_run_state().pending_cards.is_empty():
		if not check(GameManager.choose_gold_card(GameManager.get_run_state().pending_cards[0].choices[0]) == OK, "existing gold card cadence"):
			return


func _clear_chapter(deliver := false, stop_before_boss := false) -> void:
	var map: Dictionary = GameManager.get_run_state().maps.back()
	var quest_id: String = Balance.unlocks.engineer_quest
	var quest: Dictionary = map.quests.get(quest_id, {})
	if deliver and not quest.is_empty():
		check(GameManager.accept_quest(quest_id) == OK, "engineer accepts")
	for id in map.nodes:
		if id != Map.BOSS and Map.is_effective(map.nodes[id].kind):
			check(GameManager.clear_node(id) == OK, "battle cleared " + id)
			_drain()
	if deliver and not quest.is_empty():
		for sample in quest.materials:
			check(GameManager.collect_quest_material(quest_id, sample) == OK, "material collected")
		check(GameManager.turn_in_quest(quest_id) == OK, "engineer delivered")
		check(GameManager.turn_in_quest(quest_id) != OK, "delivery replay rejected")
		_drain()
	if not stop_before_boss:
		check(GameManager.clear_node(Map.BOSS) == OK, "boss cleared")
		_drain()


func _advance(tier: int, slot: String) -> void:
	check(GameManager.choose_leap(slot) == OK, "chapter leap")
	check(GameManager.advance_chapter(tier) == OK, "chapter advances")


func _account() -> void:
	_reset("fresh.dat")
	var meta := SaveManager.meta_data
	check(meta.owned_weapons == ["pulse_assault"] and meta.pending_weapon_picks == 0, "new account single weapon")
	check(GameManager.begin_run(1, 0, "light_sniper") != OK, "locked primary rejected")
	check(GameManager.begin_run(1, 0, "pulse_assault", "light_sniper") != OK, "locked secondary rejected")
	check(GameManager.begin_run(1, 0, "pulse_assault", "pulse_assault") != OK, "duplicate slots rejected")
	check(SaveManager.claim_weapon_task("research_permit") != OK, "tasks disabled before first clear")
	if not check(GameManager.begin_run(19126, 0, "pulse_assault") == OK, "new single-slot run"):
		return
	_clear_chapter(true)
	_advance(0, "active")
	_clear_chapter()
	check(GameManager.finish_run(false) == OK, "loss records attained progress")
	meta = SaveManager.meta_data
	check(meta.unlock_stats.clears_total == 0 and meta.pending_weapon_picks == 0, "loss grants no victory or ticket")
	check(meta.unlock_stats.engineer_deliveries == 1 and meta.unlock_stats.engineer_delivery_runs == 1, "delivered quest survives loss")
	check(meta.unlock_stats.ch2_cleared_weapons == ["pulse_assault"], "chapter II progress survives loss")

	check(GameManager.begin_run(19127, 0, "pulse_assault") == OK, "run for first clear")
	_clear_chapter(true)
	_advance(0, "passive")
	_clear_chapter()
	_advance(0, "active")
	_clear_chapter()
	var completed_id: String = GameManager.get_run_state().id
	# Main startup sees a completed final map and opens the real settlement picker.
	var main := Main.instantiate()
	add_child(main)
	await get_tree().process_frame
	var picker: Node = main.menus.find_child("FirstClearWeaponPicker", true, false)
	if not check(picker != null, "first victory mounts real picker"):
		main.queue_free()
		await get_tree().process_frame
		return
	check(picker.get_selected_weapon().is_empty() and picker.get_available_weapons().size() == 7, "seven weapons, no preselection")
	check(picker.get_recommended_weapons() == ["floating_sentry", "sophon_scatter", "light_sniper"], "recommendation order")
	picker.defer_selection()
	check(SaveManager.meta_data.pending_weapon_picks == 1 and not SaveManager.meta_data.first_clear_rewarded, "deferred ticket retained")
	check(SaveManager.settle_active_run(completed_id, true) == ERR_ALREADY_EXISTS, "same victory cannot pay twice")
	main.queue_free()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK and SaveManager.meta_data.pending_weapon_picks == 1, "deferred voucher survives reopening")
	GameManager.restore_run()
	check(SaveManager.redeem_weapon_pick("floating_sentry") == OK, "choose permanent second weapon")
	check(SaveManager.redeem_weapon_pick("floating_sentry") == ERR_ALREADY_EXISTS, "cannot double-redeem the same weapon")
	check(SaveManager.meta_data.first_clear_rewarded and SaveManager.meta_data.pending_weapon_picks == 0, "first voucher consumed atomically")
	# Rapidly finish the deterministic white route; engine fights are covered independently below.
	for i in range(2, 16):
		if not check(GameManager.begin_run(2000 + i, 0, "pulse_assault", "floating_sentry") == OK, "two owned weapons equip"):
			return
		_clear_chapter(i <= 4)
		_advance(0, "active")
		_clear_chapter()
		_advance(0, "ultimate")
		_clear_chapter()
		check(GameManager.finish_run(true) == OK, "victory " + str(i))
	check(SaveManager.meta_data.unlock_stats.clears_total == 15, "one clear per completed run")
	check(SaveManager.meta_data.unlock_stats.final_gold_or_red_clears == 0, "white finales do not count as gold/red")
	check(SaveManager.meta_data.unlock_stats.engineer_deliveries == 5 and SaveManager.meta_data.unlock_stats.engineer_delivery_runs == 5, "five deliveries in different runs")
	check(SaveManager.meta_data.unlock_stats.ch2_cleared_weapons == ["pulse_assault"], "unused secondary never counts")
	# Collector high-quality alternative, and real research transactions on an unowned branch.
	var stats_fixture := SaveManager.meta_data
	stats_fixture.unlock_stats.clears_total = 12
	check(not Unlocks.ui_snapshot(stats_fixture).tasks.back().completed, "12 white clears do not open collector")
	stats_fixture.unlock_stats.final_gold_or_red_clears = 1
	check(Unlocks.ui_snapshot(stats_fixture).tasks.back().completed, "12 clears plus a high finale qualify")
	while SaveManager.meta_data.tech_spent < 40:
		var purchase := SaveManager.buy_tech_node("gravity_collapse")
		if not check(purchase.error == OK, "tech expenditure on a still-locked weapon"):
			break
	check("gravity_collapse" not in SaveManager.meta_data.owned_weapons, "research does not unlock its weapon")
	var first_id: String = Balance.unlocks.tasks[0].id
	check(DirAccess.make_dir_absolute(SaveManager.save_path + ".tmp") == OK, "inject isolated save failure")
	check(SaveManager.claim_weapon_task(first_id) != OK and SaveManager.meta_data.pending_weapon_picks == 0, "failed write does not grant or consume")
	check(DirAccess.remove_absolute(SaveManager.save_path + ".tmp") == OK, "restore isolated write access")
	for row in SaveManager.weapon_unlock_snapshot().tasks:
		check(row.completed, "task eligible: " + row.id)
		check(SaveManager.claim_weapon_task(row.id) == OK, "task voucher: " + row.id)
		check(SaveManager.claim_weapon_task(row.id) == ERR_ALREADY_EXISTS, "task deduplicated: " + row.id)
	check(SaveManager.meta_data.pending_weapon_picks == 6, "cannot accumulate more vouchers than missing weapons")
	check(SaveManager.load_state() == OK and SaveManager.meta_data.claimed_tasks.size() == 6, "all claim ids durable")
	for id in Balance.BRANCHES:
		if id not in SaveManager.meta_data.owned_weapons:
			check(SaveManager.redeem_weapon_pick(id) == OK, "permanent choice " + id)
	meta = SaveManager.meta_data
	check(meta.owned_weapons.size() == 8 and meta.pending_weapon_picks == 0, "all eight and no empty voucher")


func _dual_combat() -> void:
	_reset("legacy.dat", true)
	var meta := SaveManager.meta_data
	check(meta.owned_weapons == Balance.BRANCHES and meta.pending_weapon_picks == 0, "legacy arsenal retained, no voucher")
	var main := Main.instantiate()
	add_child(main)
	await get_tree().process_frame
	var panel: Node = main.menus.find_child("DualWeaponLoadoutPanel", true, false)
	if not check(panel != null, "real prep mounts the loadout panel"):
		main.queue_free()
		await get_tree().process_frame
		return
	panel.get_weapon_button("light_sniper").pressed.emit()
	panel.set_editing_slot("secondary")
	panel.get_weapon_button("curvature_laser").pressed.emit()
	var start := main.menus.find_child("ConfirmDeparture", true, false) as Button
	start.pressed.emit()
	var run_state := GameManager.get_run_state()
	var skip := InputEventKey.new()
	skip.keycode = KEY_ESCAPE
	skip.pressed = true
	get_viewport().push_input(skip, true)
	if not check(run_state.get("weapon_id") == "light_sniper" and run_state.get("secondary_weapon_id") == "curvature_laser", "real prep launches both weapon IDs"):
		main.queue_free()
		await get_tree().process_frame
		return
	# Coverage of category isolation and a deterministic two-weapon union.
	var choices_seen: Dictionary = {}
	for seed_value in 64:
		for cid in GameManager.content.card_choices("light_sniper", [], seed_value, "curvature_laser"):
			choices_seen[cid] = true
			for card in GameManager.content.gold_cards:
				if card.id == cid:
					check(card.weapon_id in ["", "light_sniper", "curvature_laser"], "dual card pool excludes other weapons")
	var sniper_card := false
	var laser_card := false
	for card in GameManager.content.gold_cards:
		if card.id in choices_seen:
			sniper_card = sniper_card or card.weapon_id == "light_sniper"
			laser_card = laser_card or card.weapon_id == "curvature_laser"
	check(sniper_card and laser_card, "both exclusive card pools draw")
	var test_run := {"weapon_id": "light_sniper", "selected_cards": []}
	for card in GameManager.content.gold_cards:
		if card.effect_id in ["pierce_bonus", "beam_range_bonus", "damage_bonus"]:
			test_run.selected_cards.append(card.id)
	var s_mods := Combat.build_combat_modifiers(GameManager.content, test_run, meta)
	test_run.weapon_id = "curvature_laser"
	var l_mods := Combat.build_combat_modifiers(GameManager.content, test_run, meta)
	check(s_mods.weapon_effects.has("pierce_bonus") and not s_mods.weapon_effects.has("beam_range_bonus"), "exclusive card belongs to main")
	check(l_mods.weapon_effects.has("beam_range_bonus") and not l_mods.weapon_effects.has("pierce_bonus"), "exclusive card belongs to secondary")
	check(is_equal_approx(s_mods.damage_mult, l_mods.damage_mult), "shared gold bonus applies to both")

	_clear_chapter()
	_advance(0, "passive")
	main._on_enter_node("battle_1")
	var stage = main.active_stage
	var dual = main.loadout
	var sniper = dual.primary
	var laser = dual.secondary
	check(sniper.passive and laser.passive, "global leap applies to both slots")
	sniper.energy = 27.0
	sniper.gun.current_ammo = 2
	sniper.gun.update_trigger(true, Vector3.FORWARD, 0.15)
	check(sniper.gun._charge_elapsed > 0.0 and sniper.gun._charge_line.visible, "primary genuinely charging")
	var key := InputEventKey.new()
	key.keycode = KEY_2
	key.pressed = true
	get_viewport().push_input(key, true)
	if not check(dual.active_slot == "secondary" and not sniper.gun._charge_line.visible and sniper.gun._charge_elapsed == 0.0, "key 2 swaps and interrupts charge"):
		main.queue_free()
		await get_tree().process_frame
		return
	check(not dual.switch_to("primary") and is_equal_approx(dual.swap_remaining, 0.8), "0.8 second cooldown rejects rapid swap")
	sniper.basic_hit()
	check(sniper.energy == 27.0 and not dual.chapter2_secondary_hit, "offhand old shot no gain or qualification")
	var enemy = stage.get_living_enemies().front()
	stage.player.global_position = Vector3.ZERO
	var shot := {"shot": {"full": true, "pierces": 0}, "global_position": Vector3.ZERO, "direction": Vector3.FORWARD}
	sniper.passive = false
	enemy.global_position = Vector3(enemy.hit_radius * 0.47, 0, -6)
	var weak_damage: float = sniper.before_hit(shot, enemy, 100.0)
	check(shot.shot.weak and is_equal_approx(weak_damage, 100.0 * (1.0 + sniper.p.weak_bonus)), "0.48 weakpoint admits inside hit")
	enemy.global_position.x = enemy.hit_radius * 0.49
	check(is_equal_approx(sniper.before_hit(shot, enemy, 100.0), 90.0) and not shot.shot.weak, "outside weakpoint and 0.9 pierce retention")
	check(is_equal_approx(sniper.before_hit(shot, enemy, 100.0), 81.0), "pierce retention applies per prior target")
	sniper.passive = true
	enemy.global_position = Vector3(0, 0, -6)
	laser.gun.update_trigger(true, Vector3.FORWARD, 0.1)
	check(laser.gun._beam_active and laser.gun._beam_mesh.visible and dual.chapter2_secondary_hit, "held secondary beam qualifies in chapter II")
	check(laser.energy > 0.0 and sniper.energy == 27.0, "separate valid-hit energy")
	if not check(laser.cast_active(), "secondary uses its own active charge"):
		main.queue_free()
		await get_tree().process_frame
		return
	var prism: Dictionary = laser.objects.front()
	prism.pos = Vector3(1.19, 0, -3)
	laser.beam(Vector3.FORWARD, 0.0)
	check(laser.current_prism, "1.2 prism beam radius admits inside ray")
	prism.pos = Vector3(1.21, 0, -3)
	laser.beam(Vector3.FORWARD, 0.0)
	check(not laser.current_prism, "1.2 prism beam radius excludes outside ray")
	laser.heat = 0.85
	var cooldown_before: float = laser.cooldown
	dual._physics_process(0.8)
	InputRouter.set_touch_preview(true)
	check(main.touch_ui.visible, "touch controls active when testing real touch swap")
	var dual_hud: Control = main.hud.get_node("DualWeaponHudWidget")
	var tap := InputEventScreenTouch.new()
	tap.index = 5
	tap.pressed = true
	tap.position = dual_hud.get_touch_swap_center(dual_hud.get_viewport_rect().size)
	get_viewport().push_input(tap, true)
	check(main.touch_ui.aim_finger_id == -1 and main.touch_ui.move_finger_id == -1 and not InputRouter.touch_shooting, "touch swap button does not hijack aim stick or fire")
	InputRouter.set_touch_preview(false)
	check(dual.active_slot == "primary" and not laser.gun._beam_active and not laser.gun._beam_mesh.visible, "touch swaps and cuts beam immediately")
	check(laser.objects.size() == 1, "prism survives stow")
	laser._physics_process(0.25)
	check(laser.heat < 0.85 and laser.heat > 0.0 and not laser.perfect and laser.cooldown < cooldown_before, "stowed heat and cooldown advance without perfect vent")
	dual._physics_process(0.8)
	check(dual.switch_to("secondary"), "switch back legal after cooldown")
	laser.energy = 41.0
	check(dual.save_checkpoint() == OK, "queue background dual snapshot")
	laser.energy = 43.0
	check(dual.save_checkpoint() == OK, "coalesce newer dual snapshot")
	SaveManager.flush_combat_checkpoints()
	GameManager.restore_run()
	check(GameManager.get_run_state().skills.secondary.energy == 43.0, "serialized background writer persists last snapshot")
	main._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload desktop dual run")
	GameManager.restore_run()
	main._on_enter_node("battle_1")
	dual = main.loadout
	check(dual.active_slot == "secondary" and dual.primary.energy == 27.0 and dual.secondary.energy == 43.0, "both energies and active slot survive process load")
	check(dual.primary.gun.current_ammo == 2 and dual.secondary.heat > 0.0 and dual.chapter2_secondary_hit, "ammo, heat, and second-chapter hit survive load")
	main._clear_stage()
	await get_tree().process_frame
	_clear_chapter()
	check(SaveManager.meta_data.unlock_stats.ch2_cleared_weapons == ["light_sniper", "curvature_laser"], "chapter II counts main and qualifying secondary")
	_advance(0, "active")
	_clear_chapter(false, true)
	main._launch_arena(Map.BOSS, "boss", false)
	dual = main.loadout
	dual.active_slot = "secondary"
	dual._select("secondary")
	dual.primary.energy = 24.0
	dual.primary.charges = 0
	dual.primary.cooldown = 4.0
	var boss: Node3D
	for e in main.active_stage.get_living_enemies():
		if e.is_boss:
			boss = e
	boss.take_damage(boss.max_hp * 0.40 / boss._damage_taken)
	check(dual.secondary.awakened and dual.primary.awakened, "single shared awakening threshold")
	check(dual.secondary.energy == 100.0 and dual.secondary.charges == dual.secondary.capacity and dual.primary.energy == 24.0 and dual.primary.cooldown == 4.0, "only held slot is refreshed")
	dual.secondary.energy = 37.0
	dual.secondary.advance(1.0)
	dual._physics_process(0.8)
	check(dual.switch_to("primary"), "switch while awakened")
	var time_left: float = dual.held.burst
	check(time_left == dual.secondary.burst and time_left < 10.0 and dual.held.multiplier() == 2.0, "burst follows player across switch")
	boss.take_damage(1.0)
	check(dual.primary.energy == 24.0 and dual.secondary.energy == 37.0, "no re-awakening on switch or next hit")
	dual.held.advance(10.0)
	check(dual.secondary.multiplier() == 1.5 and dual.primary.multiplier() == 1.5, "single sustain multiplier on both slots")
	boss.take_damage(5.0)
	dual._physics_process(0.8)
	check(dual.switch_to("secondary") and is_equal_approx(dual.held.boss_ratio, boss.hp / boss.max_hp), "sustain HP checkpoint follows switch")
	main._clear_stage()
	main.queue_free()
	await get_tree().process_frame
	check(GameManager.finish_run(false) == OK, "retreat keeps ch2 ledger")


func _escort() -> void:
	_reset("escort.dat", true)
	check(GameManager.begin_run(12, 0, "floating_sentry", "gravity_collapse") == OK, "sentry escort test starts")
	var main := Main.instantiate()
	add_child(main)
	main._on_enter_node("battle_1")
	var dual = main.loadout
	var sentry = dual.primary
	sentry.energy = 60.0
	sentry.gun.crit_chance = 0.0
	var target = main.active_stage.get_living_enemies().front()
	target.hp = 10000.0
	check(sentry.cast_active(), "sentry can deploy defense")
	check(dual.switch_to("secondary"), "sentry successfully stowed")
	check(sentry.gun.drones_deployed and sentry.gun._drones[0].node.visible and sentry.jobs.size() > 0, "stowed companion and timed skill stay alive")
	var hp: float = target.hp
	var expected: float = sentry.gun.base_damage * sentry.gun.damage_mult * sentry.gun.drone_damage_ratio * 0.4 * target._damage_taken
	sentry.drone_attack(target)
	check(is_equal_approx(hp - target.hp, expected), "escort applies 40% attack damage")
	check(sentry.energy == 60.0 and dual.secondary.energy == 0.0 and sentry.stacks == 0, "escort grants neither energy nor passive stacks")
	main._clear_stage()
	main.queue_free()
	await get_tree().process_frame


func _audit_regressions() -> void:
	# 1) 触控副槽卡 + 键鼠 Tab/1/滚轮 + 弹窗拦截 + 曲率过热锁机防切枪白嫖 + 大招离场防降温 + 清关瞬态清洗
	_reset("audit_reg.dat", true)
	check(GameManager.begin_run(99127, 0, "light_sniper", "curvature_laser") == OK, "audit regression run starts")
	var main := Main.instantiate()
	add_child(main)
	await get_tree().process_frame
	# 验证星图双槽技能详情切槽
	var skill_btn := main.menus.find_child("OpenSkillDetail", true, false) as Button
	check(skill_btn != null, "star map exposes skill detail entry")
	skill_btn.pressed.emit()
	var p_tab := main.menus.find_child("SkillDetailPrimaryTab", true, false) as Button
	var s_tab := main.menus.find_child("SkillDetailSecondaryTab", true, false) as Button
	check(p_tab != null and s_tab != null and p_tab.button_pressed and not s_tab.button_pressed, "dual skill detail shows primary/secondary tabs")
	s_tab.pressed.emit()
	check(s_tab.button_pressed and not p_tab.button_pressed, "secondary skill detail tab switches cleanly")
	main._refresh_from_state()

	# 进入战斗测试真实输入管线与菜单拦截
	main._on_enter_node("battle_1")
	var dual = main.loadout
	var laser = dual.secondary
	var dual_hud: Control = main.hud.get_node("DualWeaponHudWidget")
	InputRouter.set_touch_preview(true)
	check(main.touch_ui.visible, "touch controls visible in battle preview")
	var card_rect: Rect2 = dual_hud.get_secondary_card_rect(dual_hud.get_viewport_rect().size)
	var card_tap := InputEventScreenTouch.new()
	card_tap.index = 7
	card_tap.pressed = true
	card_tap.position = card_rect.get_center()
	get_viewport().push_input(card_tap, true)
	check(dual.active_slot == "secondary" and main.touch_ui.move_finger_id == -1 and main.touch_ui.aim_finger_id == -1, "tapping standby card swaps without hijacking left stick")
	InputRouter.set_touch_preview(false)

	# 键鼠 Tab / KEY_1 / 滚轮切枪与菜单打开时拦截
	dual._physics_process(0.8)
	var k_tab := InputEventKey.new()
	k_tab.keycode = KEY_TAB
	k_tab.pressed = true
	get_viewport().push_input(k_tab, true)
	check(dual.active_slot == "primary", "TAB swaps back to primary")
	dual._physics_process(0.8)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	get_viewport().push_input(wheel, true)
	check(dual.active_slot == "secondary", "mouse wheel swaps to secondary")
	dual._physics_process(0.8)
	main.menus.visible = true
	var k_one := InputEventKey.new()
	k_one.keycode = KEY_1
	k_one.pressed = true
	get_viewport().push_input(k_one, true)
	check(dual.active_slot == "secondary", "menus visible blocks weapon swap hotkey")
	main.menus.visible = false
	get_viewport().push_input(k_one, true)
	check(dual.active_slot == "primary", "KEY_1 swaps to primary in live combat")

	# 曲率激光过热停机切枪不可绕过，且不可反手触发完美泄热
	dual._physics_process(0.8)
	check(dual.switch_to("secondary"), "switch to curvature laser for overheat check")
	laser.heat = 1.0
	laser.gun._beam_heat = 1.0
	laser.gun.current_ammo = 0
	laser.gun.start_reload()
	check(laser.hot_lock and laser.gun.is_reloading, "curvature enters overheat lock")
	dual._physics_process(0.8)
	check(dual.switch_to("primary"), "stow overheated curvature")
	laser._physics_process(0.8)
	check(laser.hot_lock and laser.gun.current_ammo == 0, "stowed overheated curvature keeps hot_lock until fully cooled")
	dual._physics_process(0.8)
	check(dual.switch_to("secondary"), "draw curvature back mid-cooldown")
	check(laser.hot_lock and laser.gun.is_reloading and not laser.perfect, "drawing back mid-overheat resumes lock and blocks perfect vent")
	# 后台完全冷清后解锁
	dual._physics_process(0.8)
	check(dual.switch_to("primary"), "stow again to cool fully")
	laser._physics_process(6.0)
	check(not laser.hot_lock and laser.heat == 0.0 and laser.gun.current_ammo == laser.gun.max_ammo, "full stowed cool clears hot_lock")

	# 曲率大招期间切枪不降温，结束离场仍进过热锁机（非跃升）
	dual._physics_process(0.8)
	check(dual.switch_to("secondary"), "draw curvature for ultimate stow check")
	laser.energy = 100.0
	check(laser.cast_ultimate() and laser.ult_left > 0.0 and laser.heat == 1.0, "curvature ultimate locks full heat")
	dual._physics_process(0.8)
	check(dual.switch_to("primary"), "stow during curvature ultimate")
	laser._physics_process(0.5)
	check(is_equal_approx(laser.heat, 1.0), "stowed curvature does not cool during active ultimate")
	var remaining_ult: float = laser.ult_left
	laser._physics_process(remaining_ult + 0.1)
	check(laser.ult_left == 0.0 and laser.hot_lock and laser.gun.current_ammo == 0, "stowed non-leaped ultimate ends in overheat lock")

	# 清关跨场快照清洗单场瞬态（heat/hot_lock/ammo/reloading/swap_remaining），保留能量与冷却
	dual.primary.energy = 55.0
	laser.energy = 66.0
	dual.swap_remaining = 0.75
	var clear_snap: Dictionary = dual.snapshot(true)
	check(clear_snap.swap_remaining == 0.0 and not clear_snap.secondary.has("heat") and not clear_snap.secondary.has("hot_lock") and not clear_snap.secondary.has("ammo"), "stage clear snapshot strips transient combat heat/ammo/swap cd")
	check(clear_snap.primary.energy == 55.0 and clear_snap.secondary.energy == 66.0, "stage clear snapshot preserves both slot energies")

	# 浮层焦点隔离与切屏清理 + 任务页初始焦点与待领计数
	main._clear_stage()
	await get_tree().process_frame
	main.menus.show_weapon_picker(["light_sniper", "floating_sentry"], true)
	check(main.menus._panel.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED, "weapon picker locks underlying panel focus")
	main.menus.show_weapon_tasks(SaveManager.weapon_unlock_snapshot(), func(): pass)
	check(main.menus._weapon_picker == null and main.menus._panel.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_INHERITED, "screen switch clears overlays and restores panel focus")
	var tasks_panel: Node = main.menus.find_child("WeaponUnlockTasksPanel", true, false)
	check(tasks_panel != null and tasks_panel.get_preferred_focus_button() != null, "weapon tasks screen supplies preferred focus button")
	main.queue_free()
	await get_tree().process_frame

	# P1 续局检查点专项回归：过热锁机不倒退、终极技存读补结算不绕过锁机、跨节点剥离瞬态、hot_lock 布尔校验
	_reset("resume_checkpoint_p1.dat", true)
	check(GameManager.begin_run(8802, 0, "pulse_assault", "curvature_laser") == OK, "begin dual run for resume P1 checks")
	var rmain := Main.instantiate()
	add_child(rmain)
	await get_tree().process_frame
	rmain._on_enter_node("battle_1")
	var rdual: Node = rmain.loadout
	var rlaser: Node = rdual.secondary
	rdual._physics_process(0.8)
	check(rdual.switch_to("secondary"), "resume P1: switch to curvature laser")
	# P1-2A: 过热锁机 1.45s 等 1.0s 后存读，剩余锁机保持 ~0.45s（不倒退回 1.45s）
	rlaser.heat = 1.0
	rlaser.gun._beam_heat = 1.0
	rlaser.gun.current_ammo = 0
	rlaser.gun.start_reload()
	rlaser.gun._physics_process(1.0)
	var rem_before_save: float = rlaser.gun.reload_duration - rlaser.gun.reload_elapsed
	check(rlaser.hot_lock and is_equal_approx(rem_before_save, 0.45) and not rlaser.critical(), "overheat lock advances cleanly to 0.45s remaining without false critical")
	check(rdual.save_checkpoint(true) == OK, "save overheat checkpoint at 1.0s")
	rmain._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload overheat checkpoint from disk")
	GameManager.restore_run()
	rmain._on_enter_node("battle_1")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	var rem_after_load: float = rlaser.gun.reload_duration - rlaser.gun.reload_elapsed
	check(rlaser.hot_lock and rlaser.gun.is_reloading and absf(rem_after_load - 0.45) <= 0.03, "same-node reload preserves 0.45s overheat remainder instead of resetting to 1.45s")
	# P1-2B: 等 1.0s 状态下切走离场 0.8s 再切回，剩余时间单调递减（~0.218s < 0.45s，绝不回到 1.218s）
	rdual._physics_process(0.8)
	check(rdual.switch_to("primary"), "stow overheated laser after 1.0s waited")
	rlaser._physics_process(0.8)
	rdual._physics_process(0.8)
	check(rdual.switch_to("secondary"), "redraw laser after 0.8s stowed cool")
	var rem_after_stow: float = rlaser.gun.reload_duration - rlaser.gun.reload_elapsed
	check(rlaser.hot_lock and rlaser.gun.is_reloading and not rlaser.perfect and rem_after_stow > 0.0 and rem_after_stow < rem_after_load, "stowing mid-overheat keeps monotonic remaining lock time")
	rlaser.gun._physics_process(rem_after_stow + 0.1)
	check(not rlaser.hot_lock and rlaser.heat == 0.0 and rlaser.gun.current_ammo == rlaser.gun.max_ammo, "overheat lock finishes after exact remainder")

	# P1-1A: 基础曲率终极技刚开启即存读，进场一次性补结算过热锁机，切走 0.81s 再切回不可触发 0.35s 完美泄热
	rlaser.energy = 100.0
	check(rlaser.cast_ultimate() and rlaser.ult_left > 0.0 and rlaser.energy == 0.0, "cast base curvature ultimate and auto-checkpoint")
	SaveManager.flush_combat_checkpoints()
	rmain._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload mid-ultimate checkpoint")
	GameManager.restore_run()
	rmain._on_enter_node("battle_1")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	check(rlaser.ult_left == 0.0 and rlaser.energy == 0.0 and rlaser.hot_lock and rlaser.gun.is_reloading and rlaser.gun.current_ammo == 0, "base ultimate reload settles directly into overheat lock without replaying damage")
	rdual._physics_process(0.8)
	check(rdual.switch_to("primary"), "stow settled-overheat laser for 0.81s")
	rlaser._physics_process(0.81)
	rdual._physics_process(0.8)
	check(rdual.switch_to("secondary"), "redraw after 0.81s cannot trigger perfect vent")
	rlaser.gun.start_reload()
	check(rlaser.hot_lock and not rlaser.perfect and rlaser.gun.reload_duration > 1.0, "post-ultimate reload stays in overheat lock and blocks 0.35s perfect vent")
	# 结算后再次存读不会二次重设锁机
	rlaser.gun._physics_process(0.5)
	var rem_mid_settled: float = rlaser.gun.reload_duration - rlaser.gun.reload_elapsed
	check(rdual.save_checkpoint(true) == OK, "save again after one-time ultimate settlement")
	rmain._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload after one-time settlement")
	GameManager.restore_run()
	rmain._on_enter_node("battle_1")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	var rem_after_second_load: float = rlaser.gun.reload_duration - rlaser.gun.reload_elapsed
	check(absf(rem_after_second_load - rem_mid_settled) <= 0.03, "pending ultimate settlement executes only once")

	# P1-1B: 跃升曲率终极技刚开启即存读，一次性清热满弹
	rlaser.gun._physics_process(2.0)
	rlaser.leaps = ["ultimate"]
	rlaser.refresh_slots()
	rdual.primary.leaps = ["ultimate"]
	rdual.primary.refresh_slots()
	rlaser.energy = 100.0
	check(rlaser.cast_ultimate() and rlaser.ult_left > 0.0, "cast leaped curvature ultimate")
	SaveManager.flush_combat_checkpoints()
	rmain._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload mid-leaped-ultimate checkpoint")
	GameManager.restore_run()
	rmain._on_enter_node("battle_1")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	check(not rlaser.hot_lock and rlaser.heat == 0.0 and rlaser.gun.current_ammo == rlaser.gun.max_ammo and not rlaser.gun.is_reloading, "leaped curvature ultimate reload settles cleanly with clear heat")

	# P1-3: battle_1 满热过热锁机 + 0 弹 + 0.8s 切枪 CD 中断读档后改选 battle_2，仅继承跨场白名单，剥离单场瞬态
	rdual.primary.energy = 33.0
	rlaser.energy = 44.0
	rlaser.heat = 1.0
	rlaser.gun._beam_heat = 1.0
	rlaser.gun.current_ammo = 0
	rlaser.gun.start_reload()
	rdual.swap_remaining = 0.8
	check(rdual.save_checkpoint(true) == OK, "save battle_1 combat checkpoint with transients")
	rmain._clear_stage()
	await get_tree().process_frame
	check(SaveManager.load_state() == OK, "reload before switching to battle_2")
	GameManager.restore_run()
	rmain._on_enter_node("battle_2")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	check(rdual.active_slot == "secondary" and rdual.primary.energy == 33.0 and rlaser.energy == 44.0, "switching to battle_2 keeps cross-stage energies and active slot")
	check(rdual.swap_remaining == 0.0 and not rlaser.hot_lock and rlaser.heat == 0.0 and rlaser.gun.current_ammo == rlaser.gun.max_ammo and not rlaser.gun.is_reloading, "switching to battle_2 strips battle_1 heat/lock/ammo/swap transients")
	# 旧档缺 checkpoint_chapter / checkpoint_node_id 时保守处理，同样剥离单场瞬态
	rdual.stop()
	rmain._clear_stage()
	await get_tree().process_frame
	var legacy_run: Dictionary = GameManager.get_run_state()
	legacy_run.skills.erase("checkpoint_chapter")
	legacy_run.skills.erase("checkpoint_node_id")
	legacy_run.skills.swap_remaining = 0.7
	legacy_run.skills.secondary["heat"] = 0.9
	legacy_run.skills.secondary["hot_lock"] = true
	legacy_run.skills.secondary["ammo"] = 0
	check(SaveManager.commit_run_boundary(legacy_run) == OK, "commit legacy checkpoint without node identity")
	check(SaveManager.load_state() == OK, "reload legacy checkpoint without node identity")
	GameManager.restore_run()
	check(not GameManager.get_run_state().skills.has("checkpoint_node_id"), "reloaded legacy run truly lacks checkpoint_node_id")
	rmain._on_enter_node("battle_1")
	rdual = rmain.loadout
	rlaser = rdual.secondary
	check(rdual.active_slot == "secondary" and rdual.primary.energy == 33.0 and rlaser.energy == 44.0, "legacy checkpoint keeps cross-stage energies and active slot")
	check(rdual.swap_remaining == 0.0 and not rlaser.hot_lock and rlaser.heat == 0.0 and rlaser.gun.current_ammo == rlaser.gun.max_ammo, "legacy checkpoint without node identity conservatively strips transients")
	rmain.queue_free()
	await get_tree().process_frame

	# SaveManager 校验 hot_lock 布尔类型与 pending_ult_end 合法值
	check(not SaveManager._valid_skill_slot({"charges": 1, "cooldown": 0.0, "energy": 0.0, "bonus": 0.0, "hot_lock": "yes"}, "curvature_laser", [], false), "save validator rejects non-bool hot_lock")
	check(not SaveManager._valid_skill_slot({"charges": 1, "cooldown": 0.0, "energy": 0.0, "bonus": 0.0, "hot_lock": false, "pending_ult_end": "invalid"}, "curvature_laser", [], false), "save validator rejects invalid pending_ult_end")
	check(SaveManager._valid_skill_slot({"charges": 1, "cooldown": 0.0, "energy": 0.0, "bonus": 0.0, "hot_lock": true, "pending_ult_end": "overheat"}, "curvature_laser", [], false), "save validator accepts valid hot_lock and pending_ult_end")

	# 双槽读档容错：单槽损坏回退另一完好槽；双槽皆损仍返回错误
	_reset("dual_slot_fallback.dat")
	check(GameManager.begin_run(8801, 0, "pulse_assault") == OK, "write generation 1 to slot A")
	var fallback_run_id: String = GameManager.get_run_state().id
	check(GameManager.clear_node("battle_1") == OK, "write generation 2 to slot B")
	var bad_slot := SaveManager.save_path + ".alt" if SaveManager._live_path == SaveManager.save_path else SaveManager.save_path
	var corrupt := FileAccess.open(bad_slot, FileAccess.WRITE)
	corrupt.store_string("corrupted_bytes")
	corrupt.close()
	check(SaveManager.load_state() == OK and SaveManager.active_run().get("id") == fallback_run_id, "single corrupt slot falls back to intact slot")
	var other_slot := SaveManager.save_path if bad_slot.ends_with(".alt") else SaveManager.save_path + ".alt"
	var corrupt2 := FileAccess.open(other_slot, FileAccess.WRITE)
	corrupt2.store_string("corrupted_bytes_2")
	corrupt2.close()
	check(SaveManager.load_state() != OK, "both corrupt slots still fail cleanly")
