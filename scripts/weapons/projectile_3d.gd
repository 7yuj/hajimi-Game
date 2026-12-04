extends Node3D
## 三态 3D 弹道体：脉冲突击高频粒子弹、引力坍缩奇点球（聚怪+引爆+回响）、敌方低光速弹幕。

var mode: String = "pulse" # "pulse", "singularity", "enemy_orb"
var direction: Vector3 = Vector3.FORWARD
var speed: float = 28.0
var damage: float = 12.0
var crit_chance: float = 0.08
var pull_radius: float = 4.0
var chain_ratio: float = 0.0
var echo_ratio: float = 0.0
var arena: Node = null
var arena_half: float = 13.5

var _traveled: float = 0.0
var _lifetime: float = 1.2
var _in_vortex: bool = false
var _vortex_timer: float = 0.0
var _vortex_duration: float = 1.05
var _tick_timer: float = 0.0
var _echo_pending: bool = false
var _echo_timer: float = 0.0
var _visual_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D


func setup(params: Dictionary) -> void:
	mode = String(params.get("mode", "pulse"))
	var dir_var: Variant = params.get("direction", Vector3.FORWARD)
	direction = (dir_var if dir_var is Vector3 else Vector3.FORWARD).normalized()
	if direction.length() < 0.01:
		direction = Vector3.FORWARD
	damage = float(params.get("damage", 12.0))
	crit_chance = float(params.get("crit_chance", 0.08))
	pull_radius = float(params.get("pull_radius", 4.0))
	chain_ratio = float(params.get("chain_ratio", 0.0))
	echo_ratio = float(params.get("echo_ratio", 0.0))
	arena = params.get("arena", null)
	arena_half = float(params.get("arena_half", 13.5))
	speed = float(params.get("speed", 28.0 if mode == "pulse" else (9.5 if mode == "singularity" else 9.0)))
	_lifetime = float(params.get("lifetime", 1.15 if mode == "pulse" else (3.5 if mode == "enemy_orb" else 1.2)))
	_build_visual()


func _build_visual() -> void:
	if _visual_mesh != null:
		return
	_visual_mesh = MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if mode == "pulse":
		var box := BoxMesh.new()
		box.size = Vector3(0.18, 0.18, 0.72)
		_visual_mesh.mesh = box
		mat.albedo_color = Color(0.25, 0.92, 1.0, 1.0)
		_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
	elif mode == "singularity":
		var sph := SphereMesh.new()
		sph.radius = 0.34
		sph.height = 0.68
		_visual_mesh.mesh = sph
		mat.albedo_color = Color(0.68, 0.28, 1.0, 1.0)
		_ring_mesh = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.42
		torus.outer_radius = 0.56
		_ring_mesh.mesh = torus
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.albedo_color = Color(0.82, 0.55, 1.0, 0.85)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ring_mesh.material_override = ring_mat
		add_child(_ring_mesh)
	else:
		var orb := SphereMesh.new()
		orb.radius = 0.24
		orb.height = 0.48
		_visual_mesh.mesh = orb
		mat.albedo_color = Color(1.0, 0.32, 0.18, 1.0)
	_visual_mesh.material_override = mat
	add_child(_visual_mesh)


func _physics_process(delta: float) -> void:
	if _echo_pending:
		_echo_timer -= delta
		if _echo_timer <= 0.0:
			_detonate_singularity(damage * echo_ratio, false)
			queue_free()
		return

	if mode == "singularity" and _in_vortex:
		_process_vortex(delta)
		return

	var step_speed := speed
	if mode == "enemy_orb" and arena != null and arena.has_method("get_enemy_speed_multiplier_at"):
		step_speed *= float(arena.get_enemy_speed_multiplier_at(global_position, false))

	var step := direction * step_speed * delta
	global_position += step
	_traveled += step.length()
	_lifetime -= delta

	var hit_wall := absf(global_position.x) >= arena_half or absf(global_position.z) >= arena_half
	if mode == "pulse":
		if _check_pulse_hit() or hit_wall or _lifetime <= 0.0:
			queue_free()
	elif mode == "singularity":
		if hit_wall or _traveled >= 8.5 or _lifetime <= 0.0 or _touches_any_enemy(0.75):
			_enter_vortex()
	else:
		if _check_enemy_orb_hit() or hit_wall or _lifetime <= 0.0:
			queue_free()


func _check_pulse_hit() -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var dist := Vector2(global_position.x - enemy.global_position.x, global_position.z - enemy.global_position.z).length()
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if dist <= hit_r + 0.35:
			var is_crit := randf() < crit_chance
			var final_dmg := damage * (1.5 if is_crit else 1.0)
			if enemy.has_method("take_damage"):
				enemy.take_damage(final_dmg, direction * 2.2, false)
			if arena.has_method("on_player_hit_feedback"):
				arena.on_player_hit_feedback(is_crit)
			if chain_ratio > 0.0:
				_trigger_pulse_chain(enemy, final_dmg * chain_ratio)
			return true
	return false


func _trigger_pulse_chain(primary: Node3D, chain_dmg: float) -> void:
	var best: Node3D = null
	var best_dist := 5.5
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy == primary:
			continue
		var d := Vector2(primary.global_position.x - enemy.global_position.x, primary.global_position.z - enemy.global_position.z).length()
		if d <= best_dist:
			best_dist = d
			best = enemy
	if best != null and best.has_method("take_damage"):
		best.take_damage(chain_dmg, Vector3.ZERO, false)
		if arena.has_method("spawn_chain_arc"):
			arena.spawn_chain_arc(primary.global_position + Vector3(0, 0.7, 0), best.global_position + Vector3(0, 0.7, 0))


func _touches_any_enemy(extra_radius: float) -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	for enemy in arena.get_living_enemies():
		if not is_instance_valid(enemy):
			continue
		var d := Vector2(global_position.x - enemy.global_position.x, global_position.z - enemy.global_position.z).length()
		if d <= extra_radius:
			return true
	return false


func _enter_vortex() -> void:
	_in_vortex = true
	_vortex_timer = 0.0
	_tick_timer = 0.0
	if _ring_mesh != null:
		_ring_mesh.scale = Vector3(pull_radius * 1.6, 1.0, pull_radius * 1.6)


func _process_vortex(delta: float) -> void:
	_vortex_timer += delta
	_tick_timer += delta
	if _ring_mesh != null:
		_ring_mesh.rotate_y(delta * 5.0)
	if arena != null and arena.has_method("get_living_enemies"):
		var do_tick := _tick_timer >= 0.35
		if do_tick:
			_tick_timer = 0.0
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(global_position.x - enemy.global_position.x, 0.0, global_position.z - enemy.global_position.z)
			var dist := offset.length()
			if dist <= pull_radius and dist > 0.25:
				var resist: float = float(enemy.get("pull_resistance_scale")) if enemy.get("pull_resistance_scale") != null else 1.0
				var pull_step := offset.normalized() * 7.5 * resist * delta
				if enemy.has_method("apply_external_pull"):
					enemy.apply_external_pull(pull_step)
			if do_tick and dist <= pull_radius and enemy.has_method("take_damage"):
				enemy.take_damage(damage * 0.12, Vector3.ZERO, false)

	if _vortex_timer >= _vortex_duration:
		_detonate_singularity(damage, true)
		if echo_ratio > 0.0:
			_echo_pending = true
			_echo_timer = 0.45
			if _visual_mesh != null:
				_visual_mesh.scale = Vector3(0.7, 0.7, 0.7)
		else:
			queue_free()


func _detonate_singularity(det_damage: float, trigger_feedback: bool) -> void:
	if arena != null and arena.has_method("get_living_enemies"):
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(enemy.global_position.x - global_position.x, 0.0, enemy.global_position.z - global_position.z)
			if offset.length() <= pull_radius * 1.05 and enemy.has_method("take_damage"):
				var push := offset.normalized() * 4.5 if offset.length() > 0.05 else Vector3.ZERO
				enemy.take_damage(det_damage, push, false)
	if trigger_feedback and arena != null and arena.has_method("on_singularity_detonate"):
		arena.on_singularity_detonate(global_position)


func _check_enemy_orb_hit() -> bool:
	if arena == null or not arena.has_method("get_player"):
		return false
	var player: Node3D = arena.get_player()
	if not is_instance_valid(player):
		return false
	var d := Vector2(global_position.x - player.global_position.x, global_position.z - player.global_position.z).length()
	if d <= 0.65:
		if player.has_method("take_damage"):
			player.take_damage(damage, false)
		return true
	return false
