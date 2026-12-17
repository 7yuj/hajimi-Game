extends Node3D
## V3 主副武器与永久解锁 UI 独立预览实验室（零改正式存档，零冲突独立入口）：
## - 支持按键 1~7 实时切换全部 4 套全新 UI 视图与状态，也支持 -- --capture-dir=<目录> 批量截取 7 张实机验证图
## - 3D 底层实景加载真实第三章甲板、主角、真实第三章敌军与终章 Boss 模型，确保 HUD 叠加可读性可直观核验

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const DualLoadoutPanel := preload("res://scripts/ui/dual_weapon_loadout_panel.gd")
const FirstClearPicker := preload("res://scripts/ui/first_clear_weapon_picker.gd")
const UnlockTasksPanel := preload("res://scripts/ui/weapon_unlock_tasks_panel.gd")
const DualHudWidget := preload("res://scripts/ui/dual_weapon_hud_widget.gd")
const SkillHudBar := preload("res://scripts/ui/skill_hud_bar.gd")
const SkillDetailPanel := preload("res://scripts/ui/skill_detail_panel.gd")
const TouchControlsScript := preload("res://scripts/ui/touch_controls.gd")

const MODE_LABELS := [
	"1 · 双槽整备(5/8)",
	"2 · 新档整备(1/8)",
	"3 · 首通七选一(初始)",
	"4 · 首通七选一(已选)",
	"5 · 六项永久任务",
	"6 · 局内双武器(桌面)",
	"7 · 局内双武器(触控)",
]

var _ui_layer: CanvasLayer
var _modal_center: CenterContainer
var _dim_bg: ColorRect
var _loadout_panel: PanelContainer
var _picker_overlay: Control
var _tasks_panel: PanelContainer
var _detail_dim: ColorRect
var _detail_center: CenterContainer
var _detail_panel: PanelContainer
var _dual_hud: Control
var _skill_hud: Control
var _touch_ui: Control
var _top_bar: PanelContainer
var _status_label: Label
var _current_mode: int = 0
var _capture_dir: String = ""


func _ready() -> void:
	_parse_args()
	_build_3d_backdrop()
	_build_ui()
	_apply_mode(0)
	if not _capture_dir.is_empty():
		call_deferred("_run_batch_capture")


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var s := String(arg)
		if s.begins_with("--capture-dir="):
			_capture_dir = s.substr("--capture-dir=".length()).strip_edges()


func _build_3d_backdrop() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#050a16")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#3a4e73")
	e.ambient_light_energy = 0.9
	env.environment = e
	add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, 28.0, 0.0)
	light.light_energy = 1.45
	add_child(light)

	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 13.6, 15.2)
	cam.rotation_degrees = Vector3(-47.0, 0.0, 0.0)
	cam.fov = 50.0
	add_child(cam)
	cam.current = true

	var deck := ModelLoader.instantiate_glb("res://assets/models/iii04_dimensional_singularity.glb")
	if deck != null:
		add_child(deck)

	var pioneer := ModelLoader.instantiate_glb("res://assets/models/pioneer_rigged.glb")
	if pioneer != null:
		pioneer.position = Vector3(0.0, 0.0, 4.6)
		add_child(pioneer)

	var enemy_specs := [
		["res://assets/models/enemies/EN_Chapter3_DeadlineSentinel.glb", Vector3(0.0, 0.0, -5.2), 1.35],
		["res://assets/models/enemies/EN_Chapter3_NullBulwark.glb", Vector3(-3.6, 0.0, -1.6), 1.0],
		["res://assets/models/enemies/EN_Chapter3_RailCleaver.glb", Vector3(3.6, 0.0, -1.6), 1.0],
	]
	for spec_raw in enemy_specs:
		var spec: Array = spec_raw
		var inst := ModelLoader.instantiate_glb(String(spec[0]))
		if inst != null:
			inst.position = spec[1] as Vector3
			var sc := float(spec[2])
			inst.scale = Vector3.ONE * sc
			add_child(inst)


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	# 局内触控底图 + 技能栏 + 全新副武器 HUD 叠层
	_touch_ui = TouchControlsScript.new()
	_touch_ui.visible = false
	_ui_layer.add_child(_touch_ui)

	var hud_holder := Control.new()
	hud_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(hud_holder)

	_skill_hud = SkillHudBar.new()
	_skill_hud.anchor_left = 0.0
	_skill_hud.anchor_right = 1.0
	_skill_hud.anchor_top = 1.0
	_skill_hud.anchor_bottom = 1.0
	_skill_hud.offset_top = -124.0
	_skill_hud.offset_bottom = -16.0
	hud_holder.add_child(_skill_hud)

	_dual_hud = DualHudWidget.new()
	_dual_hud.swap_weapon_requested.connect(func():
		_set_status("收到意图信号：swap_weapon_requested（主副切枪）")
	)
	hud_holder.add_child(_dual_hud)

	# 居中面板模态容器（双槽整备 / 六项永久任务）
	_dim_bg = ColorRect.new()
	_dim_bg.color = Color(UI.ABYSS, 0.72)
	_dim_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim_bg.visible = false
	_ui_layer.add_child(_dim_bg)

	_modal_center = CenterContainer.new()
	_modal_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_center.visible = false
	_ui_layer.add_child(_modal_center)

	_loadout_panel = DualLoadoutPanel.new()
	_loadout_panel.loadout_changed.connect(func(p: String, s: String):
		_set_status("主副配置变更：主=%s  副=%s" % [Catalog.weapon_display_name(p), Catalog.weapon_display_name(s) if not s.is_empty() else "空"])
	)
	_loadout_panel.skill_detail_requested.connect(_open_skill_detail)
	_loadout_panel.unlock_tasks_requested.connect(func(): _apply_mode(4))
	_loadout_panel.confirm_requested.connect(func(p: String, s: String):
		_set_status("确认出航意图：主=%s  副=%s" % [p, s if not s.is_empty() else "无"])
	)
	_loadout_panel.close_requested.connect(func(): _apply_mode(5))
	_modal_center.add_child(_loadout_panel)

	_tasks_panel = UnlockTasksPanel.new()
	_tasks_panel.claim_task_requested.connect(func(tid: String):
		_set_status("收到领取意图：claim_task_requested(%s)" % tid)
	)
	_tasks_panel.open_weapon_picker_requested.connect(func(): _apply_mode(2))
	_tasks_panel.close_requested.connect(func(): _apply_mode(0))
	_modal_center.add_child(_tasks_panel)

	# 首通七选一独立全屏弹窗
	_picker_overlay = FirstClearPicker.new()
	_picker_overlay.weapon_chosen.connect(func(wid: String):
		_set_status("确认永久解锁意图：weapon_chosen(%s)" % wid)
	)
	_picker_overlay.deferred_requested.connect(func():
		_set_status("玩家点击「稍后再选」，保留待领券")
		_apply_mode(4)
	)
	_picker_overlay.skill_detail_requested.connect(_open_skill_detail)
	_ui_layer.add_child(_picker_overlay)

	# 技能详情查看层
	_detail_dim = ColorRect.new()
	_detail_dim.color = Color(UI.ABYSS, 0.84)
	_detail_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_detail_dim.visible = false
	_ui_layer.add_child(_detail_dim)

	_detail_center = CenterContainer.new()
	_detail_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_detail_center.visible = false
	_ui_layer.add_child(_detail_center)

	_detail_panel = SkillDetailPanel.new()
	_detail_panel.custom_minimum_size = Vector2(980.0, 560.0)
	_detail_panel.close_requested.connect(func():
		_detail_dim.visible = false
		_detail_center.visible = false
	)
	_detail_center.add_child(_detail_panel)

	# 顶部预览切换条（截图模式自动隐藏，互动模式可一键切换 7 种场景）
	_top_bar = PanelContainer.new()
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 10.0
	_top_bar.offset_right = -10.0
	_top_bar.offset_top = 6.0
	_top_bar.offset_bottom = 46.0
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color("#070f1e", 0.90)
	tstyle.border_color = Color(UI.CYAN, 0.45)
	tstyle.set_border_width_all(1)
	tstyle.set_corner_radius_all(3)
	tstyle.set_content_margin_all(5)
	_top_bar.add_theme_stylebox_override("panel", tstyle)
	_ui_layer.add_child(_top_bar)

	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 6)
	_top_bar.add_child(trow)

	for i in MODE_LABELS.size():
		var idx := i
		var b := Chamfer.new()
		b.text = MODE_LABELS[i]
		b.custom_minimum_size = Vector2(138.0, 28.0)
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func(): _apply_mode(idx))
		trow.add_child(b)

	_status_label = Label.new()
	_status_label.text = "按 1-7 切换预览，H 隐藏顶栏"
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.add_theme_color_override("font_color", UI.GOLD)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	trow.add_child(_status_label)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: Key = event.keycode
		if kc >= KEY_1 and kc <= KEY_7:
			_apply_mode(int(kc - KEY_1))
		elif kc == KEY_H:
			_top_bar.visible = not _top_bar.visible


func _open_skill_detail(wid: String) -> void:
	_detail_panel.configure(wid, [], true)
	_detail_dim.visible = true
	_detail_center.visible = true


func _set_status(msg: String) -> void:
	if is_instance_valid(_status_label):
		_status_label.text = msg


func _hide_all() -> void:
	_dim_bg.visible = false
	_modal_center.visible = false
	_loadout_panel.visible = false
	_tasks_panel.visible = false
	_picker_overlay.visible = false
	_detail_dim.visible = false
	_detail_center.visible = false
	_skill_hud.clear_state()
	_dual_hud.clear_state()
	_touch_ui.visible = false
	_touch_ui.clear_skill_state()


func _apply_mode(mode_idx: int) -> void:
	_current_mode = mode_idx
	_hide_all()
	InputRouter.set_touch_preview(mode_idx == 6)
	match mode_idx:
		0:
			# 主副双槽整备（已持有 5 把 + 1 张待领券）
			_dim_bg.visible = true
			_modal_center.visible = true
			_loadout_panel.visible = true
			_loadout_panel.configure({
				"owned_weapons": ["pulse_assault", "floating_sentry", "sophon_scatter", "light_sniper", "curvature_laser"],
				"primary_weapon_id": "pulse_assault",
				"secondary_weapon_id": "floating_sentry",
				"editing_slot": "secondary",
				"pending_weapon_picks": 1,
			})
			_set_status("模式 1：主副双槽整备（5/8 已持有 · 其余 3 把锁态）")
		1:
			# 新档单枪开局（仅持脉冲突击，副槽自动置空）
			_dim_bg.visible = true
			_modal_center.visible = true
			_loadout_panel.visible = true
			_loadout_panel.configure({
				"owned_weapons": ["pulse_assault"],
				"primary_weapon_id": "pulse_assault",
				"secondary_weapon_id": "",
				"editing_slot": "primary",
				"pending_weapon_picks": 0,
			})
			_set_status("模式 2：新档初始态（仅持有脉冲突击 · 副槽允许留空）")
		2:
			# 首通七选一弹窗（初始无预选）
			_picker_overlay.show_picker({
				"mode": "first_clear",
				"unowned_weapons": ["floating_sentry", "sophon_scatter", "light_sniper", "curvature_laser", "gravity_collapse", "droplet_resonance", "dimensional_blockade"],
			})
			_picker_overlay.finish_transition()
			_set_status("模式 3：首通永久七选一（不预选、推荐三把置顶 + 其余四把同屏）")
		3:
			# 首通七选一弹窗（选中智子散射后高亮与实时预览）
			_picker_overlay.show_picker({
				"mode": "first_clear",
				"unowned_weapons": ["floating_sentry", "sophon_scatter", "light_sniper", "curvature_laser", "gravity_collapse", "droplet_resonance", "dimensional_blockade"],
			})
			_picker_overlay.finish_transition()
			_picker_overlay.select_weapon("sophon_scatter")
			_set_status("模式 4：首通永久七选一（已选中智子散射 · 预览三技能）")
		4:
			# 六项永久武器解锁任务面板
			_dim_bg.visible = true
			_modal_center.visible = true
			_tasks_panel.visible = true
			_tasks_panel.configure({
				"owned_weapons": ["pulse_assault", "floating_sentry", "sophon_scatter"],
				"first_clear_completed": true,
				"first_clear_rewarded": true,
				"pending_weapon_picks": 1,
				"claimed_tasks": ["restart_voyage"],
				"stats": {
					"clears_total": 5,
					"final_gold_or_red_clears": 1,
					"engineer_deliveries": 4,
					"engineer_delivery_runs": 3,
					"tech_spent": 46,
					"ch2_cleared_weapons": ["pulse_assault", "floating_sentry"],
				},
			})
			_set_status("模式 5：六项永久解锁任务（已领 1 项 · 可领 1 项 · 三路协同 2/3）")
		5:
			# 局内桌面态主副 HUD（副枪浮游哨兵满能 + 护航 40% 徽章）
			_dual_hud.set_touch_mode_override(0)
			_skill_hud.apply_state({
				"enabled": true,
				"weapon_id": "pulse_assault",
				"leaped_slots": ["active"],
				"passive_stacks": 6,
				"passive_max_stacks": 8,
				"passive_active": true,
				"passive_ratio": 0.75,
				"passive_status": "过载 3.6s",
				"active_cooldown": 0.0,
				"active_max_cooldown": 10.0,
				"active_charges": 1,
				"active_max_charges": 1,
				"active_ready": true,
				"ult_energy": 68.0,
				"ult_cost": 100.0,
				"ult_ready": false,
				"heat_visible": false,
			})
			_dual_hud.apply_state({
				"enabled": true,
				"primary_weapon_id": "pulse_assault",
				"secondary_weapon_id": "floating_sentry",
				"secondary_active_cooldown": 0.0,
				"secondary_active_ready": true,
				"secondary_ult_energy": 100.0,
				"secondary_ult_cost": 100.0,
				"secondary_ult_ready": true,
				"escort_drone_active": true,
				"escort_damage_scale": 0.40,
				"swap_cooldown": 0.0,
				"swap_max_cooldown": 0.8,
			})
			_set_status("模式 6：局内桌面双武器 HUD（副槽独立满能 + 浮游哨兵护航 40%）")
		6:
			# 局内触控态主副 HUD + 独立切枪圆键（零重叠检验）
			_dual_hud.set_touch_mode_override(1)
			_touch_ui.visible = true
			var hud_state := {
				"enabled": true,
				"weapon_id": "curvature_laser",
				"leaped_slots": ["passive", "active"],
				"passive_stacks": 1,
				"passive_max_stacks": 1,
				"passive_active": true,
				"passive_ratio": 0.86,
				"passive_status": "临界热流",
				"active_cooldown": 3.4,
				"active_max_cooldown": 12.0,
				"active_charges": 1,
				"active_max_charges": 2,
				"active_ready": true,
				"ult_energy": 100.0,
				"ult_cost": 100.0,
				"ult_ready": true,
				"heat_visible": true,
				"heat_ratio": 0.86,
				"heat_in_critical": true,
				"heat_in_perfect": true,
				"heat_overheated": false,
			}
			_skill_hud.apply_state(hud_state)
			_touch_ui.apply_skill_hud_state(hud_state)
			_dual_hud.apply_state({
				"enabled": true,
				"primary_weapon_id": "curvature_laser",
				"secondary_weapon_id": "gravity_collapse",
				"secondary_active_cooldown": 2.8,
				"secondary_active_ready": false,
				"secondary_ult_energy": 74.0,
				"secondary_ult_cost": 100.0,
				"secondary_ult_ready": false,
				"summon_label": "奇点留场",
				"summon_remaining": 4.2,
				"swap_cooldown": 0.0,
				"swap_max_cooldown": 0.8,
			})
			_set_status("模式 7：局内触控态（副槽安全上移 + 右侧切枪圆键零重叠）")


func _run_batch_capture() -> void:
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	_top_bar.visible = false
	var shots := [
		[0, "01_dual_loadout_multi.png"],
		[1, "02_dual_loadout_fresh_save.png"],
		[2, "03_first_clear_picker_initial.png"],
		[3, "04_first_clear_picker_selected.png"],
		[4, "05_unlock_tasks_progress.png"],
		[5, "06_hud_dual_desktop.png"],
		[6, "07_hud_dual_touch.png"],
	]
	for item_raw in shots:
		var item: Array = item_raw
		_apply_mode(int(item[0]))
		for _f in 4:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		if img != null:
			var out_path := _capture_dir.path_join(String(item[1]))
			img.save_png(out_path)
			print("CAPTURED: ", out_path)
	get_tree().quit(0)
