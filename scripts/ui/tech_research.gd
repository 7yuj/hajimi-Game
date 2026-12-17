extends Control

signal closed

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Tech := preload("res://scripts/systems/tech_tree.gd")
const Graph := preload("res://scripts/ui/tech_graph.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const STAT_NAMES := ["最大生命", "伤害加成", "移动速度", "暴击率", "最大护盾"]
const WEAPON_MILESTONES := [
	["连射", "连锁", "扩容", "连锁·极"],
	["贯穿", "速蓄", "精算", "贯穿·极"],
	["增殖", "斥力", "收束", "增殖·极"],
	["延伸", "速热", "过载", "过载·极"],
	["扩张", "回响", "扩张·极", "回响·极"],
	["折射", "扩散", "保真", "折射·极"],
	["增援", "锁定", "集火", "增援·极"],
	["展宽", "扩域", "驻留", "凝滞"]
]
const CHARACTER_MILESTONES := [
	"二段冲刺", "应急护盾", "机关抗性", "护盾回复", "冲刺回复",
	"绝处逢生", "状态抗性", "相位步", "自适应装甲", "生存本能"
]
const BONUS_LABELS := {
	"fire_rate_bonus": "射速 +%s%%",
	"critical_chain": "暴击连锁倍率 +%s%%",
	"magazine_bonus": "弹匣容量 +%s",
	"pierce_bonus": "贯穿目标 +%s",
	"charge_speed_bonus": "蓄力速度 +%s%%",
	"crit_chance_bonus": "暴击率 +%s%%",
	"pellet_bonus": "弹丸数量 +%s",
	"knockback_bonus": "额外击退 +%s%%",
	"spread_reduction": "扩散角度 −%s%%",
	"beam_range_bonus": "光束射程 +%s",
	"heat_ramp_speed_bonus": "升温速度 +%s%%",
	"heat_damage_bonus": "热量伤害 +%s%%",
	"pull_radius_bonus": "牵引半径 +%s",
	"singularity_echo": "坍缩回响倍率 +%s%%",
	"bounce_bonus": "弹射次数 +%s",
	"bounce_radius_bonus": "弹射半径 +%s",
	"bounce_retention_bonus": "弹射保留伤害 +%s%%",
	"drone_bonus": "哨兵数量 +%s",
	"mark_seconds_bonus": "标记时长 +%s 秒",
	"drone_rate_bonus": "哨兵射速 +%s%%",
	"wave_width_bonus": "震波宽度 +%s",
	"trap_radius_bonus": "陷阱半径 +%s",
	"trap_seconds_bonus": "陷阱时长 +%s 秒",
	"trap_slow_bonus": "陷阱减速 +%s%%",
}

var branch_id := "pulse_assault"
var _selected := 1
var _counts: Dictionary
var _points := 0
var _total := 0
var _character := -1
var _branches: Array[Button] = []
var _milestones: Array[Button] = []
var _weapon_defs: Dictionary
var _last_selected: Dictionary = {}
var _safe_margin: MarginContainer
var _graph: Control
var _balance: Label
var _branch_title: Label
var _branch_progress: Label
var _next_button: Button
var _status: Label
var _detail_title: Label
var _effect: Label
var _requirement: Label
var _milestone_title: Label
var _milestone_effect: Label
var _result: Label
var _next_character: Label
var _buy: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if branch_id not in Tech.BRANCHES:
		branch_id = Tech.BRANCHES[0]
	for weapon in GameManager.content.weapons:
		_weapon_defs[weapon.id] = weapon
	_read_meta()
	_selected = mini(_count() + 1, Tech.NODES_PER_BRANCH)
	_build()
	_update()
	_graph.focus_node(_selected)
	resized.connect(_apply_safe_margin)
	_apply_safe_margin()


func _build() -> void:
	_safe_margin = MarginContainer.new()
	add_child(_safe_margin)
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_safe_margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 20)
	column.add_child(header)
	var title := _label("科技树", 34, UI.TEXT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_balance = _label("", 21, UI.TEXT, true)
	header.add_child(_balance)
	var back := Chamfer.new()
	back.name = "CloseResearch"
	back.text = "返回"
	back.custom_minimum_size = Vector2(116, UI.TOUCH_TARGET if OS.has_feature("mobile") else 48)
	back.pressed.connect(func(): closed.emit())
	header.add_child(back)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var navigation := _panel(body, 204)
	navigation.add_child(_label("武器分支", 18, UI.CYAN, true))
	var branch_scroll := ScrollContainer.new()
	branch_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	branch_scroll.follow_focus = true
	branch_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	navigation.add_child(branch_scroll)
	var rail := VBoxContainer.new()
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail.add_theme_constant_override("separation", 4)
	branch_scroll.add_child(rail)
	var group := ButtonGroup.new()
	var active_branch := get_theme_stylebox("normal", "Button").duplicate() as StyleBoxFlat
	active_branch.bg_color = Color("#123041")
	active_branch.border_color = Color(UI.CYAN, 0.68)
	active_branch.border_width_left = 4
	for id in Tech.BRANCHES:
		var branch := Button.new()
		branch.name = id
		branch.alignment = HORIZONTAL_ALIGNMENT_LEFT
		branch.toggle_mode = true
		branch.button_group = group
		branch.add_theme_stylebox_override("pressed", active_branch)
		branch.add_theme_stylebox_override("hover_pressed", active_branch)
		branch.custom_minimum_size.y = UI.TOUCH_TARGET if OS.has_feature("mobile") else 39.0
		branch.add_theme_font_size_override("font_size", UI.font_size(16))
		branch.pressed.connect(_open_branch.bind(id))
		rail.add_child(branch)
		_branches.append(branch)

	var map := _panel(body)
	var map_header := HBoxContainer.new()
	map_header.add_theme_constant_override("separation", 10)
	map.add_child(map_header)
	_branch_title = _label("", 22, UI.TEXT, true)
	_branch_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_header.add_child(_branch_title)
	_branch_progress = _label("", 14, UI.CYAN)
	map_header.add_child(_branch_progress)
	_next_button = Button.new()
	_next_button.name = "NextResearchNode"
	_next_button.text = "定位下一项"
	_next_button.custom_minimum_size.y = 36.0
	_next_button.pressed.connect(_jump_to_next)
	map_header.add_child(_next_button)
	_graph = Graph.new()
	_graph.node_selected.connect(_select)
	map.add_child(_graph)

	var inspector := _panel(body, 249)
	inspector.add_child(_label("研究详情", 18, UI.CYAN, true))
	var details_scroll := ScrollContainer.new()
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	details_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector.add_child(details_scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_scroll.add_child(details)
	_status = _label("", 14, UI.SECONDARY)
	details.add_child(_status)
	_detail_title = _label("", 24, UI.TEXT, true, true)
	details.add_child(_detail_title)
	_effect = _label("", 24, UI.MINT, true, true)
	details.add_child(_effect)
	_requirement = _label("", 14, UI.SECONDARY, false, true)
	details.add_child(_requirement)
	_add_rule(details)
	_milestone_title = _label("", 18, UI.TEXT, true, true)
	details.add_child(_milestone_title)
	_milestone_effect = _label("", 14, UI.SECONDARY, false, true)
	details.add_child(_milestone_effect)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(space)
	_result = _label("", 14, UI.MINT, false, true)
	details.add_child(_result)
	_buy = Chamfer.new()
	_buy.name = "ResearchPurchase"
	_buy.custom_minimum_size.y = UI.TOUCH_TARGET if OS.has_feature("mobile") else 46
	_buy.pressed.connect(_purchase)
	inspector.add_child(_buy)

	var progress := _panel(column)
	var summary := HBoxContainer.new()
	progress.add_child(summary)
	var subhead := _label("机体里程碑", 18, UI.CYAN, true)
	subhead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(subhead)
	_next_character = _label("", 14, UI.SECONDARY)
	summary.add_child(_next_character)
	var thresholds := HBoxContainer.new()
	thresholds.add_theme_constant_override("separation", 6)
	progress.add_child(thresholds)
	for index in Tech.CHARACTER_MECHANISMS.size():
		var mark := Button.new()
		mark.name = "CharacterMilestone%02d" % (index + 1)
		mark.custom_minimum_size.y = UI.TOUCH_TARGET if OS.has_feature("mobile") else 32.0
		mark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mark.tooltip_text = CHARACTER_MILESTONES[index]
		mark.pressed.connect(_select_character.bind(index))
		thresholds.add_child(mark)
		_milestones.append(mark)


func _panel(parent: Container, width: float = 0.0) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	if width == 0.0:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var frame := get_theme_stylebox("panel", "PanelContainer").duplicate() as StyleBoxFlat
	frame.bg_color = Color("#0b1524")
	for edge in [SIDE_TOP, SIDE_BOTTOM, SIDE_LEFT, SIDE_RIGHT]:
		frame.set_content_margin(edge, 12)
	panel.add_theme_stylebox_override("panel", frame)
	parent.add_child(panel)
	var items := VBoxContainer.new()
	items.add_theme_constant_override("separation", 8)
	panel.add_child(items)
	return items


func _label(value: String, font_size: int, color: Color, bold := false, wrap := false) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_color_override("font_color", color)
	item.add_theme_font_size_override("font_size", UI.font_size(font_size))
	if bold:
		item.add_theme_font_override("font", BOLD)
	if wrap:
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return item


func _add_rule(parent: VBoxContainer) -> void:
	var rule := ColorRect.new()
	rule.color = Color(UI.CYAN, 0.22)
	rule.custom_minimum_size.y = 1.0
	parent.add_child(rule)


func _apply_safe_margin() -> void:
	var cuts := Rect2(Vector2.ZERO, size)
	if OS.has_feature("mobile"):
		var win := Rect2(Vector2(DisplayServer.window_get_position()), Vector2(DisplayServer.window_get_size()))
		var safe := Rect2(DisplayServer.get_display_safe_area()).intersection(win)
		if safe.has_area() and win.has_area():
			var scale_to_canvas := size / win.size
			cuts = Rect2((safe.position - win.position) * scale_to_canvas, safe.size * scale_to_canvas)
	_safe_margin.add_theme_constant_override("margin_left", ceili(cuts.position.x) + 28)
	_safe_margin.add_theme_constant_override("margin_right", ceili(size.x - cuts.end.x) + 28)
	_safe_margin.add_theme_constant_override("margin_top", ceili(cuts.position.y) + 20)
	_safe_margin.add_theme_constant_override("margin_bottom", ceili(size.y - cuts.end.y) + 20)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UI.ABYSS)
	for offset in range(8):
		var distance := float(offset) * 26.0
		draw_line(Vector2(size.x - 300 + distance, 0), Vector2(size.x, 300 - distance), Color(UI.CYAN, 0.05), 1)
	if not OS.has_feature("mobile"):
		draw_line(Vector2(28, 76), Vector2(size.x - 28, 76), Color(UI.CYAN, 0.26), 1.0)


func _read_meta() -> void:
	var meta: Dictionary = SaveManager.meta_data
	_counts = meta.get("branch_nodes", {})
	_points = int(meta.get("tech_points", 0))
	_total = Tech.total_nodes(_counts)


func _count() -> int:
	return Tech.purchased_count(_counts, branch_id)


func _open_branch(id: String) -> void:
	_last_selected[branch_id] = _selected
	branch_id = id
	_selected = int(_last_selected.get(id, mini(_count() + 1, Tech.NODES_PER_BRANCH)))
	_character = -1
	_result.text = ""
	_update()


func _select(number: int) -> void:
	_selected = number
	_character = -1
	_result.text = ""
	_update()


func _jump_to_next() -> void:
	_select(mini(_count() + 1, Tech.NODES_PER_BRANCH))
	_graph.focus_node(_selected)


func _select_character(index: int) -> void:
	_character = index
	_result.text = ""
	_update_detail()


func _update() -> void:
	var count := _count()
	_balance.text = "科技点  %d" % _points
	_branch_title.text = String(_weapon_defs[branch_id].display_name)
	_branch_progress.text = "%02d / %02d 已研究" % [count, Tech.NODES_PER_BRANCH]
	_next_button.disabled = count >= Tech.NODES_PER_BRANCH
	for index in Tech.BRANCHES.size():
		var id: String = Tech.BRANCHES[index]
		var progress := Tech.purchased_count(_counts, id)
		_branches[index].text = "%s    %02d/%02d" % [_weapon_defs[id].display_name, progress, Tech.NODES_PER_BRANCH]
		_branches[index].set_pressed_no_signal(id == branch_id)
	_graph.display(branch_id, count, _selected, _points)
	var remaining := _milestones.size() * Tech.CHARACTER_INTERVAL - _total
	var next := floori(_total / float(Tech.CHARACTER_INTERVAL))
	var maximum: int = Tech.BRANCHES.size() * Tech.NODES_PER_BRANCH
	_next_character.text = "总进度 %d / %d  ·  %s" % [
		_total, maximum,
		"下一项：%s" % CHARACTER_MILESTONES[next] if remaining > 0 else "已全部解锁",
	]
	for index in _milestones.size():
		var threshold := (index + 1) * Tech.CHARACTER_INTERVAL
		var acquired := _total >= threshold
		_milestones[index].text = "%s %d" % ["◆" if acquired else "◇", threshold]
		_milestones[index].add_theme_color_override("font_color", UI.CYAN if acquired else UI.SECONDARY)
	_update_detail()


func _update_detail() -> void:
	if _character >= 0:
		var target := (_character + 1) * Tech.CHARACTER_INTERVAL
		_status.text = "机体里程碑"
		_detail_title.text = CHARACTER_MILESTONES[_character]
		_effect.text = "%d / %d" % [mini(_total, target), target]
		_requirement.text = "全分支累计研究达到 %d 个节点。" % target
		_milestone_title.text = "已解锁" if _total >= target else "还需 %d 个节点" % (target - _total)
		_milestone_effect.text = ""
		_buy.text = "查看武器研究"
		_buy.disabled = false
		return

	var count := _count()
	var node := Tech.node_definition(branch_id, _selected)
	var cost: int = node["cost"]
	var stat := Tech.STAT_KEYS.find(node["stat"])
	_detail_title.text = STAT_NAMES[stat]
	var suffix := "%" if String(node["stat"]).ends_with("_percent") else ""
	_effect.text = "+%s%s" % [_format_number(float(node["amount"])), suffix]
	var state := "已研究" if _selected <= count else ("可研究" if _selected == count + 1 and _points >= cost else "待解锁")
	if _selected <= count:
		_requirement.text = "加成已计入机体。"
	elif _selected > count + 1:
		_requirement.text = "需先完成节点 %02d，消耗 %d 科技点。" % [_selected - 1, cost]
	elif _points < cost:
		_requirement.text = "还差 %d 科技点。" % (cost - _points)
	else:
		_requirement.text = "消耗 %d 科技点，研究后立即存档。" % cost
	var tier := Tech.WEAPON_MILESTONES.find_custom(func(n): return _selected <= n)
	_status.text = "第 %d 阶 / 节点 %02d    %s" % [tier + 1, _selected, state]
	var milestone: int = Tech.WEAPON_MILESTONES[tier]
	var title: String = WEAPON_MILESTONES[Tech.BRANCHES.find(branch_id)][tier]
	_milestone_title.text = "%02d 里程碑 · %s" % [milestone, title]
	var upgrades: Array[String] = []
	var bonuses: Array = _weapon_defs[branch_id].milestone_bonuses
	if tier < bonuses.size():
		var bonus: Dictionary = bonuses[tier]
		for key in bonus:
			var pattern: String = BONUS_LABELS.get(key, "")
			if not pattern.is_empty():
				var amount := float(bonus[key]) * (100.0 if pattern.ends_with("%%") else 1.0)
				upgrades.append(pattern % _format_number(amount))
	_milestone_effect.text = "，".join(upgrades)
	_buy.disabled = _selected != count + 1 or _points < cost
	_buy.text = "研究 · %d 点" % cost if not _buy.disabled else state


func _format_number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")


func _purchase() -> void:
	if _character >= 0:
		_jump_to_next()
		return
	_read_meta()
	if _selected != _count() + 1:
		_update()
		return
	var result := SaveManager.buy_tech_node(branch_id)
	if int(result.get("error", ERR_UNAVAILABLE)) != OK:
		_result.text = "科技点不足。" if int(result["error"]) == ERR_UNAVAILABLE else "写入失败，未扣除科技点。"
		_update()
		return
	_read_meta()
	var notices: Array[String] = ["已研究节点 %02d。" % _selected]
	if not String(result["weapon_milestone"]).is_empty():
		notices.append("已解锁武器里程碑。")
	var character_id: String = result["character_milestone"]
	if not character_id.is_empty():
		notices.append("已解锁%s。" % CHARACTER_MILESTONES[Tech.CHARACTER_MECHANISMS.find(character_id)])
	_result.text = "\n".join(notices)
	_update()
	_graph.play_unlock(_selected)
	_graph.focus_node(_selected)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()
