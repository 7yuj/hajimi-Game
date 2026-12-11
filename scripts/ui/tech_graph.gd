extends Control

signal node_selected(number: int)

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Tech := preload("res://scripts/systems/tech_tree.gd")
const EMPTY := preload("res://ui/theme/empty_button.tres")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const SHORT_STATS := ["生命", "伤害", "机动", "暴击", "护盾"]
const ROWS := ["I", "II", "III", "IV"]
const PER_TIER := 5

var _buttons: Array[Button] = []
var _defs: Array[Dictionary] = []
var _centers: Array[Vector2] = []
var _purchased := 0
var _selected := 1
var _affordable := false
var _aperture := 26.0
var _recently_unlocked := 0
var _unlock_tween: Tween
var _pulse := 1.0:
	set(value):
		_pulse = value
		queue_redraw()


func _ready() -> void:
	custom_minimum_size = Vector2(480, 300)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_centers.resize(Tech.NODES_PER_BRANCH)
	for index in range(Tech.NODES_PER_BRANCH):
		var button := Button.new()
		button.name = "ResearchNode%02d" % (index + 1)
		button.clip_text = true
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(state, EMPTY)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_outline_color"]:
			button.add_theme_color_override(state, Color.TRANSPARENT)
		button.pressed.connect(func(): node_selected.emit(index + 1))
		button.focus_entered.connect(queue_redraw)
		button.focus_exited.connect(queue_redraw)
		button.mouse_entered.connect(queue_redraw)
		button.mouse_exited.connect(queue_redraw)
		add_child(button)
		_buttons.append(button)
	resized.connect(_place)
	_place()


func display(branch: String, purchased: int, selected: int, balance: int) -> void:
	_purchased = purchased
	_selected = selected
	_defs.clear()
	for index in range(Tech.NODES_PER_BRANCH):
		var definition := Tech.node_definition(branch, index + 1)
		_defs.append(definition)
		var stat_index := Tech.STAT_KEYS.find(definition["stat"])
		_buttons[index].text = "%02d %s" % [index + 1, SHORT_STATS[stat_index]]
		_buttons[index].tooltip_text = "%02d · %s" % [index + 1, SHORT_STATS[stat_index]]
	_affordable = _purchased < _defs.size() and balance >= int(_defs[_purchased]["cost"])
	queue_redraw()


func focus_node(number: int) -> void:
	_buttons[number - 1].grab_focus()


func play_unlock(number: int) -> void:
	if _unlock_tween != null:
		_unlock_tween.kill()
	_recently_unlocked = number
	_pulse = 0.0
	_unlock_tween = create_tween()
	_unlock_tween.tween_property(self, "_pulse", 1.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _place() -> void:
	if _buttons.is_empty():
		return
	var first := 102.0
	var last := size.x - 64.0
	var height := size.y / ROWS.size()
	_aperture = clampf(height * 0.32, 21.0, 30.0)
	var hit_height := minf(height - 3.0, 72.0)
	var hit_width := UI.TOUCH_TARGET if OS.has_feature("mobile") else 64.0
	for index in range(_buttons.size()):
		var row := floori(float(index) / PER_TIER)
		var column := index % PER_TIER if row % 2 == 0 else PER_TIER - 1 - (index % PER_TIER)
		var x := lerpf(first, last, column / float(PER_TIER - 1))
		var center := Vector2(x, height * (row + 0.44))
		_centers[index] = center
		_buttons[index].size = Vector2(hit_width, hit_height)
		_buttons[index].position = center - Vector2(hit_width * 0.5, hit_height * 0.44)
	queue_redraw()


func _draw() -> void:
	if _defs.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#091422"))
	var grid_color := Color(UI.CYAN, 0.065)
	for x in range(0, ceili(size.x), 22):
		draw_line(Vector2(x, 0), Vector2(x, size.y), grid_color, 1.0)
	for y in range(0, ceili(size.y), 22):
		draw_line(Vector2(0, y), Vector2(size.x, y), grid_color, 1.0)
	var block := size.y / ROWS.size()
	for row in range(ROWS.size()):
		var y := row * block + block * 0.44
		draw_string(BOLD, Vector2(19, y - 1), ROWS[row], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UI.SECONDARY)
		draw_string(get_theme_default_font(), Vector2(19, y + 17), "%d 点" % int(_defs[row * PER_TIER]["cost"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.SECONDARY)
		if row > 0:
			draw_line(Vector2(0, row * block), Vector2(size.x, row * block), Color(UI.CYAN, 0.15))
	for index in range(_centers.size() - 1):
		var a := _centers[index]
		var b := _centers[index + 1]
		var active := index + 2 <= _purchased
		var leading := index + 1 == _purchased
		var tint := UI.CYAN if active else Color(UI.CYAN, 0.36 if leading else 0.19)
		if active:
			draw_line(a, b, Color(UI.CYAN, 0.17), 7.0, true)
		draw_line(a, b, tint, 2.0 if active else 1.0, true)
		if index % PER_TIER != PER_TIER - 1:
			var middle := (a + b) * 0.5
			var direction := (b - a).normalized()
			var end := middle + direction * 3.0
			draw_polyline(PackedVector2Array([middle - direction * 2.0 - Vector2(0, 4), end, middle - direction * 2.0 + Vector2(0, 4)]), tint, 1.0, true)
	for index in range(_centers.size()):
		_draw_node(index)


func _draw_node(index: int) -> void:
	var number := index + 1
	var center := _centers[index]
	var milestone := number in Tech.WEAPON_MILESTONES
	var acquired := number <= _purchased
	var next := number == _purchased + 1
	var selected := number == _selected
	var focus := _buttons[index].has_focus()
	var hovered := _buttons[index].is_hovered()
	var ink := UI.CYAN if acquired or (next and _affordable) else UI.MUTED
	if selected:
		ink = UI.AMBER
	elif focus or hovered:
		ink = UI.TEXT
	var fill := Color("#124252") if acquired else Color("#101c2b")
	if selected:
		fill = Color("#302526")
	var radius := _aperture
	if _recently_unlocked == number and _pulse < 1.0:
		draw_arc(center, radius + 8.0 + 13.0 * _pulse, 0.0, TAU, 44, Color(UI.CYAN, 0.85 * (1.0 - _pulse)), 2.0, true)
	var face := PackedVector2Array()
	if milestone:
		for side in range(6):
			face.append(center + Vector2.from_angle(TAU * side / 6.0) * (radius + 4.0))
	else:
		var r := radius * 0.86
		var edge := r * 0.52
		face = PackedVector2Array([center + Vector2(-edge,-r), center + Vector2(edge,-r), center + Vector2(r,-edge), center + Vector2(r,edge), center + Vector2(edge,r), center + Vector2(-edge,r), center + Vector2(-r,edge), center + Vector2(-r,-edge)])
	draw_colored_polygon(face, fill)
	face.append(face[0])
	draw_polyline(face, ink, 2.0 if selected or acquired else 1.0, true)
	if milestone:
		draw_arc(center, radius + 9.0, PI * 0.12, PI * 0.88, 16, Color(ink, 0.48), 1.0, true)
		draw_arc(center, radius + 9.0, PI * 1.12, PI * 1.88, 16, Color(ink, 0.48), 1.0, true)
	if focus:
		draw_line(center + Vector2(-11, -radius - 7), center + Vector2(11, -radius - 7), UI.TEXT, 2.0, true)
	var stat := Tech.STAT_KEYS.find(_defs[index]["stat"])
	var text_color := UI.TEXT if acquired or selected or next else UI.SECONDARY
	_draw_symbol(center, stat, text_color)
	var caption := "%02d %s" % [number, SHORT_STATS[stat]]
	var font := get_theme_default_font()
	var font_size := UI.font_size(12)
	var text_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, center + Vector2(-text_width * 0.5, radius + 16), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)


func _draw_symbol(center: Vector2, stat: int, ink: Color) -> void:
	match stat:
		Tech.Stat.HEALTH:
			draw_line(center + Vector2(-7, 0), center + Vector2(7, 0), ink, 2.0, true)
			draw_line(center + Vector2(0, -7), center + Vector2(0, 7), ink, 2.0, true)
		Tech.Stat.DAMAGE:
			draw_polyline(PackedVector2Array([center + Vector2(1,-9), center + Vector2(-6,2), center + Vector2(5,2), center + Vector2(-1,9)]), ink, 2.0, true)
		Tech.Stat.MOVE:
			for dx in [-5, 1]:
				draw_polyline(PackedVector2Array([center + Vector2(dx,-6), center + Vector2(dx + 5,0), center + Vector2(dx,6)]), ink, 1.7, true)
		Tech.Stat.CRIT:
			draw_arc(center, 7.0, 0.0, TAU, 20, ink, 1.5, true)
			draw_circle(center, 2.0, ink)
		Tech.Stat.SHIELD:
			draw_polyline(PackedVector2Array([center + Vector2(0,-8), center + Vector2(7,-5), center + Vector2(6,3), center + Vector2(0,8), center + Vector2(-6,3), center + Vector2(-7,-5), center + Vector2(0,-8)]), ink, 1.7, true)
