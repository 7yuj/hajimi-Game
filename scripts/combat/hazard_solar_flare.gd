extends Node3D
## 太阳耀斑机关：1.5 秒高对比度地面预警后爆发高额灼烧（小怪高杀伤，玩家/Boss 按比例生效）。

const WARNING_SECONDS := 1.5
const BURST_SECONDS := 0.35

var radius: float = 4.2
var env_damage_mult: float = 0.0
var arena: Node = null

var _elapsed: float = 0.0
var _erupted: bool = false
var _fill_mesh: MeshInstance3D
var _label: Label3D


func setup(center: Vector3, r: float, env_mult: float, arena_node: Node) -> void:
	global_position = Vector3(center.x, 0.03, center.z)
	radius = r
	env_damage_mult = env_mult
	arena = arena_node
	_build_visuals()


func _build_visuals() -> void:
	if _fill_mesh != null:
		return
	var outer := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.15
	torus.outer_radius = radius
	outer.mesh = torus
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.albedo_color = Color(VfxManager.COL_FLARE_OUTER.r, VfxManager.COL_FLARE_OUTER.g, VfxManager.COL_FLARE_OUTER.b, 0.95)
	omat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer.material_override = omat
	add_child(outer)

	_fill_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.04
	_fill_mesh.mesh = cyl
	_fill_mesh.scale = Vector3(0.05, 1.0, 0.05)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(VfxManager.COL_FLARE_FILL.r, VfxManager.COL_FLARE_FILL.g, VfxManager.COL_FLARE_FILL.b, 0.38)
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mesh.material_override = fmat
	add_child(_fill_mesh)

	_label = Label3D.new()
	_label.position = Vector3(0.0, 1.75, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 64
	_label.outline_size = 20
	_label.outline_modulate = Color(0.04, 0.018, 0.012, 1.0)
	# Draw both passes after the translucent ground effects, even when the rings cross the text.
	_label.render_priority = 20
	_label.outline_render_priority = 19
	_label.modulate = Color("#FFF2CC")
	_label.text = "⚠ 太阳耀斑 1.5s"
	add_child(_label)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if not _erupted:
		var ratio := clampf(_elapsed / WARNING_SECONDS, 0.05, 1.0)
		if _fill_mesh != null:
			_fill_mesh.scale = Vector3(ratio, 1.0, ratio)
		if _label != null:
			_label.text = "⚠ 太阳耀斑 %.1fs" % maxf(WARNING_SECONDS - _elapsed, 0.0)
		if _elapsed >= WARNING_SECONDS:
			_erupt()
	else:
		if _elapsed >= WARNING_SECONDS + BURST_SECONDS:
			queue_free()


func _erupt() -> void:
	_erupted = true
	if _fill_mesh != null:
		_fill_mesh.scale = Vector3(1.0, 18.0, 1.0)
	if _label != null:
		_label.text = "☀ 耀斑爆发!"
	VfxManager.spawn_vertical_pillar(global_position, radius * 0.62, 10.5, VfxManager.COL_FLARE_OUTER, Color("#FFF7E8"), BURST_SECONDS, false)
	VfxManager.spawn_burst(global_position + Vector3(0.0, 0.45, 0.0), VfxManager.COL_FLARE_OUTER, 20, {
		"lifetime": 0.48, "speed_min": 3.2, "speed_max": 8.0, "gravity": Vector3(0.0, 2.2, 0.0),
	})

	if arena == null:
		return
	if arena.has_method("play_sfx"):
		arena.play_sfx("flare", -8.0)
	if arena.has_method("get_living_enemies"):
		var mob_dmg := 95.0 * (1.0 + env_damage_mult)
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var d := Vector2(global_position.x - enemy.global_position.x, global_position.z - enemy.global_position.z).length()
			if d <= radius and enemy.has_method("take_damage"):
				enemy.take_damage(mob_dmg, Vector3.ZERO, true)

	if arena.has_method("get_player"):
		var player: Node3D = arena.get_player()
		if is_instance_valid(player):
			var dp := Vector2(global_position.x - player.global_position.x, global_position.z - player.global_position.z).length()
			if dp <= radius and player.has_method("take_damage"):
				var pmax: float = float(player.get("max_hp")) if player.get("max_hp") != null else 100.0
				player.take_damage(pmax * 0.18, true)
