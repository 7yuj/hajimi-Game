extends Node3D
## 3D 白盒战斗场：管理玩家、波次刷怪、耀斑/黑域/引力波机关、保底安全区、相机震屏/顿帧与曲率样本拾取。

signal combat_won(node_id: String)
signal player_defeated
signal quest_material_picked(quest_id: String, node_id: String)
signal exit_requested

const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const PlayerScene := preload("res://scenes/player/player_3d.tscn")
const EnemyScene := preload("res://scenes/npcs/enemy_3d.tscn")
const SolarFlareScript := preload("res://scripts/combat/hazard_solar_flare.gd")
const DarkDomainScript := preload("res://scripts/combat/hazard_dark_domain.gd")

const SAFE_ZONE_POS := Vector3(0.0, 0.0, 8.0)
const SAFE_ZONE_RADIUS := 3.6
const ARENA_HALF := 13.5

var headless_mode: bool = false
var node_id: String = "battle_1"
var node_kind: String = "battle"
var map_data: Dictionary = {}
var mods: Dictionary = {}
var is_revisit: bool = false

var camera: Camera3D
var player: CharacterBody3D

var _enemies: Array[Node3D] = []
var _enemy_projectiles: Array[Node3D] = []
var _dark_domains: Array[Node3D] = []
var _wave_index: int = 0
var _waves: Array = []
var _combat_finished: bool = false
var _flare_timer: float = 2.8
var _wave_timer: float = 5.0
var _gravity_wave_active: bool = false
var _gravity_wave_radius: float = 0.0
var _gravity_wave_mesh: MeshInstance3D = null
var _gravity_wave_hit: Dictionary = {}

var _trauma: float = 0.0
var _shake_t: float = 0.0
var _hit_stop_id: int = 0

var _sample_pickup: Node3D = null
var _sample_quest_id: String = ""
var _sample_retry_cooldown: float = 0.0


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func setup_stage(p_node_id: String, p_kind: String, p_map: Dictionary, p_mods: Dictionary, p_revisit: bool, p_headless: bool = false) -> void:
	node_id = p_node_id
	node_kind = p_kind
	map_data = p_map
	mods = p_mods
	is_revisit = p_revisit
	headless_mode = p_headless
	_build_environment()
	_spawn_player()
	_setup_hazards()
	if is_revisit:
		_combat_finished = true
	else:
		_waves = Encounters.waves(int(map_data.get("chapter", 1)), node_id)
		_wave_index = 0
		if _waves.is_empty():
			push_error("No combat waves for chapter %s, node %s." % [map_data.get("chapter", 1), node_id])
			return
		_spawn_next_wave()


func _build_environment() -> void:
	if camera != null:
		return
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	light.shadow_enabled = not headless_mode
	add_child(light)

	camera = Camera3D.new()
	camera.position = Vector3(0.0, 13.5, 17.0)
	camera.rotation_degrees = Vector3(-54.0, 0.0, 0.0)
	camera.fov = 50.0
	add_child(camera)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF * 2.0, ARENA_HALF * 2.0)
	floor_mesh.mesh = plane
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.10, 0.13, 0.20, 1.0)
	floor_mesh.material_override = fmat
	add_child(floor_mesh)

	var safe_ring := MeshInstance3D.new()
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
	safe_label.position = SAFE_ZONE_POS + Vector3(0.0, 0.9, 0.0)
	safe_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	safe_label.font_size = 34
	safe_label.modulate = Color(0.35, 0.95, 0.65, 1.0)
	safe_label.text = "安全锚区"
	add_child(safe_label)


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
		spawn_dark_domain(Vector3(-5.5, 0.0, -2.5), 4.6)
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


func _clamp_outside_safe_zone(center: Vector3, hazard_radius: float) -> Vector3:
	var flat := Vector2(center.x - SAFE_ZONE_POS.x, center.z - SAFE_ZONE_POS.z)
	var min_dist := SAFE_ZONE_RADIUS + hazard_radius + 0.8
	if flat.length() < min_dist:
		var dir := flat.normalized() if flat.length() > 0.05 else Vector2(0.0, -1.0)
		flat = dir * min_dist
	return Vector3(
		clampf(SAFE_ZONE_POS.x + flat.x, -ARENA_HALF + 2.0, ARENA_HALF - 2.0),
		0.0,
		clampf(SAFE_ZONE_POS.z + flat.y, -ARENA_HALF + 2.0, ARENA_HALF - 2.0)
	)


func _spawn_next_wave() -> void:
	var wave: Array = _waves[_wave_index]
	_wave_index += 1
	var chapter := int(map_data.get("chapter", 1))
	var strength_pct := int(map_data.get("enemy_strength_percent", 100))
	var enemy_affixes: Array = map_data.get("enemy_affixes", [])
	var positions := [
		Vector3(0.0, 0.0, -7.0), Vector3(-6.0, 0.0, -5.0),
		Vector3(6.0, 0.0, -5.0), Vector3(-4.5, 0.0, -2.5),
		Vector3(4.5, 0.0, -2.5), Vector3(0.0, 0.0, -3.5),
	]
	for index in wave.size():
		var kind: String = wave[index]
		var affixes: Array = enemy_affixes if kind in ["elite", "boss"] else []
		var boss_id := Encounters.boss_id(chapter) if kind == "boss" else ""
		spawn_enemy(kind, positions[index], strength_pct, affixes, boss_id)


func spawn_enemy(kind: String, pos: Vector3, strength_pct: int = 100, affixes: Array = [], boss_id: String = "") -> Node3D:
	var enemy := EnemyScene.instantiate()
	add_child(enemy)
	enemy.global_position = pos
	enemy.configure(kind, strength_pct, affixes, self, boss_id)
	enemy.killed.connect(_on_enemy_killed)
	_enemies.append(enemy)
	return enemy


func _on_enemy_killed(enemy: Node3D, _by_hazard: bool) -> void:
	_enemies.erase(enemy)
	if is_instance_valid(player) and player.has_method("on_enemy_killed"):
		player.on_enemy_killed()
	add_trauma(0.18)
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
		if is_instance_valid(e) and not bool(e.get("is_dead")):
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
	_gravity_wave_active = true
	_gravity_wave_radius = 0.8
	_gravity_wave_hit.clear()
	if _gravity_wave_mesh == null:
		_gravity_wave_mesh = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.88
		torus.outer_radius = 1.0
		_gravity_wave_mesh.mesh = torus
		var gmat := StandardMaterial3D.new()
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.albedo_color = Color(0.62, 0.45, 1.0, 0.78)
		gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gravity_wave_mesh.material_override = gmat
		add_child(_gravity_wave_mesh)
	_gravity_wave_mesh.visible = true
	_gravity_wave_mesh.position = Vector3(0.0, 0.08, -2.0)
	_gravity_wave_mesh.scale = Vector3(_gravity_wave_radius, 1.0, _gravity_wave_radius)


func get_enemy_speed_multiplier_at(pos: Vector3, p_is_boss: bool) -> float:
	for domain in _dark_domains:
		if is_instance_valid(domain) and domain.has_method("contains_point_xz") and domain.contains_point_xz(pos):
			return 0.60 if p_is_boss else 0.20
	return 1.0


func is_aligned_with_gravity_wave(_pos: Vector3, dash_dir: Vector3) -> bool:
	if not _gravity_wave_active:
		return false
	var outward := Vector3(_pos.x, 0.0, _pos.z + 2.0).normalized()
	return outward.dot(dash_dir.normalized()) > 0.5


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func on_player_hit_feedback(is_crit: bool) -> void:
	add_trauma(0.24 if is_crit else 0.10)
	if is_crit:
		trigger_hit_stop(0.04, 0.08)


func on_singularity_detonate(_pos: Vector3) -> void:
	add_trauma(0.42)
	trigger_hit_stop(0.05, 0.06)


func trigger_hit_stop(duration: float = 0.05, slow: float = 0.06) -> void:
	if headless_mode or not is_inside_tree():
		return
	_hit_stop_id += 1
	var my_id := _hit_stop_id
	Engine.time_scale = slow
	await get_tree().create_timer(duration, true, false, true).timeout
	if is_inside_tree() and my_id == _hit_stop_id:
		Engine.time_scale = 1.0


func spawn_chain_arc(from_pos: Vector3, to_pos: Vector3) -> void:
	if headless_mode:
		return
	var beam := MeshInstance3D.new()
	var box := BoxMesh.new()
	var dist := from_pos.distance_to(to_pos)
	box.size = Vector3(0.08, 0.08, maxf(dist, 0.1))
	beam.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 0.95, 1.0, 0.9)
	beam.material_override = mat
	add_child(beam)
	beam.global_position = (from_pos + to_pos) * 0.5
	beam.look_at(to_pos, Vector3.UP)
	get_tree().create_timer(0.14).timeout.connect(func():
		if is_instance_valid(beam):
			beam.queue_free()
	)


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
	_sample_pickup.position = Vector3(0.0, 0.6, 0.0)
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
		if _trauma > 0.0:
			var real_dt := delta / maxf(Engine.time_scale, 0.0001)
			_trauma = maxf(_trauma - 1.4 * real_dt, 0.0)
			_shake_t += real_dt * 32.0
			var shake := _trauma * _trauma
			camera.h_offset = 0.45 * shake * sin(_shake_t * 1.7)
			camera.v_offset = 0.35 * shake * sin(_shake_t * 2.3)
		else:
			camera.h_offset = 0.0
			camera.v_offset = 0.0


func _physics_process(delta: float) -> void:
	if not _combat_finished and not headless_mode:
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

	if _gravity_wave_active:
		_gravity_wave_radius += 11.0 * delta
		if _gravity_wave_mesh != null:
			_gravity_wave_mesh.scale = Vector3(_gravity_wave_radius, 1.0, _gravity_wave_radius)
		var origin := Vector3(0.0, 0.0, -2.0)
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
				if absf(enemy.global_position.x) >= ARENA_HALF - 0.6 or absf(enemy.global_position.z) >= ARENA_HALF - 0.6:
					if enemy.has_method("take_damage"):
						enemy.take_damage(18.0, Vector3.ZERO, true)
		if _gravity_wave_radius >= 15.0:
			_gravity_wave_active = false
			if _gravity_wave_mesh != null:
				_gravity_wave_mesh.visible = false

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
