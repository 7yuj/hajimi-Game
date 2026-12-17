extends Control
## 事件驱动 HUD：安全区适配、血盾/弹药/冲刺显示、章节任务提示与镜头外威胁方向预警箭头。

const Preferences := preload("res://scripts/systems/player_preferences.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")
const SkillHudBarScript := preload("res://scripts/ui/skill_hud_bar.gd")
const AwakeningBannerScript := preload("res://scripts/ui/awakening_banner.gd")
const DualWeaponHud := preload("res://scripts/ui/dual_weapon_hud_widget.gd")

signal toggle_touch_requested
signal back_to_map_requested
signal puzzle_reset_requested
signal puzzle_skip_requested
signal active_skill_requested
signal ultimate_skill_requested
signal heat_vent_requested
signal swap_weapon_requested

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
var _skill_hud: Control = null
var _dual_hud: Control
var _ammo_weapon: Node
var _awakening_banner: Control = null
var _skill_bus: RefCounted = null

var _active_stage: Node = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	resized.connect(_apply_safe_area)
	_apply_safe_area()


func _build_ui() -> void:
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)

	var root_v := VBoxContainer.new()
	root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(root_v)

	var top_stage := Control.new()
	top_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_stage.custom_minimum_size = Vector2(0, 186)
	top_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(top_stage)

	var left_v := VBoxContainer.new()
	left_v.custom_minimum_size = Vector2(260, 0)
	left_v.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	top_stage.add_child(left_v)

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

	var top_center_v := VBoxContainer.new()
	top_center_v.anchor_left = 0.5
	top_center_v.anchor_right = 0.5
	top_center_v.anchor_top = 0.0
	top_center_v.anchor_bottom = 0.0
	top_center_v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_center_v.add_theme_constant_override("separation", 4)
	top_center_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_stage.add_child(top_center_v)

	_run_label = Label.new()
	_run_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_run_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_run_label.text = "三体：星际肉鸽"
	top_center_v.add_child(_run_label)

	var right_h := HBoxContainer.new()
	right_h.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right_h.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_h.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_stage.add_child(right_h)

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
	_puzzle_box.alignment = BoxContainer.ALIGNMENT_CENTER
	top_center_v.add_child(_puzzle_box)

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
	top_center_v.add_child(_boss_box)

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
	top_center_v.add_child(_domain_hint_label)

	var mid_spacer := Control.new()
	mid_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(mid_spacer)

	var skill_holder := HBoxContainer.new()
	skill_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skill_holder.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(skill_holder)

	_skill_hud = SkillHudBarScript.new()
	_skill_hud.name = "SkillHudBar"
	_skill_hud.active_skill_requested.connect(_on_hud_active_skill_requested)
	_skill_hud.ultimate_skill_requested.connect(_on_hud_ultimate_skill_requested)
	_skill_hud.heat_vent_requested.connect(_on_hud_heat_vent_requested)
	skill_holder.add_child(_skill_hud)

	_awakening_banner = AwakeningBannerScript.new()
	_awakening_banner.name = "AwakeningBanner"
	_awakening_banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_awakening_banner)
	_dual_hud = DualWeaponHud.new()
	_dual_hud.name = "DualWeaponHudWidget"
	add_child(_dual_hud)
	_dual_hud.swap_weapon_requested.connect(func(): swap_weapon_requested.emit())


func _apply_safe_area() -> void:
	if _margin == null:
		return
	var pad := 16
	var vp := get_viewport_rect().size
	var safe := InputRouter.get_safe_viewport_rect(vp)
	_margin.add_theme_constant_override("margin_left", pad + ceili(maxf(0.0, safe.position.x)))
	_margin.add_theme_constant_override("margin_top", pad + ceili(maxf(0.0, safe.position.y)))
	_margin.add_theme_constant_override("margin_right", pad + ceili(maxf(0.0, vp.x - safe.end.x)))
	_margin.add_theme_constant_override("margin_bottom", pad + ceili(maxf(0.0, vp.y - safe.end.y)))


func bind_stage(stage: Node, weapon_title: String, run_summary: String, is_puzzle: bool) -> void:
	_active_stage = stage
	bind_held_weapon(null, weapon_title)
	_run_label.text = run_summary
	_puzzle_box.visible = is_puzzle
	_back_btn.visible = false
	clear_skill_presentation()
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
		bind_held_weapon(p.get("weapon"), weapon_title)


func bind_held_weapon(next: Node, weapon_title: String) -> void:
	if is_instance_valid(_ammo_weapon) and _ammo_weapon.ammo_changed.is_connected(_on_ammo_changed):
		_ammo_weapon.ammo_changed.disconnect(_on_ammo_changed)
	_ammo_weapon = next
	_weapon_label.text = weapon_title
	if is_instance_valid(next):
		next.ammo_changed.connect(_on_ammo_changed)
		_on_ammo_changed(next.current_ammo, next.max_ammo, next.is_reloading,
			next.reload_elapsed / maxf(next.reload_duration, 0.05))


func apply_dual_weapon_state(state: Dictionary) -> void:
	if _dual_hud == null:
		return
	if state.is_empty():
		_dual_hud.clear_state()
	else:
		_dual_hud.apply_state(state)


func set_back_button_visible(v: bool) -> void:
	_back_btn.visible = v


func set_run_status(text: String) -> void:
	_run_label.text = text


func update_touch_button_label(enabled: bool) -> void:
	_touch_btn.text = "触控UI: 开" if enabled else "触控UI: 关"


func update_puzzle_status(elapsed: float, limit: float, locked: int, total: int) -> void:
	_puzzle_label.text = "相位校准: %.1fs / %.1fs (%d/%d)" % [elapsed, limit, locked, total]


func bind_skill_bus(bus: RefCounted) -> void:
	if _skill_bus != null:
		if _skill_bus.hud_state_updated.is_connected(apply_skill_hud_state):
			_skill_bus.hud_state_updated.disconnect(apply_skill_hud_state)
		if _skill_bus.awakening_stage_changed.is_connected(_on_bus_awakening_stage_changed):
			_skill_bus.awakening_stage_changed.disconnect(_on_bus_awakening_stage_changed)
		if _skill_bus.presentation_reset.is_connected(clear_skill_presentation):
			_skill_bus.presentation_reset.disconnect(clear_skill_presentation)
	_skill_bus = bus
	if _skill_bus != null:
		_skill_bus.hud_state_updated.connect(apply_skill_hud_state)
		_skill_bus.awakening_stage_changed.connect(_on_bus_awakening_stage_changed)
		_skill_bus.presentation_reset.connect(clear_skill_presentation)


func apply_skill_hud_state(state: Dictionary) -> void:
	if _skill_hud != null and _skill_hud.has_method("apply_state"):
		_skill_hud.apply_state(state)
	if _awakening_banner != null and String(state.get("awakening_stage", "none")) == "burst":
		_awakening_banner.update_burst_remaining(float(state.get("awakening_burst_left", 0.0)))


func clear_skill_presentation() -> void:
	apply_dual_weapon_state({})
	if _skill_hud != null and _skill_hud.has_method("clear_state"):
		_skill_hud.clear_state()
	if _awakening_banner != null and _awakening_banner.has_method("reset"):
		_awakening_banner.reset()


func get_skill_hud_bar() -> Control:
	return _skill_hud


func get_awakening_banner() -> Control:
	return _awakening_banner


func _on_bus_awakening_stage_changed(weapon_id: String, stage: String, payload: Dictionary) -> void:
	if _awakening_banner == null:
		return
	match stage:
		"burst":
			_awakening_banner.show_awakening_start(weapon_id, payload)
		"sustain":
			_awakening_banner.show_awakening_sustain(weapon_id, payload)
		_:
			_awakening_banner.reset()


func _on_hud_active_skill_requested() -> void:
	active_skill_requested.emit()
	if _skill_bus != null and _skill_bus.has_method("request_active_skill"):
		_skill_bus.request_active_skill()


func _on_hud_ultimate_skill_requested() -> void:
	ultimate_skill_requested.emit()
	if _skill_bus != null and _skill_bus.has_method("request_ultimate_skill"):
		_skill_bus.request_ultimate_skill()


func _on_hud_heat_vent_requested() -> void:
	heat_vent_requested.emit()
	if _skill_bus != null and _skill_bus.has_method("request_heat_vent"):
		_skill_bus.request_heat_vent()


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
		if _awakening_banner != null and _awakening_banner.has_method("set_boss_visible"):
			_awakening_banner.set_boss_visible(false)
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
		if _awakening_banner != null and _awakening_banner.has_method("set_boss_visible"):
			_awakening_banner.set_boss_visible(false)
		return
	_boss_box.visible = true
	if _awakening_banner != null and _awakening_banner.has_method("set_boss_visible"):
		_awakening_banner.set_boss_visible(true)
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
	var safe := InputRouter.get_safe_viewport_rect(vp)
	var center := safe.position + safe.size * 0.5
	var margin := 34.0
	if _active_stage.has_method("get_living_enemies"):
		for enemy in _active_stage.get_living_enemies():
			if is_instance_valid(enemy):
				var arch := String(enemy.get("archetype"))
				var is_tall := arch in ["warden", "elite", "boss"]
				var marked: bool = enemy.has_method("is_marked") and enemy.is_marked()
				var col := Color("#5CE6FF") if marked else (Color("#FF8C4A") if is_tall else Color(1.0, 0.48, 0.15, 0.9))
				_draw_offscreen_chevron(cam, enemy.global_position + Vector3(0, 0.8, 0), safe, center, margin, col, 1.3 if is_tall else 1.0)
	if _active_stage.has_method("get_enemy_projectiles"):
		for proj in _active_stage.get_enemy_projectiles():
			if is_instance_valid(proj):
				_draw_offscreen_chevron(cam, proj.global_position, safe, center, margin, Color("#FF2E38"), 0.9)


func _draw_offscreen_chevron(cam: Camera3D, world_pos: Vector3, bounds: Rect2, center: Vector2, margin: float, col: Color, size_scale: float = 1.0) -> void:
	var sp := cam.unproject_position(world_pos)
	var behind := cam.is_position_behind(world_pos)
	if not behind and bounds.has_point(sp):
		return
	var dir := (sp - center)
	if behind:
		dir = -dir
	if dir.length() < 0.01:
		dir = Vector2.UP
	dir = dir.normalized()
	var half := bounds.size * 0.5
	var edge := Vector2(
		clampf(center.x + dir.x * maxf(half.x - margin, 8.0), bounds.position.x + margin, bounds.end.x - margin),
		clampf(center.y + dir.y * maxf(half.y - margin, 8.0), bounds.position.y + margin, bounds.end.y - margin)
	)
	var perp := Vector2(-dir.y, dir.x) * (7.0 * size_scale)
	draw_colored_polygon(PackedVector2Array([edge + dir * (10.0 * size_scale), edge - dir * (6.0 * size_scale) + perp, edge - dir * (6.0 * size_scale) - perp]), col)
