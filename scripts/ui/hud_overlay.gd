extends Control
## 事件驱动 HUD：安全区适配、血盾/弹药/冲刺显示、章节任务提示与镜头外威胁方向预警箭头。

const Preferences := preload("res://scripts/systems/player_preferences.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")

signal toggle_touch_requested
signal back_to_map_requested
signal puzzle_reset_requested
signal puzzle_skip_requested

var _margin: MarginContainer
var _hp_bar: ProgressBar
var _hp_label: Label
var _shield_bar: ProgressBar
var _shield_label: Label
var _weapon_label: Label
var _ammo_bar: ProgressBar
var _dash_label: Label
var _run_label: Label
var _puzzle_box: HBoxContainer
var _puzzle_label: Label
var _boss_box: VBoxContainer
var _boss_label: Label
var _boss_bar: ProgressBar
var _domain_hint_label: Label
var _back_btn: Button
var _touch_btn: Button
var _quality_btn: Button
var _perf_label: Label
var _perf_timer: float = 0.0

var _active_stage: Node = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func _build_ui() -> void:
	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)

	var root_v := VBoxContainer.new()
	root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(root_v)

	var top_bar := HBoxContainer.new()
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(top_bar)

	var left_v := VBoxContainer.new()
	left_v.custom_minimum_size = Vector2(260, 0)
	top_bar.add_child(left_v)

	_hp_label = Label.new()
	_hp_label.text = "生命 100 / 100"
	left_v.add_child(_hp_label)
	_hp_bar = ProgressBar.new()
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.show_percentage = false
	left_v.add_child(_hp_bar)

	_shield_label = Label.new()
	_shield_label.text = "护盾 35 / 35"
	left_v.add_child(_shield_label)
	_shield_bar = ProgressBar.new()
	_shield_bar.max_value = 35.0
	_shield_bar.value = 35.0
	_shield_bar.show_percentage = false
	left_v.add_child(_shield_bar)

	_weapon_label = Label.new()
	_weapon_label.text = "脉冲突击 [白-1]"
	left_v.add_child(_weapon_label)
	_ammo_bar = ProgressBar.new()
	_ammo_bar.max_value = 24.0
	_ammo_bar.value = 24.0
	_ammo_bar.show_percentage = false
	left_v.add_child(_ammo_bar)

	_dash_label = Label.new()
	_dash_label.text = "冲刺: 1 / 1"
	left_v.add_child(_dash_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(spacer)

	_run_label = Label.new()
	_run_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_run_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_run_label.text = "三体：星际肉鸽"
	top_bar.add_child(_run_label)

	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(spacer2)

	var right_h := HBoxContainer.new()
	right_h.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(right_h)

	_touch_btn = Button.new()
	_touch_btn.custom_minimum_size = Vector2(115, 44)
	_touch_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_touch_btn.text = "触控UI: 关"
	_touch_btn.pressed.connect(func(): toggle_touch_requested.emit())
	right_h.add_child(_touch_btn)

	_quality_btn = Button.new()
	_quality_btn.custom_minimum_size = Vector2(130, 44)
	_quality_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_quality_btn.text = "画质: 低(保预警)" if GraphicsSettings.low_quality else "画质: 高"
	_quality_btn.pressed.connect(_on_toggle_quality)
	right_h.add_child(_quality_btn)

	_perf_label = Label.new()
	_perf_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_perf_label.text = "FPS -- | --ms | DC --"
	right_h.add_child(_perf_label)

	_back_btn = Button.new()
	_back_btn.custom_minimum_size = Vector2(105, 44)
	_back_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_back_btn.text = "返回星图"
	_back_btn.visible = false
	_back_btn.pressed.connect(func(): back_to_map_requested.emit())
	right_h.add_child(_back_btn)

	_puzzle_box = HBoxContainer.new()
	_puzzle_box.visible = false
	root_v.add_child(_puzzle_box)

	_puzzle_label = Label.new()
	_puzzle_label.text = "相位校准: 0.0s / 10.0s (0/3)"
	_puzzle_box.add_child(_puzzle_label)

	var reset_btn := Button.new()
	reset_btn.custom_minimum_size = Vector2(100, 44)
	reset_btn.text = "立即重置"
	reset_btn.pressed.connect(func(): puzzle_reset_requested.emit())
	_puzzle_box.add_child(reset_btn)

	var skip_btn := Button.new()
	skip_btn.custom_minimum_size = Vector2(120, 44)
	skip_btn.text = "跳过解谜"
	skip_btn.pressed.connect(func(): puzzle_skip_requested.emit())
	_puzzle_box.add_child(skip_btn)

	_boss_box = VBoxContainer.new()
	_boss_box.visible = false
	_boss_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	root_v.add_child(_boss_box)

	_boss_label = Label.new()
	_boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_label.text = "Boss"
	_boss_box.add_child(_boss_label)

	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size = Vector2(360, 14)
	_boss_bar.show_percentage = false
	_boss_box.add_child(_boss_bar)

	_domain_hint_label = Label.new()
	_domain_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_domain_hint_label.text = "已进入低光速黑域 · 敌方减速 -80%"
	_domain_hint_label.add_theme_color_override(&"font_color", Color("#6BF0B4"))
	_domain_hint_label.visible = false
	root_v.add_child(_domain_hint_label)


func _apply_safe_area() -> void:
	if _margin == null:
		return
	var pad := 16
	if OS.has_feature("mobile"):
		var safe := Rect2(InputRouter.get_safe_area_rect())
		var win_size := Vector2(DisplayServer.window_get_size())
		if win_size.x > 0.0 and win_size.y > 0.0:
			var win := Rect2(Vector2(DisplayServer.window_get_position()), win_size)
			var inner := safe.intersection(win)
			var to_ui := get_viewport_rect().size / win_size
			_margin.add_theme_constant_override("margin_left", maxi(pad, int((inner.position.x - win.position.x) * to_ui.x)))
			_margin.add_theme_constant_override("margin_top", maxi(pad, int((inner.position.y - win.position.y) * to_ui.y)))
			_margin.add_theme_constant_override("margin_right", maxi(pad, int((win.end.x - inner.end.x) * to_ui.x)))
			_margin.add_theme_constant_override("margin_bottom", maxi(pad, int((win.end.y - inner.end.y) * to_ui.y)))
			return
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		_margin.add_theme_constant_override(side, pad)


func bind_stage(stage: Node, weapon_title: String, run_summary: String, is_puzzle: bool) -> void:
	_active_stage = stage
	_weapon_label.text = weapon_title
	_run_label.text = run_summary
	_puzzle_box.visible = is_puzzle
	_back_btn.visible = false
	if stage != null and stage.has_method("set_low_quality"):
		stage.set_low_quality(GraphicsSettings.low_quality)
	if stage != null and stage.get("player") != null:
		var p: Node = stage.get("player")
		if p.has_signal("health_changed") and not p.health_changed.is_connected(_on_health_changed):
			p.health_changed.connect(_on_health_changed)
		if p.has_signal("dash_changed") and not p.dash_changed.is_connected(_on_dash_changed):
			p.dash_changed.connect(_on_dash_changed)
		_on_health_changed(float(p.get("hp")), float(p.get("max_hp")), float(p.get("shield")), float(p.get("max_shield")))
		_on_dash_changed(int(p.get("dash_charges")), int(p.get("max_dash_charges")), 1.0)
		var w: Node = p.get("weapon")
		if w != null and w.has_signal("ammo_changed") and not w.ammo_changed.is_connected(_on_ammo_changed):
			w.ammo_changed.connect(_on_ammo_changed)
			_on_ammo_changed(int(w.get("current_ammo")), int(w.get("max_ammo")), bool(w.get("is_reloading")), 0.0)


func set_back_button_visible(v: bool) -> void:
	_back_btn.visible = v


func set_run_status(text: String) -> void:
	_run_label.text = text


func update_touch_button_label(enabled: bool) -> void:
	_touch_btn.text = "触控UI: 开" if enabled else "触控UI: 关"


func update_puzzle_status(elapsed: float, limit: float, locked: int, total: int) -> void:
	_puzzle_label.text = "相位校准: %.1fs / %.1fs (%d/%d)" % [elapsed, limit, locked, total]


func _on_health_changed(hp: float, max_hp: float, shield: float, max_shield: float) -> void:
	_hp_bar.max_value = maxf(max_hp, 1.0)
	_hp_bar.value = hp
	_hp_label.text = "生命 %d / %d" % [ceili(hp), ceili(max_hp)]
	_shield_bar.max_value = maxf(max_shield, 1.0)
	_shield_bar.value = shield
	_shield_label.text = "护盾 %d / %d" % [ceili(shield), ceili(max_shield)]


func _on_dash_changed(charges: int, max_charges: int, _ratio: float) -> void:
	_dash_label.text = "冲刺: %d / %d" % [charges, max_charges]


func _on_ammo_changed(current: int, max_ammo: int, is_reloading: bool, reload_progress: float) -> void:
	if is_reloading:
		_ammo_bar.max_value = 1.0
		_ammo_bar.value = reload_progress
	else:
		_ammo_bar.max_value = maxf(float(max_ammo), 1.0)
		_ammo_bar.value = float(current)


func _on_toggle_quality() -> void:
	GraphicsSettings.low_quality = not GraphicsSettings.low_quality
	var error := Preferences.save()
	if error != OK:
		push_warning("Unable to save quality preference: %s" % error_string(error))
	_quality_btn.text = "画质: 低(保预警)" if GraphicsSettings.low_quality else "画质: 高"
	if _active_stage != null and is_instance_valid(_active_stage) and _active_stage.has_method("set_low_quality"):
		_active_stage.set_low_quality(GraphicsSettings.low_quality)


func _process(delta: float) -> void:
	if _quality_btn != null:
		var expected_q := "画质: 低(保预警)" if GraphicsSettings.low_quality else "画质: 高"
		if _quality_btn.text != expected_q:
			_quality_btn.text = expected_q
	_perf_timer += delta
	if _perf_timer >= 0.25 and _perf_label != null:
		_perf_timer = 0.0
		var fps: float = Engine.get_frames_per_second()
		var ms: float = 1000.0 / maxf(fps, 1.0)
		var dc: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		_perf_label.text = "FPS %d | %.1fms | DC %d" % [int(fps), ms, dc]
	if _active_stage != null and is_instance_valid(_active_stage) and _active_stage.has_method("get_living_enemies"):
		_update_boss_bar()
		if _domain_hint_label != null and _active_stage.has_method("is_player_in_dark_domain"):
			_domain_hint_label.visible = bool(_active_stage.is_player_in_dark_domain())
		queue_redraw()
	else:
		if _boss_box != null:
			_boss_box.visible = false
		if _domain_hint_label != null:
			_domain_hint_label.visible = false


func _update_boss_bar() -> void:
	if _boss_box == null:
		return
	var boss: Node3D = null
	for enemy in _active_stage.get_living_enemies():
		if is_instance_valid(enemy) and bool(enemy.get("is_boss")):
			boss = enemy
			break
	if boss == null:
		_boss_box.visible = false
		return
	_boss_box.visible = true
	var bhp: float = float(boss.get("hp"))
	var bmax: float = maxf(float(boss.get("max_hp")), 1.0)
	var bname: String = String(boss.get("boss_display_name"))
	if bname.is_empty():
		bname = "守关 Boss"
	var ai: Variant = boss.get("boss_ai")
	var phase_txt: String = "II 阶段" if (ai != null and int(ai.get("phase")) >= 1) else "I 阶段"
	_boss_label.text = "【%s · %s】 %d / %d" % [bname, phase_txt, ceili(bhp), ceili(bmax)]
	_boss_bar.max_value = bmax
	_boss_bar.value = bhp


func _draw() -> void:
	if _active_stage == null or not is_instance_valid(_active_stage):
		return
	var cam: Camera3D = _active_stage.get("camera")
	if cam == null or not is_instance_valid(cam):
		return
	var vp := get_viewport_rect().size
	var center := vp * 0.5
	var margin := 34.0
	if _active_stage.has_method("get_living_enemies"):
		for enemy in _active_stage.get_living_enemies():
			if is_instance_valid(enemy):
				var arch := String(enemy.get("archetype"))
				var is_tall := arch in ["warden", "elite", "boss"]
				var marked: bool = enemy.has_method("is_marked") and enemy.is_marked()
				var col := Color("#5CE6FF") if marked else (Color("#FF8C4A") if is_tall else Color(1.0, 0.48, 0.15, 0.9))
				_draw_offscreen_chevron(cam, enemy.global_position + Vector3(0, 0.8, 0), vp, center, margin, col, 1.3 if is_tall else 1.0)
	if _active_stage.has_method("get_enemy_projectiles"):
		for proj in _active_stage.get_enemy_projectiles():
			if is_instance_valid(proj):
				_draw_offscreen_chevron(cam, proj.global_position, vp, center, margin, Color("#FF2E38"), 0.9)


func _draw_offscreen_chevron(cam: Camera3D, world_pos: Vector3, vp: Vector2, center: Vector2, margin: float, col: Color, size_scale: float = 1.0) -> void:
	var sp := cam.unproject_position(world_pos)
	var behind := cam.is_position_behind(world_pos)
	if not behind and sp.x >= 0.0 and sp.x <= vp.x and sp.y >= 0.0 and sp.y <= vp.y:
		return
	var dir := (sp - center)
	if behind:
		dir = -dir
	if dir.length() < 0.01:
		dir = Vector2.UP
	dir = dir.normalized()
	var edge := Vector2(
		clampf(center.x + dir.x * (center.x - margin), margin, vp.x - margin),
		clampf(center.y + dir.y * (center.y - margin), margin, vp.y - margin)
	)
	var perp := Vector2(-dir.y, dir.x) * (7.0 * size_scale)
	draw_colored_polygon(PackedVector2Array([edge + dir * (10.0 * size_scale), edge - dir * (6.0 * size_scale) + perp, edge - dir * (6.0 * size_scale) - perp]), col)
