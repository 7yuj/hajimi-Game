extends CharacterBody3D

const Balance = preload("res://scripts/systems/balance_config.gd")
## 3D 俯视角玩家控制器：高响应移动、冲刺无敌帧与取消后摇、双端瞄准与护盾回充。

signal health_changed(hp: float, max_hp: float, shield: float, max_shield: float)
signal dash_changed(charges: int, max_charges: int, cooldown_ratio: float)
signal player_died

const WeaponScript := preload("res://scripts/weapons/weapon_controller.gd")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")

var max_hp: float = Balance.units.player.hp
var hp: float = Balance.units.player.hp
var max_shield: float = Balance.units.player.shield
var shield: float = Balance.units.player.shield
var base_move_speed: float = Balance.units.player.speed
var arena_half: float = 13.0

var max_dash_charges: int = 1
var dash_charges: int = 1
var dash_cooldown: float = Balance.units.player.dash_cd
var dash_recharge_timer: float = 0.0
var dash_duration: float = Balance.units.player.dash_duration
var dash_speed: float = Balance.units.player.dash_speed
var dash_timer: float = 0.0
var dash_dir: Vector3 = Vector3.FORWARD
var is_dashing: bool = false

var invuln_timer: float = 0.0
var post_hit_iframes: float = 0.0
var wave_boost_timer: float = 0.0
var is_dead: bool = false
var combat_locked: bool = false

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
var skills
var weapon: Node3D = null
var _suppress_mouse_trigger := false

var _visual_pivot: Node3D
var _body_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D
var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _iframe_overlay_mat: StandardMaterial3D = null
var _dash_trail: CPUParticles3D = null
var _reload_ring: MeshInstance3D = null
var _reload_ring_mat: StandardMaterial3D = null
var _reload_segment_nodes: Array[MeshInstance3D] = []
var _reload_segment_count: int = 2
var _hit_flash_timer: float = 0.0


func _ready() -> void:
	_build_visuals()
	weapon = WeaponScript.new()
	weapon.name = "WeaponController"
	add_child(weapon)
	weapon.visual.attach(_visual_pivot)
	weapon.ammo_changed.connect(_on_weapon_ammo_changed)
	_dash_trail = VfxManager.create_dash_trail(self, VfxManager.COL_CYAN) as CPUParticles3D


func add_weapon_slot(mods: Dictionary) -> Node3D:
	var slot := WeaponScript.new()
	slot.name = "SecondaryWeaponController"
	add_child(slot)
	slot.visual.attach(_visual_pivot)
	slot.configure(mods, arena)
	return slot


func select_weapon_slot(slot: Node3D) -> void:
	if weapon != slot and weapon.ammo_changed.is_connected(_on_weapon_ammo_changed):
		weapon.ammo_changed.disconnect(_on_weapon_ammo_changed)
	weapon = slot
	if not weapon.ammo_changed.is_connected(_on_weapon_ammo_changed):
		weapon.ammo_changed.connect(_on_weapon_ammo_changed)
	_rebuild_reload_segments(weapon.reload_ring_segments)
	_on_weapon_ammo_changed(weapon.current_ammo, weapon.max_ammo, weapon.is_reloading,
		weapon.reload_elapsed / maxf(weapon.reload_duration, 0.05))


func suppress_swap_click_fire() -> void:
	_suppress_mouse_trigger = Input.is_action_pressed(&"shoot")


func _combat_trigger() -> bool:
	if _suppress_mouse_trigger:
		if Input.is_action_pressed(&"shoot"):
			return InputRouter.touch_shooting
		_suppress_mouse_trigger = false
	return InputRouter.is_shooting()


func _skill_for(id: String):
	var loadout = arena.get("loadout") if is_instance_valid(arena) else null
	if loadout != null:
		return loadout.runtime_for(id)
	return skills if skills != null and skills.id == id else null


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

	add_child(VfxManager.create_contact_shadow(0.48))

	_reload_ring = MeshInstance3D.new()
	_reload_ring.name = "ReloadProgressRing"
	_reload_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reload_ring.set_meta(&"vfx_ignore", true)
	var rtorus := TorusMesh.new()
	rtorus.inner_radius = 0.68
	rtorus.outer_radius = 0.78
	_reload_ring.mesh = rtorus
	_reload_ring.position = Vector3(0.0, 0.05, 0.0)
	_reload_ring_mat = StandardMaterial3D.new()
	_reload_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reload_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reload_ring_mat.albedo_color = Color(VfxManager.COL_CYAN.r, VfxManager.COL_CYAN.g, VfxManager.COL_CYAN.b, 0.78)
	_reload_ring.material_override = _reload_ring_mat
	_reload_ring.visible = false
	add_child(_reload_ring)

	_iframe_overlay_mat = StandardMaterial3D.new()
	_iframe_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_iframe_overlay_mat.albedo_color = Color(0.65, 0.98, 1.0, 0.45)
	_iframe_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var glb_root: Node3D = ModelLoader.instantiate_glb("res://assets/models/pioneer_rigged.glb")
	if glb_root != null:
		_visual_pivot.add_child(glb_root)
		VfxManager.attach_unit_shaders(_visual_pivot)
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
	VfxManager.attach_unit_shaders(_visual_pivot)


func apply_run_modifiers(mods: Dictionary, arena_node: Node, cam: Camera3D) -> void:
	arena = arena_node
	camera = cam
	max_hp = Balance.units.player.hp + float(mods.get("bonus_hp", 0.0))
	hp = max_hp
	max_shield = Balance.units.player.shield + float(mods.get("bonus_shield", 0.0))
	shield = max_shield
	base_move_speed = Balance.units.player.speed * (1.0 + float(mods.get("move_speed_percent", 0.0)) / 100.0)
	max_dash_charges = 2 if bool(mods.get("has_double_dash", false)) else 1
	dash_charges = max_dash_charges
	dash_cooldown = Balance.units.player.dash_cd * (1.0 - float(mods.get("dash_cdr", 0.0)))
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
	combat_locked = false
	if weapon != null:
		weapon.configure(mods, arena)
		_rebuild_reload_segments(int(weapon.get("reload_ring_segments")))
	health_changed.emit(hp, max_hp, shield, max_shield)
	dash_changed.emit(dash_charges, max_dash_charges, 1.0)


func set_combat_locked(locked: bool) -> void:
	combat_locked = locked
	if locked:
		is_dashing = false
		velocity = Vector3.ZERO
		if _dash_trail != null:
			_dash_trail.emitting = false
		if weapon != null and weapon.has_method("stop_firing"):
			weapon.stop_firing()


func _rebuild_reload_segments(segment_count: int) -> void:
	if _reload_ring == null:
		return
	var count := clampi(segment_count, 2, 5)
	_reload_segment_count = count
	if _reload_segment_nodes.is_empty():
		var box := BoxMesh.new()
		box.size = Vector3(0.08, 0.045, 0.20)
		for i in 5:
			var tick := MeshInstance3D.new()
			tick.name = "ReloadSeg_%d" % i
			tick.set_meta(&"vfx_ignore", true)
			tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tick.mesh = box
			var tmat := StandardMaterial3D.new()
			tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			tmat.albedo_color = Color(VfxManager.COL_SNIPER_CORE.r, VfxManager.COL_SNIPER_CORE.g, VfxManager.COL_SNIPER_CORE.b, 0.85)
			tick.material_override = tmat
			tick.visible = false
			_reload_ring.add_child(tick)
			_reload_segment_nodes.append(tick)
	for i in _reload_segment_nodes.size():
		var tick: MeshInstance3D = _reload_segment_nodes[i]
		if not is_instance_valid(tick):
			continue
		if i < count:
			var ang := TAU * float(i) / float(count)
			var dir := Vector3(sin(ang), 0.0, cos(ang))
			tick.position = dir * 0.73 + Vector3(0.0, 0.02, 0.0)
			tick.rotation.y = ang
			tick.visible = true
		else:
			tick.visible = false


func is_invulnerable() -> bool:
	return invuln_timer > 0.0 or post_hit_iframes > 0.0


func _physics_process(delta: float) -> void:
	if is_dead or combat_locked:
		if _dash_trail != null:
			_dash_trail.emitting = false
		return

	if invuln_timer > 0.0:
		invuln_timer = maxf(invuln_timer - delta, 0.0)
	if post_hit_iframes > 0.0:
		post_hit_iframes = maxf(post_hit_iframes - delta, 0.0)
	if wave_boost_timer > 0.0:
		wave_boost_timer = maxf(wave_boost_timer - delta, 0.0)
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(_hit_flash_timer - delta, 0.0)

	if dash_charges < max_dash_charges:
		var zone = _skill_for("dimensional_blockade")
		dash_recharge_timer += delta * (1.0 + zone.pl.dash_recovery_bonus if zone != null and zone.in_zone else 1.0)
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
		if has_survival_instinct and hp < max_hp * Balance.units.player.survival_limit:
			speed_scale *= Balance.units.player.survival_speed
		if weapon != null and weapon.post_fire_recovery > 0.0:
			speed_scale *= 0.65
		var zone = _skill_for("dimensional_blockade")
		if zone != null and zone.in_zone:
			speed_scale *= 1.0 + zone.pl.move_bonus
		velocity = move_3d * base_move_speed * speed_scale
		if weapon != null:
			weapon.update_trigger(_combat_trigger(), aim_direction, delta)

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
	if _dash_trail != null:
		var stage_headless: bool = arena != null and bool(arena.get("headless_mode"))
		var allowed: bool = bool(_dash_trail.get_meta(&"_vfx_budget_allowed", true))
		_dash_trail.emitting = is_dashing and allowed and not stage_headless
	_update_visual_tint()


func _on_weapon_ammo_changed(_current: int, _max_ammo: int, is_reloading: bool, reload_progress: float) -> void:
	if _reload_ring == null:
		return
	_reload_ring.visible = is_reloading
	if is_reloading:
		var s: float = lerpf(0.68, 1.15, reload_progress)
		_reload_ring.scale = Vector3(s, 1.0, s)
		if _reload_ring_mat != null:
			var col := VfxManager.COL_CYAN.lerp(VfxManager.COL_SNIPER_CORE, reload_progress * 0.55)
			_reload_ring_mat.albedo_color = Color(col.r, col.g, col.b, lerpf(0.45, 0.80, reload_progress))
		var seg_count := maxi(_reload_segment_count, 1)
		for i in mini(seg_count, _reload_segment_nodes.size()):
			var seg := _reload_segment_nodes[i]
			if is_instance_valid(seg) and seg.material_override is StandardMaterial3D:
				var filled := reload_progress >= float(i) / float(seg_count)
				var smat := seg.material_override as StandardMaterial3D
				var scol := VfxManager.COL_SNIPER_CORE if filled else VfxManager.COL_CYAN
				smat.albedo_color = Color(scol.r, scol.g, scol.b, 0.90 if filled else 0.30)


func _start_dash(move_3d: Vector3) -> void:
	is_dashing = true
	dash_timer = dash_duration
	invuln_timer = Balance.units.player.phase_invuln if has_phase_step else Balance.units.player.dash_invuln
	dash_charges -= 1
	dash_recharge_timer = 0.0
	dash_dir = move_3d.normalized() if move_3d.length() > 0.1 else aim_direction.normalized()
	if weapon != null:
		weapon.cancel_recovery_on_dash()
	if arena != null and arena.has_method("is_aligned_with_gravity_wave"):
		if arena.is_aligned_with_gravity_wave(global_position, dash_dir):
			wave_boost_timer = 1.2
			# 顺向冲刺穿过重力波：青色擦过反馈
			VfxManager.spawn_ring_wave(global_position + Vector3(0.0, 0.12, 0.0), 0.35, 1.75, VfxManager.COL_CYAN, 0.24, 0.18)
			VfxManager.spawn_burst(global_position + Vector3(0.0, 0.65, 0.0), VfxManager.COL_CYAN, 10, {
				"lifetime": 0.28, "direction": dash_dir, "spread": 45.0, "speed_min": 2.5, "speed_max": 5.5,
			})
	dash_changed.emit(dash_charges, max_dash_charges, 0.0)


func take_damage(amount: float, is_hazard: bool = false) -> bool:
	if is_dead or combat_locked or is_invulnerable() or amount <= 0.0:
		return false
	var had_shield := shield > 0.0
	var dmg := amount * (float(Balance.units.player.hazard_scale) if (is_hazard and has_hazard_resistance) else 1.0)
	if is_hazard and has_status_resistance:
		dmg *= Balance.units.player.status_scale
	if has_adaptive_armor and shield > 0.0:
		dmg *= Balance.units.player.armor_scale
	var shield_skill = _skill_for("sophon_scatter")
	if shield_skill != null and shield_skill.temp_shield > 0:
		var buffer := minf(dmg, shield_skill.temp_shield)
		shield_skill.temp_shield -= buffer
		dmg -= buffer
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(hp - dmg, 0.0)
	if hp <= 0.0 and has_second_wind and not _second_wind_used:
		_second_wind_used = true
		hp = max_hp * Balance.units.player.second_wind
		invuln_timer = maxf(invuln_timer, Balance.units.player.second_invuln)
	if has_emergency_shield and not _emergency_used and hp > 0.0 and hp <= max_hp * Balance.units.player.emergency_limit:
		_emergency_used = true
		shield = minf(max_shield, shield + Balance.units.player.emergency_shield)
		invuln_timer = maxf(invuln_timer, Balance.units.player.emergency_invuln)
	post_hit_iframes = Balance.units.player.status_protect if has_status_resistance else Balance.units.player.hit_protect
	health_changed.emit(hp, max_hp, shield, max_shield)
	_hit_flash_timer = 0.12
	VfxManager.flash_unit(_visual_pivot, 0.12, VfxManager.COL_DANGER)
	VfxManager.spawn_burst(global_position + Vector3(0.0, 0.75, 0.0), VfxManager.COL_DANGER, 10, {
		"lifetime": 0.32, "speed_min": 2.4, "speed_max": 5.8,
	})
	if had_shield and shield <= 0.0:
		VfxManager.spawn_shield_break(global_position)
	if hp <= 0.0:
		is_dead = true
		if weapon != null:
			weapon.stop_firing()
		var loadout = arena.get("loadout") if is_instance_valid(arena) else null
		if loadout != null:
			loadout.stop()
		elif skills != null:
			skills.stop()
		VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
		VfxManager.spawn_burst(global_position + Vector3(0.0, 0.75, 0.0), VfxManager.COL_AMBER, 24, {"lifetime": 0.55})
		player_died.emit()
	else:
		VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
		VfxManager.request_hit_stop(0.10, 0.10)
	return true


func restore_full() -> void:
	hp = max_hp
	shield = max_shield
	health_changed.emit(hp, max_hp, shield, max_shield)


func on_enemy_killed() -> void:
	var restore := max_shield * shield_on_kill_ratio
	if has_shield_recovery:
		restore += Balance.units.player.shield_recovery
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
	if _visual_pivot != null and _hit_flash_timer <= 0.0:
		VfxManager.set_unit_tint_flash(_visual_pivot, 0.42 if is_invulnerable() else 0.0, VfxManager.COL_CYAN)
	if _body_mat == null:
		return
	if is_invulnerable():
		_body_mat.albedo_color = Color(0.85, 0.98, 1.0, 1.0)
	else:
		_body_mat.albedo_color = Color(0.22, 0.76, 0.96, 1.0)
