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
	torus.inner_radius = radius - 0.14
	torus.outer_radius = radius
	outer.mesh = torus
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.albedo_color = Color(0.86, 0.28, 1.0, 0.95)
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
	fmat.albedo_color = Color(0.75, 0.22, 0.96, 0.38)
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mesh.material_override = fmat
	add_child(_fill_mesh)

	_label = Label3D.new()
	_label.position = Vector3(0.0, 1.25, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 40
	_label.modulate = Color(0.95, 0.58, 1.0, 1.0)
	_label.text = "☄ 失稳轨道 1.1s"
	add_child(_label)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if not _erupted:
		var ratio: float = clampf(_elapsed / WARNING_SECONDS, 0.05, 1.0)
		if _fill_mesh != null:
			_fill_mesh.scale = Vector3(ratio, 1.0, ratio)
		if _label != null:
			_label.text = "☄ 失稳轨道 %.1fs" % maxf(WARNING_SECONDS - _elapsed, 0.0)
		if _elapsed >= WARNING_SECONDS:
			_erupt()
	else:
		if _elapsed >= WARNING_SECONDS + BURST_SECONDS:
			queue_free()


func _erupt() -> void:
	_erupted = true
	if _fill_mesh != null:
		_fill_mesh.scale = Vector3(1.0, 16.0, 1.0)
	if _label != null:
		_label.text = "☄ 轨道坠击!"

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
