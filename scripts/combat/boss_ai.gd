extends RefCounted

signal phase_changed(new_phase: int)

enum Event { WAIT, TELEGRAPH, FIRE }

const PROFILES := {
	"shelter_guardian": {
		"name": "掩体守卫", "hp": 420.0, "speed": 3.6, "phase_at": 0.50,
		"windup": [0.55, 0.45], "cooldown": [1.65, 1.10],
		"patterns": [["ring"], ["charge", "ring_dense"]],
		"pull": [0.22, 0.15], "knockback": [0.15, 0.10], "hazard": [0.30, 0.24], "slow": [1.0, 0.75],
	},
	"broadcast_warden": {
		"name": "暗森中继官", "hp": 495.0, "speed": 3.9, "phase_at": 0.58,
		"windup": [0.62, 0.50], "cooldown": [1.40, 0.96],
		"patterns": [["broadcast_fan", "relay_cross"], ["broadcast_dense", "relay_cross"]],
		"pull": [0.28, 0.17], "knockback": [0.20, 0.12], "hazard": [0.32, 0.24], "slow": [0.90, 0.65],
	},
	"deadline_sentinel": {
		"name": "死线裁定者", "hp": 620.0, "speed": 4.2, "phase_at": 0.65,
		"windup": [0.70, 0.55], "cooldown": [1.25, 0.88],
		"patterns": [["fracture_sweep", "fracture_cross"], ["fracture_dense", "collapse_radial"]],
		"pull": [0.18, 0.08], "knockback": [0.14, 0.07], "hazard": [0.25, 0.16], "slow": [0.78, 0.50],
	},
}

# Fan arcs include both endpoints. Rings deliberately omit the duplicated endpoint.
const ATTACKS := {
	"ring": {"orbs": 6, "arc": 360.0, "damage": 14.0},
	"ring_dense": {"orbs": 8, "arc": 360.0, "damage": 14.0},
	"charge": {"orbs": 3, "arc": 28.0, "damage": 13.0, "impulse": 24.0},
	"broadcast_fan": {"orbs": 5, "arc": 68.0, "damage": 14.0},
	"broadcast_dense": {"orbs": 7, "arc": 94.0, "damage": 15.0},
	"relay_cross": {"orbs": 4, "arc": 360.0, "damage": 16.0, "offset": 30.0},
	"fracture_sweep": {"orbs": 6, "arc": 118.0, "damage": 15.0, "offset": 25.0},
	"fracture_cross": {"orbs": 4, "arc": 360.0, "damage": 17.0, "offset": 45.0},
	"fracture_dense": {"orbs": 8, "arc": 120.0, "damage": 16.0, "offset": -28.0},
	"collapse_radial": {"orbs": 10, "arc": 360.0, "damage": 16.0, "offset": 18.0},
}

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
	id = boss_id if PROFILES.has(boss_id) else "shelter_guardian"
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
