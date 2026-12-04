extends Node
## 双端输入路由：统一 PC 键鼠与 Android 多点触控（按 Finger Index 锁定）。

var is_touch_mode: bool = false
var touch_move_vector: Vector2 = Vector2.ZERO
var touch_aim_vector: Vector2 = Vector2.ZERO
var touch_shooting: bool = false


func _ready() -> void:
	is_touch_mode = DisplayServer.is_touchscreen_available()


func _notification(what: int) -> void:
	# 切后台或失焦时强制释放触控状态，防止卡键
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_touch_inputs()


func reset_touch_inputs() -> void:
	touch_move_vector = Vector2.ZERO
	touch_aim_vector = Vector2.ZERO
	touch_shooting = false


func get_move_vector() -> Vector2:
	if is_touch_mode and touch_move_vector.length() > 0.05:
		return touch_move_vector.limit_length(1.0)
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


func get_safe_area_rect() -> Rect2i:
	return DisplayServer.get_display_safe_area()
