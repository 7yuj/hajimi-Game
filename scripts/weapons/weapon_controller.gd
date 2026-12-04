extends Node3D
## 武器控制器：绑定 RunContent 的 WeaponDefinition，支持脉冲突击与引力坍缩、弹匣装填与冲刺取消后摇。

signal ammo_changed(current: int, max_ammo: int, is_reloading: bool, reload_progress: float)
signal fired(weapon_id: String, aim_dir: Vector3)

const ProjectileScene := preload("res://scenes/weapons/projectile_3d.tscn")

var weapon_id: String = "pulse_assault"
var fire_mode: String = "automatic"
var base_damage: float = 12.0
var shots_per_second: float = 7.5
var max_ammo: int = 24
var current_ammo: int = 24
var reload_duration: float = 1.25
var pull_radius: float = 4.0
var damage_mult: float = 1.0
var crit_chance: float = 0.08
var chain_ratio: float = 0.0
var echo_ratio: float = 0.0

var fire_cooldown: float = 0.0
var post_fire_recovery: float = 0.0
var is_reloading: bool = false
var reload_elapsed: float = 0.0

var arena: Node = null


func configure(mods: Dictionary, arena_node: Node) -> void:
	arena = arena_node
	weapon_id = String(mods.get("weapon_id", "pulse_assault"))
	var wdef: Resource = mods.get("weapon_def", null)
	if wdef != null:
		fire_mode = String(wdef.get("fire_mode"))
		base_damage = float(wdef.get("damage"))
		shots_per_second = float(wdef.get("shots_per_second"))
		max_ammo = int(wdef.get("magazine_size"))
		reload_duration = float(wdef.get("reload_seconds"))
		pull_radius = float(wdef.get("pull_radius"))
	damage_mult = float(mods.get("damage_mult", 1.0))
	crit_chance = float(mods.get("crit_chance", 0.08))
	chain_ratio = float(mods.get("chain_ratio", 0.0))
	echo_ratio = float(mods.get("echo_ratio", 0.0))
	current_ammo = max_ammo
	is_reloading = false
	reload_elapsed = 0.0
	fire_cooldown = 0.0
	post_fire_recovery = 0.0
	ammo_changed.emit(current_ammo, max_ammo, is_reloading, 0.0)


func _physics_process(delta: float) -> void:
	if fire_cooldown > 0.0:
		fire_cooldown = maxf(fire_cooldown - delta, 0.0)
	if post_fire_recovery > 0.0:
		post_fire_recovery = maxf(post_fire_recovery - delta, 0.0)
	if is_reloading:
		reload_elapsed += delta
		var progress := clampf(reload_elapsed / maxf(reload_duration, 0.05), 0.0, 1.0)
		ammo_changed.emit(current_ammo, max_ammo, true, progress)
		if reload_elapsed >= reload_duration:
			is_reloading = false
			reload_elapsed = 0.0
			current_ammo = max_ammo
			ammo_changed.emit(current_ammo, max_ammo, false, 0.0)


func start_reload() -> void:
	if is_reloading or current_ammo >= max_ammo:
		return
	is_reloading = true
	reload_elapsed = 0.0
	ammo_changed.emit(current_ammo, max_ammo, true, 0.0)


func cancel_recovery_on_dash() -> void:
	# 哈迪斯手感：冲刺立即取消射击后摇
	post_fire_recovery = 0.0


func try_fire(aim_dir: Vector3) -> bool:
	if is_reloading:
		return false
	if current_ammo <= 0:
		start_reload()
		return false
	if fire_cooldown > 0.0:
		return false

	current_ammo -= 1
	fire_cooldown = 1.0 / maxf(shots_per_second, 0.1)
	post_fire_recovery = 0.10 if fire_mode == "automatic" else 0.26
	_spawn_projectile(aim_dir)
	fired.emit(weapon_id, aim_dir)
	ammo_changed.emit(current_ammo, max_ammo, false, 0.0)
	if current_ammo <= 0:
		start_reload()
	return true


func _spawn_projectile(aim_dir: Vector3) -> void:
	var proj := ProjectileScene.instantiate()
	var spawn_parent: Node = arena if arena != null else get_tree().current_scene
	spawn_parent.add_child(proj)
	var dir := Vector3(aim_dir.x, 0.0, aim_dir.z).normalized()
	if dir.length() < 0.01:
		dir = Vector3.FORWARD
	proj.global_position = global_position + dir * 0.75 + Vector3(0.0, 0.65, 0.0)
	proj.setup({
		"mode": "singularity" if fire_mode == "singularity" else "pulse",
		"direction": dir,
		"damage": base_damage * damage_mult,
		"crit_chance": crit_chance,
		"pull_radius": pull_radius,
		"chain_ratio": chain_ratio,
		"echo_ratio": echo_ratio,
		"arena": arena,
	})
