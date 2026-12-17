extends Node
## V3 武器技能与觉醒 3D 特效导演（纯表现层，零战斗逻辑）：
## - 覆盖 8 流派 × 3 技能（基础 + 跃升质变）+ 完全觉醒 3 阶段（爆发 ×2.0 / 持续 ×1.5 / 结束）
## - 粒子全走 VfxManager 预算池（高画质 ≤300，低画质 ≤120）
## - 地面领域/穹顶严控低透明度（≤0.34），绝不遮挡敌弹与 Boss 红色预警
## - 所有节点挂于 VfxManager._vfx_root 下的 SkillVfxRoot，跨场或 clear_all() 100% 干净清空

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")
const BusScript := preload("res://scripts/systems/skill_presentation_bus.gd")
const BLOCKADE_GRID_SHADER := preload("res://assets/shaders/vfx_blockade_grid.gdshader")

var _bus: RefCounted = null
var _sfx: Node = null
var _skill_root: Node3D = null
var _active_nodes: Array[Dictionary] = []
var _awakening_node: Node3D = null
var _awakening_weapon_id: String = ""
var _awakening_stage: String = "none"
var _awakening_anchor: Node3D = null
var _event_generation: int = 0
var _played_events: int = 0
static var _plain_material_cache: Dictionary = {}
static var _unit_box: BoxMesh
static var _unit_sphere_high: SphereMesh
static var _unit_sphere_low: SphereMesh
static var _unit_diamond: SphereMesh
static var _torus_cache: Dictionary = {}
static var _cyl_cache: Dictionary = {}


func _ready() -> void:
	if not VfxManager.stage_cleared.is_connected(_on_vfx_stage_cleared):
		VfxManager.stage_cleared.connect(_on_vfx_stage_cleared)


func _exit_tree() -> void:
	clear_all()
	if VfxManager.stage_cleared.is_connected(_on_vfx_stage_cleared):
		VfxManager.stage_cleared.disconnect(_on_vfx_stage_cleared)


func bind(bus: RefCounted, sfx_node: Node = null) -> void:
	if _bus != null:
		if _bus.skill_event_emitted.is_connected(_on_skill_event):
			_bus.skill_event_emitted.disconnect(_on_skill_event)
		if _bus.presentation_reset.is_connected(clear_all):
			_bus.presentation_reset.disconnect(clear_all)
	_bus = bus
	_sfx = sfx_node
	if _bus != null:
		_bus.skill_event_emitted.connect(_on_skill_event)
		_bus.presentation_reset.connect(clear_all)


func set_sfx_node(sfx_node: Node) -> void:
	_sfx = sfx_node


func get_active_effect_count() -> int:
	_prune_active_nodes()
	return _active_nodes.size() + (1 if is_instance_valid(_awakening_node) else 0)


func get_played_event_count() -> int:
	return _played_events


func get_awakening_stage() -> String:
	return _awakening_stage


func clear_all() -> void:
	_event_generation += 1
	for entry in _active_nodes:
		var n: Variant = entry.get("node")
		if n is Node and is_instance_valid(n):
			(n as Node).queue_free()
	_active_nodes.clear()
	_clear_awakening_visual()
	if is_instance_valid(_skill_root):
		_skill_root.queue_free()
	_skill_root = null


func apply_quality_settings() -> void:
	_prune_active_nodes()
	var low := GraphicsSettings.low_quality
	for entry in _active_nodes:
		var n: Variant = entry.get("node")
		if not (n is Node) or not is_instance_valid(n):
			continue
		for child in (n as Node).find_children("*", "Node3D", true, false):
			if child.get_meta(&"vfx_secondary", false):
				child.visible = not low
	if is_instance_valid(_awakening_node):
		for child in _awakening_node.find_children("*", "Node3D", true, false):
			if child.get_meta(&"vfx_secondary", false):
				child.visible = not low


func _on_vfx_stage_cleared() -> void:
	clear_all()


func _ensure_skill_root() -> Node3D:
	if is_instance_valid(_skill_root):
		return _skill_root
	var vfx_root: Node3D = VfxManager.get_vfx_root() if VfxManager.has_method("get_vfx_root") else null
	if vfx_root == null or not is_instance_valid(vfx_root):
		return null
	_skill_root = Node3D.new()
	_skill_root.name = "SkillVfxRoot"
	vfx_root.add_child(_skill_root)
	return _skill_root


func _register_node(node: Node3D, duration: float, tag: String = "") -> void:
	var root := _ensure_skill_root()
	if root == null:
		node.queue_free()
		return
	root.add_child(node)
	_active_nodes.append({"node": node, "tag": tag, "gen": _event_generation})
	if duration > 0.0 and is_inside_tree():
		var gen := _event_generation
		var nid := node.get_instance_id()
		get_tree().create_timer(duration, false).timeout.connect(func():
			var inst := instance_from_id(nid)
			if inst != null and is_instance_valid(inst):
				(inst as Node).queue_free()
			if gen == _event_generation:
				_prune_active_nodes()
		, CONNECT_ONE_SHOT)


func _prune_active_nodes() -> void:
	var kept: Array[Dictionary] = []
	for entry in _active_nodes:
		var n: Variant = entry.get("node")
		if n is Node and is_instance_valid(n) and not (n as Node).is_queued_for_deletion():
			kept.append(entry)
	_active_nodes = kept


func _process(delta: float) -> void:
	if is_instance_valid(_awakening_node) and is_instance_valid(_awakening_anchor):
		_awakening_node.global_position = Vector3(_awakening_anchor.global_position.x, 0.0, _awakening_anchor.global_position.z)
		var spin := 1.85 if _awakening_stage == "burst" else 0.72
		_awakening_node.rotate_y(delta * spin)
	for entry in _active_nodes:
		var n: Variant = entry.get("node")
		if n is Node3D and is_instance_valid(n):
			var rot_speed: float = float((n as Node).get_meta(&"spin_speed", 0.0))
			if absf(rot_speed) > 0.001:
				(n as Node3D).rotate_y(delta * rot_speed)


func _on_skill_event(event: Dictionary) -> void:
	handle_event(event)


func handle_event(event: Dictionary) -> void:
	_played_events += 1
	var event_type := String(event.get("type", ""))
	var weapon_id := String(event.get("weapon_id", "pulse_assault"))
	var slot := String(event.get("slot", "active"))
	var leaped := bool(event.get("leaped", false))
	var payload: Dictionary = event.get("payload", {})

	# 音效与 3D 表现分离，headless 下音频自动静默计数、粒子自动门控但逻辑状态与事件计数可测
	_dispatch_sfx(event_type, weapon_id, slot, leaped)

	match event_type:
		"awakening_start":
			_play_awakening_start(weapon_id, payload)
			return
		"awakening_burst_to_sustain":
			_play_awakening_sustain(weapon_id, payload)
			return
		"awakening_end":
			_clear_awakening_visual()
			return
		"leap_unlocked":
			_play_leap_unlocked(weapon_id, payload)
			return

	if event_type in ["active_tick", "active_end", "ultimate_end", "resource_hint"]:
		return
	if VfxManager.headless_mode or not is_inside_tree():
		return
	var root := _ensure_skill_root()
	if root == null:
		return

	var origin: Vector3 = _vec3(payload, "origin", Vector3(0.0, 0.0, 5.0))
	var dir: Vector3 = _flat_dir(_vec3(payload, "direction", Vector3.FORWARD))
	var target: Vector3 = _vec3(payload, "target", origin + dir * 6.0)
	var targets: Array[Vector3] = _targets_from_payload(payload, target, dir)

	match weapon_id:
		"pulse_assault":
			_fx_pulse_assault(event_type, slot, leaped, origin, dir, target, targets, payload)
		"light_sniper":
			_fx_light_sniper(event_type, slot, leaped, origin, dir, target, targets, payload)
		"sophon_scatter":
			_fx_sophon_scatter(event_type, slot, leaped, origin, dir, target, targets, payload)
		"curvature_laser":
			_fx_curvature_laser(event_type, slot, leaped, origin, dir, target, targets, payload)
		"gravity_collapse":
			_fx_gravity_collapse(event_type, slot, leaped, origin, dir, target, targets, payload)
		"droplet_resonance":
			_fx_droplet_resonance(event_type, slot, leaped, origin, dir, target, targets, payload)
		"floating_sentry":
			_fx_floating_sentry(event_type, slot, leaped, origin, dir, target, targets, payload)
		"dimensional_blockade":
			_fx_dimensional_blockade(event_type, slot, leaped, origin, dir, target, targets, payload)
		_:
			_fx_pulse_assault(event_type, slot, leaped, origin, dir, target, targets, payload)


func _dispatch_sfx(event_type: String, weapon_id: String, slot: String, leaped: bool) -> void:
	if _sfx == null or not is_instance_valid(_sfx):
		return
	match event_type:
		"awakening_start":
			if _sfx.has_method("play_awakening_sfx"):
				_sfx.play_awakening_sfx("burst")
		"awakening_burst_to_sustain":
			if _sfx.has_method("play_awakening_sfx"):
				_sfx.play_awakening_sfx("sustain")
		"awakening_end":
			if _sfx.has_method("play_awakening_sfx"):
				_sfx.play_awakening_sfx("end")
		"leap_unlocked":
			if _sfx.has_method("play_sfx"):
				_sfx.play_sfx("leap_unlock", -5.5)
		"passive_trigger", "active_cast", "ultimate_cast":
			if _sfx.has_method("play_skill_sfx"):
				_sfx.play_skill_sfx(weapon_id, slot, leaped)
		"passive_stack":
			if _sfx.has_method("play_sfx"):
				_sfx.play_sfx("skill_ready", -11.5)


# ==============================================================================
# 01 脉冲突击：航电青 #5CE6FF · 高频过载电网步枪
# ==============================================================================
func _fx_pulse_assault(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("pulse_assault")
	var c2 := Catalog.secondary_color("pulse_assault")
	var row := Catalog.skill_row("pulse_assault")
	match slot:
		"passive":
			# 高频共振 -> 超导回路
			VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.14, 0.0), 0.45, 2.2 if leaped else 1.6, c1, 0.36, 0.14)
			for i in mini(targets.size(), 2):
				VfxManager.spawn_chain_arc(origin + Vector3(0.0, 0.85, 0.0), targets[i] + Vector3(0.0, 0.75, 0.0), c1, 0.24)
				if leaped:
					VfxManager.spawn_chain_arc(origin + Vector3(0.0, 0.98, 0.0), targets[i] + Vector3(0.0, 0.62, 0.0), c2, 0.28)
			if leaped:
				# 超导回路弹药回充双环
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.65, 0.0), 1.35, 0.42, c2, 0.30, 0.16, false, Vector3.FORWARD, true)
			VfxManager.spawn_burst(origin + Vector3(0.0, 0.7, 0.0), c1, 14 if leaped else 8, {"lifetime": 0.34, "speed_min": 2.4, "speed_max": 6.0})
		"active":
			# 脉冲横扫 -> 过载齐射
			var angle_deg := float(payload.get("angle", row.active.base.angle))
			var sweep_range := float(payload.get("range", row.active.base.range))
			_spawn_sector_wave(origin, dir, angle_deg, sweep_range, c1, 0.46, leaped)
			for tpos in targets:
				VfxManager.spawn_ring_wave(tpos + Vector3(0.0, 0.75, 0.0), 0.35, 1.15, c2, 0.40, 0.14)
			if leaped:
				# 过载齐射：波前贯穿电束 + 速装光环
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.5, 0.0), 1.5, 0.35, c2, 0.26, 0.18)
				for k in [-1, 0, 1]:
					var bdir := dir.rotated(Vector3.UP, deg_to_rad(float(k) * 14.0))
					VfxManager.spawn_beam(origin + Vector3(0.0, 0.72, 0.0), origin + bdir * (sweep_range * 1.15) + Vector3(0.0, 0.72, 0.0), c2, 0.12, 0.32)
			VfxManager.spawn_burst(origin + dir * 2.0 + Vector3(0.0, 0.6, 0.0), c1, 20 if leaped else 14, {"direction": dir, "spread": 55.0, "lifetime": 0.36})
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM if leaped else VfxManager.ShakeTier.LIGHT)
		"ultimate":
			# 轨道电暴 -> 磁暴奇点
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var radius := float(payload.get("radius", Catalog.default_geometry("pulse_assault")["ultimate_radius"]))
			var hub := Node3D.new()
			hub.name = "PulseOrbitalStorm"
			hub.position = Vector3(target.x, 0.0, target.z)
			hub.set_meta(&"spin_speed", 1.2 if leaped else 0.7)
			# 高压信标环 + 轨道柱（极淡不挡红圈）
			hub.add_child(_make_torus(radius - 0.14, radius, Color(c1.r, c1.g, c1.b, 0.56), Vector3(0.0, 0.06, 0.0)))
			var beacon := _make_cylinder(0.18 if leaped else 0.12, 0.34, 4.2, Color(c2.r, c2.g, c2.b, 0.38), Vector3(0.0, 2.1, 0.0))
			beacon.set_meta(&"vfx_secondary", true)
			hub.add_child(beacon)
			if leaped:
				var inner := _make_torus(radius * 0.48, radius * 0.52, Color(c2.r, c2.g, c2.b, 0.45), Vector3(0.0, 0.10, 0.0))
				hub.add_child(inner)
			_register_node(hub, dur, "pulse_ult")
			for tpos in targets:
				VfxManager.spawn_chain_arc(origin + Vector3(0.0, 1.35, 0.0), tpos + Vector3(0.0, 0.75, 0.0), c1, 0.34)
				if leaped:
					VfxManager.spawn_chain_arc(target + Vector3(0.0, 0.85, 0.0), tpos + Vector3(0.0, 0.75, 0.0), c2, 0.38)
			if leaped:
				# 磁暴奇点收束爆心指示
				VfxManager.spawn_ring_wave(target + Vector3(0.0, 0.2, 0.0), 3.6, 0.4, c2, 0.55, 0.20)
				VfxManager.spawn_vertical_pillar(target, 0.85, 5.2, c1, c2, 0.42, true)
			VfxManager.spawn_burst(origin + Vector3(0.0, 1.1, 0.0), c2, 24 if leaped else 18, {"lifetime": 0.45, "speed_min": 3.0, "speed_max": 7.4})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY if leaped else VfxManager.ShakeTier.MEDIUM)


# ==============================================================================
# 02 光粒狙击：星白 #F4F9FF + 冷冰蓝 #9AD8FF + 极淡星金白点缀（严禁误用耀斑橙）
# ==============================================================================
func _fx_light_sniper(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c_core := Catalog.primary_color("light_sniper")
	var c_ice := Catalog.secondary_color("light_sniper")
	var c_gold_white := Color("#FFE8BE")
	var row := Catalog.skill_row("light_sniper")
	match slot:
		"passive":
			# 质点校准 -> 引力透镜瞄准
			var lens_pos := origin + dir * 1.4 + Vector3(0.0, 0.82, 0.0)
			VfxManager.spawn_ring_wave(lens_pos, 1.15, 0.24, c_ice, 0.28, 0.16, true, dir)
			VfxManager.spawn_beam(lens_pos, target + Vector3(0.0, 0.78, 0.0), c_core if leaped else c_ice, 0.10 if leaped else 0.06, 0.24)
			if leaped:
				VfxManager.spawn_ring_wave(lens_pos + dir * 0.9, 1.45, 0.35, c_core, 0.32, 0.14, true, dir)
				VfxManager.spawn_ring_wave(target + Vector3(0.0, 0.85, 0.0), 1.3, 0.25, c_gold_white, 0.26, 0.16, true, dir)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.85, 0.0), c_ice, 14 if leaped else 9, {"direction": dir, "spread": 40.0, "lifetime": 0.30})
		"active":
			# 反冲折射 -> 多面镜阵
			var dur := float(payload.get("duration", row.active.base.duration))
			var slide := float(payload.get("slide", row.active.base.slide))
			VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.55, 0.0), 0.3, 1.7, c_ice, 0.25, 0.16, true, -dir)
			var anchor_positions: Array[Vector3] = [target if payload.get("placed",false) else origin + dir * 1.2]
			if leaped and not payload.get("placed",false):
				var side := Vector3(-dir.z, 0.0, dir.x)
				anchor_positions.append(origin + dir * 2.8 + side * 2.1)
			for apos in anchor_positions:
				var anchor := _make_prism_anchor(c_core, c_ice, leaped)
				anchor.position = Vector3(apos.x, 0.95, apos.z)
				anchor.set_meta(&"spin_speed", 2.0 if leaped else 1.2)
				_register_node(anchor, dur, "sniper_anchor")
				if leaped:
					var push_r := float(row.active.leap.push_radius)
					VfxManager.spawn_ring_wave(Vector3(apos.x, 0.12, apos.z), 0.35, push_r, c_core, 0.30, 0.16)
				for ti in mini(targets.size(), int(row.active.base.beams)):
					VfxManager.spawn_beam(Vector3(apos.x, 0.95, apos.z), targets[ti] + Vector3(0.0, 0.72, 0.0), c_core, 0.08, 0.30)
					VfxManager.spawn_beam(Vector3(apos.x, 0.95, apos.z), targets[ti] + Vector3(0.0, 0.72, 0.0), c_ice, 0.14, 0.22)
			VfxManager.spawn_burst(origin - dir * (slide * 0.4) + Vector3(0.0, 0.65, 0.0), c_core, 14, {"direction": -dir, "spread": 50.0})
			VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
		"ultimate":
			# 相对论光粒 -> 恒星质量点（冷白主轴 + 冰蓝锯齿空间裂痕 + 炽白坍缩质量核）
			var length := float(payload.get("length", Catalog.default_geometry("light_sniper")["ultimate_length"]))
			var width := float(payload.get("width", Catalog.default_geometry("light_sniper")["ultimate_width"]))
			var end_pos := origin + dir * length
			VfxManager.spawn_beam(origin + Vector3(0.0, 0.85, 0.0), end_pos + Vector3(0.0, 0.85, 0.0), c_core, width * 0.32, 0.48)
			VfxManager.spawn_beam(origin + Vector3(0.0, 0.85, 0.0), end_pos + Vector3(0.0, 0.85, 0.0), c_ice, width * 0.62, 0.38)
			# 沿线少量锐利冷白加速门环（不再堆成一串橙环）
			var ring_steps := 3 if GraphicsSettings.low_quality else 4
			for ri in range(1, ring_steps + 1):
				var p := origin + dir * (length * float(ri) / float(ring_steps + 1)) + Vector3(0.0, 0.85, 0.0)
				VfxManager.spawn_ring_wave(p, 0.30, 1.55 if leaped else 1.20, c_ice if ri % 2 == 0 else c_core, 0.34, 0.12, true, dir)
			# 地面棱面空间裂痕（主裂隙 + 交错折刺，清晰辨识且极低遮挡）
			var rift := _make_ground_rift(origin, end_pos, width * 0.62, c_ice, c_core)
			var side := Vector3(-dir.z, 0.0, dir.x)
			for si in range(1, 5):
				var frac := float(si) / 5.0
				var slash := _make_cross_slash(c_core, c_ice, 1.55 if leaped else 1.1)
				slash.position = Vector3((1.0 if si % 2 == 0 else -1.0) * 0.28, 0.04, (frac - 0.5) * length * 0.82)
				rift.add_child(slash)
			_register_node(rift, 2.5, "sniper_rift")
			if leaped:
				# 恒星质量点：炽白高光奇点球 + 棱晶星芒 + 半径 4 冷白冰蓝超新星环
				var blast_r := float(row.ultimate.leap.radius)
				var nova_pos := target if origin.distance_to(target) <= length else end_pos
				var star := Node3D.new()
				star.name = "StellarMassPoint"
				star.position = Vector3(nova_pos.x, 0.92, nova_pos.z)
				star.add_child(_make_sphere(0.46, Color(c_core.r, c_core.g, c_core.b, 0.80)))
				star.add_child(_make_cross_slash(c_core, c_gold_white, 2.4))
				var halo := _make_torus(0.78, 0.92, Color(c_ice.r, c_ice.g, c_ice.b, 0.76), Vector3.ZERO)
				halo.rotation_degrees = Vector3(52.0, 0.0, 28.0)
				star.add_child(halo)
				var halo2 := _make_torus(1.05, 1.15, Color(c_gold_white.r, c_gold_white.g, c_gold_white.b, 0.62), Vector3.ZERO)
				halo2.rotation_degrees = Vector3(-42.0, 0.0, -34.0)
				halo2.set_meta(&"vfx_secondary", true)
				halo2.visible = not GraphicsSettings.low_quality
				star.add_child(halo2)
				star.set_meta(&"spin_speed", 3.4)
				_register_node(star, 1.2, "sniper_nova")
				VfxManager.spawn_ring_wave(Vector3(nova_pos.x, 0.14, nova_pos.z), 0.45, blast_r, c_ice, 0.54, 0.18)
				VfxManager.spawn_ring_wave(Vector3(nova_pos.x, 0.20, nova_pos.z), blast_r, 0.30, c_core, 0.48, 0.14, false, Vector3.FORWARD, true)
				VfxManager.spawn_burst(Vector3(nova_pos.x, 0.88, nova_pos.z), c_core, 22, {"lifetime": 0.48, "speed_min": 4.0, "speed_max": 8.6})
				var _unused_side := side
			else:
				VfxManager.spawn_burst(target + Vector3(0.0, 0.85, 0.0), c_core, 18, {"direction": dir, "spread": 42.0, "lifetime": 0.40})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
			VfxManager.request_hit_stop(0.07, 0.15)


# ==============================================================================
# 03 智子散射：薄荷青 #73FAE0 · 近身拆弹反击霰弹
# ==============================================================================
func _fx_sophon_scatter(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, _target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("sophon_scatter")
	var c2 := Catalog.secondary_color("sophon_scatter")
	var row := Catalog.skill_row("sophon_scatter")
	match slot:
		"passive":
			# 斥力壁垒 -> 微维共振甲
			var shield := Node3D.new()
			shield.name = "SophonBarrier"
			shield.position = Vector3(origin.x, 0.0, origin.z)
			shield.set_meta(&"spin_speed", 1.8)
			shield.add_child(_make_hex_ring(1.05, 0.07, Color(c1.r, c1.g, c1.b, 0.68), Vector3(0.0, 0.72, 0.0)))
			if leaped:
				shield.add_child(_make_hex_ring(1.22, 0.05, Color(c2.r, c2.g, c2.b, 0.55), Vector3(0.0, 1.05, 0.0)))
				for tpos in targets:
					VfxManager.spawn_ring_wave(tpos + Vector3(0.0, 0.65, 0.0), 0.2, float(row.passive.leap.radius), c2, 0.24, 0.18)
			_register_node(shield, 1.2, "sophon_passive")
			VfxManager.spawn_burst(origin + Vector3(0.0, 0.75, 0.0), c1, 12 if leaped else 8, {"lifetime": 0.28})
		"active":
			# 低维冲压 -> 镜像折跃突击
			var angle_deg := float(payload.get("angle", row.active.base.angle))
			var r := float(payload.get("range", row.active.base.range))
			_spawn_sector_wave(origin, dir, angle_deg, r, c1, 0.42, leaped)
			# 扁平脉冲墙推开感
			var wall := Node3D.new()
			wall.name = "SophonPressWall"
			wall.position = origin + dir * 1.4 + Vector3(0.0, 0.72, 0.0)
			wall.add_child(_make_box(Vector3(3.4, 0.85, 0.08), Color(c1.r, c1.g, c1.b, 0.34)))
			wall.add_child(_make_box(Vector3(3.6, 0.08, 0.10), Color(c2.r, c2.g, c2.b, 0.78), Vector3(0.0, 0.44, 0.0)))
			_register_node(wall, 0.34, "sophon_wall")
			_safe_look_at(wall, wall.global_position + dir)
			var tw := wall.create_tween()
			tw.tween_property(wall, "global_position", origin + dir * r + Vector3(0.0, 0.72, 0.0), 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			if leaped:
				# 镜像折跃残影 + 反向弹片扇
				for ti in mini(targets.size(), 5):
					var p0 := origin + dir * 2.2 + Vector3(0.0, 0.72, 0.0)
					VfxManager.spawn_beam(p0, targets[ti] + Vector3(0.0, 0.72, 0.0), c2, 0.09, 0.26)
				VfxManager.spawn_fan_ripple(origin + dir * 2.2 + Vector3(0.0, 0.72, 0.0), dir, 80.0, c2, 0.24)
			VfxManager.spawn_burst(origin + dir * 2.4 + Vector3(0.0, 0.65, 0.0), c2, 18 if leaped else 12, {"direction": dir, "spread": 65.0})
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
		"ultimate":
			# 智子盲区 -> 万镜杀阵（高透明几何线框穹顶，严禁遮挡敌弹与红圈）
			var r := float(payload.get("radius", row.ultimate.leap.radius if leaped else row.ultimate.base.radius))
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var dome := _make_wireframe_dome(r, c1, c2, leaped)
			dome.position = Vector3(origin.x, 0.0, origin.z)
			dome.set_meta(&"spin_speed", 0.35 if leaped else 0.18)
			_register_node(dome, dur, "sophon_dome")
			# 内壁反弹折线示意
			var bounces := 5 if leaped else 3
			for bi in bounces:
				var a0 := TAU * float(bi) / float(bounces)
				var wall_pt := origin + Vector3(cos(a0) * (r * 0.92), 0.75, sin(a0) * (r * 0.92))
				var dst := targets[bi % targets.size()] + Vector3(0.0, 0.75, 0.0) if not targets.is_empty() else origin + Vector3(0.0, 0.75, 0.0)
				VfxManager.spawn_beam(origin + Vector3(0.0, 0.75, 0.0), wall_pt, c1, 0.06, 0.32)
				VfxManager.spawn_beam(wall_pt, dst, c2, 0.08 if leaped else 0.06, 0.36)
			if leaped:
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.12, 0.0), r, 0.5, c2, 0.58, 0.18)
			VfxManager.spawn_burst(origin + Vector3(0.0, 0.8, 0.0), c1, 22 if leaped else 15, {"lifetime": 0.45})
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)


# ==============================================================================
# 04 曲率激光：航电青 #5CE6FF -> 过载暖白 #FFF3DE · 刀尖控温分光射线
# ==============================================================================
func _fx_curvature_laser(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c_cool := Catalog.primary_color("curvature_laser")
	var c_hot := Catalog.secondary_color("curvature_laser")
	var row := Catalog.skill_row("curvature_laser")
	match slot:
		"passive":
			# 临界热流 -> 热滞相变
			VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.16, 0.0), 0.4, float(row.passive.leap.radius) if leaped else 1.9, c_hot if leaped else c_cool, 0.36, 0.18)
			if leaped:
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.42, 0.0), 0.55, float(row.passive.leap.radius) * 1.05, c_cool, 0.30, 0.14)
				VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
			VfxManager.spawn_burst(origin + Vector3(0.0, 0.7, 0.0), c_hot, 16 if leaped else 10, {"lifetime": 0.34, "speed_min": 2.6, "speed_max": 6.4})
		"active":
			# 曲率棱镜 -> 双棱共振腔
			var dur := float(payload.get("duration", row.active.base.duration))
			var prisms: Array[Vector3] = [target]
			if leaped and not payload.get("placed",false):
				var side := Vector3(-dir.z, 0.0, dir.x)
				prisms = [origin + dir * 4.2 - side * 2.2, origin + dir * 4.2 + side * 2.2]
			for ppos in prisms:
				var prism := _make_prism_anchor(c_cool, c_hot, true)
				prism.position = Vector3(ppos.x, 0.92, ppos.z)
				prism.set_meta(&"spin_speed", 1.8)
				_register_node(prism, dur, "curvature_prism")
				VfxManager.spawn_beam(origin + Vector3(0.0, 0.78, 0.0), Vector3(ppos.x, 0.92, ppos.z), c_hot, 0.11, 0.36)
				for ti in mini(targets.size(), int(row.active.base.beams)):
					VfxManager.spawn_beam(Vector3(ppos.x, 0.92, ppos.z), targets[ti] + Vector3(0.0, 0.72, 0.0), c_cool.lerp(c_hot, 0.55), 0.08, 0.34)
			if leaped and prisms.size() >= 2:
				# 双棱间光栅连线通道
				var a := Vector3(prisms[0].x, 0.92, prisms[0].z)
				var b := Vector3(prisms[1].x, 0.92, prisms[1].z)
				VfxManager.spawn_beam(a, b, c_hot, 0.14, 0.52)
				VfxManager.spawn_beam(a + Vector3(0.0, 0.16, 0.0), b + Vector3(0.0, 0.16, 0.0), c_cool, 0.06, 0.52)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.8, 0.0), c_hot, 14 if leaped else 10, {"lifetime": 0.32})
		"ultimate":
			# 曲率超频 -> 光速航迹扫荡
			var length := float(payload.get("length", Catalog.Balance.weapons.curvature_laser.mode_parameters.range))
			var width := float(payload.get("width", row.geometry.ultimate_width * (1.0 + row.ultimate.base.width_bonus)))
			var end_pos := origin + dir * length
			# 加宽 60% 主死光 + 地面航迹
			VfxManager.spawn_beam(origin + Vector3(0.0, 0.82, 0.0), end_pos + Vector3(0.0, 0.82, 0.0), c_hot, width * 0.44, 0.52)
			VfxManager.spawn_beam(origin + Vector3(0.0, 0.82, 0.0), end_pos + Vector3(0.0, 0.82, 0.0), c_cool, width * 0.84, 0.46)
			var wake := _make_ground_rift(origin, end_pos, width * 0.95, c_cool, c_hot)
			_register_node(wake, 2.4, "curvature_wake")
			if leaped and row.ultimate.leap.side_beam_piercing:
				# 子束加宽贯穿
				for k in [-1, 1]:
					var sdir := dir.rotated(Vector3.UP, deg_to_rad(float(k) * 18.0))
					var send := origin + sdir * (length * 0.9)
					VfxManager.spawn_beam(origin + Vector3(0.0, 0.82, 0.0), send + Vector3(0.0, 0.82, 0.0), c_hot, width * 0.28, 0.48)
					var sub_wake := _make_ground_rift(origin, send, width * 0.55, c_cool, c_hot)
					_register_node(sub_wake, 2.0, "curvature_sub_wake")
			if leaped and row.ultimate.leap.clear_heat:
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.25, 0.0), 0.4, 3.8, c_cool, 0.45, 0.16)
			VfxManager.spawn_burst(origin + dir * 2.0 + Vector3(0.0, 0.8, 0.0), c_hot, 24 if leaped else 16, {"direction": dir, "spread": 35.0})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY if leaped else VfxManager.ShakeTier.MEDIUM)


# ==============================================================================
# 05 引力坍缩：引力紫 #AD47FF + 亮紫 #D18CFF · 微黑洞筑巢质量碾压
# ==============================================================================
func _fx_gravity_collapse(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("gravity_collapse")
	var c2 := Catalog.secondary_color("gravity_collapse")
	var row := Catalog.skill_row("gravity_collapse")
	match slot:
		"passive":
			# 质量反噬 -> 链式潮汐
			VfxManager.spawn_ring_wave(target + Vector3(0.0, 0.15, 0.0), 2.1, 0.4, c1, 0.34, 0.18)
			VfxManager.spawn_ring_wave(target + Vector3(0.0, 0.95, 0.0), 0.35, 1.35, c2, 0.28, 0.16)
			if leaped:
				# 链式潮汐子奇点球（半径 2.5）
				var sub_r := float(row.passive.leap.radius)
				var mini_hole := _make_black_hole(sub_r, c1, c2, false)
				mini_hole.position = Vector3(target.x, 0.0, target.z)
				mini_hole.set_meta(&"spin_speed", 2.8)
				_register_node(mini_hole, 1.3, "gravity_sub_singularity")
			VfxManager.spawn_burst(target + Vector3(0.0, 0.7, 0.0), c2, 16 if leaped else 10, {"lifetime": 0.36})
		"active":
			# 强制坍缩 -> 双极引力锁
			var r := float(payload.get("radius", row.active.base.radius))
			VfxManager.spawn_ring_wave(Vector3(target.x, 0.12, target.z), 0.4, r, c2, 0.42, 0.22)
			VfxManager.spawn_ring_wave(Vector3(target.x, 0.18, target.z), r * 0.9, 0.25, c1, 0.36, 0.16)
			var mirror := target + Vector3(-dir.z, 0.0, dir.x) * float(Catalog.default_geometry("gravity_collapse")["active_mirror_offset"])
			if targets.size() >= 2:
				mirror = targets[1]
			if leaped:
				# 双极引力通道 + 镜像点
				VfxManager.spawn_ring_wave(Vector3(mirror.x, 0.12, mirror.z), 0.35, r * 0.78, c1, 0.42, 0.18)
				var channel := _make_ground_rift(target, mirror, 1.15, c1, c2)
				_register_node(channel, 2.0, "gravity_bipolar_channel")
				VfxManager.spawn_beam(target + Vector3(0.0, 0.72, 0.0), mirror + Vector3(0.0, 0.72, 0.0), c2, 0.16, 0.56)
				VfxManager.spawn_chain_arc(target + Vector3(0.0, 0.78, 0.0), mirror + Vector3(0.0, 0.78, 0.0), c1, 0.45)
			else:
				VfxManager.spawn_beam(origin + Vector3(0.0, 0.75, 0.0), target + Vector3(0.0, 0.75, 0.0), c1, 0.10, 0.24)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.65, 0.0), c1, 22 if leaped else 16, {"lifetime": 0.44, "speed_min": 3.0, "speed_max": 7.4})
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
		"ultimate":
			# 事件视界 -> 奇点吞星
			var r := float(payload.get("radius", row.ultimate.base.radius))
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var hole := _make_black_hole(r, c1, c2, leaped)
			hole.position = Vector3(target.x, 0.0, target.z)
			hole.set_meta(&"spin_speed", 2.2 if leaped else 1.4)
			_register_node(hole, dur, "gravity_event_horizon")
			VfxManager.spawn_ring_wave(Vector3(target.x, 0.14, target.z), r, 0.45, c2, 0.54, 0.22)
			if leaped:
				# 奇点吞星潮汐震波
				var wave_r := float(payload.get("wave_radius", Catalog.default_geometry("gravity_collapse")["ultimate_wave_radius"]))
				VfxManager.spawn_ring_wave(Vector3(target.x, 0.10, target.z), 0.6, wave_r, c1, 0.58, 0.24)
				VfxManager.spawn_ring_wave(Vector3(target.x, 0.18, target.z), 0.8, wave_r * 0.82, c2, 0.46, 0.16)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.8, 0.0), c2, 26 if leaped else 20, {"lifetime": 0.52, "speed_min": 3.2, "speed_max": 8.2})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
			VfxManager.request_hit_stop(0.07, 0.12)


# ==============================================================================
# 06 水滴共振：水滴蓝白 #E0F0FF + 冰青 #8CE4FF · 锐角折返台球艺术
# ==============================================================================
func _fx_droplet_resonance(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("droplet_resonance")
	var c2 := Catalog.secondary_color("droplet_resonance")
	var row := Catalog.skill_row("droplet_resonance")
	match slot:
		"passive":
			# 绝对光滑 -> 锐角共鸣
			var mid := origin.lerp(target, 0.55) + Vector3(-dir.z, 0.0, dir.x) * 1.8
			VfxManager.spawn_beam(origin + Vector3(0.0, 0.72, 0.0), mid + Vector3(0.0, 0.72, 0.0), c1, 0.07, 0.28)
			VfxManager.spawn_beam(mid + Vector3(0.0, 0.72, 0.0), target + Vector3(0.0, 0.72, 0.0), c2, 0.09, 0.30)
			VfxManager.spawn_muzzle_flash(mid + Vector3(0.0, 0.72, 0.0), target - mid, c1, 0.14, 1.35)
			if leaped:
				# 锐角折点强互作用力蓝白十字切痕
				var slash := _make_cross_slash(c1, c2, float(Catalog.default_geometry("droplet_resonance")["passive_slash_width"]))
				slash.position = Vector3(mid.x, 0.72, mid.z)
				_register_node(slash, float(row.passive.leap.trail_seconds), "droplet_slash")
				VfxManager.spawn_beam(target + Vector3(0.0, 0.72, 0.0), mid + Vector3(0.0, 0.72, 0.0), c1, 0.08, 0.26)
			VfxManager.spawn_burst(mid + Vector3(0.0, 0.72, 0.0), c1, 12 if leaped else 8, {"lifetime": 0.28})
		"active":
			# 镜面信标 -> 多面共振阵
			var dur := float(payload.get("duration", row.active.base.duration))
			var radius := float(payload.get("radius", row.active.base.radius))
			var beacons: Array[Vector3] = [target]
			if leaped and not payload.get("placed",false):
				var side := Vector3(-dir.z, 0.0, dir.x)
				beacons = [target - side * 2.2, target + side * 2.2]
			for bpos in beacons:
				var beacon := _make_droplet_beacon(radius, c1, c2, leaped)
				beacon.position = Vector3(bpos.x, 0.0, bpos.z)
				beacon.set_meta(&"spin_speed", 2.2)
				_register_node(beacon, dur, "droplet_beacon")
				for ti in mini(targets.size(), int(row.active.base.return_cap)):
					VfxManager.spawn_beam(Vector3(bpos.x, 0.9, bpos.z), targets[ti] + Vector3(0.0, 0.72, 0.0), c1, 0.07, 0.34)
			if leaped and beacons.size() >= 2:
				VfxManager.spawn_beam(Vector3(beacons[0].x, 0.9, beacons[0].z), Vector3(beacons[1].x, 0.9, beacons[1].z), c2, 0.10, 0.44)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.8, 0.0), c1, 16 if leaped else 10, {"lifetime": 0.32})
		"ultimate":
			# 末日航迹 -> 强互作用力齐鸣（蓝白星形几何穿刺网）
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var r := float(payload.get("radius", Catalog.default_geometry("droplet_resonance")["ultimate_orbit_radius"]))
			var star_net := _make_droplet_star_formation(r, c1, c2, leaped)
			star_net.position = Vector3(target.x, 0.0, target.z)
			star_net.set_meta(&"spin_speed", 2.6 if leaped else 1.8)
			_register_node(star_net, dur, "droplet_ult")
			var pts: Array[Vector3] = []
			for i in 5:
				var ang := TAU * float(i) / 5.0
				pts.append(target + Vector3(cos(ang) * r, 0.8, sin(ang) * r))
			# 五芒星锐角折线
			var order := [0, 2, 4, 1, 3, 0]
			for i in range(order.size() - 1):
				var p0 := pts[order[i]]
				var p1 := pts[order[i + 1]]
				VfxManager.spawn_beam(p0, p1, c1, 0.11 if leaped else 0.07, 0.56 if leaped else 0.42)
				if leaped:
					VfxManager.spawn_beam(p0, p1, c2, 0.20, 0.44)
			if leaped:
				VfxManager.spawn_ring_wave(Vector3(target.x, 0.14, target.z), 0.5, r * 1.15, c2, 0.50, 0.20)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.85, 0.0), c1, 24 if leaped else 18, {"lifetime": 0.44, "speed_min": 3.5, "speed_max": 8.4})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY if leaped else VfxManager.ShakeTier.MEDIUM)


# ==============================================================================
# 07 浮游哨兵：哨兵青 #5CE6FF + 暗青 #3FB8D9 · 分布式蜂群协同指挥
# ==============================================================================
func _fx_floating_sentry(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("floating_sentry")
	var c2 := Catalog.secondary_color("floating_sentry")
	var row := Catalog.skill_row("floating_sentry")
	match slot:
		"passive":
			# 协同信标 -> 分布式算力
			var lock_root := Node3D.new()
			lock_root.name = "SentryLockStack"
			lock_root.position = Vector3(target.x, 0.0, target.z)
			lock_root.set_meta(&"spin_speed", 2.0)
			for layer in (3 if leaped else 2):
				var rad := 0.72 + float(layer) * 0.26
				lock_root.add_child(_make_torus(rad - 0.06, rad, Color(c1.r, c1.g, c1.b, 0.74 - float(layer) * 0.14), Vector3(0.0, 1.55 + float(layer) * 0.18, 0.0)))
			_register_node(lock_root, 1.4, "sentry_passive")
			if leaped:
				# 哨兵间青色算力三角链 + 协同补射
				var d_a := origin + Vector3(-1.3, 1.1, 0.4)
				var d_b := origin + Vector3(1.3, 1.1, 0.4)
				VfxManager.spawn_beam(d_a, d_b, c1, 0.06, 0.34)
				VfxManager.spawn_beam(d_a, target + Vector3(0.0, 0.8, 0.0), c2, 0.08, 0.30)
				VfxManager.spawn_beam(d_b, target + Vector3(0.0, 0.8, 0.0), c2, 0.08, 0.30)
			VfxManager.spawn_burst(target + Vector3(0.0, 1.2, 0.0), c1, 12 if leaped else 8, {"lifetime": 0.28})
		"active":
			# 战术变阵 -> 前出歼灭阵
			var dur := float(payload.get("duration", row.active.base.defense_seconds))
			var angle_deg := float(payload.get("angle", Catalog.default_geometry("floating_sentry")["active_angle_deg"]))
			var r := float(payload.get("range", Catalog.default_geometry("floating_sentry")["active_range"]))
			# 扇形齐射激光幕
			var rays := 5 if GraphicsSettings.low_quality else 7
			var arc := deg_to_rad(angle_deg)
			for ri in rays:
				var frac := float(ri) / float(maxi(rays - 1, 1)) - 0.5
				var rdir := dir.rotated(Vector3.UP, arc * frac)
				VfxManager.spawn_beam(origin + Vector3(0.0, 1.0, 0.0), origin + rdir * r + Vector3(0.0, 0.75, 0.0), c1 if ri % 2 == 0 else c2, 0.08, 0.30)
			# 近防拦截护盾弧
			var def_r := float(payload.get("defense_radius", Catalog.default_geometry("floating_sentry")["active_defense_radius"]))
			var pds := Node3D.new()
			pds.name = "SentryPointDefense"
			pds.position = Vector3(origin.x, 0.0, origin.z)
			pds.set_meta(&"spin_speed", -1.6)
			pds.add_child(_make_torus(def_r - 0.07, def_r, Color(c1.r, c1.g, c1.b, 0.56), Vector3(0.0, 0.95, 0.0)))
			_register_node(pds, dur, "sentry_defense")
			if leaped:
				# 全息支援哨兵前出压阵
				var side := Vector3(-dir.z, 0.0, dir.x)
				var count := int(row.active.leap.count)
				for i in count:
					var k := 0.0 if count == 1 else 2.0 * i / (count - 1) - 1.0
					var hpos := origin + dir * 3.4 + side * (float(k) * 2.0)
					var holo := _make_heavy_sentry_unit(c1, c2, 0.72)
					holo.position = Vector3(hpos.x, 1.25, hpos.z)
					holo.set_meta(&"spin_speed", 2.0 * float(k))
					_register_node(holo, row.active.leap.duration, "sentry_holo")
					for ti in mini(targets.size(), int(row.active.leap.mark_cap)):
						VfxManager.spawn_beam(Vector3(hpos.x, 1.25, hpos.z), targets[ti] + Vector3(0.0, 0.8, 0.0), c1, 0.06, 0.34)
			VfxManager.request_shake(VfxManager.ShakeTier.LIGHT)
		"ultimate":
			# 星际阵列 -> 天基同步网
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var fence_r := float(payload.get("radius", Catalog.default_geometry("floating_sentry")["ultimate_fence_radius"]))
			var array_root := Node3D.new()
			array_root.name = "SentryOrbitalArray"
			array_root.position = Vector3(target.x, 0.0, target.z)
			array_root.set_meta(&"spin_speed", 0.95 if leaped else 0.55)
			var unit_positions: Array[Vector3] = []
			for i in int(row.ultimate.base.count):
				var ang: float = TAU * float(i) / row.ultimate.base.count
				var local_p := Vector3(cos(ang) * fence_r * 0.72, 2.35, sin(ang) * fence_r * 0.72)
				unit_positions.append(target + local_p)
				var unit := _make_heavy_sentry_unit(c1, c2, 1.15)
				unit.position = local_p
				array_root.add_child(unit)
			# 外圈轨道环
			array_root.add_child(_make_torus(fence_r - 0.10, fence_r, Color(c2.r, c2.g, c2.b, 0.52), Vector3(0.0, 0.08, 0.0)))
			_register_node(array_root, dur, "sentry_array")
			for i in unit_positions.size():
				var up := unit_positions[i]
				VfxManager.spawn_beam(up, target + Vector3(0.0, 0.75, 0.0), c1, 0.10, 0.44)
				if leaped:
					# 激光联动围栏
					var next_p := unit_positions[(i + 1) % unit_positions.size()]
					VfxManager.spawn_beam(up, next_p, c1, 0.09, 0.54)
					VfxManager.spawn_beam(Vector3(up.x, 0.75, up.z), Vector3(next_p.x, 0.75, next_p.z), c2, 0.07, 0.54)
			if leaped:
				# 终结合束轨道炮柱
				VfxManager.spawn_vertical_pillar(target, 1.15, 6.0, c2, c1, 0.50, true)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.9, 0.0), c1, 24 if leaped else 18, {"lifetime": 0.46})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY if leaped else VfxManager.ShakeTier.MEDIUM)


# ==============================================================================
# 08 二向封锁：冷蓝白 #BFE0FF · 画布铺设与降维收割
# ==============================================================================
func _fx_dimensional_blockade(_etype: String, slot: String, leaped: bool, origin: Vector3, dir: Vector3, target: Vector3, targets: Array[Vector3], payload: Dictionary) -> void:
	var c1 := Catalog.primary_color("dimensional_blockade")
	var c2 := Catalog.secondary_color("dimensional_blockade")
	var row := Catalog.skill_row("dimensional_blockade")
	match slot:
		"passive":
			# 平面侵蚀 -> 画卷延展
			var mark := Node3D.new()
			mark.name = "DimensionalErosionMark"
			mark.position = Vector3(target.x, 0.04, target.z)
			mark.add_child(_make_square_frame(1.4, 0.08, Color(c1.r, c1.g, c1.b, 0.76)))
			if leaped:
				mark.add_child(_make_square_frame(2.2, 0.06, Color(c2.r, c2.g, c2.b, 0.56)))
				VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.08, 0.0), 0.35, 1.85, c2, 0.30, 0.14)
			_register_node(mark, 1.3, "blockade_passive")
			VfxManager.spawn_burst(target + Vector3(0.0, 0.5, 0.0), c1, 12 if leaped else 8, {"lifetime": 0.30})
		"active":
			# 空间折痕 -> 连续对折
			var w := float(payload.get("width", Catalog.default_geometry("dimensional_blockade")["active_wave_width"]))
			var r := float(payload.get("range", Catalog.default_geometry("dimensional_blockade")["active_wave_range"]))
			var crease := Node3D.new()
			crease.name = "SpaceCreaseWave"
			crease.position = origin + dir * 1.2 + Vector3(0.0, 0.12, 0.0)
			crease.add_child(_make_box(Vector3(w, 0.08, 0.42), Color(c1.r, c1.g, c1.b, 0.76)))
			crease.add_child(_make_box(Vector3(w * 1.08, 0.05, 0.14), Color(c2.r, c2.g, c2.b, 0.80), Vector3(0.0, 0.06, 0.2)))
			_register_node(crease, 0.42, "blockade_crease")
			_safe_look_at(crease, crease.global_position + dir)
			var tw := crease.create_tween()
			tw.tween_property(crease, "global_position", origin + dir * r + Vector3(0.0, 0.12, 0.0), 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			# 区域平面坍塌 + 连续对折二段框
			var zone_r := float(Catalog.default_geometry("dimensional_blockade")["active_zone_radius"])
			VfxManager.spawn_ring_wave(Vector3(target.x, 0.08, target.z), zone_r, 0.35, c1, 0.36, 0.18)
			if leaped:
				var fold := _make_dimensional_canvas(zone_r * 1.15, c1, c2, true)
				fold.position = Vector3(target.x, 0.03, target.z)
				_register_node(fold, 1.8, "blockade_refold")
				VfxManager.spawn_ring_wave(Vector3(target.x, 0.12, target.z), 0.4, zone_r * 1.25, c2, 0.44, 0.16)
			VfxManager.spawn_burst(target + Vector3(0.0, 0.45, 0.0), c2, 18 if leaped else 12, {"lifetime": 0.38})
			VfxManager.request_shake(VfxManager.ShakeTier.MEDIUM)
		"ultimate":
			# 微型二向箔 -> 绝对零维封锁（巨型二维星图画卷，透明度严控不遮挡红圈）
			var r := float(payload.get("radius", row.ultimate.base.radius))
			var dur := float(payload.get("duration", row.ultimate.base.duration))
			var foil := _make_dimensional_canvas(r, c1, c2, leaped)
			foil.position = Vector3(target.x, 0.025, target.z)
			_register_node(foil, dur, "blockade_foil")
			VfxManager.spawn_ring_wave(Vector3(target.x, 0.10, target.z), 0.4, r, c2, 0.46, 0.20)
			if leaped:
				# 通宽降维扫波 + 精英/Boss 易伤二维方框锁
				var full_wave := Node3D.new()
				full_wave.name = "ZeroDimFullSweep"
				full_wave.position = target - dir * (r * 0.75) + Vector3(0.0, 0.16, 0.0)
				full_wave.add_child(_make_box(Vector3(r * 1.85, 0.09, 0.32), Color(c2.r, c2.g, c2.b, 0.72)))
				_register_node(full_wave, 0.56, "blockade_full_sweep")
				_safe_look_at(full_wave, full_wave.global_position + dir)
				var stw := full_wave.create_tween()
				stw.tween_property(full_wave, "global_position", target + dir * (r * 0.85) + Vector3(0.0, 0.16, 0.0), 0.50).set_trans(Tween.TRANS_SINE)
				for tpos in targets:
					var lock_sq := _make_square_frame(1.65, 0.09, Color(c2.r, c2.g, c2.b, 0.78))
					lock_sq.position = Vector3(tpos.x, 0.08, tpos.z)
					_register_node(lock_sq, 1.6, "blockade_vuln_lock")
			VfxManager.spawn_burst(target + Vector3(0.0, 0.55, 0.0), c2, 24 if leaped else 18, {"lifetime": 0.48, "speed_min": 3.0, "speed_max": 7.8})
			VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
			VfxManager.request_hit_stop(0.07, 0.14)


# ==============================================================================
# 跃升解锁 & 终章完全觉醒三阶段（爆发 ×2.0 -> 持续 ×1.5 -> 结束）
# ==============================================================================
func _play_leap_unlocked(weapon_id: String, payload: Dictionary) -> void:
	if VfxManager.headless_mode or not is_inside_tree():
		return
	var origin := _vec3(payload, "origin", Vector3(0.0, 0.0, 5.0))
	var c1 := Catalog.primary_color(weapon_id)
	VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.14, 0.0), 0.35, 3.2, VfxManager.COL_GOLD, 0.44, 0.20)
	VfxManager.spawn_ring_wave(origin + Vector3(0.0, 0.32, 0.0), 0.45, 2.5, c1, 0.38, 0.16)
	VfxManager.spawn_burst(origin + Vector3(0.0, 0.75, 0.0), VfxManager.COL_GOLD, 18, {"lifetime": 0.46, "gravity": Vector3(0.0, 2.2, 0.0)})


func _play_awakening_start(weapon_id: String, payload: Dictionary) -> void:
	_clear_awakening_visual()
	_awakening_weapon_id = weapon_id
	_awakening_stage = "burst"
	var anchor_var: Variant = payload.get("anchor", null)
	_awakening_anchor = anchor_var as Node3D if (anchor_var is Node3D and is_instance_valid(anchor_var)) else null
	if VfxManager.headless_mode or not is_inside_tree():
		return
	var origin := _awakening_anchor.global_position if is_instance_valid(_awakening_anchor) else _vec3(payload, "origin", Vector3(0.0, 0.0, 5.0))
	var c1 := Catalog.primary_color(weapon_id)
	var c2 := Catalog.secondary_color(weapon_id)

	# 爆发瞬间：短促纤细觉醒光柱（不遮挡前方预警条带）+ 鎏金×武器色双冲击环 + 短促顿帧与重震
	VfxManager.spawn_vertical_pillar(origin, 0.72, 3.8, Color(c1.r, c1.g, c1.b, 0.42), Color(VfxManager.COL_GOLD.r, VfxManager.COL_GOLD.g, VfxManager.COL_GOLD.b, 0.62), 0.36, false)
	VfxManager.spawn_ring_wave(Vector3(origin.x, 0.14, origin.z), 0.45, 4.6, VfxManager.COL_GOLD, 0.50, 0.20)
	VfxManager.spawn_ring_wave(Vector3(origin.x, 0.24, origin.z), 0.35, 3.4, c1, 0.42, 0.16)
	VfxManager.spawn_burst(origin + Vector3(0.0, 0.95, 0.0), VfxManager.COL_GOLD, 28, {"lifetime": 0.56, "speed_min": 3.5, "speed_max": 8.6, "gravity": Vector3(0.0, 1.8, 0.0)})
	VfxManager.spawn_burst(origin + Vector3(0.0, 0.85, 0.0), c2, 20, {"lifetime": 0.48, "speed_min": 2.8, "speed_max": 7.0, "secondary": true})
	VfxManager.request_shake(VfxManager.ShakeTier.HEAVY)
	VfxManager.request_hit_stop(0.10, 0.12)

	# 爆发态专属常驻光环（前 10s ×2.0）
	_awakening_node = _build_awakening_aura(weapon_id, true)
	var root := _ensure_skill_root()
	if root != null and _awakening_node != null:
		root.add_child(_awakening_node)
		_awakening_node.global_position = Vector3(origin.x, 0.0, origin.z)


func _play_awakening_sustain(weapon_id: String, payload: Dictionary) -> void:
	_awakening_weapon_id = weapon_id
	_awakening_stage = "sustain"
	var anchor_var: Variant = payload.get("anchor", _awakening_anchor)
	_awakening_anchor = anchor_var as Node3D if (anchor_var is Node3D and is_instance_valid(anchor_var)) else null
	if VfxManager.headless_mode or not is_inside_tree():
		return
	var origin := _awakening_anchor.global_position if is_instance_valid(_awakening_anchor) else _vec3(payload, "origin", Vector3(0.0, 0.0, 5.0))
	var c1 := Catalog.primary_color(weapon_id)

	# 爆发转持续（×2.0 -> ×1.5）：清晰的收束相位环，收敛为稳态锐利光环
	VfxManager.spawn_ring_wave(Vector3(origin.x, 0.18, origin.z), 3.4, 1.1, c1, 0.40, 0.16)
	VfxManager.spawn_burst(origin + Vector3(0.0, 0.7, 0.0), c1, 14, {"lifetime": 0.36, "speed_min": 2.0, "speed_max": 4.8})
	if is_instance_valid(_awakening_node):
		_awakening_node.queue_free()
	_awakening_node = _build_awakening_aura(weapon_id, false)
	var root := _ensure_skill_root()
	if root != null and _awakening_node != null:
		root.add_child(_awakening_node)
		_awakening_node.global_position = Vector3(origin.x, 0.0, origin.z)


func _clear_awakening_visual() -> void:
	_awakening_stage = "none"
	_awakening_weapon_id = ""
	_awakening_anchor = null
	if is_instance_valid(_awakening_node):
		_awakening_node.queue_free()
	_awakening_node = null


func _build_awakening_aura(weapon_id: String, is_burst: bool) -> Node3D:
	var c1 := Catalog.primary_color(weapon_id)
	var c2 := Catalog.secondary_color(weapon_id)
	var aura := Node3D.new()
	aura.name = "AwakeningAura_%s_%s" % [weapon_id, "Burst" if is_burst else "Sustain"]
	var outer_r := 1.75 if is_burst else 1.28
	var alpha := 0.72 if is_burst else 0.48
	aura.add_child(_make_torus(outer_r - 0.08, outer_r, Color(c1.r, c1.g, c1.b, alpha), Vector3(0.0, 0.08, 0.0)))
	if is_burst:
		var gold_ring := _make_torus(1.98, 2.08, Color(VfxManager.COL_GOLD.r, VfxManager.COL_GOLD.g, VfxManager.COL_GOLD.b, 0.66), Vector3(0.0, 0.12, 0.0))
		aura.add_child(gold_ring)

	# 8 流派觉醒签名几何特征（对照定稿觉醒表）
	var sig := Node3D.new()
	sig.set_meta(&"vfx_secondary", not is_burst)
	sig.visible = is_burst or not GraphicsSettings.low_quality
	var sat_count := 4 if is_burst else 3
	for i in sat_count:
		var ang := TAU * float(i) / float(sat_count)
		var pos := Vector3(cos(ang) * outer_r, 0.55 if is_burst else 0.40, sin(ang) * outer_r)
		var bit: MeshInstance3D
		match weapon_id:
			"sophon_scatter", "droplet_resonance":
				bit = _make_diamond(0.18 if is_burst else 0.12, Color(c2.r, c2.g, c2.b, alpha))
			"dimensional_blockade":
				bit = _make_box(Vector3(0.24, 0.04, 0.24), Color(c2.r, c2.g, c2.b, alpha))
			"gravity_collapse":
				bit = _make_sphere(0.14 if is_burst else 0.10, Color(c1.r, c1.g, c1.b, alpha))
			_:
				bit = _make_box(Vector3(0.10, 0.34 if is_burst else 0.22, 0.10), Color(c2.r, c2.g, c2.b, alpha))
		bit.position = pos
		sig.add_child(bit)
	aura.add_child(sig)
	return aura


# ==============================================================================
# 几何构建辅助原语（严控低画质降载与透明度上限）
# ==============================================================================

func _spawn_sector_wave(origin: Vector3, dir: Vector3, angle_deg: float, reach: float, color: Color, duration: float, leaped: bool) -> void:
	var wave := Node3D.new()
	wave.name = "SkillSectorWave"
	wave.position = Vector3(origin.x, 0.08, origin.z)
	var arc := deg_to_rad(clampf(angle_deg, 20.0, 170.0))
	var segs := 6 if GraphicsSettings.low_quality else 10
	var step := arc / float(segs)
	# 边缘脉冲弦（高辨识、低遮挡）
	for i in segs:
		var a0 := -arc * 0.5 + step * float(i)
		var a1 := a0 + step
		var p0 := Vector3(sin(a0), 0.0, -cos(a0)) * reach
		var p1 := Vector3(sin(a1), 0.0, -cos(a1)) * reach
		var mid := (p0 + p1) * 0.5
		var seg_len := p0.distance_to(p1)
		var bar := _make_box(Vector3(0.16 if leaped else 0.11, 0.06, seg_len * 1.05), Color(color.r, color.g, color.b, 0.76))
		bar.position = mid
		wave.add_child(bar)
		bar.look_at_from_position(mid, p1, Vector3.UP)
	# 两条边界射线
	for side_sign in [-1.0, 1.0]:
		var a: float = float(side_sign) * arc * 0.5
		var edge_dir := Vector3(sin(a), 0.0, -cos(a))
		var edge := _make_box(Vector3(0.08, 0.04, reach), Color(color.r, color.g, color.b, 0.44))
		edge.position = edge_dir * (reach * 0.5)
		wave.add_child(edge)
		edge.look_at_from_position(edge.position, edge_dir * reach, Vector3.UP)
	if leaped:
		# 跃升波前内弧残影
		var inner_scale := 0.68
		for i in segs:
			var a0 := -arc * 0.5 + step * float(i)
			var a1 := a0 + step
			var p0 := Vector3(sin(a0), 0.04, -cos(a0)) * (reach * inner_scale)
			var p1 := Vector3(sin(a1), 0.04, -cos(a1)) * (reach * inner_scale)
			var mid := (p0 + p1) * 0.5
			var bar := _make_box(Vector3(0.09, 0.04, p0.distance_to(p1)), Color(color.r, color.g, color.b, 0.48))
			bar.set_meta(&"vfx_secondary", true)
			bar.visible = not GraphicsSettings.low_quality
			bar.position = mid
			wave.add_child(bar)
			bar.look_at_from_position(mid, p1, Vector3.UP)
	_register_node(wave, duration, "sector_wave")
	_safe_look_at(wave, wave.global_position + dir)
	wave.scale = Vector3(0.22, 1.0, 0.22)
	var tw := wave.create_tween()
	tw.tween_property(wave, "scale", Vector3.ONE, duration * 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _make_ground_rift(a: Vector3, b: Vector3, width: float, edge_col: Color, core_col: Color) -> Node3D:
	var rift := Node3D.new()
	var dist := maxf(Vector2(b.x - a.x, b.z - a.z).length(), 0.5)
	var mid := Vector3((a.x + b.x) * 0.5, 0.035, (a.z + b.z) * 0.5)
	rift.position = mid
	var outer := _make_box(Vector3(width, 0.03, dist), Color(edge_col.r, edge_col.g, edge_col.b, 0.28))
	var core := _make_box(Vector3(width * 0.34, 0.045, dist), Color(core_col.r, core_col.g, core_col.b, 0.72))
	rift.add_child(outer)
	rift.add_child(core)
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
	if flat.length_squared() > 0.001:
		rift.look_at_from_position(mid, mid + flat.normalized(), Vector3.UP)
	return rift


func _make_prism_anchor(c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var node := Node3D.new()
	node.add_child(_make_diamond(0.36 if is_upgraded else 0.28, Color(c1.r, c1.g, c1.b, 0.78)))
	var ring := _make_torus(0.46, 0.54, Color(c2.r, c2.g, c2.b, 0.72), Vector3.ZERO)
	ring.rotation_degrees.x = 65.0
	node.add_child(ring)
	if is_upgraded:
		var ring2 := _make_torus(0.58, 0.64, Color(c1.r, c1.g, c1.b, 0.56), Vector3.ZERO)
		ring2.rotation_degrees = Vector3(-55.0, 0.0, 42.0)
		ring2.set_meta(&"vfx_secondary", true)
		ring2.visible = not GraphicsSettings.low_quality
		node.add_child(ring2)
	return node


func _make_wireframe_dome(radius: float, c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "SophonWireframeDome"
	# 地面边界环（清晰、不挡预警）
	root.add_child(_make_torus(radius - 0.10, radius, Color(c1.r, c1.g, c1.b, 0.72), Vector3(0.0, 0.05, 0.0)))
	# 极淡半球壳（alpha ≤ 0.13 绝不遮挡敌弹和地面红圈）
	var shell := MeshInstance3D.new()
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 1.45
	sph.is_hemisphere = true
	sph.radial_segments = 14 if GraphicsSettings.low_quality else 20
	sph.rings = 6 if GraphicsSettings.low_quality else 10
	shell.mesh = sph
	var smat := _unshaded_mat(Color(c1.r, c1.g, c1.b, 0.11 if GraphicsSettings.low_quality else 0.14), true)
	shell.material_override = smat
	shell.set_meta(&"vfx_secondary", true)
	shell.visible = not GraphicsSettings.low_quality
	root.add_child(shell)
	# 几何骨架肋条（低画质 100% 保留，一眼认出智子盲区）
	var ribs := 4 if GraphicsSettings.low_quality else 6
	for i in ribs:
		var rib := _make_torus(radius - 0.05, radius, Color(c2.r, c2.g, c2.b, 0.42 if is_upgraded else 0.30), Vector3(0.0, 0.1, 0.0))
		rib.rotation_degrees = Vector3(90.0, float(i) * (180.0 / float(ribs)), 0.0)
		root.add_child(rib)
	if is_upgraded:
		root.add_child(_make_hex_ring(radius * 0.72, 0.07, Color(c2.r, c2.g, c2.b, 0.56), Vector3(0.0, 0.09, 0.0)))
	return root


func _make_black_hole(radius: float, c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "GravityEventHorizon"
	# 暗核球体
	root.add_child(_make_sphere(clampf(radius * 0.16, 0.32, 0.85), Color(0.06, 0.02, 0.12, 0.90), Vector3(0.0, 0.85, 0.0)))
	# 倾斜亮紫吸积盘
	var disk := _make_torus(radius * 0.24, radius * 0.46, Color(c2.r, c2.g, c2.b, 0.68), Vector3(0.0, 0.85, 0.0))
	disk.rotation_degrees = Vector3(22.0, 0.0, 14.0)
	root.add_child(disk)
	# 地面吸积外圈（空心环不遮红圈）
	root.add_child(_make_torus(radius - 0.14, radius, Color(c1.r, c1.g, c1.b, 0.64), Vector3(0.0, 0.06, 0.0)))
	if is_upgraded:
		var outer := _make_torus(radius * 0.64, radius * 0.70, Color(c2.r, c2.g, c2.b, 0.46), Vector3(0.0, 0.12, 0.0))
		outer.set_meta(&"vfx_secondary", true)
		outer.visible = not GraphicsSettings.low_quality
		root.add_child(outer)
	return root


func _make_droplet_beacon(radius: float, c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var root := Node3D.new()
	root.add_child(_make_diamond(0.32 if is_upgraded else 0.25, Color(c1.r, c1.g, c1.b, 0.80), Vector3(0.0, 0.92, 0.0)))
	root.add_child(_make_cylinder(0.04, 0.08, 0.85, Color(c2.r, c2.g, c2.b, 0.55), Vector3(0.0, 0.45, 0.0)))
	root.add_child(_make_torus(radius - 0.06, radius, Color(c2.r, c2.g, c2.b, 0.36), Vector3(0.0, 0.04, 0.0)))
	return root


func _make_droplet_star_formation(radius: float, c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var root := Node3D.new()
	var count := int(Catalog.skill_row("droplet_resonance").ultimate.base.count)
	for i in count:
		var ang := TAU * float(i) / count
		var cone := MeshInstance3D.new()
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.03
		cyl.bottom_radius = 0.24 if is_upgraded else 0.18
		cyl.height = 0.88 if is_upgraded else 0.68
		cone.mesh = cyl
		cone.material_override = _unshaded_mat(Color(c1.r, c1.g, c1.b, 0.80))
		cone.position = Vector3(cos(ang) * (radius * 0.65), 0.9, sin(ang) * (radius * 0.65))
		cone.rotation_degrees = Vector3(90.0, -rad_to_deg(ang), 0.0)
		root.add_child(cone)
	root.add_child(_make_torus(radius - 0.08, radius, Color(c2.r, c2.g, c2.b, 0.42), Vector3(0.0, 0.06, 0.0)))
	return root


func _make_heavy_sentry_unit(c1: Color, c2: Color, scale_mult: float) -> Node3D:
	var unit := Node3D.new()
	unit.add_child(_make_box(Vector3(0.42, 0.22, 0.52) * scale_mult, Color(c2.r, c2.g, c2.b, 0.78)))
	unit.add_child(_make_torus(0.34 * scale_mult, 0.42 * scale_mult, Color(c1.r, c1.g, c1.b, 0.74), Vector3.ZERO))
	unit.add_child(_make_sphere(0.14 * scale_mult, Color(c1.r, c1.g, c1.b, 0.80), Vector3(0.0, 0.16 * scale_mult, 0.0)))
	return unit


func _make_dimensional_canvas(radius: float, c1: Color, c2: Color, is_upgraded: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "DimensionalFoilCanvas"
	# 复用项目空间网格着色器（控制低 alpha，低画质自动隐藏整片填充盘以最大化保留红圈预警与降低 DC）
	var plane := MeshInstance3D.new()
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 2.0, radius * 2.0)
	plane.mesh = pm
	var smat := ShaderMaterial.new()
	smat.shader = BLOCKADE_GRID_SHADER
	smat.set_shader_parameter(&"grid_color", Color(c1.r, c1.g, c1.b, 0.28 if is_upgraded else 0.22))
	smat.set_shader_parameter(&"slow_intensity", 0.68 if is_upgraded else 0.46)
	smat.set_shader_parameter(&"grid_density", clampf(radius * 1.4, 5.0, 10.0))
	plane.material_override = smat
	plane.position = Vector3(0.0, 0.015, 0.0)
	plane.set_meta(&"vfx_secondary", true)
	plane.visible = not GraphicsSettings.low_quality
	root.add_child(plane)
	# 二维星图外方框 + 内菱框 + 十字经纬线（低画质 100% 保留，锐利清晰绝不遮挡红圈）
	root.add_child(_make_square_frame(radius * 1.42, 0.10, Color(c2.r, c2.g, c2.b, 0.78), Vector3(0.0, 0.03, 0.0)))
	var diag := _make_square_frame(radius * 1.42, 0.07, Color(c1.r, c1.g, c1.b, 0.60), Vector3(0.0, 0.04, 0.0))
	diag.rotation_degrees.y = 45.0
	root.add_child(diag)
	root.add_child(_make_box(Vector3(radius * 1.9, 0.03, 0.05), Color(c1.r, c1.g, c1.b, 0.42), Vector3(0.0, 0.035, 0.0)))
	root.add_child(_make_box(Vector3(0.05, 0.03, radius * 1.9), Color(c1.r, c1.g, c1.b, 0.42), Vector3(0.0, 0.035, 0.0)))
	return root


func _make_cross_slash(c1: Color, c2: Color, width: float) -> Node3D:
	var root := Node3D.new()
	var b1 := _make_box(Vector3(width, 0.06, 0.10), Color(c1.r, c1.g, c1.b, 0.80))
	b1.rotation_degrees.y = 38.0
	var b2 := _make_box(Vector3(width * 0.82, 0.06, 0.09), Color(c2.r, c2.g, c2.b, 0.76))
	b2.rotation_degrees.y = -38.0
	root.add_child(b1)
	root.add_child(b2)
	return root


func _make_hex_ring(radius: float, thickness: float, color: Color, offset: Vector3 = Vector3.ZERO) -> Node3D:
	var root := Node3D.new()
	root.position = offset
	for i in 6:
		var a0 := TAU * float(i) / 6.0
		var a1 := TAU * float(i + 1) / 6.0
		var p0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var mid := (p0 + p1) * 0.5
		var seg := _make_box(Vector3(thickness, thickness, p0.distance_to(p1) * 1.04), color)
		seg.position = mid
		root.add_child(seg)
		seg.look_at_from_position(mid, p1, Vector3.UP)
	return root


func _make_square_frame(side_len: float, thickness: float, color: Color, offset: Vector3 = Vector3.ZERO) -> Node3D:
	var root := Node3D.new()
	root.position = offset
	var half := side_len * 0.5
	root.add_child(_make_box(Vector3(side_len, thickness * 0.6, thickness), color, Vector3(0.0, 0.0, half)))
	root.add_child(_make_box(Vector3(side_len, thickness * 0.6, thickness), color, Vector3(0.0, 0.0, -half)))
	root.add_child(_make_box(Vector3(thickness, thickness * 0.6, side_len), color, Vector3(half, 0.0, 0.0)))
	root.add_child(_make_box(Vector3(thickness, thickness * 0.6, side_len), color, Vector3(-half, 0.0, 0.0)))
	return root


func _make_torus(inner_r: float, outer_r: float, color: Color, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var safe_outer := maxf(outer_r, maxf(inner_r, 0.04) + 0.03)
	var ratio := snappedf(clampf(maxf(inner_r, 0.04) / safe_outer, 0.08, 0.96), 0.02)
	var key := [ratio, GraphicsSettings.low_quality]
	var t: TorusMesh = _torus_cache.get(key)
	if t == null:
		t = TorusMesh.new()
		t.inner_radius = ratio
		t.outer_radius = 1.0
		t.rings = 16 if GraphicsSettings.low_quality else 28
		t.ring_segments = 6 if GraphicsSettings.low_quality else 10
		if _torus_cache.size() < 48:
			_torus_cache[key] = t
	mi.mesh = t
	mi.scale = Vector3.ONE * safe_outer
	mi.material_override = _unshaded_mat(color)
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_box(sz: Vector3, color: Color, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	mi.mesh = _unit_box
	mi.scale = sz
	mi.material_override = _unshaded_mat(color)
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_sphere(radius: float, color: Color, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s: SphereMesh
	if GraphicsSettings.low_quality:
		if _unit_sphere_low == null:
			_unit_sphere_low = SphereMesh.new()
			_unit_sphere_low.radius = 1.0
			_unit_sphere_low.height = 2.0
			_unit_sphere_low.radial_segments = 10
			_unit_sphere_low.rings = 6
		s = _unit_sphere_low
	else:
		if _unit_sphere_high == null:
			_unit_sphere_high = SphereMesh.new()
			_unit_sphere_high.radius = 1.0
			_unit_sphere_high.height = 2.0
			_unit_sphere_high.radial_segments = 16
			_unit_sphere_high.rings = 10
		s = _unit_sphere_high
	mi.mesh = s
	mi.scale = Vector3.ONE * radius
	mi.material_override = _unshaded_mat(color)
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_cylinder(top_r: float, bottom_r: float, height: float, color: Color, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var base_r := maxf(bottom_r, 0.01)
	var ratio := snappedf(clampf(top_r / base_r, 0.0, 2.0), 0.05)
	var key := [ratio, GraphicsSettings.low_quality]
	var c: CylinderMesh = _cyl_cache.get(key)
	if c == null:
		c = CylinderMesh.new()
		c.top_radius = ratio
		c.bottom_radius = 1.0
		c.height = 1.0
		c.radial_segments = 10 if GraphicsSettings.low_quality else 16
		if _cyl_cache.size() < 32:
			_cyl_cache[key] = c
	mi.mesh = c
	mi.scale = Vector3(base_r, height, base_r)
	mi.material_override = _unshaded_mat(color)
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_diamond(radius: float, color: Color, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if _unit_diamond == null:
		_unit_diamond = SphereMesh.new()
		_unit_diamond.radius = 1.0
		_unit_diamond.height = 2.4
		_unit_diamond.radial_segments = 4
		_unit_diamond.rings = 2
	mi.mesh = _unit_diamond
	mi.scale = Vector3.ONE * radius
	mi.material_override = _unshaded_mat(color)
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _unshaded_mat(color: Color, open_shell := false) -> StandardMaterial3D:
	var rgba := Color(color.r, color.g, color.b, minf(color.a, 0.80))
	var key := [rgba, open_shell]
	if _plain_material_cache.has(key):
		return _plain_material_cache[key]
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = rgba
	if open_shell:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if _plain_material_cache.size() < 128:
		_plain_material_cache[key] = mat
	return mat


func _safe_look_at(node: Node3D, world_target: Vector3) -> void:
	if not node.is_inside_tree():
		return
	var diff := world_target - node.global_position
	if diff.length_squared() < 0.0001:
		return
	var up := Vector3.FORWARD if absf(diff.normalized().dot(Vector3.UP)) > 0.96 else Vector3.UP
	node.look_at(world_target, up)


func _vec3(d: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var v: Variant = d.get(key, fallback)
	return v as Vector3 if v is Vector3 else fallback


func _flat_dir(d: Vector3) -> Vector3:
	var f := Vector3(d.x, 0.0, d.z)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


func _targets_from_payload(payload: Dictionary, primary_target: Vector3, dir: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var raw: Variant = payload.get("targets", [])
	if raw is Array:
		for item in raw:
			if item is Vector3:
				out.append(item)
	if out.is_empty():
		out.append(primary_target)
		var side := Vector3(-dir.z, 0.0, dir.x)
		out.append(primary_target + side * 2.6 - dir * 0.8)
		out.append(primary_target - side * 2.6 - dir * 0.8)
	return out
