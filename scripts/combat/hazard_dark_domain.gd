extends Node3D
## 低光速黑域机关：局部低光速气泡，内部敌方弹幕与怪物移速骤降 80%（Boss 减速 40%）。

var radius: float = 4.6
var _motes: CPUParticles3D = null


func setup(center: Vector3, r: float = 4.6) -> void:
	global_position = Vector3(center.x, 0.02, center.z)
	radius = r
	_build_visuals()


func _build_visuals() -> void:
	var ring := MeshInstance3D.new()
	ring.name = "BoundaryRing"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.12
	torus.outer_radius = radius
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(VfxManager.COL_DARK_DOMAIN_RING.r, VfxManager.COL_DARK_DOMAIN_RING.g, VfxManager.COL_DARK_DOMAIN_RING.b, 0.90)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	add_child(ring)

	var dome := MeshInstance3D.new()
	dome.name = "DomainDome"
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 1.1
	dome.mesh = sph
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(VfxManager.COL_DARK_DOMAIN_DOME.r, VfxManager.COL_DARK_DOMAIN_DOME.g, VfxManager.COL_DARK_DOMAIN_DOME.b, 0.22)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dome.material_override = dmat
	add_child(dome)

	_motes = VfxManager.create_dark_domain_particles(radius)
	add_child(_motes)

	var label := Label3D.new()
	label.position = Vector3(0.0, 1.4, 0.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 57
	label.pixel_size = 0.0055
	label.outline_size = 18
	label.outline_modulate = Color(0.05, 0.018, 0.04, 1.0)
	label.render_priority = 18
	label.outline_render_priority = 17
	label.modulate = Color("#F5C4E0")
	label.text = "低光速黑域 -80%"
	add_child(label)


func set_low_quality(enabled: bool) -> void:
	if _motes != null:
		var allowed: bool = bool(_motes.get_meta(&"_vfx_budget_allowed", true))
		_motes.visible = (not enabled) and allowed
		_motes.emitting = (not enabled) and allowed


func contains_point_xz(pos: Vector3) -> bool:
	return Vector2(global_position.x - pos.x, global_position.z - pos.z).length() <= radius
