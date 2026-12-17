extends PanelContainer
## V3 主副双槽武器整备与锁定选择面板（纯 UI 表现与意图组件）：
## - 支持主槽 / 副槽双武器装配、一键互换、清空副槽（新档仅持脉冲突击时自动置空）
## - 未持有武器清晰显示锁态并引导至解锁任务，绝不直接改写 SaveManager 或战斗状态
## - 所有名称、配色与技能摘要实时读取 SkillVfxCatalog / Balance.skills

signal loadout_changed(primary_id: String, secondary_id: String)
signal skill_detail_requested(weapon_id: String)
signal unlock_tasks_requested
signal weapon_picker_requested
signal confirm_requested(primary_id: String, secondary_id: String)
signal close_requested

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const Balance := preload("res://scripts/systems/balance_config.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")

var _owned_weapons: Array[String] = []
var _primary_id: String = "pulse_assault"
var _secondary_id: String = ""
var _editing_slot: String = "primary" # "primary" | "secondary"
var _pending_picks: int = 0
var _show_footer_actions: bool = true
var _embedded: bool = false
var _frame: Control
var _pad: MarginContainer
var _root_box: VBoxContainer
var _weapon_buttons: Dictionary = {}
var _slot_cards: Dictionary = {}
var _confirm_btn: Button
var _swap_btn: Button
var _clear_secondary_btn: Button


func _ready() -> void:
	add_theme_stylebox_override("panel", EMPTY)
	custom_minimum_size = Vector2(1060.0, 590.0)

	_frame = Control.new()
	_frame.show_behind_parent = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.draw.connect(_draw_panel_frame)

	_pad = MarginContainer.new()
	var m := 14 if OS.has_feature("mobile") else 18
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_pad.add_theme_constant_override(side, m)
	add_child(_pad)

	_root_box = VBoxContainer.new()
	_root_box.add_theme_constant_override("separation", 10)
	_pad.add_child(_root_box)
	resized.connect(func():
		if is_instance_valid(_frame):
			_frame.queue_redraw()
	)


func configure(state: Dictionary) -> void:
	var all_ids: Array[String] = Catalog.weapon_ids()
	_owned_weapons.clear()
	var raw_owned: Variant = state.get("owned_weapons", all_ids)
	if raw_owned is Array:
		for item in raw_owned:
			var wid := String(item)
			if wid in all_ids and wid not in _owned_weapons:
				_owned_weapons.append(wid)
	if _owned_weapons.is_empty():
		_owned_weapons.append("pulse_assault")

	var req_primary := String(state.get("primary_weapon_id", _owned_weapons[0]))
	if req_primary not in _owned_weapons:
		req_primary = _owned_weapons[0]
	_primary_id = req_primary

	var req_secondary := String(state.get("secondary_weapon_id", ""))
	if req_secondary == _primary_id or req_secondary not in _owned_weapons or _owned_weapons.size() <= 1:
		req_secondary = ""
	_secondary_id = req_secondary

	_pending_picks = maxi(int(state.get("pending_weapon_picks", 0)), 0)
	_show_footer_actions = bool(state.get("show_footer_actions", true))
	_embedded = bool(state.get("embedded", false))
	_apply_layout_mode()
	var req_slot := String(state.get("editing_slot", _editing_slot))
	if req_slot == "secondary" and _owned_weapons.size() > 1:
		_editing_slot = "secondary"
	else:
		_editing_slot = "primary"

	_rebuild()
	if is_instance_valid(_frame):
		_frame.queue_redraw()


func _apply_layout_mode() -> void:
	if _embedded:
		custom_minimum_size = Vector2(960.0, 0.0)
	else:
		custom_minimum_size = Vector2(1060.0, 590.0)
	if is_instance_valid(_frame):
		_frame.visible = not _embedded
	if is_instance_valid(_pad):
		var m := 2 if _embedded else (14 if OS.has_feature("mobile") else 18)
		for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
			_pad.add_theme_constant_override(side, m)
	if is_instance_valid(_root_box):
		_root_box.add_theme_constant_override("separation", 6 if _embedded else 10)


func get_loadout() -> Dictionary:
	return {
		"primary_weapon_id": _primary_id,
		"secondary_weapon_id": _secondary_id,
		"editing_slot": _editing_slot,
		"owned_count": _owned_weapons.size(),
	}


func set_editing_slot(slot: String) -> void:
	if slot != "primary" and slot != "secondary":
		return
	if slot == "secondary" and _owned_weapons.size() <= 1:
		return
	_editing_slot = slot
	_rebuild()


func select_weapon(weapon_id: String) -> void:
	if weapon_id not in _owned_weapons:
		unlock_tasks_requested.emit()
		return
	if _editing_slot == "primary":
		if weapon_id == _primary_id:
			return
		if weapon_id == _secondary_id:
			var prev_primary := _primary_id
			_primary_id = weapon_id
			_secondary_id = prev_primary
		else:
			_primary_id = weapon_id
	else:
		if weapon_id == _secondary_id:
			return
		if weapon_id == _primary_id:
			if not _secondary_id.is_empty():
				var prev_sec := _secondary_id
				_secondary_id = _primary_id
				_primary_id = prev_sec
			else:
				return
		else:
			_secondary_id = weapon_id
	_rebuild()
	loadout_changed.emit(_primary_id, _secondary_id)


func swap_slots() -> void:
	if _secondary_id.is_empty():
		return
	var tmp := _primary_id
	_primary_id = _secondary_id
	_secondary_id = tmp
	_rebuild()
	loadout_changed.emit(_primary_id, _secondary_id)


func clear_secondary() -> void:
	if _secondary_id.is_empty():
		return
	_secondary_id = ""
	if _editing_slot == "secondary":
		_editing_slot = "primary"
	_rebuild()
	loadout_changed.emit(_primary_id, _secondary_id)


func get_weapon_button(weapon_id: String) -> Button:
	return _weapon_buttons.get(weapon_id, null) as Button


func _rebuild() -> void:
	if _root_box == null:
		return
	for child in _root_box.get_children():
		_root_box.remove_child(child)
		child.queue_free()
	_weapon_buttons.clear()
	_slot_cards.clear()

	# 顶部标题与双槽控制
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_root_box.add_child(head)

	head.add_child(_pill("军械双槽整备", UI.CYAN, true))
	head.add_child(_label("主副武器自由搭配 · 单局动态切换", 14, UI.SECONDARY))
	var hsp := Control.new()
	hsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hsp)

	head.add_child(_pill("已持有 %d / 8" % _owned_weapons.size(), UI.MINT if _owned_weapons.size() >= 8 else UI.GOLD, false))
	if _pending_picks > 0:
		var pick_btn := Chamfer.new()
		pick_btn.name = "PendingPickBannerBtn"
		pick_btn.text = "待领自选武器 ×%d" % _pending_picks
		pick_btn.accent = UI.GOLD
		pick_btn.custom_minimum_size = Vector2(168.0, 28.0 if _embedded else 34.0)
		pick_btn.pressed.connect(func():
			if weapon_picker_requested.get_connections().size() > 0:
				weapon_picker_requested.emit()
			else:
				unlock_tasks_requested.emit()
		)
		head.add_child(pick_btn)

	# 主槽 / 副槽并排展示栏
	var slots_row := HBoxContainer.new()
	slots_row.name = "DualSlotSummaryRow"
	slots_row.add_theme_constant_override("separation", 10 if _embedded else 12)
	_root_box.add_child(slots_row)

	slots_row.add_child(_build_slot_summary("primary", _primary_id))

	var mid_ctrl := VBoxContainer.new()
	mid_ctrl.alignment = BoxContainer.ALIGNMENT_CENTER
	mid_ctrl.add_theme_constant_override("separation", 4 if _embedded else 6)
	mid_ctrl.custom_minimum_size.x = 112.0
	slots_row.add_child(mid_ctrl)

	_swap_btn = Chamfer.new()
	_swap_btn.name = "SwapDualSlotsBtn"
	_swap_btn.text = "⇄ 互换主副"
	_swap_btn.accent = UI.CYAN
	_swap_btn.disabled = _secondary_id.is_empty()
	_swap_btn.custom_minimum_size = Vector2(110.0, 32.0 if _embedded else 38.0)
	_swap_btn.pressed.connect(swap_slots)
	mid_ctrl.add_child(_swap_btn)

	_clear_secondary_btn = Chamfer.new()
	_clear_secondary_btn.name = "ClearSecondarySlotBtn"
	_clear_secondary_btn.text = "清空副槽"
	_clear_secondary_btn.accent = UI.AMBER
	_clear_secondary_btn.disabled = _secondary_id.is_empty()
	_clear_secondary_btn.custom_minimum_size = Vector2(110.0, 28.0 if _embedded else 34.0)
	_clear_secondary_btn.pressed.connect(clear_secondary)
	mid_ctrl.add_child(_clear_secondary_btn)

	slots_row.add_child(_build_slot_summary("secondary", _secondary_id))

	var divider := ColorRect.new()
	divider.color = Color(UI.CYAN, 0.24)
	divider.custom_minimum_size.y = 1.0
	_root_box.add_child(divider)

	# 槽位编辑提示条
	var guide_row := HBoxContainer.new()
	guide_row.add_theme_constant_override("separation", 8)
	_root_box.add_child(guide_row)
	var target_txt := "主武器槽" if _editing_slot == "primary" else "副武器槽"
	var target_col := UI.CYAN if _editing_slot == "primary" else UI.MINT
	guide_row.add_child(_pill("当前配置：%s" % target_txt, target_col, true))
	var tip_str := "点击下方已持有武器装入【%s】；点击另一槽已装武器将自动互换；未持有武器可先查看解锁任务或前往科技树预研。" % target_txt
	if _owned_weapons.size() <= 1:
		tip_str = "新档初始持有脉冲突击，副槽当前允许留空。首通三章即可触发「永久七选一」解锁第二把武器！"
	var tip_lbl := _label(tip_str, 12, UI.SECONDARY, false, true)
	tip_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_row.add_child(tip_lbl)

	# 4×2 八武器军械矩阵
	var grid := GridContainer.new()
	grid.name = "DualWeaponGrid"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8 if _embedded else 10)
	grid.add_theme_constant_override("v_separation", 6 if _embedded else 10)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_box.add_child(grid)

	for wid in Catalog.weapon_ids():
		var card := _build_weapon_tile(wid)
		grid.add_child(card)
		_weapon_buttons[wid] = card

	# 底部主副机制一句话摘要
	var rule_bar := PanelContainer.new()
	var rstyle := StyleBoxFlat.new()
	rstyle.bg_color = Color("#0c1424", 0.90)
	rstyle.border_color = Color(UI.CYAN, 0.25)
	rstyle.set_border_width_all(1)
	rstyle.set_corner_radius_all(3)
	rstyle.set_content_margin_all(4 if _embedded else 7)
	rule_bar.add_theme_stylebox_override("panel", rstyle)
	_root_box.add_child(rule_bar)
	var tuning: Dictionary = Balance.skills.dual_weapon
	var rule_lbl := _label(
		"主副规则：TAB / 1、2 / 滚轮切枪（%ss 冷却） · 独立主动和终极能量 · 共享升品与跃升 · 专属金卡各自生效 · 限时召唤留场 · 浮游离场护航 %d%%" % [String.num(tuning.swap_cooldown, 2), roundi(tuning.escort_drone_damage_scale * 100.0)],
		11 if _embedded else 12, UI.TEXT.lerp(UI.SECONDARY, 0.28), false, true
	)
	rule_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule_bar.add_child(rule_lbl)

	# 底部操作行
	if _show_footer_actions:
		var foot := HBoxContainer.new()
		foot.add_theme_constant_override("separation", 10)
		_root_box.add_child(foot)

		var tasks_btn := Chamfer.new()
		tasks_btn.name = "OpenUnlockTasksBtn"
		tasks_btn.text = "解锁任务 (%d/8)" % _owned_weapons.size()
		tasks_btn.accent = UI.GOLD
		tasks_btn.custom_minimum_size = Vector2(158.0, 42.0)
		tasks_btn.pressed.connect(func(): unlock_tasks_requested.emit())
		foot.add_child(tasks_btn)

		var p_detail := Chamfer.new()
		p_detail.name = "PrimarySkillDetailBtn"
		p_detail.text = "主武器技能"
		p_detail.accent = Catalog.primary_color(_primary_id)
		p_detail.custom_minimum_size = Vector2(126.0, 42.0)
		p_detail.pressed.connect(func(): skill_detail_requested.emit(_primary_id))
		foot.add_child(p_detail)

		var s_detail := Chamfer.new()
		s_detail.name = "SecondarySkillDetailBtn"
		s_detail.text = "副武器技能"
		s_detail.accent = Catalog.primary_color(_secondary_id) if not _secondary_id.is_empty() else UI.MUTED
		s_detail.disabled = _secondary_id.is_empty()
		s_detail.custom_minimum_size = Vector2(126.0, 42.0)
		s_detail.pressed.connect(func():
			if not _secondary_id.is_empty():
				skill_detail_requested.emit(_secondary_id)
		)
		foot.add_child(s_detail)

		var fsp := Control.new()
		fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(fsp)

		var close_btn := Chamfer.new()
		close_btn.name = "CloseLoadoutBtn"
		close_btn.text = "返回"
		close_btn.custom_minimum_size = Vector2(110.0, 42.0)
		close_btn.pressed.connect(func(): close_requested.emit())
		foot.add_child(close_btn)

		_confirm_btn = Chamfer.new()
		_confirm_btn.name = "ConfirmLoadoutBtn"
		_confirm_btn.text = "确认出航配置"
		_confirm_btn.accent = UI.CYAN
		_confirm_btn.custom_minimum_size = Vector2(174.0, 42.0)
		_confirm_btn.pressed.connect(func(): confirm_requested.emit(_primary_id, _secondary_id))
		foot.add_child(_confirm_btn)


func _build_slot_summary(slot_key: String, wid: String) -> PanelContainer:
	var is_primary := slot_key == "primary"
	var is_editing := _editing_slot == slot_key
	var slot_accent := UI.CYAN if is_primary else UI.MINT
	var has_weapon := not wid.is_empty()
	var w_col := Catalog.primary_color(wid) if has_weapon else UI.MUTED

	var card := PanelContainer.new()
	card.name = "PrimarySlotCard" if is_primary else "SecondarySlotCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0.0, 72.0 if _embedded else 96.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#101b30", 0.96) if is_editing else Color("#0a1222", 0.90)
	style.border_color = slot_accent if is_editing else Color(w_col, 0.45 if has_weapon else 0.25)
	style.set_border_width_all(2 if is_editing else 1)
	style.border_width_left = 4
	style.set_corner_radius_all(3)
	style.set_content_margin_all(6 if _embedded else 10)
	card.add_theme_stylebox_override("panel", style)
	_slot_cards[slot_key] = card

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2 if _embedded else 5)
	card.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vbox.add_child(top)

	top.add_child(_pill("主武器槽" if is_primary else "副武器槽", slot_accent, true))
	if is_editing:
		top.add_child(_pill("正在配置", UI.GOLD, false))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)

	var edit_btn := Chamfer.new()
	edit_btn.name = "EditPrimarySlotBtn" if is_primary else "EditSecondarySlotBtn"
	edit_btn.text = "配置中" if is_editing else "选此槽"
	edit_btn.accent = slot_accent
	edit_btn.disabled = is_editing or (not is_primary and _owned_weapons.size() <= 1)
	edit_btn.custom_minimum_size = Vector2(78.0, 28.0)
	edit_btn.pressed.connect(func(): set_editing_slot(slot_key))
	top.add_child(edit_btn)

	if has_weapon:
		var pal := Catalog.palette(wid)
		var mid := HBoxContainer.new()
		mid.add_theme_constant_override("separation", 8)
		vbox.add_child(mid)
		mid.add_child(_label("%s  %s" % [String(pal.get("glyph", "◈")), Catalog.weapon_display_name(wid)], 18, w_col, true))
		var role_lbl := _label(Catalog.weapon_role(wid), 13, UI.SECONDARY)
		role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid.add_child(role_lbl)

		var sk_txt := "主动：%s (%ss)  ·  终极：%s" % [
			Catalog.raw_skill_name(wid, "active", false),
			Catalog._num(Catalog.active_cooldown(wid)),
			Catalog.raw_skill_name(wid, "ultimate", false)
		]
		var sk_lbl := _label(sk_txt, 12, UI.TEXT.lerp(UI.SECONDARY, 0.35), false, true)
		sk_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(sk_lbl)
	else:
		var empty_title := _label("◇  副武器槽留空（允许单武器出航）", 16, UI.MUTED, true)
		vbox.add_child(empty_title)
		var empty_hint := "持有 ≥2 把武器时可在此装配副武器；当前可专注单枪开荒。" if _owned_weapons.size() <= 1 else "点右上「选此槽」后在下方挑选第二把武器作为副槽。"
		var hint_lbl := _label(empty_hint, 12, UI.SECONDARY, false, true)
		hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(hint_lbl)

	return card


func _build_weapon_tile(wid: String) -> Button:
	var owned: bool = wid in _owned_weapons
	var is_primary: bool = wid == _primary_id
	var is_secondary: bool = wid == _secondary_id
	var w_col := Catalog.primary_color(wid)
	var pal := Catalog.palette(wid)

	var btn := Button.new()
	btn.name = "WeaponTile_%s" % wid
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(215.0, 94.0) if _embedded else Vector2(228.0, 120.0)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var border := UI.CYAN if is_primary else (UI.MINT if is_secondary else (Color(w_col, 0.42) if owned else Color(UI.MUTED, 0.30)))
	var bg := Color("#122138", 0.96) if (is_primary or is_secondary) else (Color("#0b1426", 0.92) if owned else Color("#080d18", 0.78))
	var normal := _tile_style(bg, border, 2 if (is_primary or is_secondary) else 1, 4 if (is_primary or is_secondary) else 2)
	var hover := _tile_style(bg.lightened(0.08), UI.GOLD if not owned else w_col, 2, 4)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.pressed.connect(func(): select_weapon(wid))

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 8.0 if _embedded else 10.0
	box.offset_right = -8.0 if _embedded else -10.0
	box.offset_top = 5.0 if _embedded else 8.0
	box.offset_bottom = -8.0 if _embedded else -8.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2 if _embedded else 4)
	btn.add_child(box)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)

	var name_col := w_col if owned else Color("#A4B8D4")
	var title_lbl := _label("%s %s" % [String(pal.get("glyph", "◈")), Catalog.weapon_display_name(wid)], 15, name_col, true)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(title_lbl)

	if is_primary:
		top.add_child(_pill("主槽", UI.CYAN, true))
	elif is_secondary:
		top.add_child(_pill("副槽", UI.MINT, true))
	elif not owned:
		top.add_child(_pill("未持有", Color("#8FA4C2"), false))
	else:
		top.add_child(_pill("可用", w_col, false))

	var role_lbl := _label(Catalog.weapon_role(wid), 12, UI.SECONDARY if owned else Color("#8EA3BF"), false, true)
	role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(role_lbl)

	var skill_line := "被动 %s · 主动 %s" % [
		Catalog.raw_skill_name(wid, "passive", false),
		Catalog.raw_skill_name(wid, "active", false),
	]
	var sk_lbl := _label(skill_line, 11, UI.TEXT.lerp(UI.SECONDARY, 0.35) if owned else Color("#8398B6"), false, true)
	sk_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sk_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sk_lbl)

	var vsp := Control.new()
	vsp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(vsp)

	var action_txt := ""
	var action_col := UI.SECONDARY
	if not owned:
		action_txt = "🔒 未解锁 · 点击查看解锁任务"
		action_col = Color("#E8AE60")
	elif is_primary:
		action_txt = "已装入主武器槽" if _editing_slot == "primary" else "点击与副武器互换"
		action_col = UI.CYAN
	elif is_secondary:
		action_txt = "已装入副武器槽" if _editing_slot == "secondary" else "点击与主武器互换"
		action_col = UI.MINT
	else:
		action_txt = "点击装入主武器槽" if _editing_slot == "primary" else "点击装入副武器槽"
		action_col = w_col.lerp(UI.TEXT, 0.30)

	var foot_lbl := _label(action_txt, 11, action_col, true)
	foot_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(foot_lbl)
	return btn


func _tile_style(bg: Color, border: Color, bw: int, left_w: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.border_width_left = left_w
	s.set_corner_radius_all(3)
	return s


func _draw_panel_frame() -> void:
	var w := size.x - 1.0
	var h := size.y - 1.0
	if w <= 24.0 or h <= 24.0:
		return
	var cut := 14.0
	var corners := PackedVector2Array([
		Vector2(0.5, 0.5), Vector2(w - cut, 0.5), Vector2(w, cut + 0.5),
		Vector2(w, h), Vector2(cut + 0.5, h), Vector2(0.5, h - cut),
	])
	_frame.draw_colored_polygon(corners, Color("#070e1c", 0.98))
	corners.append(corners[0])
	_frame.draw_polyline(corners, Color(UI.CYAN, 0.65), 1.6, true)
	_frame.draw_line(Vector2(1.0, 2.0), Vector2(minf(280.0, w * 0.4), 2.0), UI.CYAN, 3.0, true)


func _pill(text: String, col: Color, filled: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(col, 0.22 if filled else 0.10)
	s.border_color = Color(col, 0.78 if filled else 0.45)
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	var lbl := _label(text, 12, col.lerp(Color.WHITE, 0.22) if filled else col, filled)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lbl)
	return p


func _label(text: String, pt: int, col: Color, bold: bool = false, wrap: bool = false) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", pt)
	lbl.add_theme_color_override("font_color", col)
	if bold and BOLD != null:
		lbl.add_theme_font_override("font", BOLD)
	if wrap:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl
