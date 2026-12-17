extends Control

signal node_selected(id: String)

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Map := preload("res://scripts/systems/star_map.gd")
const EMPTY := preload("res://ui/theme/empty_button.tres")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const LABELS := {
	Map.START: "跃迁锚点", Map.BATTLE: "战斗", Map.ELITE: "精英", Map.BOSS: "章末首领",
	Map.PUZZLE: "相位解谜", Map.RESOURCE: "补给", Map.NPC_OFFER: "任务联络", Map.NPC_TURN_IN: "样本交付",
}
const DETAILS := {
	Map.START: "本章远征的起始点。",
	Map.BATTLE: "清除敌方守军，开启相连航路。",
	Map.ELITE: "遭遇精英守军。完成后可继续推进至章末首领。",
	Map.BOSS: "清完本章战斗后可进入，击败首领获得本章科技点。",
	Map.PUZZLE: "完成限时相位校准，可选择跳过。",
	Map.RESOURCE: "访问补给点。",
	Map.NPC_OFFER: "联络曲率工程师，查看曲率样本任务。",
	Map.NPC_TURN_IN: "向曲率工程师交付已收集的样本。",
}

var _nodes: Dictionary
var _cleared: Array
var _samples: Dictionary
var _buttons: Dictionary = {}
var _points: Dictionary = {}
var _selected := ""


func load_chart(map: Dictionary, cleared: Array, samples: Dictionary) -> void:
	_nodes = map.get("nodes", {})
	_cleared = cleared
	_samples = samples
	custom_minimum_size = Vector2(565, 350)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resized.connect(_reposition)
	for id: String in _nodes:
		var button := Button.new()
		button.name = "Nav_" + id
		button.text = label_for(id, _nodes[id]["kind"])
		button.tooltip_text = button.text
		button.clip_text = true
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(state, EMPTY)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_outline_color"]:
			button.add_theme_color_override(state, Color.TRANSPARENT)
		button.pressed.connect(func(): node_selected.emit(id))
		button.focus_entered.connect(queue_redraw)
		button.focus_exited.connect(queue_redraw)
		button.mouse_entered.connect(queue_redraw)
		button.mouse_exited.connect(queue_redraw)
		add_child(button)
		_buttons[id] = button
	_reposition()


func select(id: String, focus: bool = false) -> void:
	_selected = id
	if focus and _buttons.has(id):
		_buttons[id].grab_focus()
	queue_redraw()


static func label_for(id: String, kind: String) -> String:
	var label: String = LABELS.get(kind, "航路节点")
	var tail := id.get_slice("_", id.get_slice_count("_") - 1)
	return "%s %02d" % [label, int(tail)] if kind in [Map.BATTLE, Map.ELITE] and tail.is_valid_int() else label


func _reposition() -> void:
	var dimensions := size.max(Vector2(565, 350))
	var left := 50.0
	var span := dimensions.x - left * 2.0
	var elites := 0
	for id: String in _nodes:
		if _nodes[id]["kind"] == Map.ELITE:
			elites += 1
	for id: String in _nodes:
		var kind: String = _nodes[id]["kind"]
		var ordinal := int(id.get_slice("_", id.get_slice_count("_") - 1)) - 1
		var normalized := Vector2(0.5, 0.5)
		match kind:
			Map.START:
				normalized = Vector2(0.0, 0.5)
			Map.BATTLE:
				normalized = Vector2(0.29, 0.16 + ordinal * 0.216)
			Map.ELITE:
				normalized = Vector2(0.64, 0.51 if elites <= 1 else 0.40 + ordinal * 0.23)
			Map.BOSS:
				normalized = Vector2(1.0, 0.5)
			Map.RESOURCE:
				normalized = Vector2(0.56, 0.14)
			Map.PUZZLE:
				normalized = Vector2(0.55, 0.84)
			Map.NPC_OFFER:
				normalized = Vector2(0.015, 0.19 if ordinal == 0 else 0.82)
			Map.NPC_TURN_IN:
				normalized = Vector2(0.84, 0.80 if ordinal == 0 else 0.20)
		var center := Vector2(left + normalized.x * span, normalized.y * dimensions.y)
		_points[id] = center
		var button: Button = _buttons[id]
		button.position = center - Vector2(34, 30)
		button.size = Vector2(68, 64)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#081523"))
	var thin := Color(UI.CYAN, 0.073)
	for x in range(12, ceili(size.x), 28):
		draw_line(Vector2(x, 0), Vector2(x, size.y), thin)
	for y in range(12, ceili(size.y), 28):
		draw_line(Vector2(0, y), Vector2(size.x, y), thin)
	for ring in [58.0, 114.0, 173.0]:
		draw_arc(size * Vector2(0.56, 0.51), ring, 0.0, TAU, 64, Color(UI.CYAN, 0.12), 1.0, true)
	for id: String in _points:
		var current: Vector2 = _points[id]
		for neighbor: String in _nodes[id].get("links", []):
			if id >= neighbor or not _points.has(neighbor):
				continue
			var end: Vector2 = _points[neighbor]
			var completed := (id in _cleared or id == Map.START) and (neighbor in _cleared or neighbor == Map.START)
			var current_route := id == _selected or neighbor == _selected
			var ink := Color(UI.CYAN, 0.64 if completed else (0.47 if current_route else 0.24))
			if completed:
				draw_line(current, end, Color(UI.CYAN, 0.11), 7.0, true)
			draw_line(current, end, ink, 2.0 if completed or current_route else 1.0, true)
	for id: String in _points:
		_draw_node(id)
	draw_rect(Rect2(Vector2.ZERO, size), Color(UI.CYAN, 0.29), false)


func _draw_node(id: String) -> void:
	var point: Vector2 = _points[id]
	var node: Dictionary = _nodes[id]
	var kind: String = node["kind"]
	var chosen := id == _selected
	var completed := id in _cleared or kind == Map.START
	var available := GameManager.can_enter_node(id)
	var button: Button = _buttons[id]
	var color := UI.CYAN if completed or available else UI.MUTED
	if chosen:
		color = UI.AMBER
	elif button.has_focus() or button.is_hovered():
		color = UI.TEXT
	var radius := 25.0 if kind == Map.BOSS else 19.0
	if kind in [Map.BOSS, Map.ELITE]:
		draw_arc(point, radius + 5.0, 0.0, TAU, 28, Color(color, 0.4), 1.0, true)
	var corners := 4 if kind == Map.PUZZLE else (6 if kind in [Map.ELITE, Map.BOSS] else 8)
	var face := PackedVector2Array()
	for i in corners:
		face.append(point + Vector2.from_angle(float(i) / corners * TAU) * radius)
	draw_colored_polygon(face, Color("#164657") if completed else Color("#102337"))
	face.append(face[0])
	draw_polyline(face, color, 2.0 if chosen or completed else 1.0, true)
	if chosen:
		draw_line(point + Vector2(-radius - 6.0, -11), point + Vector2(-radius - 6.0, 11), color, 2.0, true)
	if _samples.has(id):
		_draw_text("★", point + Vector2(21, -18), 14, UI.GOLD, BOLD)
	var glyphs := {
		Map.START: "•", Map.BATTLE: "+", Map.ELITE: "Ⅱ", Map.BOSS: "×",
		Map.PUZZLE: "◇", Map.RESOURCE: "+", Map.NPC_OFFER: "↗", Map.NPC_TURN_IN: "↙",
	}
	_draw_text("✓" if completed and id != Map.START else String(glyphs.get(kind, "·")), point + Vector2(0, 6), 18, color, BOLD)
	_draw_text(label_for(id, kind), point + Vector2(0, radius + 17), UI.font_size(13), UI.TEXT if available or completed else UI.SECONDARY, get_theme_default_font())


func _draw_text(value: String, position: Vector2, points: int, color: Color, font: Font) -> void:
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string(font, position - Vector2(width * 0.5, 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)
