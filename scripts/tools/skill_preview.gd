extends Node3D
## V3 技能表现独立桌面预览实验室（不触碰正式存档、不修改正式战斗逻辑）：
## - 支持 8 流派真实武器模型切换、被动/主动/终极基础与跃升对比、完全觉醒 3 阶段演练
## - 支持高/低画质切换、桌面/触控 HUD 切换、技能详情、章末 3选1/2选1 预览、音效试听台与跨场清理压测
## - 支持命令行 `-- --capture-dir=<dir>` 全自动批量截取桌面实机验收图

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const BusScript := preload("res://scripts/systems/skill_presentation_bus.gd")
const DirectorScript := preload("res://scripts/vfx/skill_vfx_director.gd")
const SfxScript := preload("res://scripts/audio/sfx_synth.gd")
const HudScript := preload("res://scripts/ui/hud_overlay.gd")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")
const DetailPanelScript := preload("res://scripts/ui/skill_detail_panel.gd")
const LeapOverlayScript := preload("res://scripts/ui/leap_choice_overlay.gd")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")
const WeaponVisualScript := preload("res://scripts/weapons/weapon_visual.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")
const UI := preload("res://scripts/ui/ui_tokens.gd")
const Content := preload("res://scripts/resources/mvp/run_content.tres")

var _bus: RefCounted
var _director: Node
var _sfx: Node
var _hud: Control
var _touch: Control
var _detail_host: CenterContainer
var _detail_panel: PanelContainer
var _leap_overlay: Control
var _control_panel: PanelContainer
var _status_lbl: Label
var _audio_lbl: Label
var _quality_btn: Button
var _touch_btn: Button

var _stage_root: Node3D
var _camera: Camera3D
var _main_light: DirectionalLight3D
var _player_root: Node3D
var _weapon_visual: Node3D
var _targets: Array[Vector3] = []

var _weapon_id: String = "pulse_assault"
var _leaped: Dictionary = {"passive": false, "active": false, "ultimate": false}
var _awakening_stage: String = "none"
var _sim_active_cd: float = 0.0
var _sim_energy: float = Catalog.energy_cap()
var _sim_burst_left: float = 0.0
var _sim_heat: float = 0.86
var _weapon_buttons: Dictionary = {}
var _leap_checks: Dictionary = {}
var _capture_dir: String = ""


func _ready() -> void:
	_bus = BusScript.new()
	_sfx = SfxScript.new()
	_sfx.name = "PreviewSfx"
	add_child(_sfx)

	_director = DirectorScript.new()
	_director.name = "SkillVfxDirector"
	add_child(_director)
	_director.bind(_bus, _sfx)

	_build_preview_arena()
	_build_ui_layers()
	_bind_bus_requests()
	_select_weapon("pulse_assault")

	_capture_dir = _parse_capture_dir()
	if not _capture_dir.is_empty():
		call_deferred("_run_capture_sequence")


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.clear_all()
	if VfxManager._stage == _stage_root:
		VfxManager.clear_stage_vfx()
	InputRouter.set_touch_preview(false)


func _parse_capture_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			return arg.trim_prefix("--capture-dir=")
	return ""


func _build_preview_arena() -> void:
	if is_instance_valid(_stage_root):
		_stage_root.queue_free()
	_stage_root = Node3D.new()
	_stage_root.name = "PreviewStageRoot"
	add_child(_stage_root)

	_main_light = DirectionalLight3D.new()
	_main_light.rotation_degrees = Vector3(-52.0, -124.0, 0.0)
	_main_light.light_color = Color(0.87, 0.91, 1.0)
	_main_light.light_energy = 1.42
	_main_light.shadow_enabled = not GraphicsSettings.low_quality and DisplayServer.get_name() != "headless"
	_stage_root.add_child(_main_light)

	var env := WorldEnvironment.new()
	var look := Environment.new()
	look.background_mode = Environment.BG_COLOR
	look.background_color = Color(0.022, 0.028, 0.048)
	look.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	look.ambient_light_color = Color(0.55, 0.66, 0.84)
	look.ambient_light_energy = 0.86
	env.environment = look
	_stage_root.add_child(env)

	_camera = Camera3D.new()
	_camera.position = Vector3(0.0, 13.8, 15.6)
	_camera.rotation_degrees = Vector3(-48.0, 0.0, 0.0)
	_camera.fov = 50.0
	_stage_root.add_child(_camera)
	_camera.current = true

	var deck := ModelLoader.instantiate_glb("res://assets/models/iii04_dimensional_singularity.glb")
	if deck != null:
		deck.name = "PreviewDeck"
		_stage_root.add_child(deck)
	else:
		var floor_mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(28.0, 28.0)
		floor_mesh.mesh = plane
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.08, 0.11, 0.18, 1.0)
		floor_mesh.material_override = fmat
		_stage_root.add_child(floor_mesh)

	VfxManager.bind_stage(_stage_root, _camera, DisplayServer.get_name() == "headless")

	# 玩家角色（先入树再 equip 武器，符合 P1-3 审计约束）
	_player_root = Node3D.new()
	_player_root.name = "PreviewPlayer"
	_player_root.position = Vector3(0.0, 0.0, 5.2)
	_stage_root.add_child(_player_root)
	_player_root.add_child(VfxManager.create_contact_shadow(0.52))
	var pioneer := ModelLoader.instantiate_glb("res://assets/models/pioneer_rigged.glb")
	if pioneer != null:
		_player_root.add_child(pioneer)
	else:
		var cap := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.38
		cm.height = 1.35
		cap.mesh = cm
		cap.position = Vector3(0.0, 0.7, 0.0)
		_player_root.add_child(cap)
	_weapon_visual = WeaponVisualScript.new()
	_player_root.add_child(_weapon_visual)
	_weapon_visual.attach(_player_root)

	# 演示木桩敌军 + 模拟危险红地面预警环与敌弹（验证“不遮挡敌弹与红圈预警”）
	_targets = [
		Vector3(0.0, 0.0, -2.4),
		Vector3(-3.4, 0.0, -1.0),
		Vector3(3.4, 0.0, -1.0),
		Vector3(0.0, 0.0, -5.6),
	]
	var labels := ["主目标 · 精英", "左侧普怪", "右侧普怪", "Boss · 死线裁定者"]
	for i in _targets.size():
		_spawn_dummy_enemy(_targets[i], i == 3, i == 0, labels[i])
	_spawn_readability_danger_probes()


func _spawn_dummy_enemy(pos: Vector3, is_boss: bool, is_elite: bool, caption: String) -> void:
	var root := Node3D.new()
	root.position = pos
	_stage_root.add_child(root)
	var r := 0.85 if is_boss else (0.62 if is_elite else 0.45)
	var h := 2.2 if is_boss else (1.65 if is_elite else 1.25)
	root.add_child(VfxManager.create_contact_shadow(r))
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = r
	cap.height = h
	body.mesh = cap
	body.position = Vector3(0.0, h * 0.5, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#3a4256") if not is_boss else Color("#2d2238")
	mat.emission_enabled = true
	mat.emission = VfxManager.COL_AMBER if (is_boss or is_elite) else Color("#3c4a64")
	mat.emission_energy_multiplier = 0.45
	body.material_override = mat
	root.add_child(body)
	var lbl := Label3D.new()
	lbl.text = caption
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 28
	lbl.position = Vector3(0.0, h + 0.45, 0.0)
	lbl.modulate = VfxManager.COL_AMBER if (is_boss or is_elite) else UI.TEXT
	root.add_child(lbl)


func _spawn_readability_danger_probes() -> void:
	# 危险红 Boss 预警环 + 预警条带 + 敌方危险红弹幕（低画质 100% 保留，用于肉眼验证技能特效不遮挡）
	var warn := Node3D.new()
	warn.name = "DangerTelegraphProbe"
	warn.position = Vector3(0.0, 0.05, -2.4)
	_stage_root.add_child(warn)

	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 2.75
	t.outer_radius = 3.0
	ring.mesh = t
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.85)
	rmat.render_priority = 4
	ring.material_override = rmat
	warn.add_child(ring)

	var lane := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.45, 0.05, 6.2)
	lane.mesh = box
	lane.position = Vector3(0.0, 0.02, 3.1)
	lane.material_override = rmat
	warn.add_child(lane)

	for offset in [Vector3(-1.4, 0.72, 1.4), Vector3(1.4, 0.72, 1.8), Vector3(0.0, 0.72, 2.2)]:
		var orb := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.24
		sph.height = 0.48
		orb.mesh = sph
		orb.position = offset
		var omat := StandardMaterial3D.new()
		omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		omat.albedo_color = VfxManager.COL_DANGER
		orb.material_override = omat
		warn.add_child(orb)


func _build_ui_layers() -> void:
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "PreviewUIRoot"
	add_child(ui_layer)

	_hud = HudScript.new()
	_hud.name = "PreviewHud"
	ui_layer.add_child(_hud)
	_hud.bind_stage(null, "V3 技能表现实验室", "独立桌面预览（模拟事件 · 不写存档）", false)
	_hud.bind_skill_bus(_bus)
	_hud.toggle_touch_requested.connect(_toggle_touch_ui)

	_touch = TouchScript.new()
	_touch.name = "PreviewTouch"
	ui_layer.add_child(_touch)
	_touch.bind_skill_bus(_bus)

	# 左侧精简控制台（严格避让底部技能 HUD 安全区）
	_control_panel = PanelContainer.new()
	_control_panel.name = "PreviewControlPanel"
	_control_panel.position = Vector2(14.0, 148.0)
	_control_panel.custom_minimum_size = Vector2(246.0, 444.0)
	_control_panel.size = Vector2(246.0, 444.0)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color("#08101f", 0.90)
	pstyle.border_color = Color(UI.CYAN, 0.55)
	pstyle.set_border_width_all(1)
	pstyle.set_corner_radius_all(4)
	pstyle.set_content_margin_all(8)
	_control_panel.add_theme_stylebox_override("panel", pstyle)
	ui_layer.add_child(_control_panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(228.0, 424.0)
	_control_panel.add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	col.add_child(_title_lbl("1. 切换流派 [1-8]"))
	var w_grid := GridContainer.new()
	w_grid.columns = 2
	w_grid.add_theme_constant_override("h_separation", 4)
	w_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(w_grid)
	for wid in Catalog.weapon_ids():
		var btn := Button.new()
		btn.toggle_mode = true
		btn.text = Catalog.weapon_display_name(wid)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_select_weapon.bind(wid))
		w_grid.add_child(btn)
		_weapon_buttons[wid] = btn

	col.add_child(_title_lbl("2. 跃升状态开关"))
	var leap_row := HBoxContainer.new()
	col.add_child(leap_row)
	for slot in Catalog.SLOTS:
		var chk := CheckBox.new()
		chk.text = Catalog.SLOT_LABELS[slot]
		chk.toggled.connect(func(pressed: bool):
			_leaped[slot] = pressed
			_push_hud_snapshot()
		)
		leap_row.add_child(chk)
		_leap_checks[slot] = chk

	var all_row := HBoxContainer.new()
	col.add_child(all_row)
	_add_btn(all_row, "全基础", func(): _set_all_leaped(false))
	_add_btn(all_row, "全跃升", func(): _set_all_leaped(true))

	col.add_child(_title_lbl("3. 模拟触发特效与音效"))
	var trig1 := HBoxContainer.new()
	col.add_child(trig1)
	_add_btn(trig1, "被动触发", func(): trigger_skill("passive"))
	_add_btn(trig1, "主动 [Q]", func(): trigger_skill("active"))
	_add_btn(trig1, "终极 [F]", func(): trigger_skill("ultimate"))

	var awak_row := HBoxContainer.new()
	col.add_child(awak_row)
	_add_btn(awak_row, "觉醒×%s" % Catalog._num(Catalog.rules().burst_multiplier), trigger_awakening_start)
	_add_btn(awak_row, "转持续×%s" % Catalog._num(Catalog.rules().sustain_multiplier), trigger_awakening_sustain)
	_add_btn(awak_row, "觉醒结束", trigger_awakening_end)

	col.add_child(_title_lbl("4. 界面与跨场验收"))
	var ui_row1 := HBoxContainer.new()
	col.add_child(ui_row1)
	_add_btn(ui_row1, "技能详情", open_skill_detail)
	_add_btn(ui_row1, "跃升3选1", func(): open_leap_offer(1))
	_add_btn(ui_row1, "跃升2选1", func(): open_leap_offer(2))

	var ui_row2 := HBoxContainer.new()
	col.add_child(ui_row2)
	_quality_btn = _add_btn(ui_row2, "画质: 高", _toggle_quality)
	_touch_btn = _add_btn(ui_row2, "触控: 关", _toggle_touch_ui)
	_add_btn(ui_row2, "跨场清理", reset_stage_cleanup)

	col.add_child(_title_lbl("5. 音效试听台"))
	var sfx_row := HBoxContainer.new()
	col.add_child(sfx_row)
	_add_btn(sfx_row, "听被动", func(): _audition_sfx("passive"))
	_add_btn(sfx_row, "听主动", func(): _audition_sfx("active"))
	_add_btn(sfx_row, "听终极", func(): _audition_sfx("ultimate"))
	var sfx_row2 := HBoxContainer.new()
	col.add_child(sfx_row2)
	_add_btn(sfx_row2, "听跃升", func(): _play_named_sfx("leap_unlock"))
	_add_btn(sfx_row2, "听觉醒", func(): _play_named_sfx("awakening_start"))
	_add_btn(sfx_row2, "听持续", func(): _play_named_sfx("awakening_sustain"))

	_status_lbl = Label.new()
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", UI.CYAN)
	col.add_child(_status_lbl)

	_audio_lbl = Label.new()
	_audio_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_audio_lbl.add_theme_font_size_override("font_size", 11)
	_audio_lbl.add_theme_color_override("font_color", UI.SECONDARY)
	col.add_child(_audio_lbl)

	# 技能详情弹窗全屏容器（带全屏压暗背景遮罩）
	_detail_host = CenterContainer.new()
	_detail_host.name = "PreviewDetailHost"
	_detail_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_detail_host.visible = false
	var detail_dim := ColorRect.new()
	detail_dim.color = Color(UI.ABYSS, 0.86)
	detail_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail_dim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_dim.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var detail_wrap := Control.new()
	detail_wrap.name = "PreviewDetailBackdrop"
	detail_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail_wrap.visible = false
	detail_wrap.add_child(detail_dim)
	detail_wrap.add_child(_detail_host)
	_detail_host.visible = true
	ui_layer.add_child(detail_wrap)
	_detail_panel = DetailPanelScript.new()
	_detail_panel.custom_minimum_size = Vector2(1100.0, 580.0)
	_detail_panel.close_requested.connect(close_overlays)
	_detail_host.add_child(_detail_panel)

	# 章末跃升弹窗
	_leap_overlay = LeapOverlayScript.new()
	_leap_overlay.name = "PreviewLeapOverlay"
	_leap_overlay.leap_selected.connect(func(slot: String):
		_leaped[slot] = true
		if _leap_checks.has(slot):
			(_leap_checks[slot] as CheckBox).set_pressed_no_signal(true)
		_bus.emit_skill_event("leap_unlocked", _weapon_id, slot, true, {"origin": _player_root.global_position})
		_push_hud_snapshot("已跃升：%s" % Catalog.skill_name(_weapon_id, slot, true, slot == "ultimate"))
	)
	ui_layer.add_child(_leap_overlay)


func _bind_bus_requests() -> void:
	_bus.active_skill_requested.connect(func(): trigger_skill("active"))
	_bus.ultimate_skill_requested.connect(func(): trigger_skill("ultimate"))
	_bus.heat_vent_requested.connect(func():
		_sim_heat = 0.18
		trigger_skill("passive")
		_push_hud_snapshot("模拟完美泄热触发")
	)


func _title_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", UI.GOLD)
	return l


func _add_btn(parent: Container, text_val: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text_val
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _select_weapon(wid: String) -> void:
	_weapon_id = wid
	_sim_active_cd = 0.0
	_sim_energy = Catalog.energy_cap()
	for id in _weapon_buttons:
		(_weapon_buttons[id] as Button).set_pressed_no_signal(id == wid)
	for def in Content.weapons:
		if def.id == wid and is_instance_valid(_weapon_visual):
			_weapon_visual.equip(def.model_path)
			break
	if _awakening_stage != "none":
		_bus.emit_skill_event("awakening_end", _weapon_id, "", false, {})
		_awakening_stage = "none"
	_push_hud_snapshot("已切换武器：%s" % Catalog.weapon_display_name(wid))
	_update_status_labels()


func _set_all_leaped(val: bool) -> void:
	for slot in Catalog.SLOTS:
		_leaped[slot] = val
		if _leap_checks.has(slot):
			(_leap_checks[slot] as CheckBox).set_pressed_no_signal(val)
	_push_hud_snapshot("全技能切换为：%s" % ("跃升态" if val else "基础态"))


func trigger_skill(slot: String) -> void:
	var is_leaped := bool(_leaped.get(slot, false))
	var origin := _player_root.global_position
	var dir := (_targets[0] - origin).normalized()
	var event_type := "active_cast"
	if slot == "passive":
		event_type = "passive_trigger"
	elif slot == "ultimate":
		event_type = "ultimate_cast"
	_bus.emit_skill_event(event_type, _weapon_id, slot, is_leaped, {
		"origin": origin,
		"direction": dir,
		"target": _targets[0],
		"targets": _targets,
	})
	if slot == "active":
		_sim_active_cd = Catalog.active_cooldown(_weapon_id) * 0.45
	elif slot == "ultimate":
		_sim_energy = Catalog.energy_cap()
	var display_skill := Catalog.skill_name(_weapon_id, slot, is_leaped, slot == "ultimate")
	var hint_text := display_skill if slot == "ultimate" else ("%s · %s" % [Catalog.SLOT_LABELS[slot], display_skill])
	_push_hud_snapshot(hint_text)
	_update_status_labels()


func trigger_awakening_start() -> void:
	_awakening_stage = "burst"
	_sim_burst_left = float(Catalog.rules().burst_seconds)
	_sim_active_cd = 0.0
	_sim_energy = Catalog.energy_cap()
	_set_all_leaped(true)
	_bus.emit_skill_event("awakening_start", _weapon_id, "ultimate", true, {
		"origin": _player_root.global_position,
		"anchor": _player_root,
		"final_slot": "ultimate",
		"burst_seconds": _sim_burst_left,
		"burst_left": _sim_burst_left,
	})
	_push_hud_snapshot("完全觉醒启动 · 前%ss ×%s" % [Catalog._num(_sim_burst_left), Catalog._num(Catalog.rules().burst_multiplier)])
	_update_status_labels()


func trigger_awakening_sustain() -> void:
	_awakening_stage = "sustain"
	_sim_burst_left = 0.0
	_bus.emit_skill_event("awakening_burst_to_sustain", _weapon_id, "", true, {
		"origin": _player_root.global_position,
		"anchor": _player_root,
	})
	_push_hud_snapshot("觉醒转入持续阶段 · ×%s 至局末" % Catalog._num(Catalog.rules().sustain_multiplier))
	_update_status_labels()


func trigger_awakening_end() -> void:
	_awakening_stage = "none"
	_sim_burst_left = 0.0
	_bus.emit_skill_event("awakening_end", _weapon_id, "", false, {})
	_push_hud_snapshot("觉醒结束已清理")
	_update_status_labels()


func open_skill_detail() -> void:
	close_overlays()
	_detail_panel.configure(_weapon_id, _current_leaped_slots(), true)
	var backdrop := _detail_host.get_parent() as Control
	if backdrop != null:
		backdrop.visible = true


func open_leap_offer(chapter: int) -> void:
	close_overlays()
	var slots: Array = ["passive", "active", "ultimate"] if chapter <= 1 else ["active", "ultimate"]
	_leap_overlay.show_offer(_weapon_id, slots, chapter, true)


func close_overlays() -> void:
	if is_instance_valid(_detail_host):
		var backdrop := _detail_host.get_parent() as Control
		if backdrop != null:
			backdrop.visible = false
	if is_instance_valid(_leap_overlay):
		_leap_overlay.visible = false


func reset_stage_cleanup() -> void:
	close_overlays()
	_awakening_stage = "none"
	_bus.reset_battle_presentation()
	VfxManager.clear_stage_vfx()
	VfxManager.bind_stage(_stage_root, _camera, DisplayServer.get_name() == "headless")
	_update_status_labels()


func _toggle_quality() -> void:
	set_low_quality(not GraphicsSettings.low_quality)


func set_low_quality(low: bool) -> void:
	GraphicsSettings.low_quality = low
	if is_instance_valid(_main_light):
		_main_light.shadow_enabled = (not low) and DisplayServer.get_name() != "headless"
	VfxManager.refresh_quality_settings()
	if is_instance_valid(_director):
		_director.apply_quality_settings()
	if is_instance_valid(_quality_btn):
		_quality_btn.text = "画质: 低" if low else "画质: 高"
	_update_status_labels()


func _toggle_touch_ui() -> void:
	set_touch_ui(not InputRouter.touch_preview_enabled)


func set_touch_ui(enabled: bool) -> void:
	InputRouter.set_touch_preview(enabled)
	if is_instance_valid(_touch_btn):
		_touch_btn.text = "触控: 开" if enabled else "触控: 关"
	if is_instance_valid(_hud):
		_hud.update_touch_button_label(enabled)
	_push_hud_snapshot()


func _audition_sfx(slot: String) -> void:
	var tag: String = _sfx.play_skill_sfx(_weapon_id, slot, bool(_leaped.get(slot, false)))
	_update_status_labels("试听音效: %s" % tag)


func _play_named_sfx(tag: String) -> void:
	_sfx.play_sfx(tag, -5.0)
	_update_status_labels("试听音效: %s" % tag)


func _current_leaped_slots() -> Array[String]:
	var out: Array[String] = []
	for slot in Catalog.SLOTS:
		if bool(_leaped.get(slot, false)):
			out.append(slot)
	return out


func _push_hud_snapshot(hint: String = "") -> void:
	var leaped_slots := _current_leaped_slots()
	var active_leaped := "active" in leaped_slots
	var passive: Dictionary = Catalog.skill_row(_weapon_id).passive.base
	var cap := int(passive.get("stack_cap", passive.get("hits", 0)))
	var stacks := cap if bool(_leaped["passive"]) else floori(cap * 0.5)
	var heat: Dictionary = Catalog.skill_row("curvature_laser").passive.base
	var max_charges := Catalog.active_max_charges(_weapon_id, active_leaped)
	var state := {
		"enabled": true,
		"weapon_id": _weapon_id,
		"leaped_slots": leaped_slots,
		"passive_stacks": stacks,
		"passive_max_stacks": cap,
		"passive_active": bool(_leaped["passive"]),
		"passive_ratio": float(stacks) / maxi(1, cap),
		"active_cooldown": _sim_active_cd,
		"active_max_cooldown": Catalog.active_cooldown(_weapon_id),
		"active_charges": max_charges if _sim_active_cd <= 0.01 else maxi(0, max_charges - 1),
		"active_max_charges": max_charges,
		"active_ready": _sim_active_cd <= 0.01 or max_charges > 1,
		"ult_energy": _sim_energy,
		"ult_cost": Catalog.ultimate_cost(),
		"ult_ready": _sim_energy >= Catalog.ultimate_cost(),
		"ult_active": false,
		"awakening_stage": _awakening_stage,
		"awakening_burst_left": _sim_burst_left,
		"awakening_multiplier": Catalog.rules().burst_multiplier if _awakening_stage == "burst" else (Catalog.rules().sustain_multiplier if _awakening_stage == "sustain" else 1.0),
		"heat_visible": _weapon_id == "curvature_laser",
		"heat_ratio": _sim_heat,
		"heat_in_critical": _sim_heat >= heat.min_heat and _sim_heat < heat.max_heat,
		"heat_in_perfect": _sim_heat >= heat.perfect_low and _sim_heat <= heat.perfect_high,
		"heat_overheated": false,
		"status_hint": hint,
	}
	_bus.push_hud_state(state)


func _update_status_labels(extra_audio: String = "") -> void:
	if is_instance_valid(_status_lbl):
		_status_lbl.text = "粒子: %d / %d | 活跃节点: %d | 觉醒: %s" % [
			VfxManager.get_active_particle_count(),
			VfxManager.get_max_particle_budget(),
			_director.get_active_effect_count() if is_instance_valid(_director) else 0,
			_awakening_stage,
		]
	if is_instance_valid(_audio_lbl):
		var pool: Dictionary = _sfx.get_pool_summary()
		_audio_lbl.text = (extra_audio if not extra_audio.is_empty() else "最近音效: %s" % String(pool.get("last_tag", "-"))) + " (总计 %d)" % int(pool.get("play_count", 0))


func _process(delta: float) -> void:
	if _sim_active_cd > 0.0:
		_sim_active_cd = maxf(_sim_active_cd - delta, 0.0)
	if _awakening_stage == "burst" and _sim_burst_left > 0.0:
		_sim_burst_left = maxf(_sim_burst_left - delta, 0.0)
		_hud.apply_skill_hud_state(_bus.last_hud_state.merged({"awakening_burst_left": _sim_burst_left}, true))
	_update_status_labels()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8:
				var idx := int(event.keycode - KEY_1)
				var ids := Catalog.weapon_ids()
				if idx < ids.size():
					_select_weapon(ids[idx])
			KEY_Q:
				trigger_skill("active")
			KEY_F:
				trigger_skill("ultimate")
			KEY_P:
				trigger_skill("passive")
			KEY_H:
				if is_instance_valid(_control_panel):
					_control_panel.visible = not _control_panel.visible


func _run_capture_sequence() -> void:
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	await _wait_frames(8)

	# 1-2: 脉冲突击基础 vs 跃升
	set_low_quality(false)
	set_touch_ui(false)
	_select_weapon("pulse_assault")
	_set_all_leaped(false)
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("01_pulse_ult_base_high.png")

	reset_stage_cleanup()
	_select_weapon("pulse_assault")
	_set_all_leaped(true)
	trigger_skill("active")
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("02_pulse_ult_leap_high.png")

	# 3: 光粒狙击 恒星质量点
	reset_stage_cleanup()
	_select_weapon("light_sniper")
	_set_all_leaped(true)
	trigger_skill("active")
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("03_sniper_ult_leap.png")

	# 4-5: 智子散射 万镜杀阵 高/低画质对比 + 红圈预警可读性
	reset_stage_cleanup()
	set_low_quality(false)
	_select_weapon("sophon_scatter")
	_set_all_leaped(true)
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("04_sophon_dome_high.png")

	set_low_quality(true)
	await _wait_frames(4)
	await _save_shot("05_sophon_dome_low.png")

	# 6: 曲率激光 双棱共振腔 + 热量微条 HUD
	reset_stage_cleanup()
	set_low_quality(false)
	_select_weapon("curvature_laser")
	_set_all_leaped(true)
	trigger_skill("active")
	await _wait_frames(5)
	await _save_shot("06_curvature_prism_leap.png")

	# 7: 引力坍缩 奇点吞星
	reset_stage_cleanup()
	_select_weapon("gravity_collapse")
	_set_all_leaped(true)
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("07_gravity_event_horizon.png")

	# 8: 水滴共振 强互作用力齐鸣
	reset_stage_cleanup()
	_select_weapon("droplet_resonance")
	_set_all_leaped(true)
	trigger_skill("active")
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("08_droplet_star_net.png")

	# 9: 浮游哨兵 天基同步网
	reset_stage_cleanup()
	_select_weapon("floating_sentry")
	_set_all_leaped(true)
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("09_sentry_orbital_array.png")

	# 10-11: 二向封锁 绝对零维封锁 高/低画质对比 + 红圈预警可读性
	reset_stage_cleanup()
	set_low_quality(false)
	_select_weapon("dimensional_blockade")
	_set_all_leaped(true)
	trigger_skill("ultimate")
	await _wait_frames(5)
	await _save_shot("10_blockade_foil_high.png")

	set_low_quality(true)
	await _wait_frames(4)
	await _save_shot("11_blockade_foil_low.png")

	# 12-13: 完全觉醒两阶段对比（爆发 ×2.0 vs 持续 ×1.5）
	reset_stage_cleanup()
	set_low_quality(false)
	_select_weapon("pulse_assault")
	trigger_awakening_start()
	await _wait_frames(6)
	await _save_shot("12_awakening_burst.png")

	trigger_awakening_sustain()
	await _wait_frames(5)
	await _save_shot("13_awakening_sustain.png")

	# 14: 技能详情（引力坍缩，核验「终极 · 事件视界」前缀）
	_select_weapon("gravity_collapse")
	_set_all_leaped(false)
	_leaped["active"] = true
	open_skill_detail()
	await _wait_frames(4)
	await _save_shot("14_ui_skill_detail.png")

	# 15-16: 章末跃升三选一 & 二选一（先彻底复位未跃升态并等待过渡终态，杜绝透底串字）
	close_overlays()
	_set_all_leaped(false)
	open_leap_offer(1)
	_leap_overlay.finish_transition()
	_leap_overlay.select_slot("active")
	await _wait_frames(6)
	await _save_shot("15_ui_leap_3choose1.png")

	open_leap_offer(2)
	_leap_overlay.finish_transition()
	_leap_overlay.select_slot("ultimate")
	await _wait_frames(6)
	await _save_shot("16_ui_leap_2choose1.png")

	# 17: 触控 HUD 模式
	close_overlays()
	_control_panel.visible = false
	_select_weapon("floating_sentry")
	_set_all_leaped(true)
	set_touch_ui(true)
	await _wait_frames(4)
	await _save_shot("17_ui_touch_hud.png")

	# 18: 跨场清理验证
	set_touch_ui(false)
	_control_panel.visible = true
	reset_stage_cleanup()
	await _wait_frames(4)
	await _save_shot("18_after_stage_cleanup.png")

	print("SkillPreview capture complete: 18 shots saved to %s" % _capture_dir)
	get_tree().quit(0)


func _wait_frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _save_shot(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var path := _capture_dir.path_join(filename)
		img.save_png(path)
