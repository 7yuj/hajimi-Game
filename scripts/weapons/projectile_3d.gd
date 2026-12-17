extends Node3D

const Balance = preload("res://scripts/systems/balance_config.gd")
static var gravity: Dictionary = Balance.weapons.gravity_collapse.mode_parameters

## 多态 3D 弹道体：脉冲弹、光粒贯穿、智子散射、水滴弹射、浮游标记弹、二向封锁波、奇点球与敌方弹幕。

const MODE_IDS := {"singularity":"gravity_collapse", "piercing":"light_sniper", "scatter":"sophon_scatter",
	"ricochet":"droplet_resonance", "drone_mark_shot":"floating_sentry", "shockwave":"dimensional_blockade"}
var skills
var shot := {}
var reflected := false
var last_crit := false
var mode: String = "pulse"
var direction: Vector3 = Vector3.FORWARD
var speed: float
var damage: float
var crit_chance: float = Balance.units.player.crit
var pull_radius: float
var chain_ratio: float = 0.0
var echo_ratio: float = 0.0
var arena: Node = null
var arena_half: float = 13.5

var _pierce_left: int = 1
var _max_range: float = 0.0
var _knockback: float
var _bounces_left: int = 0
var _bounce_radius: float
var _bounce_retention: float
var _mark_seconds: float
var _wave_width: float
var _trap_seconds: float
var _trap_radius: float
var _slow_ratio: float

var _hit_ids: Dictionary = {}
var _ignore_eid: int = 0
var _traveled: float = 0.0
var _lifetime: float
var _in_vortex: bool = false
var _vortex_timer: float = 0.0
var _vortex_duration: float = gravity.vortex_seconds
var _tick_timer: float = 0.0
var _passive_timer := 0.0
var _hit_padding: float
var _echo_pending: bool = false
var _echo_timer: float = 0.0
var _visual_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _trail_mesh: MeshInstance3D
var _outer_glow_mesh: MeshInstance3D
var _visual_offset := Vector3.ZERO



func setup(params: Dictionary) -> void:
	mode = String(params.get("mode", "pulse"))
	var dir_var: Variant = params.get("direction", Vector3.FORWARD)
	direction = (dir_var if dir_var is Vector3 else Vector3.FORWARD).normalized()
	if direction.length() < 0.01:
		direction = Vector3.FORWARD
	var weapon: Dictionary = Balance.weapons[MODE_IDS.get(mode, "pulse_assault")]
	var config: Dictionary = Balance.units.enemy_orb if mode == "enemy_orb" else weapon.mode_parameters
	damage = float(params.get("damage", weapon.damage))
	if mode in ["pulse", "piercing", "drone_mark_shot", "ricochet", "scatter"]:
		_hit_padding = config.hit_padding
		_knockback = float(params.get("knockback", config.knockback))
	crit_chance = float(params.get("crit_chance", Balance.units.player.crit))
	pull_radius = float(params.get("pull_radius", Balance.weapons.gravity_collapse.pull_radius))
	chain_ratio = float(params.get("chain_ratio", 0.0))
	echo_ratio = float(params.get("echo_ratio", 0.0))
	arena = params.get("arena", null)
	arena_half = float(params.get("arena_half", 13.5))

	_pierce_left = int(params.get("pierce_count", 1))
	_max_range = float(params.get("max_range", 0.0))
	_bounces_left = int(params.get("bounce_count", 0))
	_bounce_radius = float(params.get("bounce_radius", Balance.weapons.droplet_resonance.mode_parameters.bounce_radius))
	_bounce_retention = float(params.get("bounce_damage_retention", Balance.weapons.droplet_resonance.mode_parameters.bounce_damage_retention))
	_mark_seconds = float(params.get("mark_seconds", Balance.weapons.floating_sentry.mode_parameters.mark_seconds))
	_wave_width = float(params.get("wave_width", Balance.weapons.dimensional_blockade.mode_parameters.wave_width))
	_trap_seconds = float(params.get("trap_seconds", Balance.weapons.dimensional_blockade.mode_parameters.trap_seconds))
	_trap_radius = float(params.get("trap_radius", Balance.weapons.dimensional_blockade.mode_parameters.trap_radius))
	_slow_ratio = float(params.get("slow_ratio", Balance.weapons.dimensional_blockade.mode_parameters.slow_ratio))

	speed = float(params.get("speed", config.projectile_speed))
	_lifetime = float(params.get("lifetime", config.lifetime))
	_build_visual()
	if params.has("visual_start"):
		_visual_offset = to_local(params.visual_start)
		_shift_visual(_visual_offset)


func _shift_visual(amount: Vector3) -> void:
	_visual_mesh.position += amount
	if _trail_mesh:
		_trail_mesh.position += amount
	if _ring_mesh:
		_ring_mesh.position += amount


func _build_visual() -> void:
	if _visual_mesh != null:
		return
	_visual_mesh = MeshInstance3D.new()
	_visual_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match mode:
		"pulse":
			var box := BoxMesh.new()
			box.size = Vector3(0.16, 0.16, 0.72)
			_visual_mesh.mesh = box
			mat.albedo_color = VfxManager.COL_CYAN
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_attach_trail(0.11, 0.85, Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.45), -0.62)
		"piercing":
			var box := BoxMesh.new()
			box.size = Vector3(0.13, 0.13, 1.45)
			_visual_mesh.mesh = box
			mat.albedo_color = VfxManager.COL_SNIPER_CORE
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_attach_trail(0.18, 2.2, Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, 0.62), -1.15)
		"scatter":
			var box := BoxMesh.new()
			box.size = Vector3(0.15, 0.15, 0.42)
			_visual_mesh.mesh = box
			mat.albedo_color = VfxManager.COL_SCATTER
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_attach_trail(0.10, 0.52, Color(VfxManager.COL_SCATTER.r, VfxManager.COL_SCATTER.g, VfxManager.COL_SCATTER.b, 0.42), -0.38)
		"ricochet":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.03
			cyl.bottom_radius = 0.22
			cyl.height = 0.72
			_visual_mesh.mesh = cyl
			mat.albedo_color = VfxManager.COL_DROPLET
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_visual_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
			var tail_alpha := clampf(0.35 + (_bounce_retention - 0.5) * 0.85, 0.35, 0.78)
			_attach_trail(0.14, 1.15, Color(VfxManager.COL_DROPLET.r, VfxManager.COL_DROPLET.g, VfxManager.COL_DROPLET.b, tail_alpha), -0.78)
		"drone_mark_shot":
			var box := BoxMesh.new()
			box.size = Vector3(0.18, 0.18, 0.65)
			_visual_mesh.mesh = box
			mat.albedo_color = VfxManager.COL_CYAN
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_attach_trail(0.11, 0.78, Color(VfxManager.COL_SENTRY_DARK.r, VfxManager.COL_SENTRY_DARK.g, VfxManager.COL_SENTRY_DARK.b, 0.50), -0.58)
		"shockwave":
			var box := BoxMesh.new()
			box.size = Vector3(_wave_width, 0.08, 0.44)
			_visual_mesh.mesh = box
			mat.albedo_color = Color(VfxManager.COL_BLOCKADE.r, VfxManager.COL_BLOCKADE.g, VfxManager.COL_BLOCKADE.b, 0.78)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_visual_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
			_attach_trail(_wave_width * 0.92, 0.75, Color(VfxManager.COL_BLOCKADE.r, VfxManager.COL_BLOCKADE.g, VfxManager.COL_BLOCKADE.b, 0.30), -0.52)
		"singularity":
			var sph := SphereMesh.new()
			sph.radius = 0.34
			sph.height = 0.68
			_visual_mesh.mesh = sph
			mat.albedo_color = VfxManager.COL_GRAVITY
			_ring_mesh = MeshInstance3D.new()
			_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var torus := TorusMesh.new()
			torus.inner_radius = 0.42
			torus.outer_radius = 0.56
			_ring_mesh.mesh = torus
			var ring_mat := StandardMaterial3D.new()
			ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ring_mat.albedo_color = Color(VfxManager.COL_GRAVITY_BRIGHT.r, VfxManager.COL_GRAVITY_BRIGHT.g, VfxManager.COL_GRAVITY_BRIGHT.b, 0.78)
			ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_ring_mesh.material_override = ring_mat
			add_child(_ring_mesh)
		_:
			var orb := SphereMesh.new()
			orb.radius = 0.21
			orb.height = 0.42
			_visual_mesh.mesh = orb
			mat.albedo_color = VfxManager.COL_DANGER
			_outer_glow_mesh = MeshInstance3D.new()
			_outer_glow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var glow := SphereMesh.new()
			glow.radius = 0.33
			glow.height = 0.66
			_outer_glow_mesh.mesh = glow
			var gmat := StandardMaterial3D.new()
			gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gmat.albedo_color = Color(VfxManager.COL_ENEMY_GLOW.r, VfxManager.COL_ENEMY_GLOW.g, VfxManager.COL_ENEMY_GLOW.b, 0.38)
			_outer_glow_mesh.material_override = gmat
			add_child(_outer_glow_mesh)
			_attach_trail(0.18, 0.55, Color(VfxManager.COL_ENEMY_GLOW.r, VfxManager.COL_ENEMY_GLOW.g, VfxManager.COL_ENEMY_GLOW.b, 0.42), -0.35)
	_visual_mesh.material_override = mat
	add_child(_visual_mesh)


func _attach_trail(width: float, length: float, color: Color, z_offset: float) -> void:
	_trail_mesh = MeshInstance3D.new()
	_trail_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = Vector3(width, minf(width, 0.14), length)
	_trail_mesh.mesh = box
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.albedo_color = Color(color.r, color.g, color.b, minf(color.a, 0.80))
	_trail_mesh.material_override = tmat
	_trail_mesh.look_at_from_position(Vector3.ZERO, direction, Vector3.UP)
	_trail_mesh.position = direction * z_offset
	add_child(_trail_mesh)


func _physics_process(delta: float) -> void:
	# Blend the art onto the existing collision path without changing point-blank hits.
	if not _visual_offset.is_zero_approx():
		var next := _visual_offset.move_toward(Vector3.ZERO, delta * speed * 0.65)
		_shift_visual(next - _visual_offset)
		_visual_offset = next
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
		var sm := float(arena.get_enemy_speed_multiplier_at(global_position, false))
		if arena.has_method("skill_field_scale"):
			sm *= arena.skill_field_scale(global_position, true)
		step_speed *= sm
		if _trail_mesh != null:
			# 低光速黑域内敌方弹幕拖尾拉长
			var stretch := 2.8 if sm < 0.75 else 1.0
			_trail_mesh.scale = Vector3(1.0, 1.0, stretch)
			_trail_mesh.position = direction * (-0.35 * stretch)
	elif mode == "singularity" and _ring_mesh != null:
		_ring_mesh.rotate_y(delta * 4.2)

	var prev_pos: Vector3 = global_position
	var step: Vector3 = direction * step_speed * delta
	global_position += step
	_traveled += step.length()
	_lifetime -= delta

	var hit_wall: bool = absf(global_position.x) >= arena_half or absf(global_position.z) >= arena_half
	var range_done: bool = _max_range > 0.0 and _traveled >= _max_range

	match mode:
		"pulse", "scatter", "drone_mark_shot":
			if mode == "scatter" and skills != null and shot.get("in_dome",false) and skills.ult_left > 0:
				if skills.reflect(self):
					queue_free()
					return
				range_done = false
			if _check_single_hit(prev_pos) or hit_wall or range_done or _lifetime <= 0.0:
				queue_free()
		"piercing":
			if skills != null:
				skills.pierce_step(self,prev_pos)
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
			if hit_wall or _traveled >= gravity.range or _lifetime <= 0.0 or _touches_any_enemy(gravity.contact_radius):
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
	last_crit = is_crit
	if skills != null:
		if base_dmg > 0.0 and is_instance_valid(enemy) and not enemy.is_dead:
			skills.basic_hit()
		base_dmg = skills.before_hit(self,enemy,base_dmg)
	var final_dmg: float = base_dmg * (float(Balance.units.player.crit_mult) if is_crit else 1.0)
	var hit_pos := enemy.global_position + Vector3(0.0, 0.65, 0.0)
	if enemy.has_method("take_damage"):
		enemy.take_damage(final_dmg, impulse_dir * kb, false, is_crit)
		if skills != null:
			skills.on_hit(self,enemy)
	# 高频脉冲突击（7.5/s）普攻与暴击共享 100ms 火花限流，暴击震屏/顿帧亦按 100ms 合并；非高频武器暴击保持即时触发
	var throttle := "pulse_hit" if mode == "pulse" else ""
	var spark_col := VfxManager.COL_AMBER if is_crit else _mode_spark_color()
	VfxManager.spawn_burst(hit_pos, spark_col, 15 if is_crit else 7, {
		"lifetime": 0.28 if is_crit else 0.22,
		"speed_min": 2.4 if is_crit else 1.8,
		"speed_max": 6.5 if is_crit else 4.6,
		"throttle_key": throttle,
	})
	if arena != null and arena.has_method("on_player_hit_feedback"):
		if not is_crit or mode != "pulse" or VfxManager.can_emit_throttled("pulse_crit_fx", 100):
			arena.on_player_hit_feedback(is_crit)
	return final_dmg


func _mode_spark_color() -> Color:
	match mode:
		"piercing":
			return VfxManager.COL_AMBER
		"scatter":
			return VfxManager.COL_SCATTER
		"ricochet":
			return VfxManager.COL_DROPLET
		"shockwave":
			return VfxManager.COL_BLOCKADE
		"singularity":
			return VfxManager.COL_GRAVITY_BRIGHT
		_:
			return VfxManager.COL_CYAN


func _check_single_hit(prev_pos: Vector3) -> bool:
	if arena == null or not arena.has_method("get_living_enemies"):
		return false
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= hit_r + _hit_padding:
			if _hit_ids.has(enemy.get_instance_id()):
				continue
			_hit_ids[enemy.get_instance_id()] = true
			var final_dmg: float = _apply_hit_damage(enemy, damage, direction, _knockback)
			if mode == "pulse" and last_crit and chain_ratio > 0.0:
				_trigger_pulse_chain(enemy, final_dmg * chain_ratio)
			elif mode == "scatter":
				if VfxManager.can_emit_throttled("scatter_kb", 90):
					var ring_r := clampf(0.8 + _knockback * 0.16, 1.0, 2.4)
					VfxManager.spawn_ring_wave(Vector3(enemy.global_position.x, 0.06, enemy.global_position.z), 0.25, ring_r, VfxManager.COL_SCATTER, 0.24, 0.22, false, Vector3.FORWARD, true)
					VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
			elif mode == "drone_mark_shot" and enemy.has_method("apply_mark"):
				enemy.apply_mark(_mark_seconds)
			_pierce_left -= 1
			if _pierce_left <= 0:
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
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= (hit_r + _hit_padding) * (1.0 + skills.pl.width_bonus if skills != null and skills.passive else 1.0):
			_hit_ids[eid] = true
			_apply_hit_damage(enemy, damage, direction, _knockback)
			var pierce_pos: Vector3 = enemy.global_position + Vector3(0.0, 1.05, 0.0)
			VfxManager.spawn_ring_wave(pierce_pos, 0.36, 1.85, VfxManager.COL_AMBER, 0.28, 0.18, true, direction)
			VfxManager.spawn_ring_wave(pierce_pos, 0.24, 1.25, VfxManager.COL_SNIPER_CORE, 0.24, 0.18, true, direction)
			VfxManager.spawn_burst(pierce_pos, VfxManager.COL_AMBER, 12, {
				"lifetime": 0.30, "direction": direction, "spread": 55.0,
				"speed_min": 3.0, "speed_max": 7.5,
			})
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
		if _segment_dist_xz(prev_pos, global_position, enemy.global_position) <= hit_r + _hit_padding:
			_apply_hit_damage(enemy, damage, direction, _knockback)
			_hit_ids[eid] = true
			if _bounces_left > 0:
				var next_target: Node3D = _find_ricochet_target(enemy, enemies)
				if next_target != null:
					var from_pos: Vector3 = enemy.global_position + Vector3(0.0, 0.65, 0.0)
					var to_pos: Vector3 = next_target.global_position + Vector3(0.0, 0.65, 0.0)
					if arena.has_method("spawn_beam_fx"):
						arena.spawn_beam_fx(from_pos, to_pos, Color(VfxManager.COL_DROPLET.r, VfxManager.COL_DROPLET.g, VfxManager.COL_DROPLET.b, 0.80), 0.07, 0.14)
					VfxManager.spawn_muzzle_flash(from_pos, to_pos - from_pos, VfxManager.COL_DROPLET, 0.09, 1.25)
					VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
					global_position = from_pos
					direction = Vector3(to_pos.x - from_pos.x, 0.0, to_pos.z - from_pos.z).normalized()
					if skills != null:
						skills.bounce(self,enemy)
					damage *= _bounce_retention
					_bounces_left -= 1
					_ignore_eid = eid
					_traveled = 0.0
					_lifetime = Balance.weapons.droplet_resonance.mode_parameters.bounce_lifetime
					_visual_offset = Vector3.ZERO
					if _visual_mesh != null:
						# 已入树子节点不可用 look_at_from_position(Vector3.ZERO,...) 否则会移回世界原点
						_visual_mesh.position = Vector3.ZERO
						_visual_mesh.look_at(global_position + direction, Vector3.UP)
						_visual_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
					if _trail_mesh != null:
						_trail_mesh.position = direction * -0.78
						_trail_mesh.look_at(global_position + _trail_mesh.position + direction, Vector3.UP)
					return false
			if skills != null:
				if _bounces_left <= 0 and skills.passive:
					skills.cut_hit(shot,enemy,skills.pl.return_damage)
				while _bounces_left > 0 and skills.beacon(self,enemy):
					if not is_instance_valid(enemy) or enemy.is_dead:
						break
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
		var canvas: bool = skills != null and skills.ult_left > 0 and skills.ultimate and skills.flat(enemy.global_position-skills.center).length() <= skills.u.radius
		if canvas or (absf(rel.dot(right)) <= _wave_width * 0.5 + hit_r and absf(rel.dot(direction)) <= Balance.weapons.dimensional_blockade.mode_parameters.wave_half_depth + hit_r):
			_hit_ids[eid] = true
			_apply_hit_damage(enemy, damage, direction, Balance.weapons.dimensional_blockade.mode_parameters.push)
			VfxManager.spawn_ring_wave(Vector3(enemy.global_position.x, 0.08, enemy.global_position.z), 0.3, 1.5, VfxManager.COL_BLOCKADE, 0.22, 0.20)
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)


func _trigger_pulse_chain(primary: Node3D, chain_dmg: float) -> void:
	var best: Node3D = null
	var best_dist: float = Balance.weapons.pulse_assault.mode_parameters.chain_radius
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
	VfxManager.spawn_vortex_suction_motes(global_position, pull_radius, VfxManager.COL_GRAVITY_BRIGHT)
	if arena != null and arena.has_method("get_living_enemies"):
		_passive_timer += delta
		var passive_tick: bool = skills != null and _passive_timer >= skills.p.interval
		if passive_tick:
			_passive_timer -= skills.p.interval
		var do_tick: bool = _tick_timer >= gravity.tick_interval
		if do_tick:
			_tick_timer -= gravity.tick_interval
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(global_position.x - enemy.global_position.x, 0.0, global_position.z - enemy.global_position.z)
			var dist: float = offset.length()
			if dist <= pull_radius and dist > gravity.pull_dead_zone and not enemy.is_boss:
				var resist: float = float(enemy.get("pull_resistance_scale")) if enemy.get("pull_resistance_scale") != null else 1.0
				var pull_step: Vector3 = offset.normalized() * gravity.pull_speed * resist * delta
				if enemy.has_method("apply_external_pull"):
					enemy.apply_external_pull(pull_step)
			if dist <= pull_radius and enemy.has_method("take_damage"):
				if passive_tick:
					skills.gravity_tick(self,enemy)
				if do_tick:
					if skills != null:
						skills.basic_hit()
					_gravity_hit(enemy,damage * gravity.tick_ratio,Vector3.ZERO,true)

	if _vortex_timer >= _vortex_duration:
		_detonate_singularity(damage, true)
		if echo_ratio > 0.0:
			_echo_pending = true
			_echo_timer = gravity.echo_delay
			if _visual_mesh != null:
				_visual_mesh.scale = Vector3(0.7, 0.7, 0.7)
		else:
			queue_free()


func _gravity_hit(enemy, amount: float, push: Vector3, allow_crit: bool) -> void:
	var crit := allow_crit and randf() < crit_chance
	if skills != null:
		amount *= skills.multiplier()
	enemy.take_damage(amount * (Balance.units.player.crit_mult if crit else 1.0), push, false,crit)


func _detonate_singularity(det_damage: float, trigger_feedback: bool) -> void:
	var radius: float = pull_radius * gravity.blast_scale
	if skills != null and trigger_feedback:
		var count := clampi(shot.hits.size()-1,0,skills.p.stack_cap)
		radius *= 1.0 + count*skills.p.radius_bonus
		det_damage *= 1.0 + count*skills.p.damage_bonus
	if arena != null and arena.has_method("get_living_enemies"):
		for enemy in arena.get_living_enemies():
			if not is_instance_valid(enemy):
				continue
			var offset := Vector3(enemy.global_position.x - global_position.x, 0.0, enemy.global_position.z - global_position.z)
			if offset.length() <= radius and enemy.has_method("take_damage"):
				var push: Vector3 = offset.normalized() * gravity.push if offset.length() > 0.05 else Vector3.ZERO
				if skills != null and trigger_feedback:
					skills.basic_hit()
				_gravity_hit(enemy,det_damage,push,trigger_feedback)
				if skills != null and trigger_feedback and enemy.is_dead:
					skills.child_well(enemy.global_position)
	if trigger_feedback and arena != null and arena.has_method("on_singularity_detonate"):
		arena.on_singularity_detonate(global_position)
	elif not trigger_feedback:
		# 回响二次爆发：独立冲击环 + 中度震屏
		VfxManager.spawn_ring_wave(Vector3(global_position.x, 0.12, global_position.z), 0.45, pull_radius * 1.15, VfxManager.COL_GRAVITY_BRIGHT, 0.32, 0.20)
		VfxManager.spawn_burst(global_position + Vector3(0.0, 0.5, 0.0), VfxManager.COL_GRAVITY, 16, {"lifetime": 0.40, "speed_min": 3.0, "speed_max": 7.0})
		VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)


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
