import os
import bpy

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "models"))
os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, color, metallic=0.25, roughness=0.45, emission=None):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if emission and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = 1.6
    return mat


def add_box(name, size, loc, mat, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (size[0], size[1], size[2])
    bpy.ops.object.transform_apply(scale=True)
    obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
    return obj


def export_glb(filename, animation_mode="ACTIONS"):
    path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_animations=True,
        export_animation_mode=animation_mode,
    )
    print("EXPORTED", path)


def bind_part(mesh, armature, bone_name):
    group = mesh.vertex_groups.new(name=bone_name)
    group.add(list(range(len(mesh.data.vertices))), 1.0, "REPLACE")
    modifier = mesh.modifiers.new(name="Pioneer Skin", type="ARMATURE")
    modifier.object = armature


def build_pioneer_actions(armature):
    clips = {
        "idle": [
            (1, (0.00, 0.00, 0.00, 0.00, 0.00)),
            (20, (0.04, -0.05, -0.05, 0.00, 0.00)),
            (40, (0.00, 0.00, 0.00, 0.00, 0.00)),
        ],
        "move": [
            (1, (0.12, -0.32, 0.32, 0.38, -0.38)),
            (11, (0.10, 0.32, -0.32, -0.38, 0.38)),
            (21, (0.12, -0.32, 0.32, 0.38, -0.38)),
        ],
        "dash": [
            (1, (0.02, 0.00, 0.00, 0.00, 0.00)),
            (4, (0.43, -0.18, -0.12, 0.35, -0.20)),
            (8, (0.12, 0.00, 0.00, 0.08, -0.08)),
        ],
    }
    animation = armature.animation_data_create()
    animation.use_nla = False
    bones = [armature.pose.bones[name] for name in ("Torso", "ArmR", "ArmL", "LegR", "LegL")]
    for name, frames in clips.items():
        for frame, angles in frames:
            for bone, angle in zip(bones, angles):
                bone.rotation_mode = "XYZ"
                bone.rotation_euler = (angle, 0.0, 0.0)
                bone.keyframe_insert(data_path="rotation_euler", frame=frame)
        action = animation.action
        action.name = name
        animation.action = None
        track = animation.nla_tracks.new()
        track.name = name
        track.strips.new(name, 1, action)
    animation.use_nla = True


def build_pioneer():
    clear_scene()
    bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
    arm_obj = bpy.context.active_object
    arm_obj.name = "Pioneer"
    arm = arm_obj.data
    eb = arm.edit_bones
    eb[0].name = "Root"
    eb[0].head = (0, 0, 0)
    eb[0].tail = (0, 0, 0.25)

    def add_bone(name, parent_name, head, tail):
        b = eb.new(name)
        b.parent = eb[parent_name]
        b.head = head
        b.tail = tail
        return b

    add_bone("Pelvis", "Root", (0, 0, 0.68), (0, 0, 0.90))
    add_bone("Torso", "Pelvis", (0, 0, 0.94), (0, 0, 1.30))
    add_bone("Head", "Torso", (0, 0, 1.32), (0, 0, 1.60))
    add_bone("ArmR", "Torso", (0.28, 0, 1.18), (0.28, -0.35, 1.05))
    add_bone("ArmL", "Torso", (-0.28, 0, 1.18), (-0.28, -0.25, 1.02))
    add_bone("LegR", "Pelvis", (0.14, 0, 0.64), (0.14, 0, 0.05))
    add_bone("LegL", "Pelvis", (-0.14, 0, 0.64), (-0.14, 0, 0.05))
    bpy.ops.object.mode_set(mode="OBJECT")

    suit_mat = make_mat("SuitMat", (0.18, 0.68, 0.92), 0.35, 0.38)
    visor_mat = make_mat("VisorMat", (0.35, 0.95, 1.0), 0.1, 0.2, (0.35, 0.95, 1.0))
    gun_mat = make_mat("GunMat", (0.88, 0.92, 0.98), 0.6, 0.28)
    parts = [
        ("TorsoMesh", "Torso", (0.48, 0.32, 0.44), (0, 0, 1.10), suit_mat),
        ("HelmetMesh", "Head", (0.32, 0.32, 0.30), (0, 0, 1.46), suit_mat),
        ("VisorMesh", "Head", (0.26, 0.06, 0.12), (0, -0.15, 1.47), visor_mat),
        ("BarrelMesh", "ArmR", (0.16, 0.58, 0.14), (0.28, -0.45, 1.02), gun_mat),
        ("ArmRightMesh", "ArmR", (0.15, 0.17, 0.39), (0.28, -0.10, 1.01), suit_mat),
        ("ArmLeftMesh", "ArmL", (0.15, 0.17, 0.39), (-0.28, -0.08, 1.01), suit_mat),
        ("LegRightMesh", "LegR", (0.17, 0.22, 0.60), (0.14, 0, 0.33), suit_mat),
        ("LegLeftMesh", "LegL", (0.17, 0.22, 0.60), (-0.14, 0, 0.33), suit_mat),
    ]
    for name, bone_name, size, location, mat in parts:
        mesh = add_box(name, size, location, mat, arm_obj)
        bind_part(mesh, arm_obj, bone_name)

    build_pioneer_actions(arm_obj)
    export_glb("pioneer_rigged.glb", animation_mode="NLA_TRACKS")


def build_decks():
    clear_scene()
    floor_mat = make_mat("DeckMat", (0.09, 0.12, 0.19), 0.4, 0.55)
    trim_mat = make_mat("TrimMat", (0.22, 0.82, 1.0), 0.2, 0.25, (0.22, 0.82, 1.0))
    add_box("ArenaBase", (27.0, 27.0, 0.30), (0, 0, -0.15), floor_mat)
    for sx in (-13.3, 13.3):
        for sy in (-13.3, 13.3):
            add_box(f"Pylon_{sx}_{sy}", (0.6, 0.6, 1.2), (sx, sy, 0.6), trim_mat)
    export_glb("arena_deck.glb")

    clear_scene()
    pfloor_mat = make_mat("PuzzleDeckMat", (0.08, 0.14, 0.24), 0.35, 0.50)
    ptrim_mat = make_mat("PuzzleTrimMat", (0.25, 0.90, 1.0), 0.2, 0.25, (0.25, 0.90, 1.0))
    add_box("PuzzleBase", (20.0, 20.0, 0.28), (0, 0, -0.14), pfloor_mat)
    for sx in (-9.7, 9.7):
        for sy in (-9.7, 9.7):
            add_box(f"PPylon_{sx}_{sy}", (0.5, 0.5, 1.1), (sx, sy, 0.55), ptrim_mat)
    export_glb("puzzle_deck.glb")


def build_units_and_props():
    specs = [
        ("enemy_rusher.glb", (1.0, 0.48, 0.16), (0.85, 0.85, 1.10)),
        ("enemy_sentinel.glb", (0.92, 0.34, 0.22), (0.95, 0.95, 1.32)),
        ("enemy_interceptor.glb", (0.20, 0.92, 0.88), (0.72, 1.05, 0.92)),
        ("enemy_warden.glb", (0.34, 0.50, 0.96), (1.35, 1.35, 1.45)),
        ("enemy_artillery.glb", (0.92, 0.24, 0.78), (0.95, 0.95, 1.70)),
        ("enemy_elite.glb", (0.96, 0.74, 0.16), (1.18, 1.18, 1.55)),
        ("boss_shelter_guardian.glb", (0.88, 0.18, 0.32), (1.90, 1.90, 2.15)),
        ("boss_broadcast_warden.glb", (0.56, 0.24, 0.95), (1.70, 1.70, 2.35)),
        ("boss_deadline_sentinel.glb", (0.98, 0.14, 0.48), (2.05, 2.05, 2.25)),
        ("prop_curvature_sample.glb", (0.20, 1.00, 0.85), (0.72, 0.72, 0.72)),
        ("prop_phase_beacon.glb", (1.00, 0.65, 0.20), (1.00, 1.00, 1.65)),
    ]
    for fname, col, size in specs:
        clear_scene()
        mat = make_mat(fname + "_Mat", col, 0.35, 0.35, col)
        add_box("Body", size, (0, 0, size[2] * 0.5), mat)
        export_glb(fname)


if __name__ == "__main__":
    build_pioneer()
    build_decks()
    build_units_and_props()
