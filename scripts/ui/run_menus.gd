extends Control
## 操作入口只发出请求，存档和战斗仍由 Main 与 GameManager 处理。

const Balance = preload("res://scripts/systems/balance_config.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")

signal start_run_requested(seed_value: int, tier: int, weapon_id: String, secondary_weapon_id: String)
signal unlock_tasks_requested(back: Callable)
signal claim_weapon_task_requested(task_id: String, back: Callable)
signal weapon_picker_requested(back: Callable)
signal enter_node_requested(node_id: String)
signal accept_quest_requested(quest_id: String)
signal turn_in_quest_requested(quest_id: String)
signal abandon_quest_requested(quest_id: String)
signal gold_card_chosen(card_id: String)
signal advance_chapter_requested(tier: int)
signal settle_run_requested(won: bool)
signal retreat_requested
signal return_title_requested
signal replay_requested
signal tech_research_requested(branch_id: String)
signal back_to_map_requested
signal field_guide_requested
signal leap_choice_selected(slot: String)

const Map := preload("res://scripts/systems/star_map.gd")
const UI := preload("res://scripts/ui/ui_tokens.gd")
const Chart := preload("res://scripts/ui/expedition_chart.gd")
const Warp := preload("res://scripts/ui/expedition_warp.gd")
const Card := preload("res://scripts/ui/expedition_card.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const GuideCard := preload("res://scripts/ui/field_guide_card.gd")
const SkillDetailPanel := preload("res://scripts/ui/skill_detail_panel.gd")
const LeapChoiceOverlay := preload("res://scripts/ui/leap_choice_overlay.gd")
const DualLoadoutPanel := preload("res://scripts/ui/dual_weapon_loadout_panel.gd")
const WeaponTasks := preload("res://scripts/ui/weapon_unlock_tasks_panel.gd")
const FirstClearPicker := preload("res://scripts/ui/first_clear_weapon_picker.gd")
const Preferences := preload("res://scripts/systems/player_preferences.gd")
const Graphics := preload("res://scripts/systems/graphics_settings.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const SPACE := preload("res://assets/ui/title/deep_space.jpg")
const ENGINEER_PORTRAIT := preload("res://scenes/ui/curvature_engineer_portrait.tscn")
const ROMAN := ["I", "II", "III"]
const TIER_NAMES := ["白", "绿", "金", "红"]
const TIER_COLORS := [Color("#dce4f5"), Color("#6bf0b4"), Color("#f2d94d"), Color("#ff737c")]
const CARD_EFFECTS := {
	"shield_on_kill": "击杀回复最大护盾的 %s%%",
	"dash_cooldown_reduction": "冲刺冷却 −%s%%",
	"environment_damage_multiplier": "机关对敌伤害 +%s%%",
	"damage_bonus": "伤害 +%s%%",
	"crit_chance_bonus": "暴击率 +%s%%",
	"max_health_bonus": "最大生命 +%s",
	"max_shield_bonus": "最大护盾 +%s",
	"move_speed_bonus": "移动速度 +%s%%",
	"critical_chain": "暴击连锁伤害倍率 +%s%%",
	"fire_rate_bonus": "射速 +%s%%",
	"pierce_bonus": "贯穿目标 +%s",
	"charge_speed_bonus": "蓄力速度 +%s%%",
	"pellet_bonus": "弹丸数量 +%s",
	"knockback_bonus": "额外击退 +%s%%",
	"beam_range_bonus": "光束射程 +%s",
	"heat_damage_bonus": "热量伤害 +%s%%",
	"singularity_echo": "坍缩回响伤害倍率 +%s%%",
	"pull_radius_bonus": "牵引半径 +%s",
	"bounce_bonus": "弹射次数 +%s",
	"bounce_retention_bonus": "弹射保留伤害 +%s%%",
	"drone_bonus": "哨兵数量 +%s",
	"drone_rate_bonus": "哨兵射速 +%s%%",
	"wave_width_bonus": "震波宽度 +%s",
	"trap_seconds_bonus": "陷阱时长 +%s 秒",
}

var _safe: MarginContainer
var _center: CenterContainer
var _panel: PanelContainer
var _title: Label
var _body: VBoxContainer
var _header: VBoxContainer
var _scroll: ScrollContainer
var _footer_box: VBoxContainer
var _warp: Control
var _reveal: Tween
var _cards: Array[Button] = []
var _card_confirm: Button
var _skip: Button
var _selected_card := ""
var _selected_weapon: String = Balance.unlocks.initial_weapon
var _secondary_weapon := ""
var _weapon_picker: Control
var _leap_overlay: Control
var _seed_value := 20261205
var _selected_tier := 0
var _mode := ""
var _extent := Vector2(960, 550)
var _return_action: Callable
var _requested_focus: Control
var _warp_key := ""
var allow_headless_first_run_guide := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := TextureRect.new()
	background.texture = SPACE
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(UI.ABYSS, 0.42)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_safe = MarginContainer.new()
	add_child(_safe)
	_safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center = CenterContainer.new()
	_safe.add_child(_center)
	_panel = PanelContainer.new()
	if OS.has_feature("mobile"):
		_panel.add_theme_stylebox_override("panel", _panel_style(20, 12))
	_center.add_child(_panel)
	_header = VBoxContainer.new()
	_header.add_theme_constant_override("separation", 8 if OS.has_feature("mobile") else 10)
	_panel.add_child(_header)
	_title = _label("", 26 if OS.has_feature("mobile") else 30, UI.TEXT, true)
	_header.add_child(_title)
	_rule(_header)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_header.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 11)
	_scroll.add_child(_body)
	_footer_box = VBoxContainer.new()
	_footer_box.add_theme_constant_override("separation", 6 if OS.has_feature("mobile") else 8)
	_footer_box.visible = false
	_header.add_child(_footer_box)
	resized.connect(_layout)
	_layout()


func _panel_style(pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.05490, 0.08627, 0.14902, 0.970)
	s.border_color = Color(0.36078, 0.90196, 1.00000, 0.300)
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


func _layout() -> void:
	var usable := InputRouter.get_safe_viewport_rect(size)
	var mobile := OS.has_feature("mobile")
	var margin_x := 16 if mobile else 24
	var margin_y := 10 if mobile else 18
	_safe.add_theme_constant_override("margin_left", margin_x + ceili(usable.position.x))
	_safe.add_theme_constant_override("margin_right", margin_x + ceili(size.x - usable.end.x))
	_safe.add_theme_constant_override("margin_top", margin_y + ceili(usable.position.y))
	_safe.add_theme_constant_override("margin_bottom", margin_y + ceili(size.y - usable.end.y))
	_panel.custom_minimum_size = _extent.min(usable.size - Vector2(margin_x * 2, margin_y * 2)).max(Vector2.ZERO)


func _screen(mode: String, title: String, extent: Vector2, note: String = "", bottom: bool = false) -> void:
	visible = true
	_close_overlays()
	if is_instance_valid(_warp):
		_warp.skip()
	if _reveal != null:
		_reveal.kill()
		_reveal = null
	_cards.clear()
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	if is_instance_valid(_footer_box):
		for child in _footer_box.get_children():
			_footer_box.remove_child(child)
			child.queue_free()
		_footer_box.visible = false
	_body.add_theme_constant_override("separation", 11)
	_requested_focus = null
	_mode = mode
	_return_action = Callable()
	_extent = extent
	_title.text = title
	_title.add_theme_color_override("font_color", UI.TEXT)
	_center.size_flags_vertical = Control.SIZE_SHRINK_END if bottom else Control.SIZE_EXPAND_FILL
	_layout()
	_scroll.scroll_vertical = 0
	if not note.is_empty():
		_body.add_child(_label(note, 15, UI.SECONDARY, false, true))


func _label(value: String, points: int, ink: Color = UI.TEXT, bold := false, wrap := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", UI.font_size(points))
	label.add_theme_color_override("font_color", ink)
	if bold:
		label.add_theme_font_override("font", BOLD)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _rule(parent: Container, ink: Color = Color(UI.CYAN, 0.24)) -> ColorRect:
	var bar := ColorRect.new()
	bar.color = ink
	bar.custom_minimum_size.y = 1.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar


func _row(parent: Container, gap: int = 12) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row


func _stretch(parent: Container) -> void:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spacer)


func _footer_row(gap: int = 12, with_rule: bool = true) -> HBoxContainer:
	_footer_box.visible = true
	if with_rule:
		_rule(_footer_box)
	return _row(_footer_box, gap)


func _button(parent: Container, value: String, action: Callable, width: float = 140, danger := false) -> Button:
	var button := Chamfer.new()
	button.text = value
	button.danger = danger
	button.custom_minimum_size = Vector2(width, UI.MODAL_TOUCH_HEIGHT if OS.has_feature("mobile") else 44.0)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _block(parent: Container, width: float = 0.0) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.custom_minimum_size.x = width
	frame.add_theme_stylebox_override("panel", _panel_style(14, 10))
	parent.add_child(frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	frame.add_child(column)
	return column


func _grab(button: Control) -> void:
	_requested_focus = button
	_restore_focus.call_deferred(weakref(button))


func _restore_focus(target: WeakRef) -> void:
	if target == null:
		return
	var button := target.get_ref() as Control
	if not is_instance_valid(_warp) and not is_instance_valid(_weapon_picker) and not is_instance_valid(_leap_overlay) and _panel.focus_behavior_recursive != Control.FOCUS_BEHAVIOR_DISABLED and is_instance_valid(button) and button.is_inside_tree() and button.is_visible_in_tree():
		button.grab_focus()


func _unlock_tasks_badge_count() -> int:
	if not is_instance_valid(SaveManager) or not SaveManager.has_method("weapon_unlock_snapshot"):
		return 0
	var snap: Dictionary = SaveManager.weapon_unlock_snapshot()
	var owned: Array = snap.get("owned_weapons", [])
	if owned.size() >= Balance.BRANCHES.size():
		return 0
	var count := maxi(int(snap.get("pending_weapon_picks", 0)), 0)
	if bool(snap.get("first_clear_completed", false)):
		for row in snap.get("tasks", []):
			if bool(row.get("completed", false)) and not bool(row.get("claimed", false)):
				count += 1
	return count


func _make_unlock_tasks_button(parent: Container, back: Callable, base_width: float) -> Button:
	var badge := _unlock_tasks_badge_count()
	var label := "解锁任务 · 可领%d" % badge if badge > 0 else "解锁任务"
	var width := maxf(base_width, 152.0) if badge > 0 else base_width
	var btn := _button(parent, label, func(): unlock_tasks_requested.emit(back), width)
	btn.name = "OpenWeaponTasks"
	if badge > 0 and btn is Chamfer:
		var c := btn as Chamfer
		c.accent = UI.GOLD
		c.highlighted = true
		c.add_theme_color_override("font_color", UI.GOLD.lerp(Color.WHITE, 0.25))
	return btn


func _set_panel_interaction_locked(locked: bool) -> void:
	if not is_instance_valid(_panel):
		return
	if locked:
		_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	elif not is_instance_valid(_warp) and not is_instance_valid(_weapon_picker) and not is_instance_valid(_leap_overlay):
		_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED


func _close_overlays() -> void:
	close_weapon_picker()
	if is_instance_valid(_leap_overlay):
		if _leap_overlay.get_parent() != null:
			_leap_overlay.get_parent().remove_child(_leap_overlay)
		_leap_overlay.queue_free()
		_leap_overlay = null
	_set_panel_interaction_locked(false)


func show_prep_screen(choices: Array[Dictionary], meta: Dictionary, content: Resource, seed_value: int = 20261205, note: String = "") -> void:
	var mobile := OS.has_feature("mobile")
	_screen("prep", "开局整备", Vector2(1280, 696) if mobile else Vector2(1180, 684), note)
	_body.add_theme_constant_override("separation", 5 if mobile else 6)
	if _seed_value != seed_value:
		_selected_tier = 0
	_seed_value = seed_value
	var back := func(): show_prep_screen(choices, SaveManager.meta_data, content, _seed_value, "")
	var loadout := DualLoadoutPanel.new()
	loadout.name = "DualWeaponLoadoutPanel"
	_body.add_child(loadout)
	loadout.configure({
		"owned_weapons": meta.owned_weapons,
		"primary_weapon_id": _selected_weapon,
		"secondary_weapon_id": _secondary_weapon,
		"pending_weapon_picks": meta.pending_weapon_picks,
		"show_footer_actions": false,
		"embedded": true,
	})
	var draft := loadout.get_loadout()
	_selected_weapon = draft.primary_weapon_id
	_secondary_weapon = draft.secondary_weapon_id
	loadout.loadout_changed.connect(func(primary_id: String, secondary_id: String):
		_selected_weapon = primary_id
		_secondary_weapon = secondary_id)
	loadout.unlock_tasks_requested.connect(func(): unlock_tasks_requested.emit(back))
	loadout.weapon_picker_requested.connect(func(): weapon_picker_requested.emit(back))
	loadout.skill_detail_requested.connect(func(id: String): show_skill_details(id, back))

	_body.add_child(_label("选择第 I 章星图品质    ·    文明威胁 Lv.%d" % Balance.threat_level(meta["tech_spent"]), 16, UI.CYAN, true))
	var tiers := _row(_body)
	var group := ButtonGroup.new()
	for choice in choices:
		var tier := int(choice.get("tier", 0))
		var option := Button.new()
		option.toggle_mode = true
		option.button_group = group
		option.button_pressed = tier == _selected_tier
		option.custom_minimum_size.y = UI.MODAL_TOUCH_HEIGHT if OS.has_feature("mobile") else 42.0
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.text = _tier_description(choice)
		option.pressed.connect(func(): _selected_tier = tier)
		tiers.add_child(option)
	var actions := _footer_row(10 if mobile else 12, true)
	_return_action = func(): return_title_requested.emit()
	var home := _button(actions, "返回主菜单", _return_action, 145)
	home.name = "PrepHome"
	var tech := _button(actions, "科技树 · 可用 %d 点" % int(meta.get("tech_points", 0)), func(): tech_research_requested.emit(_selected_weapon), 184)
	tech.name = "OpenResearch"
	var skill_btn := _button(actions, "技能详情", func():
		var id: String = _secondary_weapon if loadout.get_loadout().editing_slot == "secondary" and not _secondary_weapon.is_empty() else _selected_weapon
		show_skill_details(id, back), 106)
	skill_btn.name = "OpenSkillDetail"
	var guide := _button(actions, "战场说明", func(): field_guide_requested.emit(), 126)
	guide.name = "OpenFieldGuide"
	_make_unlock_tasks_button(actions, back, 106)
	_stretch(actions)
	var launch := _button(actions, "确认出发", func():
		if not Preferences.field_guide_seen and (DisplayServer.get_name() != "headless" or allow_headless_first_run_guide):
			show_field_guide(func():
				Preferences.field_guide_seen = true
				var save_err := Preferences.save()
				if save_err != OK:
					push_warning("Unable to save field guide preference: %s" % error_string(save_err))
				start_run_requested.emit(_seed_value, _selected_tier, _selected_weapon, _secondary_weapon)
			, true, back)
		else:
			start_run_requested.emit(_seed_value, _selected_tier, _selected_weapon, _secondary_weapon)
	, 170)
	launch.name = "ConfirmDeparture"
	if launch is Chamfer:
		var lc := launch as Chamfer
		lc.accent = UI.CYAN
		lc.highlighted = true
		lc.add_theme_color_override("font_color", Color.WHITE)
	var focus := loadout.get_weapon_button(_selected_weapon)
	_grab(focus if focus != null else launch)


func show_field_guide(on_continue: Callable, is_first_time: bool = false, on_back: Callable = Callable()) -> void:
	var mobile := OS.has_feature("mobile")
	var heading := "战场信号与机关说明"
	_screen("guide", heading, Vector2(1320, 694) if mobile else Vector2(1224, 672))
	_body.add_theme_constant_override("separation", 7 if mobile else 9)
	_panel.self_modulate = Color(1.0, 1.0, 1.0, 1.0)

	# 顶栏副标题与色标语义胶囊
	var banner := _row(_body, 8)
	var sub_txt := "首次出航简报 · 5 秒速读场景机关与战斗信号（之后不再自动弹出，整备页与星图可随时重看）" if is_first_time else "舰载战术图鉴 · 场景机关、敌人前摇与战斗色标速查"
	banner.add_child(_label(sub_txt, 13, UI.SECONDARY, false))
	_stretch(banner)

	for pill_def in [
		{"text": "冷 / 紫红 · 有利场域", "col": Color("#C4478F")},
		{"text": "红 / 橙 · 必须躲避", "col": UI.RED},
		{"text": "金橙 · 精英 / 暴击", "col": UI.AMBER},
	]:
		var pill := PanelContainer.new()
		var pcol: Color = pill_def["col"]
		var pstyle := StyleBoxFlat.new()
		pstyle.bg_color = Color(pcol, 0.14)
		pstyle.border_color = Color(pcol, 0.65)
		pstyle.set_border_width_all(1)
		pstyle.set_corner_radius_all(3)
		pstyle.content_margin_left = 8
		pstyle.content_margin_right = 8
		pstyle.content_margin_top = 2
		pstyle.content_margin_bottom = 2
		pill.add_theme_stylebox_override("panel", pstyle)
		pill.add_child(_label(String(pill_def["text"]), 12, pcol.lerp(UI.TEXT, 0.3), true))
		banner.add_child(pill)

	# 三栏实机图文战术卡
	var cards_row := _row(_body, 12)
	cards_row.name = "GuideCards"
	cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var card_hazards := GuideCard.new()
	cards_row.add_child(card_hazards)
	card_hazards.setup(
		"01", "环境机关与场域", "HAZARDS", Color("#C4478F"),
		"res://assets/ui/guide/guide_hazards.jpg",
		"实机 · 耀斑 / 失稳轨道 / 低光速黑域 / 重力波",
		[
			{"color": UI.MINT, "name": "安全锚区", "tag": "安全点", "desc": "出生保护圈，耀斑与失稳轨道不会落入圈内。"},
			{"color": Color("#FF5920"), "name": "太阳耀斑", "tag": "必躲 · 可诱敌", "desc": "1.5s 后爆发灼烧，同时高额杀伤圈内小怪。"},
			{"color": UI.RED, "name": "失稳轨道", "tag": "必躲 · 强击退", "desc": "红圈+准星，1.1s 后坠击轰炸并强力击退。"},
			{"color": Color("#C4478F"), "name": "低光速黑域", "tag": "有利场域", "desc": "圈内小怪与敌弹减速 80%（Boss 最高 40%）。"},
			{"color": Color("#AD47FF"), "name": "重力波", "tag": "顺向冲刺加速", "desc": "击退并打断非 Boss 前摇；顺向冲刺穿过可加速。"},
		]
	)

	var card_read := GuideCard.new()
	cards_row.add_child(card_read)
	card_read.setup(
		"02", "敌人前摇与轮廓", "READABILITY", UI.RED,
		"res://assets/ui/guide/guide_readability.jpg",
		"实机 · 接触阴影 / 轮廓光 / 扇形前摇 / Boss 填充预警",
		[
			{"color": UI.RED, "name": "扇形红条 / 枪口红点", "tag": "攻击前摇", "desc": "攻击前亮起，可预判走位或重力波打断（非 Boss）。"},
			{"color": UI.RED, "name": "Boss 外推填充红条", "tag": "终段闪烁", "desc": "红条向外填满即发射，最后 0.15s 高亮闪烁。"},
			{"color": UI.CYAN, "name": "青色轮廓 / 头顶环", "tag": "锁定标记", "desc": "浮游哨兵锁定目标，哨兵将优先集火该单位。"},
			{"color": UI.AMBER, "name": "金橙轮廓 / 词缀环", "tag": "高危单位", "desc": "仅精英与 Boss 常开轮廓与词缀环，普怪不开。"},
		]
	)

	var card_vfx := GuideCard.new()
	cards_row.add_child(card_vfx)
	card_vfx.setup(
		"03", "战斗反馈与武器特效", "COMBAT VFX", UI.CYAN,
		"res://assets/ui/guide/guide_combat.jpg",
		"实机 · 连锁电弧 / 降维力场 / 闪白 / 伤害数字 / 换弹环",
		[
			{"color": UI.AMBER, "name": "伤害数字与闪白", "tag": "暴击顿帧", "desc": "冷白为普攻，金橙大字为暴击并触发顿帧震屏。"},
			{"color": UI.CYAN, "name": "脚下青环 / 青边溶解", "tag": "换弹与击杀", "desc": "脚下青环显示换弹进度，击杀触发 3D 溶解。"},
			{"color": Color("#BFE0FF"), "name": "降维网格 / 奇点紫环", "tag": "武器控场", "desc": "二向网格减速敌人，奇点球先聚怪再终爆。"},
			{"color": UI.GOLD, "name": "低画质模式保障", "tag": "预警 100% 保留", "desc": "低画质仅关阴影与次要粒子，预警轮廓全保留。"},
		]
	)

	var actions := _footer_row(12, true)
	if is_first_time:
		var back_cb := on_back if on_back.is_valid() else on_continue
		_return_action = back_cb
		var back_btn := _button(actions, "返回整备", back_cb, 145)
		back_btn.name = "GuideBack"
		_stretch(actions)
		actions.add_child(_label("首次出航后自动记住，不再重复弹出", 13, UI.MUTED))
		var go_btn := _button(actions, "已知晓，确认出发", on_continue, 196)
		go_btn.name = "GuideContinue"
		_grab(go_btn)
	else:
		_return_action = on_continue
		actions.add_child(_label("提示：战斗中随时可点击右上角「画质」按钮切换高 / 低画质档", 13, UI.SECONDARY))
		_stretch(actions)
		var close_btn := _button(actions, "返回", on_continue, 150)
		close_btn.name = "GuideContinue"
		(close_btn as Chamfer).accent = UI.CYAN
		_grab(close_btn)
	_modal_in(8.0)


func show_star_map(run: Dictionary, weapon_label: String, weapon_display_name: String = "", note: String = "") -> void:
	var map: Dictionary = run["maps"].back()
	var chapter := int(map["chapter"])
	var mobile := OS.has_feature("mobile")
	_screen("map", "星图导航 · 第 %s 章" % ROMAN[chapter - 1], Vector2(1240, 676) if mobile else Vector2(1180, 646), note)
	_body.add_theme_constant_override("separation", 8 if mobile else 10)
	var tier: int = map["tier"]
	var stats := _row(_body)
	var region := _label(String(map.get("region_name", "")), 23, UI.CYAN, true)
	stats.add_child(region)
	stats.add_child(_label("%s品星图  ·  威胁 Lv.%d" % [map["tier_name"], run["threat_level"]], 15, TIER_COLORS[tier], true))
	_stretch(stats)
	stats.add_child(_label("%s  %s   ·   有效清关 %d   ·   科技点 %d" % [
		weapon_display_name, weapon_label, run.get("effective_clears", 0), run.get("earned_tech_points", 0)
	], 15, UI.SECONDARY))

	var active_tasks := _task_summary(run, map)
	var chart := Chart.new()
	var row := _row(_body, 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(chart)
	var info := _block(row, 316 if mobile else 296)
	info.add_child(_label("航路详情", 18, UI.CYAN, true))
	var node_title := _label("", 22, UI.TEXT, true)
	info.add_child(node_title)
	var explanation := _label("", 14, UI.SECONDARY, false, true)
	info.add_child(explanation)
	var launch := _button(info, "进入节点", func(): enter_node_requested.emit(String(chart._selected)), 0)
	launch.name = "ConfirmNavigation"
	_rule(info)
	info.add_child(_label("环境机关　%s" % _format_affixes(map.get("affixes", [])), 14, UI.SECONDARY, false, true))
	info.add_child(_label("敌方词缀　%s" % _format_affixes(map.get("enemy_affixes", [])), 14, UI.SECONDARY, false, true))
	info.add_child(_label(active_tasks["progress"], 14, UI.CYAN, false, true))

	var nodes: Dictionary = map["nodes"]
	var cleared: Array = run.get("cleared_nodes", [])
	chart.load_chart(map, cleared, active_tasks["samples"])
	var update_detail := func(id: String):
		chart.select(id)
		var kind: String = nodes[id]["kind"]
		var reachable := GameManager.can_enter_node(id)
		node_title.text = Chart.label_for(id, kind)
		var status := "已清理" if id in cleared else ("可进入" if reachable else "未解锁")
		explanation.text = "%s · %s" % [status, Chart.DETAILS.get(kind, "")]
		launch.disabled = not reachable or kind == Map.START
		launch.text = "进入节点" if not launch.disabled else status
	chart.node_selected.connect(update_detail)
	var focus := Map.START
	for id: String in nodes:
		if id != Map.START and id not in cleared and GameManager.can_enter_node(id):
			focus = id
			break
	update_detail.call(focus)
	chart.select(focus, true)

	var actions := _footer_row(10 if mobile else 12, true)
	_button(actions, "返回主菜单", func(): return_title_requested.emit(), 145)
	var research := _button(actions, "科技树", func(): tech_research_requested.emit(String(run["weapon_id"])), 112)
	research.name = "OpenResearch"
	var map_skills := _button(actions, "技能详情", func():
		show_skill_details(String(run["weapon_id"]), func(): show_star_map(run, weapon_label, weapon_display_name, note), run.get("skills", {}).get("leaps", []), String(run.get("secondary_weapon_id", ""))), 120)
	map_skills.name = "OpenSkillDetail"
	var map_guide := _button(actions, "战场说明", func(): field_guide_requested.emit(), 126)
	map_guide.name = "OpenFieldGuide"
	_make_unlock_tasks_button(actions, func(): show_star_map(run, weapon_label, weapon_display_name, note), 112)
	_stretch(actions)
	var retreat := _button(actions, "提前返航", show_retreat_confirmation, 155)
	retreat.name = "RequestRetreat"


func _task_summary(run: Dictionary, map: Dictionary) -> Dictionary:
	var samples := {}
	var lines: Array[String] = []
	var states: Dictionary = run.get("quest_states", {})
	for id: String in map.get("quests", {}):
		var state: Dictionary = states.get(id, {})
		if state.get("status") != "accepted":
			continue
		var quest: Dictionary = map["quests"][id]
		var gathered: Array = state.get("materials", [])
		for material in quest["materials"]:
			if material not in gathered:
				samples[material] = true
		lines.append("曲率样本 %d / %d" % [gathered.size(), quest["materials"].size()])
	return {"samples": samples, "progress": "暂无进行中的支线" if lines.is_empty() else "\n".join(lines)}


func show_npc_dialog(quest_id: String, quest_data: Dictionary, state: Dictionary, is_turn_in: bool) -> void:
	_screen("npc", "通讯 · 曲率工程师", Vector2(865, 492 if OS.has_feature("mobile") else 460), "", true)
	var need: int = quest_data.get("materials", []).size()
	var have: int = state.get("materials", []).size()
	var status: String = state.get("status", "")
	var line := "我需要 %d 份曲率样本校准跃迁设备。接取后，星图会标出样本所在的战斗节点。" % need
	if is_turn_in:
		line = "样本齐了，把它们交给我吧。" if need <= have else "还差 %d 份曲率样本，星图标出的节点可以回访。" % (need - have)
	if status == "completed":
		line = "样本已经入库。本航段的曲率校准完成。"
	elif status == "abandoned":
		line = "这次样本调查已经结束。"
	var channel := _row(_body, 24)
	channel.add_child(ENGINEER_PORTRAIT.instantiate())
	var dialogue := VBoxContainer.new()
	dialogue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialogue.alignment = BoxContainer.ALIGNMENT_CENTER
	dialogue.add_theme_constant_override("separation", 14)
	channel.add_child(dialogue)
	dialogue.add_child(_label(line, 21, UI.TEXT, false, true))
	dialogue.add_child(_label("已采集 %d / %d" % [have, need], 15, UI.CYAN, true))
	_progress(dialogue, need, have)
	var actions := _row(_body)
	var back := _button(actions, "返回星图", func(): back_to_map_requested.emit())
	_return_action = func(): back_to_map_requested.emit()
	if is_turn_in and status == "accepted":
		_button(actions, "放弃支线", _confirm_abandon_quest.bind(quest_id, quest_data, state))
	_stretch(actions)
	var focus := back
	if not is_turn_in and status.is_empty():
		focus = _button(actions, "接取任务", func(): accept_quest_requested.emit(quest_id))
	elif is_turn_in and status == "accepted" and have >= need:
		focus = _button(actions, "交付样本", func(): turn_in_quest_requested.emit(quest_id), 155)
	_modal_in(12.0)
	_grab(focus)


func _confirm_abandon_quest(quest_id: String, quest_data: Dictionary, state: Dictionary) -> void:
	_screen("abandon_quest", "放弃曲率样本支线", Vector2(730, 226))
	_body.add_child(_label("放弃后，本次远征无法再交付这项支线的样本或领取奖励。", 20, UI.TEXT, false, true))
	var actions := _row(_body)
	_return_action = show_npc_dialog.bind(quest_id, quest_data, state, true)
	var cancel := _button(actions, "继续支线", _return_action, 156)
	_stretch(actions)
	_button(actions, "确认放弃", func(): abandon_quest_requested.emit(quest_id), 156, true)
	_modal_in()
	_grab(cancel)


func show_quest_receipt(samples: int, points: int, gold: bool) -> void:
	_screen("quest_receipt", "曲率样本已入库", Vector2(720, 268), "", true)
	_body.add_child(_label("已交付 %d 份曲率样本" % samples, 19, UI.CYAN, true))
	var progress := _progress(_body, samples, 0)
	var receipt := "获得金卡奖励" if gold else "支线已完成"
	if points > 0:
		receipt += "   ·   +%d 科技点" % points
	var reward := _label(receipt, 23, UI.GOLD if gold else UI.MINT, true)
	reward.modulate.a = 0
	_body.add_child(reward)
	var tween := reward.create_tween()
	tween.tween_property(progress, "value", float(samples), 0.30)
	tween.tween_property(reward, "modulate:a", 1.0, 0.14)
	var continue_action := func(): back_to_map_requested.emit()
	_return_action = continue_action
	_grab(_button(_row(_body), "继续领奖" if gold else "返回星图", continue_action, 160))


func _progress(parent: Container, maximum: int, current: int) -> ProgressBar:
	var progress := ProgressBar.new()
	progress.max_value = max(1, maximum)
	progress.value = current
	progress.show_percentage = false
	progress.custom_minimum_size.y = 10
	parent.add_child(progress)
	return progress


func show_skill_details(weapon_id: String, on_close: Callable, leaped_slots: Array = [], secondary_weapon_id: String = "") -> void:
	_screen("skill_detail", "武器技能详情", Vector2(1180, 668))
	var panel := SkillDetailPanel.new()
	panel.name = "SkillDetailPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var has_secondary := not secondary_weapon_id.is_empty() and secondary_weapon_id != weapon_id
	if has_secondary:
		var tabs := _row(_body, 10)
		tabs.name = "SkillDetailSlotTabs"
		var p_btn := Chamfer.new()
		p_btn.name = "SkillDetailPrimaryTab"
		p_btn.toggle_mode = true
		p_btn.text = "主槽 · %s" % SkillDetailPanel.Catalog.weapon_display_name(weapon_id)
		p_btn.accent = UI.CYAN
		p_btn.custom_minimum_size = Vector2(210.0, 36.0)
		var s_btn := Chamfer.new()
		s_btn.name = "SkillDetailSecondaryTab"
		s_btn.toggle_mode = true
		s_btn.text = "副槽 · %s" % SkillDetailPanel.Catalog.weapon_display_name(secondary_weapon_id)
		s_btn.accent = UI.MINT
		s_btn.custom_minimum_size = Vector2(210.0, 36.0)
		var sync_tabs := func(active_id: String):
			var is_p := active_id == weapon_id
			p_btn.set_pressed_no_signal(is_p)
			p_btn.highlighted = is_p
			p_btn.add_theme_color_override("font_color", Color.WHITE if is_p else UI.SECONDARY)
			s_btn.set_pressed_no_signal(not is_p)
			s_btn.highlighted = not is_p
			s_btn.add_theme_color_override("font_color", Color.WHITE if not is_p else UI.SECONDARY)
			panel.configure(active_id, leaped_slots, true, true)
		p_btn.pressed.connect(func(): sync_tabs.call(weapon_id))
		s_btn.pressed.connect(func(): sync_tabs.call(secondary_weapon_id))
		tabs.add_child(p_btn)
		tabs.add_child(s_btn)
		tabs.add_child(_label("本局跃升槽位已同步作用于主副双槽", 13, UI.SECONDARY))
		_body.add_child(panel)
		sync_tabs.call(weapon_id)
	else:
		_body.add_child(panel)
		panel.configure(weapon_id, leaped_slots, true, true)
	panel.close_requested.connect(func():
		if on_close.is_valid():
			on_close.call()
	)
	_return_action = on_close
	var close_btn := panel.get_close_button()
	if close_btn != null:
		_grab(close_btn)
	_modal_in(8.0)


func show_leap_choices(weapon_id: String, available_slots: Array, chapter: int = 1, on_selected: Callable = Callable(), allow_cancel: bool = false, secondary_weapon_id: String = "", error_note: String = "") -> Control:
	if is_instance_valid(_leap_overlay):
		if _leap_overlay.get_parent() != null:
			_leap_overlay.get_parent().remove_child(_leap_overlay)
		_leap_overlay.queue_free()
		_leap_overlay = null
	var overlay := LeapChoiceOverlay.new()
	overlay.name = "LeapChoiceOverlay"
	_leap_overlay = overlay
	add_child(overlay)
	_set_panel_interaction_locked(true)
	overlay.show_offer(weapon_id, available_slots, chapter, allow_cancel, secondary_weapon_id, error_note)
	overlay.leap_selected.connect(func(slot: String):
		if _leap_overlay == overlay:
			_leap_overlay = null
		if is_instance_valid(overlay):
			overlay.queue_free()
		_set_panel_interaction_locked(false)
		leap_choice_selected.emit(slot)
		if on_selected.is_valid():
			on_selected.call(slot)
	)
	overlay.cancelled.connect(func():
		if _leap_overlay == overlay:
			_leap_overlay = null
		if is_instance_valid(overlay):
			overlay.queue_free()
		_set_panel_interaction_locked(false)
	)
	return overlay


func show_boss_warning(pending: Array[String], on_confirm: Callable, on_abandon: Callable = Callable()) -> void:
	_screen("boss", "进入 Boss 战前提醒", Vector2(875, 350))
	_title.add_theme_color_override("font_color", Color("#ff737c"))
	var scan := _rule(_body, Color(UI.RED, 0.54))
	scan.scale.x = 0.0
	scan.create_tween().tween_property(scan, "scale:x", 1.0, 0.30)
	_body.add_child(_label("最后一个战斗节点。前往下一章后，本章支线将无法继续。", 19, UI.TEXT, false, true))
	for id: String in pending:
		var quest_name := id
		for quest in GameManager.content.npc_quests:
			if quest.id == id:
				quest_name = "%s · 曲率样本" % quest.npc_name
				break
		_body.add_child(_label("未完成　%s" % quest_name, 16, UI.SECONDARY))
	var actions := _row(_body)
	_return_action = func(): back_to_map_requested.emit()
	var back := _button(actions, "返回星图继续支线", _return_action, 202)
	_stretch(actions)
	if on_abandon.is_valid():
		_button(actions, "放弃支线并进入", on_abandon, 182, true)
	_button(actions, "直接进入 Boss 战", on_confirm, 182, true)
	_modal_in()
	_grab(back)


func show_gold_card_choices(choices: Array, content: Resource, note: String = "") -> void:
	_screen("gold", "金卡三选一", Vector2(990, 560), note)
	_selected_card = ""
	var previous: Array = GameManager.get_run_state().get("selected_cards", [])
	var layout := _row(_body, 22)
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	for id: String in choices:
		for definition in content.gold_cards:
			if definition.id != id:
				continue
			var card := Card.new()
			card.name = "Card_" + id
			card.card_id = id
			card.card_title = definition.display_name
			card.category = "● 通用强化" if definition.weapon_id.is_empty() else "◆ %s专属" % _weapon_name(content, definition.weapon_id)
			card.effect = _format_card_effect(definition.effect_id, definition.magnitude)
			var count := previous.count(id)
			card.capped = definition.max_copies > 0 and count >= definition.max_copies
			card.copies = ("已满 · " if card.capped else "已持有 ") + "%d/%d" % [count, definition.max_copies] if definition.max_copies > 0 else "已持有 %d" % count
			card.pressed.connect(_select_card.bind(id))
			layout.add_child(card)
			_cards.append(card)
			break
	var footer := _row(_body)
	_stretch(footer)
	_card_confirm = _button(footer, "确认强化", _confirm_card, 190)
	_card_confirm.name = "ConfirmCard"
	_card_confirm.disabled = true
	_stretch(footer)
	_skip = _button(_row(_body), "跳过揭示", _finish_reveal, 124)
	_skip.name = "SkipReveal"
	_grab(_skip)
	_reveal = create_tween().set_parallel()
	for index in range(_cards.size()):
		var card := _cards[index]
		card.stage_arrival(0.0)
		_reveal.tween_method(card.stage_arrival, 0.0, 1.0, 0.40).set_delay(0.15 + index * 0.04).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_reveal.finished.connect(_reveal_card_fronts)


func _reveal_card_fronts() -> void:
	var arrival := _reveal
	# Start the hold after the complete card backs have had a frame to draw.
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	await get_tree().process_frame
	if _reveal != arrival:
		return
	_reveal = create_tween().set_parallel()
	for index in range(_cards.size()):
		var card := _cards[index]
		var delay := index * 0.12
		_reveal.tween_method(card.stage_flip, 0.0, 1.0, 0.35).set_delay(0.32 + delay)
		if not Graphics.low_quality:
			_reveal.tween_property(card, "modulate", Color(1.15, 1.08, 0.85), 0.14).set_delay(0.94)
			_reveal.tween_property(card, "modulate", Color.WHITE, 0.23).set_delay(1.08)
	_reveal.tween_callback(_finish_reveal).set_delay(1.34)


func _finish_reveal() -> void:
	if _reveal == null:
		return
	_reveal.kill()
	_reveal = null
	_skip.hide()
	var first: Button
	for card in _cards:
		card.modulate = Color.WHITE
		card.finish_reveal()
		if first == null and not card.disabled:
			first = card
	if first != null:
		_grab(first)


func _select_card(id: String) -> void:
	if _reveal != null:
		return
	_selected_card = id
	for card in _cards:
		card.set_selected(card.card_id == id)
	_card_confirm.disabled = false


func _confirm_card() -> void:
	if _selected_card.is_empty() or _card_confirm.disabled:
		return
	_card_confirm.disabled = true
	gold_card_chosen.emit(_selected_card)


func show_chapter_transition(options: Array[int], chapter: int, note: String = "") -> void:
	_screen("chapter", "第 %s 章 · 航段已清理" % ROMAN[chapter - 1], Vector2(955, 445), note)
	_body.add_child(_label("选择下一章的星图品质", 22, UI.CYAN, true))
	var current: Dictionary = GameManager.get_run_state()["maps"].back()
	_body.add_child(_label("本章已获 %d 科技点。可保持品质或提高一档。" % Rewards.chapter_points(current["tier"]), 15, UI.SECONDARY))
	var row := _row(_body)
	var first: Button
	for tier in range(TIER_NAMES.size()):
		var profile = GameManager.content.map_qualities[tier]
		var allowed := tier in options
		var value := "%s品星图\n生命 %d%%  ·  过章 +%d 点\n机关 %d  ·  词缀 %d" % [
			TIER_NAMES[tier], profile.enemy_strength_percent, Rewards.chapter_points(tier),
			profile.simultaneous_hazards, profile.elite_affix_count
		]
		if allowed and chapter == Map.ELITE_COUNTS.size() - 1:
			value += "\n全通另 +%d 点" % Rewards.completion_points([current, {"tier": tier}])
		if not allowed:
			value += "\n未开放"
		elif tier == int(current.get("tier", 0)):
			value += "\n维持当前品质"
		var button := Button.new()
		button.custom_minimum_size = Vector2(180, 151)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.text = value
		button.disabled = not allowed
		button.add_theme_color_override("font_color", TIER_COLORS[tier])
		button.pressed.connect(func(): advance_chapter_requested.emit(tier))
		row.add_child(button)
		if allowed and first == null:
			first = button
	var actions := _row(_body)
	var retreat := _button(actions, "提前返航", show_retreat_confirmation, 155)
	retreat.name = "RequestRetreat"
	_grab(first if first != null else retreat)
	var key := "%s:%d" % [GameManager.get_run_state().get("id"), chapter]
	if _warp_key != key:
		_warp_key = key
		play_warp("第 %s 章 Boss 已击败" % ROMAN[chapter - 1], "下一航段已开放", 1.0, true)


func show_retreat_confirmation() -> void:
	_screen("retreat", "提前返航", Vector2(730, 310))
	_body.add_child(_label("提前返航将结算当前科技点，并结束本次远征。确定返航吗？", 20, UI.TEXT, false, true))
	var actions := _row(_body)
	_return_action = func(): back_to_map_requested.emit()
	var cancel := _button(actions, "取消，继续远征", _return_action, 176)
	cancel.name = "CancelRetreat"
	_stretch(actions)
	var confirm := _button(actions, "确认返航", func(): retreat_requested.emit(), 156, true)
	confirm.name = "ConfirmRetreat"
	_modal_in()
	_grab(cancel)


func show_settlement(kind: String, summary: Dictionary) -> void:
	var mobile := OS.has_feature("mobile")
	_screen("result", kind, Vector2(1060, 468) if mobile else Vector2(980, 415))
	var row := _row(_body)
	var cells := [
		["远征用时", summary["time"]], ["本章推进", summary["progress"]],
		["获得科技点", str(summary["points"])], ["完成支线", str(summary["quests"])],
	]
	var points: Label
	for index in range(cells.size()):
		var data: Array = cells[index]
		var box := _block(row, 190)
		(box.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(_label(data[0], 15, UI.SECONDARY))
		var value := _label(data[1], 31 if index == 2 else (19 if index == 1 else 22), UI.AMBER if index == 2 else UI.TEXT, true, true)
		box.add_child(value)
		box.get_parent().modulate.a = 0.0
		var tween := value.create_tween()
		tween.tween_property(box.get_parent(), "modulate:a", 1.0, 0.24).set_delay(index * 0.15)
		if index == 2:
			points = value
	if points != null:
		points.text = "0"
		var count_up := points.create_tween()
		count_up.tween_method(func(v: float): points.text = str(roundi(v)), 0.0, float(summary["points"]), 0.40).set_delay(0.30)
	_body.add_child(_label("%s  ·  累计有效清关 %d" % [summary["weapon"], summary["clears"]], 16, UI.SECONDARY))
	var actions := _footer_row(12, true)
	_button(actions, "再来一局", func(): replay_requested.emit(), 154)
	_make_unlock_tasks_button(actions, func(): show_settlement(kind, summary), 125)
	_stretch(actions)
	var home := _button(actions, "返回主菜单", func(): return_title_requested.emit(), 182)
	home.name = "SettlementHome"
	_grab(home)


func show_weapon_tasks(snapshot: Dictionary, back: Callable, note: String = "") -> void:
	_screen("weapon_tasks", "永久武器解锁", Vector2(1180, 680), note)
	var panel := WeaponTasks.new()
	panel.name = "WeaponUnlockTasksPanel"
	_body.add_child(panel)
	var embedded_snap := snapshot.duplicate(true)
	embedded_snap["embedded"] = true
	panel.configure(embedded_snap)
	panel.claim_task_requested.connect(func(id: String): claim_weapon_task_requested.emit(id, back))
	panel.open_weapon_picker_requested.connect(func():
		weapon_picker_requested.emit(func(): show_weapon_tasks(SaveManager.weapon_unlock_snapshot(), back)))
	panel.close_requested.connect(back)
	_return_action = back
	var focus_btn := panel.get_preferred_focus_button()
	if focus_btn != null:
		_grab(focus_btn)


func show_weapon_picker(unowned: Array, first: bool, note: String = "") -> Control:
	close_weapon_picker()
	_weapon_picker = FirstClearPicker.new()
	_weapon_picker.name = "FirstClearWeaponPicker"
	add_child(_weapon_picker)
	_set_panel_interaction_locked(true)
	var options := {
		"mode": "first_clear" if first else "task_reward",
		"unowned_weapons": unowned,
		"recommended_weapons": Balance.unlocks.recommended_weapons,
	}
	if not note.is_empty():
		options.subtitle = note
	_weapon_picker.show_picker(options)
	return _weapon_picker


func close_weapon_picker() -> void:
	if is_instance_valid(_weapon_picker):
		remove_child(_weapon_picker)
		_weapon_picker.queue_free()
		_weapon_picker = null
	_set_panel_interaction_locked(false)


func show_settlement_error(won: bool, error: String, retreat: bool = false) -> void:
	_screen("settlement_error", "存档结算写入失败（进度未丢失）", Vector2(800, 330))
	_body.add_child(_label("当前远征仍可恢复。写入错误：%s" % error, 17, UI.SECONDARY, false, true))
	var actions := _row(_body)
	if retreat:
		_button(actions, "返回星图", func(): back_to_map_requested.emit())
	var retry := _button(actions, "重试结算", func():
		if retreat:
			retreat_requested.emit()
		else:
			settle_run_requested.emit(won)
	)
	_grab(retry)


func play_warp(chapter_title: String, destination: String, duration: float, notice: bool = false) -> void:
	var focused := _requested_focus if is_instance_valid(_requested_focus) else get_viewport().gui_get_focus_owner()
	var focus: WeakRef = weakref(focused)
	_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	var effect := Warp.new()
	_warp = effect
	effect.chapter_title = chapter_title
	effect.destination = destination
	effect.duration = duration
	effect.notice = notice
	effect.finished.connect(func():
		_warp = null
		_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
		_restore_focus.call_deferred(focus)
	)
	add_child(effect)


func _modal_in(lift: float = 0.0) -> void:
	_body.modulate.a = 0.0
	var tween := _body.create_tween()
	tween.tween_property(_body, "modulate:a", 1.0, 0.20)
	if lift > 0.0:
		_body.position.y = lift
		tween.parallel().tween_property(_body, "position:y", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _input(event: InputEvent) -> void:
	if visible and _reveal != null and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventScreenTouch):
		if event.is_pressed() and not event.is_echo():
			get_viewport().set_input_as_handled()
			_finish_reveal()


func _unhandled_input(event: InputEvent) -> void:
	if visible and is_instance_valid(_weapon_picker) and _weapon_picker.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_weapon_picker.defer_selection()
		return
	if visible and _return_action.is_valid() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_return_action.call()


func _tier_description(choice: Dictionary) -> String:
	return "%s品星图   ·   机关 %d\n生命 %d%%   过章 +%d 点" % [
		choice["tier_name"], choice["simultaneous_hazards"], choice["enemy_strength_percent"], Rewards.chapter_points(choice["tier"])
	]


func _format_affixes(ids: Array) -> String:
	const LABELS := {
		"solar_flare": "太阳耀斑", "gravity_wave": "引力波震荡", "dark_domain": "低光速黑域",
		"unstable_orbit": "失稳轨道", "reinforced": "重装强化", "accelerated": "超速推进",
		"overcharged": "过载弹幕", "phase_guard": "相位护盾", "void_tempered": "虚空抗性",
	}
	var names: Array[String] = []
	for id: String in ids:
		names.append(String(LABELS.get(id, id)))
	return "无" if names.is_empty() else "、".join(names)


func _weapon_name(content: Resource, id: String) -> String:
	for weapon in content.weapons:
		if weapon.id == id:
			return weapon.display_name
	return id


func _format_card_effect(effect_id: String, magnitude: float) -> String:
	var pattern: String = CARD_EFFECTS.get(effect_id, "")
	if pattern.is_empty():
		return "获得强化"
	var amount := magnitude * (100.0 if pattern.contains("%%") else 1.0)
	return pattern % String.num(amount, 2).trim_suffix(".0")
