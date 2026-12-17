extends Node
## One arena owns this node. Only snapshot() crosses a combat boundary.
const Balance = preload("res://scripts/systems/balance_config.gd")
const Director = preload("res://scripts/vfx/skill_vfx_director.gd")
var bus = preload("res://scripts/systems/skill_presentation_bus.gd").new()
var rules: Dictionary = Balance.skills.rules
var arena
var player
var gun
var loadout
var id: String
var row: Dictionary
var p: Dictionary
var pl: Dictionary
var a: Dictionary
var al: Dictionary
var u: Dictionary
var ul: Dictionary
var geo: Dictionary
var leaps: Array
var passive: bool
var active: bool
var ultimate: bool
var energy := 0.0
var bonus := 0.0
var charges: int
var capacity: int
var cooldown := 0.0
var awakened := false
var burst := 0.0
var boss_ratio := 1.0
var checkpoint: Callable
var next_save := 0.0
var save_error := false
var running := false
var clock := 0.0
var next_ui := 0.0
var last_window := -1
var jobs: Array[Dictionary] = []
var ult_left := 0.0
var center := Vector3.ZERO
var axis := Vector3.FORWARD
var origin := Vector3.ZERO
var stacks := 0
var stack_cap := 0
var buff_until := 0.0
var temp_shield := 0.0
var heat := 0.0
var retained := 0.0
var perfect := false
var speed_up := 0.0
var hot_lock := false
var pending_ult_end := ""
var refunds := 0
var rate := 1.0
var in_zone := false


func setup(stage, saved: Dictionary, writer: Callable = Callable(), loadout_owner = null, weapon_node = null) -> void:
	arena = stage
	player = arena.player
	loadout = loadout_owner
	gun = player.weapon if weapon_node == null else weapon_node
	id = gun.weapon_id
	row = Balance.skills.weapons[id]
	geo = row.geometry
	p = row.passive.base
	pl = row.passive.leap
	a = row.active.base
	al = row.active.leap
	u = row.ultimate.base
	ul = row.ultimate.leap
	leaps = saved.get("leaps", []).duplicate()
	refresh_slots()
	energy = saved.get("energy", rules.initial_energy)
	bonus = saved.get("bonus", 0)
	charges = saved.get("charges", capacity)
	cooldown = saved.get("cooldown", 0)
	awakened = saved.get("awakened", false)
	burst = saved.get("burst", 0)
	boss_ratio = saved.get("boss_ratio", 1)
	checkpoint = writer
	running = true
	gun.skills = self
	if loadout != null:
		bus = loadout.bus
		heat = saved.get("heat", 0.0)
		hot_lock = saved.get("hot_lock", false)
		gun.restore_resources(saved)
		var pending_end: String = str(saved.get("pending_ult_end", ""))
		pending_ult_end = ""
		if id == "curvature_laser" and not pending_end.is_empty():
			# Settle an interrupted beam ultimate once on reload without replaying damage.
			if pending_end == "clear":
				heat = 0.0
				gun._beam_heat = 0.0
				hot_lock = false
				perfect = false
				gun.is_reloading = false
				gun.reload_elapsed = 0.0
				gun.current_ammo = gun.max_ammo
			elif pending_end == "overheat":
				heat = 1.0
				gun._beam_heat = 1.0
				hot_lock = true
				perfect = false
				gun.is_reloading = false
				gun.reload_elapsed = 0.0
				gun.current_ammo = 0
		return
	arena.skills = self
	player.skills = self
	var director := Director.new()
	add_child(director)
	director.bind(bus, arena.sfx)
	InputRouter.clear_buffers()
	# Touch UI already buffers the same action. One buffer per action also covers HUD clicks.
	bus.active_skill_requested.connect(InputRouter.buffer_action.bind(&"skill"))
	bus.ultimate_skill_requested.connect(InputRouter.buffer_action.bind(&"ultimate"))
	bus.heat_vent_requested.connect(InputRouter.buffer_action.bind(&"reload"))
	if awakened:
		restore_boss()
	update_ui()


func restore_boss() -> void:
	for enemy in arena.get_living_enemies():
		if enemy.is_boss and enemy.boss_ai.id == "deadline_sentinel":
			enemy.hp = enemy.max_hp * boss_ratio
			enemy.boss_ai.update_health(boss_ratio)
			enemy._update_boss_resistance()
	announce_phase()


func is_held() -> bool:
	return loadout == null or (is_instance_valid(player) and player.weapon == gun)


func note_damage() -> void:
	if running and loadout != null and is_held():
		loadout.note_hit(self)


func refresh_slots() -> void:
	passive = "passive" in leaps
	active = "active" in leaps
	ultimate = "ultimate" in leaps
	capacity = Balance.skill_capacity(id, active)
	stack_cap = int(p.get("stack_cap", p.get("hits", 0)))


func snapshot() -> Dictionary:
	return {"leaps": leaps.duplicate(), "charges": charges, "cooldown": cooldown,
		"energy": energy, "bonus": bonus, "awakened": awakened, "burst": burst, "boss_ratio": boss_ratio}


func resource_snapshot(for_stage_clear := false) -> Dictionary:
	var values: Dictionary = {"charges": charges, "cooldown": cooldown, "energy": energy, "bonus": bonus}
	if not for_stage_clear:
		values.merge(gun.resource_snapshot())
		values["heat"] = heat
		values["hot_lock"] = hot_lock
		if id == "curvature_laser":
			var pending := pending_ult_end
			if ult_left > 0.0:
				pending = "clear" if (ultimate and ul.clear_heat) else "overheat"
			if not pending.is_empty():
				values["pending_ult_end"] = pending
	return values


func stop() -> void:
	if not running:
		return
	running = false
	if loadout == null:
		if awakened:
			emit_fx("awakening_end", "")
		bus.reset_battle_presentation()
		InputRouter.clear_buffers()
	jobs.clear()
	gun.stop_firing()
	set_physics_process(false)


func multiplier() -> float:
	if not awakened:
		return 1.0
	return rules.burst_multiplier if burst > 0 else rules.sustain_multiplier


func save_checkpoint() -> void:
	if loadout != null:
		save_error = loadout.save_checkpoint() != OK or SaveManager.combat_save_error != OK
	elif checkpoint.is_valid():
		save_error = checkpoint.call(snapshot()) != OK
	var tuning: Dictionary = Balance.skills.dual_weapon
	next_save = clock + (1.0 if save_error else (tuning.burst_checkpoint_seconds if burst > 0 else tuning.sustain_checkpoint_seconds))


func announce_phase() -> void:
	emit_fx("awakening_start" if burst > 0 else "awakening_burst_to_sustain", leaps.back(),
		{"anchor": player, "burst_seconds": rules.burst_seconds, "burst_left": burst, "final_slot": leaps.back()})


func boss_changed(enemy) -> void:
	if not running or enemy.boss_ai.id != "deadline_sentinel" or arena.map_data.chapter != 3:
		return
	boss_ratio = enemy.hp / enemy.max_hp
	if awakened:
		if loadout != null:
			loadout.sync_awakening_from(self)
		return
	if leaps.size() != 2 or boss_ratio > rules.awakening_hp_ratio:
		return
	for slot in ["passive", "active", "ultimate"]:
		if slot not in leaps:
			leaps.append(slot)
			break
	refresh_slots()
	awakened = true
	burst = rules.burst_seconds
	cooldown = 0
	charges = capacity
	energy = rules.energy_cap
	bonus = 0
	if loadout != null:
		loadout.sync_awakening_from(self)
	save_checkpoint()
	announce_phase()
	update_ui()


func gain(amount: float) -> void:
	if not running or not is_held():
		return
	var accepted := minf(amount, minf(rules.extra_energy_cap - bonus, rules.energy_cap - energy))
	energy += accepted
	bonus += accepted


func basic_hit() -> void:
	if not running or not is_held():
		return
	note_damage()
	var window := floori(clock / rules.hit_window_seconds)
	if window != last_window:
		last_window = window
		energy = minf(rules.energy_cap, energy + rules.energy_per_hit_window)


func schedule(delay: float, callback: Callable, count := 1, interval := 0.0) -> void:
	jobs.append({"at": clock + delay, "callable": callback, "count": count, "interval": interval})


func advance(dt: float) -> void:
	clock += dt
	if charges < capacity:
		cooldown -= dt
		while cooldown <= 0.000001 and charges < capacity:
			charges += 1
			cooldown = cooldown + row.active.cooldown if charges < capacity else 0.0
	if awakened and is_held():
		var previous := burst
		burst = maxf(0.0, burst - dt)
		if burst < 0.000001:
			burst = 0.0
		if loadout != null and previous != burst:
			loadout.sync_awakening_from(self)
		if previous > 0 and burst <= 0:
			announce_phase()
			save_checkpoint()
		elif clock >= next_save:
			save_checkpoint()
	elif loadout != null and is_held() and clock >= next_save:
		save_checkpoint()
	ult_left = maxf(0, ult_left - dt)
	# A callback may finish the stage or enqueue a secondary effect.
	var i := 0
	while running and i < jobs.size():
		var job := jobs[i]
		while running and job.count > 0 and job.at <= clock + 0.000001:
			job.count -= 1
			job.at += job.interval
			job.callable.call()
		if not running:
			return
		if job.count == 0:
			jobs.remove_at(i)
		else:
			i += 1


func update_ui() -> void:
	if not is_held():
		return
	next_ui = clock + 0.05
	var beam := id == "curvature_laser"
	bus.push_hud_state({"weapon_id": id, "leaped_slots": leaps, "passive_stacks": stacks,
		"passive_max_stacks": stack_cap, "passive_active": clock < buff_until or in_zone or critical(),
		"passive_ratio": float(stacks) / maxi(1, stack_cap),
		"passive_status": "临时盾 %d" % ceili(temp_shield) if temp_shield > 0 else "",
		"active_charges": charges, "active_max_charges": capacity, "active_cooldown": cooldown,
		"active_ready": charges > 0, "ult_energy": energy, "ult_ready": energy >= rules.ultimate_cost and ult_left <= 0,
		"ult_active": ult_left > 0, "ult_remaining": ult_left, "awakening_multiplier": multiplier(),
		"awakening_stage": ("burst" if burst > 0 else "sustain") if awakened else "none",
		"awakening_burst_left": burst, "heat_visible": beam, "heat_ratio": heat,
		"heat_in_critical": critical(), "heat_in_perfect": beam and not hot_lock and heat >= p.perfect_low and heat <= p.perfect_high,
		"heat_overheated": hot_lock, "status_hint": "觉醒保存失败，重试中" if save_error else ""})


func critical() -> bool:
	return id == "curvature_laser" and (retained > clock or ult_left > 0 or (not hot_lock and heat >= p.min_heat and heat < p.max_heat))


func emit_fx(kind: String, slot: String, extra: Dictionary = {}) -> void:
	if not running and kind != "awakening_end":
		return
	extra.merge({"origin": player.global_position, "direction": player.aim_direction})
	if slot in ["active","ultimate","passive"] and not extra.has("targets"):
		var points: Array[Vector3] = []
		for e in arena.get_living_enemies():
			points.append(e.global_position)
		extra.targets = points
	bus.emit_skill_event(kind, id, slot, slot in leaps, extra)


func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


func alive(e) -> bool:
	return is_instance_valid(e) and not e.is_dead and not e.is_queued_for_deletion()


func hit(e, value: float) -> void:
	if running and value > 0.0 and alive(e):
		note_damage()
		e.take_damage(value * gun.damage_mult * multiplier())


func around(where: Vector3, radius: float, priority := false) -> Array:
	var found := []
	for e in arena.get_living_enemies():
		if flat(e.global_position - where).length() <= radius + e.hit_radius:
			found.append(e)
	found.sort_custom(func(x, y):
		if priority and x.is_boss != y.is_boss:
			return x.is_boss
		if priority and (x.archetype == "elite") != (y.archetype == "elite"):
			return x.archetype == "elite"
		return where.distance_squared_to(x.global_position) < where.distance_squared_to(y.global_position))
	return found


func segment(pos: Vector3, start: Vector3, end: Vector3) -> float:
	return flat(pos).distance_to(Geometry3D.get_closest_point_to_segment(flat(pos), flat(start), flat(end))) if not flat(start).is_equal_approx(flat(end)) else flat(pos - start).length()


func line(start: Vector3, end: Vector3, width: float) -> Array:
	var result := []
	for e in arena.get_living_enemies():
		if segment(e.global_position, start, end) <= width * 0.5 + e.hit_radius:
			result.append(e)
	result.sort_custom(func(x,y): return start.distance_squared_to(x.global_position) < start.distance_squared_to(y.global_position))
	return result


func inside_fan(pos: Vector3, start: Vector3, dir: Vector3, angle: float) -> bool:
	var diff := flat(pos - start)
	return diff.is_zero_approx() or diff.normalized().dot(dir) >= cos(deg_to_rad(angle * 0.5))


func ground(pos: Vector3) -> Vector3:
	var edge: float = player.arena_half
	return Vector3(clampf(pos.x,-edge,edge), 0, clampf(pos.z,-edge,edge))


func aim(start: Vector3, dir: Vector3) -> Vector3:
	var targets := line(start, start + dir * player.arena_half * 2, rules.aim_width)
	return ground(targets[0].global_position if targets else start + dir * rules.default_target_distance)


func push(e, direction: Vector3, amount: float) -> void:
	if alive(e) and not e.is_boss:
		e.global_position = ground(e.global_position + flat(direction).normalized() * amount * e.knockback_resistance_scale)


func erase_orbs(pos: Vector3, radius: float, cap: int, dir := Vector3.ZERO, angle := 360.0) -> int:
	var count := 0
	for orb in arena.get_enemy_projectiles():
		if count >= cap:
			break
		if orb.is_queued_for_deletion() or orb.mode != "enemy_orb":
			continue
		if flat(orb.global_position - pos).length() <= radius and inside_fan(orb.global_position, pos, dir, angle):
			orb.queue_free()
			count += 1
	return count
