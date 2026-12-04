extends Node3D
## 低光速黑域机关：局部低光速气泡，内部敌方弹幕与怪物移速骤降 80%（Boss 减速 40%）。

var radius: float = 4.6


func setup(center: Vector3, r: float = 4.6) -> void:
	global_position = Vector3(center.x, 0.02, center.z)
	radius = r
	_build_visuals()


func _build_visuals() -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.12
	torus.outer_radius = radius
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(0.25, 0.58, 1.0, 0.9)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	add_child(ring)

	var dome := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 1.1
	dome.mesh = sph
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(0.18, 0.35, 0.85, 0.18)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dome.material_override = dmat
	add_child(dome)

	var label := Label3D.new()
	label.position = Vector3(0.0, 1.4, 0.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 38
	label.modulate = Color(0.55, 0.82, 1.0, 1.0)
	label.text = "低光速黑域 -80%"
	add_child(label)


func contains_point_xz(pos: Vector3) -> bool:
	return Vector2(global_position.x - pos.x, global_position.z - pos.z).length() <= radius
