extends Resource

@export var display_name: String
@export_range(100, 500) var enemy_strength_percent: int
@export_range(100, 500) var enemy_damage_percent: int
@export_range(0, 4) var simultaneous_hazards: int
@export_range(0, 4) var elite_affix_count: int
@export var affix_pool: PackedStringArray
@export var enemy_affix_weights: Dictionary
