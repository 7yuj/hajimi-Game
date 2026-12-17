extends Node
## 双端输入路由：统一 PC 键鼠与 Android 多点触控（按 Finger Index 锁定），并提供 0.15s 物理帧动作缓冲。

signal inputs_reset
signal touch_mode_changed(enabled: bool)

const BUFFER_WINDOW := 0.15

var is_touch_mode: bool = false
var touch_preview_enabled: bool = false
var touch_move_vector: Vector2 = Vector2.ZERO
var touch_aim_vector: Vector2 = Vector2.ZERO
var touch_shooting: bool = false

var _clock: float = 0.0
var _buffered_at: Dictionary = {}


func _ready() -> void:
	is_touch_mode = DisplayServer.is_touchscreen_available()


func _physics_process(delta: float) -> void:
	_clock += delta
	for action in [&"dash", &"interact", &"reload", &"skill", &"ultimate"]:
		if InputMap.has_action(action) and Input.is_action_just_pressed(action):
			_buffered_at[action] = _clock


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and not is_touch_mode:
		is_touch_mode = true
		touch_mode_changed.emit(is_touch_ui_visible())


func _notification(what: int) -> void:
	# 切后台或失焦时强制释放触控状态，防止卡键
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_touch_inputs()


func is_touch_ui_visible() -> bool:
	return is_touch_mode or touch_preview_enabled


func set_touch_preview(enabled: bool) -> void:
	if touch_preview_enabled == enabled:
		return
	touch_preview_enabled = enabled
	if not enabled:
		reset_touch_inputs()
	touch_mode_changed.emit(is_touch_ui_visible())


func reset_touch_inputs() -> void:
	touch_move_vector = Vector2.ZERO
	touch_aim_vector = Vector2.ZERO
	touch_shooting = false
	clear_buffers()
	inputs_reset.emit()


func press_touch_action(action: StringName) -> void:
	_buffered_at[action] = _clock


func buffer_action(action: StringName) -> void:
	_buffered_at[action] = _clock


func consume_buffered(action: StringName) -> bool:
	if not _buffered_at.has(action):
		return false
	var pressed_time: float = float(_buffered_at[action])
	if _clock - pressed_time <= BUFFER_WINDOW:
		_buffered_at.erase(action)
		return true
	_buffered_at.erase(action)
	return false


func clear_buffers() -> void:
	_buffered_at.clear()


func get_move_vector() -> Vector2:
	if is_touch_ui_visible() and touch_move_vector.length() > 0.05:
		var dead := 0.12
		var mag := touch_move_vector.length()
		if mag <= dead:
			return Vector2.ZERO
		var scaled := minf((mag - dead) / (1.0 - dead), 1.0)
		return (touch_move_vector / mag) * scaled
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


func is_shooting() -> bool:
	if is_touch_ui_visible() and touch_shooting:
		return true
	return InputMap.has_action(&"shoot") and Input.is_action_pressed(&"shoot")


func get_aim_direction(camera: Camera3D, origin_3d: Vector3, fallback: Vector3 = Vector3.FORWARD) -> Vector3:
	if is_touch_ui_visible() and touch_aim_vector.length() > 0.12:
		return Vector3(touch_aim_vector.x, 0.0, touch_aim_vector.y).normalized()
	if camera != null and camera.is_inside_tree() and DisplayServer.get_name() != "headless":
		var vp := camera.get_viewport()
		if vp != null:
			var mouse_pos := vp.get_mouse_position()
			var ray_origin := camera.project_ray_origin(mouse_pos)
			var ray_dir := camera.project_ray_normal(mouse_pos)
			var ground := Plane(Vector3.UP, origin_3d.y)
			var hit: Variant = ground.intersects_ray(ray_origin, ray_dir)
			if hit is Vector3:
				var hit_vec: Vector3 = hit
				var flat := Vector3(hit_vec.x - origin_3d.x, 0.0, hit_vec.z - origin_3d.z)
				if flat.length() > 0.05:
					return flat.normalized()
	var fb := Vector3(fallback.x, 0.0, fallback.z)
	return fb.normalized() if fb.length() > 0.01 else Vector3.FORWARD


func get_safe_area_rect() -> Rect2i:
	return DisplayServer.get_display_safe_area()


func get_safe_viewport_rect(vp_size: Vector2) -> Rect2:
	var fallback := Rect2(Vector2.ZERO, vp_size)
	if not OS.has_feature("mobile") or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return fallback
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return fallback
	var win := Rect2(Vector2(DisplayServer.window_get_position()), win_size)
	var safe := Rect2(get_safe_area_rect()).intersection(win)
	if not safe.has_area():
		return fallback
	var to_ui := vp_size / win_size
	return Rect2((safe.position - win.position) * to_ui, safe.size * to_ui)
