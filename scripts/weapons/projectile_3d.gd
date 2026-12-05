extends Node3D
## 多态 3D 弹道体：脉冲弹、光粒贯穿、智子散射、水滴弹射、浮游标记弹、二向封锁波、奇点球与敌方弹幕。

var mode: String = "pulse"
var direction: Vector3 = Vector3.FORWARD
var speed: float = 28.0
var damage: float = 12.0
var crit_chance: float = 0.08
var pull_radius: float = 4.0
var chain_ratio: float = 0.0
var echo_ratio: float = 0.0
var arena: Node = null
var arena_half: float = 13.5

var _pierce_left: int = 1
var _max_range: float = 0.0
var _knockback: float = 2.2
var _bounces_left: int = 0
var _bounce_radius: float = 5.0
var _bounce_retention: float = 0.75
var _mark_seconds: float = 4.0
var _wave_width: float = 3.0
var _trap_seconds: float = 3.0
var _trap_radius: float = 2.1
var _slow_ratio: float = 0.30

var _hit_ids: Dictionary = {}
var _ignore_eid: int = 0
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

	_pierce_left = int(params.get("pierce_count", 1))
	_max_range = float(params.get("max_range", 0.0))
	_knockback = float(params.get("knockback", 2.2))
	_bounces_left = int(params.get("bounce_count", 0))
	_bounce_radius = float(params.get("bounce_radius", 5.0))
	_bounce_retention = float(params.get("bounce_damage_retention", 0.75))
	_mark_seconds = float(params.get("mark_seconds", 4.0))
	_wave_width = float(params.get("wave_width", 3.0))
	_trap_seconds = float(params.get("trap_seconds", 3.0))
	_trap_radius = float(params.get("trap_radius", 2.1))
	_slow_ratio = float(params.get("slow_ratio", 0.30))

	var default_speed: float = 28.0
	var default_life: float = 1.15
	match mode:
		"singularity":
			default_speed = 9.5
			default_life = 1.2
		"enemy_orb":
			default_speed = 9.0
			default_life = 3.5
		"piercing":
			default_speed = 47.0
			default_life = 0.85
		"scatter":
			default_speed = 26.0
			default_life = 0.55
		"ricochet":
			default_speed = 32.0
			default_life = 1.1
		"drone_mark_shot":
			default_speed = 30.0
			default_life = 1.0
		"shockwave":
			default_speed = 16.0
			default_life = 0.9
	speed = float(params.get("speed", default_speed))
	_lifetime = float(params.get("lifetime", default_life))
	_build_visual()


func _build_visual() -> void:
	if _visual_mesh != null:
		return
	_visual_mesh = MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match mode:
		"pulse":
			var box := BoxMesh.new()
			box.size = Vector3(0.18, 0.18, 0.72)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(0.25, 0.92, 1.0, 1.0)
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
		"piercing":
			var box := BoxMesh.new()
			box.size = Vector3(0.14, 0.14, 1.35)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(1.0, 0.95, 0.45, 1.0)
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
		"scatter":
			var box := BoxMesh.new()
			box.size = Vector3(0.16, 0.16, 0.42)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(0.45, 0.98, 0.88, 1.0)
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
		"ricochet":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.03
			cyl.bottom_radius = 0.22
			cyl.height = 0.72
			_visual_mesh.mesh = cyl
			mat.albedo_color = Color(0.88, 0.94, 1.0, 1.0)
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_visual_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		"drone_mark_shot":
			var box := BoxMesh.new()
			box.size = Vector3(0.20, 0.20, 0.65)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(0.30, 1.0, 0.72, 1.0)
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
		"shockwave":
			var box := BoxMesh.new()
			box.size = Vector3(_wave_width, 0.08, 0.48)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(0.75, 0.88, 1.0, 0.82)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
		"singularity":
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
		_:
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

	var step_speed: float = speed
	if mode == "enemy_orb" and arena != null and arena.has_method("get_enemy_speed_multiplier_at"):
		step_speed *= float(arena.get_enemy_speed_multiplier_at(global_position, false))

	var prev_pos: Vector3 = global_position
	var step: Vector3 = direction * step_speed * delta
	global_position += step
	_traveled += step.length()
	_lifetime -= delta

	var hit_wall: bool = absf(global_position.x) >= arena_half or absf(global_position.z) >= arena_half
	var range_done: bool = _max_range > 0.0 and _traveled >= _max_range

	match mode:
		"pulse", "scatter", "drone_mark_shot":
			if _check_single_hit(prev_pos) or hit_wall or range_done or _lifetime <= 0.0:
				queue_free()
		"piercing":
			if _check_piercing_hits(prev_pos) or hit_wall or _lifetime <= 0.0:
				queue_free()
		"ricochet":
			if _check_ricochet_hit(prev_pos) or hit_wall or _lifetime <= 0.0:
				queue_free()
		"shockwave":
			_check_shockwave_hits()
			if hit_wall or range_done or _lifetime <= 0.0:
				if arena != null and arena.has_method("spawn_blockade_trap"):
					arena.spawn_blockade_trap(Vector3(global_position.x, 0.0, global_position.z), _trap_radius, _trap_seconds, _slow_ratio)
				queue_free()
		"singularity":
			if hit_wall or _traveled >= 8.5 or _lifetime <= 0.0 or _touches_any_enemy(0.75):
				_enter_vortex()
		_:
			if _check_enemy_orb_hit() or hit_wall or _lifetime <= 0.0:
				queue_free()


func _segment_dist_xz(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var ap := Vector2(p.x - a.x, p.z - a.z)
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return ap.length()
	var t: float = clampf(ap.dot(ab) / len_sq, 0.0, 1.0)
	return (ap - ab * t).length()


func _apply_hit_damage(enemy: Node3D, base_dmg: float, impulse_dir: Vector3, kb: float) -> float:
	var is_crit: bool = randf() < crit_chance
	var final_dmg: float = base_dmg * (1.5 if is_crit else 1.0)
	if enemy.has_method("take_damage"):
		enemy.take_damage(final_dmg, impulse_dir * kb, false)
	if arena != null and arena.has_method("on_player_hit_feedback"):
		arena.on_player_hit_feedback(is_crit)
	return final_dmg


func _check_single_hit(prev_pos: Vector3) -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= hit_r + 0.35:
			var final_dmg: float = _apply_hit_damage(enemy, damage, direction, _knockback)
			if mode == "pulse" and chain_ratio > 0.0:
				_trigger_pulse_chain(enemy, final_dmg * chain_ratio)
			elif mode == "drone_mark_shot" and enemy.has_method("apply_mark"):
				enemy.apply_mark(_mark_seconds)
			return true
	return false


func _check_piercing_hits(prev_pos: Vector3) -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var eid: int = enemy.get_instance_id()
		if _hit_ids.has(eid):
			continue
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= hit_r + 0.38:
			_hit_ids[eid] = true
			_apply_hit_damage(enemy, damage, direction, _knockback)
			_pierce_left -= 1
			if _pierce_left <= 0:
				return true
	return false


func _check_ricochet_hit(prev_pos: Vector3) -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var eid: int = enemy.get_instance_id()
		if eid == _ignore_eid:
			continue
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= hit_r + 0.35:
			_apply_hit_damage(enemy, damage, direction, _knockback)
			_hit_ids[eid] = true
			if _bounces_left > 0:
				var next_target: Node3D = _find_ricochet_target(enemy, enemies)
				if next_target != null:
					var from_pos: Vector3 = enemy.global_position + Vector3(0.0, 0.65, 0.0)
					var to_pos: Vector3 = next_target.global_position + Vector3(0.0, 0.65, 0.0)
					if arena.has_method("spawn_beam_fx"):
						arena.spawn_beam_fx(from_pos, to_pos, Color(0.85, 0.95, 1.0, 0.95), 0.07, 0.12)
					global_position = from_pos
					direction = Vector3(to_pos.x - from_pos.x, 0.0, to_pos.z - from_pos.z).normalized()
					damage *= _bounce_retention
					_bounces_left -= 1
					_ignore_eid = eid
					_traveled = 0.0
					_lifetime = 1.0
					if _visual_mesh != null:
						_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
						_visual_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
					return false
			return true
	return false


func _find_ricochet_target(current: Node3D, enemies: Array) -> Node3D:
	var best_unhit: Node3D = null
	var best_unhit_d: float = _bounce_radius
	var best_any: Node3D = null
	var best_any_d: float = _bounce_radius
	for other in enemies:
		if not is_instance_valid(other) or other == current:
			continue
		var d: float = Vector2(other.global_position.x - current.global_position.x, other.global_position.z - current.global_position.z).length()
		if d > _bounce_radius:
			continue
		var oid: int = other.get_instance_id()
		if not _hit_ids.has(oid) and d < best_unhit_d:
			best_unhit_d = d
			best_unhit = other
		if d < best_any_d:
			best_any_d = d
			best_any = other
	return best_unhit if best_unhit != null else best_any


func _check_shockwave_hits() -> void:
	if arena == null or not arena.has_method("get_living_enemies"):
		return
	var right := Vector3(-direction.z, 0.0, direction.x)
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var eid: int = enemy.get_instance_id()
		if _hit_ids.has(eid):
			continue
		var rel := Vector3(enemy.global_position.x - global_position.x, 0.0, enemy.global_position.z - global_position.z)
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if absf(rel.dot(right)) <= _wave_width * 0.5 + hit_r and absf(rel.dot(direction)) <= 0.55 + hit_r:
			_hit_ids[eid] = true
			_apply_hit_damage(enemy, damage, direction, 4.2)


func _trigger_pulse_chain(primary: Node3D, chain_dmg: float) -> void:
	var best: Node3D = null
	var best_dist: float = 5.5
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy == primary:
			continue
		var d: float = Vector2(primary.global_position.x - enemy.global_position.x, primary.global_position.z - enemy.global_position.z).length()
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
		var d: float = Vector2(global_position.x - enemy.global_position.x, global_position.z - enemy.global_position.z).length()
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
		var do_tick: bool = _tick_timer >= 0.35
		if do_tick:
			_tick_timer = 0.0
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(global_position.x - enemy.global_position.x, 0.0, global_position.z - enemy.global_position.z)
			var dist: float = offset.length()
			if dist <= pull_radius and dist > 0.25:
				var resist: float = float(enemy.get("pull_resistance_scale")) if enemy.get("pull_resistance_scale") != null else 1.0
				var pull_step: Vector3 = offset.normalized() * 7.5 * resist * delta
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
				var push: Vector3 = offset.normalized() * 4.5 if offset.length() > 0.05 else Vector3.ZERO
				enemy.take_damage(det_damage, push, false)
	if trigger_feedback and arena != null and arena.has_method("on_singularity_detonate"):
		arena.on_singularity_detonate(global_position)


func _check_enemy_orb_hit() -> bool:
	if arena == null or not arena.has_method("get_player"):
		return false
	var player: Node3D = arena.get_player()
	if not is_instance_valid(player):
		return false
	var d: float = Vector2(global_position.x - player.global_position.x, global_position.z - player.global_position.z).length()
	if d <= 0.65:
		if player.has_method("take_damage"):
			player.take_damage(damage, false)
		return true
	return false
