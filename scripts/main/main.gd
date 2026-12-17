extends Node3D
## 主控场景：串联启动恢复、3D 战斗/解谜房间切换、HUD、Android 触控层与 GameManager 状态机。

const CombatDefs := preload("res://scripts/combat/combat_defs.gd")
const Balance := preload("res://scripts/systems/balance_config.gd")
const DualRuntime := preload("res://scripts/combat/dual_weapon_runtime.gd")
const Map := preload("res://scripts/systems/star_map.gd")
const Rewards := preload("res://scripts/systems/tech_rewards.gd")
const ArenaScene := preload("res://scenes/levels/arena_3d.tscn")
const PuzzleScene := preload("res://scenes/levels/puzzle_3d.tscn")
const HudScript := preload("res://scripts/ui/hud_overlay.gd")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")
const MenusScript := preload("res://scripts/ui/run_menus.gd")
const TechResearch := preload("res://scenes/ui/tech_research.tscn")

var world_root: Node3D
var hud: Control
var touch_ui: Control
var menus: Control
const Skills = preload("res://scripts/combat/skill_runtime.gd")
var skills: Skills
var loadout: DualRuntime
var active_stage: Node = null
var end_vfx_delay_enabled: bool = DisplayServer.get_name() != "headless"
var _pending_end_transition: bool = false
var _end_transition_id: int = 0
var _compat_warmup_handle: Dictionary = {}
var _prep_seed: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UIRoot"
	add_child(ui_layer)

	touch_ui = TouchScript.new()
	ui_layer.add_child(touch_ui)

	hud = HudScript.new()
	ui_layer.add_child(hud)
	hud.toggle_touch_requested.connect(_on_toggle_touch)
	hud.back_to_map_requested.connect(_on_hud_back_to_map)
	hud.puzzle_reset_requested.connect(_on_puzzle_reset)
	hud.puzzle_skip_requested.connect(_on_puzzle_skip)
	hud.swap_weapon_requested.connect(_on_hud_swap)

	menus = MenusScript.new()
	ui_layer.add_child(menus)
	menus.start_run_requested.connect(_on_start_run)
	menus.unlock_tasks_requested.connect(_open_weapon_tasks)
	menus.claim_weapon_task_requested.connect(_claim_weapon_task)
	menus.weapon_picker_requested.connect(_open_weapon_picker)
	menus.enter_node_requested.connect(_on_enter_node)
	menus.accept_quest_requested.connect(_on_accept_quest)
	menus.turn_in_quest_requested.connect(_on_turn_in_quest)
	menus.abandon_quest_requested.connect(_on_abandon_quest)
	menus.gold_card_chosen.connect(_on_gold_card_chosen)
	menus.advance_chapter_requested.connect(_on_advance_chapter)
	menus.settle_run_requested.connect(_on_settle_run)
	menus.retreat_requested.connect(func(): _try_settle_run(false, true))
	menus.return_title_requested.connect(func(): get_tree().change_scene_to_file("res://scenes/ui/title_screen.tscn"))
	menus.replay_requested.connect(func(): _refresh_from_state())
	menus.visibility_changed.connect(_sync_menu_visibility)
	InputRouter.touch_mode_changed.connect(_on_touch_mode_changed)
	menus.tech_research_requested.connect(_open_tech_research)
	menus.back_to_map_requested.connect(func(): _refresh_from_state())
	menus.field_guide_requested.connect(func(): menus.show_field_guide(func(): _refresh_from_state(), false))

	_refresh_from_state()
	_sync_menu_visibility()


func _exit_tree() -> void:
	if InputRouter.touch_mode_changed.is_connected(_on_touch_mode_changed):
		InputRouter.touch_mode_changed.disconnect(_on_touch_mode_changed)


func _on_touch_mode_changed(_enabled: bool) -> void:
	_sync_menu_visibility()


func _sync_menu_visibility() -> void:
	var playing := not menus.visible and is_instance_valid(active_stage)
	if hud.visible and not playing:
		InputRouter.reset_touch_inputs()
	hud.visible = playing
	touch_ui.visible = hud.visible and InputRouter.is_touch_ui_visible()
	hud.update_touch_button_label(InputRouter.is_touch_ui_visible())


func _ensure_prep_seed() -> int:
	if _prep_seed == 0:
		var s := int(_rng.randi())
		_prep_seed = s if s != 0 else 1
	return _prep_seed


func _refresh_from_state(note: String = "") -> void:
	var run := GameManager.get_run_state()
	if run.is_empty():
		_clear_stage()
		var seed_val := _ensure_prep_seed()
		var choices := GameManager.start_choices(seed_val)
		menus.show_prep_screen(choices, SaveManager.meta_data, GameManager.content, seed_val, note)
		return

	var pending: Array = run.get("pending_cards", [])
	if not pending.is_empty():
		var first_offer: Dictionary = pending[0]
		menus.show_gold_card_choices(first_offer.get("choices", []), GameManager.content, note)
		return

	var remaining := GameManager.leap_choices()
	if not remaining.is_empty():
		menus._screen("leap", "技能跃升", Vector2(860, 360), note)
		menus.show_leap_choices(run.weapon_id, remaining, 4 - remaining.size(), _choose_leap, false, String(run.get("secondary_weapon_id", "")), note)
		return

	var cleared: Array = run.get("cleared_nodes", [])
	if Map.BOSS in cleared:
		if GameManager.current_chapter < Map.ELITE_COUNTS.size():
			menus.show_chapter_transition(GameManager.next_chapter_choices(), GameManager.current_chapter, note)
		else:
			_try_settle_run(true)
		return

	menus.show_star_map(run, GameManager.get_weapon_tier_label(), _loadout_label(run), note)


func _choose_leap(slot: String) -> void:
	var err := GameManager.choose_leap(slot)
	_refresh_from_state.call_deferred("" if err == OK else "跃升保存失败，请重试 " + error_string(err))


func _clear_stage() -> void:
	if not _compat_warmup_handle.is_empty():
		VfxManager.finish_compatibility_warmup(_compat_warmup_handle)
		_compat_warmup_handle = {}
	if is_instance_valid(loadout):
		if loadout.running and is_instance_valid(active_stage) and not active_stage._combat_finished and not active_stage.is_combat_locked():
			loadout.save_checkpoint(true)
		loadout.stop()
		loadout = null
	if is_instance_valid(skills):
		hud.bind_skill_bus(null)
		touch_ui.bind_skill_bus(null)
		skills = null
	_end_transition_id += 1
	_pending_end_transition = false
	if active_stage != null and is_instance_valid(active_stage):
		active_stage.queue_free()
		active_stage = null
	_sync_menu_visibility()
	hud.bind_stage(null, GameManager.get_weapon_tier_label(), "", false)


func _on_toggle_touch() -> void:
	InputRouter.set_touch_preview(not InputRouter.touch_preview_enabled)
	hud.update_touch_button_label(InputRouter.is_touch_ui_visible())


func _open_tech_research(branch_id: String) -> void:
	var screen := TechResearch.instantiate()
	screen.branch_id = branch_id
	menus.hide()
	menus.get_parent().add_child(screen)
	screen.closed.connect(func():
		screen.hide()
		screen.queue_free()
		_refresh_from_state()
		var entry := menus.find_child("OpenResearch", true, false) as Button
		if entry != null:
			entry.grab_focus()
	)


func _on_start_run(seed_value: int, tier: int, weapon_id: String, secondary_weapon_id: String = "") -> void:
	var err := GameManager.begin_run(seed_value, tier, weapon_id, secondary_weapon_id)
	if err == OK:
		_prep_seed = 0
		_refresh_from_state()
		_play_departure(2.4)
	else:
		_refresh_from_state("开局存档写入失败：%s" % error_string(err))


func _on_enter_node(node_id: String) -> void:
	if not GameManager.can_enter_node(node_id):
		return
	var run := GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var kind: String = String(map["nodes"][node_id]["kind"])
	var cleared: Array = run.get("cleared_nodes", [])

	if kind == Map.NPC_OFFER or kind == Map.NPC_TURN_IN:
		var quests: Dictionary = map.get("quests", {})
		for qid_var in quests:
			var qid: String = String(qid_var)
			var q: Dictionary = quests[qid]
			if q["offer"] == node_id or q["turn_in"] == node_id:
				var qs: Dictionary = run.get("quest_states", {}).get(qid, {})
				menus.show_npc_dialog(qid, q, qs, kind == Map.NPC_TURN_IN)
				return
	elif kind == Map.RESOURCE:
		var res_note := ""
		if node_id not in cleared:
			var err := GameManager.clear_node(node_id)
			if err != OK:
				res_note = "补给存档失败：%s" % error_string(err)
		_refresh_from_state(res_note)
	elif kind == Map.PUZZLE:
		_launch_puzzle()
	elif kind == Map.BOSS:
		var unfinished := GameManager.unfinished_quests()
		if not unfinished.is_empty():
			menus.show_boss_warning(
				unfinished,
				func(): _launch_arena(node_id, kind, node_id in cleared),
				func():
					for qid in unfinished:
						GameManager.abandon_quest(qid)
					_launch_arena(node_id, kind, node_id in cleared)
			)
		else:
			_launch_arena(node_id, kind, node_id in cleared)
	else:
		_launch_arena(node_id, kind, node_id in cleared)


func _launch_arena(node_id: String, kind: String, is_revisit: bool) -> void:
	_clear_stage()
	menus.visible = false
	var run := GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var arena := ArenaScene.instantiate()
	world_root.add_child(arena)
	active_stage = arena
	_sync_menu_visibility()
	arena.setup_stage(node_id, kind, map, mods, is_revisit, false)
	arena.combat_won.connect(_on_combat_won)
	arena.player_defeated.connect(_on_player_defeated)
	arena.quest_material_picked.connect(_on_material_picked)
	hud.bind_stage(arena, "%s [%s]" % [_weapon_display_name(String(mods["weapon_id"])), String(mods["weapon_tier_label"])], "第%d章 %s图" % [GameManager.current_chapter, String(map["tier_name"])], false)
	if not is_revisit:
		var secondary_mods := {}
		var second: String = run.get("secondary_weapon_id", "")
		if not second.is_empty():
			var secondary_run := run.duplicate()
			secondary_run.weapon_id = second
			secondary_mods = CombatDefs.build_combat_modifiers(GameManager.content, secondary_run, SaveManager.meta_data)
		loadout = DualRuntime.new()
		arena.add_child(loadout)
		hud.bind_skill_bus(loadout.bus)
		touch_ui.bind_skill_bus(loadout.bus)
		loadout.held_changed.connect(func(runtime):
			skills = runtime
			var slot_name := "" if loadout.secondary == null else ("主槽 · " if loadout.active_slot == "primary" else "副槽 · ")
			hud.bind_held_weapon(runtime.gun, "%s%s [%s]" % [slot_name, _weapon_display_name(runtime.id), mods.weapon_tier_label]))
		loadout.standby_state_changed.connect(hud.apply_dual_weapon_state)
		loadout.setup(arena, run, secondary_mods, GameManager.checkpoint_combat)
		if VfxManager.uses_live_compatibility():
			arena.process_mode = Node.PROCESS_MODE_DISABLED
			hud.set_run_status("正在准备战场…")
			var loadout_ids: Array[String] = [String(run.get("weapon_id", ""))]
			if not second.is_empty():
				loadout_ids.append(second)
			if arena.sfx != null and arena.sfx.has_method("warm_loadout_tags"):
				arena.sfx.warm_loadout_tags(loadout_ids)
			_compat_warmup_handle = VfxManager.begin_compatibility_warmup(arena.camera, loadout.compatibility_equipment())
			_release_compatibility_entry(arena, "第%d章 %s图" % [GameManager.current_chapter, map.tier_name])
	if is_revisit:
		arena.spawn_quest_material_if_needed(run)
		hud.set_back_button_visible(true)


func _release_compatibility_entry(stage: Node, description: String) -> void:
	# Wait one process frame so BaseMaterial3D::flush_changes() binds all newly
	# loaded/cloned shaders, then one frame_post_draw so GLES3 compiles & swaps them.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not _compat_warmup_handle.is_empty():
		VfxManager.finish_compatibility_warmup(_compat_warmup_handle)
		_compat_warmup_handle = {}
	await get_tree().process_frame
	if is_instance_valid(stage) and stage == active_stage and not stage.is_queued_for_deletion():
		stage.process_mode = Node.PROCESS_MODE_INHERIT
		InputRouter.clear_buffers()
		hud.set_run_status(description)


func _launch_puzzle() -> void:
	_clear_stage()
	menus.visible = false
	var run := GameManager.get_run_state()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var puzzle := PuzzleScene.instantiate()
	world_root.add_child(puzzle)
	active_stage = puzzle
	_sync_menu_visibility()
	puzzle.setup_puzzle(mods, false)
	puzzle.timer_updated.connect(hud.update_puzzle_status)
	puzzle.puzzle_completed.connect(_on_puzzle_completed)
	puzzle.puzzle_skipped.connect(_return_to_star_map)
	hud.bind_stage(puzzle, "相位校准", "10秒轻解谜", true)


func _on_puzzle_reset() -> void:
	if active_stage != null and active_stage.has_method("reset_puzzle"):
		active_stage.reset_puzzle()


func _on_puzzle_skip() -> void:
	if active_stage != null and active_stage.has_method("skip_puzzle"):
		active_stage.skip_puzzle()


func _on_puzzle_completed() -> void:
	var run := GameManager.get_run_state()
	if "puzzle" not in run.get("cleared_nodes", []):
		var err := GameManager.clear_node("puzzle")
		if err != OK:
			hud.set_run_status("解谜存档失败：%s" % error_string(err))
			hud.set_back_button_visible(true)
			return
	_return_to_star_map()


func _on_combat_won(node_id: String) -> void:
	if _pending_end_transition:
		return
	var snapshot := loadout.snapshot(true) if is_instance_valid(loadout) else {}
	if is_instance_valid(loadout):
		loadout.stop()
	var err := GameManager.clear_node(node_id, snapshot)
	if err != OK:
		hud.set_run_status("清关存档失败：%s" % error_string(err))
		hud.set_back_button_visible(true)
		return
	var run := GameManager.get_run_state()
	if not run.get("pending_cards", []).is_empty() or node_id == Map.BOSS:
		# 真实局内保留场地与相机播完 Boss 1.2s 溶解/末杀重震，再切换选卡或章末结算界面
		var delay := 1.35 if node_id == Map.BOSS else 0.55
		_schedule_end_transition(delay, _return_to_star_map)
	else:
		if active_stage != null and active_stage.has_method("spawn_quest_material_if_needed"):
			active_stage.spawn_quest_material_if_needed(run)
		hud.set_back_button_visible(true)


func _on_player_defeated() -> void:
	if _pending_end_transition:
		return
	_schedule_end_transition(0.55, func(): _on_settle_run(false))


func _schedule_end_transition(delay_seconds: float, action: Callable) -> void:
	if not end_vfx_delay_enabled or delay_seconds <= 0.0 or active_stage == null or not is_instance_valid(active_stage) or not is_inside_tree():
		action.call()
		return
	_pending_end_transition = true
	_end_transition_id += 1
	var token := _end_transition_id
	if hud != null:
		hud.set_back_button_visible(false)
	if active_stage.has_method("lock_combat_for_end_sequence"):
		active_stage.lock_combat_for_end_sequence()
	get_tree().create_timer(delay_seconds, true, false, true).timeout.connect(func():
		if token != _end_transition_id:
			return
		_pending_end_transition = false
		action.call()
	, CONNECT_ONE_SHOT)


func _on_hud_back_to_map() -> void:
	if _pending_end_transition:
		return
	_return_to_star_map()


func is_end_transition_pending() -> bool:
	return _pending_end_transition


func _on_material_picked(quest_id: String, node_id: String) -> void:
	var err := GameManager.collect_quest_material(quest_id, node_id)
	if err == OK:
		if active_stage != null and active_stage.has_method("confirm_sample_collected"):
			active_stage.confirm_sample_collected()
		hud.set_run_status("已拾取曲率样本！可返回星图交付")
	else:
		hud.set_run_status("样本存档失败（%s），请稍后重试拾取" % error_string(err))


func _notification(what: int) -> void:
	if (what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED) and is_instance_valid(loadout) and loadout.running and is_instance_valid(active_stage) and not active_stage._combat_finished:
		loadout.save_checkpoint(true)


func _input(event: InputEvent) -> void:
	if not is_instance_valid(loadout) or not is_instance_valid(active_stage) or menus.visible or not hud.visible:
		return
	var slot := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1, KEY_KP_1: slot = "primary"
			KEY_2, KEY_KP_2: slot = "secondary"
			KEY_TAB: pass
			_: return
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		pass
	else:
		return
	if loadout.secondary != null and loadout.running and not active_stage._combat_finished and not active_stage.is_combat_locked():
		loadout.switch_to(slot)
		get_viewport().set_input_as_handled()


func _on_hud_swap() -> void:
	if is_instance_valid(loadout) and is_instance_valid(active_stage) and not menus.visible and hud.visible:
		active_stage.player.suppress_swap_click_fire()
		loadout.switch_to()


func _loadout_label(run: Dictionary) -> String:
	var primary := _weapon_display_name(run.weapon_id)
	var second: String = run.get("secondary_weapon_id", "")
	return primary if second.is_empty() else "%s / %s" % [primary, _weapon_display_name(second)]


func _open_weapon_tasks(back: Callable, note: String = "") -> void:
	menus.show_weapon_tasks(SaveManager.weapon_unlock_snapshot(), back, note)


func _claim_weapon_task(id: String, back: Callable) -> void:
	var error := SaveManager.claim_weapon_task(id)
	if error == OK:
		_open_weapon_picker(func(): _open_weapon_tasks(back))
	else:
		_open_weapon_tasks(back, "领取失败：%s" % error_string(error))


func _open_weapon_picker(back: Callable, note: String = "") -> void:
	var meta := SaveManager.meta_data
	var unowned := Balance.BRANCHES.filter(func(id): return id not in meta.owned_weapons)
	if unowned.is_empty() or meta.pending_weapon_picks <= 0:
		back.call()
		return
	var picker = menus.show_weapon_picker(unowned, not meta.first_clear_rewarded, note)
	picker.weapon_chosen.connect(func(id: String):
		var error := SaveManager.redeem_weapon_pick(id)
		menus.close_weapon_picker()
		if error == OK:
			back.call()
		else:
			_open_weapon_picker(back, "解锁写入失败：%s" % error_string(error)))
	picker.deferred_requested.connect(func():
		menus.close_weapon_picker()
		back.call())
	picker.skill_detail_requested.connect(func(id: String):
		menus.close_weapon_picker()
		menus.show_skill_details(id, func():
			back.call()
			_open_weapon_picker(back)))


func _weapon_display_name(weapon_id: String) -> String:
	for w in GameManager.content.weapons:
		if w.id == weapon_id:
			return w.display_name
	return weapon_id


func _return_to_star_map() -> void:
	_clear_stage()
	_refresh_from_state()


func _on_accept_quest(quest_id: String) -> void:
	var err := GameManager.accept_quest(quest_id)
	_refresh_from_state("" if err == OK else "接取任务失败：%s" % error_string(err))


func _on_turn_in_quest(quest_id: String) -> void:
	var before := GameManager.get_run_state()
	var err := GameManager.turn_in_quest(quest_id)
	if err != OK:
		_refresh_from_state("交付任务失败：%s" % error_string(err))
		return
	var after := GameManager.get_run_state()
	var samples: Array = after["quest_states"][quest_id]["materials"]
	var reward := int(after["earned_tech_points"]) - int(before["earned_tech_points"])
	var gold: bool = after["pending_cards"].size() > before["pending_cards"].size()
	menus.show_quest_receipt(samples.size(), reward, gold)


func _on_abandon_quest(quest_id: String) -> void:
	var err := GameManager.abandon_quest(quest_id)
	_refresh_from_state("" if err == OK else "放弃任务失败：%s" % error_string(err))


func _on_gold_card_chosen(card_id: String) -> void:
	var err := GameManager.choose_gold_card(card_id)
	_refresh_from_state("" if err == OK else "金卡选择存档失败：%s" % error_string(err))


func _on_advance_chapter(tier: int) -> void:
	var err := GameManager.advance_chapter(tier)
	_refresh_from_state("" if err == OK else "章节跃迁存档失败：%s" % error_string(err))
	if err == OK:
		_play_departure(1.6)


func _play_departure(duration: float) -> void:
	var run := GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var chapter := int(map["chapter"])
	menus.play_warp("第 %s 章" % ["I", "II", "III"][chapter - 1], String(map["region_name"]), duration)


func _on_settle_run(won: bool) -> void:
	_try_settle_run(won)


func _try_settle_run(won: bool, retreat: bool = false) -> Error:
	var run := GameManager.get_run_state()
	var was_first_clear: bool = not SaveManager.meta_data.first_clear_completed
	_clear_stage()
	var err := GameManager.finish_run(won)
	if err != OK:
		menus.show_settlement_error(won, error_string(err), retreat)
		return err
	_prep_seed = 0
	_ensure_prep_seed()
	var completed := GameManager.completed_quest_count(run)
	var started := int(run.get("started_at_unix", 0))
	var elapsed := maxi(0, int(Time.get_unix_time_from_system()) - started)
	var time_label := "旧存档未记录"
	if started > 0:
		var minutes := floori(elapsed / 60.0)
		time_label = "%02d:%02d" % [minutes, elapsed % 60]
	var maps: Array = run["maps"]
	var cleared: Array = run["cleared_nodes"]
	var category := "远征完成" if won else ("提前返航" if retreat else "机体损毁")
	var summary := {
		"time": time_label,
		"progress": "第 %s 章\n%d个节点已清理" % [["I", "II", "III"][maps.size() - 1], cleared.size()],
		"points": Rewards.settlement_points(run),
		"quests": completed,
		"weapon": _loadout_label(run),
		"clears": int(run["effective_clears"]),
	}
	var show_result := func(): menus.show_settlement(category, summary)
	show_result.call()
	if won and was_first_clear:
		_open_weapon_picker(show_result)
	return OK
