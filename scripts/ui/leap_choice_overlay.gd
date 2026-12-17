extends Control
## V3 章末技能跃升选择界面（第一章 Boss 后三选一 / 第二章 Boss 后二选一）：
## - 仅作选择界面，点击确认只发出 leap_selected(slot: String) 意图信号，不写存档不改战斗逻辑
## - 所有名称、冷却与跃升数值实时读自 Balance.skills

signal leap_selected(slot: String)
signal cancelled

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")

var _weapon_id: String = "pulse_assault"
var _available_slots: Array[String] = []
var _selected_slot: String = ""
var _cards: Dictionary = {}
var _confirm_btn: Button
var _panel: PanelContainer
var _body: VBoxContainer
var _fade_tween: Tween = null
var _accent: Color = UI.GOLD


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var dim := ColorRect.new()
	dim.color = Color(UI.ABYSS, 0.88)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(980.0, 470.0)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color("#08101f", 0.99)
	pstyle.border_color = Color(UI.GOLD, 0.72)
	pstyle.set_border_width_all(2)
	pstyle.border_width_top = 4
	pstyle.set_corner_radius_all(4)
	pstyle.set_content_margin_all(20)
	_panel.add_theme_stylebox_override("panel", pstyle)
	center.add_child(_panel)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 12)
	_panel.add_child(_body)


func show_offer(weapon_id: String, available_slots: Array, chapter: int = 1, allow_cancel: bool = false, secondary_weapon_id: String = "", error_note: String = "") -> void:
	_weapon_id = weapon_id
	_accent = Catalog.primary_color(weapon_id)
	_available_slots.clear()
	for s in available_slots:
		var slot_str := String(s)
		if slot_str in Catalog.SLOTS and slot_str not in _available_slots:
			_available_slots.append(slot_str)
	if _available_slots.is_empty():
		_available_slots = ["passive", "active", "ultimate"]
	_selected_slot = ""
	_cards.clear()
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()

	var roman := "I" if chapter <= 1 else "II"
	var choice_label := "三选一" if _available_slots.size() >= 3 else "二选一"
	var has_secondary := not secondary_weapon_id.is_empty() and secondary_weapon_id != weapon_id
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_body.add_child(head)
	head.add_child(_label("第 %s 章 Boss 已击败 · 技能跃升（%s）" % [roman, choice_label], 24, UI.GOLD, true))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var weapon_badge := "主槽：%s · 副槽：%s（双槽同步）" % [Catalog.weapon_display_name(weapon_id), Catalog.weapon_display_name(secondary_weapon_id)] if has_secondary else ("当前武器：%s" % Catalog.weapon_display_name(weapon_id))
	head.add_child(_label(weapon_badge, 15, _accent, true))

	var note_txt := "本局有效。所选槽位将同步跃升主副双槽武器，继承未替换的基础效果，并在终章死线裁定者 生命 ≤ %s 时自动补齐剩余一项触发完全觉醒。" % Catalog._pct(Catalog.rules().awakening_hp_ratio) if has_secondary else "本局有效。跃升继承未替换的基础效果，并在终章死线裁定者 生命 ≤ %s 时自动补齐剩余一项触发完全觉醒。" % Catalog._pct(Catalog.rules().awakening_hp_ratio)
	var note := _label(note_txt, 13, UI.SECONDARY, false, true)
	_body.add_child(note)
	if not error_note.is_empty():
		_body.add_child(_label(error_note, 13, UI.RED, true, true))

	var cards_row := HBoxContainer.new()
	cards_row.name = "LeapChoiceCards"
	cards_row.add_theme_constant_override("separation", 16)
	cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(cards_row)

	var first_btn: Button = null
	for slot in _available_slots:
		var entry := Catalog.build_skill_entry(weapon_id, slot)
		var btn := _build_choice_card(entry)
		cards_row.add_child(btn)
		_cards[slot] = btn
		if first_btn == null:
			first_btn = btn

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	_body.add_child(foot)
	if allow_cancel:
		var cancel_btn := Chamfer.new()
		cancel_btn.name = "CancelLeapOffer"
		cancel_btn.text = "关闭预览"
		cancel_btn.custom_minimum_size = Vector2(140.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 44.0)
		cancel_btn.pressed.connect(func():
			visible = false
			cancelled.emit()
		)
		foot.add_child(cancel_btn)
	var fsp := Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)

	_confirm_btn = Chamfer.new()
	_confirm_btn.name = "ConfirmLeapChoice"
	_confirm_btn.text = "确认跃升"
	_confirm_btn.accent = UI.GOLD
	_confirm_btn.disabled = true
	_confirm_btn.custom_minimum_size = Vector2(190.0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 46.0)
	_confirm_btn.pressed.connect(_confirm_selection)
	foot.add_child(_confirm_btn)

	visible = true
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_panel.modulate.a = 0.0
	_fade_tween = _panel.create_tween()
	_fade_tween.tween_property(_panel, "modulate:a", 1.0, 0.16)
	if first_btn != null:
		_safe_focus.call_deferred(weakref(first_btn))


func finish_transition() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	if is_instance_valid(_panel):
		_panel.modulate.a = 1.0


func _safe_focus(ref: WeakRef) -> void:
	if ref == null:
		return
	var btn := ref.get_ref() as Control
	if is_instance_valid(btn) and btn.is_inside_tree() and btn.is_visible_in_tree():
		btn.grab_focus()


func select_slot(slot: String) -> void:
	if slot not in _cards:
		return
	_selected_slot = slot
	for k in _cards:
		var btn := _cards[k] as Button
		var selected: bool = (k == slot)
		btn.set_meta(&"selected", selected)
		var bg := btn.get_node_or_null("CardStyleHost") as PanelContainer
		if bg != null:
			var st := bg.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
			st.border_color = UI.GOLD if selected else Color(_accent, 0.42)
			st.set_border_width_all(3 if selected else 1)
			st.bg_color = Color("#16233d", 0.96) if selected else Color("#0c1528", 0.92)
			bg.add_theme_stylebox_override("panel", st)
	if _confirm_btn != null:
		_confirm_btn.disabled = false


func get_selected_slot() -> String:
	return _selected_slot


func get_choice_count() -> int:
	return _cards.size()


func _confirm_selection() -> void:
	if _selected_slot.is_empty():
		return
	var chosen := _selected_slot
	visible = false
	leap_selected.emit(chosen)


func _build_choice_card(entry: Dictionary) -> Button:
	var slot := String(entry["slot"])
	var btn := Button.new()
	btn.name = "LeapCard_" + slot
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(260.0, 286.0)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(state, EMPTY)
	btn.pressed.connect(select_slot.bind(slot))

	var host := PanelContainer.new()
	host.name = "CardStyleHost"
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#0c1528", 0.99)
	st.border_color = Color(_accent, 0.42)
	st.set_border_width_all(1)
	st.border_width_top = 3
	st.set_corner_radius_all(3)
	st.set_content_margin_all(12)
	host.add_theme_stylebox_override("panel", st)
	btn.add_child(host)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 7)
	host.add_child(col)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	head.add_child(_label("%s槽 · %s" % [String(entry["slot_label"]), String(entry["leap_tag"]).trim_prefix(String(entry["slot_label"]) + " · ")], 12, _accent, true))

	col.add_child(_label("原技能：%s" % String(entry["base_name"]), 14, UI.SECONDARY, true, true))
	col.add_child(_label(String(entry["base_desc"]), 12, UI.MUTED.lerp(UI.TEXT, 0.35), false, true))

	var arrow := _label("▼  跃升质变", 12, UI.GOLD, true)
	col.add_child(arrow)

	col.add_child(_label(String(entry["leap_name"]), 19, UI.GOLD, true, true))
	var ldesc := _label(String(entry["leap_desc"]), 14, UI.TEXT, false, true)
	ldesc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(ldesc)
	return btn


func _label(value: String, pt: int, ink: Color, bold: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = value
	l.add_theme_font_size_override("font_size", UI.font_size(pt))
	l.add_theme_color_override("font_color", ink)
	if bold:
		l.add_theme_font_override("font", BOLD)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
