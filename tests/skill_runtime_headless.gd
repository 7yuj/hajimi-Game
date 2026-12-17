extends Node

const Arena = preload("res://scenes/levels/arena_3d.tscn")
const Runtime = preload("res://scripts/combat/skill_runtime.gd")
const Balance = preload("res://scripts/systems/balance_config.gd")
const Combat = preload("res://scripts/combat/combat_defs.gd")
const Models = preload("res://scripts/systems/model_loader.gd")
var checks := 0
var fails := 0
var saves: Array = []


func check(ok: bool, tag: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL: ",tag)


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	var bad: Dictionary = Balance.skills.duplicate(true)
	bad.weapons.pulse_assault.active.base.erase("damage")
	bad.weapons.pulse_assault.active.base.damgae = 12
	check(Balance.validate("weapon_skills",bad) != "", "reject misspelled skill parameter")
	check_isolation()
	check(InputMap.has_action("ultimate"), "keyboard ultimate")
	for id in Balance.BRANCHES:
		var path := "res://assets/models/weapons/%s.glb" % id
		check(Models._has_imported_scene(path),id+" imported scene")
		var direct := Models.instantiate_glb_direct(path)
		if FileAccess.file_exists(path):
			check(direct != null,id+" GLB buffer")
		if direct:
			direct.free()
		for slots in [[],["active","passive","ultimate"]]:
			simulate(id,slots)
			await get_tree().process_frame
	for id in Balance.BRANCHES:
		passive_case(id)
		await get_tree().process_frame
	for pair in [["active","passive"],["passive","ultimate"],["active","ultimate"]]:
		test_awake(pair)
		await get_tree().process_frame
	print("SkillRuntime headless: %d checks, %d failures" % [checks,fails])
	get_tree().quit(1 if fails else 0)


func check_isolation() -> void:
	var catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
	var original := Balance.skills
	var tuned: Dictionary = original.duplicate(true)
	var rules: Dictionary = tuned.rules
	rules.energy_cap = 80
	rules.ultimate_cost = 80
	rules.initial_energy = 7
	rules.base_charges = 2
	rules.energy_per_hit_window = 4
	rules.awakening_hp_ratio = 0.52
	rules.burst_seconds = 6
	rules.burst_multiplier = 2.25
	rules.sustain_multiplier = 1.25
	tuned.weapons.pulse_assault.active.cooldown = 4
	tuned.weapons.pulse_assault.active.leap.refill = false
	check(Balance.validate("weapon_skills", tuned) == "", "alternate tuning accepted")
	for key in ["aim_width", "base_charges", "initial_energy"]:
		var missing := tuned.duplicate(true)
		missing.rules.erase(key)
		check(Balance.validate("weapon_skills", missing) != "", "required rule " + key)
	var bad := tuned.duplicate(true)
	bad.weapons.light_sniper.active.leap.anchor_cap = 1.25
	check(Balance.validate("weapon_skills", bad) != "", "fractional anchor limit")
	bad = tuned.duplicate(true)
	bad.weapons.curvature_laser.passive.base.perfect_low = 0.99
	check(Balance.validate("weapon_skills", bad) != "", "reversed heat bounds")
	bad = tuned.duplicate(true)
	bad.weapons.curvature_laser.ultimate.base.piercing = 1
	check(Balance.validate("weapon_skills", bad) != "", "numeric boolean")
	bad = tuned.duplicate(true)
	bad.weapons.sophon_scatter.ultimate.base.orb_slow = 1.2
	check(Balance.validate("weapon_skills", bad) != "", "slow cannot reverse time")
	var w := Balance.weapons.duplicate(true)
	w.light_sniper.mode_parameters.erase("hit_padding")
	check(Balance.validate("weapons", w) != "", "required projectile geometry")

	# Substitute only a private copy for this synchronous case, never write to res:// or user://.
	Balance._freeze(tuned)
	Balance.skills = tuned
	var arena = make_stage("pulse_assault")
	var runtime := Runtime.new()
	arena.add_child(runtime)
	runtime.setup(arena, {"leaps": ["active", "passive"]})
	check(runtime.charges == 2 and runtime.energy == 7, "tuned starting state")
	runtime.basic_hit()
	runtime.gun.current_ammo = 2
	runtime.cast_active()
	var hud: Dictionary = runtime.bus.last_hud_state
	check(runtime.gun.current_ammo == 2 and runtime.cooldown == 4, "refill switch and cooldown")
	check(hud.ult_energy == 11 and hud.ult_cost == 80 and hud.active_max_charges == 2 and hud.active_max_cooldown == 4, "HUD tuning")
	var info: Dictionary = catalog.build_awakening_entry("pulse_assault")
	check("52%" in info.summary and "2.25" in info.summary and "1.25" in info.summary, "awakening text")
	check("装满" not in catalog.describe_skill("pulse_assault", "active", true), "refill text")
	var boss := {"boss_ai":{"id":"deadline_sentinel"}, "hp":53.0, "max_hp":100.0}
	runtime.boss_changed(boss)
	check(not runtime.awakened, "changed threshold waits")
	boss.hp = 52.0
	runtime.boss_changed(boss)
	check(runtime.awakened and runtime.multiplier() == 2.25 and runtime.energy == 80, "threshold inclusive")
	runtime.advance(6)
	check(runtime.multiplier() == 1.25, "changed sustain")
	var run := {"weapon_id":"pulse_assault", "maps":[{"quests":{}},{"quests":{}},{"quests":{}}]}
	var saved := {"leaps":["passive","active","ultimate"], "awakened":true, "energy":100.0, "charges":0,
		"cooldown":9.0, "burst":8.5, "bonus":10.0, "boss_ratio":0.55, "geometry":{}, "rules":{}}
	check(not SaveManager._valid_skills(saved,run), "reject out of bounds on write")
	check(SaveManager._valid_skills(saved,run,true) and saved.cooldown == 4 and saved.burst == 6 and saved.energy == 80, "clamp old tuning on read")
	run.skills = saved
	SaveManager._strip_baselines(run)
	check(not saved.has("geometry") and not saved.has("rules") and saved.size() == 8, "dynamic state only")
	saved.charges = 4
	check(SaveManager._valid_skills(saved,run,true) and saved.charges == 2 and saved.cooldown == 0, "full charges clear timer")
	saved.boss_ratio = 1.1
	check(not SaveManager._valid_skills(saved,run,true), "invalid boss ratio still blocked")
	saved.boss_ratio = 0.3
	saved.energy = NAN
	check(not SaveManager._valid_skills(saved,run,true), "nonfinite values still blocked")
	runtime.stop()
	arena.queue_free()
	Balance.skills = original
	check(Balance.skills.rules.is_read_only() and Balance.skills.rules.initial_energy == 0, "original frozen tuning restored")


func make_stage(id: String) -> Node:
	var arena := Arena.instantiate()
	add_child(arena)
	var mods := Combat.build_combat_modifiers(GameManager.content,{"weapon_id":id},{})
	arena.setup_stage("battle_1","battle",{"chapter":3},mods,true,true)
	arena._combat_finished = false
	arena.player.global_position = Vector3.ZERO
	arena.player.aim_direction = Vector3.FORWARD
	return arena


func simulate(id: String, slots: Array) -> void:
	var arena = make_stage(id)
	var e = arena.spawn_enemy("elite",Vector3(0,0,-3))
	e.hp = 100000
	e.max_hp = e.hp
	var runtime := Runtime.new()
	arena.add_child(runtime)
	runtime.setup(arena,{"leaps":slots})
	var gun = runtime.gun
	gun.crit_chance = 0
	var tag := id + str(slots)
	check(runtime.charges == runtime.capacity and runtime.energy == 0 and not runtime.cast_ultimate(),tag+" fresh")
	runtime.basic_hit()
	runtime.basic_hit()
	check(runtime.energy == 2.5,tag+" single window")
	runtime.gain(20)
	runtime.gain(20)
	check(runtime.energy == 12.5,tag+" extra cap")
	runtime.bus.request_active_skill()
	InputRouter.buffer_action(&"skill")
	runtime._physics_process(0.01)
	check(runtime.charges == runtime.capacity-1 and runtime.cooldown > 0, tag+" one request")
	if runtime.capacity > 1:
		check(runtime.cast_active(),tag+" second charge")
	check(not runtime.cast_active(), tag+" cooldown")
	var copy := runtime.snapshot()
	check(copy.charges == 0 and copy.energy == 12.5,tag+" boundary")
	gun.update_trigger(true,Vector3.FORWARD,1.0)
	if id == "light_sniper":
		check(gun.current_ammo == gun.max_ammo,tag+" hold")
		gun.update_trigger(false,Vector3.FORWARD,0.01)
	check(gun.current_ammo < gun.max_ammo,tag+" fired")
	for tick in 110:
		for obj in arena.get_children():
			if obj.has_method("_apply_hit_damage") and not obj.is_queued_for_deletion():
				obj._physics_process(1.0/60)
		runtime._physics_process(1.0/60)
	for i in 160:
		runtime._physics_process(0.1)
	check(runtime.charges >= 1 and e.hp < e.max_hp,tag+" recovery and damage")
	runtime.energy = 100
	var before: float = e.hp
	check(runtime.cast_ultimate() and not runtime.cast_ultimate(),tag+" ultimate cost")
	check(runtime.energy == 0,tag+" no self energy")
	if id == "sophon_scatter":
		check(is_equal_approx(runtime.field_scale(Vector3.ZERO,true),0.55),tag+" dome slows orbs")
		check(runtime.windup_scale(e) == 1,tag+" elite immune to windup")
		gun.fire_cooldown = 0
		gun.update_trigger(true,Vector3.RIGHT,0.1)
		for tick in 22:
			for obj in arena.get_children():
				if obj.has_method("_apply_hit_damage") and not obj.is_queued_for_deletion():
					obj._physics_process(1.0/60)
	if id == "curvature_laser":
		gun.fire_cooldown = 0
		gun.update_trigger(true,Vector3.FORWARD,0.1)
		check(runtime.heat == 1 and not gun.is_reloading,tag+" heat lock")
	for tick in 480:
		runtime._physics_process(1.0/60)
	var dealt: float = before-e.hp
	check(runtime.ult_left == 0 and dealt > 0, tag+" ultimate "+str(dealt))
	if id == "pulse_assault":
		check(is_equal_approx(dealt,270.0 if slots.is_empty() else 390.0),tag+" arcs "+str(dealt))
	if id == "droplet_resonance":
		check(is_equal_approx(dealt,320.0 if slots.is_empty() else 540.0),tag+" autonomous "+str(dealt))
	if id == "curvature_laser":
		gun.is_reloading = false
		gun.current_ammo = 5
		runtime.heat = 0.85
		gun.start_reload()
		check(is_equal_approx(gun.reload_duration,0.35),tag+" perfect vent")
		gun._physics_process(0.36)
		check(runtime.heat == 0 and runtime.speed_up > runtime.clock,tag+" vent buff")
	runtime.stop()
	check(runtime.jobs.is_empty() and runtime.bus.last_hud_state.is_empty(),tag+" cleanup")
	arena.queue_free()


func passive_case(id: String) -> void:
	var arena = make_stage(id)
	var e = arena.spawn_enemy("elite",Vector3(0,0,-2))
	e.hp = 50000
	e.max_hp = e.hp
	var s := Runtime.new()
	arena.add_child(s)
	s.setup(arena,{"leaps":["passive"]})
	var gun = s.gun
	gun.crit_chance = 0
	var shot := s.start_shot(1.0)
	var proj := {"shot":shot, "direction":Vector3.FORWARD,"global_position":Vector3(0,0,-2),"speed":10,"crit_chance":0}
	match id:
		"pulse_assault":
			for i in 8:
				s.on_hit(proj,e)
			check(s.buff_until == 5,"overload on eighth")
			gun.current_ammo -= 2
			for i in 4:
				s.on_hit(proj,e)
			check(e.hp == e.max_hp-9 and gun.current_ammo == gun.max_ammo-1,"solo arc + refund")
			for i in 40:
				s.basic_hit()
				s.advance(1.0)
			check(s.energy == 100,"40 hit windows")
		"light_sniper":
			check(is_equal_approx(s.before_hit(proj,e,100),120),"full weakpoint")
			s.on_hit(proj,e)
			check(s.instant_until > 0,"instant after elite")
			var free := s.start_shot(1)
			check(free.free and s.instant_until == 0,"instant consumed")
			proj.shot = free
			s.before_hit(proj,e,100)
			s.on_hit(proj,e)
			check(s.instant_until == 0,"free shot cannot repeat")
		"sophon_scatter":
			for i in 4:
				s.on_hit(proj,e)
			check(s.temp_shield == 4,"temporary shield")
			s._physics_process(4.1)
			check(s.temp_shield == 0,"shield expiration")
		"curvature_laser":
			for i in gun.max_ammo:
				gun.fire_cooldown = 0
				gun.update_trigger(true,Vector3.FORWARD,1.0/13.0)
			check(s.heat == 1 and gun.is_reloading and is_equal_approx(gun.reload_duration,1.45),"overheat lock")
			gun._physics_process(1.5)
			check(s.heat == 0 and not gun.is_reloading,"cooled")
		"gravity_collapse":
			for i in 5:
				s.gravity_tick(proj,e)
			check(is_equal_approx(e.vulnerable,0.10) and s.zones.size() == 1,"vulnerability cap and one child")
		"droplet_resonance":
			gun.current_ammo -= 2
			for i in 3:
				s.bounce(proj,e)
			check(s.energy == 1 and s.refunds == 1 and is_equal_approx(proj.crit_chance,0.09),"bounce stacks")
		"floating_sentry":
			s.on_hit(proj,e)
			s._physics_process(1.1)
			check(s.stacks == 1 and e.hp == e.max_hp-5,"formation counts once")
		"dimensional_blockade":
			for i in 2:
				arena.spawn_blockade_trap(Vector3.ZERO,4,3,0.3)
			s._physics_process(0.5)
			check(s.stacks == 1 and s.in_zone,"overlap does not stack faster")
			s.on_hit(proj,e)
			check(e.hp == e.max_hp-23 and arena._blockade_traps[0].timer == 3.5,"consume stamp")
	s.stop()
	arena.queue_free()


func save(data: Dictionary) -> Error:
	saves.append(data)
	return OK


func test_awake(pair: Array) -> void:
	var arena = make_stage("pulse_assault")
	var boss = arena.spawn_enemy("boss",Vector3(0,0,-3),100,[],"deadline_sentinel")
	var runtime := Runtime.new()
	arena.add_child(runtime)
	runtime.setup(arena,{"leaps":pair},save)
	runtime.cast_active()
	boss.take_damage(boss.max_hp*0.34)
	check(not runtime.awakened and runtime.multiplier() == 1,"above threshold")
	boss.take_damage(boss.max_hp*0.02)
	check(runtime.awakened and runtime.leaps.size() == 3 and runtime.energy == 100 and runtime.cooldown == 0,"awake "+str(pair))
	check(runtime.multiplier() == 2.0,"burst")
	runtime.cast_ultimate()
	runtime.advance(3.25)
	boss.take_damage(1)
	check(runtime.energy == 0 and runtime.burst == 6.75,"no repeat")
	var data: Dictionary = saves.back()
	runtime.stop()
	arena.queue_free()
	var resumed = make_stage("pulse_assault")
	var next = resumed.spawn_enemy("boss",Vector3(0,0,-3),100,[],"deadline_sentinel")
	var loaded := Runtime.new()
	resumed.add_child(loaded)
	loaded.setup(resumed,data,save)
	check(is_equal_approx(next.hp/next.max_hp,data.boss_ratio) and data.boss_ratio < 0.65 and loaded.burst == 6.75 and loaded.energy == 0,"resume")
	loaded.advance(6.75)
	check(loaded.multiplier() == 1.5 and loaded.burst == 0,"sustain")
	loaded.stop()
	resumed.queue_free()
