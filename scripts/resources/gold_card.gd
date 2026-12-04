extends Resource

@export var id: String
@export var display_name: String
@export var weapon_id: String ## Empty means any weapon.
@export var effect_id: String
@export var magnitude: float
@export_range(0, 20) var max_copies: int ## Zero means repeatable.
