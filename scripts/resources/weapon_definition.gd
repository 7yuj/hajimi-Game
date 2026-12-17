extends Resource
## L3 binds the model and mode. Only the per-run copy receives technology and card bonuses.

const Balance = preload("res://scripts/systems/balance_config.gd")

@export var id: String:
	set(value):
		id = value
		if not id.is_empty():
			var row: Dictionary = Balance.weapons[id]
			damage = row.damage
			shots_per_second = row.shots_per_second
			magazine_size = int(row.magazine_size)
			reload_seconds = row.reload_seconds
			recovery_seconds = row.recovery_seconds
			pull_radius = row.get("pull_radius", 0.0)
			mode_parameters = row.mode_parameters
			var milestones: Array[Dictionary] = []
			milestones.assign(row.milestone_bonuses)
			milestones.make_read_only()
			milestone_bonuses = milestones
@export var display_name: String
@export var fire_mode: String
@export_file("*.glb") var model_path: String

var damage: float
var shots_per_second: float
var magazine_size: int
var reload_seconds: float
var recovery_seconds: float
var pull_radius: float
var mode_parameters: Dictionary
var milestone_bonuses: Array[Dictionary]
