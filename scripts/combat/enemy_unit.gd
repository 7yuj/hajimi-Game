extends CharacterBody3D
## 3D 敌方单位：近战突袭、远程弹幕、词缀精英与多阶段 Boss（含控制抗性）。

signal killed(enemy: Node3D, by_hazard: bool)

const ProjectileScene := preload("res://scenes/weapons/projectile_3d.tscn")

var archetype: String = "rusher" # "rusher", "sentinel", "elite", "boss"
var is_boss: bool = false
var max_hp: float = 42.0
var hp: float = 42.0
var move_speed: float = 4.6
var hit_radius: float = 0.65
var arena_half: float = 13.0

var pull_resistance_scale: float = 1.0
var knockback_resistance_scale: float = 1.0
var flare_damage_scale: float = 1.0

var arena: Node = null
var is_dead: bool = false

var _shoot_timer: float = 1.2
var _contact_timer: float = 0.0
var _boss_lunge_timer: float = 4.0
var _external_velocity: Vector3 = Vector3.ZERO
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D


func configure(kind: String, strength_pct: int, _affixes: Array, arena_node: Node) -> void:
	archetype = kind
	is_boss = kind == "boss"
	arena = arena_node
	var scale_mult := float(strength_pct) / 100.0
	match kind:
		"rusher":
			max_hp = 38.0 * scale_mult
			move_speed = 5.2
			hit_radius = 0.6
		"sentinel":
			max_hp = 44.0 * scale_mult
			move_speed = 3.4
			hit_radius = 0.65
		"elite":
			max_hp = 125.0 * scale_mult
			move_speed = 4.2
			hit_radius = 0.85
			pull_resistance_scale = 0.75
			knockback_resistance_scale = 0.65
		"boss":
			max_hp = 420.0 * scale_mult
			move_speed = 3.6
			hit_radius = 1.25
			pull_resistance_scale = 0.22
			knockback_resistance_scale = 0.15
			flare_damage_scale = 0.30
	hp = max_hp
	is_dead = false
	_build_visuals()


func _build_visuals() -> void:
	if _body_mesh != null:
		return
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = hit_radius
	col.shape = sph
	col.position = Vector3(0.0, hit_radius, 0.0)
	add_child(col)

	_body_mesh = MeshInstance3D.new()
	_body_mat = StandardMaterial3D.new()
	if archetype == "boss":
		var box := BoxMesh.new()
		box.size = Vector3(1.8, 2.0, 1.8)
		_body_mesh.mesh = box
		_body_mesh.position = Vector3(0.0, 1.0, 0.0)
		_body_mat.albedo_color = Color(0.88, 0.16, 0.34, 1.0)
	elif archetype == "elite":
		var box := BoxMesh.new()
		box.size = Vector3(1.1, 1.5, 1.1)
		_body_mesh.mesh = box
		_body_mesh.position = Vector3(0.0, 0.75, 0.0)
		_body_mat.albedo_color = Color(0.96, 0.72, 0.15, 1.0)
	elif archetype == "sentinel":
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.25
		cyl.bottom_radius = 0.52
		cyl.height = 1.3
		_body_mesh.mesh = cyl
		_body_mesh.position = Vector3(0.0, 0.65, 0.0)
		_body_mat.albedo_color = Color(0.92, 0.38, 0.24, 1.0)
	else:
		var box := BoxMesh.new()
		box.size = Vector3(0.8, 1.1, 0.8)
		_body_mesh.mesh = box
		_body_mesh.position = Vector3(0.0, 0.55, 0.0)
		_body_mat.albedo_color = Color(1.0, 0.52, 0.18, 1.0)
	_body_mesh.material_override = _body_mat
	add_child(_body_mesh)


func _physics_process(delta: float) -> void:
	if is_dead or arena == null or not arena.has_method("get_player"):
		return
	var player: Node3D = arena.get_player()
	if not is_instance_valid(player):
		return

	var speed_mult := 1.0
	if arena.has_method("get_enemy_speed_multiplier_at"):
		speed_mult = float(arena.get_enemy_speed_multiplier_at(global_position, is_boss))

	var to_player := Vector3(player.global_position.x - global_position.x, 0.0, player.global_position.z - global_position.z)
	var dist := to_player.length()
	var dir := to_player.normalized() if dist > 0.05 else Vector3.FORWARD

	var desired_vel := Vector3.ZERO
	if archetype == "rusher":
		desired_vel = dir * move_speed * speed_mult
	elif archetype == "sentinel":
		if dist > 8.0:
			desired_vel = dir * move_speed * speed_mult
		elif dist < 5.0:
			desired_vel = -dir * move_speed * 0.7 * speed_mult
	elif archetype == "elite":
		if dist > 6.5:
			desired_vel = dir * move_speed * speed_mult
	else:
		desired_vel = dir * move_speed * speed_mult
		_boss_lunge_timer -= delta * speed_mult
		if hp <= max_hp * 0.5 and _boss_lunge_timer <= 0.0:
			_boss_lunge_timer = 3.8
			_external_velocity += dir * 12.0

	velocity = desired_vel + _external_velocity
	_external_velocity = _external_velocity.lerp(Vector3.ZERO, clampf(delta * 6.0, 0.0, 1.0))
	move_and_slide()
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)
	global_position.y = 0.0

	if _contact_timer > 0.0:
		_contact_timer -= delta
	if dist <= hit_radius + 0.55 and _contact_timer <= 0.0:
		_contact_timer = 0.65
		if player.has_method("take_damage"):
			player.take_damage(12.0 if not is_boss else 18.0, false)

	if archetype in ["sentinel", "elite", "boss"]:
		_shoot_timer -= delta * speed_mult
		if _shoot_timer <= 0.0:
			_fire_pattern(dir)


func _fire_pattern(dir: Vector3) -> void:
	if archetype == "sentinel":
		_shoot_timer = 1.65
		_spawn_orb(dir, 10.0)
	elif archetype == "elite":
		_shoot_timer = 1.45
		for angle in [-0.24, 0.0, 0.24]:
			_spawn_orb(dir.rotated(Vector3.UP, angle), 12.0)
	else:
		var phase2 := hp <= max_hp * 0.5
		_shoot_timer = 1.15 if phase2 else 1.55
		var count := 8 if phase2 else 6
		for i in count:
			var angle := (TAU / float(count)) * float(i)
			_spawn_orb(dir.rotated(Vector3.UP, angle), 14.0)


func _spawn_orb(dir: Vector3, dmg: float) -> void:
	if arena == null:
		return
	var orb := ProjectileScene.instantiate()
	arena.add_child(orb)
	if arena.has_method("register_enemy_projectile"):
		arena.register_enemy_projectile(orb)
	orb.global_position = global_position + dir * (hit_radius + 0.35) + Vector3(0.0, 0.7, 0.0)
	orb.setup({
		"mode": "enemy_orb",
		"direction": dir,
		"damage": dmg,
		"arena": arena,
	})


func apply_external_pull(delta_pos: Vector3) -> void:
	global_position += delta_pos
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)


func apply_knockback(impulse: Vector3) -> void:
	_external_velocity += impulse * knockback_resistance_scale


func take_damage(amount: float, impulse: Vector3 = Vector3.ZERO, by_hazard: bool = false) -> void:
	if is_dead:
		return
	var dmg := amount * (flare_damage_scale if by_hazard else 1.0)
	hp = maxf(hp - dmg, 0.0)
	if impulse.length() > 0.01:
		apply_knockback(impulse)
	if hp <= 0.0:
		is_dead = true
		killed.emit(self, by_hazard)
		queue_free()
