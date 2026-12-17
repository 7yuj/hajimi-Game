extends Button

const UI := preload("res://scripts/ui/ui_tokens.gd")
const EMPTY := preload("res://ui/theme/empty_button.tres")

var _face: Control
var danger := false
var highlighted := false:
	set(value):
		highlighted = value
		if _face != null:
			_face.queue_redraw()
var accent := UI.AMBER:
	set(value):
		accent = value
		if _face != null:
			_face.queue_redraw()


func _ready() -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, EMPTY)
	_face = Control.new()
	_face.show_behind_parent = true
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_face)
	_face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_face.draw.connect(_draw_face)
	for notification_signal in [mouse_entered, mouse_exited, focus_entered, focus_exited, button_down, button_up]:
		notification_signal.connect(_face.queue_redraw)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW and is_instance_valid(_face):
		_face.queue_redraw()


func _draw_face() -> void:
	var hovered := is_hovered()
	var emphasized := (has_focus() or highlighted or (danger and hovered)) and not disabled
	var ink := UI.MUTED.lerp(UI.CYAN, 0.35)
	var fill := Color(UI.PANEL, 0.86)
	if hovered or button_pressed:
		fill = UI.RAISED.lerp(UI.CYAN, 0.18 if button_pressed else 0.08)
		ink = UI.CYAN
	if emphasized:
		ink = UI.RED if danger else accent
		fill = UI.PANEL.lerp(ink, 0.12)
	if disabled:
		ink = Color(UI.MUTED, 0.40)
		fill = Color(UI.PANEL, 0.45)

	var w := size.x - 1.0
	var h := size.y - 1.0
	var cut := 9.0
	var corners := PackedVector2Array([
		Vector2(0.5, 0.5), Vector2(w - cut, 0.5), Vector2(w, cut + 0.5),
		Vector2(w, h), Vector2(cut + 0.5, h), Vector2(0.5, h - cut)
	])
	_face.draw_colored_polygon(corners, fill)
	corners.append(corners[0])
	_face.draw_polyline(corners, ink, 1.0, true)
	if emphasized:
		_face.draw_line(Vector2(2.5, 4), Vector2(2.5, h - cut - 1), ink, 4.0)
	if has_focus() and not disabled:
		_face.draw_line(Vector2(w - 19, h - 5), Vector2(w - 6, h - 5), ink, 1.0, true)
