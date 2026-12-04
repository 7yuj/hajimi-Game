extends Node3D

@onready var status_label: Label = $HUD/StatusLabel


func _ready() -> void:
	var platform := "Android/触控" if InputRouter.is_touch_mode else "PC/键鼠"
	status_label.text = "《三体：星际肉鸽》Godot 4.7.2 底座已就绪\n当前输入模式：%s | 当前枪械：%s | 科技节点：%d/160" % [
		platform,
		GameManager.get_weapon_tier_label(),
		SaveManager.get_total_tech_nodes(),
	]
