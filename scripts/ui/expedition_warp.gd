extends Control

signal finished

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Graphics := preload("res://scripts/systems/graphics_settings.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const SPACE := preload("res://assets/ui/title/deep_space.jpg")

var chapter_title := ""
var destination := ""
var duration := 2.4
var notice := false
var _progress := 0.0
var _tween: Tween
var _closed := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	_tween.tween_method(_step, 0.0, 1.0, duration)
	_tween.finished.connect(skip)


func _step(value: float) -> void:
	_progress = value
	queue_redraw()


func _input(event: InputEvent) -> void:
	if _closed or not is_visible_in_tree():
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if event.is_pressed() and not event.is_echo():
			skip()


func skip() -> void:
	if _closed:
		return
	_closed = true
	_tween.kill()
	set_process_input(false)
	hide()
	queue_free()
	finished.emit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UI.ABYSS)
	var fit := maxf(size.x / SPACE.get_width(), size.y / SPACE.get_height())
	var backdrop := SPACE.get_size() * fit * lerpf(1.0, 1.12, _progress)
	draw_texture_rect(SPACE, Rect2((size - backdrop) * 0.5, backdrop), false, Color(0.65, 0.74, 0.83, 1))
	var origin := size * Vector2(0.5, 0.44)
	var spread := smoothstep(0.20, 0.78, _progress)
	if notice:
		draw_line(Vector2(0.0, _progress * size.y), Vector2(size.x, _progress * size.y), Color(UI.CYAN, 0.75), 2.0, true)
	else:
		var suns := [Color("#a23723"), Color("#e68d3b"), Color("#d2f0ff")]
		for i in 3:
			var phase := _progress * (0.80 + i * 0.12)
			var point := size * Vector2(0.19 + i * 0.32 + 0.14 * phase, 0.28 - 0.19 * phase + i * 0.031)
			var radius := [30.0, 20.0, 11.0][i] as float
			var color: Color = suns[i]
			if not Graphics.low_quality:
				draw_circle(point, radius + 18.0, Color(color, 0.09), true, -1.0, true)
				draw_circle(point, radius + 9.0, Color(color, 0.14), true, -1.0, true)
			draw_circle(point, radius, color, true, -1.0, true)
		var points := PackedVector2Array()
		for i in 12:
			var turn := float(i) * 2.39996
			var reach := 72.0 + (i % 6) * 33.0
			points.append(origin + Vector2(cos(turn) * reach * 1.85, sin(turn) * reach * 0.45) * spread)
		for i in range(points.size()):
			var ink := Color(UI.CYAN, smoothstep(0.32 + i * 0.019, 0.49 + i * 0.023, _progress))
			draw_line(points[i], points[(i + 3) % points.size()], Color(ink, ink.a * 0.47), 1.0, true)
			draw_circle(points[i], 2.5, ink, true, -1.0, true)
	var fade := smoothstep(0.12 if notice else 0.43, 0.60, _progress)
	_center(chapter_title, size.y * 0.64, 37, Color(UI.TEXT, fade), BOLD)
	_center(destination, size.y * 0.70, 19, Color(UI.CYAN, fade), get_theme_default_font())
	_center("点击或按键跳过", size.y * 0.92, 15, UI.SECONDARY, get_theme_default_font())


func _center(text: String, y: float, points: int, color: Color, font: Font) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string(font, Vector2((size.x - width) * 0.5, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)
