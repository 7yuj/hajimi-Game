extends CharacterBody3D
## 3D 俯视角玩家控制器：高响应移动、冲刺无敌帧与取消后摇、双端瞄准与护盾回充。

signal health_changed(hp: float, max_hp: float, shield: float, max_shield: float)
signal dash_changed(charges: int, max_charges: int, cooldown_ratio: float)
signal player_died

const WeaponScript := preload("res://scripts/weapons/weapon_controller.gd")

var max_hp: float = 100.0
var hp: float = 100.0
var max_shield: float = 35.0
var shield: float = 35.0
var base_move_speed: float = 8.2
var arena_half: float = 13.0

var max_dash_charges: int = 1
var dash_charges: int = 1
var dash_cooldown: float = 0.85
var dash_recharge_timer: float = 0.0
var dash_duration: float = 0.18
var dash_speed: float = 22.0
var dash_timer: float = 0.0
var dash_dir: Vector3 = Vector3.FORWARD
var is_dashing: bool = false

var invuln_timer: float = 0.0
var post_hit_iframes: float = 0.0
var wave_boost_timer: float = 0.0
var is_dead: bool = false

var has_emergency_shield: bool = false
var _emergency_used: bool = false
var has_hazard_resistance: bool = false
var has_shield_recovery: bool = false
var shield_on_kill_ratio: float = 0.0

var aim_direction: Vector3 = Vector3.FORWARD
var camera: Camera3D = null
var arena: Node = null
var weapon: Node3D = null

var _visual_pivot: Node3D
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D


func _ready() -> void:
	_build_visuals()
	weapon = WeaponScript.new()
	weapon.name = "WeaponController"
	add_child(weapon)


func _build_visuals() -> void:
	if _visual_pivot != null:
		return
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.4
	col.shape = cap
	col.position = Vector3(0.0, 0.7, 0.0)
	add_child(col)

	_visual_pivot = Node3D.new()
	add_child(_visual_pivot)

	_body_mesh = MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.38
	mesh.height = 1.35
	_body_mesh.mesh = mesh
	_body_mesh.position = Vector3(0.0, 0.7, 0.0)
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.22, 0.76, 0.96, 1.0)
	_body_mesh.material_override = _body_mat
	_visual_pivot.add_child(_body_mesh)

	var barrel := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.18, 0.16, 0.65)
	barrel.mesh = box
	barrel.position = Vector3(0.0, 0.82, -0.45)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.95, 0.95, 1.0, 1.0)
	barrel.material_override = bmat
	_visual_pivot.add_child(barrel)


func apply_run_modifiers(mods: Dictionary, arena_node: Node, cam: Camera3D) -> void:
	arena = arena_node
	camera = cam
	max_hp = 100.0 + float(mods.get("bonus_hp", 0.0))
	hp = max_hp
	max_shield = 35.0 + float(mods.get("bonus_shield", 0.0))
	shield = max_shield
	base_move_speed = 8.2 * (1.0 + float(mods.get("move_speed_percent", 0.0)) / 100.0)
	max_dash_charges = 2 if bool(mods.get("has_double_dash", false)) else 1
	dash_charges = max_dash_charges
	dash_cooldown = 0.85 * (1.0 - float(mods.get("dash_cdr", 0.0)))
	has_emergency_shield = bool(mods.get("has_emergency_shield", false))
	has_hazard_resistance = bool(mods.get("has_hazard_resistance", false))
	has_shield_recovery = bool(mods.get("has_shield_recovery", false))
	shield_on_kill_ratio = float(mods.get("shield_on_kill_ratio", 0.0))
	_emergency_used = false
	is_dead = false
	if weapon != null:
		weapon.configure(mods, arena)
	health_changed.emit(hp, max_hp, shield, max_shield)
	dash_changed.emit(dash_charges, max_dash_charges, 1.0)


func is_invulnerable() -> bool:
	return invuln_timer > 0.0 or post_hit_iframes > 0.0


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	if invuln_timer > 0.0:
		invuln_timer = maxf(invuln_timer - delta, 0.0)
	if post_hit_iframes > 0.0:
		post_hit_iframes = maxf(post_hit_iframes - delta, 0.0)
	if wave_boost_timer > 0.0:
		wave_boost_timer = maxf(wave_boost_timer - delta, 0.0)

	if dash_charges < max_dash_charges:
		dash_recharge_timer += delta
		if dash_recharge_timer >= dash_cooldown:
			dash_recharge_timer = 0.0
			dash_charges += 1
		dash_changed.emit(dash_charges, max_dash_charges, dash_recharge_timer / maxf(dash_cooldown, 0.05))

	var move_vec := InputRouter.get_move_vector()
	var move_3d := Vector3(move_vec.x, 0.0, move_vec.y)
	aim_direction = InputRouter.get_aim_direction(camera, global_position, aim_direction)
	if _visual_pivot != null and aim_direction.length() > 0.05:
		_visual_pivot.look_at(global_position + aim_direction, Vector3.UP)

	if dash_charges > 0 and not is_dashing and InputRouter.consume_buffered(&"dash"):
		_start_dash(move_3d)

	if weapon != null and not weapon.is_reloading and weapon.current_ammo < weapon.max_ammo and InputRouter.consume_buffered(&"reload"):
		weapon.start_reload()

	if is_dashing:
		dash_timer -= delta
		velocity = dash_dir * dash_speed * (1.35 if wave_boost_timer > 0.0 else 1.0)
		if dash_timer <= 0.0:
			is_dashing = false
	else:
		var speed_scale := 1.35 if wave_boost_timer > 0.0 else 1.0
		if weapon != null and weapon.post_fire_recovery > 0.0:
			speed_scale *= 0.65
		velocity = move_3d * base_move_speed * speed_scale
		if InputRouter.is_shooting() and weapon != null:
			weapon.try_fire(aim_direction)

	move_and_slide()
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)
	global_position.y = 0.0
	_update_visual_tint()


func _start_dash(move_3d: Vector3) -> void:
	is_dashing = true
	dash_timer = dash_duration
	invuln_timer = 0.22
	dash_charges -= 1
	dash_recharge_timer = 0.0
	dash_dir = move_3d.normalized() if move_3d.length() > 0.1 else aim_direction.normalized()
	if weapon != null:
		weapon.cancel_recovery_on_dash()
	if arena != null and arena.has_method("is_aligned_with_gravity_wave"):
		if arena.is_aligned_with_gravity_wave(global_position, dash_dir):
			wave_boost_timer = 1.2
	dash_changed.emit(dash_charges, max_dash_charges, 0.0)


func take_damage(amount: float, is_hazard: bool = false) -> bool:
	if is_dead or is_invulnerable() or amount <= 0.0:
		return false
	var dmg := amount * (0.75 if (is_hazard and has_hazard_resistance) else 1.0)
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(hp - dmg, 0.0)
	if has_emergency_shield and not _emergency_used and hp > 0.0 and hp <= max_hp * 0.25:
		_emergency_used = true
		shield = minf(max_shield, shield + 30.0)
		invuln_timer = maxf(invuln_timer, 0.6)
	post_hit_iframes = 0.25
	health_changed.emit(hp, max_hp, shield, max_shield)
	if hp <= 0.0:
		is_dead = true
		player_died.emit()
	return true


func restore_full() -> void:
	hp = max_hp
	shield = max_shield
	health_changed.emit(hp, max_hp, shield, max_shield)


func on_enemy_killed() -> void:
	var restore := max_shield * shield_on_kill_ratio
	if has_shield_recovery:
		restore += 2.0
	if restore > 0.0:
		shield = minf(max_shield, shield + restore)
		health_changed.emit(hp, max_hp, shield, max_shield)


func _update_visual_tint() -> void:
	if _body_mat == null:
		return
	if is_invulnerable():
		_body_mat.albedo_color = Color(0.85, 0.98, 1.0, 1.0)
	else:
		_body_mat.albedo_color = Color(0.22, 0.76, 0.96, 1.0)
