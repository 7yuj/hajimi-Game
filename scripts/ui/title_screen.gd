extends Control

const UI := preload("res://scripts/ui/ui_tokens.gd")
const ChamferButton := preload("res://scripts/ui/title_button.gd")
const Preferences := preload("res://scripts/systems/player_preferences.gd")
const SettingsPanel := preload("res://scripts/ui/settings_panel.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")
const GAME := preload("res://scenes/main/main.tscn")
const TechResearch := preload("res://scenes/ui/tech_research.tscn")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

@onready var _background: TextureRect = $Background
@onready var _suns = $ThreeSuns

var _menu: Control
var _menu_buttons: VBoxContainer
var _actions: Array[Button] = []
var _main_title: Label
var _subtitle: Label
var _title_font: FontVariation
var _footer: HBoxContainer
var _era_label: Label
var _darkener: ColorRect
var _overlay: CenterContainer
var _settings_scroll: ScrollContainer
var _previous_focus: Control
var _overlay_tween: Tween
var _intro: Tween
var _accent_tween: Tween
var _accent := UI.AMBER
var _stable := false
var _chapter := 1
var _frame_opacity := 0.0:
	set(value):
		_frame_opacity = value
		_menu.queue_redraw()


func _ready() -> void:
	Preferences.restore()
	_chapter = maxi(1, GameManager.current_chapter)
	_build_menu()
	_build_overlay()
	_suns.set_low_quality(GraphicsSettings.low_quality)
	_suns.stable_era_changed.connect(_on_stable_era_changed)
	resized.connect(_layout)
	_layout()
	_play_intro()


func _build_menu() -> void:
	_menu = Control.new()
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	_menu.draw.connect(_draw_frame)

	_main_title = _label("三体：星际肉鸽", 54, UI.TEXT)
	_main_title.add_theme_font_size_override("font_size", 50 if OS.has_feature("mobile") else 54)
	_main_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_font = FontVariation.new()
	_title_font.base_font = BOLD
	_title_font.spacing_glyph = 11
	_main_title.add_theme_font_override("font", _title_font)
	_main_title.add_theme_color_override("font_shadow_color", Color(UI.ABYSS, 0.90))
	_main_title.add_theme_constant_override("shadow_offset_y", 3)
	_menu.add_child(_main_title)

	_subtitle = _label("THREE-BODY · STAR ROGUELIKE", 18 if OS.has_feature("mobile") else UI.SUBHEADING, UI.SECONDARY)
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(_subtitle)

	_menu_buttons = VBoxContainer.new()
	_menu_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_buttons.add_theme_constant_override("separation", 8)
	_menu.add_child(_menu_buttons)
	_add_menu_action("开始远征", _on_start_pressed)
	_add_menu_action("继续上次", _open_continue)
	_add_menu_action("系统设置", _open_settings)
	if not OS.has_feature("mobile"):
		_add_menu_action("退出游戏", _open_exit)
	_wire_focus(_actions, true)

	_footer = HBoxContainer.new()
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(_footer)
	var version := String(ProjectSettings.get_setting("application/config/version"))
	var version_label := _label("V%s" % version, UI.SECONDARY_SIZE, UI.SECONDARY)
	_footer.add_child(version_label)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(spacer)
	_era_label = _label("", UI.SECONDARY_SIZE, UI.SECONDARY)
	_footer.add_child(_era_label)
	_update_era_label()


func _add_menu_action(label: String, action: Callable) -> void:
	var button := _button(label, action)
	button.name = ["StartExpedition", "ContinueExpedition", "Settings", "Quit"][_actions.size()]
	_menu_buttons.add_child(button)
	_actions.append(button)


func _button(label: String, action: Callable) -> Button:
	var button := ChamferButton.new()
	button.text = label
	button.custom_minimum_size = Vector2(0, UI.TOUCH_TARGET if OS.has_feature("mobile") else 43.0)
	button.add_theme_font_size_override("font_size", UI.font_size(UI.SUBHEADING))
	button.pressed.connect(action)
	return button


func _label(value: String, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UI.font_size(font_size))
	label.add_theme_color_override("font_color", ink)
	return label


func _build_overlay() -> void:
	_darkener = ColorRect.new()
	_darkener.color = Color(UI.ABYSS, 0.71)
	_darkener.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_darkener.hide()
	add_child(_darkener)
	_overlay = CenterContainer.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_overlay.hide()
	add_child(_overlay)


func _layout() -> void:
	if _menu == null:
		return
	var width := size.x
	var top := (size.y - 720.0) * 0.5
	var mobile := OS.has_feature("mobile")
	var safe := _safe_rect()
	var safe_cx := safe.position.x + safe.size.x * 0.5

	var inset := 74.0
	_footer.position = Vector2(safe.position.x + inset, safe.end.y - 49.0)
	_footer.size = Vector2(maxf(0.0, safe.size.x - inset * 2.0), 26.0)
	var button_y := minf(top + 433.0, _footer.position.y - 14.0 - _menu_buttons.get_combined_minimum_size().y)
	var title_top := top + 296.0 + button_y - (top + 433.0)
	_main_title.position = Vector2(safe.position.x, title_top)
	_main_title.size = Vector2(safe.size.x, 84.0)
	_subtitle.position = Vector2(safe.position.x, title_top + 78.0)
	_subtitle.size = Vector2(safe.size.x, 38.0)
	var button_width := 300.0 if mobile else 252.0
	_menu_buttons.position = Vector2(safe_cx - button_width * 0.5, button_y)
	_menu_buttons.size.x = button_width

	_suns.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_suns.position = Vector2(0.0, safe.position.y)
	_suns.size = Vector2(width, maxf(1.0, title_top - safe.position.y - 12.0))
	_overlay.position = safe.position
	_overlay.size = safe.size
	_fit_settings()
	_menu.queue_redraw()


func _fit_settings() -> void:
	if not is_instance_valid(_settings_scroll):
		return
	var settings := _settings_scroll.get_child(0) as Control
	var available := maxf(150.0, _safe_rect().size.y - (228.0 if OS.has_feature("mobile") else 204.0))
	_settings_scroll.custom_minimum_size.y = minf(settings.get_combined_minimum_size().y, available)


func _safe_rect() -> Rect2:
	return InputRouter.get_safe_viewport_rect(size)


func _wire_focus(buttons: Array[Button], vertical: bool) -> void:
	for index in range(buttons.size()):
		var control := buttons[index]
		var previous := buttons[posmod(index - 1, buttons.size())]
		var next := buttons[(index + 1) % buttons.size()]
		control.focus_previous = control.get_path_to(previous)
		control.focus_next = control.get_path_to(next)
		if vertical:
			control.focus_neighbor_top = control.get_path_to(previous)
			control.focus_neighbor_bottom = control.get_path_to(next)
		else:
			control.focus_neighbor_left = control.get_path_to(previous)
			control.focus_neighbor_right = control.get_path_to(next)


func _play_intro() -> void:
	_background.modulate.a = 0.0
	for item in [_main_title, _subtitle, _footer]:
		item.modulate.a = 0.0
	for button in _actions:
		button.modulate.a = 0.0
		button.disabled = true
	_suns.set_arrival(0.0, 0.0)
	_intro = create_tween().set_parallel()
	_intro.tween_property(_background, "modulate:a", 1.0, 0.60).set_delay(0.30)
	_intro.tween_property(self, "_frame_opacity", 1.0, 0.40).set_delay(1.80)
	_intro.tween_method(_animate_arrival, 0.0, 1.0, 1.20).set_delay(0.80).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_intro.tween_property(_main_title, "modulate:a", 1.0, 0.50).set_delay(1.60)
	_intro.tween_property(_subtitle, "modulate:a", 1.0, 0.40).set_delay(1.71)
	_intro.tween_property(_title_font, "spacing_glyph", 4, 0.50).set_delay(1.60)
	for index in range(_actions.size()):
		_intro.tween_property(_actions[index], "modulate:a", 1.0, 0.20).set_delay(2.0 + index * 0.08)
	_intro.tween_callback(_enable_menu).set_delay(2.45)
	_intro.tween_property(_footer, "modulate:a", 1.0, 0.22).set_delay(3.0)
	_intro.finished.connect(_end_intro)


func _animate_arrival(progress: float) -> void:
	_suns.set_arrival(progress, smoothstep(0.0, 0.6, progress))


func _enable_menu() -> void:
	for button in _actions:
		button.disabled = false
	_actions[0].grab_focus()
	_suns.set_physics_process(true)


func _end_intro() -> void:
	if _intro != null:
		_intro.kill()
	_intro = null
	_background.modulate.a = 1.0
	_frame_opacity = 1.0
	_title_font.spacing_glyph = 4
	for item in [_main_title, _subtitle, _footer]:
		item.modulate.a = 1.0
	for button in _actions:
		button.modulate.a = 1.0
	_animate_arrival(1.0)
	if _actions[0].disabled:
		_enable_menu()


func _unhandled_input(event: InputEvent) -> void:
	if _overlay.visible:
		if event.is_action_pressed("ui_cancel"):
			_close_panel()
			get_viewport().set_input_as_handled()
		return
	if _actions[0].disabled and (
		event.is_action_pressed("ui_accept")
		or event.is_action_pressed("ui_cancel")
		or (event is InputEventScreenTouch and event.pressed)
		or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	):
		_end_intro()
		get_viewport().set_input_as_handled()
		return
	if _actions[0].disabled:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _suns.open_sophon_at(_suns.get_global_transform_with_canvas().affine_inverse() * event.position):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed:
		if _suns.open_sophon_at(_suns.get_global_transform_with_canvas().affine_inverse() * event.position):
			get_viewport().set_input_as_handled()


func _on_stable_era_changed(value: bool) -> void:
	_stable = value
	_update_era_label()
	if _accent_tween != null:
		_accent_tween.kill()
	_accent_tween = create_tween()
	_accent_tween.tween_method(_update_accent, _accent, UI.CYAN if _stable else UI.AMBER, 0.65)


func _update_era_label() -> void:
	_era_label.text = "%s · 第 %d 章" % ["恒纪元" if _stable else "乱纪元", _chapter]


func _update_accent(value: Color) -> void:
	_accent = value
	for button in _actions:
		button.accent = _accent
	_era_label.add_theme_color_override("font_color", UI.SECONDARY.lerp(value, 0.42))
	_menu.queue_redraw()


func _on_start_pressed() -> void:
	if GameManager.get_run_state().is_empty():
		_enter_game()
	else:
		var column := _open_panel("已有远征进行中")
		_add_description(column, "当前远征已保存，可以从上次的节点继续。")
		var actions := _panel_actions(column)
		var cancel := _button("返回", _close_panel)
		var resume := _button("继续上次", _open_continue)
		_finish_panel(actions, [cancel, resume], cancel)


func _open_continue() -> void:
	var run: Dictionary = GameManager.get_run_state()
	var column := _open_panel("继续上次")
	if run.is_empty():
		_add_description(column, "暂无进行中的远征。")
		var actions := _panel_actions(column)
		var cancel := _button("返回", _close_panel)
		var start := _button("开始远征", _enter_game)
		var tech := _button("科技树", _open_tech_research.bind("pulse_assault"))
		_finish_panel(actions, [cancel, tech, start], cancel)
		return

	var weapon_id := String(run.get("weapon_id", ""))
	var secondary_id := String(run.get("secondary_weapon_id", ""))
	var weapon := weapon_id
	var secondary_name := secondary_id
	for definition in GameManager.content.weapons:
		if definition.id == weapon_id:
			weapon = definition.display_name
		if not secondary_id.is_empty() and definition.id == secondary_id:
			secondary_name = definition.display_name
	var loadout_desc := weapon if secondary_id.is_empty() else "%s / %s" % [weapon, secondary_name]
	_add_description(column, "第 %d 章  ·  %s\n已完成 %d 场战斗" % [GameManager.current_chapter, loadout_desc, GameManager.valid_clears_count])
	var actions := _panel_actions(column)
	var cancel := _button("返回", _close_panel)
	var resume := _button("继续远征", _enter_game)
	var tech := _button("科技树", _open_tech_research.bind(weapon_id))
	_finish_panel(actions, [cancel, tech, resume], resume)


func _open_tech_research(branch_id: String) -> void:
	var previous := get_viewport().gui_get_focus_owner()
	var screen := TechResearch.instantiate()
	screen.branch_id = branch_id
	_overlay.hide()
	add_child(screen)
	screen.closed.connect(func():
		screen.hide()
		screen.queue_free()
		_overlay.show()
		if is_instance_valid(previous):
			previous.grab_focus()
	)


func _open_settings() -> void:
	var column := _open_panel("系统设置", 830.0)
	_settings_scroll = ScrollContainer.new()
	_settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_scroll.follow_focus = true
	column.add_child(_settings_scroll)
	var settings := SettingsPanel.new()
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_scroll.add_child(settings)
	settings.minimum_size_changed.connect(_fit_settings)
	_fit_settings()
	settings.quality_changed.connect(_suns.set_low_quality)
	var actions := _panel_actions(column)
	var back := _button("返回", _close_panel)
	back.custom_minimum_size.x = 170.0
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_child(back)
	settings.initial_focus.grab_focus()


func _open_exit() -> void:
	var column := _open_panel("退出游戏")
	_add_description(column, "确定退出？")
	var actions := _panel_actions(column)
	var cancel := _button("取消", _close_panel)
	var confirm := _button("退出", func(): get_tree().quit())
	confirm.danger = true
	_finish_panel(actions, [cancel, confirm], cancel)


func _open_panel(heading: String, width: float = 0.0) -> VBoxContainer:
	if not _overlay.visible:
		_previous_focus = get_viewport().gui_get_focus_owner()
		_menu.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_menu.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		_menu.hide()
	_settings_scroll = null
	for child in _overlay.get_children():
		_overlay.remove_child(child)
		child.queue_free()
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width if width > 0.0 else (500.0 if OS.has_feature("mobile") else 474.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	panel.add_child(column)
	var title := _label(heading, UI.HEADING, UI.TEXT)
	title.add_theme_font_override("font", BOLD)
	column.add_child(title)
	var divider := ColorRect.new()
	divider.color = Color(UI.CYAN, 0.27)
	divider.custom_minimum_size.y = 1.0
	column.add_child(divider)
	_darkener.show()
	_overlay.show()
	if _overlay_tween != null:
		_overlay_tween.kill()
	_darkener.modulate.a = 0.0
	panel.modulate.a = 0.0
	panel.scale = Vector2.ONE * 0.96
	panel.resized.connect(func(): panel.pivot_offset = panel.size * 0.5)
	panel.pivot_offset = panel.size * 0.5
	_overlay_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_overlay_tween.tween_property(_darkener, "modulate:a", 1.0, 0.15)
	_overlay_tween.tween_property(panel, "modulate:a", 1.0, 0.20)
	_overlay_tween.tween_property(panel, "scale", Vector2.ONE, 0.20)
	return column


func _add_description(column: VBoxContainer, value: String) -> void:
	var label := _label(value, UI.BODY_SIZE, UI.SECONDARY)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_constant_override("line_spacing", 8)
	column.add_child(label)


func _panel_actions(column: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	return row


func _finish_panel(row: HBoxContainer, buttons: Array[Button], focus: Button) -> void:
	for button in buttons:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	_wire_focus(buttons, false)
	focus.grab_focus()


func _close_panel() -> void:
	if _overlay_tween != null:
		_overlay_tween.kill()
	_overlay.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_overlay.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_overlay_tween = create_tween().set_parallel()
	_overlay_tween.tween_property(_darkener, "modulate:a", 0.0, 0.15)
	_overlay_tween.tween_property(_overlay, "modulate:a", 0.0, 0.15)
	_overlay_tween.finished.connect(func():
		_overlay.hide()
		_darkener.hide()
		_overlay.modulate.a = 1.0
		_overlay.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_overlay.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
		_menu.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_menu.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
		_menu.show()
		if is_instance_valid(_previous_focus):
			_previous_focus.grab_focus()
	)


func _enter_game() -> void:
	get_tree().change_scene_to_packed(GAME)


func _draw_frame() -> void:
	var bounds := _safe_rect().grow(-25.0)
	var ink := Color(UI.SECONDARY, 0.43 * _frame_opacity)
	for i in range(4):
		var dx := 1.0 if i % 2 == 0 else -1.0
		var dy := 1.0 if i < 2 else -1.0
		var corner := Vector2(bounds.position.x if dx > 0 else bounds.end.x, bounds.position.y if dy > 0 else bounds.end.y)
		_menu.draw_line(corner - Vector2(8, 0), corner + Vector2(8, 0), ink, 1.0, true)
		_menu.draw_line(corner - Vector2(0, 8), corner + Vector2(0, 8), ink, 1.0, true)
		var start := corner + Vector2(9 * dx, 9 * dy)
		_menu.draw_line(start, start + Vector2(29 * dx, 0), ink, 1.0, true)
		_menu.draw_line(start, start + Vector2(0, 19 * dy), ink, 1.0, true)
	var safe := _safe_rect()
	var center_y := _menu_buttons.position.y - 11.0 if is_instance_valid(_menu_buttons) else size.y * 0.5 + 64.0
	var center := Vector2(safe.position.x + safe.size.x * 0.5, center_y)
	var line := Color(_accent.lerp(UI.SECONDARY, 0.75), 0.34 * _frame_opacity)
	_menu.draw_line(center + Vector2(-79, 0), center + Vector2(-16, 0), line, 1.0, true)
	_menu.draw_line(center + Vector2(16, 0), center + Vector2(79, 0), line, 1.0, true)
	_menu.draw_polyline(PackedVector2Array([center - Vector2(4, 0), center - Vector2(0, 3), center + Vector2(4, 0), center + Vector2(0, 3), center - Vector2(4, 0)]), line, 1.0, true)
