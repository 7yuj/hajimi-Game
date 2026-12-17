extends CharacterBody3D

const Balance = preload("res://scripts/systems/balance_config.gd")
## 3D 敌方单位：近战突袭、远程弹幕、词缀精英与多阶段 Boss（含控制抗性）。

signal killed(enemy: Node3D, by_hazard: bool)
signal boss_attack_telegraphed(pattern: String, direction: Vector3, seconds: float)
signal boss_attack_fired
signal boss_phase_changed(new_phase: int)

const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const BossAI = preload("res://scripts/combat/boss_ai.gd")
const EnemyModels = preload("res://scripts/combat/enemy_models.gd")
const ModelLoader = preload("res://scripts/systems/model_loader.gd")
const ProjectileScene := preload("res://scenes/weapons/projectile_3d.tscn")

var archetype: String = "rusher" # "rusher", "sentinel", "elite", "boss"
var is_boss: bool = false
var max_hp: float
var hp: float
var move_speed: float
var hit_radius: float
var arena_half: float = 13.0

var pull_resistance_scale: float = 1.0
var knockback_resistance_scale: float = 1.0
var flare_damage_scale: float = 1.0
var boss_ai: BossAI
var boss_display_name := ""
var _damage_scale := 1.0
var _cadence_scale := 1.0
var _damage_taken := 1.0
var _control_taken := 1.0
var _hazard_taken := 1.0

var arena: Node = null
var vulnerable := 0.0
var vulnerable_left := 0.0
var root_left := 0.0
var stagger_left := 0.0
var slow_left := 0.0
var skill_slow := 0.0
var collision_window := 0.0
var collision_start := Vector3.ZERO
var is_dead: bool = false

var _shoot_timer: float = 1.2
var _contact_timer: float = 0.0
var _external_velocity: Vector3 = Vector3.ZERO
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D
var _visual_root: Node3D = null
var _uses_chapter_model := false
var _transform_player: AnimationPlayer
var _transform_clip: StringName
var _telegraph_overlay: StandardMaterial3D = null
var mark_timer: float = 0.0
var _mark_ring: MeshInstance3D = null
var _has_affixes: bool = false
var _contact_shadow: MeshInstance3D = null

# 敌人开火/近战前摇状态（V2 机制改动：计入原周期，可被 interrupt_cast 打断，低画质保留）
static var MELEE_WINDUP_SECONDS := float(Balance.units.melee.windup_seconds)
static var MELEE_TOTAL_CYCLE := float(Balance.units.melee.total_cycle)
static var MELEE_START_REACH := float(Balance.units.melee.start_reach)
static var MELEE_HIT_REACH := float(Balance.units.melee.hit_reach)
static var MELEE_ARC_HALF_ANGLE_DEG := float(Balance.units.melee.arc_half_angle_deg)

var _is_winding_up: bool = false
var _windup_timer: float = 0.0
var _windup_duration: float = 0.0
var _windup_dir: Vector3 = Vector3.FORWARD
var _windup_visual: Node3D = null
var _melee_winding_up: bool = false
var _melee_windup_timer: float = 0.0
var _melee_dir: Vector3 = Vector3.FORWARD
var _melee_visual: Node3D = null
var _speed_trail: CPUParticles3D = null


func configure(kind: String, strength_pct: int, affixes: Array, arena_node: Node,
		boss_id: String = "", chapter: int = 1, visual: Array = [], damage_pct: int = 100, threat: int = 0) -> void:
	archetype = kind
	is_boss = kind == "boss"
	arena = arena_node
	var scaling := Balance.scaling(chapter, threat, strength_pct, damage_pct)
	var row: Dictionary = Balance.units.enemies[kind]
	max_hp = float(Balance.units.base_hp) * float(row.hp_ratio) * scaling.x
	hit_radius = row.radius
	pull_resistance_scale = row.pull
	knockback_resistance_scale = row.knockback
	if is_boss:
		boss_ai = BossAI.new(boss_id)
		boss_ai.phase_changed.connect(_on_boss_phase_changed)
		boss_display_name = boss_ai.profile["name"]
		move_speed = boss_ai.profile["speed"]
	else:
		move_speed = row.speed

	var effect := Encounters.affix_modifiers(affixes)
	max_hp *= float(effect["health"])
	move_speed *= float(effect["movement"])
	_damage_scale = scaling.y * float(effect["damage"])
	_cadence_scale = float(effect["cadence"])
	_damage_taken = float(effect["damage_taken"])
	_control_taken = float(effect["control_taken"])
	_hazard_taken = float(effect["hazard_taken"])
	if is_boss:
		_update_boss_resistance()
	else:
		pull_resistance_scale *= _control_taken
		knockback_resistance_scale *= _control_taken
		flare_damage_scale = _hazard_taken
	hp = max_hp
	is_dead = false
	_has_affixes = not affixes.is_empty()
	# 远程首发扣除前摇时长，确保首发射击仍保持原 1.2s 节奏
	var first_windup := _ranged_windup_seconds()
	if first_windup > 0.0:
		_shoot_timer = maxf(1.2 - first_windup, 0.15)
	var resolved_boss_id := boss_ai.id if is_boss else ""
	_build_visuals(EnemyModels.for_spawn(chapter, archetype, resolved_boss_id, visual))


func _build_visuals(chapter_model: Array) -> void:
	if _visual_root != null or _body_mesh != null:
		return
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = hit_radius
	col.shape = sph
	col.position = Vector3(0.0, hit_radius, 0.0)
	add_child(col)

	_telegraph_overlay = StandardMaterial3D.new()
	_telegraph_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_overlay.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.62)
	_telegraph_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var glb_root: Node3D
	if not chapter_model.is_empty():
		var chapter_path := EnemyModels.ASSET_PATH % [chapter_model[0], chapter_model[1]]
		glb_root = ModelLoader.instantiate_glb(chapter_path)
		if glb_root != null:
			_uses_chapter_model = true
			glb_root.name = chapter_path.get_file().get_basename()
			glb_root.scale *= float(chapter_model[2])
			_transform_player = ModelLoader.find_animation_player(glb_root)
			_transform_clip = ModelLoader.resolve_anim_name(_transform_player, "transform")
	if glb_root == null:
		var model_path := "res://assets/models/enemy_%s.glb" % archetype
		if is_boss:
			model_path = "res://assets/models/boss_%s.glb" % boss_ai.id
		glb_root = ModelLoader.instantiate_glb(model_path)
	if glb_root != null:
		_visual_root = glb_root
		add_child(_visual_root)
	else:
		_body_mesh = MeshInstance3D.new()
		_body_mat = StandardMaterial3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.8, 1.1, 0.8)
		_body_mesh.mesh = box
		_body_mesh.position = Vector3(0.0, 0.55, 0.0)
		_body_mat.albedo_color = Color(1.0, 0.52, 0.18, 1.0)
		_body_mesh.material_override = _body_mat
		add_child(_body_mesh)

	# 接触阴影（解决 II-04 等台面分离度问题，低画质保留；置于 CollisionShape3D 之后）
	_contact_shadow = VfxManager.create_contact_shadow(hit_radius)
	add_child(_contact_shadow)

	VfxManager.attach_unit_shaders(_visual_target())
	_refresh_outline()

	if archetype == "interceptor":
		_speed_trail = VfxManager.create_dash_trail(self, VfxManager.COL_DANGER, true) as CPUParticles3D
		if _speed_trail != null:
			var is_headless: bool = arena != null and bool(arena.get("headless_mode"))
			var allowed: bool = bool(_speed_trail.get_meta(&"_vfx_budget_allowed", true))
			_speed_trail.emitting = allowed and (not is_headless) and (not VfxManager.GraphicsSettings.low_quality)

	if _has_affixes:
		var aura := MeshInstance3D.new()
		aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		aura.name = "AffixAura"
		aura.set_meta(&"vfx_ignore", true)
		var torus := TorusMesh.new()
		torus.inner_radius = hit_radius + 0.10
		torus.outer_radius = hit_radius + 0.22
		aura.mesh = torus
		aura.position = Vector3(0.0, 0.04, 0.0)
		var amat := StandardMaterial3D.new()
		amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.albedo_color = Color(VfxManager.COL_AMBER.r, VfxManager.COL_AMBER.g, VfxManager.COL_AMBER.b, 0.80)
		amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		aura.material_override = amat
		add_child(aura)


func _visual_target() -> Node:
	return _visual_root if _visual_root != null else _body_mesh


func _outline_rest_color() -> Color:
	if (is_boss or archetype == "elite") and _has_affixes:
		return VfxManager.COL_AMBER
	return VfxManager.COL_CYAN


func _should_keep_outline() -> bool:
	return is_boss or archetype == "elite" or mark_timer > 0.0


func _refresh_outline() -> void:
	var target := _visual_target()
	if target == null:
		return
	var width := 0.044 if is_boss else (0.038 if archetype == "elite" else 0.032)
	VfxManager.set_unit_outline(target, _should_keep_outline(), _outline_rest_color(), width)


func is_outline_active() -> bool:
	return _should_keep_outline()


func is_winding_up() -> bool:
	return _is_winding_up or _melee_winding_up


func _physics_process(delta: float) -> void:
	if is_dead or arena == null or not arena.has_method("get_player"):
		return
	if arena.has_method("is_combat_locked") and arena.is_combat_locked():
		if _speed_trail != null:
			_speed_trail.emitting = false
		return
	var player: Node3D = arena.get_player()
	if not is_instance_valid(player):
		return

	vulnerable_left = maxf(0,vulnerable_left-delta)
	if not vulnerable_left:
		vulnerable = 0
	slow_left = maxf(0,slow_left-delta)
	stagger_left = maxf(0,stagger_left-delta)
	root_left = maxf(0,root_left-delta)
	if stagger_left > 0 and not is_boss:
		return
	var speed_mult := 1.0
	if arena.has_method("get_enemy_speed_multiplier_at"):
		speed_mult = float(arena.get_enemy_speed_multiplier_at(global_position, is_boss))

	if slow_left > 0:
		speed_mult *= 1.0-skill_slow
	if arena.has_method("skill_field_scale"):
		speed_mult *= arena.skill_field_scale(global_position, false)
	var to_player := Vector3(player.global_position.x - global_position.x, 0.0, player.global_position.z - global_position.z)
	var dist := to_player.length()
	var dir := to_player.normalized() if dist > 0.05 else Vector3.FORWARD

	if _uses_chapter_model and dist > 0.05:
		var facing := boss_ai.aim if is_boss and boss_ai._winding_up else (_windup_dir if _is_winding_up else (_melee_dir if _melee_winding_up else dir))
		_visual_root.rotation.y = atan2(facing.x, facing.z)
	if is_boss:
		speed_mult = lerpf(1.0, speed_mult, boss_ai.control_scale("slow"))
		_tick_boss(delta * speed_mult * _cadence_scale, dir)
	var steering := Vector3.ZERO if (_is_winding_up or _melee_winding_up) else _movement(dir, dist)
	velocity = Vector3.ZERO if root_left > 0 else steering * move_speed * speed_mult + _external_velocity
	_external_velocity = _external_velocity.lerp(Vector3.ZERO, clampf(delta * 6.0, 0.0, 1.0))
	move_and_slide()
	if collision_window > 0 and arena.get("skills") != null:
		collision_window -= delta
		if global_position.distance_to(collision_start) > 0.01:
			if absf(global_position.x) >= arena_half or absf(global_position.z) >= arena_half or get_slide_collision_count() > 0:
				arena.skill_collision(self)
			else:
				for other in arena.get_living_enemies():
					if other != self and other.global_position.distance_to(global_position) <= other.hit_radius + hit_radius:
						arena.skill_collision(self)
						break
			if is_dead:
				return
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)
	global_position.y = 0.0
	if _speed_trail != null:
		var is_headless: bool = arena != null and bool(arena.get("headless_mode"))
		var allowed: bool = bool(_speed_trail.get_meta(&"_vfx_budget_allowed", true))
		_speed_trail.emitting = allowed and (not is_headless) and (not VfxManager.GraphicsSettings.low_quality) and velocity.length() > 2.5

	if _contact_timer > 0.0:
		_contact_timer -= delta
	if mark_timer > 0.0:
		mark_timer = maxf(mark_timer - delta, 0.0)
		if _mark_ring != null:
			_mark_ring.visible = mark_timer > 0.0
			_mark_ring.rotate_y(delta * 3.5)
		if mark_timer <= 0.0:
			_refresh_outline()

	if archetype in ["rusher", "interceptor"]:
		if _melee_winding_up:
			_melee_windup_timer -= delta * speed_mult * _cadence_scale
			_update_melee_windup_visual()
			if _melee_windup_timer <= 0.0:
				var swing_dir := _melee_dir
				_clear_melee_windup()
				# 前摇计入原 0.65s 近战周期；结算与前向红弧扇区严格对齐（绕背可规避）
				_contact_timer = maxf(MELEE_TOTAL_CYCLE - MELEE_WINDUP_SECONDS, 0.05)
				var in_range := dist <= hit_radius + MELEE_HIT_REACH
				var in_arc := dist <= 0.15 or swing_dir.dot(dir) >= cos(deg_to_rad(MELEE_ARC_HALF_ANGLE_DEG))
				if in_range and in_arc and player.has_method("take_damage"):
					player.take_damage(Balance.units.contact_damage * _damage_scale, false)
		elif dist <= hit_radius + MELEE_START_REACH and _contact_timer <= 0.0:
			_begin_melee_windup(dir)
	elif dist <= hit_radius + 0.55 and _contact_timer <= 0.0:
		_contact_timer = MELEE_TOTAL_CYCLE
		if player.has_method("take_damage"):
			player.take_damage((Balance.units.boss_contact_damage if is_boss else Balance.units.contact_damage) * _damage_scale, false)

	if archetype in ["sentinel", "elite", "warden", "artillery"]:
		if _is_winding_up:
			_windup_timer -= delta * speed_mult * _cadence_scale
			_update_ranged_windup_visual()
			if _windup_timer <= 0.0:
				var fire_dir := _windup_dir
				_clear_ranged_windup()
				_fire_pattern(fire_dir)
		else:
			_shoot_timer -= delta * speed_mult * _cadence_scale
			if _shoot_timer <= 0.0:
				_begin_ranged_windup(dir)


func _movement(dir: Vector3, distance: float) -> Vector3:
	if is_boss:
		return boss_ai.movement(dir, distance)
	match archetype:
		"sentinel":
			if distance > 8.0:
				return dir
			if distance < 5.0:
				return -dir * 0.7
		"artillery":
			if distance > 10.5:
				return dir
			if distance < 7.0:
				return -dir
		"elite", "warden":
			if distance > 6.5:
				return dir
		_:
			return dir
	return Vector3.ZERO


func _ranged_windup_seconds() -> float:
	if archetype in Balance.units.ranged:
		return Balance.units.ranged[archetype].windup
	return 0.0


func _begin_ranged_windup(dir: Vector3) -> void:
	_windup_duration = _ranged_windup_seconds() * (arena.skill_windup_scale(self) if arena.has_method("skill_windup_scale") else 1.0)
	if _windup_duration <= 0.0:
		_fire_pattern(dir)
		return
	_is_winding_up = true
	_windup_timer = _windup_duration
	_windup_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	if _windup_dir.length_squared() < 0.001:
		_windup_dir = Vector3.FORWARD
	_build_ranged_windup_visual()
	if archetype == "elite":
		VfxManager.pulse_unit_outline(_visual_target(), VfxManager.COL_AMBER, _windup_duration, true, _outline_rest_color())


func _build_ranged_windup_visual() -> void:
	_clear_windup_node()
	_windup_visual = Node3D.new()
	_windup_visual.name = "AttackTelegraph"
	_windup_visual.set_meta(&"vfx_ignore", true)
	add_child(_windup_visual)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.72)

	if archetype == "sentinel":
		var orb := MeshInstance3D.new()
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orb.name = "ChargeOrb"
		var sph := SphereMesh.new()
		sph.radius = 0.24
		sph.height = 0.48
		orb.mesh = sph
		orb.material_override = mat
		orb.position = _windup_dir * (hit_radius + 0.35) + Vector3(0.0, 0.72, 0.0)
		orb.scale = Vector3(0.28, 0.28, 0.28)
		_windup_visual.add_child(orb)
	else:
		var attack: Dictionary = Balance.units.ranged[archetype]
		var count := int(attack.orbs)
		var arc_deg := float(attack.arc)
		var strip_len := 8.0 if archetype == "elite" else (8.6 if archetype == "artillery" else 7.2)
		var arc_rad := deg_to_rad(arc_deg)
		var divisor := float(maxi(1, count - 1))
		for i in count:
			var sdir := _windup_dir.rotated(Vector3.UP, -arc_rad * 0.5 + arc_rad * float(i) / divisor)
			var strip := MeshInstance3D.new()
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var box := BoxMesh.new()
			box.size = Vector3(0.24, 0.035, strip_len)
			strip.mesh = box
			strip.material_override = mat
			strip.position = Vector3(sdir.x, 0.0, sdir.z) * (strip_len * 0.5) + Vector3(0.0, 0.04, 0.0)
			_windup_visual.add_child(strip)
			strip.look_at(_windup_visual.global_position + strip.position + sdir, Vector3.UP)


func _update_ranged_windup_visual() -> void:
	if _windup_visual == null or not is_instance_valid(_windup_visual):
		return
	var prog := 1.0 - clampf(_windup_timer / maxf(_windup_duration, 0.05), 0.0, 1.0)
	if archetype == "sentinel":
		var orb := _windup_visual.get_node_or_null("ChargeOrb") as MeshInstance3D
		if orb != null:
			var s := lerpf(0.28, 1.25, prog)
			orb.scale = Vector3(s, s, s)
	else:
		for child in _windup_visual.get_children():
			if child is MeshInstance3D:
				var m := (child as MeshInstance3D).material_override as StandardMaterial3D
				if m != null:
					var flash_end := prog >= 0.72
					m.albedo_color = Color(1.0, 0.36 if flash_end else VfxManager.COL_DANGER.g, 0.36 if flash_end else VfxManager.COL_DANGER.b, lerpf(0.36, 0.80, prog))


func _clear_windup_node() -> void:
	if _windup_visual != null and is_instance_valid(_windup_visual):
		_windup_visual.queue_free()
	_windup_visual = null


func _clear_ranged_windup() -> void:
	_is_winding_up = false
	_windup_timer = 0.0
	_clear_windup_node()


func _begin_melee_windup(dir: Vector3) -> void:
	_melee_winding_up = true
	_melee_windup_timer = MELEE_WINDUP_SECONDS * (arena.skill_windup_scale(self) if arena.has_method("skill_windup_scale") else 1.0)
	_melee_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	if _melee_dir.length_squared() < 0.001:
		_melee_dir = Vector3.FORWARD
	if _visual_root != null:
		_visual_root.rotation.x = 0.26
	elif _body_mesh != null:
		_body_mesh.rotation.x = 0.26
	_clear_melee_node()
	_melee_visual = Node3D.new()
	_melee_visual.name = "MeleeTelegraph"
	_melee_visual.set_meta(&"vfx_ignore", true)
	add_child(_melee_visual)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.76)
	# 脚底前向红弧（3 段低开销弧条，覆盖 ±55° 前向扇区且外缘对齐 hit_radius + MELEE_HIT_REACH）
	var arc_radius := hit_radius + MELEE_HIT_REACH - 0.14
	for i in 3:
		var ang := deg_to_rad(-36.0 + 36.0 * float(i))
		var adir := _melee_dir.rotated(Vector3.UP, ang)
		var seg := MeshInstance3D.new()
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var box := BoxMesh.new()
		box.size = Vector3(0.46, 0.04, 0.16)
		seg.mesh = box
		seg.material_override = mat
		seg.position = adir * arc_radius + Vector3(0.0, 0.04, 0.0)
		_melee_visual.add_child(seg)
		seg.look_at(_melee_visual.global_position + seg.position + adir, Vector3.UP)


func _update_melee_windup_visual() -> void:
	if _melee_visual == null or not is_instance_valid(_melee_visual):
		return
	var prog := 1.0 - clampf(_melee_windup_timer / MELEE_WINDUP_SECONDS, 0.0, 1.0)
	var s := lerpf(0.80, 1.05, prog)
	_melee_visual.scale = Vector3(s, 1.0, s)


func _clear_melee_node() -> void:
	if _melee_visual != null and is_instance_valid(_melee_visual):
		_melee_visual.queue_free()
	_melee_visual = null


func _clear_melee_windup() -> void:
	_melee_winding_up = false
	_melee_windup_timer = 0.0
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
	elif _body_mesh != null:
		_body_mesh.rotation.x = 0.0
	_clear_melee_node()


func _fire_pattern(dir: Vector3) -> void:
	# 前摇计入原射击周期，不额外拉长总周期
	var shot: Dictionary = Balance.units.ranged[archetype]
	_shoot_timer = maxf(shot.cycle - shot.windup, 0.15)
	if shot.orbs == 1:
		_spawn_orb(dir, shot.damage)
	else:
		_fire_arc(dir, int(shot.orbs), shot.arc, shot.damage)


func _on_boss_phase_changed(new_phase: int) -> void:
	VfxManager.pulse_unit_outline(_visual_target(), VfxManager.COL_AMBER, 0.55, true, _outline_rest_color())
	VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
	VfxManager.request_hit_stop(0.15, 0.05)
	VfxManager.spawn_ring_wave(global_position + Vector3(0.0, 0.16, 0.0), 1.35, 5.8, VfxManager.COL_AMBER, 0.44, 0.24)
	VfxManager.spawn_burst(global_position + Vector3(0.0, 1.1, 0.0), VfxManager.COL_AMBER, 28, {
		"lifetime": 0.55, "speed_min": 4.2, "speed_max": 9.0, "scale_min": 0.8, "scale_max": 1.45,
	})
	boss_phase_changed.emit(new_phase)


func _tick_boss(delta: float, direction: Vector3) -> void:
	match boss_ai.tick(delta, direction):
		BossAI.Event.TELEGRAPH:
			if _visual_root != null:
				VfxManager.set_unit_tint_flash(_visual_root, 0.60, VfxManager.COL_DANGER)
			if _body_mat != null:
				_body_mat.emission_enabled = true
				_body_mat.emission = VfxManager.COL_DANGER
			boss_attack_telegraphed.emit(boss_ai.pattern, boss_ai.aim, boss_ai.windup_seconds)
		BossAI.Event.FIRE:
			boss_attack_fired.emit()
			if _visual_root != null:
				VfxManager.set_unit_tint_flash(_visual_root, 0.0, VfxManager.COL_DANGER)
			if _body_mat != null:
				_body_mat.emission_enabled = false
			var attack: Dictionary = BossAI.ATTACKS[boss_ai.pattern]
			var aim := boss_ai.aim.rotated(Vector3.UP, deg_to_rad(float(attack.get("offset", 0.0))))
			_external_velocity += boss_ai.aim * float(attack.get("impulse", 0.0))
			_fire_arc(aim, int(attack["orbs"]), attack["arc"], attack["damage"])


func _fire_arc(dir: Vector3, count: int, arc_degrees: float, damage: float) -> void:
	var ring := is_equal_approx(arc_degrees, 360.0)
	var divisor := float(count if ring else maxi(1, count - 1))
	var arc := deg_to_rad(arc_degrees)
	var start := 0.0 if ring else -arc * 0.5
	for index in count:
		_spawn_orb(dir.rotated(Vector3.UP, start + arc * index / divisor), damage)


func _update_boss_resistance() -> void:
	pull_resistance_scale = boss_ai.control_scale("pull") * _control_taken
	knockback_resistance_scale = boss_ai.control_scale("knockback") * _control_taken
	flare_damage_scale = boss_ai.control_scale("hazard") * _hazard_taken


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
		"damage": dmg * _damage_scale,
		"arena": arena,
	})


func apply_external_pull(delta_pos: Vector3) -> void:
	global_position += delta_pos
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)


func apply_knockback(impulse: Vector3) -> void:
	_external_velocity += impulse * knockback_resistance_scale


func apply_mark(seconds: float) -> void:
	mark_timer = maxf(mark_timer, seconds)
	if _mark_ring == null:
		_mark_ring = MeshInstance3D.new()
		_mark_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mark_ring.name = "MarkRing"
		_mark_ring.set_meta(&"vfx_ignore", true)
		var torus := TorusMesh.new()
		torus.inner_radius = 0.32
		torus.outer_radius = 0.44
		_mark_ring.mesh = torus
		_mark_ring.position = Vector3(0.0, 1.52, 0.0)
		var mmat := StandardMaterial3D.new()
		mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mmat.albedo_color = Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.80)
		mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mark_ring.material_override = mmat
		add_child(_mark_ring)
	_mark_ring.visible = true
	_refresh_outline()


func is_marked() -> bool:
	return mark_timer > 0.0 and not is_dead


func interrupt_cast(min_delay: float = 0.8) -> void:
	if not is_boss:
		if _is_winding_up:
			_clear_ranged_windup()
		if _melee_winding_up:
			_clear_melee_windup()
		_shoot_timer = maxf(_shoot_timer, min_delay)
		_contact_timer = maxf(_contact_timer, min_delay)


func take_damage(amount: float, impulse: Vector3 = Vector3.ZERO, by_hazard: bool = false, is_crit: bool = false) -> void:
	if is_dead:
		return
	if arena != null and arena.has_method("is_combat_locked") and arena.is_combat_locked():
		return
	var dmg := amount * (1.0 if by_hazard else 1.0+vulnerable) * _damage_taken * (flare_damage_scale if by_hazard else 1.0)
	hp = maxf(hp - dmg, 0.0)
	if hp > 0.0:
		var flash_dur := 0.08 if is_boss else (0.10 if archetype == "elite" else 0.06)
		var flash_col := VfxManager.COL_AMBER if is_crit else VfxManager.COL_CYAN
		VfxManager.flash_unit(_visual_target(), flash_dur, flash_col)
	VfxManager.spawn_damage_number(global_position + Vector3(0.0, hit_radius + 0.95, 0.0), dmg, is_crit)
	# 仅在存活时推进阶段转换，防止致命一击同时触发 Boss 换阶段演出
	if is_boss and hp > 0.0:
		if arena.get("skills") != null:
			arena.skills.boss_changed(self)
		boss_ai.update_health(hp / max_hp)
		_update_boss_resistance()
	if impulse.length() > 0.01 and not is_boss:
		apply_knockback(impulse)
	if hp > 0.0 and hp <= max_hp * 0.5 and _transform_clip != &"":
		_transform_player.play(_transform_clip)
		_transform_clip = &""
		VfxManager.pulse_unit_outline(_visual_target(), VfxManager.COL_AMBER, 0.45, _should_keep_outline(), _outline_rest_color())
		VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
		VfxManager.request_hit_stop(0.15, 0.05)
		VfxManager.spawn_burst(global_position + Vector3(0.0, 0.9, 0.0), VfxManager.COL_AMBER, 24, {
			"lifetime": 0.48, "speed_min": 3.0, "speed_max": 7.0,
		})
	if hp <= 0.0:
		is_dead = true
		_clear_ranged_windup()
		_clear_melee_windup()
		_spawn_death_vfx()
		killed.emit(self, by_hazard)
		queue_free()


func _spawn_death_vfx() -> void:
	var is_headless: bool = arena != null and bool(arena.get("headless_mode"))
	if is_headless or VfxManager.headless_mode:
		return
	# 震屏档位说明：特效设计V2.md 汇总表写击杀轻震，但敌人分型表要求精英中震、Boss 重震；此处按分型表梯度执行
	var dissolve_dur := 0.35
	var particles := 12
	var shake := VfxManager.ShakeTier.LIGHT
	var stop_dur := 0.08
	var stop_scale := 0.10
	match archetype:
		"interceptor":
			dissolve_dur = 0.0
			particles = 8
		"rusher", "sentinel":
			dissolve_dur = 0.35
			particles = 12
		"artillery":
			dissolve_dur = 0.40
			particles = 14
		"warden":
			dissolve_dur = 0.45
			particles = 16
		"elite":
			dissolve_dur = 0.60
			particles = 24
			shake = VfxManager.ShakeTier.MEDIUM
			stop_dur = 0.10
			stop_scale = 0.08
		"boss":
			dissolve_dur = 1.20
			particles = 40
			shake = VfxManager.ShakeTier.HEAVY
			stop_dur = 0.15
			stop_scale = 0.05
	var corpse_node: Node3D = _visual_root if _visual_root != null else _body_mesh
	var xform := corpse_node.global_transform if corpse_node != null and corpse_node.is_inside_tree() else global_transform
	if dissolve_dur > 0.05 and corpse_node != null:
		if corpse_node == _visual_root:
			_visual_root = null
		else:
			_body_mesh = null
		VfxManager.spawn_dissolve_corpse(corpse_node, xform, dissolve_dur, particles, shake, stop_dur, stop_scale, VfxManager.COL_CYAN)
	else:
		VfxManager.spawn_dissolve_corpse(null, xform, 0.0, particles, shake, stop_dur, stop_scale, VfxManager.COL_CYAN)
