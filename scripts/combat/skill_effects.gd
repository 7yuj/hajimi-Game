extends "res://scripts/combat/skill_state.gd"
## Timed and spatial effects share the physics clock. No wall-clock or UI timers.
var objects: Array[Dictionary] = []
var zones: Array[Dictionary] = []
var marks := {}
var enhanced := 0
var enhanced_until := 0.0
var primary
var last_transfer := 0.0
var consumed := 0
var tracks: Array = []
var trails := {}
var network_rounds := 0
var network_next := 0.0
var zone_tick := 0.0
var defense := 0
var last_child := 0.0
var next_prism := 0.0
var shield_tick := 0.0


func cast_active() -> bool:
	if not running or not is_held() or charges <= 0 or player.is_dead or arena.is_combat_locked():
		return false
	charges -= 1
	if cooldown <= 0:
		cooldown = row.active.cooldown
	var start: Vector3 = player.global_position
	var dir: Vector3 = player.aim_direction.normalized()
	var pos := aim(start, dir)
	var payload := {"origin": start, "target": pos, "direction": dir}
	payload.merge(a)
	match id:
		"pulse_assault":
			if active:
				if al.refill:
					gun.is_reloading = false
					gun.current_ammo = gun.max_ammo
					gun.ammo_changed.emit(gun.current_ammo, gun.max_ammo, false, 0.0)
					refunds = 0
				enhanced = int(al.shots)
				enhanced_until = clock + al.duration
			for e in around(start, a.range):
				if inside_fan(e.global_position, start, dir, a.angle):
					marks[e.get_instance_id()] = {"end": clock+a.shock_seconds, "left": int(a.hit_cap), "next": clock}
					push(e, e.global_position-start, a.push)
					hit(e, a.damage)
		"light_sniper", "curvature_laser", "droplet_resonance":
			if id == "light_sniper":
				pos = start
				payload.target = start
				player.global_position = ground(start - dir * a.slide)
			payload.placed = true
			var count := int(a.count) if id == "droplet_resonance" else 1
			for i in count:
				objects.append({"pos": pos, "end": clock+a.duration, "uses": 0})
			var limit := count
			if active:
				match id:
					"light_sniper": limit = int(al.anchor_cap)
					"curvature_laser": limit = int(al.prism_cap)
					"droplet_resonance": limit = int(al.beacon_cap)
			while objects.size() > limit:
				objects.pop_front()
		"sophon_scatter":
			if active:
				var move := InputRouter.get_move_vector()
				if Vector3(move.x, 0, move.y).dot(dir) > 0:
					player.global_position = ground(start + dir * al.dash)
					player.invuln_timer = maxf(player.invuln_timer, al.evade_seconds)
			enhanced = 1
			enhanced_until = clock + a.window
			var erased := erase_orbs(start, a.range, a.erase_cap, dir, a.angle)
			for e in around(start, a.range):
				if inside_fan(e.global_position, start, dir, a.angle):
					push(e, e.global_position - start, a.push)
					hit(e, a.damage)
			if active:
				distribute(around(start, geo.active_counter_range), erased, al.counter_damage, al.hit_cap)
		"gravity_collapse":
			var points := swallow(false)
			if points.is_empty():
				zones.append({"pos":pos, "end":clock+a.duration, "kind":"well", "radius":a.radius})
				schedule(a.duration, collapse.bind([pos]))
			else:
				payload.target = points[0]
				payload.targets = points
				collapse(points)
		"floating_sentry":
			payload.merge({"range":geo.active_range, "angle":geo.active_angle_deg, "defense_radius":geo.active_defense_radius, "duration":a.defense_seconds})
			for e in around(start, geo.active_range):
				if inside_fan(e.global_position, start, dir, geo.active_angle_deg):
					hit(e, a.damage)
			defense = int(a.intercept_cap)
			schedule(a.interval, intercept, int(a.defense_seconds/a.interval), a.interval)
			if active:
				schedule(1.0, holograms, int(al.duration), 1.0)
		"dimensional_blockade":
			payload.merge({"width":geo.active_wave_width, "range":geo.active_wave_range})
			var points := []
			for trap in arena._blockade_traps:
				points.append({"pos":trap.pos, "radius":trap.radius})
				trap.timer = 0.0
			var delayed := points.is_empty()
			if delayed:
				points.append({"pos":pos, "radius":geo.active_zone_radius})
				arena.spawn_blockade_trap(pos, geo.active_zone_radius, a.duration, gun.trap_slow_ratio)
			var totals := {}
			for e in line(start, start + dir * geo.active_wave_range, geo.active_wave_width):
				var near: Vector3 = points[0].pos
				for spot in points:
					if e.global_position.distance_to(spot.pos) < e.global_position.distance_to(near):
						near = spot.pos
				push(e, near-e.global_position, minf(a.push, near.distance_to(e.global_position)))
				active_hit(e, a.damage, totals, al.damage_cap)
			if delayed:
				schedule(a.duration, fold.bind(points, false, totals))
			else:
				fold(points, false, totals)
	emit_fx("active_cast", "active", payload)
	if running and (awakened or loadout != null):
		save_checkpoint()
	if running:
		update_ui()
	return true


# Caps apply to base points per cast, before growth and awakening.
func active_hit(e, amount: float, totals: Dictionary, cap: float) -> void:
	if not active:
		hit(e, amount)
		return
	var used := float(totals.get(e, 0))
	var allowed := minf(amount, cap - used)
	if allowed > 0:
		totals[e] = used + allowed
		hit(e, allowed)


func distribute(targets: Array, count: int, amount: float, cap := -1) -> void:
	if targets.is_empty():
		return
	for i in (count if cap < 0 else mini(count, targets.size()*cap)):
		hit(targets[i % targets.size()], amount)


func intercept() -> void:
	if defense > 0:
		defense -= erase_orbs(player.global_position, geo.active_defense_radius, 1)


func holograms() -> void:
	var nearby := around(player.global_position, geo.active_mark_radius, true)
	for e in nearby.slice(0, int(al.mark_cap)):
		e.apply_mark(gun.mark_seconds)
	distribute(nearby, al.count, al.dps)


func swallow(waves: bool) -> Array:
	var points := []
	for node in arena.get_children():
		if node.has_method("_detonate_singularity") and node.mode == "singularity" and not node._echo_pending and not node.is_queued_for_deletion():
			points.append(flat(node.global_position))
			node._detonate_singularity(node.damage, true)
			node.queue_free()
			if waves and points.size() <= ul.wave_cap:
				for e in around(node.global_position, geo.ultimate_wave_radius):
					hit(e, ul.wave_damage)
	return points


func collapse(points: Array) -> void:
	var totals := {}
	var damaged := {}
	var linked := {}
	for pos in points:
		for e in around(pos, a.radius):
			if not damaged.has(e):
				active_hit(e, a.damage, totals, al.extra_damage_cap)
				damaged[e] = true
	if active and points.size() == 1:
		var offset: Vector3 = player.aim_direction.cross(Vector3.UP) * geo.active_mirror_offset
		for i in int(al.mirror_points):
			points.append(ground(points[0] + offset.rotated(Vector3.UP, TAU * i / al.mirror_points)))
	var torn := {}
	for i in range(1, points.size()):
		var x: Vector3 = points[i-1]
		var y: Vector3 = points[i]
		if x.distance_to(y) > geo.active_link_max_dist:
			continue
		for e in line(x,y,geo.active_channel_width):
			if not torn.has(e):
				active_hit(e, a.rift_damage, totals, al.extra_damage_cap)
				torn[e] = true
		if active:
			zones.append({"pos":x.lerp(y,0.5), "left":x, "right":y, "kind":"link", "end":clock+al.link_seconds, "touched":linked, "totals":totals})


func fold(points: Array, repeat: bool, totals: Dictionary) -> void:
	var touched := {}
	for spot in points:
		for e in around(spot.pos, spot.radius):
			if touched.has(e):
				continue
			touched[e] = true
			if not repeat and not e.is_boss:
				e.root_left = a.root_seconds * e.knockback_resistance_scale
			active_hit(e, al.damage if repeat else a.collapse_damage, totals, al.damage_cap)
		if repeat:
			arena.spawn_blockade_trap(spot.pos, gun.trap_radius, gun.trap_seconds, gun.trap_slow_ratio)
	if active and not repeat:
		schedule(al.delay, fold.bind(points, true, totals))


func cast_ultimate() -> bool:
	if not running or not is_held() or player.is_dead or arena.is_combat_locked() or energy < rules.ultimate_cost or ult_left > 0:
		return false
	energy = 0
	bonus = 0
	origin = player.global_position
	axis = player.aim_direction.normalized()
	center = aim(origin, axis)
	ult_left = u.get("duration", 0)
	consumed = 0
	tracks.clear()
	trails.clear()
	network_rounds = 0
	network_next = clock
	var interval: float = 1.0 # The sentry array deals damage per second.
	var payload := {"origin":origin, "direction":axis}
	match id:
		"pulse_assault":
			center = origin
			interval = 1.0 / u.arcs_per_second
			payload.radius = geo.ultimate_radius
		"light_sniper":
			ult_left = u.lock_seconds + u.interval * u.ticks
			payload.merge({"length":geo.ultimate_length, "width":geo.ultimate_width})
			schedule(u.lock_seconds, lance)
		"sophon_scatter":
			center = origin
			payload.radius = dome_radius()
		"curvature_laser":
			perfect = false
			gun.is_reloading = false
			gun.current_ammo = gun.max_ammo
			gun.ammo_changed.emit(gun.current_ammo, gun.max_ammo, false, 0.0)
			hot_lock = false
			heat = 1.0
			gun._beam_heat = 1.0
			payload.merge({"length":gun.beam_range, "width":geo.ultimate_width * (1 + u.width_bonus)})
			interval = u.interval
		"gravity_collapse":
			interval = u.interval
			if ultimate:
				swallow(true)
		"dimensional_blockade":
			interval = u.interval
		"droplet_resonance":
			interval = u.duration / u.hits
			payload.radius = geo.ultimate_orbit_radius
		"floating_sentry":
			center = origin
			payload.radius = geo.ultimate_fence_radius
	if id not in ["light_sniper", "sophon_scatter"]:
		var ticks := int(u.ticks) if id == "curvature_laser" else floori(ult_left / interval + 0.000001)
		if ticks > 0:
			schedule(interval, tick_ultimate, ticks, interval)
	if id != "light_sniper":
		schedule(ult_left, finish_ultimate)
	payload.merge({"target":center, "duration":ult_left})
	payload.merge(u)
	emit_fx("ultimate_cast", "ultimate", payload)
	if running and (awakened or loadout != null):
		save_checkpoint()
	if running:
		update_ui()
	return true


func dome_radius() -> float:
	return ul.radius if ultimate else u.radius


func execute(e, fraction: float) -> void:
	if alive(e) and not e.is_boss and e.hp < fraction * e.max_hp:
		e.take_damage(e.hp / maxf(0.001, e._damage_taken) + 1)


func lance() -> void:
	var end: Vector3 = origin + axis * geo.ultimate_length
	var point := ground(end)
	var locked := false
	for e in line(origin,end,geo.ultimate_width):
		if not locked and (e.is_boss or e.archetype == "elite"):
			locked = true
			point = e.global_position
		hit(e, u.damage)
		execute(e, u.execute_elite if e.archetype == "elite" else u.execute_normal)
	if ultimate:
		schedule(ul.delay, nova.bind(point, end))
	schedule(u.interval, tick_ultimate, u.ticks, u.interval)
	schedule(u.interval*u.ticks, finish_ultimate)


func nova(point: Vector3, end: Vector3) -> void:
	for e in around(point, ul.radius):
		hit(e, ul.blast_damage)
	for e in line(origin,end,geo.ultimate_width):
		hit(e, ul.rift_burst)


func tick_ultimate() -> void:
	match id:
		"pulse_assault":
			var targets := around(center, geo.ultimate_radius)
			if targets:
				hit(targets[consumed % targets.size()], u.damage)
				consumed += 1
		"light_sniper":
			for e in line(origin,origin + axis * geo.ultimate_length, geo.ultimate_width):
				hit(e, u.rift_damage)
				execute(e, u.execute_elite if e.archetype == "elite" else u.execute_normal)
		"curvature_laser":
			for e in trail_targets():
				hit(e, u.trail_damage)
		"gravity_collapse", "dimensional_blockade":
			for e in around(center, u.radius):
				hit(e, u.damage)
		"droplet_resonance":
			var targets := around(center, geo.ultimate_orbit_radius, true)
			for i in int(u.count):
				if targets.is_empty():
					break
				var target = targets[i % targets.size()]
				hit(target, u.damage)
				for e in line(center, target.global_position, geo.ultimate_trail_width):
					trails[e] = mini(int(trails.get(e,0))+1, ul.hit_cap)
		"floating_sentry":
			var targets := around(center, geo.ultimate_outer_range, true)
			if alive(primary) and primary in targets:
				targets.erase(primary)
				targets.push_front(primary)
			for i in mini(targets.size(), int(u.extra_targets)+1):
				hit(targets[i], u.group_dps if i == 0 else u.peripheral_dps)
			if ultimate:
				for e in around(center, geo.ultimate_fence_radius):
					if not alive(primary):
						primary = e
					if ul.full_mark:
						e.apply_mark(gun.mark_seconds)
					hit(e, ul.field_dps)


func trail_targets() -> Array:
	var targets := []
	for e in arena.get_living_enemies():
		for track in tracks:
			if segment(e.global_position,track[0],track[1]) <= geo.ultimate_width*(1+u.width_bonus)*0.5+e.hit_radius:
				targets.append(e)
				break
	return targets


func finish_ultimate() -> void:
	ult_left = 0
	match id:
		"pulse_assault":
			if ultimate:
				var targets := around(center, geo.ultimate_radius, true)
				if targets:
					hit(targets[0], ul.final_damage)
		"sophon_scatter":
			if ultimate:
				for e in around(center, dome_radius()):
					hit(e, ul.final_damage)
		"curvature_laser":
			if ultimate:
				for e in trail_targets():
					hit(e, ul.final_damage)
			if ultimate and ul.clear_heat:
				heat = 0
				gun._beam_heat = 0
				hot_lock = false
				gun.current_ammo = gun.max_ammo
			elif is_held():
				gun.current_ammo = 0
				gun.start_reload()
			else:
				heat = 1.0
				gun._beam_heat = 1.0
				hot_lock = true
				gun.current_ammo = 0
		"gravity_collapse":
			for e in around(center, u.radius+consumed*u.radius_per_orb):
				hit(e, u.final_damage + consumed*u.damage_per_orb)
				if ultimate and alive(e):
					e.skill_slow = ul.slow
					e.slow_left = ul.slow_seconds
		"droplet_resonance":
			if ultimate:
				for e in trails:
					if alive(e):
						hit(e, ul.trail_damage*trails[e])
		"floating_sentry":
			if ultimate:
				for e in around(center, geo.ultimate_fence_radius):
					hit(e, ul.final_damage)
		"dimensional_blockade":
			for e in around(center, u.radius):
				var strong: bool = e.is_boss or e.archetype == "elite"
				hit(e, u.final_damage + (ul.elite_boss_bonus if ultimate and strong else 0))
				if not strong:
					execute(e, u.execute_normal)
				elif ultimate and alive(e):
					e.vulnerable = ul.vulnerability
					e.vulnerable_left = ul.duration
	emit_fx("ultimate_end", "ultimate", {"target":center})


func field_scale(pos: Vector3, orb: bool) -> float:
	if ult_left > 0:
		if id == "sophon_scatter" and orb and flat(pos-center).length() <= dome_radius():
			return 1.0-u.orb_slow
		if id == "dimensional_blockade" and flat(pos-center).length() <= u.radius:
			return 1.0-u.slow
	return 1.0


func windup_scale(enemy) -> float:
	if enemy.is_boss or enemy.archetype == "elite":
		return 1
	if id == "dimensional_blockade":
		return 1.0+marks.get(enemy.get_instance_id(),0)*p.delay_bonus
	if id == "sophon_scatter" and ult_left > 0 and flat(enemy.global_position-center).length() <= dome_radius():
		return 1.0+u.windup_bonus
	return 1


func tick_fields(dt: float) -> void:
	for i in range(objects.size()-1,-1,-1):
		if clock >= objects[i].end:
			objects.remove_at(i)
	if id == "gravity_collapse" and ult_left > 0:
		consumed += erase_orbs(center, u.radius+consumed*u.radius_per_orb, int(u.orb_cap)-consumed)
		pull(center, u.radius, dt)
	for i in range(zones.size()-1,-1,-1):
		var z := zones[i]
		match z.kind:
			"link":
				for e in line(z.left, z.right, geo.active_channel_width):
					if not z.touched.has(e):
						z.touched[e] = true
						active_hit(e, al.link_damage, z.totals, al.extra_damage_cap)
					attract(e, z.pos, dt)
			"well":
				pull(z.pos,z.radius,dt)
			"cut":
				for e in around(z.pos, geo.passive_slash_width*0.5):
					if not z.seen.has(e):
						z.seen[e] = true
						cut_hit(z.shot, e, pl.damage)
		if z.end <= clock:
			zones.remove_at(i)
	if id == "dimensional_blockade":
		in_zone = false
		if arena._blockade_traps.is_empty():
			if not is_held():
				marks.clear()
				stacks = 0
			zone_tick = clock + p.interval
			return
		var touched := {}
		for trap in arena._blockade_traps:
			if trap.timer <= 0:
				continue
			if passive and flat(player.global_position-trap.pos).length() <= trap.radius:
				in_zone = true
			if is_held() and zone_tick <= clock:
				for e in around(trap.pos,trap.radius):
					var key: int = e.get_instance_id()
					if not touched.has(key):
						marks[key] = mini(int(marks.get(key,0))+1, p.stack_cap)
						touched[key] = true
		if zone_tick <= clock:
			zone_tick = clock+p.interval
			stacks = 0
			for n in marks.values():
				stacks = maxi(stacks,n)


func standby_effect() -> Dictionary:
	var remaining := ult_left
	for item in objects:
		remaining = maxf(remaining, item.end - clock)
	for item in zones:
		remaining = maxf(remaining, item.end - clock)
	if id == "floating_sentry":
		for job in jobs:
			remaining = maxf(remaining, job.at + (job.count - 1) * job.interval - clock)
	elif id == "dimensional_blockade":
		for trap in arena._blockade_traps:
			remaining = maxf(remaining, trap.timer)
	if remaining <= 0.0:
		return {}
	var labels := {
		"pulse_assault": "电暴留场", "light_sniper": "折射留场", "sophon_scatter": "穹顶留场",
		"curvature_laser": "棱镜留场", "gravity_collapse": "引力留场", "droplet_resonance": "信标留场",
		"floating_sentry": "阵列留场", "dimensional_blockade": "封锁留场",
	}
	return {"remaining": remaining, "label": labels[id]}


func cut_hit(shot: Dictionary, e, value: float) -> void:
	var key: int = e.get_instance_id()
	if shot.cuts.get(key,0) < pl.hit_cap:
		shot.cuts[key] = shot.cuts.get(key,0)+1
		hit(e,value)


func pull(pos: Vector3, radius: float, dt: float) -> void:
	for e in around(pos,radius):
		attract(e,pos,dt)


func attract(e, pos: Vector3, dt: float) -> void:
	if alive(e) and not e.is_boss:
		var diff := flat(pos-e.global_position)
		e.apply_external_pull(diff.limit_length(Balance.weapons.gravity_collapse.mode_parameters.pull_speed * dt * e.pull_resistance_scale))
