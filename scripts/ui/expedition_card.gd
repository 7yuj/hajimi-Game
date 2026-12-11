extends Button

const UI := preload("res://scripts/ui/ui_tokens.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")
const BACK := preload("res://assets/ui/expedition/card_back.jpg")
const FACE := preload("res://assets/ui/expedition/card_face.jpg")

var card_id := ""
var card_title := ""
var category := ""
var effect := ""
var copies := ""
var capped := false
var _active := false
var _front: Control
var _back: TextureRect
var _plate: Control
var _rim: Control
var _rise: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(213, 305)
	clip_text = true
	text = card_title
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, EMPTY)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		add_theme_color_override(state, Color.TRANSPARENT)

	_plate = Control.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_plate)
	_plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_back = _art(BACK, _plate)
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.add_child(_front)
	_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art(FACE, _front)
	_add_label(category, 12, UI.GOLD, 0.082, 0.155)
	_add_label(card_title, 19, UI.TEXT, 0.15, 0.325, true)
	_add_label(effect, 14, UI.TEXT, 0.695, 0.832, false)
	_add_label(copies, 12, UI.SECONDARY, 0.832, 0.898)
	resized.connect(_center_flip)
	_center_flip()
	disabled = true
	_back.show()
	_front.hide()
	_rim = Control.new()
	_rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.add_child(_rim)
	_rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rim.draw.connect(_draw_frame)
	focus_entered.connect(_rim.queue_redraw)
	focus_exited.connect(_rim.queue_redraw)


func _art(texture: Texture2D, parent: Control) -> TextureRect:
	var display := TextureRect.new()
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.texture = texture
	parent.add_child(display)
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return display


func _add_label(value: String, points: int, ink: Color, from: float, to: float, bold := false) -> void:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", UI.font_size(points))
	label.add_theme_color_override("font_color", ink)
	if bold:
		label.add_theme_font_override("font", BOLD)
	_front.add_child(label)
	label.anchor_left = 0.09
	label.anchor_right = 0.91
	label.anchor_top = from
	label.anchor_bottom = to
	label.offset_left = 0
	label.offset_right = 0
	label.offset_top = 0
	label.offset_bottom = 0


func _center_flip() -> void:
	_plate.pivot_offset = size * 0.5


func stage_arrival(progress: float) -> void:
	_plate.position.y = (1.0 - progress) * 66.0
	_plate.modulate.a = progress


func stage_flip(progress: float) -> void:
	_plate.scale.x = maxf(0.025, absf(cos(progress * PI)))
	_front.visible = progress >= 0.5
	_back.visible = not _front.visible


func finish_reveal() -> void:
	stage_arrival(1.0)
	stage_flip(1.0)
	_plate.modulate = Color(1.0, 1.0, 1.0, 0.48 if capped else 1.0)
	focus_mode = Control.FOCUS_NONE if capped else Control.FOCUS_ALL
	disabled = capped


func set_selected(value: bool) -> void:
	_active = value
	if _rise != null:
		_rise.kill()
	_rise = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_rise.tween_property(_plate, "position:y", -8.0 if value else 0.0, 0.16)
	_rim.queue_redraw()


func _draw_frame() -> void:
	if not _active and not has_focus():
		return
	var a := Vector2(7, 14)
	var b := size - a
	var cut := 10.0
	var line := Color(UI.AMBER, 0.92) if _active else Color(UI.GOLD, 0.56)
	var edge := PackedVector2Array([
		Vector2(a.x, a.y + cut), Vector2(a.x + cut, a.y), Vector2(b.x - cut, a.y),
		Vector2(b.x, a.y + cut), Vector2(b.x, b.y - cut), Vector2(b.x - cut, b.y),
		Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), Vector2(a.x, a.y + cut),
	])
	_rim.draw_polyline(edge, line, 2.0 if _active else 1.0, true)
