extends Control
## 单局全流程 UI：开局整备（选枪+白绿金星图+160科技树）、星图导航、NPC任务、Boss提醒、金卡三选一、章节转场与结算。

signal start_run_requested(seed_value: int, tier: int, weapon_id: String)
signal enter_node_requested(node_id: String)
signal accept_quest_requested(quest_id: String)
signal turn_in_quest_requested(quest_id: String)
signal abandon_quest_requested(quest_id: String)
signal gold_card_chosen(card_id: String)
signal advance_chapter_requested(tier: int)
signal settle_run_requested(won: bool)
signal buy_tech_requested(branch_id: String)
signal back_to_map_requested

const TechTree := preload("res://scripts/systems/tech_tree.gd")
const Map := preload("res://scripts/systems/star_map.gd")

var _panel: PanelContainer
var _title: Label
var _body: VBoxContainer
var _selected_weapon: String = "pulse_assault"
var _seed_value: int = 20261205


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_shell()


func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.06, 0.11, 0.82)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(860, 540)
	center.add_child(_panel)

	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 20)
	_panel.add_child(margin)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	margin.add_child(root_v)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	root_v.add_child(_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)


func _clear_body() -> void:
	for child in _body.get_children():
		child.queue_free()


func show_prep_screen(choices: Array[Dictionary], meta: Dictionary, content: Resource, seed_value: int = 20261205, note: String = "") -> void:
	visible = true
	_clear_body()
	_seed_value = seed_value
	_title.text = "《三体：星际肉鸽》— 开局整备与 160 节点科技树"
	if not note.is_empty():
		var note_lbl := Label.new()
		note_lbl.text = note
		note_lbl.modulate = Color(0.45, 0.95, 0.72)
		_body.add_child(note_lbl)

	var w_label := Label.new()
	w_label.text = "1. 选择初始武器："
	_body.add_child(w_label)

	var w_grid := GridContainer.new()
	w_grid.name = "WeaponGrid"
	w_grid.columns = 4
	w_grid.add_theme_constant_override("h_separation", 8)
	w_grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(w_grid)
	var first_btn: Button = null
	for w in content.weapons:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(192, 52)
		var mark := " [已选]" if w.id == _selected_weapon else ""
		btn.text = "%s%s\n伤%.0f | 弹%d" % [w.display_name, mark, w.damage, w.magazine_size]
		var wid: String = w.id
		btn.pressed.connect(func():
			_selected_weapon = wid
			show_prep_screen(choices, meta, content, _seed_value, note)
		)
		w_grid.add_child(btn)
		if first_btn == null:
			first_btn = btn

	var m_label := Label.new()
	m_label.text = "2. 选择第 I 章星图品质（白 / 绿 / 金）："
	_body.add_child(m_label)

	var m_box := HBoxContainer.new()
	_body.add_child(m_box)
	for choice in choices:
		var tier: int = int(choice.get("tier", 0))
		var tier_name: String = String(choice.get("tier_name", "白"))
		var strength: int = int(choice.get("enemy_strength_percent", 100))
		var reward: int = int(choice.get("reward_percent", 100))
		var hazards: int = int(choice.get("simultaneous_hazards", 1))
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(250, 56)
		btn.text = "%s图 | 怪强%d%% 奖励%d%% 机关%d" % [tier_name, strength, reward, hazards]
		btn.pressed.connect(func(): start_run_requested.emit(_seed_value, tier, _selected_weapon))
		m_box.add_child(btn)

	var tp: int = int(meta.get("tech_points", 0))
	var branch_nodes: Dictionary = meta.get("branch_nodes", {})
	var total_nodes := TechTree.total_nodes(branch_nodes)
	var char_ms := TechTree.character_milestones(branch_nodes)
	var t_label := Label.new()
	t_label.text = "3. 局外科技树（可用科技点：%d | 总节点：%d/160 | 角色里程碑：%d/10）" % [tp, total_nodes, char_ms.size()]
	_body.add_child(t_label)

	var grid := GridContainer.new()
	grid.columns = 2
	_body.add_child(grid)
	for branch_id in TechTree.BRANCHES:
		var count := TechTree.purchased_count(branch_nodes, branch_id)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(380, 44)
		if count >= TechTree.NODES_PER_BRANCH:
			btn.text = "%s (%d/20 已满)" % [branch_id, count]
			btn.disabled = true
		else:
			var next_def := TechTree.node_definition(branch_id, count + 1)
			var cost: int = int(next_def.get("cost", 1))
			btn.text = "+1 %s (%d/20 | 花费%d点)" % [branch_id, count, cost]
			btn.disabled = tp < cost
			var bid: String = branch_id
			btn.pressed.connect(func(): buy_tech_requested.emit(bid))
		grid.add_child(btn)

	if first_btn != null:
		first_btn.grab_focus()


func show_star_map(run_state: Dictionary, weapon_label: String, weapon_display_name: String = "", note: String = "") -> void:
	visible = true
	_clear_body()
	if not note.is_empty():
		var note_lbl := Label.new()
		note_lbl.text = note
		note_lbl.modulate = Color(1.0, 0.55, 0.35)
		_body.add_child(note_lbl)
	var maps: Array = run_state.get("maps", [])
	var map: Dictionary = maps.back() if not maps.is_empty() else {}
	var cleared: Array = run_state.get("cleared_nodes", [])
	var clears: int = int(run_state.get("effective_clears", 0))
	var pts: int = int(run_state.get("earned_tech_points", 0))
	var w_name := weapon_display_name if not weapon_display_name.is_empty() else String(run_state.get("weapon_id", "pulse_assault"))
	var region_name: String = String(map.get("region_name", ""))
	var env_affixes: Array = map.get("affixes", [])
	var enemy_affixes: Array = map.get("enemy_affixes", [])
	_title.text = "星图第 %d 章 %s（%s品）| 武器：%s [%s] | 清关：%d | 科技点：%d" % [
		int(map.get("chapter", 1)),
		region_name,
		String(map.get("tier_name", "白")),
		w_name,
		weapon_label,
		clears,
		pts,
	]
	if not env_affixes.is_empty() or not enemy_affixes.is_empty():
		var affix_lbl := Label.new()
		affix_lbl.text = "环境机关：%s | 精英/Boss词缀：%s" % [_format_affixes(env_affixes), _format_affixes(enemy_affixes)]
		affix_lbl.modulate = Color(0.86, 0.88, 0.98)
		_body.add_child(affix_lbl)

	var quest_states: Dictionary = run_state.get("quest_states", {})
	var quests: Dictionary = map.get("quests", {})
	var target_material_nodes: Dictionary = {}
	for qid_var in quests:
		var qid: String = String(qid_var)
		var qs: Dictionary = quest_states.get(qid, {})
		if String(qs.get("status", "")) == "accepted":
			var needed: Array = quests[qid].get("materials", [])
			var got: Array = qs.get("materials", [])
			for m_var in needed:
				var mid: String = String(m_var)
				if mid not in got:
					target_material_nodes[mid] = true
			var q_lbl := Label.new()
			q_lbl.text = "支线任务[%s]：已采集样本 %d / %d" % [qid, got.size(), needed.size()]
			q_lbl.modulate = Color(0.45, 0.92, 1.0)
			_body.add_child(q_lbl)

	var nodes: Dictionary = map.get("nodes", {})
	var grid := GridContainer.new()
	grid.columns = 3
	_body.add_child(grid)

	var first_focus: Button = null
	for nid_var in nodes:
		var nid: String = String(nid_var)
		if nid == Map.START:
			continue
		var node_info: Dictionary = nodes[nid]
		var kind: String = String(node_info.get("kind", ""))
		var can_enter := GameManager.can_enter_node(nid)
		var is_cleared := nid in cleared
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(250, 56)
		var status := "✓已清" if is_cleared else ("▶可进入" if can_enter else "🔒未解锁")
		var sample_tag := " ★样本" if target_material_nodes.has(nid) else ""
		btn.text = "%s (%s)%s [%s]" % [nid, kind, sample_tag, status]
		btn.disabled = not can_enter
		btn.pressed.connect(func(): enter_node_requested.emit(nid))
		grid.add_child(btn)
		if first_focus == null and not btn.disabled:
			first_focus = btn

	var ret_btn := Button.new()
	ret_btn.custom_minimum_size = Vector2(220, 44)
	ret_btn.text = "提前返航结算科技点"
	ret_btn.pressed.connect(func(): settle_run_requested.emit(false))
	_body.add_child(ret_btn)

	if first_focus != null:
		first_focus.grab_focus()


func show_npc_dialog(quest_id: String, quest_data: Dictionary, q_state: Dictionary, is_turn_in: bool) -> void:
	visible = true
	_clear_body()
	_title.text = "NPC 联络：曲率工程师"
	var status: String = String(q_state.get("status", "none"))
	var mats_needed: Array = quest_data.get("materials", [])
	var mats_have: Array = q_state.get("materials", [])

	var info := Label.new()
	if not is_turn_in:
		info.text = "任务：前往 %s 采集 %d 份曲率样本（当前状态：%s）。" % [str(mats_needed), mats_needed.size(), status]
	else:
		info.text = "交付点：已收集样本 %d / %d（当前状态：%s）。" % [mats_have.size(), mats_needed.size(), status]
	_body.add_child(info)

	var focused := false
	if not is_turn_in and status == "none":
		var acc := Button.new()
		acc.custom_minimum_size = Vector2(220, 46)
		acc.text = "接取任务"
		acc.pressed.connect(func(): accept_quest_requested.emit(quest_id))
		_body.add_child(acc)
		acc.grab_focus()
		focused = true
	elif is_turn_in and status == "accepted":
		if mats_have.size() >= mats_needed.size():
			var turn := Button.new()
			turn.custom_minimum_size = Vector2(220, 46)
			turn.text = "交付样本领取奖励"
			turn.pressed.connect(func(): turn_in_quest_requested.emit(quest_id))
			_body.add_child(turn)
			turn.grab_focus()
			focused = true
		var ab := Button.new()
		ab.custom_minimum_size = Vector2(220, 46)
		ab.text = "放弃支线（不卡主线）"
		ab.pressed.connect(func(): abandon_quest_requested.emit(quest_id))
		_body.add_child(ab)
		if not focused:
			ab.grab_focus()
			focused = true

	var back_btn := Button.new()
	back_btn.custom_minimum_size = Vector2(220, 46)
	back_btn.text = "返回星图"
	back_btn.pressed.connect(func(): back_to_map_requested.emit())
	_body.add_child(back_btn)
	if not focused:
		back_btn.grab_focus()


func show_boss_warning(pending_quests: Array[String], on_confirm_enter: Callable, on_abandon_and_enter: Callable = Callable()) -> void:
	visible = true
	_clear_body()
	_title.text = "进入 Boss 战前提醒"
	var lbl := Label.new()
	lbl.text = "当前仍有未完成支线：%s。是否直接进入 Boss 战？" % str(pending_quests)
	_body.add_child(lbl)

	var back_btn := Button.new()
	back_btn.custom_minimum_size = Vector2(260, 46)
	back_btn.text = "返回星图继续支线"
	back_btn.pressed.connect(func(): back_to_map_requested.emit())
	_body.add_child(back_btn)
	back_btn.grab_focus()

	if on_abandon_and_enter.is_valid():
		var ab_btn := Button.new()
		ab_btn.custom_minimum_size = Vector2(260, 46)
		ab_btn.text = "放弃未完支线并进入 Boss 战"
		ab_btn.pressed.connect(on_abandon_and_enter)
		_body.add_child(ab_btn)

	var go_btn := Button.new()
	go_btn.custom_minimum_size = Vector2(260, 46)
	go_btn.text = "直接进入 Boss 战"
	go_btn.pressed.connect(on_confirm_enter)
	_body.add_child(go_btn)


func show_gold_card_choices(choices: Array, content: Resource, note: String = "") -> void:
	visible = true
	_clear_body()
	_title.text = "金卡三选一"
	if not note.is_empty():
		var note_lbl := Label.new()
		note_lbl.text = note
		note_lbl.modulate = Color(1.0, 0.55, 0.35)
		_body.add_child(note_lbl)
	var first: Button = null
	for cid_var in choices:
		var cid: String = String(cid_var)
		var display := cid
		for card in content.gold_cards:
			if card.id == cid:
				var tag := "[通用]" if card.weapon_id.is_empty() else "[%s]" % _weapon_name(content, card.weapon_id)
				display = "%s %s (%s)" % [tag, card.display_name, _format_card_effect(card.effect_id, card.magnitude)]
				break
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(380, 52)
		btn.text = display
		btn.pressed.connect(func(): gold_card_chosen.emit(cid))
		_body.add_child(btn)
		if first == null:
			first = btn
	if first != null:
		first.grab_focus()


func show_chapter_transition(next_options: Array[int], chapter: int, note: String = "") -> void:
	visible = true
	_clear_body()
	_title.text = "第 %d 章 Boss 已击败！选择下一章星图" % chapter
	if not note.is_empty():
		var note_lbl := Label.new()
		note_lbl.text = note
		note_lbl.modulate = Color(1.0, 0.55, 0.35)
		_body.add_child(note_lbl)
	var names := ["白", "绿", "金", "红"]
	var first: Button = null
	for tier in next_options:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(320, 50)
		btn.text = "跃迁第 %d 章（%s品星图）" % [chapter + 1, names[tier]]
		var t: int = tier
		btn.pressed.connect(func(): advance_chapter_requested.emit(t))
		_body.add_child(btn)
		if first == null:
			first = btn

	var settle_btn := Button.new()
	settle_btn.custom_minimum_size = Vector2(320, 48)
	settle_btn.text = "提前返航结算科技点"
	settle_btn.pressed.connect(func(): settle_run_requested.emit(false))
	_body.add_child(settle_btn)
	if first != null:
		first.grab_focus()


func show_settlement_error(won: bool, err_text: String) -> void:
	visible = true
	_clear_body()
	_title.text = "存档结算写入失败（进度未丢失）"
	var lbl := Label.new()
	lbl.text = "未能写入结算存档（%s），当前单局进度仍安全保留，请排查磁盘后重试。" % err_text
	lbl.modulate = Color(1.0, 0.55, 0.35)
	_body.add_child(lbl)

	var retry_btn := Button.new()
	retry_btn.custom_minimum_size = Vector2(260, 48)
	retry_btn.text = "重试结算"
	retry_btn.pressed.connect(func(): settle_run_requested.emit(won))
	_body.add_child(retry_btn)
	retry_btn.grab_focus()

	if not won:
		var back_btn := Button.new()
		back_btn.custom_minimum_size = Vector2(260, 48)
		back_btn.text = "返回星图"
		back_btn.pressed.connect(func(): back_to_map_requested.emit())
		_body.add_child(back_btn)


func _format_affixes(ids: Array) -> String:
	if ids.is_empty():
		return "无"
	const LABELS := {
		"solar_flare": "太阳耀斑",
		"gravity_wave": "引力波震荡",
		"dark_domain": "低光速黑域",
		"unstable_orbit": "失稳轨道",
		"reinforced": "重装强化",
		"accelerated": "超速推进",
		"overcharged": "过载弹幕",
		"phase_guard": "相位护盾",
		"void_tempered": "虚空抗性",
	}
	var out: Array[String] = []
	for id_var in ids:
		var key := String(id_var)
		out.append(String(LABELS.get(key, key)))
	return "、".join(out)


func _weapon_name(content: Resource, weapon_id: String) -> String:
	for w in content.weapons:
		if w.id == weapon_id:
			return w.display_name
	return weapon_id


func _format_card_effect(effect_id: String, mag: float) -> String:
	if mag >= 1.0:
		if is_equal_approx(mag, roundf(mag)):
			return "+%d %s" % [roundi(mag), effect_id]
		return "+%.1f %s" % [mag, effect_id]
	return "+%.0f%% %s" % [mag * 100.0, effect_id]
