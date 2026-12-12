extends RefCounted

const Graphics := preload("res://scripts/systems/graphics_settings.gd")
const PATH := "user://player_preferences.cfg"
static var config_path: String = PATH
const AUDIO_BUSES := [&"Master", &"Music", &"SFX"]
const FPS_LIMITS := [0, 30, 60]

static var field_guide_seen: bool = false


static func restore() -> void:
	var config := ConfigFile.new()
	if config.load(config_path) != OK:
		return
	Graphics.low_quality = bool(config.get_value("display", "low_quality", false))
	field_guide_seen = bool(config.get_value("onboarding", "field_guide_seen", false))
	var fps := int(config.get_value("display", "fps", Engine.max_fps))
	if fps in FPS_LIMITS:
		Engine.max_fps = fps
	if not OS.has_feature("mobile") and DisplayServer.get_name() != "headless":
		if config.has_section_key("display", "vsync"):
			set_vsync(bool(config.get_value("display", "vsync")))
		if config.has_section_key("display", "fullscreen"):
			set_fullscreen(bool(config.get_value("display", "fullscreen")))
	for bus in AUDIO_BUSES:
		set_volume(bus, float(config.get_value("audio", bus, 1.0)))
	set_muted(bool(config.get_value("audio", "muted", false)))


static func save() -> Error:
	var config := ConfigFile.new()
	config.set_value("display", "low_quality", Graphics.low_quality)
	config.set_value("onboarding", "field_guide_seen", field_guide_seen)
	config.set_value("display", "fps", Engine.max_fps)
	if not OS.has_feature("mobile") and DisplayServer.get_name() != "headless":
		config.set_value("display", "vsync", DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED)
		config.set_value("display", "fullscreen", is_fullscreen())
	for bus in AUDIO_BUSES:
		config.set_value("audio", bus, get_volume(bus))
	config.set_value("audio", "muted", is_muted())
	return config.save(config_path)


static func get_volume(bus: StringName) -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus)))


static func set_volume(bus: StringName, volume: float) -> void:
	var db := linear_to_db(clampf(volume, 0.0001, 1.0))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus), db)


static func is_muted() -> bool:
	return AudioServer.is_bus_mute(0)


static func set_muted(value: bool) -> void:
	AudioServer.set_bus_mute(0, value)


static func is_fullscreen() -> bool:
	var mode := DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


static func set_fullscreen(value: bool) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)


static func set_vsync(value: bool) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if value else DisplayServer.VSYNC_DISABLED)
