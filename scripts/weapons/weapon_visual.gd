extends Node3D
## Visual only. Keep the player's aim pivot independent of projectile collision and orbit movement.
const Models := preload("res://scripts/systems/model_loader.gd")

@export var offset := Vector3(0.02, -0.09, -0.61)
@export var visual_scale := 1.15
@export var satellite_scale := 2.2
@export var roll_degrees := -54.0

var _mount: BoneAttachment3D
var _fallback := false
var model: Node3D
var satellites: Array[Mesh] = []
var _front := Vector3.ZERO


func attach(pivot: Node3D) -> void:
	var skeleton: Skeleton3D
	var skeletons := pivot.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		skeleton = skeletons.front()
	var parent := pivot
	var previous := _mount
	_fallback = not (skeleton and skeleton.find_bone("ArmR") >= 0)
	_mount = null
	if not _fallback:
		if is_instance_valid(previous) and previous.get_parent() == skeleton:
			_mount = previous
		else:
			_mount = BoneAttachment3D.new()
			_mount.bone_name = "ArmR"
			_mount.set_meta(&"vfx_ignore", true)
			skeleton.add_child(_mount)
		parent = _mount
	if not get_parent():
		parent.add_child(self)
	elif get_parent() != parent:
		reparent(parent, false)
	if is_instance_valid(previous) and previous != _mount:
		previous.queue_free()
	_pose()


func _pose() -> void:
	position = offset + (Vector3(0.28, 1.14, 0.0) if _fallback else Vector3.ZERO)
	rotation_degrees.z = 0.0 if _fallback else roll_degrees
	scale = Vector3.ONE * visual_scale


func effect_position(fallback: Vector3) -> Vector3:
	return to_global(_front) if is_inside_tree() and model != null and not _front.is_zero_approx() else fallback


func equip(path: String) -> void:
	if is_instance_valid(model):
		model.free()
	satellites.clear()
	_front = Vector3.ZERO
	model = Models.instantiate_glb(path)
	if model == null:
		push_warning("Cannot load weapon visual: " + path)
		return
	name = "WeaponVisual"
	set_meta(&"vfx_ignore", true)
	_pose()
	add_child(model)
	# The showcase contains two stars. Reuse their meshes for the actual orbiting units.
	for label in ["Star_A", "Star_B"]:
		var star := model.find_child(label, true, false) as Node3D
		if star == null:
			continue
		var surface := star.find_child("*_Surface", true, false) as MeshInstance3D
		if surface != null and surface.mesh != null:
			satellites.append(surface.mesh)
			star.free()
	for part in model.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_enable_vertex_color(part)
		var bounds: AABB = part.get_aabb()
		var cursor: Node = part
		while cursor != self:
			if cursor is Node3D:
				bounds = cursor.transform * bounds
			cursor = cursor.get_parent()
		if bounds.position.z < _front.z:
			_front = Vector3(0.0, bounds.get_center().y, bounds.position.z)


func _enable_vertex_color(part: MeshInstance3D) -> void:
	# Godot can import COLOR_0 but leave it disabled when a palette texture is present.
	var mesh := part.mesh as ArrayMesh
	if not mesh:
		return
	var local_mesh: ArrayMesh
	for index in mesh.get_surface_count():
		if (mesh.surface_get_format(index) & Mesh.ARRAY_FORMAT_COLOR) == 0:
			continue
		var source := part.get_active_material(index) as StandardMaterial3D
		if source and not source.vertex_color_use_as_albedo:
			var colored := source.duplicate() as StandardMaterial3D
			colored.vertex_color_use_as_albedo = true
			if local_mesh == null:
				local_mesh = mesh.duplicate() as ArrayMesh
			local_mesh.surface_set_material(index, colored)
	if local_mesh:
		part.mesh = local_mesh


func satellite(index: int) -> MeshInstance3D:
	var body := MeshInstance3D.new()
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if satellites.is_empty():
		var box := BoxMesh.new()
		box.size = Vector3(0.32, 0.16, 0.38)
		body.mesh = box
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = VfxManager.COL_CYAN
		body.material_override = mat
	else:
		body.mesh = satellites[index % satellites.size()]
		body.scale = Vector3.ONE * satellite_scale
		body.rotation_degrees.z = -62.0
	return body
