extends Node
## Deterministic Compatibility/VFX pressure pass. Never touches the player save.
const Main := preload("res://scenes/main/main.tscn")
const Balance := preload("res://scripts/systems/balance_config.gd")
const Map := preload("res://scripts/systems/star_map.gd")
const Unlocks := preload("res://scripts/systems/weapon_unlock_progress.gd")
const Tech := preload("res://scripts/systems/tech_tree.gd")

const CASES := [
	["pulse_assault", "floating_sentry", 26],
	["light_sniper", "curvature_laser", 20],
	["sophon_scatter", "dimensional_blockade", 26],
	["gravity_collapse", "droplet_resonance", 23],
]

var temp: DirAccess
var main
var boss: Node3D
var _start_usec := 0
var _last_usec := 0
var _case := -1
var _samples: Array[float] = []
var _burst_samples: Array[float] = []
var _slow_frames: Array[Dictionary] = []
var _stage := "pre"
var _measuring := false
var _max_slow_frames := 0
var _force_report := false
var _only_pair := -1
var _support_start := 0
var _track_active_usec := 0
var _track_ult_usec := 0
var _track_awakening_usec := 0
var _first_ult_time := -1.0
var _second_ult_time := -1.0
var _hp_at_awakening := 0.0
var _invariant_failure := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pair="):
			_only_pair = int(arg.trim_prefix("--pair="))
		elif arg == "--report-only":
			_force_report = true
	_begin.call_deferred()


func _begin() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		printerr("FAIL: run with a real display and --rendering-method gl_compatibility")
		get_tree().quit(1)
		return
	temp = DirAccess.create_temp("hajimi-compat-v3")
	if temp == null:
		get_tree().quit(1)
		return
	if AudioServer.get_bus_index(&"SFX") >= 0:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(&"SFX"), true)
	print("Compat: ", RenderingServer.get_video_adapter_name(), ", ", RenderingServer.get_current_rendering_method(), ", audio=", AudioServer.get_driver_name())
	_case = _only_pair - 1 if _only_pair >= 0 else -1
	await _run_next()


func _run_next() -> void:
	_measuring = false
	InputRouter.reset_touch_inputs()
	if is_instance_valid(main):
		main._clear_stage()
		main.queue_free()
		await get_tree().process_frame
		GameManager.finish_run(false)
	_case += 1
	if _case >= CASES.size() or (_only_pair >= 0 and _case != _only_pair):
		InputRouter.set_touch_preview(false)
		print("Compatibility profile: max >50 ms count per pair=", _max_slow_frames, "; runtime assertions=", not _invariant_failure)
		temp = null
		get_tree().quit(0 if not _invariant_failure and (_force_report or _max_slow_frames == 0) else 1)
		return

	var pair: Array = CASES[_case]
	SaveManager.flush_combat_checkpoints()
	SaveManager.save_path = temp.get_current_dir().path_join("pair-%d.dat" % _case)
	if SaveManager.load_state() != OK:
		_fail("isolated save")
		return
	SaveManager._state.meta.merge(Unlocks.defaults(true), true)
	SaveManager._state.meta.red_map_unlocked = true
	var branches: Dictionary = SaveManager._state.meta.branch_nodes
	var spent := 0
	var limit: int = int(Balance.growth.threat.step) * pair[2]
	for id in Balance.BRANCHES:
		branches[id] = 0
		for cost in Balance.tree.costs:
			if spent >= limit:
				break
			spent += int(cost)
			branches[id] += 1
	SaveManager._state.meta.tech_spent = Tech.legacy_spent(branches)
	GameManager.restore_run()
	if GameManager.begin_run(51027 + _case, Map.Tier.GOLD, pair[0], pair[1]) != OK:
		_fail("start paired run")
		return
	for ch in [1, 2, 3]:
		var map: Dictionary = GameManager.get_run_state().maps.back()
		for id in map.nodes:
			if id == Map.BOSS or not Map.is_effective(map.nodes[id].kind):
				continue
			if GameManager.clear_node(id) != OK:
				_fail("advance normal node")
				return
			_drain_cards()
		if ch < 3:
			if GameManager.clear_node(Map.BOSS) != OK:
				_fail("advance chapter boss")
				return
			_drain_cards()
			if GameManager.choose_leap("passive" if ch == 1 else "active") != OK or GameManager.advance_chapter(Map.Tier.RED) != OK:
				_fail("advance red chapter")
				return

	main = Main.instantiate()
	add_child(main)
	# Time arena preparation separately from live frames; never hide cold combat frames.
	var prep_start := Time.get_ticks_usec()
	main._launch_arena(Map.BOSS, "boss", false)
	var arena: Node = main.active_stage
	while not arena.can_process():
		await get_tree().process_frame
	var scan: Array = arena.get_living_enemies()
	_support_start = scan.size() - 1
	for enemy in scan:
		if enemy.is_boss:
			boss = enemy
	if not is_instance_valid(boss):
		_fail("final boss ready")
		return
	arena.player.invuln_timer = 1000.0
	print("Pair %d: %s / %s, threat=%d, tier=%s, affixes=%s; prepare %.1f ms, supports=%d" % [
		_case, pair[0], pair[1], arena.mods.threat_level, arena.map_data.tier_name, str(arena.map_data.enemy_affixes),
		(Time.get_ticks_usec()-prep_start)/1000.0, _support_start])
	InputRouter.set_touch_preview(true)
	_samples.clear()
	_burst_samples.clear()
	_slow_frames.clear()
	_stage = "pre"
	_track_active_usec = 0
	_track_ult_usec = 0
	_track_awakening_usec = 0
	_first_ult_time = -1.0
	_second_ult_time = -1.0
	_hp_at_awakening = 0
	SaveManager.peak_save_io_usec = 0
	_start_usec = Time.get_ticks_usec()
	_last_usec = _start_usec
	_measuring = true


func _process(_dt: float) -> void:
	if not _measuring:
		return
	var now := Time.get_ticks_usec()
	var delta_ms := (now - _last_usec) / 1000.0
	_last_usec = now
	_samples.append(delta_ms)
	if _stage == "burst":
		_burst_samples.append(delta_ms)
	var dual = main.loadout
	if dual == null or not dual.running or not is_instance_valid(boss) or boss.is_dead:
		_fail("pressure scene ended too early")
		return
	if delta_ms > 50.0 and _slow_frames.size() < 12:
		_slow_frames.append({
			"frame_ms": snappedf(delta_ms, 0.01), "phase": _stage, "at": snappedf(dual.held.clock, 0.01),
			"process_ms": snappedf(1000.0 * Performance.get_monitor(Performance.TIME_PROCESS), 0.01),
			"physics_ms": snappedf(1000.0 * Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS), 0.01),
			"io_last_ms": SaveManager.last_save_io_usec / 1000.0,
			"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		})
	var arena = main.active_stage
	var player = arena.player
	var clock: float = dual.held.clock
	var offset: Vector3 = boss.global_position - player.global_position
	var aim := Vector2(offset.x, offset.z).normalized()
	InputRouter.touch_aim_vector = aim
	InputRouter.touch_move_vector = aim * (0.52 if Vector2(offset.x, offset.z).length() > 6.0 else 0.0)
	InputRouter.touch_shooting = dual.held.id != "light_sniper" or fmod(clock, 1.8) < 1.45
	if not dual.held.awakened and clock >= 3.25:
		var other = dual.secondary if dual.held == dual.primary else dual.primary
		other.energy = 32.0
		other.charges = 0
		other.cooldown = 5.0
		var begin := Time.get_ticks_usec()
		boss.take_damage(maxf(1.0, boss.hp - boss.max_hp * 0.645) / (boss._damage_taken * (1.0 + boss.vulnerable)))
		_track_awakening_usec = Time.get_ticks_usec() - begin
		if not dual.held.awakened or dual.held.energy != 100.0 or other.energy != 32.0 or other.cooldown != 5.0:
			_fail("held-only awakening refresh at max threat")
			return
		_hp_at_awakening = boss.hp
		_stage = "burst"
	elif dual.held.awakened and dual.held.burst <= 0.0:
		_stage = "sustain"

	if clock > 0.6 and dual.held.charges > 0:
		var begin := Time.get_ticks_usec()
		dual.held.cast_active()
		_track_active_usec = maxi(_track_active_usec, Time.get_ticks_usec() - begin)
	if _stage == "pre" and clock > 1.8 and dual.active_slot == "primary":
		dual.switch_to("secondary")
	if _stage == "burst" and _first_ult_time < 0 and clock >= 3.40:
		var begin := Time.get_ticks_usec()
		if dual.held.cast_ultimate():
			_first_ult_time = clock
		_track_ult_usec = maxi(_track_ult_usec, Time.get_ticks_usec() - begin)
	if _first_ult_time > 0 and clock > _first_ult_time + 1.7 and dual.active_slot == "secondary":
		dual.switch_to("primary")
	# This explicitly forces one later double-ultimate stress event, not a recharge-rate claim.
	if _first_ult_time > 0 and _second_ult_time < 0 and clock > _first_ult_time + 3.0 and dual.active_slot == "primary":
		dual.held.energy = 100.0
		var begin := Time.get_ticks_usec()
		if dual.held.cast_ultimate():
			_second_ult_time = clock
		_track_ult_usec = maxi(_track_ult_usec, Time.get_ticks_usec() - begin)
	if _stage == "sustain" and clock >= 16.5:
		_finish_pair()
	elif now - _start_usec > 70000000:
		_fail("real-time pressure window timed out")


func _finish_pair() -> void:
	_measuring = false
	InputRouter.reset_touch_inputs()
	var distribution := _metrics(_samples)
	_max_slow_frames = maxi(_max_slow_frames, distribution.slow)
	var did_see_sustain: bool = main.loadout.held.multiplier() == Balance.skills.rules.sustain_multiplier
	_invariant_failure = _invariant_failure or _first_ult_time < 0 or _second_ult_time < 0 or not did_see_sustain
	print("Pair %d LIVE %s BURST %s, >50 ms %s" % [_case, str(distribution), str(_metrics(_burst_samples)), str(_slow_frames)])
	print("Pair %d phases_us: active=%d, ultimate=%d, awakening=%d, max_worker_IO=%d; post-awaken boss damage=%.1f; case_seconds=%.2f" % [
		_case, _track_active_usec, _track_ult_usec, _track_awakening_usec, SaveManager.peak_save_io_usec,
		_hp_at_awakening - boss.hp, (Time.get_ticks_usec() - _start_usec)/1000000.0])
	_run_next.call_deferred()


func _metrics(values: Array[float]) -> Dictionary:
	if values.is_empty():
		return {"samples":0, "slow":0}
	var sorted := values.duplicate()
	sorted.sort()
	var slow := 0
	for value in sorted:
		slow += int(value > 50.0)
	return {"samples": sorted.size(), "p50_ms": snappedf(sorted[floori((sorted.size()-1)*0.50)], 0.01),
		"p95_ms": snappedf(sorted[floori((sorted.size()-1)*0.95)], 0.01),
		"p99_ms": snappedf(sorted[floori((sorted.size()-1)*0.99)], 0.01),
		"max_ms": snappedf(sorted.back(), 0.01), "slow": slow}


func _drain_cards() -> void:
	while not GameManager.get_run_state().pending_cards.is_empty():
		if GameManager.choose_gold_card(GameManager.get_run_state().pending_cards[0].choices[0]) != OK:
			_fail("choose existing golden card")
			return


func _fail(label: String) -> void:
	_measuring = false
	printerr("FAIL: ", label)
	SaveManager.flush_combat_checkpoints()
	get_tree().quit(1)
