extends Node3D
## 3D 战斗场：加载场地并管理玩家、敌人波次、环境机关、安全区与曲率样本。

signal combat_won(node_id: String)
signal player_defeated
signal quest_material_picked(quest_id: String, node_id: String)
signal exit_requested

const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const BossAI = preload("res://scripts/combat/boss_ai.gd")
const PlayerScene := preload("res://scenes/player/player_3d.tscn")
const EnemyScene := preload("res://scenes/npcs/enemy_3d.tscn")
const EnemyModels := preload("res://scripts/combat/enemy_models.gd")
const SolarFlareScript := preload("res://scripts/combat/hazard_solar_flare.gd")
const DarkDomainScript := preload("res://scripts/combat/hazard_dark_domain.gd")
const UnstableOrbitScript := preload("res://scripts/combat/hazard_unstable_orbit.gd")
const SfxSynthScript := preload("res://scripts/audio/sfx_synth.gd")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")

const SAFE_ZONE_POS := Vector3(0.0, 0.0, 8.0)
const SAFE_ZONE_RADIUS := 3.6
const ARENA_HALF := 13.5

var skills
var loadout
var headless_mode: bool = false
var node_id: String = "battle_1"
var node_kind: String = "battle"
var map_data: Dictionary = {}
var mods: Dictionary = {}
var is_revisit: bool = false

var camera: Camera3D
var player: CharacterBody3D
var _main_light: DirectionalLight3D = null
var low_quality_mode: bool = false

var _enemies: Array[Node3D] = []
var _enemy_projectiles: Array[Node3D] = []
var _dark_domains: Array[Node3D] = []
var _blockade_traps: Array[Dictionary] = []
var _active_telegraphs: Dictionary = {}
var _wave_index: int = 0
var _waves: Array = []
var _combat_finished: bool = false
var _flare_timer: float = 2.8
var _wave_timer: float = 5.0
var _orbit_timer: float = 3.8
var sfx: Node = null
var _gravity_wave_active: bool = false
var _gravity_wave_radius: float = 0.0
var _gravity_wave_mesh: MeshInstance3D = null
var _gravity_wave_hit: Dictionary = {}
var _gravity_wave_ripple_timer: float = 0.0
var _player_in_dark_domain: bool = false

var _sample_pickup: Node3D = null
var _sample_quest_id: String = ""
var _sample_retry_cooldown: float = 0.0
var _combat_locked: bool = false


func _exit_tree() -> void:
	# 仅当当前场地仍绑定在 VfxManager 时清理，避免旧场地延迟退出时误清下一场顿帧与特效
	if VfxManager._stage == self:
		VfxManager.clear_stage_vfx()


func skill_field_scale(pos: Vector3, orb: bool) -> float:
	if loadout != null and loadout.running:
		return loadout.field_scale(pos, orb)
	return skills.field_scale(pos, orb) if skills != null and skills.running else 1.0


func skill_windup_scale(enemy) -> float:
	if loadout != null and loadout.running:
		return loadout.windup_scale(enemy)
	return skills.windup_scale(enemy) if skills != null and skills.running else 1.0


func skill_collision(enemy) -> void:
	var runtime = loadout.runtime_for("sophon_scatter") if loadout != null else skills
	if runtime != null:
		runtime.collision(enemy)


func is_combat_locked() -> bool:
	return _combat_locked


func lock_combat_for_end_sequence() -> void:
	if _combat_locked:
		return
	_combat_locked = true
	_combat_finished = true
	if is_instance_valid(player) and player.has_method("set_combat_locked"):
		player.set_combat_locked(true)
	for proj in get_enemy_projectiles():
		if is_instance_valid(proj):
			proj.queue_free()
	_enemy_projectiles.clear()
	for id_var in _active_telegraphs.keys():
		var rec: Variant = _active_telegraphs[id_var]
		if rec is Dictionary:
			var warn_root: Variant = (rec as Dictionary).get("root")
			if warn_root is Node and is_instance_valid(warn_root):
				(warn_root as Node).queue_free()
	_active_telegraphs.clear()


func setup_stage(p_node_id: String, p_kind: String, p_map: Dictionary, p_mods: Dictionary, p_revisit: bool, p_headless: bool = false) -> void:
	node_id = p_node_id
	node_kind = p_kind
	map_data = p_map
	mods = p_mods
	is_revisit = p_revisit
	headless_mode = p_headless
	if sfx == null:
		sfx = SfxSynthScript.new()
		add_child(sfx)
	sfx.headless_mode = headless_mode
	_build_environment()
	VfxManager.bind_stage(self, camera, headless_mode)
	_spawn_player()
	_setup_hazards()
	if is_revisit:
		_combat_finished = true
	else:
		_waves = Encounters.waves(int(map_data.get("chapter", 1)), node_id, int(mods.get("battle_number", 0)))
		_wave_index = 0
		if _waves.is_empty():
			push_error("No combat waves for chapter %s, node %s." % [map_data.get("chapter", 1), node_id])
			return
		_spawn_next_wave()


func _build_environment() -> void:
	if camera != null:
		return
	_main_light = DirectionalLight3D.new()
	_main_light.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	low_quality_mode = GraphicsSettings.low_quality
	_main_light.shadow_enabled = (not headless_mode) and (not low_quality_mode)
	add_child(_main_light)

	camera = Camera3D.new()
	camera.position = Vector3(0.0, 13.5, 17.0)
	camera.rotation_degrees = Vector3(-54.0, 0.0, 0.0)
	camera.fov = 50.0
	add_child(camera)

	var deck: Node3D
	var chapter := int(map_data.get("chapter", 1))
	if chapter == 1 and node_kind == "battle":
		match node_id:
			"battle_1", "battle_3":
				deck = ModelLoader.instantiate_glb("res://assets/models/i01_shadow_recovery.glb")
				if deck != null:
					deck.name = "ShadowRecoveryYard"
					_add_shadow_recovery_lighting()
			"battle_2", "battle_4":
				deck = ModelLoader.instantiate_glb("res://assets/models/i02_coolant_concourse.glb")
				if deck != null:
					deck.name = "CoolantConcourse"
					_add_coolant_concourse_lighting()
	elif chapter == 1 and node_kind == "elite" and node_id == "elite_1":
		deck = ModelLoader.instantiate_glb("res://assets/models/i03_phased_array.glb")
		if deck != null:
			deck.name = "PhasedArrayPlatform"
			_add_phased_array_lighting()
	elif chapter == 1 and node_kind == "boss" and node_id == "boss":
		deck = ModelLoader.instantiate_glb("res://assets/models/i04_airlock_ring.glb")
		if deck != null:
			deck.name = "ShelterAirlockRing"
			_add_arena_lighting(Vector3(-49.0, -120.0, 0.0), Color(1.0, 0.87, 0.71), 1.36,
				Color(0.030, 0.039, 0.063), Color(0.58, 0.66, 0.78), 0.79)
	elif chapter == 2 and node_kind == "battle" and node_id in ["battle_1", "battle_3"]:
		deck = ModelLoader.instantiate_glb("res://assets/models/ii01_relay_maintenance.glb")
		if deck != null:
			deck.name = "RelayMaintenanceHall"
			_add_arena_lighting(Vector3(-46.0, -136.0, 0.0), Color(0.76, 0.95, 1.0), 1.44,
				Color(0.025, 0.049, 0.064), Color(0.55, 0.72, 0.79), 0.89)
	elif chapter == 2 and node_kind == "battle" and node_id in ["battle_2", "battle_4"]:
		deck = ModelLoader.instantiate_glb("res://assets/models/ii02_wake_sampling.glb")
		if deck != null:
			deck.name = "WakeSamplingPlatform"
			_add_arena_lighting(Vector3(-54.0, -118.0, 0.0), Color(0.80, 0.88, 1.0), 1.42,
				Color(0.024, 0.039, 0.071), Color(0.52, 0.61, 0.85), 0.87)
	elif chapter == 2 and node_kind == "elite" and node_id == "elite_1":
		deck = ModelLoader.instantiate_glb("res://assets/models/ii03_oscillation_core.glb")
		if deck != null:
			deck.name = "OscillationCore"
			_add_arena_lighting(Vector3(-51.0, -135.0, 0.0), Color(0.96, 1.0, 0.89), 1.34,
				Color(0.031, 0.048, 0.050), Color(0.55, 0.71, 0.71), 0.84)
	elif chapter == 2 and node_kind == "boss" and node_id == "boss":
		deck = ModelLoader.instantiate_glb("res://assets/models/ii04_broadcast_antenna.glb")
		if deck != null:
			deck.name = "BroadcastAntennaArray"
			_add_arena_lighting(Vector3(-54.0, -125.0, 0.0), Color(0.84, 0.93, 1.0), 1.37,
				Color(0.024, 0.039, 0.066), Color(0.56, 0.70, 0.83), 0.86)
	elif chapter == 3 and node_kind == "battle" and node_id in ["battle_1", "battle_3"]:
		deck = ModelLoader.instantiate_glb("res://assets/models/iii01_dark_domain_rail.glb")
		if deck != null:
			deck.name = "DarkDomainSeveredRail"
			_add_arena_lighting(Vector3(-52.0, -131.0, 0.0), Color(0.89, 0.82, 1.0), 1.48,
				Color(0.022, 0.019, 0.043), Color(0.63, 0.60, 0.84), 0.86)
	elif chapter == 3 and node_kind == "battle" and node_id in ["battle_2", "battle_4"]:
		deck = ModelLoader.instantiate_glb("res://assets/models/iii02_cleanup_beacon.glb")
		if deck != null:
			deck.name = "CleanupBeaconStack"
			_add_arena_lighting(Vector3(-48.0, -119.0, 0.0), Color(0.87, 0.97, 1.0), 1.47,
				Color(0.023, 0.035, 0.046), Color(0.57, 0.72, 0.76), 0.87)
	elif chapter == 3 and node_kind == "elite" and node_id in ["elite_1", "elite_2"]:
		deck = ModelLoader.instantiate_glb("res://assets/models/iii03_deadline_observatory.glb")
		if deck != null:
			deck.name = "DeadlineObservationGallery"
			_add_arena_lighting(Vector3(-52.0, -131.0, 0.0), Color(0.93, 0.84, 1.0), 1.38,
				Color(0.026, 0.025, 0.043), Color(0.64, 0.60, 0.78), 0.88)
	elif chapter == 3 and node_kind == "boss" and node_id == "boss":
		deck = ModelLoader.instantiate_glb("res://assets/models/iii04_dimensional_singularity.glb")
		if deck != null:
			deck.name = "DimensionalSingularityPlatform"
			_add_arena_lighting(Vector3(-52.0, -124.0, 0.0), Color(0.87, 0.91, 1.0), 1.41,
				Color(0.022, 0.025, 0.043), Color(0.55, 0.65, 0.83), 0.87)
	if deck == null:
		deck = ModelLoader.instantiate_glb("res://assets/models/arena_deck.glb")
	if deck != null:
		add_child(deck)
	else:
		var floor_mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(ARENA_HALF * 2.0, ARENA_HALF * 2.0)
		floor_mesh.mesh = plane
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.10, 0.13, 0.20, 1.0)
		floor_mesh.material_override = fmat
		add_child(floor_mesh)

	var safe_ring := MeshInstance3D.new()
	safe_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var torus := TorusMesh.new()
	torus.inner_radius = SAFE_ZONE_RADIUS - 0.12
	torus.outer_radius = SAFE_ZONE_RADIUS
	safe_ring.mesh = torus
	safe_ring.position = SAFE_ZONE_POS + Vector3(0.0, 0.03, 0.0)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.22, 0.92, 0.56, 0.85)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	safe_ring.material_override = smat
	add_child(safe_ring)

	var safe_label := Label3D.new()
	safe_label.name = "SafeAnchorLabel"
	safe_label.position = SAFE_ZONE_POS + Vector3(0.0, 0.55, 2.35)
	safe_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	safe_label.font_size = 52
	safe_label.outline_size = 15
	safe_label.outline_modulate = Color(0.023, 0.045, 0.036, 1.0)
	safe_label.render_priority = 10
	safe_label.outline_render_priority = 9
	safe_label.modulate = Color(0.35, 0.95, 0.65, 1.0)
	safe_label.text = "安全锚区"
	add_child(safe_label)


func _add_shadow_recovery_lighting() -> void:
	_main_light.rotation_degrees = Vector3(-41.0, -136.0, 0.0)
	_main_light.light_color = Color(1.0, 0.75, 0.51)
	_main_light.light_energy = 1.46
	_main_light.light_specular = 0.22
	_main_light.directional_shadow_max_distance = 48.0
	_add_space_environment(Color(0.035, 0.054, 0.089), Color(0.57, 0.66, 0.83), 0.66)


func _add_coolant_concourse_lighting() -> void:
	_main_light.rotation_degrees = Vector3(-49.0, -124.0, 0.0)
	_main_light.light_color = Color(0.73, 0.89, 1.0)
	_main_light.light_energy = 1.52
	_main_light.light_specular = 0.18
	_main_light.directional_shadow_max_distance = 48.0
	_add_space_environment(Color(0.025, 0.042, 0.071), Color(0.55, 0.71, 0.86), 0.80)


func _add_phased_array_lighting() -> void:
	_main_light.rotation_degrees = Vector3(-57.0, -128.0, 0.0)
	_main_light.light_color = Color(1.0, 0.87, 0.72)
	_main_light.light_energy = 1.28
	_main_light.light_specular = 0.13
	_main_light.directional_shadow_max_distance = 48.0
	_add_space_environment(Color(0.047, 0.038, 0.066), Color(0.60, 0.61, 0.78), 0.78)


func _add_arena_lighting(angle: Vector3, light_color: Color, light_intensity: float,
		background: Color, ambient: Color, ambient_intensity: float) -> void:
	_main_light.rotation_degrees = angle
	_main_light.light_color = light_color
	_main_light.light_energy = light_intensity
	_main_light.light_specular = 0.13
	_main_light.directional_shadow_max_distance = 48.0
	_add_space_environment(background, ambient, ambient_intensity)


func _add_space_environment(background: Color, ambient: Color, intensity: float) -> void:
	var space := WorldEnvironment.new()
	var look := Environment.new()
	look.background_mode = Environment.BG_COLOR
	look.background_color = background
	look.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	look.ambient_light_color = ambient
	look.ambient_light_energy = intensity
	space.environment = look
	add_child(space)


func _spawn_player() -> void:
	player = PlayerScene.instantiate()
	add_child(player)
	player.global_position = SAFE_ZONE_POS
	player.apply_run_modifiers(mods, self, camera)
	player.player_died.connect(_on_player_died)


func _setup_hazards() -> void:
	var affixes: Array = map_data.get("affixes", [])
	var sim_count: int = int(map_data.get("simultaneous_hazards", 1))
	if "dark_domain" in affixes or sim_count >= 2:
		var east := int(map_data.get("chapter", 1)) == 3 and node_kind == "elite" and node_id == "elite_2"
		spawn_dark_domain(Vector3(5.5 if east else -5.5, 0.0, -2.5), 4.6)
	if "gravity_wave" in affixes:
		_wave_timer = 4.5


func spawn_dark_domain(center: Vector3, r: float = 4.6) -> Node3D:
	var pos := _clamp_outside_safe_zone(center, r)
	var domain: Node3D = DarkDomainScript.new()
	add_child(domain)
	domain.setup(pos, r)
	_dark_domains.append(domain)
	return domain


func spawn_solar_flare(center: Vector3, r: float = 4.2) -> Node3D:
	var pos := _clamp_outside_safe_zone(center, r)
	var flare: Node3D = SolarFlareScript.new()
	add_child(flare)
	flare.setup(pos, r, float(mods.get("env_damage_mult", 0.0)), self)
	return flare


func spawn_unstable_orbit(center: Vector3, r: float = 3.4) -> Node3D:
	var pos := _clamp_outside_safe_zone(center, r)
	var orbit: Node3D = UnstableOrbitScript.new()
	add_child(orbit)
	orbit.setup(pos, r, float(mods.get("env_damage_mult", 0.0)), self)
	return orbit


func spawn_blockade_trap(center: Vector3, radius: float, duration: float, slow_ratio: float) -> Node3D:
	var root := VfxManager.create_blockade_trap_visual(radius, slow_ratio)
	root.position = Vector3(center.x, 0.03, center.z)
	add_child(root)
	VfxManager.spawn_ring_wave(Vector3(center.x, 0.08, center.z), 0.35, radius, VfxManager.COL_BLOCKADE, 0.28, 0.16)
	VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
	_blockade_traps.append({"node": root, "pos": Vector3(center.x, 0.0, center.z), "radius": radius, "timer": duration, "slow": slow_ratio})
	return root


func play_sfx(tag: String, vol_db: float = -9.0) -> void:
	if sfx != null and sfx.has_method("play_sfx"):
		sfx.play_sfx(tag, vol_db)


func _clamp_outside_safe_zone(center: Vector3, hazard_radius: float) -> Vector3:
	var limit := ARENA_HALF - 2.0
	var upper := Vector2(limit, limit)
	var lower := -upper
	var anchor := Vector2(SAFE_ZONE_POS.x, SAFE_ZONE_POS.z)
	var target := Vector2(center.x, center.z).clamp(lower, upper)
	var min_dist := SAFE_ZONE_RADIUS + hazard_radius + 0.8
	var offset := target - anchor
	if offset.length() < min_dist:
		var away := offset.normalized() if offset.length() > 0.05 else Vector2.UP
		target = (anchor + away * min_dist).clamp(lower, upper)
		if target.distance_to(anchor) < min_dist - 0.001:
			target = anchor + Vector2.UP * min_dist
	return Vector3(target.x, 0.0, target.y)


func _spawn_next_wave() -> void:
	var wave: Array = _waves[_wave_index]
	_wave_index += 1
	var chapter := int(map_data.get("chapter", 1))
	# Standalone arena previews omit the tier. Generated maps require both multipliers.
	var strength_pct := int(map_data["enemy_strength_percent"]) if map_data.has("tier") else int(map_data.get("enemy_strength_percent", 100))
	var enemy_affixes: Array = map_data.get("enemy_affixes", [])
	var positions := [
		Vector3(0.0, 0.0, -7.0), Vector3(-6.0, 0.0, -5.0),
		Vector3(6.0, 0.0, -5.0), Vector3(-4.5, 0.0, -2.5),
		Vector3(4.5, 0.0, -2.5), Vector3(0.0, 0.0, -3.5), Vector3(-4.0, 0.0, -2.5),
	]
	if chapter == 3:
		match node_id:
			"battle_1", "battle_3":
				positions[2] = Vector3(4.0, 0.0, -5.0)
			"elite_1", "elite_2":
				positions[1] = Vector3(-3.8, 0.0, -5.0)
				positions[2] = Vector3(3.8, 0.0, -5.0)
				positions[3] = Vector3(-2.0, 0.0, -2.0)
			"boss":
				positions[1] = Vector3(-7.1, 0.0, -4.7)
				positions[2] = Vector3(3.6, 0.0, -5.0)
				positions[3] = Vector3(7.8, 0.0, -3.0)
				positions[4] = Vector3(7.0, 0.0, 1.0)
				positions[6] = Vector3(-7.0, 0.0, 1.0)
	for index in wave.size():
		var kind: String = wave[index]
		var affixes: Array = enemy_affixes if kind in ["elite", "boss"] else []
		var boss_id := Encounters.boss_id(chapter) if kind == "boss" else ""
		var visual := EnemyModels.wave_variant(chapter, node_id, _wave_index - 1, index)
		spawn_enemy(kind, positions[index], strength_pct, affixes, boss_id, visual)


func spawn_enemy(kind: String, pos: Vector3, strength_pct: int = 100, affixes: Array = [],
		boss_id: String = "", visual: Array = []) -> Node3D:
	var enemy := EnemyScene.instantiate()
	add_child(enemy)
	enemy.global_position = pos
	enemy.configure(kind, strength_pct, affixes, self, boss_id, int(map_data.get("chapter", 1)), visual,
		int(map_data["enemy_damage_percent"]) if map_data.has("tier") else 100, int(mods.get("threat_level", 0)))
	enemy.killed.connect(_on_enemy_killed)
	if enemy.is_boss and enemy.has_signal("boss_attack_telegraphed"):
		enemy.boss_attack_telegraphed.connect(func(pattern: String, dir: Vector3, seconds: float): _spawn_boss_telegraph(enemy, pattern, dir, seconds))
		enemy.boss_attack_fired.connect(func(): _clear_boss_telegraph(enemy))
	_enemies.append(enemy)
	return enemy


func _on_enemy_killed(enemy: Node3D, _by_hazard: bool) -> void:
	_enemies.erase(enemy)
	if skills != null and skills.running:
		skills.on_kill(enemy)
	if enemy.is_boss:
		_clear_boss_telegraph(enemy)
	if is_instance_valid(player) and player.has_method("on_enemy_killed"):
		player.on_enemy_killed()
	if not _combat_finished and get_living_enemies().is_empty():
		if _wave_index < _waves.size():
			_spawn_next_wave()
		else:
			_combat_finished = true
			combat_won.emit(node_id)


func _on_player_died() -> void:
	player_defeated.emit()


func get_player() -> Node3D:
	return player


func get_living_enemies() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for e in _enemies:
		if is_instance_valid(e) and not e.is_queued_for_deletion() and not bool(e.get("is_dead")):
			alive.append(e)
	return alive


func register_enemy_projectile(proj: Node3D) -> void:
	if is_instance_valid(proj):
		_enemy_projectiles.append(proj)


func get_enemy_projectiles() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for p in _enemy_projectiles:
		if is_instance_valid(p):
			alive.append(p)
	_enemy_projectiles = alive
	return alive


func trigger_gravity_wave() -> void:
	play_sfx("gravity_wave", -9.0)
	_gravity_wave_active = true
	_gravity_wave_radius = 0.8
	_gravity_wave_ripple_timer = 0.0
	_gravity_wave_hit.clear()
	if _gravity_wave_mesh == null:
		_gravity_wave_mesh = MeshInstance3D.new()
		_gravity_wave_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var torus := TorusMesh.new()
		torus.inner_radius = 0.88
		torus.outer_radius = 1.0
		_gravity_wave_mesh.mesh = torus
		var gmat := StandardMaterial3D.new()
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.albedo_color = Color(VfxManager.COL_GRAVITY.r, VfxManager.COL_GRAVITY.g, VfxManager.COL_GRAVITY.b, 0.78)
		gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gravity_wave_mesh.material_override = gmat
		add_child(_gravity_wave_mesh)
	_gravity_wave_mesh.visible = true
	_gravity_wave_mesh.position = Vector3(0.0, 0.08, -2.0)
	_gravity_wave_mesh.scale = Vector3(_gravity_wave_radius, 1.0, _gravity_wave_radius)


func is_player_in_dark_domain() -> bool:
	if not is_instance_valid(player):
		return false
	for domain in _dark_domains:
		if is_instance_valid(domain) and domain.has_method("contains_point_xz") and domain.contains_point_xz(player.global_position):
			return true
	return false


func get_enemy_speed_multiplier_at(pos: Vector3, p_is_boss: bool) -> float:
	var mult: float = 1.0
	for domain in _dark_domains:
		if is_instance_valid(domain) and domain.has_method("contains_point_xz") and domain.contains_point_xz(pos):
			mult *= (0.60 if p_is_boss else 0.20)
			break
	for trap in _blockade_traps:
		var tpos: Vector3 = trap["pos"]
		var d: float = Vector2(pos.x - tpos.x, pos.z - tpos.z).length()
		if d <= float(trap["radius"]):
			mult *= (1.0 - float(trap["slow"]) * (0.5 if p_is_boss else 1.0))
			break
	return mult


func is_aligned_with_gravity_wave(_pos: Vector3, dash_dir: Vector3) -> bool:
	if not _gravity_wave_active:
		return false
	var outward := Vector3(_pos.x, 0.0, _pos.z + 2.0).normalized()
	return outward.dot(dash_dir.normalized()) > 0.5


func on_player_hit_feedback(is_crit: bool) -> void:
	if is_crit:
		VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
		trigger_hit_stop(0.12, 0.05)


func on_singularity_detonate(pos: Vector3) -> void:
	VfxManager.spawn_ring_wave(Vector3(pos.x, 0.12, pos.z), 0.4, 4.4, VfxManager.COL_GRAVITY_BRIGHT, 0.34, 0.22)
	VfxManager.spawn_burst(pos + Vector3(0.0, 0.55, 0.0), VfxManager.COL_GRAVITY, 24, {
		"lifetime": 0.46, "speed_min": 3.2, "speed_max": 7.6,
	})
	VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
	trigger_hit_stop(0.08, 0.08)


func trigger_hit_stop(duration: float = 0.05, slow: float = 0.06) -> void:
	if headless_mode or not is_inside_tree():
		return
	VfxManager.request_hit_stop(duration, slow)


func spawn_chain_arc(from_pos: Vector3, to_pos: Vector3) -> void:
	VfxManager.spawn_chain_arc(from_pos, to_pos, VfxManager.COL_CYAN, 0.16)


func set_low_quality(enabled: bool) -> void:
	low_quality_mode = enabled
	GraphicsSettings.low_quality = enabled
	if _main_light != null:
		_main_light.shadow_enabled = (not headless_mode) and (not enabled)
	VfxManager.refresh_quality_settings()
	for domain in _dark_domains:
		if is_instance_valid(domain) and domain.has_method("set_low_quality"):
			domain.set_low_quality(enabled)


func spawn_beam_fx(from_pos: Vector3, to_pos: Vector3, color: Color = Color(0.361, 0.902, 1.0, 0.8), width: float = 0.08, duration: float = 0.14) -> void:
	if headless_mode or not is_inside_tree():
		return
	VfxManager.spawn_beam(from_pos, to_pos, color, width, duration)


func get_active_telegraph_count() -> int:
	return _active_telegraphs.size()


func get_boss_telegraph_state(boss: Node3D) -> Dictionary:
	if boss == null or not is_instance_valid(boss):
		return {}
	var rec: Variant = _active_telegraphs.get(boss.get_instance_id())
	return rec as Dictionary if rec is Dictionary else {}


func _spawn_boss_telegraph(boss: Node3D, pattern: String, dir: Vector3, _seconds: float) -> void:
	_clear_boss_telegraph(boss)
	play_sfx("boss_warn", -9.0)
	var root := Node3D.new()
	root.name = "BossTelegraph"
	root.set_meta(&"vfx_ignore", true)
	root.position = Vector3(0.0, 0.04, 0.0)
	var attack: Dictionary = BossAI.ATTACKS[pattern]
	var arc_deg: float = float(attack["arc"])
	var orbs: int = int(attack["orbs"])
	var offset_deg: float = float(attack.get("offset", 0.0))
	var aim: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
	if aim.length() < 0.01:
		aim = Vector3.FORWARD
	aim = aim.rotated(Vector3.UP, deg_to_rad(offset_deg))

	var border_mat := StandardMaterial3D.new()
	border_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	border_mat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.26)
	border_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var fill_mat := StandardMaterial3D.new()
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.albedo_color = Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.72)
	fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var fill_pivots: Array[Node3D] = []
	var fill_is_radial: bool = false
	boss.add_child(root)
	if pattern == "charge":
		var lane := MeshInstance3D.new()
		lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var box := BoxMesh.new()
		box.size = Vector3(1.8, 0.035, 11.0)
		lane.mesh = box
		lane.material_override = border_mat
		lane.position = aim * 5.5
		root.add_child(lane)
		lane.look_at(root.global_position + lane.position + aim, Vector3.UP)

		var pivot := Node3D.new()
		root.add_child(pivot)
		pivot.look_at(root.global_position + aim, Vector3.UP)
		var fill := MeshInstance3D.new()
		fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fbox := BoxMesh.new()
		fbox.size = Vector3(1.52, 0.045, 11.0)
		fill.mesh = fbox
		fill.material_override = fill_mat
		fill.position = Vector3(0.0, 0.012, -5.5)
		pivot.add_child(fill)
		pivot.scale = Vector3(1.0, 1.0, 0.06)
		fill_pivots.append(pivot)
	elif is_equal_approx(arc_deg, 360.0):
		fill_is_radial = true
		var ring := MeshInstance3D.new()
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var torus := TorusMesh.new()
		torus.inner_radius = 4.6
		torus.outer_radius = 5.0
		ring.mesh = torus
		ring.material_override = fill_mat
		root.add_child(ring)

		var fill := MeshInstance3D.new()
		fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cyl := CylinderMesh.new()
		cyl.top_radius = 4.75
		cyl.bottom_radius = 4.75
		cyl.height = 0.035
		fill.mesh = cyl
		fill.material_override = border_mat
		fill.scale = Vector3(0.08, 1.0, 0.08)
		root.add_child(fill)
		fill_pivots.append(fill)
	else:
		var arc_rad: float = deg_to_rad(arc_deg)
		var divisor: float = float(maxi(1, orbs - 1))
		for i in orbs:
			var strip_dir: Vector3 = aim.rotated(Vector3.UP, -arc_rad * 0.5 + arc_rad * float(i) / divisor)
			var strip := MeshInstance3D.new()
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var box := BoxMesh.new()
			box.size = Vector3(0.36, 0.035, 9.0)
			strip.mesh = box
			strip.material_override = border_mat
			strip.position = strip_dir * 4.5
			root.add_child(strip)
			strip.look_at(root.global_position + strip.position + strip_dir, Vector3.UP)

			var pivot := Node3D.new()
			root.add_child(pivot)
			pivot.look_at(root.global_position + strip_dir, Vector3.UP)
			var fill := MeshInstance3D.new()
			fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var fbox := BoxMesh.new()
			fbox.size = Vector3(0.24, 0.048, 9.0)
			fill.mesh = fbox
			fill.material_override = fill_mat
			fill.position = Vector3(0.0, 0.012, -4.5)
			pivot.add_child(fill)
			pivot.scale = Vector3(1.0, 1.0, 0.06)
			fill_pivots.append(pivot)

	var flash_mat: StandardMaterial3D = fill_mat if not fill_is_radial else border_mat
	var flash_base_color: Color = flash_mat.albedo_color
	_active_telegraphs[boss.get_instance_id()] = {
		"root": root,
		"boss": boss,
		"fill_pivots": fill_pivots,
		"fill_is_radial": fill_is_radial,
		"flash_mat": flash_mat,
		"base_color": flash_base_color,
		"progress": 0.0,
		"flashing": false,
	}
	_sync_single_boss_telegraph(_active_telegraphs[boss.get_instance_id()])


func _sync_single_boss_telegraph(rec: Dictionary) -> bool:
	var boss: Variant = rec.get("boss")
	var root: Variant = rec.get("root")
	if not (boss is Node3D) or not is_instance_valid(boss) or bool((boss as Node3D).get("is_dead")):
		if root is Node and is_instance_valid(root):
			(root as Node).queue_free()
		return false
	var ai: Variant = (boss as Node3D).get("boss_ai")
	if ai == null or not ai.is_winding_up():
		if root is Node and is_instance_valid(root):
			(root as Node).queue_free()
		return false
	# 统一以 boss_ai 真实剩余前摇驱动填充与末段 0.15s 闪烁，自动跟随黑域减速与过载加速
	var prog: float = ai.get_windup_progress()
	var rem: float = ai.get_windup_remaining()
	rec["progress"] = prog
	var fill_is_radial: bool = bool(rec.get("fill_is_radial", false))
	var fill_pivots: Array = rec.get("fill_pivots", [])
	for fp_var in fill_pivots:
		if fp_var is Node3D and is_instance_valid(fp_var):
			var fp := fp_var as Node3D
			if fill_is_radial:
				var s := lerpf(0.08, 1.0, prog)
				fp.scale = Vector3(s, 1.0, s)
			else:
				fp.scale = Vector3(1.0, 1.0, lerpf(0.06, 1.0, prog))
	var flash_mat := rec.get("flash_mat") as StandardMaterial3D
	if flash_mat != null:
		var base_col: Color = rec.get("base_color", Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.72))
		var flashing := rem <= 0.15
		rec["flashing"] = flashing
		if flashing:
			var wave := 0.5 + 0.5 * sin(clampf((0.15 - rem) / 0.15, 0.0, 1.0) * PI * 3.0)
			flash_mat.albedo_color = base_col.lerp(Color(1.0, 0.80, 0.80, 0.84), 0.45 + 0.55 * wave)
		else:
			flash_mat.albedo_color = base_col
	return true


func _update_boss_telegraphs() -> void:
	if _active_telegraphs.is_empty():
		return
	var stale: Array = []
	for id_var in _active_telegraphs.keys():
		var rec: Variant = _active_telegraphs[id_var]
		if not (rec is Dictionary) or not _sync_single_boss_telegraph(rec as Dictionary):
			stale.append(id_var)
	for id_var in stale:
		_active_telegraphs.erase(id_var)


func _clear_boss_telegraph(boss: Node3D) -> void:
	var id := boss.get_instance_id()
	var rec: Variant = _active_telegraphs.get(id)
	if rec is Dictionary:
		var warning: Variant = (rec as Dictionary).get("root")
		if warning is Node3D and is_instance_valid(warning):
			(warning as Node3D).queue_free()
	elif rec is Node3D and is_instance_valid(rec):
		(rec as Node3D).queue_free()
	_active_telegraphs.erase(id)


func spawn_quest_material_if_needed(run_state: Dictionary) -> void:
	if _sample_pickup != null:
		return
	var quests: Dictionary = map_data.get("quests", {})
	var q_states: Dictionary = run_state.get("quest_states", {})
	for qid_var in quests:
		var qid: String = String(qid_var)
		var q_state: Dictionary = q_states.get(qid, {})
		if String(q_state.get("status", "")) != "accepted":
			continue
		var quest: Dictionary = quests[qid]
		var mats: Array = quest.get("materials", [])
		var collected: Array = q_state.get("materials", [])
		if node_id in mats and node_id not in collected:
			_sample_quest_id = qid
			_create_sample_pickup()
			return


func _create_sample_pickup() -> void:
	_sample_pickup = Node3D.new()
	_sample_pickup.position = Vector3(0.0, 0.2, 0.0)
	var sample_glb: Node3D = ModelLoader.instantiate_glb("res://assets/models/prop_curvature_sample.glb")
	if sample_glb != null:
		_sample_pickup.add_child(sample_glb)
	else:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.7, 0.7, 0.7)
		mesh.mesh = box
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.2, 1.0, 0.85, 1.0)
		mesh.material_override = mat
		_sample_pickup.add_child(mesh)
	var lbl := Label3D.new()
	lbl.position = Vector3(0.0, 1.1, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 36
	lbl.text = "曲率样本 [走近/按E拾取]"
	_sample_pickup.add_child(lbl)
	add_child(_sample_pickup)


func _process(delta: float) -> void:
	if is_instance_valid(camera) and is_instance_valid(player):
		var target := player.global_position + Vector3(0.0, 13.5, 9.0)
		camera.global_position = camera.global_position.lerp(target, clampf(delta * 8.0, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	_update_boss_telegraphs()
	if not _combat_finished and not _combat_locked and not headless_mode:
		var affixes: Array = map_data.get("affixes", [])
		if "solar_flare" in affixes or int(map_data.get("simultaneous_hazards", 1)) >= 1:
			_flare_timer -= delta
			if _flare_timer <= 0.0:
				_flare_timer = 4.6
				var target_pos := player.global_position if is_instance_valid(player) else Vector3(0, 0, -3)
				spawn_solar_flare(target_pos, 4.2)
		if "gravity_wave" in affixes:
			_wave_timer -= delta
			if _wave_timer <= 0.0:
				_wave_timer = 5.5
				trigger_gravity_wave()
		if "unstable_orbit" in affixes:
			_orbit_timer -= delta
			if _orbit_timer <= 0.0:
				_orbit_timer = 4.2
				var target_pos := player.global_position if is_instance_valid(player) else Vector3(0, 0, -4)
				spawn_unstable_orbit(target_pos + Vector3(1.8, 0.0, -1.5), 3.4)

	for i in range(_blockade_traps.size() - 1, -1, -1):
		_blockade_traps[i]["timer"] = float(_blockade_traps[i]["timer"]) - delta
		if float(_blockade_traps[i]["timer"]) <= 0.0:
			var n: Node3D = _blockade_traps[i]["node"]
			if is_instance_valid(n):
				n.queue_free()
			_blockade_traps.remove_at(i)

	if _gravity_wave_active:
		_gravity_wave_radius += 11.0 * delta
		_gravity_wave_ripple_timer += delta
		if _gravity_wave_mesh != null:
			_gravity_wave_mesh.scale = Vector3(_gravity_wave_radius, 1.0, _gravity_wave_radius)
		var origin := Vector3(0.0, 0.0, -2.0)
		if _gravity_wave_ripple_timer >= 0.22:
			_gravity_wave_ripple_timer = 0.0
			VfxManager.spawn_ring_wave(Vector3(0.0, 0.05, -2.0), maxf(_gravity_wave_radius - 0.6, 0.4), _gravity_wave_radius + 0.35, Color(VfxManager.COL_GRAVITY_BRIGHT.r, VfxManager.COL_GRAVITY_BRIGHT.g, VfxManager.COL_GRAVITY_BRIGHT.b, 0.48), 0.26, 0.08, false, Vector3.FORWARD, true)
		for enemy in get_living_enemies():
			var eid := enemy.get_instance_id()
			if _gravity_wave_hit.has(eid):
				continue
			var flat := Vector3(enemy.global_position.x - origin.x, 0.0, enemy.global_position.z - origin.z)
			if absf(flat.length() - _gravity_wave_radius) <= 0.85:
				_gravity_wave_hit[eid] = true
				var outward := flat.normalized() if flat.length() > 0.05 else Vector3.FORWARD
				if enemy.has_method("apply_knockback"):
					enemy.apply_knockback(outward * 8.0)
				if enemy.has_method("interrupt_cast"):
					enemy.interrupt_cast(0.8)
				VfxManager.spawn_ring_wave(Vector3(enemy.global_position.x, 0.06, enemy.global_position.z), 0.25, 1.4, VfxManager.COL_GRAVITY_BRIGHT, 0.24, 0.20, false, Vector3.FORWARD, true)
				if absf(enemy.global_position.x) >= ARENA_HALF - 0.6 or absf(enemy.global_position.z) >= ARENA_HALF - 0.6:
					if enemy.has_method("take_damage"):
						enemy.take_damage(18.0, Vector3.ZERO, true)
		if _gravity_wave_radius >= 15.0:
			_gravity_wave_active = false
			if _gravity_wave_mesh != null:
				_gravity_wave_mesh.visible = false

	if not _dark_domains.is_empty() and is_instance_valid(player):
		var now_inside := is_player_in_dark_domain()
		if now_inside and not _player_in_dark_domain:
			VfxManager.spawn_ring_wave(player.global_position + Vector3(0.0, 0.08, 0.0), 0.35, 1.65, VfxManager.COL_MINT, 0.28, 0.16)
		_player_in_dark_domain = now_inside

	if _sample_pickup != null and is_instance_valid(player):
		_sample_retry_cooldown = maxf(_sample_retry_cooldown - delta, 0.0)
		_sample_pickup.rotate_y(delta * 2.2)
		var d := Vector2(player.global_position.x - _sample_pickup.global_position.x, player.global_position.z - _sample_pickup.global_position.z).length()
		if _sample_retry_cooldown <= 0.0 and (d <= 1.6 or (d <= 2.8 and InputRouter.consume_buffered(&"interact"))):
			_sample_retry_cooldown = 0.6
			quest_material_picked.emit(_sample_quest_id, node_id)


func confirm_sample_collected() -> void:
	if _sample_pickup != null and is_instance_valid(_sample_pickup):
		_sample_pickup.queue_free()
	_sample_pickup = null
