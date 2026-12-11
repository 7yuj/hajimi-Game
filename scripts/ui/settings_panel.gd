extends VBoxContainer

signal quality_changed(low_quality: bool)

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Graphics := preload("res://scripts/systems/graphics_settings.gd")
const Preferences := preload("res://scripts/systems/player_preferences.gd")
const SfxSynth := preload("res://scripts/audio/sfx_synth.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

var initial_focus: Control
var _save_notice: Label
var _sample_notice: Label
var _volume_save: Timer
var _sound: Node
var _grip: Texture2D
var _highlight_grip: Texture2D


func _ready() -> void:
	_grip = _make_grip(UI.SECONDARY)
	_highlight_grip = _make_grip(UI.CYAN)
	_volume_save = Timer.new()
	_volume_save.one_shot = true
	_volume_save.wait_time = 0.20
	add_child(_volume_save)
	_volume_save.timeout.connect(_save)
	_sound = SfxSynth.new()
	add_child(_sound)

	var sections := HBoxContainer.new()
	sections.add_theme_constant_override("separation", 16)
	add_child(sections)
	var display := _section(sections, "画面")
	var audio := _section(sections, "声音")

	var quality := _options(display, "Quality", "画质", ["高", "低"], int(Graphics.low_quality))
	quality.item_selected.connect(func(index: int):
		Graphics.low_quality = index == 1
		quality_changed.emit(Graphics.low_quality)
		_save()
	)
	initial_focus = quality
	var fps_index := Preferences.FPS_LIMITS.find(Engine.max_fps)
	var fps := _options(display, "FrameLimit", "帧率上限", ["不限", "30 FPS", "60 FPS"], maxi(fps_index, 0))
	fps.item_selected.connect(func(index: int):
		Engine.max_fps = Preferences.FPS_LIMITS[index]
		_save()
	)
	if not OS.has_feature("mobile"):
		var fullscreen := _toggle(display, "Fullscreen", "全屏", Preferences.is_fullscreen())
		fullscreen.toggled.connect(func(value: bool):
			Preferences.set_fullscreen(value)
			_save()
		)
		var vsync := _toggle(display, "VSync", "垂直同步", DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED)
		vsync.toggled.connect(func(value: bool):
			Preferences.set_vsync(value)
			_save()
		)
	_note(display, "保留预警和轮廓，减少阴影与次要特效。")

	_volume(audio, "MasterVolume", "主音量", &"Master")
	_volume(audio, "MusicVolume", "音乐音量", &"Music")
	_volume(audio, "SfxVolume", "音效音量", &"SFX")
	var mute := _toggle(audio, "Mute", "静音", Preferences.is_muted())
	mute.toggled.connect(func(value: bool):
		Preferences.set_muted(value)
		_save()
	)
	var sample := Button.new()
	sample.name = "PlaySample"
	sample.text = "试听音效"
	sample.custom_minimum_size.y = _row_height()
	sample.pressed.connect(_play_sample)
	audio.add_child(sample)
	_sample_notice = _note(audio, "音乐音量会用于后续配乐。")

	_save_notice = _note(self, "")
	_save_notice.hide()


func _section(parent: HBoxContainer, title: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	card.add_child(column)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_override("font", BOLD)
	heading.add_theme_font_size_override("font_size", UI.font_size(UI.SUBHEADING))
	heading.add_theme_color_override("font_color", UI.CYAN)
	column.add_child(heading)
	return column


func _row(parent: VBoxContainer, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = _row_height()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var caption := Label.new()
	caption.text = title
	caption.custom_minimum_size.x = 82.0 if OS.has_feature("mobile") else 76.0
	caption.add_theme_font_size_override("font_size", UI.font_size(UI.BODY_SIZE))
	row.add_child(caption)
	return row


func _row_height() -> float:
	return UI.TOUCH_TARGET if OS.has_feature("mobile") else 40.0


func _options(parent: VBoxContainer, id: String, title: String, items: Array[String], selected: int) -> OptionButton:
	var row := _row(parent, title)
	var option := OptionButton.new()
	option.name = id
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", UI.font_size(UI.BODY_SIZE))
	for item in items:
		option.add_item(item)
	option.select(selected)
	row.add_child(option)
	return option


func _toggle(parent: VBoxContainer, id: String, title: String, enabled: bool) -> CheckButton:
	var row := _row(parent, title)
	var toggle := CheckButton.new()
	toggle.name = id
	toggle.button_pressed = enabled
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.add_theme_icon_override("checked", _highlight_grip)
	toggle.add_theme_icon_override("unchecked", _grip)
	_toggle_caption(toggle, enabled)
	toggle.toggled.connect(func(value: bool): _toggle_caption(toggle, value))
	row.add_child(toggle)
	return toggle


func _toggle_caption(toggle: CheckButton, enabled: bool) -> void:
	toggle.text = "开启" if enabled else "关闭"
	toggle.add_theme_font_size_override("font_size", UI.font_size(UI.BODY_SIZE))


func _volume(parent: VBoxContainer, id: String, title: String, bus: StringName) -> void:
	var row := _row(parent, title)
	var slider := HSlider.new()
	slider.name = id
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = roundf(Preferences.get_volume(bus) * 100.0)
	slider.custom_minimum_size = Vector2(76, _row_height())
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.add_theme_icon_override("grabber", _grip)
	slider.add_theme_icon_override("grabber_highlight", _highlight_grip)
	row.add_child(slider)
	var percent := Label.new()
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	percent.custom_minimum_size.x = 50.0
	percent.text = "%d%%" % slider.value
	percent.add_theme_font_size_override("font_size", UI.font_size(UI.BODY_SIZE))
	percent.add_theme_color_override("font_color", UI.SECONDARY)
	row.add_child(percent)
	slider.value_changed.connect(func(value: float):
		Preferences.set_volume(bus, value * 0.01)
		percent.text = "%d%%" % value
		_volume_save.start()
	)


func _make_grip(color: Color) -> Texture2D:
	var side := 20 if OS.has_feature("mobile") else 14
	var icon := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	icon.fill(color)
	icon.fill_rect(Rect2i(1, 1, side - 2, side - 2), UI.RAISED.lerp(color, 0.64))
	return ImageTexture.create_from_image(icon)


func _note(parent: VBoxContainer, value: String) -> Label:
	var note := Label.new()
	note.text = value
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", UI.font_size(UI.SECONDARY_SIZE))
	note.add_theme_color_override("font_color", UI.SECONDARY)
	parent.add_child(note)
	return note


func _play_sample() -> void:
	if Preferences.is_muted() or Preferences.get_volume(&"Master") < 0.005 or Preferences.get_volume(&"SFX") < 0.005:
		_sample_notice.text = "已静音，请开启声音或调高音量。"
		return
	_sample_notice.text = "音乐音量会用于后续配乐。"
	_sound.play_sfx("pulse")


func _exit_tree() -> void:
	if _volume_save != null and _volume_save.time_left > 0.0:
		Preferences.save()


func _save() -> void:
	_volume_save.stop()
	var error := Preferences.save()
	if error != OK:
		_save_notice.text = "设置写入失败，本次调整仍会生效。"
		_save_notice.show()
	else:
		_save_notice.hide()
