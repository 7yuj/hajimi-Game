extends Node
## 原子存档管理器：负责节点边界单局恢复与科技点防重复结算。

const SAVE_VERSION := 1
const META_PATH := "user://save_meta.json"
const RUN_PATH := "user://save_run.json"

var meta_data: Dictionary = {
	"version": SAVE_VERSION,
	"tech_points": 0,
	"red_map_unlocked": false,
	"branch_nodes": {}, # weapon_id -> purchased_count (0..20)
	"settled_run_ids": [],
}


func _ready() -> void:
	load_meta()


func get_total_tech_nodes() -> int:
	var total := 0
	for count in meta_data.get("branch_nodes", {}).values():
		total += int(count)
	return total


func get_unlocked_character_milestones() -> int:
	return int(floor(get_total_tech_nodes() / 15.0))


func load_meta() -> void:
	if not FileAccess.file_exists(META_PATH):
		return
	var text := FileAccess.get_file_as_string(META_PATH)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		meta_data.merge(parsed, true)


func save_meta() -> void:
	var file := FileAccess.open(META_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(meta_data, "\t"))


func settle_run_tech_points(run_id: String, earned_points: int) -> bool:
	var settled: Array = meta_data.get("settled_run_ids", [])
	if run_id in settled or earned_points <= 0:
		return false
	meta_data["tech_points"] = int(meta_data.get("tech_points", 0)) + earned_points
	settled.append(run_id)
	meta_data["settled_run_ids"] = settled
	save_meta()
	return true
