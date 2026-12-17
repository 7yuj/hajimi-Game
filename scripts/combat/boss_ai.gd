extends RefCounted

const Balance = preload("res://scripts/systems/balance_config.gd")

signal phase_changed(new_phase: int)

enum Event { WAIT, TELEGRAPH, FIRE }

static var PROFILES: Dictionary = Balance.units.boss_profiles
# Fan arcs include both endpoints. Rings deliberately omit the duplicated endpoint.
static var ATTACKS: Dictionary = Balance.units.attacks

var id: String
var profile: Dictionary
var phase := 0
var pattern := ""
var aim := Vector3.FORWARD
var windup_seconds := 0.0

var _time_left := 0.9
var _pattern_index := 0
var _winding_up := false


func _init(boss_id: String) -> void:
	id = "shelter_guardian" if boss_id.is_empty() else boss_id
	profile = PROFILES[id]


func update_health(fraction: float) -> void:
	if phase == 0 and fraction <= float(profile["phase_at"]):
		phase = 1
		_pattern_index = 0
		phase_changed.emit(phase)


func tick(delta: float, direction: Vector3) -> Event:
	_time_left -= delta
	if _time_left > 0.0:
		return Event.WAIT
	if _winding_up:
		_winding_up = false
		_time_left = float(profile["cooldown"][phase])
		return Event.FIRE
	var patterns: Array = profile["patterns"][phase]
	pattern = patterns[_pattern_index % patterns.size()]
	_pattern_index += 1
	aim = direction
	windup_seconds = float(profile["windup"][phase])
	_time_left = windup_seconds
	_winding_up = true
	return Event.TELEGRAPH


func movement(direction: Vector3, distance: float) -> Vector3:
	if _winding_up:
		return Vector3.ZERO
	match id:
		"broadcast_warden":
			if distance > 9.0:
				return direction
			if distance < 5.5:
				return -direction
			var side := 1.0 if phase == 0 else -1.0
			return direction.rotated(Vector3.UP, side * PI * 0.5)
		"deadline_sentinel":
			if distance > 7.5:
				return direction
			if distance < 3.5 and phase == 0:
				return -direction
			var offset := PI * (0.38 if phase == 0 else -0.24)
			return direction.rotated(Vector3.UP, offset)
	return direction


func is_winding_up() -> bool:
	return _winding_up


func get_windup_remaining() -> float:
	return maxf(_time_left, 0.0) if _winding_up else 0.0


func get_windup_progress() -> float:
	if not _winding_up:
		return 0.0
	return clampf(1.0 - _time_left / maxf(windup_seconds, 0.001), 0.0, 1.0)


func control_scale(key: String) -> float:
	return float(profile[key][phase])
