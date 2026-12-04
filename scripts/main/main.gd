extends Node3D
## 主控场景：串联启动恢复、3D 战斗/解谜房间切换、HUD、Android 触控层与 GameManager 状态机。

const CombatDefs := preload("res://scripts/combat/combat_defs.gd")
const Map := preload("res://scripts/systems/star_map.gd")
const ArenaScene := preload("res://scenes/levels/arena_3d.tscn")
const PuzzleScene := preload("res://scenes/levels/puzzle_3d.tscn")
const HudScript := preload("res://scripts/ui/hud_overlay.gd")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")
const MenusScript := preload("res://scripts/ui/run_menus.gd")

var world_root: Node3D
var hud: Control
var touch_ui: Control
var menus: Control
var active_stage: Node = null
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

	hud = HudScript.new()
	ui_layer.add_child(hud)
	hud.toggle_touch_requested.connect(_on_toggle_touch)
	hud.back_to_map_requested.connect(_return_to_star_map)
	hud.puzzle_reset_requested.connect(_on_puzzle_reset)
	hud.puzzle_skip_requested.connect(_on_puzzle_skip)

	touch_ui = TouchScript.new()
	ui_layer.add_child(touch_ui)

	menus = MenusScript.new()
	ui_layer.add_child(menus)
	menus.start_run_requested.connect(_on_start_run)
	menus.enter_node_requested.connect(_on_enter_node)
	menus.accept_quest_requested.connect(_on_accept_quest)
	menus.turn_in_quest_requested.connect(_on_turn_in_quest)
	menus.abandon_quest_requested.connect(_on_abandon_quest)
	menus.gold_card_chosen.connect(_on_gold_card_chosen)
	menus.advance_chapter_requested.connect(_on_advance_chapter)
	menus.settle_run_requested.connect(_on_settle_run)
	menus.buy_tech_requested.connect(_on_buy_tech)
	menus.back_to_map_requested.connect(func(): _refresh_from_state())

	_refresh_from_state()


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

	var cleared: Array = run.get("cleared_nodes", [])
	if Map.BOSS in cleared:
		if GameManager.current_chapter < Map.ELITE_COUNTS.size():
			menus.show_chapter_transition(GameManager.next_chapter_choices(), GameManager.current_chapter, note)
		else:
			_try_settle_run(true)
		return

	menus.show_star_map(run, GameManager.get_weapon_tier_label(), _weapon_display_name(String(run.get("weapon_id", "pulse_assault"))), note)


func _clear_stage() -> void:
	if active_stage != null and is_instance_valid(active_stage):
		active_stage.queue_free()
		active_stage = null
	hud.bind_stage(null, GameManager.get_weapon_tier_label(), "", false)


func _on_toggle_touch() -> void:
	InputRouter.set_touch_preview(not InputRouter.touch_preview_enabled)
	hud.update_touch_button_label(InputRouter.is_touch_ui_visible())


func _on_buy_tech(branch_id: String) -> void:
	var res := SaveManager.buy_tech_node(branch_id)
	var note := ""
	if int(res.get("error", ERR_UNAVAILABLE)) == OK:
		note = "已购入节点 %s" % String(res["node"]["id"])
		if String(res.get("weapon_milestone", "")) != "":
			note += " | 解锁流派机制：%s" % String(res["weapon_milestone"])
		if String(res.get("character_milestone", "")) != "":
			note += " | 解锁角色机制：%s" % String(res["character_milestone"])
	_refresh_from_state(note)


func _on_start_run(seed_value: int, tier: int, weapon_id: String) -> void:
	var err := GameManager.begin_run(seed_value, tier, weapon_id)
	if err == OK:
		_prep_seed = 0
		_refresh_from_state()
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
	arena.setup_stage(node_id, kind, map, mods, is_revisit, false)
	arena.combat_won.connect(_on_combat_won)
	arena.player_defeated.connect(func(): _on_settle_run(false))
	arena.quest_material_picked.connect(_on_material_picked)
	hud.bind_stage(arena, "%s [%s]" % [_weapon_display_name(String(mods["weapon_id"])), String(mods["weapon_tier_label"])], "第%d章 %s图" % [GameManager.current_chapter, String(map["tier_name"])], false)
	if is_revisit:
		arena.spawn_quest_material_if_needed(run)
		hud.set_back_button_visible(true)


func _launch_puzzle() -> void:
	_clear_stage()
	menus.visible = false
	var run := GameManager.get_run_state()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var puzzle := PuzzleScene.instantiate()
	world_root.add_child(puzzle)
	active_stage = puzzle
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
	var err := GameManager.clear_node(node_id)
	if err != OK:
		hud.set_run_status("清关存档失败：%s" % error_string(err))
		hud.set_back_button_visible(true)
		return
	var run := GameManager.get_run_state()
	if not run.get("pending_cards", []).is_empty() or node_id == Map.BOSS:
		_return_to_star_map()
	else:
		if active_stage != null and active_stage.has_method("spawn_quest_material_if_needed"):
			active_stage.spawn_quest_material_if_needed(run)
		hud.set_back_button_visible(true)


func _on_material_picked(quest_id: String, node_id: String) -> void:
	var err := GameManager.collect_quest_material(quest_id, node_id)
	if err == OK:
		if active_stage != null and active_stage.has_method("confirm_sample_collected"):
			active_stage.confirm_sample_collected()
		hud.set_run_status("已拾取曲率样本！可返回星图交付")
	else:
		hud.set_run_status("样本存档失败（%s），请稍后重试拾取" % error_string(err))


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
	var err := GameManager.turn_in_quest(quest_id)
	_refresh_from_state("" if err == OK else "交付任务失败：%s" % error_string(err))


func _on_abandon_quest(quest_id: String) -> void:
	var err := GameManager.abandon_quest(quest_id)
	_refresh_from_state("" if err == OK else "放弃任务失败：%s" % error_string(err))


func _on_gold_card_chosen(card_id: String) -> void:
	var err := GameManager.choose_gold_card(card_id)
	_refresh_from_state("" if err == OK else "金卡选择存档失败：%s" % error_string(err))


func _on_advance_chapter(tier: int) -> void:
	var err := GameManager.advance_chapter(tier)
	_refresh_from_state("" if err == OK else "章节跃迁存档失败：%s" % error_string(err))


func _on_settle_run(won: bool) -> void:
	_try_settle_run(won)


func _try_settle_run(won: bool) -> Error:
	_clear_stage()
	var err := GameManager.finish_run(won)
	if err != OK:
		menus.show_settlement_error(won, error_string(err))
		return err
	_prep_seed = 0
	var note := "胜利通关！科技点已原子结算" if won else "已返航结算科技点"
	_refresh_from_state(note)
	return OK
