extends Node
## 全局 3D 特效管理器（Autoload）：统一管理战斗反馈、敌人可读性、武器技能、环境氛围、
## token 叠加顿帧、固定档位 Tween 链震屏、粒子预算与伤害数字。

const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")

const FLASH_SHADER := preload("res://assets/shaders/vfx_flash.gdshader")
const OUTLINE_SHADER := preload("res://assets/shaders/vfx_outline.gdshader")
const DISSOLVE_SHADER := preload("res://assets/shaders/vfx_dissolve.gdshader")
const BLOCKADE_GRID_SHADER := preload("res://assets/shaders/vfx_blockade_grid.gdshader")
const DAMAGE_FONT_BASE := preload("res://assets/fonts/hajimi-ui-bold.otf")

# 项目统一特效色板（依据 hajimi-GAME 特效设计V2.md，2026-12-12 定）
const COL_CYAN := Color("#5CE6FF")
const COL_SENTRY_DARK := Color("#3FB8D9")
const COL_SCATTER := Color("#73FAE0")
const COL_MINT := Color("#6BF0B4")
const COL_SNIPER_CORE := Color("#F0F6FF")
const COL_DROPLET := Color("#E0F0FF")
const COL_BLOCKADE := Color("#BFE0FF")
const COL_GRAVITY := Color("#AD47FF")
const COL_GRAVITY_BRIGHT := Color("#D18CFF")
const COL_AMBER := Color("#FF8C4A")
const COL_GOLD := Color("#F2D94D")
const COL_DARK_DOMAIN_RING := Color("#C4478F")
const COL_DARK_DOMAIN_DOME := Color("#8A2F6B")
const COL_FLARE_OUTER := Color("#FF5920")
const COL_FLARE_FILL := Color("#FF8C26")
const COL_DANGER := Color("#FF2E38")
const COL_ENEMY_GLOW := Color("#FF522E")

# 震屏固定档位（2026-12-12 定：轻 6/0.12s，中 12/0.20s，重 18/0.30s）
enum ShakeTier { NONE = 0, LIGHT = 1, MEDIUM = 2, HEAVY = 3 }

const SHAKE_CONFIG := {
	ShakeTier.LIGHT: {"amp": 6.0, "dur": 0.12},
	ShakeTier.MEDIUM: {"amp": 12.0, "dur": 0.20},
	ShakeTier.HEAVY: {"amp": 18.0, "dur": 0.30},
}
const SHAKE_STEP_SECONDS := 0.05
const SHAKE_WORLD_SCALE := 0.025

# 粒子性能预算
const MAX_PARTICLES_HIGH := 300
const MAX_PARTICLES_LOW := 120
const MAX_SINGLE_BURST := 100
const DEFAULT_CLEANUP_DELAY := 1.2
const HIGH_FREQ_THROTTLE_MS := 100
const SfxCache := preload("res://scripts/audio/sfx_synth.gd")

signal stage_bound(stage: Node3D)
signal stage_cleared

var headless_mode: bool = false
var _stage: Node3D = null
var _camera: Camera3D = null
var _vfx_root: Node3D = null
var _damage_layer: CanvasLayer = null
var _damage_root: Control = null
var _damage_font: FontVariation = null

var _overlay_mat: ShaderMaterial = null
var _outline_mat: ShaderMaterial = null
var _dissolve_mat: ShaderMaterial = null
var _contact_shadow_mat: StandardMaterial3D = null
var _particle_box_mesh: BoxMesh = null
var _particle_sphere_mesh: SphereMesh = null
var _gradient_cache: Dictionary = {}
var _gradient_tex_cache: Dictionary = {}

# Token 叠加顿帧
var _hit_stop_tokens: Dictionary = {}
var _next_hit_stop_token: int = 0

# 固定档位震屏
var _pending_shake_tier: int = ShakeTier.NONE
var _active_shake_tier: int = ShakeTier.NONE
var _last_applied_shake_tier: int = ShakeTier.NONE
var _shake_tween: Tween = null

# 粒子预算与高频限流（爆发 + 持续型粒子统一计入 300/120 上限，按场景代次隔离回调）
var _stage_generation: int = 0
var _burst_particles: int = 0
var _live_bursts: Array[Dictionary] = []
var _persistent_emitters: Array[Dictionary] = []
var _recent_damage_slots: Array[Dictionary] = []
var _throttle_last_ms: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _compat_materials_warmed := false
var _effect_unit_box: BoxMesh
var _muzzle_shape: SphereMesh
var _beam_pool: Array[Node3D] = []
var _muzzle_pool: Array[MeshInstance3D] = []
var _damage_pool: Array[Label] = []
var _ring_torus_cache: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_init_shared_resources()
	SfxCache.start_cache_warmup()


func _exit_tree() -> void:
	SfxCache.finish_cache_warmup(true)
	clear_all_hit_stops()
	_reset_camera_shake()


func _init_shared_resources() -> void:
	if _overlay_mat != null:
		return
	_effect_unit_box = BoxMesh.new()
	_effect_unit_box.size = Vector3.ONE
	_muzzle_shape = SphereMesh.new()
	_muzzle_shape.radius = 0.16
	_muzzle_shape.height = 0.42
	_muzzle_shape.radial_segments = 8
	_muzzle_shape.rings = 4
	_outline_mat = ShaderMaterial.new()
	_outline_mat.shader = OUTLINE_SHADER

	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = FLASH_SHADER

	_dissolve_mat = ShaderMaterial.new()
	_dissolve_mat.shader = DISSOLVE_SHADER

	_damage_font = FontVariation.new()
	_damage_font.base_font = DAMAGE_FONT_BASE
	_damage_font.opentype_features = {"tnum": 1}

	var shadow_grad := Gradient.new()
	shadow_grad.offsets = PackedFloat32Array([0.0, 0.58, 0.82, 1.0])
	shadow_grad.colors = PackedColorArray([
		Color(0.01, 0.015, 0.03, 0.84),
		Color(0.01, 0.015, 0.03, 0.62),
		Color(0.01, 0.015, 0.03, 0.24),
		Color(0.01, 0.015, 0.03, 0.0),
	])
	var shadow_tex := GradientTexture2D.new()
	shadow_tex.width = 64
	shadow_tex.height = 64
	shadow_tex.fill = GradientTexture2D.FILL_RADIAL
	shadow_tex.fill_from = Vector2(0.5, 0.5)
	shadow_tex.fill_to = Vector2(0.5, 0.0)
	shadow_tex.gradient = shadow_grad

	_contact_shadow_mat = StandardMaterial3D.new()
	_contact_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_contact_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_contact_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_contact_shadow_mat.albedo_texture = shadow_tex
	_contact_shadow_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_contact_shadow_mat.render_priority = -2

	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.vertex_color_use_as_albedo = true
	pmat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)

	_particle_box_mesh = BoxMesh.new()
	_particle_box_mesh.size = Vector3(0.14, 0.14, 0.14)
	_particle_box_mesh.material = pmat

	_particle_sphere_mesh = SphereMesh.new()
	_particle_sphere_mesh.radius = 0.08
	_particle_sphere_mesh.height = 0.16
	_particle_sphere_mesh.radial_segments = 6
	_particle_sphere_mesh.rings = 4
	_particle_sphere_mesh.material = pmat

	_damage_layer = CanvasLayer.new()
	_damage_layer.name = "VfxDamageLayer"
	# 置于 3D 场景之上、UIRoot（默认 layer=1，含 HUD/弹窗）之下，避免伤害数字遮挡界面
	_damage_layer.layer = 0
	add_child(_damage_layer)

	_damage_root = Control.new()
	_damage_root.name = "DamageNumbers"
	_damage_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_layer.add_child(_damage_root)


func bind_stage(stage: Node3D, cam: Camera3D, p_headless: bool = false) -> void:
	clear_stage_vfx()
	_stage_generation += 1
	_stage = stage
	_camera = cam
	headless_mode = p_headless
	if is_instance_valid(_stage):
		_vfx_root = Node3D.new()
		_vfx_root.name = "VfxRoot"
		_stage.add_child(_vfx_root)
		stage_bound.emit(_stage)


func uses_live_compatibility() -> bool:
	return DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() == "gl_compatibility"


func begin_compatibility_warmup(camera: Camera3D, equipment: Array[Node3D]) -> Dictionary:
	if not uses_live_compatibility():
		return {}
	_prewarm_pools()
	# Compatibility compiles shader variants only after BaseMaterial3D::flush_changes()
	# runs at frame end AND an actual draw submits the visible surfaces to GLES3.
	var valid_equipment: Array[Node3D] = []
	var originals: Array[bool] = []
	for node in equipment:
		if is_instance_valid(node):
			valid_equipment.append(node)
			originals.append(node.visible)
			node.visible = true
	var probes: Node3D = null
	var font_probes: Array[Label] = []
	if not _compat_materials_warmed and is_instance_valid(camera):
		probes = Node3D.new()
		probes.name = "CompatWarmup"
		camera.add_child(probes)
		probes.position = Vector3(0.0, 0.0, -7.0)
		var cube := BoxMesh.new()
		cube.size = Vector3(0.30, 0.30, 0.30)
		var plain := StandardMaterial3D.new()
		plain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		plain.albedo_color = Color(0.3, 0.8, 0.9, 0.7)
		var opaque := plain.duplicate() as StandardMaterial3D
		opaque.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		var no_depth := plain.duplicate() as StandardMaterial3D
		no_depth.cull_mode = BaseMaterial3D.CULL_DISABLED
		no_depth.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var grid := ShaderMaterial.new()
		grid.shader = preload("res://assets/shaders/vfx_blockade_grid.gdshader")
		var materials: Array[Material] = [plain, opaque, no_depth, grid, _outline_mat, _overlay_mat, _dissolve_mat, _contact_shadow_mat]
		for i in materials.size():
			var sample := MeshInstance3D.new()
			sample.mesh = cube
			sample.material_override = materials[i]
			sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sample.position = Vector3((i - 3) * 0.45, 0.0, 0.0)
			if materials[i] == _outline_mat:
				sample.set_instance_shader_parameter(&"outline_amount", 1.0)
			elif materials[i] == _overlay_mat:
				sample.set_instance_shader_parameter(&"flash_amount", 0.5)
			probes.add_child(sample)
		var overlay_sample := MeshInstance3D.new()
		overlay_sample.mesh = cube
		overlay_sample.material_override = opaque
		overlay_sample.material_overlay = _overlay_mat
		overlay_sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		overlay_sample.position = Vector3(2.25, 0.0, 0.0)
		overlay_sample.set_instance_shader_parameter(&"flash_amount", 0.5)
		probes.add_child(overlay_sample)
		var particles := MultiMesh.new()
		particles.transform_format = MultiMesh.TRANSFORM_3D
		particles.use_colors = true
		particles.mesh = _particle_box_mesh
		particles.instance_count = 1
		particles.set_instance_transform(0, Transform3D.IDENTITY)
		particles.set_instance_color(0, Color.WHITE)
		var emitter_probe := MultiMeshInstance3D.new()
		emitter_probe.multimesh = particles
		emitter_probe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		emitter_probe.position = Vector3(0, 0.5, 0)
		probes.add_child(emitter_probe)
		for font_size in [24, 32]:
			var label := Label.new()
			label.add_theme_font_override(&"font", _damage_font)
			label.add_theme_font_size_override(&"font_size", font_size)
			label.add_theme_constant_override(&"outline_size", 4 if font_size == 32 else 2)
			label.text = "0123456789"
			_damage_root.add_child(label)
			font_probes.append(label)
	return {
		"equipment": valid_equipment,
		"originals": originals,
		"probes": probes,
		"font_probes": font_probes,
		"mark_warmed": probes != null,
	}


func finish_compatibility_warmup(handle: Dictionary) -> void:
	if handle.is_empty():
		return
	var equipment: Array = handle.get("equipment", [])
	var originals: Array = handle.get("originals", [])
	for i in mini(equipment.size(), originals.size()):
		if is_instance_valid(equipment[i]):
			equipment[i].visible = bool(originals[i])
	for label in handle.get("font_probes", []):
		if is_instance_valid(label):
			label.free()
	var probes: Variant = handle.get("probes", null)
	if probes is Node and is_instance_valid(probes):
		(probes as Node).free()
	if bool(handle.get("mark_warmed", false)):
		_compat_materials_warmed = true


func warm_compatibility(camera: Camera3D, equipment: Array[Node3D]) -> void:
	var handle := begin_compatibility_warmup(camera, equipment)
	if handle.is_empty():
		return
	RenderingServer.force_draw(false)
	finish_compatibility_warmup(handle)


func _prewarm_pools() -> void:
	if headless_mode:
		return
	var parent := _ensure_vfx_root()
	if parent != null:
		while _beam_pool.size() < 20:
			var root := Node3D.new()
			root.add_child(_plain_effect_mesh(_effect_unit_box))
			root.add_child(_plain_effect_mesh(_effect_unit_box))
			root.hide()
			parent.add_child(root)
			_beam_pool.append(root)
		while _muzzle_pool.size() < 10:
			var mesh := _plain_effect_mesh(_muzzle_shape)
			mesh.hide()
			parent.add_child(mesh)
			_muzzle_pool.append(mesh)
	if is_instance_valid(_damage_root):
		while _damage_pool.size() < 16:
			var lbl := Label.new()
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lbl.hide()
			_damage_root.add_child(lbl)
			_damage_pool.append(lbl)


func get_vfx_root() -> Node3D:
	return _ensure_vfx_root()


func clear_stage_vfx() -> void:
	_stage_generation += 1
	clear_all_hit_stops()
	_reset_camera_shake()
	_pending_shake_tier = ShakeTier.NONE
	_active_shake_tier = ShakeTier.NONE
	_last_applied_shake_tier = ShakeTier.NONE
	_burst_particles = 0
	_live_bursts.clear()
	_persistent_emitters.clear()
	_recent_damage_slots.clear()
	_beam_pool.clear()
	_muzzle_pool.clear()
	_damage_pool.clear()
	_throttle_last_ms.clear()
	if is_instance_valid(_damage_root):
		for child in _damage_root.get_children():
			child.queue_free()
	if is_instance_valid(_vfx_root):
		_vfx_root.queue_free()
	_vfx_root = null
	_stage = null
	_camera = null
	stage_cleared.emit()


func _ensure_vfx_root() -> Node3D:
	if is_instance_valid(_vfx_root):
		return _vfx_root
	if is_instance_valid(_stage):
		_vfx_root = Node3D.new()
		_vfx_root.name = "VfxRoot"
		_stage.add_child(_vfx_root)
		return _vfx_root
	return null


# ==============================================================================
# 1. 顿帧（Token 叠加）与固定档位震屏（Tween 链）
# ==============================================================================

func request_hit_stop(duration: float, slow_scale: float) -> int:
	if headless_mode or not is_inside_tree() or duration <= 0.0:
		return 0
	var clamped_scale := clampf(slow_scale, 0.02, 1.0)
	_next_hit_stop_token += 1
	var token := _next_hit_stop_token
	var gen := _stage_generation
	_hit_stop_tokens[token] = clamped_scale
	_recompute_time_scale()
	var timer := get_tree().create_timer(duration, true, false, true)
	timer.timeout.connect(_release_hit_stop.bind(token, gen), CONNECT_ONE_SHOT)
	return token


func _release_hit_stop(token: int, gen: int) -> void:
	if gen != _stage_generation:
		return
	if not _hit_stop_tokens.has(token):
		return
	_hit_stop_tokens.erase(token)
	_recompute_time_scale()


func clear_all_hit_stops() -> void:
	_hit_stop_tokens.clear()
	Engine.time_scale = 1.0


func get_active_hit_stop_count() -> int:
	return _hit_stop_tokens.size()


func _recompute_time_scale() -> void:
	if _hit_stop_tokens.is_empty():
		Engine.time_scale = 1.0
		return
	var min_scale := 1.0
	for val in _hit_stop_tokens.values():
		min_scale = minf(min_scale, float(val))
	Engine.time_scale = min_scale


func request_shake(tier: int) -> void:
	if headless_mode or tier <= ShakeTier.NONE:
		return
	var clamped := clampi(tier, ShakeTier.NONE, ShakeTier.HEAVY)
	var was_none := _pending_shake_tier == ShakeTier.NONE
	if clamped > _pending_shake_tier:
		_pending_shake_tier = clamped
	if was_none and _pending_shake_tier > ShakeTier.NONE:
		call_deferred("_flush_pending_shake")


func get_pending_shake_tier() -> int:
	return _pending_shake_tier


func get_active_shake_tier() -> int:
	return _active_shake_tier


func get_last_applied_shake_tier() -> int:
	return _last_applied_shake_tier


func _flush_pending_shake() -> void:
	if _pending_shake_tier > ShakeTier.NONE:
		var tier := _pending_shake_tier
		_pending_shake_tier = ShakeTier.NONE
		if tier >= _active_shake_tier:
			_start_shake_chain(tier)


func _process(_delta: float) -> void:
	SfxCache.finish_cache_warmup()
	if _pending_shake_tier > ShakeTier.NONE:
		_flush_pending_shake()


func _start_shake_chain(tier: int) -> void:
	if not is_instance_valid(_camera) or not is_inside_tree():
		return
	var cfg: Dictionary = SHAKE_CONFIG.get(tier, {})
	if cfg.is_empty():
		return
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_active_shake_tier = tier
	_last_applied_shake_tier = tier
	var amp_world: float = float(cfg["amp"]) * SHAKE_WORLD_SCALE
	var duration: float = float(cfg["dur"])
	var steps: int = maxi(2, int(round(duration / SHAKE_STEP_SECONDS)))
	var step_dur: float = duration / float(steps)

	_shake_tween = create_tween()
	_shake_tween.set_ignore_time_scale(true)
	for i in range(steps - 1):
		var decay := 1.0 - float(i) / float(steps) * 0.45
		var hx := _rng.randf_range(-1.0, 1.0) * amp_world * decay
		var vy := _rng.randf_range(-1.0, 1.0) * amp_world * 0.78 * decay
		_shake_tween.tween_property(_camera, "h_offset", hx, step_dur).set_trans(Tween.TRANS_SINE)
		_shake_tween.parallel().tween_property(_camera, "v_offset", vy, step_dur).set_trans(Tween.TRANS_SINE)
	_shake_tween.tween_property(_camera, "h_offset", 0.0, step_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_shake_tween.parallel().tween_property(_camera, "v_offset", 0.0, step_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_shake_tween.finished.connect(func():
		_active_shake_tier = ShakeTier.NONE
		if is_instance_valid(_camera):
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0
	)


func _reset_camera_shake() -> void:
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = null
	_active_shake_tier = ShakeTier.NONE
	if is_instance_valid(_camera):
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


# ==============================================================================
# 2. 粒子预算池与三段式颜色衰减
# ==============================================================================

func get_max_particle_budget() -> int:
	return MAX_PARTICLES_LOW if GraphicsSettings.low_quality else MAX_PARTICLES_HIGH


func _prune_live_bursts() -> void:
	var kept: Array[Dictionary] = []
	var total := 0
	for entry in _live_bursts:
		if int(entry["gen"]) != _stage_generation:
			continue
		var inst := instance_from_id(int(entry["id"]))
		if inst != null and is_instance_valid(inst) and not (inst as Node).is_queued_for_deletion():
			kept.append(entry)
			total += int(entry["amount"])
	_live_bursts = kept
	_burst_particles = total


func _prune_persistent_emitters() -> int:
	var kept: Array[Dictionary] = []
	var total := 0
	for entry in _persistent_emitters:
		if int(entry["gen"]) != _stage_generation:
			continue
		var inst := instance_from_id(int(entry["id"]))
		if inst != null and is_instance_valid(inst) and not (inst as Node).is_queued_for_deletion():
			kept.append(entry)
			total += int(entry["allocated"])
	_persistent_emitters = kept
	return total


func get_active_particle_count() -> int:
	_prune_live_bursts()
	return _burst_particles + _prune_persistent_emitters()


func _trim_live_bursts_to_budget(max_burst_budget: int) -> void:
	_prune_live_bursts()
	var cap := maxi(max_burst_budget, 0)
	while _burst_particles > cap and not _live_bursts.is_empty():
		var oldest: Dictionary = _live_bursts.pop_front()
		var amt := int(oldest["amount"])
		_burst_particles = maxi(_burst_particles - amt, 0)
		var inst := instance_from_id(int(oldest["id"]))
		if inst != null and is_instance_valid(inst):
			(inst as Node).queue_free()


func _rebalance_particle_budget() -> void:
	_prune_live_bursts()
	var budget := get_max_particle_budget()
	var kept: Array[Dictionary] = []
	var used_persistent := 0
	for entry in _persistent_emitters:
		if int(entry["gen"]) != _stage_generation:
			continue
		var inst := instance_from_id(int(entry["id"]))
		if inst == null or not is_instance_valid(inst) or (inst as Node).is_queued_for_deletion():
			continue
		var p := inst as CPUParticles3D
		var is_sec := bool(entry["secondary"])
		var desired := 0
		if not (GraphicsSettings.low_quality and is_sec):
			desired = int(entry["low_amount"]) if GraphicsSettings.low_quality else int(entry["high_amount"])
		var alloc := mini(desired, maxi(budget - used_persistent, 0))
		entry["allocated"] = alloc
		used_persistent += alloc
		p.set_meta(&"_vfx_budget_allowed", alloc > 0)
		if alloc > 0:
			if p.amount != alloc:
				p.amount = alloc
			if bool(entry.get("auto_emit", false)):
				p.visible = not headless_mode
				p.emitting = not headless_mode
		else:
			p.emitting = false
			if bool(entry.get("auto_emit", false)):
				p.visible = false
		kept.append(entry)
	_persistent_emitters = kept
	_trim_live_bursts_to_budget(budget - used_persistent)


func refresh_quality_settings() -> void:
	_rebalance_particle_budget()


func register_persistent_particles(node: CPUParticles3D, high_amount: int, low_amount: int,
		secondary: bool = false, auto_emit: bool = false) -> void:
	if node == null or not is_instance_valid(node):
		return
	var entry := {
		"id": node.get_instance_id(),
		"gen": _stage_generation,
		"high_amount": maxi(high_amount, 1),
		"low_amount": maxi(low_amount, 0),
		"secondary": secondary,
		"auto_emit": auto_emit,
		"allocated": 0,
	}
	_persistent_emitters.append(entry)
	node.tree_exited.connect(_rebalance_particle_budget, CONNECT_ONE_SHOT)
	_rebalance_particle_budget()


func can_emit_throttled(throttle_key: String, interval_ms: int = HIGH_FREQ_THROTTLE_MS) -> bool:
	if throttle_key.is_empty():
		return true
	var now_ms := Time.get_ticks_msec()
	var prev_ms := int(_throttle_last_ms.get(throttle_key, -100000))
	if now_ms - prev_ms < interval_ms:
		return false
	_throttle_last_ms[throttle_key] = now_ms
	return true


func _get_three_stage_gradient(color: Color) -> Gradient:
	var key := color.to_html(false)
	if _gradient_cache.has(key):
		return _gradient_cache[key] as Gradient
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([
		Color(color.r, color.g, color.b, 0.80),
		Color(color.r * 0.8, color.g * 0.6, color.b * 0.4, 0.80),
		Color(color.r * 0.3, color.g * 0.3, color.b * 0.3, 0.0),
	])
	_gradient_cache[key] = grad
	return grad


func _get_three_stage_gradient_tex(color: Color) -> GradientTexture1D:
	var key := color.to_html(false)
	if _gradient_tex_cache.has(key):
		return _gradient_tex_cache[key] as GradientTexture1D
	var tex := GradientTexture1D.new()
	tex.gradient = _get_three_stage_gradient(color)
	_gradient_tex_cache[key] = tex
	return tex


func spawn_burst(pos: Vector3, color: Color, count: int, options: Dictionary = {}) -> Node3D:
	if headless_mode or not is_inside_tree():
		return null
	var parent := _ensure_vfx_root()
	if parent == null:
		return null
	var is_secondary: bool = bool(options.get("secondary", false))
	if GraphicsSettings.low_quality and is_secondary:
		return null
	var throttle_key: String = String(options.get("throttle_key", ""))
	if not can_emit_throttled(throttle_key):
		return null

	var requested := mini(maxi(count, 1), MAX_SINGLE_BURST)
	if GraphicsSettings.low_quality:
		requested = maxi(1, int(round(float(requested) * 0.45)))
	var available := get_max_particle_budget() - get_active_particle_count()
	var actual := mini(requested, available)
	if actual <= 0:
		return null

	var lifetime: float = clampf(float(options.get("lifetime", 0.38)), 0.12, 1.6)
	var speed_min: float = float(options.get("speed_min", 2.2))
	var speed_max: float = float(options.get("speed_max", 5.8))
	var scale_min: float = float(options.get("scale_min", 0.55))
	var scale_max: float = float(options.get("scale_max", 1.15))
	var spread: float = float(options.get("spread", 180.0))
	var direction: Vector3 = options.get("direction", Vector3.UP)
	if direction.length_squared() < 0.001:
		direction = Vector3.UP
	direction = direction.normalized()
	var gravity: Vector3 = options.get("gravity", Vector3(0.0, -4.5, 0.0))
	var use_sphere: bool = bool(options.get("sphere", false))
	var draw_mesh: Mesh = _particle_sphere_mesh if use_sphere else _particle_box_mesh
	var cleanup_delay: float = clampf(float(options.get("cleanup", maxf(lifetime + 0.35, 0.65))), 0.5, 2.0)

	var render_method := RenderingServer.get_current_rendering_method()
	var use_cpu: bool = GraphicsSettings.low_quality or DisplayServer.get_name() == "headless" or render_method == "gl_compatibility"
	var node: Node3D
	if use_cpu:
		var cpu := CPUParticles3D.new()
		cpu.amount = actual
		cpu.lifetime = lifetime
		cpu.one_shot = true
		cpu.preprocess = 0.04
		cpu.explosiveness = float(options.get("explosiveness", 0.92))
		cpu.mesh = draw_mesh
		cpu.direction = direction
		cpu.spread = spread
		cpu.gravity = gravity
		cpu.initial_velocity_min = speed_min
		cpu.initial_velocity_max = speed_max
		cpu.scale_amount_min = scale_min
		cpu.scale_amount_max = scale_max
		cpu.color_ramp = _get_three_stage_gradient(color)
		cpu.emitting = true
		node = cpu
	else:
		var gpu := GPUParticles3D.new()
		gpu.amount = actual
		gpu.lifetime = lifetime
		gpu.one_shot = true
		gpu.preprocess = 0.04
		gpu.explosiveness = float(options.get("explosiveness", 0.92))
		gpu.draw_pass_1 = draw_mesh
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = direction
		pmat.spread = spread
		pmat.gravity = gravity
		pmat.initial_velocity_min = speed_min
		pmat.initial_velocity_max = speed_max
		pmat.scale_min = scale_min
		pmat.scale_max = scale_max
		pmat.color_ramp = _get_three_stage_gradient_tex(color)
		gpu.process_material = pmat
		gpu.emitting = true
		node = gpu

	parent.add_child(node)
	node.global_position = pos
	var node_id := node.get_instance_id()
	var gen := _stage_generation
	_burst_particles += actual
	_live_bursts.append({"id": node_id, "amount": actual, "gen": gen})
	get_tree().create_timer(cleanup_delay, false).timeout.connect(func():
		var inst := instance_from_id(node_id)
		if inst != null and is_instance_valid(inst):
			(inst as Node).queue_free()
		if gen != _stage_generation:
			return
		for i in range(_live_bursts.size() - 1, -1, -1):
			if int(_live_bursts[i]["id"]) == node_id:
				_burst_particles = maxi(_burst_particles - int(_live_bursts[i]["amount"]), 0)
				_live_bursts.remove_at(i)
				break
	, CONNECT_ONE_SHOT)
	return node


# ==============================================================================
# 3. 战斗反馈（闪白、描边、溶解、伤害数字、护盾破碎）
# ==============================================================================

func _collect_unit_meshes(root: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	if root == null or not is_instance_valid(root):
		return result
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur.get_meta(&"vfx_ignore", false):
			continue
		if cur is MeshInstance3D:
			result.append(cur as MeshInstance3D)
		for child in cur.get_children():
			stack.append(child)
	return result


func _collect_outline_hulls(root: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	if root == null or not is_instance_valid(root):
		return result
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.get_meta(&"vfx_outline_hull", false):
			result.append(cur as MeshInstance3D)
			continue
		for child in cur.get_children():
			stack.append(child)
	return result


func _ensure_outline_hulls(root: Node) -> Array[MeshInstance3D]:
	var existing := _collect_outline_hulls(root)
	if not existing.is_empty():
		return existing
	_init_shared_resources()
	var hulls: Array[MeshInstance3D] = []
	for mesh in _collect_unit_meshes(root):
		if mesh.mesh == null:
			continue
		var hull := MeshInstance3D.new()
		hull.name = "OutlineHull"
		hull.set_meta(&"vfx_ignore", true)
		hull.set_meta(&"vfx_outline_hull", true)
		hull.mesh = mesh.mesh
		hull.material_override = _outline_mat
		hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hull.visible = false
		var skel_node: Node = mesh.get_node_or_null(mesh.skeleton) if not mesh.skeleton.is_empty() else null
		mesh.add_child(hull)
		if mesh.skin != null and skel_node != null:
			hull.skin = mesh.skin
			hull.skeleton = hull.get_path_to(skel_node)
		hull.set_instance_shader_parameter(&"outline_amount", 0.0)
		hull.set_instance_shader_parameter(&"outline_color", COL_CYAN)
		hull.set_instance_shader_parameter(&"outline_width", 0.04)
		hulls.append(hull)
	return hulls


func attach_unit_shaders(root: Node) -> void:
	_init_shared_resources()
	if not is_instance_valid(root):
		return
	var meshes := _collect_unit_meshes(root)
	root.set_meta(&"_vfx_shader_meshes", meshes)
	for mesh in meshes:
		mesh.set_instance_shader_parameter(&"flash_amount", 0.0)
		mesh.set_instance_shader_parameter(&"flash_color", COL_CYAN)


func flash_unit(root: Node, duration: float, color: Color = COL_CYAN) -> void:
	if root == null or not is_instance_valid(root):
		return
	var meshes: Array[MeshInstance3D] = root.get_meta(&"_vfx_shader_meshes") if root.has_meta(&"_vfx_shader_meshes") else _collect_unit_meshes(root)
	if meshes.is_empty():
		return
	for mesh in meshes:
		if not is_instance_valid(mesh):
			continue
		if mesh.material_overlay != _overlay_mat:
			mesh.material_overlay = _overlay_mat
		mesh.set_instance_shader_parameter(&"flash_color", color)
		mesh.set_instance_shader_parameter(&"flash_amount", 1.0)
	if headless_mode or not is_inside_tree():
		return
	if root.has_meta(&"_vfx_flash_tween"):
		var old_tw: Variant = root.get_meta(&"_vfx_flash_tween")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	var tw := root.create_tween()
	tw.tween_method(func(val: float):
		if not is_instance_valid(root):
			return
		var base_amt: float = float(root.get_meta(&"_vfx_base_flash_amount", 0.0))
		var base_col: Color = root.get_meta(&"_vfx_base_flash_color", color)
		var out_amt: float = maxf(val, base_amt)
		var out_col: Color = base_col.lerp(color, clampf(val, 0.0, 1.0)) if base_amt > 0.0 else color
		for m in meshes:
			if is_instance_valid(m):
				m.set_instance_shader_parameter(&"flash_color", out_col)
				m.set_instance_shader_parameter(&"flash_amount", out_amt)
	, 1.0, 0.0, maxf(duration, 0.04))
	tw.finished.connect(func():
		if not is_instance_valid(root):
			return
		if float(root.get_meta(&"_vfx_base_flash_amount", 0.0)) <= 0.001:
			for m in meshes:
				if is_instance_valid(m) and m.material_overlay == _overlay_mat:
					m.material_overlay = null
	)
	root.set_meta(&"_vfx_flash_tween", tw)


func set_unit_tint_flash(root: Node, amount: float, color: Color) -> void:
	if root == null or not is_instance_valid(root):
		return
	var clamped := clampf(amount, 0.0, 1.0)
	root.set_meta(&"_vfx_base_flash_amount", clamped)
	root.set_meta(&"_vfx_base_flash_color", color)
	if root.has_meta(&"_vfx_flash_tween"):
		var cur_tw: Variant = root.get_meta(&"_vfx_flash_tween")
		if cur_tw is Tween and (cur_tw as Tween).is_valid() and (cur_tw as Tween).is_running():
			return
	var meshes: Array[MeshInstance3D] = root.get_meta(&"_vfx_shader_meshes") if root.has_meta(&"_vfx_shader_meshes") else _collect_unit_meshes(root)
	for mesh in meshes:
		if not is_instance_valid(mesh):
			continue
		if clamped > 0.001:
			if mesh.material_overlay != _overlay_mat:
				mesh.material_overlay = _overlay_mat
			mesh.set_instance_shader_parameter(&"flash_color", color)
			mesh.set_instance_shader_parameter(&"flash_amount", clamped)
		elif mesh.material_overlay == _overlay_mat:
			mesh.set_instance_shader_parameter(&"flash_amount", 0.0)
			mesh.material_overlay = null


func set_unit_outline(root: Node, enabled: bool, color: Color = COL_CYAN, width: float = 0.04) -> void:
	if root == null or not is_instance_valid(root):
		return
	if not enabled:
		for hull in _collect_outline_hulls(root):
			hull.visible = false
			hull.set_instance_shader_parameter(&"outline_amount", 0.0)
		return
	for hull in _ensure_outline_hulls(root):
		hull.visible = true
		hull.set_instance_shader_parameter(&"outline_color", color)
		hull.set_instance_shader_parameter(&"outline_width", width)
		hull.set_instance_shader_parameter(&"outline_amount", 1.0)


func pulse_unit_outline(root: Node, color: Color = COL_AMBER, duration: float = 0.36, keep_enabled: bool = true, rest_color: Color = COL_CYAN) -> void:
	if root == null or not is_instance_valid(root):
		return
	var hulls := _ensure_outline_hulls(root)
	if hulls.is_empty():
		return
	for hull in hulls:
		hull.visible = true
		hull.set_instance_shader_parameter(&"outline_color", color)
		hull.set_instance_shader_parameter(&"outline_amount", 2.0)
	if headless_mode or not is_inside_tree():
		return
	if root.has_meta(&"_vfx_outline_tween"):
		var old_tw: Variant = root.get_meta(&"_vfx_outline_tween")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	var end_amount := 1.0 if keep_enabled else 0.0
	var tw := root.create_tween()
	tw.tween_method(func(val: float):
		for h in hulls:
			if is_instance_valid(h):
				h.set_instance_shader_parameter(&"outline_amount", val)
	, 2.0, end_amount, maxf(duration, 0.08)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.finished.connect(func():
		for h in hulls:
			if is_instance_valid(h):
				h.set_instance_shader_parameter(&"outline_color", rest_color)
				h.set_instance_shader_parameter(&"outline_amount", end_amount)
				h.visible = keep_enabled
	)
	root.set_meta(&"_vfx_outline_tween", tw)


func spawn_damage_number(world_pos: Vector3, amount: float, is_crit: bool = false) -> void:
	if headless_mode or not is_inside_tree() or not is_instance_valid(_camera) or not is_instance_valid(_damage_root):
		return
	if _camera.is_position_behind(world_pos):
		return
	var screen_pos := _camera.unproject_position(world_pos)
	var lbl: Label
	if _damage_pool.is_empty():
		lbl = Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_damage_root.add_child(lbl)
	else:
		lbl = _damage_pool.pop_back()
	lbl.modulate = Color.WHITE
	lbl.visible = true
	lbl.text = "%d" % maxi(1, roundi(amount))
	var font_sz := 32 if is_crit else 24
	lbl.add_theme_font_override(&"font", _damage_font)
	lbl.add_theme_font_size_override(&"font_size", font_sz)
	lbl.add_theme_color_override(&"font_color", COL_AMBER if is_crit else COL_SNIPER_CORE)
	lbl.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	lbl.add_theme_constant_override(&"outline_size", 4 if is_crit else 2)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var measured := _damage_font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_sz)
	var box_w := maxf(measured.x + (16.0 if is_crit else 12.0), 48.0)
	var box_h := maxf(measured.y + 8.0, float(font_sz) + 10.0)
	lbl.custom_minimum_size = Vector2(box_w, box_h)
	lbl.size = Vector2(box_w, box_h)
	lbl.pivot_offset = Vector2(box_w * 0.5, box_h * 0.5)

	var now_ms := Time.get_ticks_msec()
	var fresh_slots: Array[Dictionary] = []
	for slot in _recent_damage_slots:
		if now_ms - int(slot["time_ms"]) <= 380:
			fresh_slots.append(slot)
	_recent_damage_slots = fresh_slots

	var jitter_x := _rng.randf_range(-8.0, 8.0)
	var start_pos := screen_pos + Vector2(jitter_x - box_w * 0.5, -box_h * 0.90)
	var stack_level := 0
	for slot in _recent_damage_slots:
		var sp: Vector2 = slot["pos"]
		var sw: float = float(slot["width"])
		var sh: float = float(slot.get("height", box_h))
		var sep_y := maxf(box_h, sh) * 1.28 + 10.0
		if absf((start_pos.x + box_w * 0.5) - (sp.x + sw * 0.5)) < maxf((box_w + sw) * 0.52, 54.0) and absf(start_pos.y - sp.y) < sep_y:
			stack_level += 1
			start_pos.y -= sep_y
			start_pos.x += (22.0 if stack_level % 2 == 1 else -22.0)
			if stack_level >= 4:
				break

	var vp_size := _damage_root.get_viewport_rect().size
	if vp_size.x > 160.0 and vp_size.y > 180.0:
		# HUD 安全区：起止点均避开顶部 68px 状态栏与底部触控栏，且按实际字宽钳制左右边界
		start_pos.x = clampf(start_pos.x, 16.0, maxf(16.0, vp_size.x - box_w - 16.0))
		start_pos.y = clampf(start_pos.y, 92.0, maxf(92.0, vp_size.y - box_h - 68.0))
	lbl.position = start_pos
	_recent_damage_slots.append({"pos": start_pos, "width": box_w, "height": box_h, "time_ms": now_ms})
	lbl.scale = Vector2(1.28, 1.28) if is_crit else Vector2(1.10, 1.10)

	var end_y := maxf(start_pos.y - 48.0, 68.0)
	var tw := lbl.create_tween()
	tw.tween_property(lbl, "position:y", end_y, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "scale", Vector2.ONE, 0.16 if is_crit else 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.30).set_delay(0.20)
	var generation := _stage_generation
	tw.finished.connect(func():
		if generation != _stage_generation or not is_instance_valid(lbl):
			return
		lbl.hide()
		if _damage_pool.size() < 64:
			_damage_pool.append(lbl)
		else:
			lbl.queue_free()
	)


func spawn_hit_feedback(world_pos: Vector3, is_crit: bool, throttle_key: String = "") -> void:
	if headless_mode:
		return
	if is_crit:
		spawn_burst(world_pos, COL_AMBER, 15, {
			"lifetime": 0.32, "speed_min": 3.0, "speed_max": 7.5,
			"scale_min": 0.65, "scale_max": 1.25,
		})
		request_shake(ShakeTier.LIGHT)
		request_hit_stop(0.12, 0.05)
	else:
		spawn_burst(world_pos, COL_CYAN, 7, {
			"lifetime": 0.24, "speed_min": 2.0, "speed_max": 5.0,
			"scale_min": 0.45, "scale_max": 0.85,
			"throttle_key": throttle_key,
		})


func spawn_shield_break(world_pos: Vector3) -> void:
	if headless_mode:
		return
	spawn_burst(world_pos + Vector3(0.0, 0.75, 0.0), COL_CYAN, 16, {
		"lifetime": 0.42, "speed_min": 3.5, "speed_max": 7.2,
	})
	spawn_ring_wave(world_pos + Vector3(0.0, 0.65, 0.0), 0.35, 2.2, COL_CYAN, 0.28, 0.14)


func spawn_dissolve_corpse(visual_node: Node3D, world_xform: Transform3D, duration: float,
		particle_count: int, shake_tier: int = ShakeTier.LIGHT, hit_stop_dur: float = 0.08,
		hit_stop_scale: float = 0.10, edge_color: Color = COL_CYAN) -> void:
	if headless_mode or not is_inside_tree():
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var center_pos := world_xform.origin + Vector3(0.0, 0.7, 0.0)
	spawn_burst(center_pos, edge_color, particle_count, {
		"lifetime": clampf(duration + 0.15, 0.35, 1.1),
		"speed_min": 2.4, "speed_max": 6.8,
		"scale_min": 0.55, "scale_max": 1.2,
	})
	if shake_tier > ShakeTier.NONE:
		request_shake(shake_tier)
	if hit_stop_dur > 0.0:
		request_hit_stop(hit_stop_dur, hit_stop_scale)

	if visual_node == null or not is_instance_valid(visual_node) or duration <= 0.05:
		return
	if visual_node.has_meta(&"_vfx_flash_tween"):
		var ftw: Variant = visual_node.get_meta(&"_vfx_flash_tween")
		if ftw is Tween and (ftw as Tween).is_valid():
			(ftw as Tween).kill()
	if visual_node.has_meta(&"_vfx_outline_tween"):
		var otw: Variant = visual_node.get_meta(&"_vfx_outline_tween")
		if otw is Tween and (otw as Tween).is_valid():
			(otw as Tween).kill()
	for hull in _collect_outline_hulls(visual_node):
		hull.queue_free()
	if visual_node.get_parent() != null:
		visual_node.get_parent().remove_child(visual_node)
	parent.add_child(visual_node)
	visual_node.global_transform = world_xform

	var meshes := _collect_unit_meshes(visual_node)
	if meshes.is_empty():
		visual_node.queue_free()
		return
	if duration >= 0.55:
		spawn_ring_wave(Vector3(world_xform.origin.x, 0.14, world_xform.origin.z), 0.55, 4.6 if duration >= 1.0 else 2.8, edge_color, minf(duration * 0.55, 0.55), 0.24)
	for mesh in meshes:
		var base_tint := Color(0.24, 0.28, 0.36, 1.0)
		var orig_mat: Material = mesh.get_active_material(0)
		if orig_mat is StandardMaterial3D:
			base_tint = (orig_mat as StandardMaterial3D).albedo_color
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.material_overlay = null
		mesh.material_override = _dissolve_mat
		mesh.set_instance_shader_parameter(&"base_tint", base_tint)
		mesh.set_instance_shader_parameter(&"edge_color", edge_color)
		mesh.set_instance_shader_parameter(&"edge_width", 0.18)
		mesh.set_instance_shader_parameter(&"dissolve_amount", 0.16)

	var tw := visual_node.create_tween()
	# 线性推进溶解（起始 0.16），避免长时长 Boss 1.2s 溶解前段几乎看不到青色裂纹
	tw.tween_method(func(val: float):
		for m in meshes:
			if is_instance_valid(m):
				m.set_instance_shader_parameter(&"dissolve_amount", val)
	, 0.16, 1.04, duration).set_trans(Tween.TRANS_LINEAR)
	tw.finished.connect(func():
		if is_instance_valid(visual_node):
			visual_node.queue_free()
	)


# ==============================================================================
# 4. 敌人可读性辅助（接触阴影）
# ==============================================================================

func create_contact_shadow(radius: float) -> MeshInstance3D:
	_init_shared_resources()
	var shadow := MeshInstance3D.new()
	shadow.name = "ContactShadow"
	shadow.set_meta(&"vfx_ignore", true)
	var plane := PlaneMesh.new()
	var diameter := maxf(radius * 3.2, 1.5)
	plane.size = Vector2(diameter, diameter)
	shadow.mesh = plane
	shadow.material_override = _contact_shadow_mat
	shadow.position = Vector3(0.0, 0.018, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return shadow


# ==============================================================================
# 5. 技能、武器与强化表现
# ==============================================================================

func _safe_up(dir: Vector3) -> Vector3:
	return Vector3.FORWARD if absf(dir.normalized().dot(Vector3.UP)) > 0.96 else Vector3.UP


func spawn_muzzle_flash(pos: Vector3, dir: Vector3, color: Color = COL_CYAN, duration: float = 0.05, scale_mult: float = 1.0) -> void:
	if headless_mode or not is_inside_tree():
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var mesh: MeshInstance3D
	if _muzzle_pool.is_empty():
		mesh = _plain_effect_mesh(_muzzle_shape)
		parent.add_child(mesh)
	else:
		mesh = _muzzle_pool.pop_back()
	var mat := mesh.material_override as StandardMaterial3D
	mat.albedo_color = Color(color.r, color.g, color.b, 0.80)
	mesh.show()
	var fdir := dir.normalized() if dir.length_squared() > 0.001 else Vector3.FORWARD
	mesh.global_position = pos
	mesh.scale = Vector3.ONE * scale_mult
	mesh.look_at(pos + fdir, _safe_up(fdir))
	mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var tw := mesh.create_tween()
	tw.tween_property(mesh, "scale", Vector3(1.5, 1.8, 1.5) * scale_mult, duration)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, duration)
	var generation := _stage_generation
	tw.finished.connect(func():
		if generation != _stage_generation or not is_instance_valid(mesh):
			return
		mesh.hide()
		if _muzzle_pool.size() < 32:
			_muzzle_pool.append(mesh)
		else:
			mesh.queue_free()
	)


func _plain_effect_mesh(shape: Mesh) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material_override = mat
	return mesh


func spawn_beam(from_pos: Vector3, to_pos: Vector3, color: Color = COL_CYAN, width: float = 0.08, duration: float = 0.14) -> void:
	if headless_mode or not is_inside_tree():
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var dist := from_pos.distance_to(to_pos)
	if dist < 0.04:
		return
	var eff_dur: float = duration * (0.65 if GraphicsSettings.low_quality else 1.0)
	var root: Node3D
	if _beam_pool.is_empty():
		root = Node3D.new()
		root.add_child(_plain_effect_mesh(_effect_unit_box))
		root.add_child(_plain_effect_mesh(_effect_unit_box))
		parent.add_child(root)
	else:
		root = _beam_pool.pop_back()
	var core := root.get_child(0) as MeshInstance3D
	var halo := root.get_child(1) as MeshInstance3D
	var mat := core.material_override as StandardMaterial3D
	var hmat := halo.material_override as StandardMaterial3D
	core.scale = Vector3(width, width, dist)
	halo.scale = Vector3(width * 2.1, width * 2.1, dist)
	halo.visible = not GraphicsSettings.low_quality
	mat.albedo_color = Color(color.r, color.g, color.b, minf(color.a, 0.80))
	hmat.albedo_color = Color(color.r, color.g, color.b, 0.28)
	root.show()
	root.global_position = (from_pos + to_pos) * 0.5
	root.look_at(to_pos, _safe_up(to_pos - from_pos))
	var tw := root.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, eff_dur)
	var generation := _stage_generation
	tw.finished.connect(func():
		if generation != _stage_generation or not is_instance_valid(root):
			return
		root.hide()
		if _beam_pool.size() < 80:
			_beam_pool.append(root)
		else:
			root.queue_free()
	)


func spawn_chain_arc(from_pos: Vector3, to_pos: Vector3, color: Color = COL_CYAN, duration: float = 0.16) -> void:
	if headless_mode or not is_inside_tree():
		return
	var dist := from_pos.distance_to(to_pos)
	if dist < 0.08:
		return
	var segs: int = 4 if GraphicsSettings.low_quality else 7
	var forward := (to_pos - from_pos).normalized()
	var side := Vector3(-forward.z, 0.0, forward.x)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	var pts: Array[Vector3] = [from_pos]
	var sign_dir := 1.0
	for i in range(1, segs):
		var t := float(i) / float(segs)
		var mag := _rng.randf_range(0.24, 0.44)
		var jitter := side * (sign_dir * mag) + Vector3(0.0, _rng.randf_range(-0.12, 0.18), 0.0)
		sign_dir *= -1.0
		pts.append(from_pos.lerp(to_pos, t) + jitter)
	pts.append(to_pos)
	for i in range(pts.size() - 1):
		spawn_beam(pts[i], pts[i + 1], color, 0.052, duration)
	# 两端闪点
	spawn_muzzle_flash(from_pos, forward, color, 0.08, 0.85)
	spawn_muzzle_flash(to_pos, -forward, color, 0.09, 1.05)


func spawn_ring_wave(pos: Vector3, start_r: float, end_r: float, color: Color,
		duration: float = 0.28, thickness: float = 0.16, vertical: bool = false,
		axis_dir: Vector3 = Vector3.FORWARD, secondary: bool = false) -> void:
	if headless_mode or not is_inside_tree():
		return
	if GraphicsSettings.low_quality and secondary:
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var mesh := MeshInstance3D.new()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var inner_r := snappedf(maxf(1.0 - thickness, 0.55), 0.02)
	var tkey := [inner_r, GraphicsSettings.low_quality]
	var torus: TorusMesh = _ring_torus_cache.get(tkey)
	if torus == null:
		torus = TorusMesh.new()
		torus.inner_radius = inner_r
		torus.outer_radius = 1.0
		torus.rings = 16 if GraphicsSettings.low_quality else 28
		torus.ring_segments = 8
		if _ring_torus_cache.size() < 32:
			_ring_torus_cache[tkey] = torus
	mesh.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, minf(color.a, 0.80))
	mesh.material_override = mat
	parent.add_child(mesh)
	mesh.global_position = pos
	if vertical:
		var fdir := axis_dir.normalized() if axis_dir.length_squared() > 0.001 else Vector3.FORWARD
		mesh.look_at(pos + fdir, _safe_up(fdir))
		mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var s0 := maxf(start_r, 0.08)
	var s1 := maxf(end_r, 0.12)
	mesh.scale = Vector3(s0, 1.0, s0)
	var tw := mesh.create_tween()
	tw.tween_property(mesh, "scale", Vector3(s1, 1.0, s1), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.finished.connect(func():
		if is_instance_valid(mesh):
			mesh.queue_free()
	)


func spawn_fan_ripple(pos: Vector3, dir: Vector3, spread_deg: float, color: Color = COL_SCATTER, duration: float = 0.14) -> void:
	if headless_mode or not is_inside_tree():
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var fdir := Vector3(dir.x, 0.0, dir.z).normalized()
	if fdir.length_squared() < 0.001:
		fdir = Vector3.FORWARD
	var rays := 3 if GraphicsSettings.low_quality else 5
	var arc := deg_to_rad(spread_deg)
	for i in rays:
		var frac := 0.0 if rays == 1 else float(i) / float(rays - 1) - 0.5
		var rdir := fdir.rotated(Vector3.UP, arc * frac)
		spawn_beam(pos, pos + rdir * 1.45, Color(color.r, color.g, color.b, 0.62), 0.055, duration)


func create_dash_trail(parent: Node3D, color: Color = COL_CYAN, secondary: bool = false) -> Node3D:
	# 持续型特效：统一纳入粒子预算管理，调用方发射前应兼顾 _vfx_budget_allowed
	var trail := CPUParticles3D.new()
	trail.name = "DashTrail"
	trail.set_meta(&"vfx_ignore", true)
	var high_amt := 16 if secondary else 20
	var low_amt := 0 if secondary else 10
	trail.amount = low_amt if (GraphicsSettings.low_quality and low_amt > 0) else high_amt
	trail.lifetime = 0.24
	trail.local_coords = false
	trail.emitting = false
	trail.mesh = _particle_box_mesh
	trail.direction = Vector3(0.0, 0.2, 0.0)
	trail.spread = 35.0
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.3
	trail.initial_velocity_max = 1.2
	trail.scale_amount_min = 0.55
	trail.scale_amount_max = 1.0
	trail.color_ramp = _get_three_stage_gradient(color)
	trail.position = Vector3(0.0, 0.65, 0.0)
	if parent != null and is_instance_valid(parent):
		parent.add_child(trail)
	register_persistent_particles(trail, high_amt, low_amt, secondary, false)
	return trail


func create_blockade_trap_visual(radius: float, slow_ratio: float) -> Node3D:
	_init_shared_resources()
	var root := Node3D.new()
	var grid_mesh := MeshInstance3D.new()
	grid_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := PlaneMesh.new()
	plane.size = Vector2(radius * 2.0, radius * 2.0)
	grid_mesh.mesh = plane
	var smat := ShaderMaterial.new()
	smat.shader = BLOCKADE_GRID_SHADER
	smat.set_shader_parameter(&"grid_color", Color(COL_BLOCKADE.r, COL_BLOCKADE.g, COL_BLOCKADE.b, 0.72))
	smat.set_shader_parameter(&"slow_intensity", clampf(slow_ratio / 0.65, 0.25, 1.0))
	smat.set_shader_parameter(&"grid_density", clampf(radius * 2.6, 4.0, 10.0))
	grid_mesh.material_override = smat
	grid_mesh.position = Vector3(0.0, 0.01, 0.0)
	root.add_child(grid_mesh)

	var ring := MeshInstance3D.new()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(radius - 0.11, 0.2)
	torus.outer_radius = radius
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(COL_BLOCKADE.r, COL_BLOCKADE.g, COL_BLOCKADE.b, 0.78)
	ring.material_override = rmat
	ring.position = Vector3(0.0, 0.02, 0.0)
	root.add_child(ring)
	return root


func spawn_upgrade_flash(pos: Vector3) -> void:
	if headless_mode:
		return
	spawn_ring_wave(pos + Vector3(0.0, 0.15, 0.0), 0.4, 2.8, COL_GOLD, 0.36, 0.18)
	spawn_burst(pos + Vector3(0.0, 0.7, 0.0), COL_GOLD, 18, {
		"lifetime": 0.45, "speed_min": 2.6, "speed_max": 6.0, "gravity": Vector3(0.0, 2.0, 0.0),
	})


# ==============================================================================
# 6. 环境机关与氛围表现
# ==============================================================================

func spawn_vertical_pillar(pos: Vector3, radius: float, height: float, color: Color,
		core_color: Color, duration: float, top_down: bool = false) -> void:
	if headless_mode or not is_inside_tree():
		return
	var parent := _ensure_vfx_root()
	if parent == null:
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = Vector3(pos.x, 0.0, pos.z)

	var outer := MeshInstance3D.new()
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.85
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 14 if GraphicsSettings.low_quality else 24
	outer.mesh = cyl
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	omat.albedo_color = Color(color.r, color.g, color.b, 0.56)
	outer.material_override = omat
	outer.position = Vector3(0.0, height * 0.5, 0.0)
	root.add_child(outer)

	var inner := MeshInstance3D.new()
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var icyl := CylinderMesh.new()
	icyl.top_radius = radius * 0.36
	icyl.bottom_radius = radius * 0.42
	icyl.height = height
	icyl.radial_segments = 10 if GraphicsSettings.low_quality else 16
	inner.mesh = icyl
	var imat := StandardMaterial3D.new()
	imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	imat.albedo_color = Color(core_color.r, core_color.g, core_color.b, 0.80)
	inner.material_override = imat
	inner.position = Vector3(0.0, height * 0.5, 0.0)
	root.add_child(inner)

	var tw := root.create_tween()
	var total_dur := maxf(duration, 0.06)
	var fade_dur := total_dur
	if top_down:
		var drop_dur := clampf(total_dur * 0.35, 0.025, 0.045)
		fade_dur = maxf(total_dur - drop_dur, 0.035)
		root.position.y = height * 0.55
		tw.tween_property(root, "position:y", 0.0, drop_dur).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(root, "scale", Vector3(0.25, 1.15, 0.25), fade_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(omat, "albedo_color:a", 0.0, fade_dur)
	tw.parallel().tween_property(imat, "albedo_color:a", 0.0, fade_dur)
	tw.finished.connect(func():
		if is_instance_valid(root):
			root.queue_free()
	)


func create_dark_domain_particles(radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "DarkDomainMotes"
	p.set_meta(&"vfx_ignore", true)
	p.amount = 28
	p.lifetime = 2.8
	p.preprocess = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = maxf(radius * 0.72, 1.0)
	p.mesh = _particle_sphere_mesh
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 180.0
	p.gravity = Vector3(0.0, 0.08, 0.0)
	p.initial_velocity_min = 0.12
	p.initial_velocity_max = 0.36
	p.scale_amount_min = 1.15
	p.scale_amount_max = 2.0
	p.color_ramp = _get_three_stage_gradient(Color("#F078C8"))
	p.position = Vector3(0.0, 1.35, 0.0)
	p.visible = not GraphicsSettings.low_quality
	p.emitting = not GraphicsSettings.low_quality
	register_persistent_particles(p, 28, 0, true, true)
	return p


func spawn_vortex_suction_motes(pos: Vector3, radius: float, color: Color = COL_GRAVITY_BRIGHT) -> void:
	if headless_mode or GraphicsSettings.low_quality:
		return
	if not can_emit_throttled("vortex_motes", 110):
		return
	var angle := _rng.randf_range(0.0, TAU)
	var edge := pos + Vector3(cos(angle) * radius * 0.85, 0.45, sin(angle) * radius * 0.85)
	var inward := (pos + Vector3(0.0, 0.55, 0.0) - edge).normalized()
	spawn_burst(edge, color, 4, {
		"lifetime": 0.32, "direction": inward, "spread": 22.0,
		"speed_min": 5.0, "speed_max": 8.0, "gravity": Vector3.ZERO,
		"scale_min": 0.45, "scale_max": 0.8, "secondary": true,
	})
