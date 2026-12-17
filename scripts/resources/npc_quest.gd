extends Resource

@export var id: String
@export var npc_name: String
@export var material_id: String
@export_range(1, 4) var material_count: int = 1
@export var grants_gold_card: bool
