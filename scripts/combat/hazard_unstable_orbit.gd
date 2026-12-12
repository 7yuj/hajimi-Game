extends Node3D
## 失稳轨道机关：1.1 秒高对比度地面预警后触发轨道轰击，对敌造成高额伤害与击退，对玩家按比例生效。

const WARNING_SECONDS := 1.1
const BURST_SECONDS := 0.30

var radius: float = 3.4
var env_damage_mult: float = 0.0
var arena: Node = null

var _elapsed: float = 0.0
var _erupted: bool = false
var _fill_mesh: MeshInstance3D
var _crosshair: Node3D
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
	outer.name = "OuterRing"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.14
	torus.outer_radius = radius
	outer.mesh = torus
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.95)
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
	fmat.albedo_color = Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, 0.36)
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mesh.material_override = fmat
	add_child(_fill_mesh)

	_crosshair = Node3D.new()
	_crosshair.name = "Crosshair"
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.78)
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for rot_y in [0.0, PI * 0.5]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(radius * 1.85, 0.035, 0.10)
		bar.mesh = box
		bar.material_override = cmat
		bar.position = Vector3(0.0, 0.03, 0.0)
		bar.rotation.y = rot_y
		_crosshair.add_child(bar)
	add_child(_crosshair)

	_label = Label3D.new()
	_label.position = Vector3(0.0, 2.25, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 64
	_label.outline_size = 20
	_label.outline_modulate = Color(0.05, 0.012, 0.018, 1.0)
	_label.render_priority = 20
	_label.outline_render_priority = 19
	_label.modulate = Color("#FFE6DC")
	_label.text = "☄ 失稳轨道 1.1s"
	add_child(_label)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if not _erupted:
		var ratio: float = clampf(_elapsed / WARNING_SECONDS, 0.05, 1.0)
		if _fill_mesh != null:
			_fill_mesh.scale = Vector3(ratio, 1.0, ratio)
		if _crosshair != null:
			_crosshair.rotate_y(delta * 1.6)
			var cs := lerpf(1.1, 0.72, ratio)
			_crosshair.scale = Vector3(cs, 1.0, cs)
		if _label != null:
			_label.text = "☄ 失稳轨道 %.1fs" % maxf(WARNING_SECONDS - _elapsed, 0.0)
		if _elapsed >= WARNING_SECONDS:
			_erupt()
	else:
		if _elapsed >= WARNING_SECONDS + BURST_SECONDS:
			queue_free()


func _erupt() -> void:
	_erupted = true
	if _crosshair != null:
		_crosshair.visible = false
	if _fill_mesh != null:
		_fill_mesh.scale = Vector3(1.0, 16.0, 1.0)
	if _label != null:
		_label.text = "☄ 轨道坠击!"
	VfxManager.spawn_vertical_pillar(global_position, radius * 0.46, 14.0, VfxManager.COL_DANGER, VfxManager.COL_SNIPER_CORE, 0.12, true)
	VfxManager.spawn_ring_wave(global_position + Vector3(0.0, 0.08, 0.0), 0.35, radius * 1.15, VfxManager.COL_AMBER, 0.30, 0.22, false, Vector3.FORWARD, true)
	VfxManager.spawn_burst(global_position + Vector3(0.0, 0.35, 0.0), VfxManager.COL_DANGER, 18, {
		"lifetime": 0.40, "speed_min": 3.5, "speed_max": 8.0,
	})
	VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)

	if arena == null:
		return
	if arena.has_method("play_sfx"):
		arena.play_sfx("orbit", -8.0)
	if arena.has_method("get_living_enemies"):
		var mob_dmg: float = 78.0 * (1.0 + env_damage_mult)
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(enemy.global_position.x - global_position.x, 0.0, enemy.global_position.z - global_position.z)
			if offset.length() <= radius and enemy.has_method("take_damage"):
				var push: Vector3 = offset.normalized() * 6.5 if offset.length() > 0.05 else Vector3.FORWARD * 6.5
				enemy.take_damage(mob_dmg, push, true)

	if arena.has_method("get_player"):
		var player: Node3D = arena.get_player()
		if is_instance_valid(player):
			var dp: float = Vector2(global_position.x - player.global_position.x, global_position.z - player.global_position.z).length()
			if dp <= radius and player.has_method("take_damage"):
				var pmax: float = float(player.get("max_hp")) if player.get("max_hp") != null else 100.0
				player.take_damage(pmax * 0.14, true)
