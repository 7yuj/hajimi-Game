extends "res://scripts/combat/skill_effects.gd"
## Primary attacks carry one shared dictionary per trigger, including scatter pellets.
var previous_id := 0
var previous_pos := Vector3.ZERO
var previous_time := -INF
var next_refund := 0.0
var next_bonus := 0.0
var instant_until := 0.0
var instant_left := 0
var charge_stacks := 0
var focus := 0.0
var next_link := 0.0
var current_prism := false


func _physics_process(dt: float) -> void:
	if not running or arena.is_combat_locked() or arena._combat_finished or player.is_dead:
		return
	var in_hand := is_held()
	if in_hand and InputRouter.consume_buffered(&"skill"):
		cast_active()
	if in_hand and InputRouter.consume_buffered(&"ultimate"):
		cast_ultimate()
	if not running:
		return
	advance(dt)
	if not running:
		return
	tick_fields(dt)
	if not running:
		return
	rate = 1
	match id:
		"pulse_assault":
			if clock < buff_until:
				rate += p.rate_bonus
			elif clock-previous_time > p.window:
				stacks = 0
		"sophon_scatter":
			if clock >= buff_until:
				temp_shield = 0
				stacks = 0
		"curvature_laser":
			if not in_hand:
				gun.cool_stowed_beam(dt)
			if in_hand and clock < speed_up:
				rate += p.rate_bonus
			if in_hand and critical() and not gun.is_reloading:
				shield_tick += dt
				if shield_tick >= 1:
					shield_tick -= 1
					player.shield = minf(player.max_shield, player.shield+p.shield_per_second)
					player.health_changed.emit(player.hp,player.max_hp,player.shield,player.max_shield)
			if active and objects.size() == 2 and objects[0].pos.distance_to(objects[1].pos) <= geo.active_link_max_dist and clock >= next_link:
				next_link = clock+1
				arena.spawn_chain_arc(objects[0].pos,objects[1].pos)
				for e in line(objects[0].pos,objects[1].pos,geo.ultimate_width):
					hit(e,al.link_dps)
		"floating_sentry":
			if alive(primary) and primary.is_marked():
				if in_hand:
					focus += dt
					stacks = mini(floori(focus/p.interval), p.stack_cap)
					if ultimate and ult_left > 0 and ul.full_mark:
						stacks = int(p.stack_cap)
			else:
				stacks = 0
				focus = 0
	if in_hand and clock >= next_ui and running:
		update_ui()


func start_shot(scale: float) -> Dictionary:
	var boosted := enhanced > 0 and enhanced_until > clock
	if boosted:
		enhanced -= 1
	var shot := {"boosted": boosted, "full": scale >= 1, "free": instant_until > clock, "hits": {},
		"hits_total": 0, "cuts": {}, "returns": 0, "split": false, "bonus": {}, "collisions": {},
		"reflections": {}, "blasts": {}, "near": 0, "anchors": [], "stacks": 0, "pierces": 0}
	if id == "light_sniper":
		instant_left = instant_left - 1 if shot.free else 0
		if instant_left == 0:
			instant_until = 0
		charge_stacks = 0
		stacks = 0
	if id == "sophon_scatter" and ult_left > 0:
		shot.in_dome = flat(player.global_position-center).length() < dome_radius()
	return shot


func time_to_charge(normal: float) -> float:
	if instant_until > clock:
		return 0.001
	return normal * (1.0 - charge_stacks * p.charge_reduction)


func refund(amount: int, cap: int) -> void:
	var n := mini(cap-refunds, mini(amount, gun.max_ammo-gun.current_ammo))
	if n <= 0:
		return
	gun.current_ammo += n
	refunds += n
	gun.ammo_changed.emit(gun.current_ammo,gun.max_ammo,gun.is_reloading,0.0)


func spark(e) -> void:
	if not alive(e):
		return
	var mark: Dictionary = marks.get(e.get_instance_id(),{})
	if mark.is_empty() or mark.left == 0 or mark.end <= clock or mark.next > clock:
		return
	mark.next = clock+a.interval
	mark.left -= 1
	var others := around(e.global_position,geo.active_shock_radius)
	others.erase(e)
	hit(others[0] if others else e,a.arc_damage)


func pulse(e) -> void:
	var point: Vector3 = e.global_position
	if clock >= buff_until and (clock-previous_time > p.window or (previous_id != e.get_instance_id() and point.distance_to(previous_pos) > p.radius)):
		stacks = 0
	previous_id = e.get_instance_id()
	previous_time = clock
	previous_pos = point
	stacks += 1
	var arc := false
	if buff_until <= clock and stacks >= p.hits:
		buff_until = clock + p.overload_seconds
		stacks = 0
		emit_fx("passive_trigger","passive",{"target":point})
	elif clock < buff_until and stacks >= p.arc_every:
		stacks = 0
		arc = true
		var targets := around(point,geo.passive_arc_radius)
		targets.erase(e)
		if targets.is_empty():
			hit(e,p.solo_damage)
		for target in targets.slice(0,int(p.arc_targets)):
			arena.spawn_chain_arc(point,target.global_position)
			hit(target,p.arc_damage)
			spark(target)
		emit_fx("passive_trigger","passive",{"target":point})
	if passive and clock < buff_until and (e.is_dead or arc) and clock >= next_refund:
		buff_until = clock+pl.refresh_seconds
		next_refund = clock+pl.interval
		refund(pl.refund,pl.refund_cap)
	spark(e)
	if ult_left > 0 and ultimate and clock >= network_next and network_rounds < ul.round_cap:
		network_next = clock+ul.interval
		network_rounds += 1
		for target in around(center,geo.ultimate_radius):
			hit(target,ul.linked_damage)


func pierce_step(proj, old: Vector3) -> void:
	var limit := int(al.anchors_per_shot) if active else 1
	for obj in objects:
		if proj.shot.anchors.size() >= limit:
			return
		if obj in proj.shot.anchors or obj.uses >= a.trigger_cap or segment(obj.pos,old,proj.global_position) > geo.active_anchor_radius:
			continue
		obj.uses += 1
		proj.shot.anchors.append(obj)
		if active:
			proj.shot.pierces = 0
			for e in around(obj.pos,al.push_radius):
				if not e.is_boss and e.archetype != "elite":
					push(e,e.global_position-obj.pos,al.push)
		var targets := around(obj.pos,geo.active_beam_range,true)
		for e in targets.slice(0,int(a.beams)):
			arena.spawn_chain_arc(obj.pos,e.global_position)
		distribute(targets,a.beams,a.damage)


func before_hit(proj, e, value: float) -> float:
	if id == "light_sniper":
		var rel := flat(e.global_position-proj.global_position)
		var width: float = e.hit_radius*geo.weak_radius_ratio*(1.0+pl.width_bonus if passive else 1.0)
		var weak: bool = proj.shot.full and absf(rel.cross(proj.direction).y) <= width
		proj.shot.weak = weak
		value *= pow(geo.pierce_retention,proj.shot.pierces)
		proj.shot.pierces += 1
		if weak:
			value *= 1.0+p.weak_bonus
		if passive:
			value *= ignore_reduction(e,pl.reduction_ignore)
	return value * multiplier()


func ignore_reduction(e, fraction: float) -> float:
	return 1.0 + maxf(0.0,1.0-e._damage_taken)*fraction/maxf(0.001,e._damage_taken)


func on_hit(proj,e) -> void:
	if not running:
		return
	var shot: Dictionary = proj.shot
	if not is_held():
		# A boosted round remains boosted, but stowed shots cannot renew passives.
		if shot.boosted and id == "pulse_assault":
			hit(e, al.bonus_damage)
		elif shot.boosted and id == "sophon_scatter" and not shot.hits.has(e.get_instance_id()):
			shot.hits[e.get_instance_id()] = 1
			hit(e, a.bonus_damage)
		return
	var key: int = e.get_instance_id()
	shot.hits_total += 1
	shot.hits[key] = shot.hits.get(key,0)+1
	match id:
		"pulse_assault":
			pulse(e)
			if shot.boosted:
				hit(e,al.bonus_damage)
		"light_sniper":
			if shot.hits_total > 1 and shot.hits_total <= p.stack_cap+1:
				charge_stacks = mini(p.stack_cap,charge_stacks+1)
				stacks = charge_stacks
				gain(p.energy)
			if passive and not shot.free and (e.is_dead or (shot.weak and (e.is_boss or e.archetype == "elite"))):
				instant_until = clock+pl.instant_window
				instant_left = int(pl.instant_shots)
			if shot.weak:
				emit_fx("passive_trigger","passive",{"target":e.global_position})
		"sophon_scatter":
			var close: bool = flat(player.global_position-e.global_position).length() <= p.range
			if close:
				shot.near += 1
				stacks = mini(p.hits,shot.near)
				if shot.near == p.hits:
					temp_shield = minf(p.shield_cap,temp_shield+p.shield)
					buff_until = clock+p.duration
					emit_fx("passive_trigger","passive",{"target":e.global_position})
				if e.is_dead and passive:
					refund(pl.refund,pl.refund_cap)
			if alive(e) and not e.is_boss and not shot.collisions.has(key):
				shot.collisions[key] = true
				e.collision_window = p.stagger
				e.collision_start = e.global_position
			if passive and temp_shield > 0:
				for target in around(e.global_position,pl.radius):
					var other: int = target.get_instance_id()
					if shot.blasts.get(other,0) < pl.hit_cap:
						shot.blasts[other] = shot.blasts.get(other,0)+1
						hit(target,pl.damage)
			if shot.boosted and shot.hits[key] == 1:
				hit(e,a.bonus_damage)
		"floating_sentry":
			if alive(e):
				if not is_instance_valid(primary) or primary != e:
					focus = 0
				primary = e
				e.apply_mark(gun.mark_seconds)
				if passive and gun._drones.size() >= pl.min_drones and clock >= next_bonus:
					next_bonus = clock+pl.interval
					hit(e,pl.group_damage)
					emit_fx("passive_trigger","passive",{"target":e.global_position})
		"dimensional_blockade":
			var n := int(marks.get(key,0))
			if n:
				marks.erase(key)
				hit(e,p.damage_per_stack*n)
				for trap in arena._blockade_traps:
					if flat(e.global_position-trap.pos).length() <= trap.radius + e.hit_radius:
						var extra := minf(p.extend_seconds,p.extend_cap-trap.get("extra",0))
						trap.timer += extra
						trap.extra = trap.get("extra",0)+extra
				emit_fx("passive_trigger","passive",{"target":e.global_position})


func collision(e) -> void:
	if running and id == "sophon_scatter" and alive(e) and not e.is_boss:
		e.collision_window = 0
		e.stagger_left = p.stagger * e.knockback_resistance_scale
		hit(e,p.collision_damage)


func reflect(proj) -> bool:
	if ult_left <= 0 or proj.reflected or not proj.shot.get("in_dome",false) or flat(proj.global_position-center).length() < dome_radius():
		return false
	proj.reflected = true
	for bounce_index in int(u.bounces):
		var targets := around(center,dome_radius(),ultimate)
		if targets.is_empty():
			break
		var target = targets[bounce_index % targets.size()]
		var key: int = target.get_instance_id()
		if proj.shot.reflections.get(key,0) < u.hit_cap:
			proj.shot.reflections[key] = proj.shot.reflections.get(key,0)+1
			arena.spawn_chain_arc(proj.global_position,target.global_position)
			hit(target,u.damage)
	return true


func on_kill(enemy) -> void:
	if is_held() and id == "floating_sentry" and is_instance_valid(primary) and primary == enemy and clock >= last_transfer:
		var nearby := around(enemy.global_position,p.transfer_radius)
		if nearby:
			primary = nearby.front()
			primary.apply_mark(gun.mark_seconds)
			for drone in gun._drones:
				drone.cooldown = 0
			last_transfer = clock+p.transfer_interval
			emit_fx("passive_trigger","passive",{"target":primary.global_position})


func drone_attack(e) -> float:
	var in_hand := is_held()
	var n := stacks if in_hand and primary == e else 0
	var crit: bool = randf() < gun.crit_chance
	var amount: float = gun.base_damage * gun.damage_mult * gun.drone_damage_ratio * multiplier()
	if in_hand:
		basic_hit()
	else:
		amount *= Balance.skills.dual_weapon.escort_drone_damage_scale
	e.take_damage(amount * ignore_reduction(e,n*p.reduction_ignore) * (Balance.units.player.crit_mult if crit else 1.0),Vector3.ZERO,false,crit)
	return 1.0 + n*p.rate_bonus + (u.rate_bonus if in_hand and ult_left > 0 else 0.0)


func bounce(proj,e) -> void:
	if not is_held():
		return
	var shot: Dictionary = proj.shot
	shot.stacks += 1
	stacks = mini(shot.stacks,p.stack_cap)
	if shot.stacks <= p.stack_cap:
		proj.speed = gun.proj_speed*(1.0+stacks*p.speed_bonus)
		proj.crit_chance = gun.crit_chance+stacks*p.crit_bonus
	if shot.stacks == p.refund_bounces:
		refund(p.refund,p.refund_cap)
		gain(p.energy)
		emit_fx("passive_trigger","passive",{"target":e.global_position})
	if passive:
		zones.append({"kind":"cut","pos":e.global_position,"seen":{},"shot":shot,"end":clock+pl.trail_seconds})


func beacon(proj,e) -> bool:
	var shot: Dictionary = proj.shot
	if alive(e) and proj._bounces_left > 0 and shot.returns < a.return_cap:
		for obj in objects:
			if flat(e.global_position-obj.pos).length() > a.radius:
				continue
			proj._bounces_left -= 1
			bounce(proj,e)
			shot.returns += 1
			proj.damage = gun.base_damage * gun.damage_mult if active else proj.damage * proj._bounce_retention
			var value: float = proj.damage * multiplier() * (Balance.units.player.crit_mult if randf() < proj.crit_chance else 1.0)
			if active:
				if not shot.split:
					value += al.split_cap * al.split_damage * gun.damage_mult * multiplier()
					shot.split = true
				var key: int = e.get_instance_id()
				value = minf(value,al.extra_damage_cap-shot.bonus.get(key,0))
				shot.bonus[key] = shot.bonus.get(key,0)+value
			arena.spawn_chain_arc(e.global_position,obj.pos)
			e.take_damage(value)
			return true
	if passive:
		cut_hit(shot,e,pl.return_damage)
	return false


func gravity_tick(proj,e) -> void:
	if not is_held():
		return
	var key: int = e.get_instance_id()
	var data: Dictionary = proj.shot.hits
	data[key] = data.get(key,0)+1
	stacks = mini(data.size()-1,p.stack_cap)
	if data[key] == 1:
		emit_fx("passive_trigger","passive",{"target":e.global_position})
	if e.is_boss or e.archetype == "elite":
		if data[key] <= p.hit_cap:
			hit(e,p.resist_damage)
	var cap: float = p.vulnerability*p.vulnerability_cap
	if e.vulnerable < cap:
		e.vulnerable = minf(cap,e.vulnerable+p.vulnerability)
		if e.vulnerable >= cap:
			child_well(e.global_position)
	e.vulnerable_left = p.duration


func child_well(pos: Vector3) -> void:
	if not is_held() or not passive or clock < last_child:
		return
	last_child = clock+pl.interval
	for i in int(pl.count):
		zones.append({"kind":"well","pos":pos,"radius":pl.radius,"end":clock+pl.delay})
		emit_fx("passive_trigger","passive",{"target":pos,"radius":pl.radius})
		schedule(pl.delay, func():
			for target in around(pos,pl.radius):
				hit(target,pl.damage))


func vent_time() -> float:
	hot_lock = heat >= 1.0
	perfect = not hot_lock and heat >= p.perfect_low and heat <= p.perfect_high
	return geo.overheat_lock_seconds if hot_lock else (p.vent_seconds if perfect else geo.normal_vent_seconds)


func reloaded() -> void:
	refunds = 0
	if id != "curvature_laser":
		return
	heat = 0
	hot_lock = false
	if perfect:
		speed_up = clock+p.boost_seconds
		emit_fx("passive_trigger","passive")
		if passive:
			retained = clock+pl.retain_seconds
			for e in around(player.global_position,pl.radius):
				push(e,e.global_position-player.global_position,pl.push)
				hit(e,pl.damage)
	perfect = false


func beam(dir: Vector3, damage: float) -> void:
	var start: Vector3 = player.global_position
	var end: Vector3 = start+dir*gun.beam_range
	var width: float = geo.ultimate_width*(1.0+u.width_bonus if ult_left > 0 else 1.0)
	var piercing: bool = ult_left > 0 and u.piercing
	var targets := line(start,end,width)
	if targets and not piercing:
		end = targets[0].global_position
		targets.resize(1)
	current_prism = false
	for obj in objects:
		if segment(obj.pos,start,end) > geo.prism_radius:
			continue
		current_prism = true
		if active:
			end = start+dir*(gun.beam_range+al.range_bonus)
			targets = line(start,end,width)
			if not piercing and targets:
				targets.resize(1)
				end = targets[0].global_position
		if clock+0.000001 >= next_prism:
			next_prism = maxf(clock,next_prism+a.interval) if next_prism > clock-a.interval else clock+a.interval
			var side := around(obj.pos,geo.active_sub_range)
			var counts := {}
			if side:
				for i in int(a.beams):
					var target = side[i % side.size()]
					var path: Vector3 = obj.pos + flat(target.global_position-obj.pos).normalized()*geo.active_sub_range
					var touched := line(obj.pos,path,width) if ultimate and ult_left > 0 and ul.side_beam_piercing else [target]
					for other in touched:
						var part := minf(a.damage,a.per_second_cap*a.interval-counts.get(other,0))
						counts[other] = counts.get(other,0)+part
						hit(other,part)
					arena.spawn_chain_arc(obj.pos,target.global_position)
		break
	if ult_left > 0:
		tracks.append([start,end])
	else:
		heat = minf(1.0,heat+(1.0-al.heat_reduction if active and current_prism else 1.0)/gun.max_ammo)
		if heat > 0.99999:
			heat = 1.0
		gun.current_ammo = maxi(1 if heat < 1.0 else 0, floori((1.0-heat)*gun.max_ammo + 0.00001))
	for e in targets:
		if alive(e):
			basic_hit()
			var crit: bool = randf() < gun.crit_chance
			var factor: float = (1+p.damage_bonus if critical() else 1.0) * (Balance.units.player.crit_mult if crit else 1.0)
			e.take_damage(damage * factor * multiplier(),Vector3.ZERO,false,crit)
	gun._update_beam_visual(dir,flat(end-start).length())
