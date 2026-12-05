extends Resource

@export var id: String
@export var display_name: String
@export var fire_mode: String
@export_range(1.0, 1000.0) var damage: float = 10.0
@export_range(0.1, 60.0) var shots_per_second: float = 1.0
@export_range(1, 100) var magazine_size: int = 1
@export_range(0.1, 10.0) var reload_seconds: float = 1.0
@export_range(0.0, 20.0) var pull_radius: float = 0.0
@export var mode_parameters: Dictionary
@export var milestone_bonuses: Array[Dictionary] ## Ordered by 5/10/15/20 nodes.
