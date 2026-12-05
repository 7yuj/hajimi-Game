extends CharacterBody3D
## 3D 敌方单位：近战突袭、远程弹幕、词缀精英与多阶段 Boss（含控制抗性）。

signal killed(enemy: Node3D, by_hazard: bool)
signal boss_attack_telegraphed(pattern: String, direction: Vector3, seconds: float)

const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const BossAI = preload("res://scripts/combat/boss_ai.gd")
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
var boss_ai: BossAI
var boss_display_name := ""
var _damage_scale := 1.0
var _cadence_scale := 1.0
var _damage_taken := 1.0
var _control_taken := 1.0
var _hazard_taken := 1.0

var arena: Node = null
var is_dead: bool = false

var _shoot_timer: float = 1.2
var _contact_timer: float = 0.0
var _external_velocity: Vector3 = Vector3.ZERO
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D


func configure(kind: String, strength_pct: int, affixes: Array, arena_node: Node, boss_id: String = "") -> void:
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
		"interceptor":
			max_hp = 28.0 * scale_mult
			move_speed = 7.0
			hit_radius = 0.48
		"warden":
			max_hp = 78.0 * scale_mult
			move_speed = 3.0
			hit_radius = 0.80
			pull_resistance_scale = 0.70
			knockback_resistance_scale = 0.70
		"artillery":
			max_hp = 53.0 * scale_mult
			move_speed = 2.7
			hit_radius = 0.68
		"boss":
			boss_ai = BossAI.new(boss_id)
			boss_display_name = boss_ai.profile["name"]
			max_hp = float(boss_ai.profile["hp"]) * scale_mult
			move_speed = float(boss_ai.profile["speed"])
			hit_radius = 1.25

	var effect := Encounters.affix_modifiers(affixes)
	max_hp *= float(effect["health"])
	move_speed *= float(effect["movement"])
	_damage_scale = (1.0 + maxf(strength_pct - 100, 0) / 250.0) * float(effect["damage"])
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

	if is_boss:
		speed_mult = lerpf(1.0, speed_mult, boss_ai.control_scale("slow"))
		_tick_boss(delta * speed_mult * _cadence_scale, dir)
	var steering := _movement(dir, dist)
	velocity = steering * move_speed * speed_mult + _external_velocity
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
			player.take_damage((18.0 if is_boss else 12.0) * _damage_scale, false)

	if archetype in ["sentinel", "elite", "warden", "artillery"]:
		_shoot_timer -= delta * speed_mult * _cadence_scale
		if _shoot_timer <= 0.0:
			_fire_pattern(dir)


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


func _fire_pattern(dir: Vector3) -> void:
	match archetype:
		"sentinel":
			_shoot_timer = 1.65
			_spawn_orb(dir, 10.0)
		"elite":
			_shoot_timer = 1.45
			_fire_arc(dir, 3, 27.5, 12.0)
		"warden":
			_shoot_timer = 2.3
			_fire_arc(dir, 3, 44.0, 9.0)
		"artillery":
			_shoot_timer = 2.4
			_fire_arc(dir, 4, 56.0, 9.0)


func _tick_boss(delta: float, direction: Vector3) -> void:
	match boss_ai.tick(delta, direction):
		BossAI.Event.TELEGRAPH:
			if _body_mat != null:
				_body_mat.emission_enabled = true
				_body_mat.emission = Color(0.92, 0.22, 0.06)
			boss_attack_telegraphed.emit(boss_ai.pattern, boss_ai.aim, boss_ai.windup_seconds)
		BossAI.Event.FIRE:
			if _body_mat != null:
				_body_mat.emission_enabled = false
			var attack: Dictionary = BossAI.ATTACKS[boss_ai.pattern]
			var aim := boss_ai.aim.rotated(Vector3.UP, deg_to_rad(float(attack.get("offset", 0.0))))
			_external_velocity += boss_ai.aim * float(attack.get("impulse", 0.0))
			_fire_arc(aim, attack["orbs"], attack["arc"], attack["damage"])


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


func take_damage(amount: float, impulse: Vector3 = Vector3.ZERO, by_hazard: bool = false) -> void:
	if is_dead:
		return
	var dmg := amount * _damage_taken * (flare_damage_scale if by_hazard else 1.0)
	hp = maxf(hp - dmg, 0.0)
	if is_boss:
		boss_ai.update_health(hp / max_hp)
		_update_boss_resistance()
	if impulse.length() > 0.01:
		apply_knockback(impulse)
	if hp <= 0.0:
		is_dead = true
		killed.emit(self, by_hazard)
		queue_free()
