extends Control
## Android 多点触控层：严格按 Finger Index 锁定左移动摇杆、右瞄准射击摇杆与第三指冲刺/装填/交互按钮。

const STICK_RADIUS := 68.0
const KNOB_RADIUS := 28.0
const BTN_RADIUS := 36.0

var move_finger_id: int = -1
var aim_finger_id: int = -1
var move_origin: Vector2 = Vector2(150.0, 560.0)
var aim_origin: Vector2 = Vector2(1070.0, 560.0)
var move_knob: Vector2 = Vector2.ZERO
var aim_knob: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	InputRouter.inputs_reset.connect(_on_inputs_reset)
	InputRouter.touch_mode_changed.connect(_on_touch_mode_changed)
	visible = InputRouter.is_touch_ui_visible()


func _on_touch_mode_changed(enabled: bool) -> void:
	visible = enabled
	queue_redraw()


func _on_inputs_reset() -> void:
	move_finger_id = -1
	aim_finger_id = -1
	move_knob = Vector2.ZERO
	aim_knob = Vector2.ZERO
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var vp_size := get_viewport_rect().size
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		process_touch_event(event, vp_size)
	elif InputRouter.touch_preview_enabled and not DisplayServer.is_touchscreen_available():
		process_preview_mouse_event(event, vp_size)


func process_preview_mouse_event(event: InputEvent, vp_size: Vector2) -> void:
	var mouse_captured := move_finger_id == 99 or aim_finger_id == 99
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.position.y <= vp_size.y * 0.25:
			return
		if not event.pressed and not mouse_captured:
			return
		var t := InputEventScreenTouch.new()
		t.index = 99
		t.pressed = event.pressed
		t.position = event.position
		process_touch_event(t, vp_size)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and mouse_captured:
		var d := InputEventScreenDrag.new()
		d.index = 99
		d.position = event.position
		process_touch_event(d, vp_size)


func process_touch_event(event: InputEvent, vp_size: Vector2) -> void:
	var dash_pos := _dash_center(vp_size)
	var reload_pos := _reload_center(vp_size)
	var interact_pos := _interact_center(vp_size)

	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			if touch.position.distance_to(dash_pos) <= BTN_RADIUS * 1.25:
				InputRouter.press_touch_action(&"dash")
				return
			if touch.position.distance_to(reload_pos) <= BTN_RADIUS * 1.2:
				InputRouter.press_touch_action(&"reload")
				return
			if touch.position.distance_to(interact_pos) <= BTN_RADIUS * 1.2:
				InputRouter.press_touch_action(&"interact")
				return
			if move_finger_id == -1 and touch.position.x < vp_size.x * 0.42 and touch.position.y > vp_size.y * 0.30:
				move_finger_id = touch.index
				move_origin = touch.position
				move_knob = Vector2.ZERO
				queue_redraw()
			elif aim_finger_id == -1 and touch.position.x >= vp_size.x * 0.42 and touch.position.y > vp_size.y * 0.25:
				aim_finger_id = touch.index
				aim_origin = touch.position
				aim_knob = Vector2.ZERO
				queue_redraw()
		else:
			if touch.index == move_finger_id:
				move_finger_id = -1
				move_knob = Vector2.ZERO
				InputRouter.touch_move_vector = Vector2.ZERO
				queue_redraw()
			elif touch.index == aim_finger_id:
				aim_finger_id = -1
				aim_knob = Vector2.ZERO
				InputRouter.touch_aim_vector = Vector2.ZERO
				InputRouter.touch_shooting = false
				queue_redraw()

	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if drag.index == move_finger_id:
			var delta := (drag.position - move_origin).limit_length(STICK_RADIUS)
			move_knob = delta
			InputRouter.touch_move_vector = delta / STICK_RADIUS
			queue_redraw()
		elif drag.index == aim_finger_id:
			var delta := (drag.position - aim_origin).limit_length(STICK_RADIUS)
			aim_knob = delta
			var vec := delta / STICK_RADIUS
			InputRouter.touch_aim_vector = vec
			InputRouter.touch_shooting = vec.length() > 0.18
			queue_redraw()


func _dash_center(vp: Vector2) -> Vector2:
	return Vector2(vp.x - 110.0, vp.y - 230.0)


func _reload_center(vp: Vector2) -> Vector2:
	return Vector2(vp.x - 210.0, vp.y - 165.0)


func _interact_center(vp: Vector2) -> Vector2:
	return Vector2(vp.x - 195.0, vp.y - 270.0)


func _draw() -> void:
	if not visible:
		return
	var vp := get_viewport_rect().size
	var m_base := move_origin if move_finger_id != -1 else Vector2(150.0, vp.y - 150.0)
	var a_base := aim_origin if aim_finger_id != -1 else Vector2(vp.x - 180.0, vp.y - 130.0)

	draw_arc(m_base, STICK_RADIUS, 0.0, TAU, 36, Color(0.35, 0.85, 1.0, 0.45), 3.0)
	draw_circle(m_base + move_knob, KNOB_RADIUS, Color(0.35, 0.85, 1.0, 0.65))

	draw_arc(a_base, STICK_RADIUS, 0.0, TAU, 36, Color(1.0, 0.55, 0.30, 0.45), 3.0)
	draw_circle(a_base + aim_knob, KNOB_RADIUS, Color(1.0, 0.55, 0.30, 0.65))

	_draw_action_btn(_dash_center(vp), "冲刺", Color(0.25, 0.95, 0.65, 0.55))
	_draw_action_btn(_reload_center(vp), "装填", Color(0.95, 0.85, 0.30, 0.55))
	_draw_action_btn(_interact_center(vp), "交互", Color(0.55, 0.78, 1.0, 0.55))


func _draw_action_btn(center: Vector2, text_label: String, col: Color) -> void:
	draw_circle(center, BTN_RADIUS, col)
	draw_arc(center, BTN_RADIUS, 0.0, TAU, 28, Color.WHITE, 2.0)
	var font := ThemeDB.fallback_font
	if font != null:
		draw_string(font, center + Vector2(-18.0, 6.0), text_label, HORIZONTAL_ALIGNMENT_CENTER, 36.0, 14, Color.WHITE)
