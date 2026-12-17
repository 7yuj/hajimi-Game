extends Control
## V3 首通永久七选一 / 任务自选武器领取弹窗（纯表现与意图组件）：
## - 严格落实 V3 正式版定稿第 1 节：
##   1) 默认不预选、不随机，确认按钮在玩家明确选中前保持禁用
##   2) 首通优先展示 浮游哨兵（边走边打）、智子散射（近身反击）、光粒狙击（远程爆发）
##   3) 同屏展示全部其余未拥有武器，全部可选；支持「稍后再选」不丢失待领券
## - 点击确认仅发出 weapon_chosen(weapon_id: String)，由外部 SaveManager 原子写盘

signal weapon_chosen(weapon_id: String)
signal deferred_requested
signal skill_detail_requested(weapon_id: String)

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

const DEFAULT_RECOMMENDED_ORDER := ["floating_sentry", "sophon_scatter", "light_sniper"]
const RECOMMENDED_TAGS := {
	"floating_sentry": "推荐 · 边走边打",
	"sophon_scatter": "推荐 · 近身反击",
	"light_sniper": "推荐 · 远程爆发",
}
const COMPACT_SKILL_SUMMARIES := {
	"pulse_assault": {
		"passive": "连续命中触发5秒过载提速，并周期弹射电弧清场。",
		"active": "90°扇形推开敌人并施加感电，普攻持续连锁跳电。",
		"ultimate": "展开6秒轨道电暴高频劈落电弧，单体目标可吃满。",
	},
	"light_sniper": {
		"passive": "满蓄命中弱点增伤20%，穿透多敌可加速蓄力并回能。",
		"active": "后滑脱身并留下折射锚，穿锚射出双束折射打击。",
		"ultimate": "锁轴发射相对论光粒留下燃烧裂痕，并斩杀低血目标。",
	},
	"sophon_scatter": {
		"passive": "近距多粒命中叠加临时护盾，击退撞击触发额外失衡。",
		"active": "扇形冲压抹除常规敌弹并推开，下发收束贯穿爆发。",
		"ultimate": "展开7秒智子穹顶减速敌弹与出手，散射触壁回弹。",
	},
	"curvature_laser": {
		"passive": "75%+临界热量增伤回盾，80%～95%完美泄热后提速。",
		"active": "架设曲率棱镜照射分光，独敌可合流打出持续高伤。",
		"ultimate": "5秒锁满热不停机，主束加宽贯穿并留下灼烧航迹。",
	},
	"gravity_collapse": {
		"passive": "吸入越多终爆越强，敌人抵抗牵引额外反噬并叠易伤。",
		"active": "主动引爆现有奇点或投掷引力井，爆点间产生撕裂。",
		"ultimate": "展开6秒事件视界吞噬敌弹强化终爆，聚怪爆发兼备。",
	},
	"droplet_resonance": {
		"passive": "每次弹射提速加暴击，完成3次弹射返还弹药与能量。",
		"active": "放置镜面信标吸附弹道，为单体 Boss 构造折返路线。",
		"ultimate": "派出4枚自治水滴高频穿刺，独敌自动转为星形围攻。",
	},
	"floating_sentry": {
		"passive": "主标记连续集火叠层提速破防，击杀自动跳标续火。",
		"active": "编队扇形齐射并开启3秒近防拦截敌方常规弹幕。",
		"ultimate": "召唤3台重型单元集火主标并扫射外围，强化常驻哨兵。",
	},
	"dimensional_blockade": {
		"passive": "二维区内叠印记延缓敌军出手，普通波命中引爆续区。",
		"active": "推拢敌人并坍塌区域定身，无区则即时铺设双层画布。",
		"ultimate": "铺开7.5秒微型二向箔减速敌弹，终段压平收割残血。",
	},
}

var _mode: String = "first_clear" # "first_clear" | "task_reward"
var _title_text: String = ""
var _subtitle_text: String = ""
var _available_weapons: Array[String] = []
var _recommended_ids: Array[String] = []
var _selected_weapon_id: String = ""
var _cards: Dictionary = {}
var _panel: PanelContainer
var _body: VBoxContainer
var _preview_box: PanelContainer
var _confirm_btn: Button
var _detail_btn: Button
var _defer_btn: Button
var _fade_tween: Tween = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var dim := ColorRect.new()
	dim.color = Color(UI.ABYSS, 0.90)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "FirstClearPickerPanel"
	_panel.custom_minimum_size = Vector2(1100.0, 658.0)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color("#08101f", 0.99)
	pstyle.border_color = Color(UI.GOLD, 0.78)
	pstyle.set_border_width_all(2)
	pstyle.border_width_top = 4
	pstyle.set_corner_radius_all(4)
	pstyle.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", pstyle)
	center.add_child(_panel)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	_panel.add_child(_body)
	resized.connect(_update_panel_bounds)
	_update_panel_bounds()


func _update_panel_bounds() -> void:
	if not is_instance_valid(_panel):
		return
	var target := Vector2(1100.0, 658.0)
	if OS.has_feature("mobile") and size.x > 64.0 and size.y > 64.0:
		var usable := Rect2(Vector2.ZERO, size)
		var window := Rect2(Vector2(DisplayServer.window_get_position()), Vector2(DisplayServer.window_get_size()))
		var safe := Rect2(DisplayServer.get_display_safe_area()).intersection(window)
		if safe.has_area() and window.has_area():
			var scale_to_canvas := size / window.size
			usable = Rect2((safe.position - window.position) * scale_to_canvas, safe.size * scale_to_canvas)
		target = target.min(usable.size - Vector2(36.0, 28.0)).max(Vector2(640.0, 460.0))
	_panel.custom_minimum_size = target


func show_picker(options: Dictionary) -> void:
	_mode = String(options.get("mode", "first_clear"))
	_title_text = String(options.get("title", ""))
	_subtitle_text = String(options.get("subtitle", ""))

	var all_ids: Array[String] = Catalog.weapon_ids()
	_available_weapons.clear()
	var raw_unowned: Variant = options.get("unowned_weapons", [])
	if raw_unowned is Array and not raw_unowned.is_empty():
		for item in raw_unowned:
			var wid := String(item)
			if wid in all_ids and wid not in _available_weapons:
				_available_weapons.append(wid)
	else:
		# 默认首通场景：除初始脉冲突击外的全部 7 把
		for wid in all_ids:
			if wid != "pulse_assault":
				_available_weapons.append(wid)

	_recommended_ids.clear()
	var raw_rec: Variant = options.get("recommended_weapons", DEFAULT_RECOMMENDED_ORDER)
	if raw_rec is Array:
		for item in raw_rec:
			var rid := String(item)
			if rid in _available_weapons and rid not in _recommended_ids:
				_recommended_ids.append(rid)

	# 严格不预选、不随机
	_selected_weapon_id = ""
	_rebuild()

	visible = true
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_panel.modulate.a = 0.0
	_fade_tween = _panel.create_tween()
	_fade_tween.tween_property(_panel, "modulate:a", 1.0, 0.16)
	if is_instance_valid(_defer_btn):
		_safe_focus.call_deferred(weakref(_defer_btn))


func finish_transition() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	if is_instance_valid(_panel):
		_panel.modulate.a = 1.0


func select_weapon(weapon_id: String) -> void:
	if weapon_id not in _available_weapons:
		return
	_selected_weapon_id = weapon_id
	_refresh_card_highlights()
	_rebuild_preview_strip()
	if is_instance_valid(_confirm_btn):
		_confirm_btn.disabled = false
		_confirm_btn.text = "确认永久解锁 · %s" % Catalog.weapon_display_name(weapon_id)
	if is_instance_valid(_detail_btn):
		_detail_btn.disabled = false
		_detail_btn.accent = Catalog.primary_color(weapon_id)


func get_selected_weapon() -> String:
	return _selected_weapon_id


func get_available_weapons() -> Array[String]:
	return _available_weapons.duplicate()


func get_recommended_weapons() -> Array[String]:
	return _recommended_ids.duplicate()


func confirm_selection() -> void:
	if _selected_weapon_id.is_empty() or _selected_weapon_id not in _available_weapons:
		return
	var chosen := _selected_weapon_id
	visible = false
	weapon_chosen.emit(chosen)


func defer_selection() -> void:
	visible = false
	deferred_requested.emit()


func _rebuild() -> void:
	if _body == null:
		return
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_cards.clear()

	var count := _available_weapons.size()
	var is_first := _mode == "first_clear"
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_body.add_child(head)

	head.add_child(_pill("首通永久奖励" if is_first else "永久任务奖励", UI.GOLD, true))
	var heading := _title_text if not _title_text.is_empty() else ("首通纪念 · 永久自选新武器（%d 选 1）" % count if is_first else "自选解锁一把未拥有武器（剩余 %d 把可选）" % count)
	head.add_child(_label(heading, 22, UI.GOLD, true))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_pill("不预选 · 不随机 · 三基础技能全开", UI.CYAN, false))

	var sub := _subtitle_text if not _subtitle_text.is_empty() else "所有候选武器同屏展示、全部可选；选择最喜欢的一把不会浪费后续六项永久任务奖励，也可先「稍后再选」保留本次领券。"
	var sub_lbl := _label(sub, 12, UI.SECONDARY, false, true)
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(sub_lbl)

	# 分层布局：上排优先推荐三把，下排其余全部未拥有武器同屏展示
	var others: Array[String] = []
	for wid in _available_weapons:
		if wid not in _recommended_ids:
			others.append(wid)

	if not _recommended_ids.is_empty():
		var rec_head := _label("★ 首通上手推荐（三大互补流派）", 13, UI.GOLD, true)
		_body.add_child(rec_head)
		var rec_row := HBoxContainer.new()
		rec_row.name = "RecommendedWeaponsRow"
		rec_row.add_theme_constant_override("separation", 12)
		_body.add_child(rec_row)
		for wid in _recommended_ids:
			var btn := _build_weapon_card(wid, true)
			rec_row.add_child(btn)
			_cards[wid] = btn

	if not others.is_empty():
		var oth_head := _label("同屏全部其余流派（同样可直接选中永久解锁）", 13, UI.CYAN, true)
		_body.add_child(oth_head)
		var oth_row := HBoxContainer.new()
		oth_row.name = "OtherWeaponsRow"
		oth_row.add_theme_constant_override("separation", 10)
		_body.add_child(oth_row)
		for wid in others:
			var btn := _build_weapon_card(wid, false)
			oth_row.add_child(btn)
			_cards[wid] = btn

	# 底部实时选中武器预览区
	_preview_box = PanelContainer.new()
	_preview_box.name = "SelectedWeaponPreview"
	_preview_box.custom_minimum_size = Vector2(0.0, 108.0)
	_body.add_child(_preview_box)
	_rebuild_preview_strip()

	# 底部操作条
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	_body.add_child(foot)

	_defer_btn = Chamfer.new()
	_defer_btn.name = "DeferWeaponPickBtn"
	_defer_btn.text = "稍后再选（保留领券）"
	_defer_btn.custom_minimum_size = Vector2(188.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 44.0)
	_defer_btn.pressed.connect(defer_selection)
	foot.add_child(_defer_btn)

	_detail_btn = Chamfer.new()
	_detail_btn.name = "InspectPickedWeaponSkillBtn"
	_detail_btn.text = "查看完整技能详情"
	_detail_btn.disabled = true
	_detail_btn.custom_minimum_size = Vector2(166.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 44.0)
	_detail_btn.pressed.connect(func():
		if not _selected_weapon_id.is_empty():
			skill_detail_requested.emit(_selected_weapon_id)
	)
	foot.add_child(_detail_btn)

	var fsp := Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)

	_confirm_btn = Chamfer.new()
	_confirm_btn.name = "ConfirmWeaponPickBtn"
	_confirm_btn.text = "请先点击选择一把武器"
	_confirm_btn.accent = UI.GOLD
	_confirm_btn.disabled = true
	_confirm_btn.custom_minimum_size = Vector2(246.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 46.0)
	_confirm_btn.pressed.connect(confirm_selection)
	foot.add_child(_confirm_btn)


func _build_weapon_card(wid: String, featured: bool) -> Button:
	var w_col := Catalog.primary_color(wid)
	var pal := Catalog.palette(wid)

	var btn := Button.new()
	btn.name = "PickWeaponCard_%s" % wid
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0.0, 174.0 if featured else 124.0)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func(): select_weapon(wid))
	_apply_card_style(btn, wid, featured, false)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 12.0
	box.offset_right = -12.0
	box.offset_top = 8.0
	box.offset_bottom = -10.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	btn.add_child(box)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)

	var title := _label("%s %s" % [String(pal.get("glyph", "◈")), Catalog.weapon_display_name(wid)], 16 if featured else 15, w_col, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(title)

	if featured:
		var tag_txt := String(RECOMMENDED_TAGS.get(wid, "推荐流派"))
		top.add_child(_pill(tag_txt, UI.GOLD, true))
	else:
		top.add_child(_pill("可选", Color("#8FA6C4"), false))

	var role_lbl := _label(Catalog.weapon_role(wid), 12, UI.SECONDARY, false, true)
	role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(role_lbl)

	var sep := ColorRect.new()
	sep.color = Color(w_col, 0.22)
	sep.custom_minimum_size.y = 1.0
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sep)

	var s_txt := "被动：%s\n主动：%s（%ss）\n终极：%s" % [
		Catalog.raw_skill_name(wid, "passive", false),
		Catalog.raw_skill_name(wid, "active", false),
		Catalog._num(Catalog.active_cooldown(wid)),
		Catalog.raw_skill_name(wid, "ultimate", false),
	]
	var sk_lbl := _label(s_txt, 11 if not featured else 12, UI.TEXT.lerp(UI.SECONDARY, 0.20), false, true)
	sk_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sk_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sk_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sk_lbl)

	if featured:
		var awak := _label("完全觉醒：%s · %s" % [Catalog.awakening_name(wid), Catalog.awakening_hint(wid)], 11, UI.GOLD.lerp(UI.TEXT, 0.25), false, true)
		awak.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		awak.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(awak)
	return btn


func _apply_card_style(btn: Button, wid: String, featured: bool, selected: bool) -> void:
	var w_col := Catalog.primary_color(wid)
	# 未选中态所有下排卡采用统一冷灰蓝边框，仅悬停或选中时亮起流派/鎏金边框，杜绝误以为预选
	var border := UI.GOLD if selected else (Color(UI.GOLD, 0.48) if featured else Color("#364B6B", 0.72))
	var bg := Color("#16233c", 0.98) if selected else (Color("#0f192d", 0.94) if featured else Color("#0b1322", 0.90))
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(2 if selected else 1)
	normal.border_width_top = 4 if selected else (3 if featured else 2)
	normal.set_corner_radius_all(4)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.08)
	hover.border_color = UI.GOLD if selected else w_col
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)


func _refresh_card_highlights() -> void:
	for wid in _cards:
		var btn := _cards[wid] as Button
		if is_instance_valid(btn):
			_apply_card_style(btn, String(wid), String(wid) in _recommended_ids, String(wid) == _selected_weapon_id)


func _rebuild_preview_strip() -> void:
	if _preview_box == null:
		return
	for child in _preview_box.get_children():
		_preview_box.remove_child(child)
		child.queue_free()

	var pstyle := StyleBoxFlat.new()
	pstyle.set_border_width_all(1)
	pstyle.set_corner_radius_all(3)
	pstyle.set_content_margin_all(10)

	if _selected_weapon_id.is_empty():
		pstyle.bg_color = Color("#0c1424", 0.92)
		pstyle.border_color = Color(UI.MUTED, 0.40)
		_preview_box.add_theme_stylebox_override("panel", pstyle)
		var empty_box := VBoxContainer.new()
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		empty_box.add_theme_constant_override("separation", 4)
		_preview_box.add_child(empty_box)
		empty_box.add_child(_label("尚未选择候选武器（防误触：默认不预选）", 15, UI.GOLD, true))
		var h_lbl := _label("请先点击上方任意一张武器卡查看该流派三技能与完全觉醒说明，满意后再点击右下角「确认永久解锁」。", 12, UI.SECONDARY, false, true)
		h_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.add_child(h_lbl)
		return

	var w_col := Catalog.primary_color(_selected_weapon_id)
	pstyle.bg_color = Color("#111d34", 0.97)
	pstyle.border_color = Color(w_col, 0.78)
	pstyle.border_width_left = 4
	_preview_box.add_theme_stylebox_override("panel", pstyle)

	var col_box := VBoxContainer.new()
	col_box.add_theme_constant_override("separation", 5)
	_preview_box.add_child(col_box)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	col_box.add_child(top)
	top.add_child(_pill("已选中预览", w_col, true))
	top.add_child(_label(Catalog.weapon_display_name(_selected_weapon_id), 16, w_col, true))
	top.add_child(_label("· %s" % Catalog.weapon_role(_selected_weapon_id), 13, UI.SECONDARY))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(_pill("完全觉醒：%s" % Catalog.awakening_name(_selected_weapon_id), UI.GOLD, false))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col_box.add_child(row)
	var compact_map: Dictionary = COMPACT_SKILL_SUMMARIES.get(_selected_weapon_id, {})
	for slot in Catalog.SLOTS:
		var slot_id := String(slot)
		var entry := Catalog.build_skill_entry(_selected_weapon_id, slot_id)
		var raw_nm := String(entry["raw_base_name"])
		var cd_suffix := "（%ss）" % Catalog._num(float(entry["cooldown"])) if slot_id == "active" else ""
		var summary := String(compact_map.get(slot_id, String(entry["base_desc"])))
		var slot_col := VBoxContainer.new()
		slot_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_col.add_theme_constant_override("separation", 2)
		row.add_child(slot_col)
		var head_lbl := _label("【%s】%s%s" % [String(entry["slot_label"]), raw_nm, cd_suffix], 12, w_col.lerp(Color.WHITE, 0.25), true)
		slot_col.add_child(head_lbl)
		var desc_lbl := _label(summary, 11, UI.TEXT.lerp(UI.SECONDARY, 0.16), false, true)
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_col.add_child(desc_lbl)


func _clip_text(src: String, max_len: int) -> String:
	if src.length() <= max_len:
		return src
	return src.substr(0, max_len - 1) + "…"


func _safe_focus(ref: WeakRef) -> void:
	if ref == null:
		return
	var ctrl := ref.get_ref() as Control
	if is_instance_valid(ctrl) and ctrl.is_inside_tree() and ctrl.is_visible_in_tree():
		ctrl.grab_focus()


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
	var lbl := _label(text, 11, col.lerp(Color.WHITE, 0.22) if filled else col, filled)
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
