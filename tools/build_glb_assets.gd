extends SceneTree
## 使用 Godot 4.7.2 原生 GLTFDocument 生成全套 14 个标准二进制 .glb 模型到 res://assets/models/。

var _out_dir: String = ""


func _init() -> void:
	_out_dir = ProjectSettings.globalize_path("res://assets/models")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_build_pioneer_rigged()
	_build_arena_deck()
	_build_puzzle_deck()
	_build_enemies_and_bosses()
	_build_props()
	print("GLB_BUILD_DONE: 14 assets in ", _out_dir)
	quit(0)


func _save_glb(root: Node3D, filename: String) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_scene(root, state)
	if err != OK:
		push_error("append_from_scene failed for %s: %s" % [filename, error_string(err)])
	else:
		var path: String = _out_dir.path_join(filename)
		var werr: Error = doc.write_to_filesystem(state, path)
		if werr != OK:
			push_error("write_to_filesystem failed for %s: %s" % [filename, error_string(werr)])
	root.free()


func _make_mat(col: Color, metallic: float = 0.25, roughness: float = 0.45, emission: Color = Color.BLACK, emission_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.metallic = metallic
	mat.roughness = roughness
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	return mat


func _add_mesh_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_mesh_cyl(parent: Node3D, top_r: float, bot_r: float, height: float, pos: Vector3, mat: Material, segs: int = 12, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = top_r
	cyl.bottom_radius = bot_r
	cyl.height = height
	cyl.radial_segments = segs
	mi.mesh = cyl
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _append_skinned_box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color, bone_idx: int) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var v: Array[Vector3] = [
		center + Vector3(-hx, -hy, hz), center + Vector3(hx, -hy, hz), center + Vector3(hx, hy, hz), center + Vector3(-hx, hy, hz),
		center + Vector3(hx, -hy, -hz), center + Vector3(-hx, -hy, -hz), center + Vector3(-hx, hy, -hz), center + Vector3(hx, hy, -hz),
	]
	var faces: Array[Array] = [
		[0, 1, 2, 0, 2, 3],
		[4, 5, 6, 4, 6, 7],
		[5, 0, 3, 5, 3, 6],
		[1, 4, 7, 1, 7, 2],
		[3, 2, 7, 3, 7, 6],
		[5, 4, 1, 5, 1, 0],
	]
	var bones := PackedInt32Array([bone_idx, 0, 0, 0])
	var weights := PackedFloat32Array([1.0, 0.0, 0.0, 0.0])
	for face in faces:
		for idx in face:
			st.set_color(col)
			st.set_bones(bones)
			st.set_weights(weights)
			st.add_vertex(v[idx])


func _build_pioneer_rigged() -> void:
	var root := Node3D.new()
	root.name = "Pioneer"

	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	root.add_child(skel)

	var bone_specs: Array[Array] = [
		["Root", -1, Vector3.ZERO],
		["Pelvis", 0, Vector3(0.0, 0.68, 0.0)],
		["Torso", 1, Vector3(0.0, 0.26, 0.0)],
		["Head", 2, Vector3(0.0, 0.36, 0.0)],
		["ArmR", 2, Vector3(0.28, 0.20, 0.0)],
		["ArmL", 2, Vector3(-0.28, 0.20, 0.0)],
		["LegR", 1, Vector3(0.14, -0.04, 0.0)],
		["LegL", 1, Vector3(-0.14, -0.04, 0.0)],
	]
	for spec in bone_specs:
		var idx: int = skel.add_bone(spec[0])
		skel.set_bone_parent(idx, spec[1])
		skel.set_bone_rest(idx, Transform3D(Basis.IDENTITY, spec[2]))
	skel.reset_bone_poses()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var suit := Color(0.18, 0.72, 0.96, 1.0)
	var armor := Color(0.12, 0.32, 0.56, 1.0)
	var visor := Color(0.45, 0.98, 1.0, 1.0)
	var gun := Color(0.88, 0.92, 0.98, 1.0)

	_append_skinned_box(st, Vector3(0.0, 0.72, 0.0), Vector3(0.38, 0.22, 0.26), armor, 1)
	_append_skinned_box(st, Vector3(0.0, 1.06, 0.0), Vector3(0.46, 0.42, 0.30), suit, 2)
	_append_skinned_box(st, Vector3(0.0, 1.10, 0.20), Vector3(0.28, 0.30, 0.14), armor, 2)
	_append_skinned_box(st, Vector3(0.0, 1.44, 0.0), Vector3(0.30, 0.28, 0.30), suit, 3)
	_append_skinned_box(st, Vector3(0.0, 1.45, -0.15), Vector3(0.24, 0.12, 0.05), visor, 3)
	_append_skinned_box(st, Vector3(0.30, 1.04, -0.12), Vector3(0.14, 0.16, 0.34), suit, 4)
	_append_skinned_box(st, Vector3(0.30, 1.00, -0.46), Vector3(0.14, 0.16, 0.52), gun, 4)
	_append_skinned_box(st, Vector3(-0.30, 1.00, -0.04), Vector3(0.14, 0.32, 0.16), suit, 5)
	_append_skinned_box(st, Vector3(0.14, 0.34, 0.0), Vector3(0.16, 0.64, 0.18), armor, 6)
	_append_skinned_box(st, Vector3(-0.14, 0.34, 0.0), Vector3(0.16, 0.64, 0.18), armor, 7)
	st.generate_normals()

	var suit_mat := StandardMaterial3D.new()
	suit_mat.vertex_color_use_as_albedo = true
	suit_mat.roughness = 0.42
	suit_mat.metallic = 0.28

	var mi := MeshInstance3D.new()
	mi.name = "SuitMesh"
	mi.mesh = st.commit()
	mi.material_override = suit_mat
	root.add_child(mi)
	mi.skeleton = NodePath("../Skeleton3D")
	mi.skin = skel.create_skin_from_rest_transforms()

	var anim_player := AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	root.add_child(anim_player)

	var lib := AnimationLibrary.new()

	var idle := Animation.new()
	idle.length = 1.2
	idle.loop_mode = Animation.LOOP_LINEAR
	var t_pelvis: int = idle.add_track(Animation.TYPE_POSITION_3D)
	idle.track_set_path(t_pelvis, "Skeleton3D:Pelvis")
	idle.position_track_insert_key(t_pelvis, 0.0, Vector3(0.0, 0.68, 0.0))
	idle.position_track_insert_key(t_pelvis, 0.6, Vector3(0.0, 0.72, 0.0))
	idle.position_track_insert_key(t_pelvis, 1.2, Vector3(0.0, 0.68, 0.0))
	lib.add_animation("idle", idle)

	var move := Animation.new()
	move.length = 0.5
	move.loop_mode = Animation.LOOP_LINEAR
	var t_lr: int = move.add_track(Animation.TYPE_ROTATION_3D)
	move.track_set_path(t_lr, "Skeleton3D:LegR")
	move.rotation_track_insert_key(t_lr, 0.0, Quaternion(Vector3.RIGHT, 0.48))
	move.rotation_track_insert_key(t_lr, 0.25, Quaternion(Vector3.RIGHT, -0.48))
	move.rotation_track_insert_key(t_lr, 0.5, Quaternion(Vector3.RIGHT, 0.48))
	var t_ll: int = move.add_track(Animation.TYPE_ROTATION_3D)
	move.track_set_path(t_ll, "Skeleton3D:LegL")
	move.rotation_track_insert_key(t_ll, 0.0, Quaternion(Vector3.RIGHT, -0.48))
	move.rotation_track_insert_key(t_ll, 0.25, Quaternion(Vector3.RIGHT, 0.48))
	move.rotation_track_insert_key(t_ll, 0.5, Quaternion(Vector3.RIGHT, -0.48))
	var t_al: int = move.add_track(Animation.TYPE_ROTATION_3D)
	move.track_set_path(t_al, "Skeleton3D:ArmL")
	move.rotation_track_insert_key(t_al, 0.0, Quaternion(Vector3.RIGHT, 0.35))
	move.rotation_track_insert_key(t_al, 0.25, Quaternion(Vector3.RIGHT, -0.35))
	move.rotation_track_insert_key(t_al, 0.5, Quaternion(Vector3.RIGHT, 0.35))
	lib.add_animation("move", move)

	var dash := Animation.new()
	dash.length = 0.25
	dash.loop_mode = Animation.LOOP_LINEAR
	var t_dt: int = dash.add_track(Animation.TYPE_ROTATION_3D)
	dash.track_set_path(t_dt, "Skeleton3D:Torso")
	dash.rotation_track_insert_key(t_dt, 0.0, Quaternion(Vector3.RIGHT, -0.45))
	dash.rotation_track_insert_key(t_dt, 0.25, Quaternion(Vector3.RIGHT, -0.45))
	var t_dlr: int = dash.add_track(Animation.TYPE_ROTATION_3D)
	dash.track_set_path(t_dlr, "Skeleton3D:LegR")
	dash.rotation_track_insert_key(t_dlr, 0.0, Quaternion(Vector3.RIGHT, -0.55))
	var t_dll: int = dash.add_track(Animation.TYPE_ROTATION_3D)
	dash.track_set_path(t_dll, "Skeleton3D:LegL")
	dash.rotation_track_insert_key(t_dll, 0.0, Quaternion(Vector3.RIGHT, -0.55))
	lib.add_animation("dash", dash)

	anim_player.add_animation_library("", lib)
	_save_glb(root, "pioneer_rigged.glb")


func _build_arena_deck() -> void:
	var root := Node3D.new()
	root.name = "ArenaDeck"
	var base_mat := _make_mat(Color(0.09, 0.12, 0.19), 0.35, 0.58)
	var grid_mat := _make_mat(Color(0.14, 0.22, 0.34), 0.45, 0.40)
	var trim_mat := _make_mat(Color(0.22, 0.82, 1.0), 0.2, 0.25, Color(0.22, 0.82, 1.0), 1.4)
	_add_mesh_box(root, Vector3(27.0, 0.30, 27.0), Vector3(0.0, -0.15, 0.0), base_mat)
	for i in [-9.0, -3.0, 3.0, 9.0]:
		_add_mesh_box(root, Vector3(26.6, 0.02, 0.14), Vector3(0.0, -0.005, i), grid_mat)
		_add_mesh_box(root, Vector3(0.14, 0.02, 26.6), Vector3(i, -0.005, 0.0), grid_mat)
	for sx in [-13.2, 13.2]:
		for sz in [-13.2, 13.2]:
			_add_mesh_box(root, Vector3(0.65, 1.25, 0.65), Vector3(sx, 0.625, sz), trim_mat)
	_save_glb(root, "arena_deck.glb")


func _build_puzzle_deck() -> void:
	var root := Node3D.new()
	root.name = "PuzzleDeck"
	var base_mat := _make_mat(Color(0.08, 0.14, 0.23), 0.35, 0.55)
	var trim_mat := _make_mat(Color(0.25, 0.90, 1.0), 0.2, 0.25, Color(0.25, 0.90, 1.0), 1.3)
	_add_mesh_box(root, Vector3(20.0, 0.28, 20.0), Vector3(0.0, -0.14, 0.0), base_mat)
	for sx in [-9.6, 9.6]:
		for sz in [-9.6, 9.6]:
			_add_mesh_box(root, Vector3(0.55, 1.1, 0.55), Vector3(sx, 0.55, sz), trim_mat)
	_save_glb(root, "puzzle_deck.glb")


func _build_enemies_and_bosses() -> void:
	var r := Node3D.new()
	_add_mesh_box(r, Vector3(0.76, 0.95, 0.84), Vector3(0.0, 0.52, 0.0), _make_mat(Color(1.0, 0.48, 0.18), 0.35, 0.35))
	_add_mesh_box(r, Vector3(0.55, 0.24, 0.35), Vector3(0.0, 0.85, -0.35), _make_mat(Color(1.0, 0.82, 0.25), 0.2, 0.2, Color(1.0, 0.65, 0.15), 1.4))
	_save_glb(r, "enemy_rusher.glb")

	var s := Node3D.new()
	_add_mesh_cyl(s, 0.26, 0.52, 1.30, Vector3(0.0, 0.65, 0.0), _make_mat(Color(0.92, 0.36, 0.24), 0.4, 0.35), 8)
	_add_mesh_box(s, Vector3(0.18, 0.18, 0.65), Vector3(0.0, 0.95, -0.36), _make_mat(Color(1.0, 0.35, 0.22), 0.2, 0.2, Color(1.0, 0.35, 0.22), 1.5))
	_save_glb(s, "enemy_sentinel.glb")

	var ic := Node3D.new()
	_add_mesh_box(ic, Vector3(0.46, 0.40, 1.05), Vector3(0.0, 0.45, 0.0), _make_mat(Color(0.20, 0.92, 0.88), 0.45, 0.25))
	_add_mesh_box(ic, Vector3(1.10, 0.10, 0.42), Vector3(0.0, 0.45, 0.12), _make_mat(Color(0.35, 1.0, 0.95), 0.3, 0.25, Color(0.25, 0.95, 0.9), 1.2))
	_save_glb(ic, "enemy_interceptor.glb")

	var w := Node3D.new()
	_add_mesh_cyl(w, 0.64, 0.72, 1.45, Vector3(0.0, 0.725, 0.0), _make_mat(Color(0.34, 0.50, 0.95), 0.55, 0.32), 6)
	_add_mesh_box(w, Vector3(1.20, 0.85, 0.22), Vector3(0.0, 0.75, -0.58), _make_mat(Color(0.52, 0.76, 1.0), 0.4, 0.25, Color(0.45, 0.72, 1.0), 1.0))
	_save_glb(w, "enemy_warden.glb")

	var a := Node3D.new()
	_add_mesh_cyl(a, 0.34, 0.58, 1.65, Vector3(0.0, 0.825, 0.0), _make_mat(Color(0.90, 0.26, 0.78), 0.45, 0.35), 10)
	_add_mesh_box(a, Vector3(0.26, 0.26, 0.88), Vector3(0.0, 1.38, -0.38), _make_mat(Color(1.0, 0.45, 0.92), 0.2, 0.2, Color(1.0, 0.35, 0.85), 1.5))
	_save_glb(a, "enemy_artillery.glb")

	var el := Node3D.new()
	_add_mesh_box(el, Vector3(1.05, 1.50, 1.05), Vector3(0.0, 0.75, 0.0), _make_mat(Color(0.96, 0.72, 0.16), 0.5, 0.3))
	_add_mesh_box(el, Vector3(1.38, 0.24, 0.38), Vector3(0.0, 1.18, 0.0), _make_mat(Color(1.0, 0.88, 0.35), 0.3, 0.2, Color(1.0, 0.78, 0.2), 1.4))
	_save_glb(el, "enemy_elite.glb")

	var b1 := Node3D.new()
	_add_mesh_box(b1, Vector3(1.65, 2.05, 1.65), Vector3(0.0, 1.025, 0.0), _make_mat(Color(0.88, 0.18, 0.34), 0.5, 0.35))
	for sx in [-1.05, 1.05]:
		_add_mesh_box(b1, Vector3(0.28, 1.45, 1.10), Vector3(sx, 1.0, 0.0), _make_mat(Color(0.98, 0.42, 0.22), 0.4, 0.25, Color(0.98, 0.35, 0.18), 1.3))
	_save_glb(b1, "boss_shelter_guardian.glb")

	var b2 := Node3D.new()
	_add_mesh_cyl(b2, 0.45, 0.95, 2.35, Vector3(0.0, 1.175, 0.0), _make_mat(Color(0.54, 0.24, 0.94), 0.5, 0.3), 8)
	_add_mesh_box(b2, Vector3(2.20, 0.16, 0.16), Vector3(0.0, 1.65, 0.0), _make_mat(Color(0.72, 0.48, 1.0), 0.2, 0.2, Color(0.72, 0.48, 1.0), 1.6), Vector3(0.0, 0.0, 22.0))
	_add_mesh_box(b2, Vector3(2.20, 0.16, 0.16), Vector3(0.0, 1.65, 0.0), _make_mat(Color(0.72, 0.48, 1.0), 0.2, 0.2, Color(0.72, 0.48, 1.0), 1.6), Vector3(0.0, 0.0, -22.0))
	_save_glb(b2, "boss_broadcast_warden.glb")

	var b3 := Node3D.new()
	_add_mesh_box(b3, Vector3(1.45, 1.45, 1.45), Vector3(0.0, 1.35, 0.0), _make_mat(Color(0.96, 0.14, 0.46), 0.55, 0.25, Color(0.96, 0.14, 0.46), 1.2), Vector3(35.0, 45.0, 0.0))
	_add_mesh_cyl(b3, 1.25, 1.35, 0.22, Vector3(0.0, 0.11, 0.0), _make_mat(Color(0.28, 0.12, 0.36), 0.6, 0.35), 12)
	_save_glb(b3, "boss_deadline_sentinel.glb")


func _build_props() -> void:
	var s := Node3D.new()
	_add_mesh_box(s, Vector3(0.55, 0.55, 0.55), Vector3(0.0, 0.55, 0.0), _make_mat(Color(0.22, 1.0, 0.85), 0.2, 0.2, Color(0.22, 1.0, 0.85), 1.6), Vector3(30.0, 45.0, 0.0))
	_save_glb(s, "prop_curvature_sample.glb")

	var b := Node3D.new()
	_add_mesh_cyl(b, 0.44, 0.62, 1.60, Vector3(0.0, 0.80, 0.0), _make_mat(Color(1.0, 0.65, 0.20), 0.35, 0.35), 8)
	_add_mesh_box(b, Vector3(0.72, 0.22, 0.72), Vector3(0.0, 1.65, 0.0), _make_mat(Color(1.0, 0.82, 0.32), 0.2, 0.2, Color(1.0, 0.72, 0.22), 1.3))
	_save_glb(b, "prop_phase_beacon.glb")
