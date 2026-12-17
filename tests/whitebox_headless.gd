extends Node

const CombatDefs := preload("res://scripts/combat/combat_defs.gd")
const MainScene := preload("res://scenes/main/main.tscn")
const ArenaScene := preload("res://scenes/levels/arena_3d.tscn")
const PuzzleScene := preload("res://scenes/levels/puzzle_3d.tscn")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")

var _checks: int = 0
var _failures: int = 0
var _temp: DirAccess


func _ready() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_temp = DirAccess.create_temp("hajimi-whitebox")
	if _temp == null:
		printerr("FAIL: unable to create temp dir")
		get_tree().quit(1)
		return

	SaveManager.save_path = _temp.get_current_dir().path_join("whitebox.dat")
	preload("res://scripts/systems/player_preferences.gd").config_path = _temp.get_current_dir().path_join("whitebox_prefs.cfg")
	SaveManager.load_state()
	# Existing weapon/arena tests cover an account with all eight weapons.
	SaveManager._state.meta.merge(preload("res://scripts/systems/weapon_unlock_progress.gd").defaults(true), true)
	GameManager.restore_run()

	await _test_main_and_run_flow()
	await _test_player_dash_and_cancel()
	await _test_dual_weapons()
	await _test_hazards_and_safe_zone()
	await _test_light_puzzle()
	_test_touch_finger_isolation()
	await _test_review_regressions()
	await _test_step3a_weapons_hazards_and_ui()
	await _test_step3b_glb_pipeline_and_perf_ui()
	await _test_v2_first_chapter_arenas()
	await _test_v2_second_chapter_arenas()
	await _test_v2_third_chapter_arenas()
	await _test_v2_vfx_system()
	await _test_field_guide_ui()

	print("Whitebox headless: %d checks, %d failures" % [_checks, _failures])
	_temp = null
	get_tree().quit(0 if _failures == 0 else 1)


func _test_v2_first_chapter_arenas() -> void:
	var first := ArenaScene.instantiate()
	get_tree().root.add_child(first)
	first.setup_stage("battle_1", "battle", {"chapter": 1}, {}, true, true)
	_expect(first.get_node_or_null("ShadowRecoveryYard") != null, "chapter I battle 1 loads I-01")
	first.queue_free()
	await get_tree().process_frame

	var coolant := ArenaScene.instantiate()
	get_tree().root.add_child(coolant)
	coolant.setup_stage("battle_2", "battle", {"chapter": 1}, {}, false, true)
	var model := coolant.get_node_or_null("CoolantConcourse")
	_expect(model != null, "chapter I battle 2 loads I-02")
	_expect(model != null and model.find_child("I02_TrenchAndCrossings", true, false) != null,
		"I-02 runtime mesh contains the trench crossings")
	_expect(coolant.get_living_enemies().size() == 3, "I-02 uses original combat wave")
	var player: CharacterBody3D = coolant.get_player()
	_expect(player.global_position.is_equal_approx(coolant.SAFE_ZONE_POS), "I-02 keeps the safe spawn")
	coolant.set_physics_process(false)
	for enemy in coolant.get_living_enemies():
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	for z in [-8.1, -4.0, 0.0, 4.0, 8.1]:
		player.global_position = Vector3(-4.5, 0.0, z)
		InputRouter.touch_move_vector = Vector2.RIGHT
		for i in 95:
			await get_tree().physics_frame
		_expect(player.global_position.x > 2.45 and is_zero_approx(player.global_position.y),
			"I-02 flooring at z=%s connects the two lanes" % z)
	InputRouter.set_touch_preview(false)
	coolant.queue_free()
	await get_tree().process_frame

	var phased := ArenaScene.instantiate()
	get_tree().root.add_child(phased)
	phased.setup_stage("elite_1", "elite", {"chapter": 1}, {}, false, true)
	_expect(phased.get_node_or_null("PhasedArrayPlatform") != null, "chapter I elite 1 loads I-03")
	_expect(phased.get_living_enemies().size() == 3, "I-03 uses original elite encounter")
	var elite_player: CharacterBody3D = phased.get_player()
	_expect(elite_player.global_position.is_equal_approx(phased.SAFE_ZONE_POS), "I-03 keeps the safe spawn")
	phased.set_physics_process(false)
	for enemy in phased.get_living_enemies():
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	for approach: Vector2 in [Vector2(-8.0, 5.5), Vector2(8.0, 5.5), Vector2(0, -10.8)]:
		elite_player.global_position = Vector3(approach.x, 0.0, approach.y)
		InputRouter.touch_move_vector = -approach.normalized()
		for frame in 72:
			await get_tree().physics_frame
		_expect(elite_player.global_position.length() < 2.0, "I-03 approach %s reaches center" % approach)
	InputRouter.set_touch_preview(false)
	phased.queue_free()
	await get_tree().process_frame

	var airlock := ArenaScene.instantiate()
	get_tree().root.add_child(airlock)
	airlock.setup_stage("boss", "boss", {"chapter": 1}, {}, false, true)
	var airlock_model := airlock.get_node_or_null("ShelterAirlockRing")
	_expect(airlock_model != null and airlock_model.find_child("I04_RadialLockRods", true, false) != null,
		"chapter I Boss loads I-04 and its radial lock rods")
	var boss_wave: Array[Node3D] = airlock.get_living_enemies()
	_expect(boss_wave.size() == 6 and boss_wave[0].boss_ai != null
		and boss_wave[0].boss_ai.id == "shelter_guardian", "I-04 keeps the chapter I Boss encounter")
	await _check_arena_routes(airlock, Vector2.ZERO,
		[Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN], 10.5, "I-04 radial lanes")
	airlock.queue_free()
	await get_tree().process_frame

	for entry in [["battle_3", "ShadowRecoveryYard"], ["battle_4", "CoolantConcourse"]]:
		var revisit := ArenaScene.instantiate()
		get_tree().root.add_child(revisit)
		revisit.setup_stage(entry[0], "battle", {"chapter": 1}, {}, true, true)
		_expect(revisit.get_node_or_null(entry[1]) != null, "chapter I %s reuses its stable arena" % entry[0])
		revisit.queue_free()
		await get_tree().process_frame

	for location in [["battle_2", "battle", 2], ["elite_1", "elite", 2], ["boss", "boss", 2]]:
		var fallback := ArenaScene.instantiate()
		get_tree().root.add_child(fallback)
		fallback.setup_stage(location[0], location[1], {"chapter": location[2]}, {}, true, true)
		_expect(fallback.get_node_or_null("CoolantConcourse") == null
			and fallback.get_node_or_null("ShadowRecoveryYard") == null
			and fallback.get_node_or_null("PhasedArrayPlatform") == null
			and fallback.get_node_or_null("ShelterAirlockRing") == null,
			"chapter II does not use chapter I arenas")
		fallback.queue_free()
		await get_tree().process_frame


func _check_arena_routes(arena: Node3D, start: Vector2, routes: Array[Vector2],
		distance: float, description: String) -> void:
	var player: CharacterBody3D = arena.get_player()
	_expect(player.global_position.is_equal_approx(arena.SAFE_ZONE_POS), "%s keeps the safe spawn" % description)
	arena.set_physics_process(false)
	for enemy in arena.get_living_enemies():
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	for route in routes:
		player.global_position = Vector3(start.x, 0.0, start.y)
		InputRouter.touch_move_vector = route
		for frame in 102:
			await get_tree().physics_frame
		var end := Vector2(player.global_position.x, player.global_position.z)
		_expect((end - start).dot(route) > distance and is_zero_approx(player.global_position.y),
			"%s: direction %s stays level and connected" % [description, route])
	InputRouter.set_touch_preview(false)


func _test_v2_second_chapter_arenas() -> void:
	var hall := ArenaScene.instantiate()
	get_tree().root.add_child(hall)
	hall.setup_stage("battle_1", "battle", {"chapter": 2}, {}, false, true)
	var model := hall.get_node_or_null("RelayMaintenanceHall")
	_expect(model != null and model.find_child("II01_ThreeShortBridges", true, false) != null,
		"chapter II battle 1 loads II-01 and its three bridges")
	_expect(hall.get_living_enemies().size() == 3, "II-01 keeps the chapter II encounter")
	var player: CharacterBody3D = hall.get_player()
	_expect(player.global_position.is_equal_approx(hall.SAFE_ZONE_POS), "II-01 keeps the safe spawn")
	hall.set_physics_process(false)
	for enemy in hall.get_living_enemies():
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	for x in [-7.9, -3.95, 0.0, 3.95, 7.9]:
		player.position = Vector3(x, 0, 4.0)
		InputRouter.touch_move_vector = Vector2.UP
		for frame in 70:
			await get_tree().physics_frame
		_expect(player.position.z < -3.5 and is_zero_approx(player.position.y),
			"II-01 crossing at x=%s links both platforms" % x)
	InputRouter.set_touch_preview(false)
	hall.queue_free()
	await get_tree().process_frame

	var revisit := ArenaScene.instantiate()
	get_tree().root.add_child(revisit)
	revisit.setup_stage("battle_3", "battle", {"chapter": 2}, {}, true, true)
	_expect(revisit.get_node_or_null("RelayMaintenanceHall") != null, "chapter II battle 3 reuses II-01")
	revisit.queue_free()
	await get_tree().process_frame

	var sampling := ArenaScene.instantiate()
	get_tree().root.add_child(sampling)
	sampling.setup_stage("battle_2", "battle", {"chapter": 2}, {}, false, true)
	var arc_model := sampling.get_node_or_null("WakeSamplingPlatform")
	_expect(arc_model != null and arc_model.find_child("II02_ArcSamplingTracks", true, false) != null,
		"chapter II battle 2 loads II-02 and its curved tracks")
	_expect(sampling.get_living_enemies().size() == 3, "II-02 keeps the chapter II encounter")
	await _check_arena_routes(sampling, Vector2(0.0, 4.0), [Vector2.LEFT, Vector2.RIGHT], 10.0,
		"II-02 lateral routes")
	sampling.queue_free()
	await get_tree().process_frame

	var sampling_revisit := ArenaScene.instantiate()
	get_tree().root.add_child(sampling_revisit)
	sampling_revisit.setup_stage("battle_4", "battle", {"chapter": 2}, {}, true, true)
	_expect(sampling_revisit.get_node_or_null("WakeSamplingPlatform") != null, "chapter II battle 4 reuses II-02")
	sampling_revisit.queue_free()
	await get_tree().process_frame

	var core := ArenaScene.instantiate()
	get_tree().root.add_child(core)
	core.setup_stage("elite_1", "elite", {"chapter": 2}, {}, false, true)
	var core_model := core.get_node_or_null("OscillationCore")
	_expect(core_model != null and core_model.find_child("II03_TwinCoilWindings", true, false) != null,
		"chapter II elite 1 loads II-03 and its twin coils")
	_expect(core.get_living_enemies().size() == 3, "II-03 keeps the chapter II elite encounter")
	core.trigger_gravity_wave()
	_expect(core._gravity_wave_active, "II-03 supports the gravity-wave telegraph")
	await _check_arena_routes(core, Vector2(0.0, -1.6),
		[Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT], 10.0, "II-03 relief corridor and crossings")
	core.queue_free()
	await get_tree().process_frame

	var broadcast := ArenaScene.instantiate()
	get_tree().root.add_child(broadcast)
	broadcast.setup_stage("boss", "boss", {"chapter": 2}, {}, false, true)
	var antenna := broadcast.get_node_or_null("BroadcastAntennaArray")
	_expect(antenna != null and antenna.find_child("II04_MainReflectorBackframe", true, false) != null,
		"chapter II Boss loads II-04 and the main reflector backframe")
	var boss_wave: Array[Node3D] = broadcast.get_living_enemies()
	var boss: Node3D = boss_wave[0] if not boss_wave.is_empty() else null
	_expect(boss_wave.size() == 6 and boss != null and boss.boss_ai != null
		and boss.boss_ai.id == "broadcast_warden", "II-04 keeps the chapter II Boss encounter")
	if boss != null:
		boss.boss_attack_telegraphed.emit("broadcast_fan", Vector3.BACK, 0.62)
	_expect(broadcast.get_active_telegraph_count() == 1, "II-04 displays the Boss fan warning")
	var edge_player: CharacterBody3D = broadcast.get_player()
	_expect(edge_player.position.is_equal_approx(broadcast.SAFE_ZONE_POS), "II-04 keeps the safe spawn")
	broadcast.set_physics_process(false)
	for enemy in boss_wave:
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	edge_player.position = Vector3(-11.8, 0.0, -11.8)
	for route: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		var origin := Vector2(edge_player.position.x, edge_player.position.z)
		var endpoint := Vector2(11.8 * route.x, origin.y) if route.x != 0.0 else Vector2(origin.x, 11.8 * route.y)
		InputRouter.touch_move_vector = route
		for frame in 180:
			if Vector2(edge_player.position.x, edge_player.position.z).distance_to(endpoint) < 0.22:
				break
			await get_tree().physics_frame
		_expect(Vector2(edge_player.position.x, edge_player.position.z).distance_to(endpoint) < 0.22
			and is_zero_approx(edge_player.position.y), "II-04 perimeter stays connected toward %s" % route)
	InputRouter.set_touch_preview(false)
	broadcast.queue_free()
	await get_tree().process_frame

	for location in [["battle_3", "battle"], ["battle_4", "battle"], ["elite_1", "elite"], ["boss", "boss"]]:
		var third_chapter := ArenaScene.instantiate()
		get_tree().root.add_child(third_chapter)
		third_chapter.setup_stage(location[0], location[1], {"chapter": 3}, {}, true, true)
		_expect(third_chapter.get_node_or_null("RelayMaintenanceHall") == null
			and third_chapter.get_node_or_null("WakeSamplingPlatform") == null
			and third_chapter.get_node_or_null("OscillationCore") == null
			and third_chapter.get_node_or_null("BroadcastAntennaArray") == null,
			"chapter III %s does not use chapter II arenas" % location[0])
		third_chapter.queue_free()
		await get_tree().process_frame


func _test_v2_third_chapter_arenas() -> void:
	var rail := ArenaScene.instantiate()
	get_tree().root.add_child(rail)
	rail.setup_stage("battle_1", "battle", {"chapter": 3}, {}, false, true)
	var model := rail.get_node_or_null("DarkDomainSeveredRail")
	_expect(model != null and model.find_child("III01_TruncatedDoubleRail", true, false) != null,
		"chapter III battle 1 loads III-01 and the broken double rail")
	_expect(rail.get_living_enemies().size() == 3, "III-01 keeps the chapter III encounter")
	var runner: CharacterBody3D = rail.get_player()
	_expect(runner.position.is_equal_approx(rail.SAFE_ZONE_POS), "III-01 keeps the safe spawn")
	rail.set_physics_process(false)
	for enemy in rail.get_living_enemies():
		enemy.queue_free()
	await get_tree().process_frame
	InputRouter.set_touch_preview(true)
	await _walk_waypoints(runner, [Vector2(-7.28, 4.98), Vector2(-9.04, -2.6), Vector2(-7.7, -10.82)],
		"III-01 west bypass")
	runner.position = rail.SAFE_ZONE_POS
	await _walk_waypoints(runner, [Vector2(4.62, 5.70), Vector2(7.46, 0.35), Vector2(6.11, -4.21), Vector2(8.42, -10.1)],
		"III-01 east bypass")
	InputRouter.set_touch_preview(false)
	rail.queue_free()
	await get_tree().process_frame

	var rail_revisit := ArenaScene.instantiate()
	get_tree().root.add_child(rail_revisit)
	rail_revisit.setup_stage("battle_3", "battle", {"chapter": 3}, {}, true, true)
	_expect(rail_revisit.get_node_or_null("DarkDomainSeveredRail") != null, "chapter III battle 3 reuses III-01")
	rail_revisit.queue_free()
	await get_tree().process_frame

	var stack := ArenaScene.instantiate()
	get_tree().root.add_child(stack)
	stack.setup_stage("battle_2", "battle", {"chapter": 3}, {}, false, true)
	var stack_model := stack.get_node_or_null("CleanupBeaconStack")
	_expect(stack_model != null and stack_model.find_child("III02_LowGeometricBeacons", true, false) != null,
		"chapter III battle 2 loads III-02 and the beacon banks")
	_expect(stack.get_living_enemies().size() == 3, "III-02 keeps the chapter III encounter")
	await _check_arena_routes(stack, Vector2(0, 0),
		[Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT], 10.5, "III-02 main lane and ceramic pads")
	stack.queue_free()
	await get_tree().process_frame

	var stack_revisit := ArenaScene.instantiate()
	get_tree().root.add_child(stack_revisit)
	stack_revisit.setup_stage("battle_4", "battle", {"chapter": 3}, {}, true, true)
	_expect(stack_revisit.get_node_or_null("CleanupBeaconStack") != null, "chapter III battle 4 reuses III-02")
	stack_revisit.queue_free()
	await get_tree().process_frame

	var gallery_map := {"chapter": 3, "affixes": ["dark_domain"]}
	var gallery := ArenaScene.instantiate()
	get_tree().root.add_child(gallery)
	gallery.setup_stage("elite_1", "elite", gallery_map, {}, false, true)
	var gallery_model := gallery.get_node_or_null("DeadlineObservationGallery")
	_expect(gallery_model != null and gallery_model.find_child("III03_ElongatedLoadBearingRibs", true, false) != null,
		"chapter III elite 1 loads III-03 and the observation ribs")
	var first_wave: Array[Node3D] = gallery.get_living_enemies()
	_expect(first_wave.size() == 3 and first_wave[0].archetype == "warden", "III-03 first elite keeps its original wave")
	_expect(gallery._dark_domains.size() == 1 and gallery._dark_domains[0].position.x < 0.0,
		"III-03 first elite uses the west hazard position")
	gallery.set_physics_process(false)
	for enemy in first_wave:
		enemy.queue_free()
	await get_tree().process_frame
	var observer: CharacterBody3D = gallery.get_player()
	_expect(observer.position.is_equal_approx(gallery.SAFE_ZONE_POS), "III-03 keeps the safe spawn")
	InputRouter.set_touch_preview(true)
	for side in [-1, 1]:
		observer.position = gallery.SAFE_ZONE_POS
		await _walk_waypoints(observer, [Vector2(side * 8.67, 6.16), Vector2(side * 9.25, -0.06),
			Vector2(side * 8.66, -5.96), Vector2(side * 6.75, -10.69)], "III-03 waist route %s" % side)
	InputRouter.set_touch_preview(false)
	gallery.queue_free()
	await get_tree().process_frame

	var east_gallery := ArenaScene.instantiate()
	get_tree().root.add_child(east_gallery)
	east_gallery.setup_stage("elite_2", "elite", gallery_map, {}, false, true)
	_expect(east_gallery.get_node_or_null("DeadlineObservationGallery") != null, "chapter III elite 2 reuses III-03")
	var east_wave: Array[Node3D] = east_gallery.get_living_enemies()
	_expect(east_wave.size() == 3 and east_wave[0].archetype == "artillery", "III-03 second elite keeps its own wave")
	_expect(east_gallery._dark_domains.size() == 1 and east_gallery._dark_domains[0].position.x > 0.0,
		"III-03 second elite uses the east hazard position")
	east_gallery.queue_free()
	await get_tree().process_frame

	var singularity := ArenaScene.instantiate()
	get_tree().root.add_child(singularity)
	singularity.setup_stage("boss", "boss", {"chapter": 3}, {}, false, true)
	var folded := singularity.get_node_or_null("DimensionalSingularityPlatform")
	_expect(folded != null and folded.find_child("III04_FoldedLoadBearingPlates", true, false) != null,
		"chapter III Boss loads III-04 and the folded load plates")
	var last_wave: Array[Node3D] = singularity.get_living_enemies()
	var final_boss: Node3D = last_wave[0] if not last_wave.is_empty() else null
	_expect(last_wave.size() == 7 and final_boss != null and final_boss.boss_ai != null
		and final_boss.boss_ai.id == "deadline_sentinel", "III-04 keeps the final Boss with reinforcements")
	if final_boss != null:
		final_boss.boss_attack_telegraphed.emit("fracture_sweep", Vector3.BACK, 0.70)
		_expect(singularity.get_active_telegraph_count() == 1, "III-04 shows the fracture sweep")
		final_boss.boss_attack_telegraphed.emit("collapse_radial", Vector3.BACK, 0.55)
		_expect(singularity.get_active_telegraph_count() == 1, "III-04 replaces the sweep with the collapse ring")
		final_boss.boss_attack_fired.emit()
		_expect(singularity.get_active_telegraph_count() == 0, "III-04 clears the fired warning")
	singularity.set_physics_process(false)
	for enemy in last_wave:
		enemy.queue_free()
	await get_tree().process_frame
	var evacuee: CharacterBody3D = singularity.get_player()
	_expect(evacuee.position.is_equal_approx(singularity.SAFE_ZONE_POS), "III-04 keeps the safe spawn")
	InputRouter.set_touch_preview(true)
	for side in [-1, 1]:
		await _walk_waypoints(evacuee, [Vector2(side * 2.22, 8.43), Vector2(side * 6.39, 10.05),
			Vector2(side * 11.23, 5.94), Vector2(side * 11.38, -5.61),
			Vector2(side * 6.13, -10.14), Vector2(side * 2.19, -10.94), Vector2(0.0, -11.19)],
			"III-04 retreat route %s" % side)
		if side == -1:
			await _walk_waypoints(evacuee, [Vector2(0.0, 0.0), Vector2(0.0, 8.0)],
				"III-04 connects both retreat routes through the continuous center")
	InputRouter.set_touch_preview(false)
	singularity.queue_free()
	await get_tree().process_frame


func _walk_waypoints(player: CharacterBody3D, waypoints: Array[Vector2], route: String) -> void:
	for destination in waypoints:
		var start := Vector2(player.position.x, player.position.z)
		InputRouter.touch_move_vector = (destination - start).normalized()
		for frame in 180:
			if Vector2(player.position.x, player.position.z).distance_to(destination) < 0.21:
				break
			await get_tree().physics_frame
		_expect(Vector2(player.position.x, player.position.z).distance_to(destination) < 0.21
			and is_zero_approx(player.position.y), "%s reaches %s" % [route, destination])
	InputRouter.touch_move_vector = Vector2.ZERO


func _test_main_and_run_flow() -> void:
	var main := MainScene.instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	_expect(main.menus.visible, "prep screen visible on empty run")
	_expect(GameManager.begin_run(20261205, 2, "pulse_assault") == OK, "begin gold run with pulse_assault")
	main._refresh_from_state()
	_expect(main.menus.visible, "star map visible after begin_run")
	_expect(GameManager.accept_quest("curvature_engineer") == OK, "accept npc quest")
	_expect(GameManager.unfinished_quests().size() == 1, "unfinished_quests detects open quest")
	main.queue_free()
	await get_tree().process_frame


func _test_player_dash_and_cancel() -> void:
	var run: Dictionary = GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	arena.setup_stage("battle_1", "battle", map, mods, true, true)
	await get_tree().physics_frame

	var p: CharacterBody3D = arena.get_player()
	var start_pos := p.global_position
	InputRouter.set_touch_preview(true)
	InputRouter.touch_move_vector = Vector2(1.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_expect(p.global_position.x > start_pos.x, "player moves right via InputRouter")

	p.weapon.post_fire_recovery = 0.25
	InputRouter.press_touch_action(&"dash")
	await get_tree().physics_frame
	_expect(p.is_invulnerable(), "dash grants 0.22s i-frames")
	_expect(p.weapon.post_fire_recovery == 0.0, "dash cancels post-fire recovery")
	_expect(not p.take_damage(25.0, false), "i-frames block damage")

	InputRouter.set_touch_preview(false)
	arena.queue_free()
	await get_tree().process_frame


func _test_dual_weapons() -> void:
	var run: Dictionary = GameManager.get_run_state()
	run["selected_cards"] = ["pulse_chain", "gravity_echo", "shield_on_kill"]
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)

	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	arena.setup_stage("battle_1", "battle", map, mods, true, true)
	await get_tree().physics_frame

	var e1: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 4.0), 100, [])
	e1.move_speed = 0.0
	var e2: Node3D = arena.spawn_enemy("rusher", Vector3(2.2, 0.0, 4.0), 100, [])
	e2.move_speed = 0.0
	var e2_hp_before: float = float(e2.get("hp"))
	var p: CharacterBody3D = arena.get_player()
	p.set_physics_process(false)
	p.global_position = Vector3(0.0, 0.0, 8.0)
	p.weapon.crit_chance = 0.0
	p.weapon.try_fire(Vector3.FORWARD)
	for _i in 18:
		await get_tree().physics_frame
	_expect(is_equal_approx(e2.hp, e2_hp_before), "noncritical pulse does not chain")
	p.weapon.crit_chance = 1.0
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 18:
		await get_tree().physics_frame
	_expect(not is_instance_valid(e1) or float(e1.get("hp")) < float(e1.get("max_hp")), "pulse_assault damages primary enemy")
	_expect(not is_instance_valid(e2) or float(e2.get("hp")) < e2_hp_before, "pulse_chain arcs to nearby enemy")

	# Surviving pulse targets must not intercept the next, independent test.
	for prior in [e1, e2]:
		if is_instance_valid(prior):
			prior.queue_free()
	await get_tree().process_frame
	run["weapon_id"] = "gravity_collapse"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	var e_center: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 4.5), 100, [])
	e_center.move_speed = 0.0
	var mob: Node3D = arena.spawn_enemy("rusher", Vector3(2.4, 0.0, 4.5), 100, [])
	mob.move_speed = 0.0
	var boss: Node3D = arena.spawn_enemy("boss", Vector3(-2.4, 0.0, 4.5), 100, [])
	boss.move_speed = 0.0
	var boss_hp_before: float = float(boss.get("hp"))
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	# Sample attraction before the detonation pushes surviving enemies away.
	for _i in 36:
		await get_tree().physics_frame
	var mob_dist_after := Vector2(mob.global_position.x - 0.0, mob.global_position.z - 4.5).length() if is_instance_valid(mob) else 0.0
	var boss_dist_after := Vector2(boss.global_position.x - 0.0, boss.global_position.z - 4.5).length() if is_instance_valid(boss) else 0.0
	_expect(not is_instance_valid(mob) or mob_dist_after < 2.4, "singularity pulls and detonates normal enemy")
	_expect(not is_instance_valid(mob) or mob_dist_after < boss_dist_after, "boss resists singularity pull more than mob")
	for _i in 104:
		await get_tree().physics_frame
	_expect(not is_instance_valid(mob) or mob.hp < mob.max_hp, "singularity damages the V3 target")
	_expect(float(boss.get("hp")) < boss_hp_before, "singularity + echo damages Boss")

	arena.queue_free()
	await get_tree().process_frame


func _test_hazards_and_safe_zone() -> void:
	var run: Dictionary = GameManager.get_run_state()
	run["selected_cards"] = ["shield_on_kill"]
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	arena.setup_stage("battle_2", "battle", map, mods, true, true)
	await get_tree().physics_frame

	var p: CharacterBody3D = arena.get_player()
	p.set_physics_process(false)
	p.shield = 10.0
	var flare_pos := Vector3(-6.0, 0.0, -4.0)
	var flare: Node3D = arena.spawn_solar_flare(flare_pos, 4.2)
	var safe_dist := Vector2(flare.global_position.x - arena.SAFE_ZONE_POS.x, flare.global_position.z - arena.SAFE_ZONE_POS.z).length()
	_expect(safe_dist >= arena.SAFE_ZONE_RADIUS + 4.2, "solar flare never overlaps safe zone")

	var mob: Node3D = arena.spawn_enemy("rusher", flare.global_position, 100, [])
	mob.move_speed = 0.0
	_expect(is_equal_approx(mob.hp, 300.0), "V3 rusher baseline before hazard damage")
	mob.hp = 95.0 # Wounded fixture at the exact lethal flare boundary.
	for _i in 75:
		await get_tree().physics_frame
	_expect(is_instance_valid(mob), "solar flare does not deal damage before 1.5s telegraph")
	for _i in 25:
		await get_tree().physics_frame
	_expect(not is_instance_valid(mob), "solar flare erupts after 1.5s and kills mob")
	_expect(p.shield > 10.0, "hazard kill triggers shield_on_kill")

	var domain: Node3D = arena.spawn_dark_domain(Vector3(6.0, 0.0, -4.0), 4.6)
	_expect(absf(arena.get_enemy_speed_multiplier_at(domain.global_position, false) - 0.20) < 0.01, "dark domain slows mobs by 80%")
	_expect(absf(arena.get_enemy_speed_multiplier_at(domain.global_position, true) - 0.60) < 0.01, "boss resists dark domain to 40% slow")

	arena.trigger_gravity_wave()
	_expect(arena.is_aligned_with_gravity_wave(Vector3(0.0, 0.0, 4.0), Vector3(0.0, 0.0, 1.0)), "gravity wave outward alignment boosts dash")

	arena.queue_free()
	await get_tree().process_frame


func _test_light_puzzle() -> void:
	var run: Dictionary = GameManager.get_run_state()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var puzzle := PuzzleScene.instantiate()
	get_tree().root.add_child(puzzle)
	puzzle.setup_puzzle(mods, true)
	await get_tree().physics_frame

	_expect(puzzle.elapsed == 0.0 and not puzzle.timer_active, "puzzle timer waits until player enters ring")
	var completed_flag := [false]
	puzzle.puzzle_completed.connect(func(): completed_flag[0] = true)

	# Test shooting beacon 0 to lock it
	puzzle.player.global_position = Vector3(-4.0, 0.0, 1.0)
	puzzle.player.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 15:
		await get_tree().physics_frame
	_expect(bool(puzzle.beacons[0]["locked"]), "shooting beacon locks phase")

	puzzle.lock_beacon(1)
	puzzle.lock_beacon(2)
	_expect(completed_flag[0], "locking 3 beacons completes 10s puzzle")

	puzzle.completed = false
	puzzle.reset_puzzle()
	_expect(puzzle.elapsed == 0.0 and not puzzle.timer_active, "reset_puzzle restores 0.0s")

	puzzle.queue_free()
	await get_tree().process_frame


func _test_touch_finger_isolation() -> void:
	var touch := TouchScript.new()
	get_tree().root.add_child(touch)
	var vp := Vector2(1280.0, 720.0)
	InputRouter.set_touch_preview(true)

	# Finger 0: left move stick
	var p0 := InputEventScreenTouch.new()
	p0.index = 0
	p0.pressed = true
	p0.position = Vector2(160.0, 560.0)
	touch.process_touch_event(p0, vp)

	var d0 := InputEventScreenDrag.new()
	d0.index = 0
	d0.position = Vector2(210.0, 560.0)
	touch.process_touch_event(d0, vp)

	# Finger 1: right aim stick
	var p1 := InputEventScreenTouch.new()
	p1.index = 1
	p1.pressed = true
	p1.position = Vector2(920.0, 560.0)
	touch.process_touch_event(p1, vp)

	var d1 := InputEventScreenDrag.new()
	d1.index = 1
	d1.position = Vector2(980.0, 560.0)
	touch.process_touch_event(d1, vp)

	# Finger 2: simultaneous 3rd-finger Dash button
	var p2 := InputEventScreenTouch.new()
	p2.index = 2
	p2.pressed = true
	p2.position = Vector2(1170.0, 490.0)
	touch.process_touch_event(p2, vp)

	_expect(InputRouter.touch_move_vector.x > 0.2, "finger 0 drives move stick")
	_expect(InputRouter.touch_aim_vector.x > 0.2 and InputRouter.touch_shooting, "finger 1 drives aim & shoot")
	_expect(InputRouter.consume_buffered(&"dash"), "finger 2 triggers dash without breaking sticks")
	_expect(touch.move_finger_id == 0 and touch.aim_finger_id == 1, "finger IDs remain isolated")

	InputRouter.reset_touch_inputs()
	_expect(touch.move_finger_id == -1 and touch.aim_finger_id == -1 and not InputRouter.touch_shooting, "focus-out resets all touch fingers")
	InputRouter.set_touch_preview(false)
	touch.queue_free()


func _test_review_regressions() -> void:
	# 1. Prep seed rotation & persistence across weapon switch
	GameManager.finish_run(false)
	var main := MainScene.instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	var seed_a: int = main._prep_seed
	_expect(seed_a != 0 and main.menus._seed_value == seed_a, "prep generates non-zero seed")
	main.menus._selected_weapon = "gravity_collapse"
	main._refresh_from_state()
	_expect(main._prep_seed == seed_a and main.menus._seed_value == seed_a, "weapon switch preserves prep seed")
	main._on_start_run(seed_a, 0, "gravity_collapse")
	_expect(int(GameManager.get_run_state().get("seed", 0)) == seed_a, "run uses prep seed")
	main._on_settle_run(false)
	_expect(main._prep_seed != 0 and main._prep_seed != seed_a, "next prep rotates to a new seed")

	# 2. Final victory settlement .tmp write failure: no recursion, explicit error UI, retry succeeds
	_expect(GameManager.begin_run(77, 0, "pulse_assault") == OK, "start 3-chapter run for settlement test")
	for chapter in range(1, 4):
		var map: Dictionary = GameManager.get_run_state()["maps"].back()
		var nodes: Dictionary = map["nodes"]
		for nid_var in nodes:
			var nid: String = String(nid_var)
			var kind: String = String(nodes[nid]["kind"])
			if (kind == "battle" or kind == "elite") and nid != "boss":
				GameManager.clear_node(nid)
				while not GameManager.get_run_state()["pending_cards"].is_empty():
					var choices: Array = GameManager.get_run_state()["pending_cards"][0]["choices"]
					GameManager.choose_gold_card(String(choices[0]))
		GameManager.clear_node("boss")
		while not GameManager.get_run_state()["pending_cards"].is_empty():
			var choices2: Array = GameManager.get_run_state()["pending_cards"][0]["choices"]
			GameManager.choose_gold_card(String(choices2[0]))
		if chapter < 3:
			GameManager.choose_leap(GameManager.leap_choices()[0])
			GameManager.advance_chapter(0)

	_expect(DirAccess.make_dir_absolute(SaveManager.save_path + ".tmp") == OK, "inject .tmp write blocker")
	main._refresh_from_state()
	_expect(not GameManager.get_run_state().is_empty(), "failed settlement keeps run state intact without recursion")
	_expect(main.menus._title.text.begins_with("存档结算写入失败"), "settlement error UI shown")
	_expect(DirAccess.remove_absolute(SaveManager.save_path + ".tmp") == OK, "clear .tmp write blocker")
	_expect(main._try_settle_run(true) == OK and GameManager.get_run_state().is_empty(), "retry settlement succeeds")
	main.queue_free()
	await get_tree().process_frame

	# 3. Dash buffer near cooldown end (80ms fires, 240ms expires)
	_expect(GameManager.begin_run(88, 0, "pulse_assault") == OK, "start run for dash buffer test")
	var run: Dictionary = GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	arena.setup_stage("battle_1", "battle", map, mods, true, true)
	await get_tree().physics_frame

	var p: CharacterBody3D = arena.get_player()
	InputRouter.press_touch_action(&"dash")
	for _i in 14:
		await get_tree().physics_frame
	_expect(not p.is_dashing and p.dash_charges == 0, "first dash completed and on cooldown")
	p.dash_recharge_timer = p.dash_cooldown - 0.08
	InputRouter.press_touch_action(&"dash")
	for _i in 7:
		await get_tree().physics_frame
	_expect(p.is_dashing, "buffered dash within 80ms fires on recharge")
	for _i in 14:
		await get_tree().physics_frame
	p.dash_recharge_timer = p.dash_cooldown - 0.24
	InputRouter.press_touch_action(&"dash")
	for _i in 18:
		await get_tree().physics_frame
	_expect(p.dash_charges == 1 and not p.is_dashing, "expired dash buffer (>150ms) does not fire")
	arena.queue_free()
	await get_tree().process_frame

	# 4. Desktop preview cross-zone mouse release
	var touch := TouchScript.new()
	get_tree().root.add_child(touch)
	var vp := Vector2(1280.0, 720.0)
	InputRouter.set_touch_preview(true)
	var mb_down := InputEventMouseButton.new()
	mb_down.button_index = MOUSE_BUTTON_LEFT
	mb_down.pressed = true
	mb_down.position = Vector2(920.0, 560.0)
	touch.process_preview_mouse_event(mb_down, vp)
	var mm := InputEventMouseMotion.new()
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	mm.position = Vector2(980.0, 560.0)
	touch.process_preview_mouse_event(mm, vp)
	_expect(touch.aim_finger_id == 99 and InputRouter.touch_shooting, "preview mouse drag starts shooting")
	var mb_up := InputEventMouseButton.new()
	mb_up.button_index = MOUSE_BUTTON_LEFT
	mb_up.pressed = false
	mb_up.position = Vector2(980.0, 40.0)
	touch.process_preview_mouse_event(mb_up, vp)
	_expect(touch.aim_finger_id == -1 and not InputRouter.touch_shooting, "cross-zone mouse release stops shooting")
	InputRouter.set_touch_preview(false)
	touch.queue_free()

	# 5. Sample pickup write failure keeps pickup alive until retry succeeds
	GameManager.finish_run(false)
	_expect(GameManager.begin_run(99, 0, "pulse_assault") == OK, "start run for sample retry test")
	_expect(GameManager.accept_quest("curvature_engineer") == OK, "accept quest for sample retry test")
	var mat_node: String = String(GameManager.get_run_state()["maps"][0]["quests"]["curvature_engineer"]["materials"][0])
	_expect(GameManager.clear_node(mat_node) == OK, "clear material node")
	var m2 := MainScene.instantiate()
	get_tree().root.add_child(m2)
	await get_tree().process_frame
	m2._launch_arena(mat_node, "battle", true)
	await get_tree().physics_frame
	_expect(m2.active_stage._sample_pickup != null, "sample pickup spawned on revisit")
	_expect(DirAccess.make_dir_absolute(SaveManager.save_path + ".tmp") == OK, "inject .tmp blocker for sample")
	m2._on_material_picked("curvature_engineer", mat_node)
	_expect(m2.active_stage._sample_pickup != null, "failed sample commit keeps pickup in scene")
	_expect(DirAccess.remove_absolute(SaveManager.save_path + ".tmp") == OK, "clear .tmp blocker for sample")
	m2._on_material_picked("curvature_engineer", mat_node)
	_expect(m2.active_stage._sample_pickup == null, "successful sample commit frees pickup")
	m2.queue_free()
	await get_tree().process_frame


func _test_step3a_weapons_hazards_and_ui() -> void:
	# 1. Prep screen 4-column weapon grid with all 8 weapons
	GameManager.finish_run(false)
	var main := MainScene.instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	var w_grid: Node = main.menus.find_child("DualWeaponGrid", true, false)
	_expect(w_grid is GridContainer and (w_grid as GridContainer).columns == 4 and w_grid.get_child_count() == 8, "prep screen uses 4-column grid for 8 weapons")
	main.queue_free()
	await get_tree().process_frame

	_expect(GameManager.begin_run(303, 2, "light_sniper") == OK, "begin run for Step 3A weapon tests")
	var run: Dictionary = GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	arena.setup_stage("battle_1", "battle", map, mods, true, true)
	await get_tree().physics_frame
	var p: CharacterBody3D = arena.get_player()
	p.set_physics_process(false)

	# 2. light_sniper (charged_piercing) pierces 3 aligned enemies
	p.global_position = Vector3(0.0, 0.0, 8.0)
	var s1: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 4.5), 100, [])
	var s2: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 2.5), 100, [])
	var s3: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 0.5), 100, [])
	for s_enemy in [s1, s2, s3]:
		s_enemy.move_speed = 0.0
	for _i in 32:
		p.weapon.update_trigger(true, Vector3(0.0, 0.0, -1.0), 1.0 / 60.0)
		await get_tree().physics_frame
	for _i in 15:
		await get_tree().physics_frame
	for target in [s1,s2,s3]:
		_expect(is_instance_valid(target) and target.hp < target.max_hp, "charged_piercing hits each aligned V3 target")
		if is_instance_valid(target):
			target.queue_free()
	await get_tree().process_frame

	# 3. sophon_scatter (scatter) hits and knocks back close enemy
	run["weapon_id"] = "sophon_scatter"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	var sc1: Node3D = arena.spawn_enemy("warden", Vector3(0.0, 0.0, 4.8), 100, [])
	sc1.move_speed = 0.0
	var sc_hp_before: float = float(sc1.get("hp"))
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 15:
		await get_tree().physics_frame
	_expect(not is_instance_valid(sc1) or (float(sc1.get("hp")) < sc_hp_before and sc1.global_position.z < 4.8), "scatter damages and knocks back close enemy")
	if is_instance_valid(sc1):
		sc1.queue_free()
	await get_tree().process_frame

	# 4. curvature_laser (beam) ramps heat and increases tick damage
	run["weapon_id"] = "curvature_laser"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	p.weapon.crit_chance = 0.0
	var bm1: Node3D = arena.spawn_enemy("boss", Vector3(0.0, 0.0, 3.0), 100, [], "shelter_guardian")
	bm1.move_speed = 0.0
	bm1.set_physics_process(false)
	var hp0: float = float(bm1.get("hp"))
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	var cold_dmg: float = hp0 - float(bm1.get("hp"))
	for _i in 85:
		p.weapon.update_trigger(true, Vector3(0.0, 0.0, -1.0), 1.0 / 60.0)
	var hp1: float = float(bm1.get("hp"))
	p.weapon.fire_cooldown = 0.0
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	var hot_dmg: float = hp1 - float(bm1.get("hp"))
	_expect(p.weapon._beam_heat > 0.8, "beam ramps heat")
	_expect(hot_dmg > cold_dmg, "beam increases tick damage (cold=%.2f hot=%.2f)" % [cold_dmg, hot_dmg])
	bm1.queue_free()
	await get_tree().process_frame

	# 5. droplet_resonance (ricochet) bounces across 3 clustered enemies
	run["weapon_id"] = "droplet_resonance"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	var r1: Node3D = arena.spawn_enemy("warden", Vector3(0.0, 0.0, 4.5), 100, [])
	var r2: Node3D = arena.spawn_enemy("warden", Vector3(2.0, 0.0, 4.5), 100, [])
	var r3: Node3D = arena.spawn_enemy("warden", Vector3(3.8, 0.0, 4.5), 100, [])
	for r_enemy in [r1, r2, r3]:
		r_enemy.move_speed = 0.0
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 24:
		await get_tree().physics_frame
	_expect(float(r1.get("hp")) < float(r1.get("max_hp")) and float(r2.get("hp")) < float(r2.get("max_hp")) and float(r3.get("hp")) < float(r3.get("max_hp")), "ricochet bounces across 3 clustered enemies")
	for r_enemy in [r1, r2, r3]:
		if is_instance_valid(r_enemy):
			r_enemy.queue_free()
	await get_tree().process_frame

	# 6. floating_sentry (drone_mark) prioritizes marked enemy
	run["weapon_id"] = "floating_sentry"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	_expect(p.weapon._drones.size() >= 2, "drone_mark spawns orbiting drones")
	var unmarked: Node3D = arena.spawn_enemy("warden", Vector3(-2.0, 0.0, 5.5), 100, [])
	var marked: Node3D = arena.spawn_enemy("warden", Vector3(0.0, 0.0, 4.0), 100, [])
	unmarked.move_speed = 0.0
	marked.move_speed = 0.0
	marked.apply_mark(4.0)
	for _i in 35:
		await get_tree().physics_frame
	_expect(float(marked.get("hp")) < float(marked.get("max_hp")) and is_equal_approx(float(unmarked.get("hp")), float(unmarked.get("max_hp"))), "drones prioritize marked enemy")
	unmarked.queue_free()
	marked.queue_free()
	await get_tree().process_frame

	# 7. dimensional_blockade (shockwave_trap) hits wide enemies and deploys slow trap
	run["weapon_id"] = "dimensional_blockade"
	mods = CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	p.apply_run_modifiers(mods, arena, arena.camera)
	var w1: Node3D = arena.spawn_enemy("warden", Vector3(-1.0, 0.0, 4.5), 100, [])
	var w2: Node3D = arena.spawn_enemy("warden", Vector3(1.0, 0.0, 4.5), 100, [])
	w1.move_speed = 0.0
	w2.move_speed = 0.0
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 45:
		await get_tree().physics_frame
	_expect(float(w1.get("hp")) < float(w1.get("max_hp")) and float(w2.get("hp")) < float(w2.get("max_hp")), "shockwave hits wide enemies")
	_expect(arena.get_enemy_speed_multiplier_at(Vector3(0.0, 0.0, -1.0), false) < 1.0, "shockwave deploys blockade slow trap")
	w1.queue_free()
	w2.queue_free()
	await get_tree().process_frame

	# 8. unstable_orbit hazard respects safe zone & erupts after 1.1s
	var orbit: Node3D = arena.spawn_unstable_orbit(Vector3(0.0, 0.0, 6.0), 3.4)
	var orbit_safe_dist: float = Vector2(orbit.global_position.x - arena.SAFE_ZONE_POS.x, orbit.global_position.z - arena.SAFE_ZONE_POS.z).length()
	var edge_orbit: Node3D = arena.spawn_unstable_orbit(Vector3(0.0, 0.0, 12.0), 3.4)
	var edge_distance := Vector2(edge_orbit.global_position.x - arena.SAFE_ZONE_POS.x, edge_orbit.global_position.z - arena.SAFE_ZONE_POS.z).length()
	_expect(edge_distance >= arena.SAFE_ZONE_RADIUS + 3.4, "arena edge clamp keeps orbit outside the safe zone")
	edge_orbit.queue_free()
	_expect(orbit_safe_dist >= arena.SAFE_ZONE_RADIUS + 3.4, "unstable_orbit never overlaps safe zone")
	var omob: Node3D = arena.spawn_enemy("rusher", orbit.global_position, 100, [])
	omob.move_speed = 0.0
	omob.hp = 78.0 # Wounded fixture at the lethal orbit boundary.
	for _i in 75:
		await get_tree().physics_frame
	_expect(not is_instance_valid(omob), "unstable_orbit erupts after 1.1s and kills mob")

	# 9. Boss ground telegraph + HUD Boss bar + SfxSynth silent count
	var hud_script := preload("res://scripts/ui/hud_overlay.gd")
	var hud: Control = hud_script.new()
	get_tree().root.add_child(hud)
	hud.bind_stage(arena, "测试", "第1章", false)
	var boss: Node3D = arena.spawn_enemy("boss", Vector3(0.0, 0.0, -4.0), 100, ["reinforced"], "broadcast_warden")
	boss.set_physics_process(false)
	boss._tick_boss(1.0, Vector3.BACK)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(arena.get_active_telegraph_count() >= 1, "Boss telegraph creates ground warning")
	_expect(hud._boss_box.visible and hud._boss_label.text.contains("暗森中继官"), "HUD shows Boss health bar and name")
	_expect(arena.sfx != null and arena.sfx.play_count > 0, "SfxSynth records silent play_count in headless mode")
	arena._physics_process(0.8)
	_expect(arena.get_active_telegraph_count() == 1 and arena.get_enemy_projectiles().is_empty(), "warning stays while slowed Boss has not fired")
	boss._tick_boss(1.0, Vector3.BACK)
	_expect(arena.get_active_telegraph_count() == 0 and not arena.get_enemy_projectiles().is_empty(), "Boss firing clears the ground warning")
	hud.queue_free()
	arena.queue_free()
	await get_tree().process_frame


func _test_step3b_glb_pipeline_and_perf_ui() -> void:
	var model_loader := preload("res://scripts/systems/model_loader.gd")
	var expected_glbs: Array[String] = [
		"pioneer_rigged.glb", "arena_deck.glb", "puzzle_deck.glb",
		"enemy_rusher.glb", "enemy_sentinel.glb", "enemy_interceptor.glb",
		"enemy_warden.glb", "enemy_artillery.glb", "enemy_elite.glb",
		"boss_shelter_guardian.glb", "boss_broadcast_warden.glb", "boss_deadline_sentinel.glb",
		"prop_curvature_sample.glb", "prop_phase_beacon.glb",
	]
	for fname in expected_glbs:
		var res_path: String = "res://assets/models/" + fname
		var inst: Node3D = model_loader.instantiate_glb(res_path)
		_expect(inst != null, "instantiate_glb loads " + fname)
		if inst != null:
			inst.free()

	var direct_pioneer: Node3D = model_loader.instantiate_glb_direct("res://assets/models/pioneer_rigged.glb")
	_expect(direct_pioneer != null, "instantiate_glb_direct loads pioneer_rigged.glb without .godot cache")
	if direct_pioneer != null:
		var skel: Node = direct_pioneer.find_child("Skeleton3D", true, false)
		var ap: AnimationPlayer = model_loader.find_animation_player(direct_pioneer)
		_expect(skel is Skeleton3D and (skel as Skeleton3D).get_bone_count() >= 8, "pioneer_rigged.glb has 8+ bones")
		for clip in ["idle", "move", "dash"]:
			_expect(ap != null and model_loader.resolve_anim_name(ap, clip) != &"", "pioneer_rigged.glb has " + clip + " animation")
		direct_pioneer.free()

	GameManager.finish_run(false)
	_expect(GameManager.begin_run(404, 2, "pulse_assault") == OK, "begin run for Step 3B tests")
	var renderer_key := "rendering/renderer/rendering_method"
	var mobile: String = ProjectSettings.get_setting_with_override_and_custom_features(renderer_key, PackedStringArray(["android", "mobile"]))
	var compat: String = ProjectSettings.get_setting_with_override_and_custom_features(renderer_key, PackedStringArray(["android", "mobile", "android_compat"]))
	_expect(mobile == "mobile" and compat == "gl_compatibility", "Android renderer settings select distinct backends")
	var run: Dictionary = GameManager.get_run_state()
	var map: Dictionary = run["maps"].back()
	var mods := CombatDefs.build_combat_modifiers(GameManager.content, run, SaveManager.meta_data)
	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	preload("res://scripts/systems/graphics_settings.gd").low_quality = false
	arena.setup_stage("battle_1", "battle", map, mods, true, false)
	_expect(arena._main_light.shadow_enabled, "high quality starts with directional shadows enabled")
	await get_tree().physics_frame

	var p: CharacterBody3D = arena.get_player()
	InputRouter.press_touch_action(&"dash")
	await get_tree().physics_frame
	_expect(p._anim_player != null and p._current_anim.ends_with("dash"), "dashing switches player animation to dash")

	for bid in ["shelter_guardian", "broadcast_warden", "deadline_sentinel"]:
		var b: Node3D = arena.spawn_enemy("boss", Vector3(0.0, 0.0, -4.0), 100, [], bid)
		_expect(b._visual_root != null, "boss %s loads GLB visual subtree" % bid)
		b.queue_free()
	await get_tree().process_frame

	arena.set_low_quality(true)
	var flare: Node3D = arena.spawn_solar_flare(Vector3(0.0, 0.0, -4.0), 4.0)
	_expect(not arena._main_light.shadow_enabled and flare.visible, "low quality disables shadows while keeping ground hazard warnings visible")
	arena.trigger_gravity_wave()
	var warning := flare.find_children("*", "Label3D", false, false)[0] as Label3D
	var anchor := arena.get_node("SafeAnchorLabel") as Label3D
	var wave_mat: Material = arena._gravity_wave_mesh.material_override
	var dark: Node3D = arena.spawn_dark_domain(Vector3(6.1, 0.0, -3.5))
	var dark_label := dark.find_children("*", "Label3D", false, false)[0] as Label3D
	_expect(warning.render_priority > warning.outline_render_priority
		and warning.outline_render_priority > wave_mat.render_priority,
		"flare text and outline render over the translucent gravity wave in low quality")
	_expect(anchor.render_priority > anchor.outline_render_priority
		and anchor.outline_render_priority > wave_mat.render_priority,
		"safe anchor text and outline render over translucent ground effects in low quality")
	_expect(warning.outline_render_priority > dark_label.render_priority
		and dark_label.render_priority > dark_label.outline_render_priority
		and dark_label.outline_render_priority > wave_mat.render_priority,
		"dark-domain text and outline render over ground effects while the flare countdown stays on top")
	arena.queue_free()
	await get_tree().process_frame


func _test_v2_vfx_system() -> void:
	var gs := preload("res://scripts/systems/graphics_settings.gd")
	var ProjectileScene := preload("res://scenes/weapons/projectile_3d.tscn")
	_expect(VfxManager != null and VfxManager.FLASH_SHADER is Shader and VfxManager.OUTLINE_SHADER is Shader and VfxManager.DISSOLVE_SHADER is Shader,
		"VfxManager preloads all three shared 3D spatial shaders")
	_expect(VfxManager._damage_layer != null and VfxManager._damage_layer.layer < 1,
		"damage number CanvasLayer renders strictly below UIRoot HUD layer")

	var arena := ArenaScene.instantiate()
	get_tree().root.add_child(arena)
	gs.low_quality = false
	arena.setup_stage("boss", "boss", {"chapter": 2, "affixes": ["dark_domain", "gravity_wave"]}, {}, true, false)
	await get_tree().physics_frame

	# 1. Hit-stop token stacking takes minimum scale and revokes independently
	var t_long: int = VfxManager.request_hit_stop(0.20, 0.20)
	var t_short: int = VfxManager.request_hit_stop(0.05, 0.05)
	_expect(t_long > 0 and t_short > 0 and VfxManager.get_active_hit_stop_count() == 2 and is_equal_approx(Engine.time_scale, 0.05),
		"hit-stop token stack selects minimum time_scale")
	await get_tree().create_timer(0.08, true, false, true).timeout
	_expect(VfxManager.get_active_hit_stop_count() == 1 and is_equal_approx(Engine.time_scale, 0.20),
		"shorter hit-stop revokes only itself while longer token remains active")
	VfxManager.clear_all_hit_stops()
	_expect(VfxManager.get_active_hit_stop_count() == 0 and is_equal_approx(Engine.time_scale, 1.0),
		"clear_all_hit_stops restores Engine.time_scale to 1.0")

	# 2. Fixed-tier shake takes same-frame max without stacking
	VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
	VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
	VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
	_expect(VfxManager.get_pending_shake_tier() == VfxManager.ShakeTier.HEAVY,
		"same-frame screen shake keeps maximum tier without stacking")
	await get_tree().process_frame
	_expect(VfxManager.get_last_applied_shake_tier() == VfxManager.ShakeTier.HEAVY,
		"screen shake Tween chain starts with highest requested tier")

	# 3. Unified particle budget (burst + persistent dash/interceptor/dark-domain) & live High->Low rebalance
	var inter: Node3D = arena.spawn_enemy("interceptor", Vector3(-2.0, 0.0, -3.0), 100, [])
	for _i in 6:
		VfxManager.spawn_burst(Vector3.ZERO, VfxManager.COL_CYAN, 150, {"lifetime": 0.4, "cleanup": 0.8})
	_expect(VfxManager.get_active_particle_count() <= 300 and VfxManager.get_active_particle_count() > 120,
		"high quality unified particle pool caps burst + persistent emitters at 300 (actual=%d)" % VfxManager.get_active_particle_count())
	# Switch High -> Low live without clearing stage: must immediately re-budget <= 120
	arena.set_low_quality(true)
	_expect(VfxManager.get_active_particle_count() <= 120,
		"switching High->Low live immediately re-budgets existing particles to <= 120 (actual=%d)" % VfxManager.get_active_particle_count())
	var sec_node: Node3D = VfxManager.spawn_burst(Vector3.ZERO, VfxManager.COL_CYAN, 20, {"secondary": true})
	_expect(sec_node == null, "low quality skips secondary particle bursts")
	for _i in 6:
		VfxManager.spawn_burst(Vector3.ZERO, VfxManager.COL_CYAN, 100, {"lifetime": 0.4, "cleanup": 0.8})
	_expect(VfxManager.get_active_particle_count() <= 120,
		"low quality unified particle pool stays <= 120 under burst pressure (actual=%d)" % VfxManager.get_active_particle_count())
	inter.queue_free()
	await get_tree().process_frame

	# 4. Enemy readability: contact shadow, selective outline, low-quality warning retention
	var rusher: Node3D = arena.spawn_enemy("rusher", Vector3(-4.0, 0.0, -3.0), 100, [])
	var elite: Node3D = arena.spawn_enemy("elite", Vector3(0.0, 0.0, -4.0), 100, ["reinforced"])
	var boss: Node3D = arena.spawn_enemy("boss", Vector3(4.0, 0.0, -5.0), 100, ["overcharged"], "shelter_guardian")
	_expect(rusher._contact_shadow != null and rusher._contact_shadow.visible and elite._contact_shadow.visible and boss._contact_shadow.visible,
		"contact shadows remain visible in low quality for all enemy archetypes")
	_expect(not rusher.is_outline_active() and elite.is_outline_active() and boss.is_outline_active(),
		"outline glow stays on only for elite and Boss by default, off for normal mob")
	rusher.apply_mark(3.0)
	_expect(rusher.is_outline_active(), "marking a normal enemy turns on its cyan outline glow")

	# 5. Boss phase_changed fires when damaged alive, but NOT on a one-shot lethal blow
	var boss_phases: Array[int] = []
	boss.boss_phase_changed.connect(func(p_num: int): boss_phases.append(p_num))
	boss.take_damage(boss.max_hp * 0.60 / boss._damage_taken)
	_expect(boss_phases == [1], "Boss phase transition emits boss_phase_changed signal")
	var lethal_boss: Node3D = arena.spawn_enemy("boss", Vector3(6.0, 0.0, -6.0), 100, [], "shelter_guardian")
	var lethal_phases: Array[int] = []
	lethal_boss.boss_phase_changed.connect(func(p_num: int): lethal_phases.append(p_num))
	lethal_boss.take_damage(99999.0)
	_expect(lethal_phases.is_empty() and lethal_boss.is_dead,
		"one-shot lethal hit on phase-0 Boss does not trigger boss_phase_changed")
	await get_tree().process_frame

	# 6. Boss telegraph sync with AI under Dark Domain slow, Overcharged cadence, and hit-flash preservation
	var p: CharacterBody3D = arena.get_player()
	p.set_physics_process(false)
	p.global_position = Vector3(0.0, 0.0, 7.0)
	var dark: Node3D = arena._dark_domains[0]
	var slow_boss: Node3D = arena.spawn_enemy("boss", dark.global_position, 100, [], "shelter_guardian")
	slow_boss.set_physics_process(false)
	slow_boss.move_speed = 0.0
	slow_boss.boss_ai._time_left = 0.01
	slow_boss._physics_process(0.02)
	arena._update_boss_telegraphs()
	var t_state: Dictionary = arena.get_boss_telegraph_state(slow_boss)
	_expect(slow_boss.boss_ai.is_winding_up() and not t_state.is_empty() and not bool(t_state.get("flashing", true)),
		"Boss enters synchronized telegraph inside dark domain")
	# Hit Boss mid-telegraph and verify flash restores red telegraph baseline instead of zeroing to 0.0
	slow_boss.take_damage(10.0)
	await get_tree().create_timer(0.14, true, false, true).timeout
	var b_meshes: Array[MeshInstance3D] = VfxManager._collect_unit_meshes(slow_boss._visual_target())
	var restored_amt: float = float(b_meshes[0].get_instance_shader_parameter(&"flash_amount")) if not b_meshes.is_empty() else 0.0
	_expect(restored_amt >= 0.55 and is_equal_approx(float(slow_boss._visual_target().get_meta(&"_vfx_base_flash_amount", 0.0)), 0.60),
		"hitting telegraphing Boss preserves 0.60 red charge tint after hit-flash ends (actual=%.2f)" % restored_amt)
	# Advance 0.55s real time inside Dark Domain (slow=0.60 -> only 0.33s AI progress, must NOT have fired yet)
	for _i in 33:
		slow_boss._physics_process(1.0 / 60.0)
		arena._update_boss_telegraphs()
	t_state = arena.get_boss_telegraph_state(slow_boss)
	_expect(slow_boss.boss_ai.is_winding_up() and float(t_state.get("progress", 1.0)) < 0.85 and not bool(t_state.get("flashing", true)),
		"Dark-Domain Boss telegraph stays synced to slowed AI progress at 0.55s (prog=%.2f)" % float(t_state.get("progress", -1.0)))
	var saw_final_flash := false
	for _i in 40:
		slow_boss._physics_process(1.0 / 60.0)
		arena._update_boss_telegraphs()
		if slow_boss.boss_ai.is_winding_up() and bool(arena.get_boss_telegraph_state(slow_boss).get("flashing", false)):
			saw_final_flash = true
		if not slow_boss.boss_ai.is_winding_up():
			break
	_expect(saw_final_flash and not slow_boss.boss_ai.is_winding_up() and arena.get_boss_telegraph_state(slow_boss).is_empty(),
		"Dark-Domain Boss telegraph flashes in final 0.15s and clears exactly when AI fires")
	slow_boss.queue_free()

	var fast_boss: Node3D = arena.spawn_enemy("boss", Vector3(6.0, 0.0, 2.0), 100, ["overcharged"], "shelter_guardian")
	fast_boss.set_physics_process(false)
	fast_boss.move_speed = 0.0
	fast_boss.boss_ai._time_left = 0.01
	fast_boss._physics_process(0.02)
	var fast_elapsed := 0.0
	for _i in 40:
		fast_boss._physics_process(1.0 / 60.0)
		arena._update_boss_telegraphs()
		fast_elapsed += 1.0 / 60.0
		if not fast_boss.boss_ai.is_winding_up():
			break
	_expect(not fast_boss.boss_ai.is_winding_up() and fast_elapsed < 0.52 and arena.get_boss_telegraph_state(fast_boss).is_empty(),
		"Overcharged Boss fires faster than base 0.55s and clears telegraph synchronously (elapsed=%.2fs)" % fast_elapsed)
	fast_boss.queue_free()
	await get_tree().process_frame

	# 7. Melee Option A: forward arc, dodge-behind, out-of-range, interrupt, and 0.65s continuous rhythm
	var melee: Node3D = arena.spawn_enemy("rusher", Vector3(0.0, 0.0, 0.0), 100, [])
	melee.set_physics_process(false)
	melee.move_speed = 0.0
	p.restore_full()
	p.invuln_timer = 0.0
	p.post_hit_iframes = 0.0
	p.global_position = Vector3(0.0, 0.0, 1.0)
	melee._physics_process(0.02)
	_expect(melee.is_winding_up() and melee.get_node_or_null("MeleeTelegraph") != null and is_equal_approx(p.shield, p.max_shield),
		"rusher starts melee windup telegraph without instant frame-0 hit")
	melee.interrupt_cast(0.8)
	_expect(not melee.is_winding_up() and melee._melee_visual == null and melee._contact_timer >= 0.8,
		"interrupt_cast cancels melee windup and clears red arc telegraph")
	# Dodge behind during windup -> 0 damage despite staying within distance
	melee._contact_timer = 0.0
	melee._physics_process(0.02)
	p.global_position = Vector3(0.0, 0.0, -1.0)
	for _i in 22:
		melee._physics_process(1.0 / 60.0)
		if not melee.is_winding_up():
			break
	_expect(is_equal_approx(p.shield, p.max_shield) and is_equal_approx(p.hp, p.max_hp),
		"dodging behind melee forward arc avoids damage at matching radius")
	# Leave range during windup -> 0 damage
	melee._contact_timer = 0.0
	p.global_position = Vector3(0.0, 0.0, 1.0)
	melee._physics_process(0.02)
	p.global_position = Vector3(0.0, 0.0, 3.0)
	for _i in 22:
		melee._physics_process(1.0 / 60.0)
		if not melee.is_winding_up():
			break
	_expect(is_equal_approx(p.shield, p.max_shield), "leaving melee reach during windup avoids damage")
	# Continuous 2 hits preserve 0.65s total cadence (0.35s cooldown + 0.30s windup)
	melee._contact_timer = 0.0
	p.global_position = Vector3(0.0, 0.0, 1.0)
	melee._physics_process(0.02)
	for _i in 22:
		melee._physics_process(1.0 / 60.0)
		if not melee.is_winding_up():
			break
	var shield_after_hit1: float = p.shield
	_expect(shield_after_hit1 < p.max_shield and is_equal_approx(melee._contact_timer, 0.35),
		"melee hit 1 lands inside forward arc and sets 0.35s post-swing cooldown (0.65s cycle)")
	p.post_hit_iframes = 0.0
	var between_hits := 0.0
	var started_second := false
	for _i in 50:
		melee._physics_process(1.0 / 60.0)
		between_hits += 1.0 / 60.0
		if melee.is_winding_up():
			started_second = true
		elif started_second:
			break
	_expect(p.shield < shield_after_hit1 and absf(between_hits - 0.65) <= 0.06,
		"continuous melee 2nd hit preserves original ~0.65s rhythm (actual=%.2fs)" % between_hits)
	melee.queue_free()

	# 8. Ranged enemy first-shot (1.20s) + subsequent cycle (2.30s) & interrupt_cast
	var warden: Node3D = arena.spawn_enemy("warden", Vector3(0.0, 0.0, 2.0), 100, [])
	warden.set_physics_process(false)
	warden.move_speed = 0.0
	_expect(is_equal_approx(warden._shoot_timer, 0.70),
		"warden deducts 0.50s windup from initial 1.20s timer so first shot stays at 1.20s")
	warden._shoot_timer = 0.01
	p.global_position = Vector3(0.0, 0.0, 7.0)
	var before_orbs: int = arena.get_enemy_projectiles().size()
	warden._physics_process(0.02)
	_expect(warden.is_winding_up() and warden.get_node_or_null("AttackTelegraph") != null and arena.get_enemy_projectiles().size() == before_orbs,
		"warden enters visible firing windup in low quality before emitting orbs")
	warden.interrupt_cast(0.8)
	_expect(not warden.is_winding_up() and warden._windup_visual == null and warden._shoot_timer >= 0.8,
		"interrupt_cast cancels enemy windup and clears telegraph")
	warden._shoot_timer = 0.01
	warden._physics_process(0.02)
	for _i in 34:
		warden._physics_process(1.0 / 60.0)
		if not warden.is_winding_up():
			break
	_expect(not warden.is_winding_up() and arena.get_enemy_projectiles().size() == before_orbs + 3 and is_equal_approx(warden._shoot_timer, 1.80),
		"warden fires 3 orbs after 0.50s windup and preserves 2.30s total cycle")

	# 9. Droplet ricochet visual stays on projectile (no Vector3.ZERO teleport), laser non-damage frame clamps length, reload ring expansion
	var drop_a: Node3D = arena.spawn_enemy("rusher", Vector3(5.0, 0.0, 0.0), 100, [])
	var drop_b: Node3D = arena.spawn_enemy("rusher", Vector3(5.0, 0.0, -3.0), 100, [])
	drop_a.set_physics_process(false)
	drop_b.set_physics_process(false)
	var drop_proj := ProjectileScene.instantiate()
	arena.add_child(drop_proj)
	drop_proj.global_position = Vector3(4.3, 0.65, 0.0)
	drop_proj.setup({"mode": "ricochet", "direction": Vector3.RIGHT, "damage": 5.0, "bounce_count": 2, "bounce_radius": 6.0, "arena": arena})
	drop_proj._physics_process(0.05)
	_expect(drop_proj._visual_mesh != null and drop_proj._visual_mesh.global_position.distance_to(drop_proj.global_position) < 0.05,
		"droplet ricochet keeps projectile mesh at bounced position instead of world origin")
	drop_proj.queue_free()
	drop_a.queue_free()
	drop_b.queue_free()

	var beam_target: Node3D = arena.spawn_enemy("warden", Vector3(0.0, 0.0, -5.0), 100, [])
	beam_target.set_physics_process(false)
	p.global_position = Vector3(0.0, 0.0, 0.0)
	p.weapon.configure({"weapon_id": "curvature_laser", "weapon_def": GameManager.content.weapons[3], "weapon_effects": {"magazine_bonus": 4}}, arena)
	_expect(p.weapon.reload_ring_segments == 3, "magazine_bonus adds an extra segment to reload progress ring")
	p.weapon.fire_cooldown = 0.50
	p.weapon.update_trigger(true, Vector3.FORWARD, 0.016)
	_expect(p.weapon._beam_mesh != null and p.weapon._beam_mesh.visible and p.weapon._beam_mesh.scale.z < 6.0,
		"laser beam clamps to enemy distance even on non-damage frames (len=%.2f)" % (p.weapon._beam_mesh.scale.z if p.weapon._beam_mesh != null else -1.0))
	# Forced consecutive laser crits must add at most ONE hit-stop token within the 100ms throttle window
	beam_target.max_hp = 5000.0
	beam_target.hp = 5000.0
	p.weapon.crit_chance = 1.0
	VfxManager.clear_all_hit_stops()
	VfxManager._throttle_last_ms.clear()
	p.weapon._fire_beam_tick(Vector3.FORWARD, 5.0)
	p.weapon._fire_beam_tick(Vector3.FORWARD, 5.0)
	_expect(VfxManager.get_active_hit_stop_count() == 1,
		"consecutive laser crits within 100ms add exactly 1 hit-stop token (actual=%d)" % VfxManager.get_active_hit_stop_count())
	VfxManager.clear_all_hit_stops()
	p.weapon.stop_firing()
	beam_target.queue_free()

	# 10. Environment hazards color updates & low quality warning retention
	var orbit: Node3D = arena.spawn_unstable_orbit(Vector3(-4.5, 0.0, -4.5), 3.4)
	var orbit_ring := orbit.get_node_or_null("OuterRing") as MeshInstance3D
	var orbit_mat := orbit_ring.material_override as StandardMaterial3D if orbit_ring != null else null
	_expect(orbit_mat != null and orbit_mat.albedo_color.is_equal_approx(Color(VfxManager.COL_DANGER.r, VfxManager.COL_DANGER.g, VfxManager.COL_DANGER.b, 0.95))
		and orbit.get_node_or_null("Crosshair") != null and orbit.get_node_or_null("Crosshair").visible,
		"unstable orbit uses danger red ring with visible crosshair in low quality")
	var dark_ring := dark.get_node_or_null("BoundaryRing") as MeshInstance3D
	var dark_mat := dark_ring.material_override as StandardMaterial3D if dark_ring != null else null
	_expect(dark_mat != null and dark_mat.albedo_color.is_equal_approx(Color(VfxManager.COL_DARK_DOMAIN_RING.r, VfxManager.COL_DARK_DOMAIN_RING.g, VfxManager.COL_DARK_DOMAIN_RING.b, 0.90))
		and dark_ring.visible and not dark._motes.emitting,
		"dark domain uses magenta ring, keeps boundary visible, and disables secondary motes in low quality")

	# 11. Stage generation isolation: old stage cleanup timer (after real 0.50s expiry) & old stage _exit_tree cannot corrupt new stage
	gs.low_quality = false
	arena.set_low_quality(false)
	arena.set_physics_process(false)
	for leftover in arena.get_living_enemies():
		leftover.queue_free()
	orbit.queue_free()
	await get_tree().process_frame
	VfxManager.clear_all_hit_stops()
	VfxManager.spawn_burst(Vector3.ZERO, VfxManager.COL_CYAN, 40, {"lifetime": 0.12, "cleanup": 0.50})
	var stage_b := ArenaScene.instantiate()
	get_tree().root.add_child(stage_b)
	stage_b.setup_stage("battle_1", "battle", {"chapter": 1}, {}, true, false)
	var b_token: int = VfxManager.request_hit_stop(0.35, 0.25)
	arena.queue_free()
	await get_tree().create_timer(0.10, true, false, true).timeout
	_expect(b_token > 0 and VfxManager.get_active_hit_stop_count() == 1 and is_equal_approx(Engine.time_scale, 0.25),
		"old stage _exit_tree does not clear new stage hit-stop tokens (count=%d scale=%.2f)" % [VfxManager.get_active_hit_stop_count(), Engine.time_scale])
	# Restore normal time_scale and wait past the clamped 0.50s old burst callback so it genuinely fires while new burst (1.4s) stays alive
	VfxManager.clear_all_hit_stops()
	var b_burst_node: Node3D = VfxManager.spawn_burst(Vector3.ZERO, VfxManager.COL_CYAN, 30, {"lifetime": 0.8, "cleanup": 1.4})
	var raw_burst_before: int = VfxManager._burst_particles
	await get_tree().create_timer(0.58, true, false, true).timeout
	_expect(is_instance_valid(b_burst_node) and VfxManager._burst_particles == raw_burst_before and raw_burst_before == 30,
		"expired old-stage burst callback does not decrement new-stage raw _burst_particles (raw=%d expected=%d valid=%s)" % [VfxManager._burst_particles, raw_burst_before, str(is_instance_valid(b_burst_node))])
	stage_b.queue_free()
	await get_tree().process_frame

	# 12. Real Main end-state flow keeps stage/VfxRoot alive for Boss dissolve and player death shake
	GameManager.finish_run(false)
	_expect(GameManager.begin_run(808, 1, "pulse_assault") == OK, "begin run for real Main end-sequence tests")
	# Unlock Boss node through legitimate prerequisite clears so GameManager.clear_node("boss") succeeds
	var end_map: Dictionary = GameManager.get_run_state()["maps"].back()
	for nid_var in end_map["nodes"]:
		var nid: String = String(nid_var)
		var kind: String = String(end_map["nodes"][nid]["kind"])
		if (kind == "battle" or kind == "elite") and nid != "boss":
			GameManager.clear_node(nid)
			while not GameManager.get_run_state()["pending_cards"].is_empty():
				var choices: Array = GameManager.get_run_state()["pending_cards"][0]["choices"]
				GameManager.choose_gold_card(String(choices[0]))
	var end_main := MainScene.instantiate()
	get_tree().root.add_child(end_main)
	end_main.end_vfx_delay_enabled = true
	await get_tree().process_frame
	end_main._launch_arena("boss", "boss", false)
	await get_tree().physics_frame
	var boss_stage: Node = end_main.active_stage
	# Clear all enemies across waves to trigger Boss room victory
	for _wave_guard in 6:
		var alive: Array = boss_stage.get_living_enemies()
		if alive.is_empty():
			break
		for enemy in alive:
			enemy.take_damage(99999.0)
		await get_tree().process_frame
	_expect(end_main.is_end_transition_pending() and is_instance_valid(end_main.active_stage) and boss_stage.is_combat_locked() and not end_main.menus.visible,
		"real Main keeps Boss arena and VfxRoot alive while locking combat for dissolve/heavy shake")
	_expect(not boss_stage.get_player().take_damage(50.0, false),
		"locked player cannot take damage during end-of-combat VFX window")
	await get_tree().create_timer(1.45, true, false, true).timeout
	_expect(not end_main.is_end_transition_pending() and end_main.menus.visible and "boss" in GameManager.get_run_state().get("cleared_nodes", []),
		"real Main finishes Boss end transition cleanly after dissolve window")

	# Player death in real Main: back button hidden & intercepted so death settlement cannot be bypassed; drones & locked enemies blocked
	GameManager.finish_run(false)
	_expect(GameManager.begin_run(809, 1, "floating_sentry") == OK, "begin run for real Main player-death & drone-lock test")
	end_main._launch_arena("battle_1", "battle", false)
	await get_tree().physics_frame
	var death_stage: Node = end_main.active_stage
	end_main.hud.set_back_button_visible(true)
	var dp: Node3D = death_stage.get_player()
	var locked_target: Node3D = death_stage.spawn_enemy("warden", dp.global_position + Vector3(0.0, 0.0, -3.0), 100, [])
	locked_target.set_physics_process(false)
	var locked_hp_before: float = locked_target.hp
	dp.take_damage(9999.0, false)
	_expect(end_main.is_end_transition_pending() and is_instance_valid(end_main.active_stage) and not end_main.menus.visible and not end_main.hud._back_btn.visible,
		"real Main hides HUD back button and preserves stage during player death heavy shake window")
	# Attempting to click back-to-map during pending death transition must be ignored
	end_main.hud.back_to_map_requested.emit()
	_expect(end_main.is_end_transition_pending() and is_instance_valid(end_main.active_stage),
		"HUD back_to_map_requested cannot cancel pending player death settlement")
	# Drones reaching 0 cooldown and stray damage must not hit enemies once stage is combat-locked
	for d in dp.weapon._drones:
		d["cooldown"] = 0.0
	dp.weapon._physics_process(0.1)
	locked_target.take_damage(50.0, Vector3.ZERO, false)
	_expect(is_equal_approx(locked_target.hp, locked_hp_before),
		"drones and stray hits deal zero damage to enemies while stage is combat-locked")
	await get_tree().create_timer(0.65, true, false, true).timeout
	_expect(not end_main.is_end_transition_pending() and end_main.menus.visible and GameManager.get_run_state().is_empty(),
		"real Main settles defeat cleanly once after player death VFX window")
	end_main.queue_free()
	await get_tree().process_frame


func _test_field_guide_ui() -> void:
	# First-run ConfirmDeparture -> GuideBack -> ConfirmDeparture -> GuideContinue -> Star Map OpenFieldGuide -> 2nd run direct start
	var prefs := preload("res://scripts/systems/player_preferences.gd")
	var prev_seen: bool = prefs.field_guide_seen
	GameManager.finish_run(false)
	prefs.field_guide_seen = false
	var guide_main := MainScene.instantiate()
	get_tree().root.add_child(guide_main)
	guide_main.menus.allow_headless_first_run_guide = true
	await get_tree().process_frame
	var prep_guide_btn: Node = guide_main.menus.find_child("OpenFieldGuide", true, false)
	var launch_btn := guide_main.menus.find_child("ConfirmDeparture", true, false) as Button
	_expect(prep_guide_btn is Button and launch_btn != null, "prep screen exposes OpenFieldGuide and ConfirmDeparture buttons")

	# 1st click opens first-run battlefield guide instead of starting run immediately
	launch_btn.pressed.emit()
	await get_tree().process_frame
	var cards_row: Node = guide_main.menus.find_child("GuideCards", true, false)
	var back_btn := guide_main.menus.find_child("GuideBack", true, false) as Button
	var go_btn := guide_main.menus.find_child("GuideContinue", true, false) as Button
	_expect(cards_row != null and cards_row.get_child_count() == 3 and back_btn != null and go_btn != null and GameManager.get_run_state().is_empty(),
		"first ConfirmDeparture opens 3-card battlefield guide before starting run")

	# Clicking GuideBack returns to prep screen without setting field_guide_seen
	back_btn.pressed.emit()
	await get_tree().process_frame
	launch_btn = guide_main.menus.find_child("ConfirmDeparture", true, false) as Button
	_expect(not prefs.field_guide_seen and launch_btn != null and GameManager.get_run_state().is_empty(),
		"GuideBack returns to prep screen with field_guide_seen still false")

	# Confirming guide marks field_guide_seen, persists to isolated temp prefs file, starts run, and lands on Star Map with OpenFieldGuide
	launch_btn.pressed.emit()
	await get_tree().process_frame
	go_btn = guide_main.menus.find_child("GuideContinue", true, false) as Button
	go_btn.pressed.emit()
	await get_tree().process_frame
	var map_guide_btn := guide_main.menus.find_child("OpenFieldGuide", true, false) as Button
	_expect(prefs.config_path != prefs.PATH and FileAccess.file_exists(prefs.config_path),
		"whitebox field guide test writes only to isolated temp preferences path")
	prefs.field_guide_seen = false
	prefs.restore()
	_expect(prefs.field_guide_seen and not GameManager.get_run_state().is_empty() and map_guide_btn != null,
		"GuideContinue persists field_guide_seen across restore(), starts run, and Star Map exposes OpenFieldGuide")

	# Re-opening guide from Star Map and closing returns to Star Map
	map_guide_btn.pressed.emit()
	await get_tree().process_frame
	var reopen_cards: Node = guide_main.menus.find_child("GuideCards", true, false)
	var close_btn := guide_main.menus.find_child("GuideContinue", true, false) as Button
	_expect(reopen_cards != null and reopen_cards.get_child_count() == 3 and close_btn != null and guide_main.menus.find_child("GuideBack", true, false) == null,
		"Star Map OpenFieldGuide opens reference guide cleanly")
	close_btn.pressed.emit()
	await get_tree().process_frame
	_expect(guide_main.menus.find_child("ConfirmNavigation", true, false) != null,
		"closing reference guide returns to Star Map")

	# Subsequent run with field_guide_seen == true skips auto-popup and starts directly
	GameManager.finish_run(false)
	guide_main._refresh_from_state()
	await get_tree().process_frame
	var second_launch := guide_main.menus.find_child("ConfirmDeparture", true, false) as Button
	second_launch.pressed.emit()
	await get_tree().process_frame
	_expect(not GameManager.get_run_state().is_empty() and guide_main.menus.find_child("GuideCards", true, false) == null,
		"subsequent ConfirmDeparture skips first-run guide once field_guide_seen is true")

	GameManager.finish_run(false)
	prefs.field_guide_seen = prev_seen
	prefs.save()
	guide_main.queue_free()
	await get_tree().process_frame


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: " + msg)
