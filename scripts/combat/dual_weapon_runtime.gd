extends Node
## Owns the two live controllers for one arena. Each projectile and scheduled
## effect keeps its source runtime; changing hands only switches input/presentation.
const Skills = preload("res://scripts/combat/skill_runtime.gd")
const Balance = preload("res://scripts/systems/balance_config.gd")
const Director = preload("res://scripts/vfx/skill_vfx_director.gd")
const Bus = preload("res://scripts/systems/skill_presentation_bus.gd")
const CROSS_STAGE_SLOT_KEYS := ["charges", "cooldown", "energy", "bonus"]

signal held_changed(runtime)
signal standby_state_changed(state: Dictionary)

var bus := Bus.new()
var primary: Skills
var secondary: Skills
var held: Skills
var active_slot := "primary"
var swap_remaining := 0.0
var chapter2_secondary_hit := false
var running := false
var stage
var _next_ui := 0.0
var _checkpoint: Callable


func setup(arena, saved_run: Dictionary, secondary_mods: Dictionary, writer: Callable) -> void:
	stage = arena
	stage.loadout = self
	_checkpoint = writer
	var saved: Dictionary = saved_run.get("skills", {})
	var current_chapter: int = int(stage.map_data.get("chapter", 0))
	var current_node_id: String = str(stage.node_id)
	var same_node: bool = (
		not saved.is_empty()
		and saved.get("checkpoint_chapter", -1) is int
		and int(saved.get("checkpoint_chapter", -1)) == current_chapter
		and current_chapter > 0
		and saved.get("checkpoint_node_id", "") is String
		and str(saved.get("checkpoint_node_id", "")) == current_node_id
		and not current_node_id.is_empty()
	)
	var primary_gun: Node3D = stage.player.weapon
	var secondary_gun: Node3D
	if not secondary_mods.is_empty():
		secondary_gun = stage.player.add_weapon_slot(secondary_mods)
		active_slot = saved_run.get("active_slot", "primary")
		chapter2_secondary_hit = saved_run.get("chapter2_secondary_hit", false)
		swap_remaining = saved.get("swap_remaining", 0.0) if same_node else 0.0
	primary = _make_slot(primary_gun, saved, "primary", same_node)
	if secondary_gun != null:
		secondary = _make_slot(secondary_gun, saved, "secondary", same_node)
	var director := Director.new()
	add_child(director)
	director.bind(bus, stage.sfx)
	bus.active_skill_requested.connect(InputRouter.buffer_action.bind(&"skill"))
	bus.ultimate_skill_requested.connect(InputRouter.buffer_action.bind(&"ultimate"))
	bus.heat_vent_requested.connect(InputRouter.buffer_action.bind(&"reload"))
	InputRouter.clear_buffers()
	running = true
	_select(active_slot)
	if held.awakened:
		held.restore_boss()


func _make_slot(gun: Node3D, saved: Dictionary, slot: String, same_node := true) -> Skills:
	var runtime := Skills.new()
	add_child(runtime)
	var raw: Dictionary = saved.get(slot, saved if slot == "primary" else {})
	var state: Dictionary = {}
	if same_node:
		state = raw.duplicate(true)
	else:
		for key in CROSS_STAGE_SLOT_KEYS:
			if raw.has(key):
				state[key] = raw[key]
	for key in ["leaps", "awakened", "burst", "boss_ratio"]:
		if saved.has(key):
			state[key] = saved[key]
	runtime.setup(stage, state, Callable(), self, gun)
	return runtime


func _select(slot: String) -> void:
	active_slot = slot
	held = primary if slot == "primary" else secondary
	primary.process_physics_priority = 0 if held == primary else 1
	primary.gun.set_held(held == primary)
	if secondary != null:
		secondary.process_physics_priority = 0 if held == secondary else 1
		secondary.gun.set_held(held == secondary)
	stage.player.select_weapon_slot(held.gun)
	stage.player.skills = held
	stage.skills = held
	held_changed.emit(held)
	held.update_ui()
	_publish_standby()


func compatibility_equipment() -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	for runtime in [primary, secondary]:
		if runtime == null:
			continue
		var gun = runtime.gun
		nodes.append(gun.visual)
		for extra in [gun._beam_mesh, gun._beam_halo, gun._charge_line, gun._charge_ring]:
			if extra != null:
				nodes.append(extra)
		for drone in gun._drones:
			nodes.append(drone.node)
	return nodes


func switch_to(slot: String = "") -> bool:
	if not running or secondary == null or not stage.can_process() or stage.is_combat_locked() or stage._combat_finished or stage.player.is_dead:
		return false
	if slot.is_empty():
		slot = "secondary" if active_slot == "primary" else "primary"
	if slot not in ["primary", "secondary"] or slot == active_slot or swap_remaining > 0.000001:
		return false
	swap_remaining = Balance.skills.dual_weapon.swap_cooldown
	_select(slot)
	held.save_checkpoint()
	return true


func note_hit(runtime: Skills) -> void:
	if not chapter2_secondary_hit and secondary == runtime and active_slot == "secondary" and stage.map_data.chapter == 2:
		chapter2_secondary_hit = true
		_persist_participation.call_deferred()


func _persist_participation() -> void:
	# Persist the first proof even if the app is closed before the normal cadence.
	# Defer until the current hit has finished updating the slot's resources.
	if running and not stage._combat_finished and not stage.is_combat_locked():
		held.save_checkpoint()


func snapshot(for_stage_clear := false) -> Dictionary:
	var state := {
		"leaps": held.leaps.duplicate(),
		"awakened": held.awakened,
		"burst": held.burst,
		"boss_ratio": held.boss_ratio,
		"primary": primary.resource_snapshot(for_stage_clear),
		"secondary": secondary.resource_snapshot(for_stage_clear) if secondary != null else {},
		"active_slot": active_slot,
		"chapter2_secondary_hit": chapter2_secondary_hit,
		"swap_remaining": 0.0 if for_stage_clear else swap_remaining,
	}
	if not for_stage_clear and stage != null:
		state["checkpoint_chapter"] = int(stage.map_data.get("chapter", 0))
		state["checkpoint_node_id"] = str(stage.node_id)
	return state


func save_checkpoint(immediate := false) -> Error:
	return _checkpoint.call(snapshot(), immediate) if _checkpoint.is_valid() else OK


func sync_awakening_from(source: Skills) -> void:
	var other := secondary if source == primary else primary
	if other == null:
		return
	other.awakened = source.awakened
	other.burst = source.burst
	other.boss_ratio = source.boss_ratio
	if other.leaps != source.leaps:
		other.leaps = source.leaps.duplicate()
		other.refresh_slots()
		# A newly added active charge still needs its first recharge offhand.
		if other.charges < other.capacity and other.cooldown <= 0.0:
			other.cooldown = other.row.active.cooldown


func _physics_process(dt: float) -> void:
	if not running or stage.is_combat_locked() or stage._combat_finished or stage.player.is_dead:
		return
	swap_remaining = maxf(0.0, swap_remaining - dt)
	_next_ui -= dt
	if _next_ui <= 0.0:
		_next_ui = 0.05
		_publish_standby()


func _publish_standby() -> void:
	if secondary == null:
		standby_state_changed.emit({})
		return
	var stowed := primary if held == secondary else secondary
	var summon: Dictionary = stowed.standby_effect()
	standby_state_changed.emit({
		"enabled": running,
		"primary_weapon_id": held.id,
		"secondary_weapon_id": stowed.id,
		"active_slot": active_slot,
		"standby_slot": "primary" if active_slot == "secondary" else "secondary",
		"secondary_active_cooldown": stowed.cooldown,
		"secondary_active_charges": stowed.charges,
		"secondary_active_max_charges": stowed.capacity,
		"secondary_active_ready": stowed.charges > 0,
		"secondary_ult_energy": stowed.energy,
		"secondary_ult_cost": stowed.rules.ultimate_cost,
		"secondary_ult_ready": stowed.energy >= stowed.rules.ultimate_cost and stowed.ult_left <= 0.0,
		"escort_drone_active": stowed.id == "floating_sentry" and stowed.gun.drones_deployed,
		"escort_damage_scale": Balance.skills.dual_weapon.escort_drone_damage_scale,
		"summon_label": summon.get("label", ""),
		"summon_remaining": summon.get("remaining", 0.0),
		"secondary_heat_cooling": stowed.id == "curvature_laser" and stowed.heat > 0.0,
		"secondary_heat_ratio": stowed.heat,
		"swap_cooldown": swap_remaining,
		"swap_max_cooldown": Balance.skills.dual_weapon.swap_cooldown,
	})


func runtime_for(id: String) -> Skills:
	if primary != null and primary.id == id:
		return primary
	if secondary != null and secondary.id == id:
		return secondary
	return null


func field_scale(pos: Vector3, orb: bool) -> float:
	return primary.field_scale(pos, orb) * (secondary.field_scale(pos, orb) if secondary != null else 1.0)


func windup_scale(enemy) -> float:
	return primary.windup_scale(enemy) * (secondary.windup_scale(enemy) if secondary != null else 1.0)


func stop() -> void:
	if not running:
		return
	running = false
	if held.awakened:
		held.emit_fx("awakening_end", "")
	primary.stop()
	if secondary != null:
		secondary.stop()
	bus.reset_battle_presentation()
	standby_state_changed.emit({})
	set_physics_process(false)
