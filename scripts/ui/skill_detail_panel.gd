extends PanelContainer
## V3 武器技能详情面板（硬科幻切角航电风格）：
## - 100% 实时读取 Balance.skills 渲染三技能（基础 + 跃升）与完全觉醒规则
## - 终极技能统一带「终极 · 」前缀，消除与金卡「事件视界」「星际阵列」重名歧义
## - 支持外部传入 leaped_slots 高亮已跃升项，仅作信息展示不修改任何战斗或存档状态

signal close_requested

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")

var _weapon_id: String = "pulse_assault"
var _leaped_slots: Array[String] = []
var _accent: Color = UI.CYAN
var _embedded: bool = false
var _frame: Control
var _pad: MarginContainer
var _content_box: VBoxContainer
var _close_btn: Button


func _ready() -> void:
	add_theme_stylebox_override("panel", EMPTY)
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

	_content_box = VBoxContainer.new()
	_content_box.add_theme_constant_override("separation", 10)
	_pad.add_child(_content_box)
	resized.connect(func():
		if is_instance_valid(_frame):
			_frame.queue_redraw()
	)


func configure(weapon_id: String, leaped_slots: Array = [], show_close_button: bool = true, embedded: bool = false) -> void:
	_weapon_id = weapon_id
	_embedded = embedded
	_leaped_slots.clear()
	for s in leaped_slots:
		_leaped_slots.append(String(s))
	_accent = Catalog.primary_color(weapon_id)
	if is_instance_valid(_frame):
		_frame.visible = not _embedded
		_frame.queue_redraw()
	if is_instance_valid(_pad):
		var m := 2 if _embedded else (14 if OS.has_feature("mobile") else 18)
		for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
			_pad.add_theme_constant_override(side, m)
	_rebuild(show_close_button)


func get_close_button() -> Button:
	return _close_btn


func _rebuild(show_close_button: bool) -> void:
	if _content_box == null:
		return
	for child in _content_box.get_children():
		_content_box.remove_child(child)
		child.queue_free()
	_close_btn = null

	var pal := Catalog.palette(_weapon_id)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_content_box.add_child(head)

	var badge := _pill("%s  %s" % [String(pal.get("glyph", "◈")), Catalog.weapon_display_name(_weapon_id)], _accent, true)
	head.add_child(badge)
	head.add_child(_label(Catalog.weapon_role(_weapon_id), 14, UI.SECONDARY))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var rules := Catalog.rules()
	head.add_child(_pill("终极上限 %d 能量 · 每 %s 秒命中 +%s" % [
		int(rules.energy_cap), Catalog._num(rules.hit_window_seconds),
		Catalog._num(rules.energy_per_hit_window)
	], UI.CYAN, false))

	var rule := ColorRect.new()
	rule.color = Color(_accent, 0.30)
	rule.custom_minimum_size.y = 1.0
	_content_box.add_child(rule)

	var cards_row := HBoxContainer.new()
	cards_row.name = "SkillDetailCards"
	cards_row.add_theme_constant_override("separation", 10)
	cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_box.add_child(cards_row)

	for slot in Catalog.SLOTS:
		var slot_id := String(slot)
		var entry := Catalog.build_skill_entry(_weapon_id, slot_id)
		var is_leaped: bool = slot_id in _leaped_slots
		cards_row.add_child(_build_slot_card(entry, is_leaped))

	# 底部完全觉醒区块
	var awak := Catalog.build_awakening_entry(_weapon_id)
	var awak_panel := PanelContainer.new()
	awak_panel.name = "AwakeningSummaryCard"
	var astyle := StyleBoxFlat.new()
	astyle.bg_color = Color("#16192c", 0.92)
	astyle.border_color = Color(UI.GOLD, 0.72)
	astyle.set_border_width_all(1)
	astyle.border_width_left = 4
	astyle.set_corner_radius_all(3)
	astyle.set_content_margin_all(10)
	awak_panel.add_theme_stylebox_override("panel", astyle)
	_content_box.add_child(awak_panel)

	var a_col := VBoxContainer.new()
	a_col.add_theme_constant_override("separation", 4)
	awak_panel.add_child(a_col)

	var a_head := HBoxContainer.new()
	a_head.add_theme_constant_override("separation", 8)
	a_col.add_child(a_head)
	a_head.add_child(_pill("完全觉醒", UI.GOLD, true))
	a_head.add_child(_label(String(awak["name"]), 18, UI.GOLD, true))
	a_head.add_child(_label("·  %s" % String(awak["hint"]), 13, _accent.lerp(UI.TEXT, 0.35)))
	var asp := Control.new()
	asp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a_head.add_child(asp)
	a_head.add_child(_pill("前 %ss ×%s → 持续 ×%s" % [
		Catalog._num(awak["burst_seconds"]),
		Catalog._num(awak["burst_multiplier"]),
		Catalog._num(awak["sustain_multiplier"])
	], UI.AMBER, false))

	var a_desc := _label(String(awak["summary"]), 13, UI.TEXT.lerp(UI.SECONDARY, 0.25), false, true)
	a_col.add_child(a_desc)

	if show_close_button:
		var foot := HBoxContainer.new()
		foot.add_theme_constant_override("separation", 12)
		_content_box.add_child(foot)
		var note_lbl := _label("注：技能名称、冷却、能量与跃升参数实时读取 Balance.skills。", 12, UI.MUTED, false, true)
		note_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		note_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		foot.add_child(note_lbl)
		var close := Chamfer.new()
		close.name = "CloseSkillDetail"
		close.text = "返回"
		close.accent = _accent
		close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		close.custom_minimum_size = Vector2(148.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 42.0)
		close.pressed.connect(func(): close_requested.emit())
		foot.add_child(close)
		_close_btn = close


func _build_slot_card(entry: Dictionary, is_leaped: bool) -> PanelContainer:
	var slot := String(entry["slot"])
	var card := PanelContainer.new()
	card.name = "SkillCard_" + slot
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#0c1528", 0.94)
	style.border_color = UI.GOLD if is_leaped else Color(_accent, 0.44)
	style.set_border_width_all(2 if is_leaped else 1)
	style.border_width_top = 3
	style.set_corner_radius_all(3)
	style.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", style)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	col.add_child(top)
	top.add_child(_pill(String(entry["slot_label"]), _accent if slot != "ultimate" else UI.AMBER, true))
	var tag_lbl := _label(String(entry["leap_tag" if is_leaped else "tag"]), 12, UI.SECONDARY)
	top.add_child(tag_lbl)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	if is_leaped:
		top.add_child(_pill("已跃升", UI.GOLD, true))

	var base_title := _label(String(entry["base_name"]), 17, UI.TEXT, true, true)
	col.add_child(base_title)
	var base_desc := _label(String(entry["base_desc"]), 13, UI.SECONDARY.lerp(UI.TEXT, 0.35), false, true)
	base_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(base_desc)

	var sep := ColorRect.new()
	sep.color = Color(UI.GOLD if is_leaped else _accent, 0.32)
	sep.custom_minimum_size.y = 1.0
	col.add_child(sep)

	var leap_head := HBoxContainer.new()
	leap_head.add_theme_constant_override("separation", 8)
	col.add_child(leap_head)
	var leap_badge := _pill("跃升", UI.GOLD, true)
	leap_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	leap_head.add_child(leap_badge)
	var leap_title := _label(String(entry["leap_name"]), 15, UI.GOLD.lerp(UI.TEXT, 0.15), true, true)
	leap_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leap_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	leap_head.add_child(leap_title)

	var leap_desc := _label(String(entry["leap_desc"]), 13, UI.TEXT.lerp(UI.GOLD, 0.18) if is_leaped else UI.SECONDARY.lerp(UI.TEXT, 0.22), false, true)
	leap_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(leap_desc)
	return card


func _pill(text_val: String, color: Color, bold: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(color, 0.15)
	s.border_color = Color(color, 0.78)
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	p.add_child(_label(text_val, 12, color.lerp(UI.TEXT, 0.20), bold))
	return p


func _label(text_val: String, pt: int, ink: Color, bold: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text_val
	l.add_theme_font_size_override("font_size", UI.font_size(pt))
	l.add_theme_color_override("font_color", ink)
	if bold:
		l.add_theme_font_override("font", BOLD)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _draw_panel_frame() -> void:
	var w := size.x - 1.0
	var h := size.y - 1.0
	if w <= 24.0 or h <= 24.0:
		return
	var cut := 16.0
	var poly := PackedVector2Array([
		Vector2(0.5, 0.5), Vector2(w - cut, 0.5), Vector2(w, cut + 0.5),
		Vector2(w, h), Vector2(cut + 0.5, h), Vector2(0.5, h - cut),
	])
	_frame.draw_colored_polygon(poly, Color("#08101f", 0.96))
	var outline := poly.duplicate()
	outline.append(poly[0])
	_frame.draw_polyline(outline, Color(_accent, 0.52), 1.5, true)
	_frame.draw_line(Vector2(1.0, 1.5), Vector2(minf(120.0, w - cut), 1.5), _accent, 3.0, true)
	_frame.draw_line(Vector2(w - 28.0, h - 1.0), Vector2(w, h - 1.0), UI.GOLD, 2.0, true)
