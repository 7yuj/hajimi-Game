extends Node3D

const Balance = preload("res://scripts/systems/balance_config.gd")
## 武器控制器：绑定 RunContent 的 8 大武器流派（自动脉冲、蓄力贯穿、扇面散射、升温激光、奇点聚怪、水滴弹射、浮游标记、二向封锁）。

signal ammo_changed(current: int, max_ammo: int, is_reloading: bool, reload_progress: float)
signal fired(weapon_id: String, aim_dir: Vector3)

const ProjectileScene := preload("res://scenes/weapons/projectile_3d.tscn")

const Visual := preload("res://scripts/weapons/weapon_visual.gd")
const Content := preload("res://scripts/resources/mvp/run_content.tres")
var visual := Visual.new()
var _mode: Dictionary
var _recovery_seconds: float

var weapon_id: String = "pulse_assault"
var fire_mode: String = "automatic"
var base_damage: float
var shots_per_second: float
var max_ammo: int
var current_ammo: int
var reload_ring_segments: int = 2
var reload_duration: float
var pull_radius: float
var damage_mult: float = 1.0
var crit_chance: float = Balance.units.player.crit
var chain_ratio: float = 0.0
var echo_ratio: float = 0.0

var proj_speed: float
var charge_duration: float
var pierce_count: int
var pellet_count: int
var spread_degrees: float
var scatter_range: float
var scatter_knockback: float
var beam_range: float
var heat_ramp_seconds: float
var max_heat_damage_bonus: float
var bounce_count: int
var bounce_radius: float
var bounce_damage_retention: float
var max_drones: int
var drone_rate: float
var mark_seconds: float
var drone_damage_ratio: float
var wave_width: float
var shockwave_range: float
var trap_seconds: float
var trap_radius: float
var trap_slow_ratio: float

var fire_cooldown: float = 0.0
var post_fire_recovery: float = 0.0
var is_reloading: bool = false
var reload_elapsed: float = 0.0

var _charge_elapsed: float = 0.0
var _beam_heat: float = 0.0
var _beam_active: bool = false
var _drone_orbit_angle: float = 0.0
var _drones: Array[Dictionary] = []
var _beam_mesh: MeshInstance3D = null
var _beam_halo: MeshInstance3D = null
var _charge_line: MeshInstance3D = null
var _charge_ring: MeshInstance3D = null
var _charge_ready_notified: bool = false
var held := true
var drones_deployed := false

var skills
var _shot := {}
var arena: Node = null


func _ready() -> void:
	add_child(visual)


func configure(mods: Dictionary, arena_node: Node) -> void:
	arena = arena_node
	weapon_id = String(mods.get("weapon_id", "pulse_assault"))
	var wdef: Resource = mods.get("weapon_def", null)
	if wdef == null:
		wdef = Content.weapons[0]
		for candidate in Content.weapons:
			if candidate.id == weapon_id:
				wdef = candidate
				break
	weapon_id = wdef.id
	fire_mode = wdef.fire_mode
	base_damage = wdef.damage
	shots_per_second = wdef.shots_per_second
	max_ammo = wdef.magazine_size
	reload_duration = wdef.reload_seconds
	pull_radius = wdef.pull_radius
	_recovery_seconds = wdef.recovery_seconds
	_mode = wdef.mode_parameters
	visual.equip(wdef.model_path)
	var effects: Dictionary = mods.get("weapon_effects", {})
	var mag_bonus: int = int(effects.get("magazine_bonus", 0))
	reload_ring_segments = 2 + (1 if mag_bonus > 0 else 0)
	damage_mult = float(mods.get("damage_mult", 1.0))
	crit_chance = float(mods.get("crit_chance", Balance.units.player.crit))
	chain_ratio = float(mods.get("chain_ratio", 0.0))
	echo_ratio = float(mods.get("echo_ratio", 0.0))

	if fire_mode != "beam":
		proj_speed = _mode.projectile_speed
	match fire_mode:
		"charged_piercing":
			charge_duration = _mode.charge_seconds / (1.0 + float(effects.get("charge_speed_bonus", 0.0)))
			pierce_count = int(_mode.pierce_count) + int(effects.get("pierce_bonus", 0))
		"scatter":
			pellet_count = int(_mode.pellet_count) + int(effects.get("pellet_bonus", 0))
			spread_degrees = _mode.spread_degrees * maxf(1.0 - float(effects.get("spread_reduction", 0.0)), 0.35)
			scatter_range = _mode.range
			scatter_knockback = _mode.knockback * (1.0 + float(effects.get("knockback_bonus", 0.0)))
		"beam":
			beam_range = _mode.range + float(effects.get("beam_range_bonus", 0.0))
			heat_ramp_seconds = _mode.heat_ramp_seconds / (1.0 + float(effects.get("heat_ramp_speed_bonus", 0.0)))
			max_heat_damage_bonus = _mode.max_heat_damage_bonus + float(effects.get("heat_damage_bonus", 0.0))
		"ricochet":
			bounce_count = int(_mode.bounce_count) + int(effects.get("bounce_bonus", 0))
			bounce_radius = _mode.bounce_radius + float(effects.get("bounce_radius_bonus", 0.0))
			bounce_damage_retention = clampf(_mode.bounce_damage_retention + float(effects.get("bounce_retention_bonus", 0.0)), 0.2, 1.0)
		"drone_mark":
			max_drones = int(_mode.max_drones) + int(effects.get("drone_bonus", 0))
			drone_rate = _mode.drone_rate * (1.0 + float(effects.get("drone_rate_bonus", 0.0)))
			mark_seconds = _mode.mark_seconds + float(effects.get("mark_seconds_bonus", 0.0))
			drone_damage_ratio = _mode.drone_damage_ratio
		"shockwave_trap":
			wave_width = _mode.wave_width + float(effects.get("wave_width_bonus", 0.0))
			shockwave_range = _mode.range
			trap_seconds = _mode.trap_seconds + float(effects.get("trap_seconds_bonus", 0.0))
			trap_radius = _mode.trap_radius + float(effects.get("trap_radius_bonus", 0.0))
			trap_slow_ratio = clampf(_mode.slow_ratio + float(effects.get("trap_slow_bonus", 0.0)), 0.1, 0.75)

	current_ammo = max_ammo
	is_reloading = false
	reload_elapsed = 0.0
	fire_cooldown = 0.0
	post_fire_recovery = 0.0
	_charge_elapsed = 0.0
	_beam_heat = 0.0
	_beam_active = false
	_rebuild_mode_helpers()
	# Create the mode-specific meshes at entry rather than on the first attack.
	if fire_mode == "beam":
		_ensure_beam_mesh()
	if fire_mode == "charged_piercing":
		_ensure_charge_line()
	ammo_changed.emit(current_ammo, max_ammo, is_reloading, 0.0)


func set_held(value: bool) -> void:
	held = value
	visual.visible = held
	if held and fire_mode == "drone_mark":
		drones_deployed = true
	for entry in _drones:
		entry.node.visible = drones_deployed
	if not held:
		stop_firing()
		if fire_mode == "beam" and skills != null:
			# A stowed laser cools naturally; it cannot complete a perfect vent.
			# Preserve hot_lock and remaining overheat progress so swapping cannot skip or extend penalty.
			if skills.hot_lock and is_reloading:
				var remaining_ratio := clampf(1.0 - reload_elapsed / maxf(reload_duration, 0.05), 0.0, 1.0)
				skills.heat = minf(skills.heat, remaining_ratio)
				_beam_heat = skills.heat
			is_reloading = false
			reload_elapsed = 0.0
			skills.perfect = false
	elif fire_mode == "beam" and skills != null and skills.hot_lock:
		reload_duration = maxf(0.05, float(skills.geo.overheat_lock_seconds))
		var heat_elapsed := clampf((1.0 - skills.heat) * reload_duration, 0.0, reload_duration)
		var kept_elapsed := reload_elapsed if is_reloading else 0.0
		reload_elapsed = clampf(maxf(heat_elapsed, kept_elapsed), 0.0, reload_duration)
		if reload_elapsed >= reload_duration - 0.00001:
			skills.heat = 0.0
			_beam_heat = 0.0
			skills.hot_lock = false
			skills.perfect = false
			is_reloading = false
			reload_elapsed = 0.0
			current_ammo = max_ammo
			ammo_changed.emit(current_ammo, max_ammo, false, 0.0)
		else:
			skills.heat = clampf(1.0 - reload_elapsed / reload_duration, 0.0, 1.0)
			_beam_heat = skills.heat
			is_reloading = true
			skills.perfect = false
			current_ammo = 0
			ammo_changed.emit(current_ammo, max_ammo, true, reload_elapsed / reload_duration)


func resource_snapshot() -> Dictionary:
	return {
		"ammo": current_ammo,
		"reloading": is_reloading,
		"reload_progress": clampf(reload_elapsed / maxf(0.05, reload_duration), 0.0, 1.0),
		"reload_span": reload_duration,
		"fire_cooldown": fire_cooldown,
		"fire_recovery": post_fire_recovery,
		"beam_ramp": _beam_heat,
		"drones_deployed": drones_deployed,
	}


func restore_resources(saved: Dictionary) -> void:
	current_ammo = clampi(saved.get("ammo", max_ammo), 0, max_ammo)
	is_reloading = saved.get("reloading", false)
	if is_reloading:
		reload_duration = maxf(0.05, saved.get("reload_span", reload_duration))
	reload_elapsed = clampf(saved.get("reload_progress", 0.0), 0.0, 1.0) * reload_duration
	fire_cooldown = saved.get("fire_cooldown", 0.0)
	post_fire_recovery = saved.get("fire_recovery", 0.0)
	_beam_heat = saved.get("beam_ramp", 0.0)
	drones_deployed = saved.get("drones_deployed", false)
	if fire_mode == "beam" and skills != null:
		skills.hot_lock = skills.hot_lock or (is_reloading and skills.heat >= 1.0)
		if skills.hot_lock and is_reloading:
			var remaining_ratio := clampf(1.0 - reload_elapsed / maxf(reload_duration, 0.05), 0.0, 1.0)
			skills.heat = minf(skills.heat, remaining_ratio)
			_beam_heat = skills.heat


func cool_stowed_beam(dt: float) -> void:
	if fire_mode != "beam" or skills == null or held or skills.ult_left > 0.0:
		return
	var decay: float = Balance.skills.dual_weapon.stowed_heat_decay_per_second * dt
	skills.heat = maxf(0.0, skills.heat - decay)
	_beam_heat = maxf(0.0, _beam_heat - decay)
	if skills.hot_lock:
		if skills.heat <= 0.00001:
			skills.heat = 0.0
			_beam_heat = 0.0
			skills.hot_lock = false
			current_ammo = max_ammo
		else:
			current_ammo = 0
	else:
		skills.hot_lock = skills.heat >= 1.0
		current_ammo = maxi(1 if skills.heat < 1.0 else 0, floori((1.0-skills.heat)*max_ammo + 0.00001))


func _rebuild_mode_helpers() -> void:
	for d in _drones:
		var n: Node3D = d.get("node")
		if is_instance_valid(n):
			n.visible = false
			n.queue_free()
	_drones.clear()
	if _beam_mesh != null:
		_beam_mesh.visible = false
	if _beam_halo != null:
		_beam_halo.visible = false
	if _charge_line != null:
		_charge_line.visible = false
	if _charge_ring != null:
		_charge_ring.visible = false
	_charge_ready_notified = false

	if fire_mode == "drone_mark":
		for i in max_drones:
			var drone := Node3D.new()
			drone.add_child(visual.satellite(i))
			var halo := MeshInstance3D.new()
			halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var torus := TorusMesh.new()
			torus.rings = 20
			torus.ring_segments = 6
			torus.inner_radius = 0.24
			torus.outer_radius = 0.30
			halo.mesh = torus
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hmat.albedo_color = Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.55)
			halo.material_override = hmat
			drone.add_child(halo)
			add_child(drone)
			_drones.append({"node": drone, "cooldown": _mode.initial_stagger * float(i), "angle_offset": TAU * float(i) / float(maxi(max_drones, 1))})


func _ensure_beam_mesh() -> void:
	if _beam_mesh != null:
		return
	_beam_mesh = MeshInstance3D.new()
	_beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = Vector3(0.14, 0.14, 1.0)
	_beam_mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.80)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mesh.material_override = mat
	_beam_mesh.visible = false
	add_child(_beam_mesh)

	_beam_halo = MeshInstance3D.new()
	_beam_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hbox := BoxMesh.new()
	hbox.size = Vector3(0.32, 0.32, 1.0)
	_beam_halo.mesh = hbox
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.albedo_color = Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.26)
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_halo.material_override = hmat
	_beam_halo.visible = false
	add_child(_beam_halo)


func _ensure_charge_line() -> void:
	if _charge_line != null:
		return
	_charge_line = MeshInstance3D.new()
	_charge_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.05, 1.0)
	_charge_line.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_charge_line.material_override = mat
	_charge_line.visible = false
	add_child(_charge_line)

	_charge_ring = MeshInstance3D.new()
	_charge_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.34
	_charge_ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, 0.80)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_charge_ring.material_override = rmat
	_charge_ring.visible = false
	add_child(_charge_ring)


func _physics_process(delta: float) -> void:
	if fire_cooldown > 0.0:
		fire_cooldown = maxf(fire_cooldown - delta, 0.0)
	if post_fire_recovery > 0.0:
		post_fire_recovery = maxf(post_fire_recovery - delta, 0.0)
	if is_reloading:
		reload_elapsed += delta
		var progress: float = clampf(reload_elapsed / maxf(reload_duration, 0.05), 0.0, 1.0)
		if fire_mode == "beam" and skills != null and skills.hot_lock:
			var remaining_ratio := clampf(1.0 - progress, 0.0, 1.0)
			skills.heat = remaining_ratio
			_beam_heat = remaining_ratio
		ammo_changed.emit(current_ammo, max_ammo, true, progress)
		if reload_elapsed >= reload_duration:
			is_reloading = false
			reload_elapsed = 0.0
			current_ammo = max_ammo
			if skills != null:
				skills.reloaded()
			ammo_changed.emit(current_ammo, max_ammo, false, 0.0)
	if not _drones.is_empty() and (skills == null or skills.loadout == null or drones_deployed):
		_update_drones(delta)


func _update_drones(delta: float) -> void:
	if arena != null and arena.has_method("is_combat_locked") and arena.is_combat_locked():
		return
	if skills != null and not skills.running:
		return
	_drone_orbit_angle += delta * 2.4
	for d in _drones:
		var node: Node3D = d["node"]
		if not is_instance_valid(node):
			continue
		var angle: float = _drone_orbit_angle + float(d["angle_offset"])
		node.position = Vector3(cos(angle) * 1.35, 1.05, sin(angle) * 1.35)
		d["cooldown"] = maxf(float(d["cooldown"]) - delta, 0.0)
		if float(d["cooldown"]) <= 0.0 and arena != null and arena.has_method("get_living_enemies"):
			var target: Node3D = _pick_drone_target(node.global_position)
			if target != null and target.has_method("take_damage"):
				var speed_factor := 1.0
				if skills != null:
					speed_factor = skills.drone_attack(target)
				else:
					target.take_damage(base_damage * damage_mult * drone_damage_ratio, Vector3.ZERO, false)
				d["cooldown"] = 1.0 / maxf(drone_rate*speed_factor, 0.2)
				if arena.has_method("spawn_beam_fx"):
					arena.spawn_beam_fx(node.global_position, target.global_position + Vector3(0.0, 0.65, 0.0), Color(VfxManager.COL_SENTRY_DARK.r, VfxManager.COL_SENTRY_DARK.g, VfxManager.COL_SENTRY_DARK.b, 0.80), 0.06, 0.10)
				VfxManager.spawn_muzzle_flash(node.global_position, target.global_position - node.global_position, VfxManager.COL_CYAN, 0.05, 0.6)
				if arena.has_method("play_sfx"):
					arena.play_sfx("drone_shot", -13.0)


func _pick_drone_target(origin: Vector3) -> Node3D:
	var best_marked: Node3D = null
	var best_marked_d: float = _mode.seek_radius
	var best_any: Node3D = null
	var best_any_d: float = _mode.seek_radius
	var enemies: Array = arena.get_living_enemies()
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.get("archetype") == null:
			continue
		var d: float = Vector2(enemy.global_position.x - origin.x, enemy.global_position.z - origin.z).length()
		if d > _mode.seek_radius:
			continue
		if skills != null and is_instance_valid(skills.primary) and enemy == skills.primary and enemy.is_marked():
			return enemy
		if enemy.has_method("is_marked") and enemy.is_marked():
			if d < best_marked_d:
				best_marked_d = d
				best_marked = enemy
		elif d < best_any_d:
			best_any_d = d
			best_any = enemy
	return best_marked if best_marked != null else best_any


func start_reload() -> void:
	if not held or is_reloading or current_ammo >= max_ammo:
		return
	if skills != null and fire_mode == "beam":
		if skills.ult_left > 0:
			return
		reload_duration = skills.vent_time()
	is_reloading = true
	reload_elapsed = 0.0
	_charge_elapsed = 0.0
	_stop_beam()
	if _charge_line != null:
		_charge_line.visible = false
	if _charge_ring != null:
		_charge_ring.visible = false
	_charge_ready_notified = false
	ammo_changed.emit(current_ammo, max_ammo, true, 0.0)


func cancel_recovery_on_dash() -> void:
	post_fire_recovery = 0.0


func on_dash_interrupt() -> void:
	post_fire_recovery = 0.0
	_charge_elapsed = 0.0
	if _charge_line != null:
		_charge_line.visible = false
	if _charge_ring != null:
		_charge_ring.visible = false
	_charge_ready_notified = false
	_stop_beam()


func _stop_beam() -> void:
	_beam_active = false
	if _beam_mesh != null:
		_beam_mesh.visible = false
	if _beam_halo != null:
		_beam_halo.visible = false


func update_trigger(is_pressing: bool, aim_dir: Vector3, delta: float) -> void:
	var dir: Vector3 = _flat_dir(aim_dir)
	if not held or (skills != null and not skills.running):
		return
	if fire_mode == "charged_piercing":
		var duration: float = skills.time_to_charge(charge_duration) if skills != null else charge_duration
		if is_pressing and not is_reloading:
			if current_ammo <= 0:
				start_reload()
				return
			if fire_cooldown <= 0.0:
				_charge_elapsed += delta
				_ensure_charge_line()
				var ratio: float = clampf(_charge_elapsed / maxf(duration, 0.001), 0.05, 1.0)
				_charge_line.visible = true
				_charge_line.position = dir * (0.75 + 4.5 * ratio) + Vector3(0.0, 0.55, 0.0)
				var line_w: float = lerpf(1.75, 0.65, ratio)
				_charge_line.scale = Vector3(line_w, 1.0, 9.0 * ratio)
				_charge_line.look_at(global_position + _charge_line.position + dir, Vector3.UP)
				var cl_mat := _charge_line.material_override as StandardMaterial3D
				if cl_mat != null:
					cl_mat.albedo_color = Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, lerpf(0.35, 0.80, ratio))
				if _charge_ring != null:
					_charge_ring.visible = true
					_charge_ring.position = to_local(_effect_origin(dir))
					_charge_ring.look_at(global_position + _charge_ring.position + dir, Vector3.UP)
					_charge_ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
					var ring_s: float = lerpf(2.2, 0.65, ratio)
					_charge_ring.scale = Vector3(ring_s, 1.0, ring_s)
				if ratio >= 0.92 and not _charge_ready_notified:
					_charge_ready_notified = true
					VfxManager.spawn_ring_wave(_effect_origin(dir), 1.05, 0.22, VfxManager.COL_AMBER, 0.14, 0.18, true, dir)
				if _charge_elapsed >= duration and skills == null:
					_charge_elapsed = 0.0
					_charge_line.visible = false
					if _charge_ring != null:
						_charge_ring.visible = false
					_charge_ready_notified = false
					_consume_and_fire(dir, 1.0)
		else:
			if _charge_elapsed >= duration * _mode.min_charge and not is_reloading and current_ammo > 0 and fire_cooldown <= 0.0:
				var scale_dmg: float = lerpf(_mode.charge_floor, 1.0, clampf(_charge_elapsed / maxf(duration, 0.001), 0.0, 1.0))
				_charge_elapsed = 0.0
				if _charge_line != null:
					_charge_line.visible = false
				if _charge_ring != null:
					_charge_ring.visible = false
				_charge_ready_notified = false
				_consume_and_fire(dir, scale_dmg)
			else:
				_charge_elapsed = 0.0
				if _charge_line != null:
					_charge_line.visible = false
				if _charge_ring != null:
					_charge_ring.visible = false
				_charge_ready_notified = false
		return

	if fire_mode == "beam":
		if is_pressing and not is_reloading:
			if current_ammo <= 0:
				_stop_beam()
				start_reload()
				return
			_beam_active = true
			_beam_heat = clampf(_beam_heat + delta / maxf(heat_ramp_seconds, 0.08), 0.0, 1.0)
			# 每帧均按实时命中距离截断激光视觉，避免非伤害帧回弹满射程闪烁
			var live_hit := _compute_beam_hit(dir)
			if skills != null and skills.ult_left > 0:
				live_hit.dist = beam_range
			_update_beam_visual(dir, float(live_hit["dist"]))
			if fire_cooldown <= 0.0:
				_consume_and_fire(dir, 1.0)
		else:
			_stop_beam()
			if not (skills != null and skills.hot_lock):
				_beam_heat = 1.0 if skills != null and skills.ult_left > 0 else maxf(_beam_heat - delta * _mode.ramp_decay, 0.0)
		return

	if is_pressing:
		try_fire(dir)


func stop_firing() -> void:
	_stop_beam()
	_charge_elapsed = 0.0
	if _charge_line != null:
		_charge_line.visible = false
	if _charge_ring != null:
		_charge_ring.visible = false
	_charge_ready_notified = false


func _effect_origin(dir: Vector3) -> Vector3:
	return visual.effect_position(global_position + dir * 0.8 + Vector3(0.0, 0.65, 0.0))


func _update_beam_visual(dir: Vector3, length: float) -> void:
	_ensure_beam_mesh()
	_beam_mesh.visible = true
	# The combat ray stays centered. Only the visible beam connects to the animated model.
	var end := dir * (0.75 + length) + Vector3(0.0, 0.65, 0.0)
	var start := to_local(_effect_origin(dir))
	if (end - start).dot(dir) < 0.05:
		start = end - dir * 0.2
	dir = (end - start).normalized()
	length = start.distance_to(end)
	_beam_mesh.position = start + dir * (length * 0.5)
	var width_scale: float = lerpf(1.0, 2.2, _beam_heat)
	if skills != null and skills.ult_left > 0:
		width_scale *= 1.0+skills.u.width_bonus
	_beam_mesh.scale = Vector3(width_scale, width_scale, maxf(length, 0.2))
	_beam_mesh.look_at(global_position + _beam_mesh.position + dir, Vector3.UP)
	var hot_col := VfxManager.COL_CYAN.lerp(Color("#FFF3DE"), _beam_heat)
	var mat := _beam_mesh.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = Color(hot_col.r, hot_col.g, hot_col.b, 0.80)
	if _beam_halo != null:
		_beam_halo.visible = true
		_beam_halo.position = _beam_mesh.position
		var overload_mult: float = 1.45 if _beam_heat >= 0.92 else 1.0
		_beam_halo.scale = Vector3(width_scale * overload_mult, width_scale * overload_mult, maxf(length, 0.2))
		_beam_halo.look_at(global_position + _beam_halo.position + dir, Vector3.UP)
		var hmat := _beam_halo.material_override as StandardMaterial3D
		if hmat != null:
			var halo_col := VfxManager.COL_CYAN.lerp(VfxManager.COL_AMBER, _beam_heat * 0.75)
			hmat.albedo_color = Color(halo_col.r, halo_col.g, halo_col.b, 0.42 if _beam_heat >= 0.92 else 0.22)


func try_fire(aim_dir: Vector3) -> bool:
	return _consume_and_fire(_flat_dir(aim_dir), 1.0)


func _consume_and_fire(dir: Vector3, damage_scale: float) -> bool:
	if not held or is_reloading:
		return false
	if current_ammo <= 0:
		start_reload()
		return false
	if fire_cooldown > 0.0:
		return false

	if skills == null or fire_mode != "beam":
		current_ammo -= 1
	if skills != null and fire_mode != "beam":
		_shot = skills.start_shot(damage_scale)
	fire_cooldown = 1.0 / maxf(shots_per_second * (skills.rate if skills != null else 1.0), 0.1)
	post_fire_recovery = _recovery_seconds

	_dispatch_fire(dir, damage_scale)
	fired.emit(weapon_id, dir)
	ammo_changed.emit(current_ammo, max_ammo, false, 0.0)
	if current_ammo <= 0:
		start_reload()
	return true


func _dispatch_fire(dir: Vector3, damage_scale: float) -> void:
	var dmg: float = base_damage * damage_mult * damage_scale
	var muzzle_pos := _effect_origin(dir)
	match fire_mode:
		"charged_piercing":
			_play_sfx("sniper", -7.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_AMBER, 0.08, 1.35)
			VfxManager.spawn_ring_wave(muzzle_pos, 0.22, 0.95, VfxManager.COL_AMBER, 0.16, 0.16, true, dir)
			VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
			_spawn_proj({"mode": "piercing", "direction": dir, "damage": dmg, "pierce_count": pierce_count, "knockback": _mode.knockback})
		"scatter":
			_play_sfx("scatter", -8.0)
			VfxManager.spawn_fan_ripple(muzzle_pos, dir, spread_degrees, VfxManager.COL_SCATTER, 0.14)
			var arc: float = 0.0 if _shot.get("boosted",false) else deg_to_rad(spread_degrees)
			var count: int = maxi(pellet_count, 1)
			for i in count:
				var offset: float = 0.0 if count == 1 else -arc * 0.5 + arc * float(i) / float(count - 1)
				_spawn_proj({"mode": "scatter", "direction": dir.rotated(Vector3.UP, offset), "damage": dmg, "max_range": scatter_range, "knockback": scatter_knockback})
		"beam":
			_play_sfx("beam", -12.0)
			_fire_beam_tick(dir, dmg * (1.0 + _beam_heat * max_heat_damage_bonus))
		"singularity":
			_play_sfx("singularity", -7.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_GRAVITY, 0.09, 1.3)
			_spawn_proj({"mode": "singularity", "direction": dir, "damage": dmg, "pull_radius": pull_radius, "echo_ratio": echo_ratio})
		"ricochet":
			_play_sfx("ricochet", -9.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_DROPLET, 0.06, 1.0)
			_spawn_proj({"mode": "ricochet", "direction": dir, "damage": dmg, "bounce_count": bounce_count, "bounce_radius": bounce_radius, "bounce_damage_retention": bounce_damage_retention})
		"drone_mark":
			_play_sfx("drone_mark", -10.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_CYAN, 0.06, 0.9)
			_spawn_proj({"mode": "drone_mark_shot", "direction": dir, "damage": dmg, "mark_seconds": mark_seconds})
		"shockwave_trap":
			_play_sfx("shockwave", -8.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_BLOCKADE, 0.08, 1.25)
			_spawn_proj({"mode": "shockwave", "direction": dir, "damage": dmg, "wave_width": wave_width, "max_range": shockwave_range, "trap_seconds": trap_seconds, "trap_radius": trap_radius, "slow_ratio": trap_slow_ratio})
		_:
			_play_sfx("pulse", -10.0)
			VfxManager.spawn_muzzle_flash(muzzle_pos, dir, VfxManager.COL_CYAN, 0.05, 0.85)
			_spawn_proj({"mode": "pulse", "direction": dir, "damage": dmg, "chain_ratio": chain_ratio})


func _compute_beam_hit(dir: Vector3) -> Dictionary:
	var best: Node3D = null
	var best_proj: float = beam_range
	if arena == null or not arena.has_method("get_living_enemies"):
		return {"best": best, "dist": best_proj}
	var origin: Vector3 = global_position + dir * 0.75 + Vector3(0.0, 0.65, 0.0)
	for enemy in arena.get_living_enemies():
		if not is_instance_valid(enemy):
			continue
		var rel := Vector3(enemy.global_position.x - origin.x, 0.0, enemy.global_position.z - origin.z)
		var along: float = rel.dot(dir)
		if along < 0.0 or along > beam_range:
			continue
		var perp: float = (rel - dir * along).length()
		var hit_r: float = float(enemy.get("hit_radius")) if enemy.get("hit_radius") != null else 0.7
		if perp <= hit_r + 0.45 and along < best_proj:
			best_proj = along
			best = enemy
	return {"best": best, "dist": best_proj}


func _fire_beam_tick(dir: Vector3, tick_dmg: float) -> void:
	if skills != null:
		skills.beam(dir,tick_dmg)
		return
	if arena == null or not arena.has_method("get_living_enemies"):
		return
	var origin: Vector3 = global_position + dir * 0.75 + Vector3(0.0, 0.65, 0.0)
	var hit := _compute_beam_hit(dir)
	var best: Node3D = hit["best"] as Node3D
	var best_proj: float = float(hit["dist"])
	if _beam_active:
		_update_beam_visual(dir, best_proj)
	elif arena.has_method("spawn_beam_fx"):
		arena.spawn_beam_fx(_effect_origin(dir), origin + dir * best_proj, Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.80), 0.14, 0.08)
	if best != null and best.has_method("take_damage"):
		var is_crit: bool = randf() < crit_chance
		var hit_pos := best.global_position + Vector3(0.0, 0.65, 0.0)
		best.take_damage(tick_dmg * (float(Balance.units.player.crit_mult) if is_crit else 1.0), Vector3.ZERO, false, is_crit)
		var spark_col := VfxManager.COL_AMBER if is_crit else VfxManager.COL_CYAN.lerp(Color("#FFF3DE"), _beam_heat)
		# 高频激光（13 tick/s）普攻与暴击共享 100ms 火花限流，暴击反馈独立按 100ms 节流（避免重复调用）
		VfxManager.spawn_burst(hit_pos, spark_col, 15 if is_crit else 6, {
			"lifetime": 0.22, "speed_min": 2.0, "speed_max": 4.8,
			"scale_min": 0.4, "scale_max": 0.85,
			"throttle_key": "beam_hit",
		})
		if is_crit and arena.has_method("on_player_hit_feedback") and VfxManager.can_emit_throttled("beam_crit_fx", 100):
			arena.on_player_hit_feedback(true)


func _spawn_proj(extra: Dictionary) -> void:
	var proj := ProjectileScene.instantiate()
	var spawn_parent: Node = arena if arena != null else get_tree().current_scene
	spawn_parent.add_child(proj)
	var dir: Vector3 = extra["direction"]
	proj.global_position = global_position + dir * 0.75 + Vector3(0.0, 0.65, 0.0)
	extra["speed"] = proj_speed
	extra["lifetime"] = _mode.lifetime
	extra["crit_chance"] = crit_chance
	extra["arena"] = arena
	extra["visual_start"] = _effect_origin(dir)
	if skills != null:
		proj.skills = skills
		proj.shot = _shot
		if _shot.boosted:
			extra.pierce_count = skills.al.targets if fire_mode != "scatter" else skills.a.targets
	proj.setup(extra)


func _play_sfx(tag: String, vol_db: float) -> void:
	if arena != null and arena.has_method("play_sfx"):
		arena.play_sfx(tag, vol_db)


func _flat_dir(aim_dir: Vector3) -> Vector3:
	var d := Vector3(aim_dir.x, 0.0, aim_dir.z)
	return d.normalized() if d.length() >= 0.01 else Vector3.FORWARD
