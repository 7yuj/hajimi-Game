extends Control
## Android 多点触控层：严格按 Finger Index 锁定左移动摇杆、右瞄准射击摇杆与第三指冲刺/装填/交互/技能按钮。

signal active_skill_requested
signal ultimate_skill_requested

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const UI := preload("res://scripts/ui/ui_tokens.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

const STICK_RADIUS := 68.0
const KNOB_RADIUS := 28.0
const BTN_RADIUS := 36.0
const SKILL_BTN_RADIUS := 38.0
const ULT_BTN_RADIUS := 42.0

var move_finger_id: int = -1
var aim_finger_id: int = -1
var move_origin: Vector2 = Vector2(150.0, 560.0)
var aim_origin: Vector2 = Vector2(1070.0, 560.0)
var move_knob: Vector2 = Vector2.ZERO
var aim_knob: Vector2 = Vector2.ZERO
var skill_buttons_enabled: bool = false
var _skill_state: Dictionary = {}
var _skill_bus: RefCounted = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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


func bind_skill_bus(bus: RefCounted) -> void:
	if _skill_bus != null:
		if _skill_bus.hud_state_updated.is_connected(apply_skill_hud_state):
			_skill_bus.hud_state_updated.disconnect(apply_skill_hud_state)
		if _skill_bus.presentation_reset.is_connected(clear_skill_state):
			_skill_bus.presentation_reset.disconnect(clear_skill_state)
	_skill_bus = bus
	if _skill_bus != null:
		_skill_bus.hud_state_updated.connect(apply_skill_hud_state)
		_skill_bus.presentation_reset.connect(clear_skill_state)


func apply_skill_hud_state(state: Dictionary) -> void:
	_skill_state = state.duplicate(true)
	skill_buttons_enabled = bool(_skill_state.get("enabled", false))
	queue_redraw()


func clear_skill_state() -> void:
	_skill_state.clear()
	skill_buttons_enabled = false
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
	var active_skill_pos := _active_skill_center(vp_size)
	var ult_skill_pos := _ultimate_skill_center(vp_size)

	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			if skill_buttons_enabled:
				if touch.position.distance_to(ult_skill_pos) <= ULT_BTN_RADIUS * 1.15:
					InputRouter.press_touch_action(&"ultimate")
					ultimate_skill_requested.emit()
					if _skill_bus != null and _skill_bus.has_method("request_ultimate_skill"):
						_skill_bus.request_ultimate_skill()
					return
				if touch.position.distance_to(active_skill_pos) <= SKILL_BTN_RADIUS * 1.15:
					InputRouter.press_touch_action(&"skill")
					active_skill_requested.emit()
					if _skill_bus != null and _skill_bus.has_method("request_active_skill"):
						_skill_bus.request_active_skill()
					return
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
	var inset := _safe_bottom_right_inset(vp)
	return Vector2(vp.x - 110.0 - inset.x, vp.y - 230.0 - inset.y)


func _reload_center(vp: Vector2) -> Vector2:
	var inset := _safe_bottom_right_inset(vp)
	return Vector2(vp.x - 260.0 - inset.x, vp.y - 175.0 - inset.y)


func _interact_center(vp: Vector2) -> Vector2:
	var inset := _safe_bottom_right_inset(vp)
	return Vector2(vp.x - 210.0 - inset.x, vp.y - 255.0 - inset.y)


func _safe_bottom_right_inset(vp: Vector2) -> Vector2:
	var safe := InputRouter.get_safe_viewport_rect(vp)
	return Vector2(maxf(0.0, vp.x - safe.end.x), maxf(0.0, vp.y - safe.end.y))


func _active_skill_center(vp: Vector2) -> Vector2:
	var inset := _safe_bottom_right_inset(vp)
	return Vector2(vp.x - 275.0 - inset.x, vp.y - 82.0 - inset.y)


func _ultimate_skill_center(vp: Vector2) -> Vector2:
	var inset := _safe_bottom_right_inset(vp)
	return Vector2(vp.x - 348.0 - inset.x, vp.y - 244.0 - inset.y)


func get_skill_button_centers(vp: Vector2) -> Dictionary:
	return {
		"active": _active_skill_center(vp),
		"ultimate": _ultimate_skill_center(vp),
	}


func _draw() -> void:
	if not visible:
		return
	var vp := get_viewport_rect().size
	var safe := InputRouter.get_safe_viewport_rect(vp)
	var inset := _safe_bottom_right_inset(vp)
	var m_idle := Vector2(maxf(140.0, safe.position.x + STICK_RADIUS + 20.0), safe.end.y - 120.0)
	var m_base := move_origin if move_finger_id != -1 else m_idle
	var a_base := aim_origin if aim_finger_id != -1 else Vector2(vp.x - 140.0 - inset.x, vp.y - 110.0 - inset.y)

	draw_arc(m_base, STICK_RADIUS, 0.0, TAU, 36, Color(0.35, 0.85, 1.0, 0.45), 3.0)
	draw_circle(m_base + move_knob, KNOB_RADIUS, Color(0.35, 0.85, 1.0, 0.65))

	draw_arc(a_base, STICK_RADIUS, 0.0, TAU, 36, Color(1.0, 0.55, 0.30, 0.45), 3.0)
	draw_circle(a_base + aim_knob, KNOB_RADIUS, Color(1.0, 0.55, 0.30, 0.65))

	_draw_action_btn(_dash_center(vp), "冲刺", Color(0.25, 0.95, 0.65, 0.55))
	_draw_action_btn(_reload_center(vp), "泄热" if _skill_state.get("heat_visible", false) else "装填", Color(0.95, 0.85, 0.30, 0.55))
	_draw_action_btn(_interact_center(vp), "交互", Color(0.55, 0.78, 1.0, 0.55))
	if skill_buttons_enabled:
		_draw_skill_buttons(vp)


func _draw_skill_buttons(vp: Vector2) -> void:
	var font: Font = BOLD if BOLD != null else ThemeDB.fallback_font
	var wid := String(_skill_state.get("weapon_id", "pulse_assault"))
	var c1 := Catalog.primary_color(wid)
	var leaped: Array = _skill_state.get("leaped_slots", [])

	# 主动技按钮
	var a_center := _active_skill_center(vp)
	var a_cd := float(_skill_state.get("active_cooldown", 0.0))
	var a_max_cd := maxf(float(_skill_state.get("active_max_cooldown", Catalog.active_cooldown(wid))), 0.05)
	var a_ready := bool(_skill_state.get("active_ready", a_cd <= 0.001))
	var a_charges := int(_skill_state.get("active_charges", 1))
	var a_max_charges := int(_skill_state.get("active_max_charges", 1))
	draw_circle(a_center, SKILL_BTN_RADIUS, Color(c1, 0.42 if a_ready else 0.16))
	draw_arc(a_center, SKILL_BTN_RADIUS, 0.0, TAU, 32, UI.GOLD if ("active" in leaped and a_ready) else (c1 if a_ready else Color(UI.MUTED, 0.65)), 2.5)
	if not a_ready and a_cd > 0.0:
		var prog := clampf(1.0 - a_cd / a_max_cd, 0.0, 1.0)
		draw_arc(a_center, SKILL_BTN_RADIUS - 4.0, -PI * 0.5, -PI * 0.5 + TAU * prog, 28, c1, 3.0)
	var a_label := "主动" if a_ready else ("%.1f" % a_cd)
	draw_string(font, a_center + Vector2(-24.0, 5.0), a_label, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 14, UI.TEXT if a_ready else UI.AMBER)
	if a_max_charges > 1:
		draw_string(font, a_center + Vector2(-18.0, -14.0), "%d/%d" % [a_charges, a_max_charges], HORIZONTAL_ALIGNMENT_CENTER, 36.0, 11, UI.GOLD)

	# 终极技按钮
	var u_center := _ultimate_skill_center(vp)
	var u_energy := float(_skill_state.get("ult_energy", 0.0))
	var u_cost := maxf(float(_skill_state.get("ult_cost", Catalog.ultimate_cost())), 1.0)
	var u_ratio := clampf(u_energy / u_cost, 0.0, 1.0)
	var u_ready := bool(_skill_state.get("ult_ready", u_energy >= u_cost))
	var u_active := bool(_skill_state.get("ult_active", false))
	draw_circle(u_center, ULT_BTN_RADIUS, Color(UI.GOLD if u_ready else c1, 0.46 if (u_ready or u_active) else 0.24))
	draw_arc(u_center, ULT_BTN_RADIUS, 0.0, TAU, 32, Color(UI.GOLD if (u_ready or u_active) else c1, 0.85 if (u_ready or u_active) else 0.58), 3.0)
	if u_ratio > 0.001:
		draw_arc(u_center, ULT_BTN_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * u_ratio, 32, UI.GOLD if (u_ready or u_active) else c1, 4.2)
	var u_top_col := UI.GOLD if u_ready else UI.TEXT
	var u_sub := "释放" if u_active else ("就绪" if u_ready else ("%d%%" % int(roundf(u_ratio * 100.0))))
	var u_sub_col := UI.GOLD.lerp(Color.WHITE, 0.25) if (u_ready or u_active) else c1.lerp(Color.WHITE, 0.55)
	draw_string(font, u_center + Vector2(-26.0, -2.0), "终极", HORIZONTAL_ALIGNMENT_CENTER, 52.0, 13, u_top_col)
	draw_string(font, u_center + Vector2(-26.0, 14.0), u_sub, HORIZONTAL_ALIGNMENT_CENTER, 52.0, 11, u_sub_col)


func _draw_action_btn(center: Vector2, text_label: String, col: Color) -> void:
	draw_circle(center, BTN_RADIUS, col)
	draw_arc(center, BTN_RADIUS, 0.0, TAU, 28, Color.WHITE, 2.0)
	var font := ThemeDB.fallback_font
	if font != null:
		draw_string(font, center + Vector2(-18.0, 6.0), text_label, HORIZONTAL_ALIGNMENT_CENTER, 36.0, 14, Color.WHITE)
