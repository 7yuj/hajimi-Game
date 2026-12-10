extends CharacterBody3D
## 3D 俯视角玩家控制器：高响应移动、冲刺无敌帧与取消后摇、双端瞄准与护盾回充。

signal health_changed(hp: float, max_hp: float, shield: float, max_shield: float)
signal dash_changed(charges: int, max_charges: int, cooldown_ratio: float)
signal player_died

const WeaponScript := preload("res://scripts/weapons/weapon_controller.gd")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")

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
var has_second_wind: bool = false
var _second_wind_used: bool = false
var has_status_resistance: bool = false
var has_phase_step: bool = false
var has_adaptive_armor: bool = false
var has_survival_instinct: bool = false
var shield_on_kill_ratio: float = 0.0

var aim_direction: Vector3 = Vector3.FORWARD
var camera: Camera3D = null
var arena: Node = null
var weapon: Node3D = null

var _visual_pivot: Node3D
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D
var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _iframe_overlay_mat: StandardMaterial3D = null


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

	_iframe_overlay_mat = StandardMaterial3D.new()
	_iframe_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_iframe_overlay_mat.albedo_color = Color(0.65, 0.98, 1.0, 0.45)
	_iframe_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var glb_root: Node3D = ModelLoader.instantiate_glb("res://assets/models/pioneer_rigged.glb")
	if glb_root != null:
		_visual_pivot.add_child(glb_root)
		_anim_player = ModelLoader.find_animation_player(glb_root)
		for state in ["idle", "move"]:
			var clip := ModelLoader.resolve_anim_name(_anim_player, state)
			if clip != &"":
				_anim_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		_play_anim("idle")
		return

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
	var milestones: Array = mods.get("char_milestones", [])
	has_second_wind = "second_wind" in milestones
	has_status_resistance = "status_resistance" in milestones
	has_phase_step = "phase_step" in milestones
	has_adaptive_armor = "adaptive_armor" in milestones
	has_survival_instinct = "survival_instinct" in milestones
	_second_wind_used = false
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
		if weapon != null and weapon.has_method("on_dash_interrupt"):
			weapon.on_dash_interrupt()
		if dash_timer <= 0.0:
			is_dashing = false
	else:
		var speed_scale := 1.35 if wave_boost_timer > 0.0 else 1.0
		if has_survival_instinct and hp < max_hp * 0.40:
			speed_scale *= 1.15
		if weapon != null and weapon.post_fire_recovery > 0.0:
			speed_scale *= 0.65
		velocity = move_3d * base_move_speed * speed_scale
		if weapon != null:
			weapon.update_trigger(InputRouter.is_shooting(), aim_direction, delta)

	move_and_slide()
	global_position.x = clampf(global_position.x, -arena_half, arena_half)
	global_position.z = clampf(global_position.z, -arena_half, arena_half)
	global_position.y = 0.0
	if is_dashing:
		_play_anim("dash")
	elif Vector2(velocity.x, velocity.z).length() > 0.4:
		_play_anim("move")
	else:
		_play_anim("idle")
	_update_visual_tint()


func _start_dash(move_3d: Vector3) -> void:
	is_dashing = true
	dash_timer = dash_duration
	invuln_timer = 0.30 if has_phase_step else 0.22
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
	if is_hazard and has_status_resistance:
		dmg *= 0.85
	if has_adaptive_armor and shield > 0.0:
		dmg *= 0.88
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(hp - dmg, 0.0)
	if hp <= 0.0 and has_second_wind and not _second_wind_used:
		_second_wind_used = true
		hp = max_hp * 0.30
		invuln_timer = maxf(invuln_timer, 0.8)
	if has_emergency_shield and not _emergency_used and hp > 0.0 and hp <= max_hp * 0.25:
		_emergency_used = true
		shield = minf(max_shield, shield + 30.0)
		invuln_timer = maxf(invuln_timer, 0.6)
	post_hit_iframes = 0.35 if has_status_resistance else 0.25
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


func _play_anim(short_name: String) -> void:
	if _anim_player == null:
		return
	var anim_name: StringName = ModelLoader.resolve_anim_name(_anim_player, short_name)
	if anim_name != &"" and _current_anim != String(anim_name):
		_current_anim = String(anim_name)
		_anim_player.play(anim_name)


func _update_visual_tint() -> void:
	if _visual_pivot != null:
		ModelLoader.apply_material_overlay(_visual_pivot, _iframe_overlay_mat if is_invulnerable() else null)
	if _body_mat == null:
		return
	if is_invulnerable():
		_body_mat.albedo_color = Color(0.85, 0.98, 1.0, 1.0)
	else:
		_body_mat.albedo_color = Color(0.22, 0.76, 0.96, 1.0)
