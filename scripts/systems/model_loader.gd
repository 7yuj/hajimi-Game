extends RefCounted
## 运行时 .glb 双保险加载器：优先走 Godot 导入缓存，无 .godot 缓存时自动用 GLTFDocument 直接解析原始 .glb。


static func instantiate_glb(res_path: String) -> Node3D:
	if _has_imported_scene(res_path):
		var packed: Resource = ResourceLoader.load(res_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Node3D:
				return inst as Node3D
			inst.free()
	return instantiate_glb_direct(res_path)


static func _has_imported_scene(res_path: String) -> bool:
	var metadata := ConfigFile.new()
	if metadata.load(res_path + ".import") == OK:
		var imported_path := String(metadata.get_value("remap", "path", ""))
		return not imported_path.is_empty() and FileAccess.file_exists(imported_path)
	return not FileAccess.file_exists(res_path) and ResourceLoader.exists(res_path, "PackedScene")


static func instantiate_glb_direct(res_path: String) -> Node3D:
	if not FileAccess.file_exists(res_path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null
	var err := doc.append_from_buffer(bytes, res_path.get_base_dir(), state)
	if err != OK:
		return null
	var root: Node = doc.generate_scene(state)
	return root as Node3D


static func find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found: AnimationPlayer = find_animation_player(child)
		if found != null:
			return found
	return null


static func resolve_anim_name(player: AnimationPlayer, short_name: String) -> StringName:
	if player == null:
		return &""
	if player.has_animation(short_name):
		return StringName(short_name)
	for anim_name in player.get_animation_list():
		var s: String = String(anim_name)
		if s.ends_with("/" + short_name) or s == short_name:
			return anim_name
	return &""


static func apply_material_overlay(root: Node, mat: Material) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		(root as MeshInstance3D).material_overlay = mat
	for child in root.get_children():
		apply_material_overlay(child, mat)
