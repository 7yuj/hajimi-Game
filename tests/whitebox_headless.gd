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
	SaveManager.load_state()
	GameManager.restore_run()

	await _test_main_and_run_flow()
	await _test_player_dash_and_cancel()
	await _test_dual_weapons()
	await _test_hazards_and_safe_zone()
	await _test_light_puzzle()
	_test_touch_finger_isolation()
	await _test_review_regressions()

	print("Whitebox headless: %d checks, %d failures" % [_checks, _failures])
	_temp = null
	get_tree().quit(0 if _failures == 0 else 1)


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
	p.global_position = Vector3(0.0, 0.0, 8.0)
	p.weapon.try_fire(Vector3(0.0, 0.0, -1.0))
	for _i in 18:
		await get_tree().physics_frame
	_expect(not is_instance_valid(e1) or float(e1.get("hp")) < 38.0, "pulse_assault damages primary enemy")
	_expect(not is_instance_valid(e2) or float(e2.get("hp")) < e2_hp_before, "pulse_chain arcs to nearby enemy")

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
	for _i in 140:
		await get_tree().physics_frame
	var mob_dist_after := Vector2(mob.global_position.x - 0.0, mob.global_position.z - 4.5).length() if is_instance_valid(mob) else 0.0
	var boss_dist_after := Vector2(boss.global_position.x - 0.0, boss.global_position.z - 4.5).length() if is_instance_valid(boss) else 0.0
	_expect(not is_instance_valid(mob) or mob_dist_after < 2.4, "singularity pulls and detonates normal enemy")
	_expect(not is_instance_valid(mob) or mob_dist_after < boss_dist_after, "boss resists singularity pull more than mob")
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
	p.shield = 10.0
	var flare_pos := Vector3(-6.0, 0.0, -4.0)
	var flare: Node3D = arena.spawn_solar_flare(flare_pos, 4.2)
	var safe_dist := Vector2(flare.global_position.x - arena.SAFE_ZONE_POS.x, flare.global_position.z - arena.SAFE_ZONE_POS.z).length()
	_expect(safe_dist >= arena.SAFE_ZONE_RADIUS + 4.2, "solar flare never overlaps safe zone")

	var mob: Node3D = arena.spawn_enemy("rusher", flare.global_position, 100, [])
	mob.move_speed = 0.0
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


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: " + msg)
