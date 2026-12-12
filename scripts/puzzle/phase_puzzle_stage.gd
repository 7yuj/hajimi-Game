extends Node3D
## 10 秒场地轻解谜：轨道相位校准（进入交互区开始计时，锁定 3 座信标即通关，支持 0 秒重置与跳过）。

signal puzzle_completed
signal puzzle_skipped
signal timer_updated(elapsed: float, limit: float, locked_count: int, total_count: int)

const PlayerScene := preload("res://scenes/player/player_3d.tscn")
const ModelLoader := preload("res://scripts/systems/model_loader.gd")
const TRIGGER_RADIUS := 6.5
const TIME_LIMIT := 10.0


class PhaseBeacon extends Node3D:
	var hit_radius: float = 0.9
	var beacon_index: int = 0
	var stage: Node = null

	func take_damage(_amount: float, _impulse: Vector3 = Vector3.ZERO, _by_hazard: bool = false, _is_crit: bool = false) -> void:
		if stage != null and stage.has_method("lock_beacon"):
			stage.lock_beacon(beacon_index)

var headless_mode: bool = false
var mods: Dictionary = {}

var camera: Camera3D
var player: CharacterBody3D

var timer_active: bool = false
var elapsed: float = 0.0
var completed: bool = false
var beacons: Array[Dictionary] = []


func setup_puzzle(p_mods: Dictionary, p_headless: bool = false) -> void:
	mods = p_mods
	headless_mode = p_headless
	_build_environment()
	_spawn_player()
	_spawn_beacons()


func _build_environment() -> void:
	if camera != null:
		return
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	add_child(light)

	camera = Camera3D.new()
	camera.position = Vector3(0.0, 12.5, 11.0)
	camera.rotation_degrees = Vector3(-54.0, 0.0, 0.0)
	camera.fov = 50.0
	add_child(camera)

	var deck: Node3D = ModelLoader.instantiate_glb("res://assets/models/puzzle_deck.glb")
	if deck != null:
		add_child(deck)
	else:
		var floor_mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(20.0, 20.0)
		floor_mesh.mesh = plane
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.09, 0.14, 0.22, 1.0)
		floor_mesh.material_override = fmat
		add_child(floor_mesh)

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = TRIGGER_RADIUS - 0.1
	torus.outer_radius = TRIGGER_RADIUS
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.03, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(0.25, 0.85, 1.0, 0.75)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	add_child(ring)


func _spawn_player() -> void:
	player = PlayerScene.instantiate()
	add_child(player)
	player.global_position = Vector3(0.0, 0.0, 7.8)
	player.arena_half = 9.2
	player.apply_run_modifiers(mods, self, camera)


func _spawn_beacons() -> void:
	var offsets := [Vector3(-4.0, 0.0, -2.5), Vector3(0.0, 0.0, -4.5), Vector3(4.0, 0.0, -2.5)]
	for i in offsets.size():
		var root := PhaseBeacon.new()
		root.beacon_index = i
		root.stage = self
		root.position = offsets[i]
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.65, 0.2, 1.0)
		var beacon_glb: Node3D = ModelLoader.instantiate_glb("res://assets/models/prop_phase_beacon.glb")
		if beacon_glb != null:
			root.add_child(beacon_glb)
		else:
			var mesh := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.5
			cyl.bottom_radius = 0.65
			cyl.height = 1.6
			mesh.mesh = cyl
			mesh.position = Vector3(0.0, 0.8, 0.0)
			mesh.material_override = mat
			root.add_child(mesh)

		var lbl := Label3D.new()
		lbl.position = Vector3(0.0, 2.0, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 34
		lbl.text = "相位信标 %d [按E/射击锁定]" % (i + 1)
		root.add_child(lbl)

		add_child(root)
		beacons.append({"node": root, "mat": mat, "label": lbl, "locked": false, "hit_radius": 0.9})


func get_living_enemies() -> Array[Node3D]:
	# 让玩家武器弹道可直接命中信标
	var list: Array[Node3D] = []
	for b in beacons:
		if not bool(b["locked"]):
			list.append(b["node"])
	return list


func _physics_process(delta: float) -> void:
	if completed:
		return

	if is_instance_valid(player):
		var dist_center := Vector2(player.global_position.x, player.global_position.z).length()
		if not timer_active and dist_center <= TRIGGER_RADIUS:
			timer_active = true
			elapsed = 0.0

		var interact_pressed := InputRouter.consume_buffered(&"interact")
		for i in beacons.size():
			var b: Dictionary = beacons[i]
			if bool(b["locked"]):
				continue
			var bnode: Node3D = b["node"]
			var d := Vector2(player.global_position.x - bnode.global_position.x, player.global_position.z - bnode.global_position.z).length()
			if d <= 2.3 and interact_pressed:
				lock_beacon(i)

	if timer_active:
		elapsed += delta
		timer_updated.emit(elapsed, TIME_LIMIT, _locked_count(), beacons.size())
		if elapsed > TIME_LIMIT:
			reset_puzzle()


func lock_beacon(index: int) -> void:
	if completed or index < 0 or index >= beacons.size():
		return
	var b: Dictionary = beacons[index]
	if bool(b["locked"]):
		return
	if not timer_active:
		timer_active = true
		elapsed = 0.0
	b["locked"] = true
	var mat: StandardMaterial3D = b["mat"]
	mat.albedo_color = Color(0.22, 0.96, 0.55, 1.0)
	var lock_overlay := StandardMaterial3D.new()
	lock_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lock_overlay.albedo_color = Color(0.22, 0.96, 0.55, 0.55)
	lock_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ModelLoader.apply_material_overlay(b["node"], lock_overlay)
	var lbl: Label3D = b["label"]
	lbl.text = "相位已锁定 ✓"
	var locked := _locked_count()
	timer_updated.emit(elapsed, TIME_LIMIT, locked, beacons.size())
	if locked >= beacons.size():
		completed = true
		puzzle_completed.emit()


func _locked_count() -> int:
	var c := 0
	for b in beacons:
		if bool(b["locked"]):
			c += 1
	return c


func reset_puzzle() -> void:
	if completed:
		return
	timer_active = false
	elapsed = 0.0
	for i in beacons.size():
		var b: Dictionary = beacons[i]
		b["locked"] = false
		var mat: StandardMaterial3D = b["mat"]
		mat.albedo_color = Color(1.0, 0.65, 0.2, 1.0)
		ModelLoader.apply_material_overlay(b["node"], null)
		var lbl: Label3D = b["label"]
		lbl.text = "相位信标 %d [按E/射击锁定]" % (i + 1)
	timer_updated.emit(0.0, TIME_LIMIT, 0, beacons.size())


func skip_puzzle() -> void:
	puzzle_skipped.emit()
