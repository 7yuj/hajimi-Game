extends Node

const Content = preload("res://scripts/resources/mvp/run_content.tres")
const Tech = preload("res://scripts/systems/tech_tree.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")
const Map = preload("res://scripts/systems/star_map.gd")
const Combat = preload("res://scripts/combat/combat_defs.gd")
const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
const BossAI = preload("res://scripts/combat/boss_ai.gd")
const Arena = preload("res://scenes/levels/arena_3d.tscn")
const ModelLoader = preload("res://scripts/systems/model_loader.gd")

var _checks := 0
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_weapons_and_cards()
	_test_weights_and_affixes()
	await _test_v3_loadouts()
	await _test_all_encounters()
	await _test_boss_patterns()
	await _test_peak_threat()
	print("Content headless: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _test_weapons_and_cards() -> void:
	var weapons: Array[String] = []
	var modes := {}
	var card_ids := {}
	var cards_per_branch := {}
	var repeatable_common := 0
	for card in Content.gold_cards:
		_expect(not card.id.is_empty() and not card_ids.has(card.id), "unique card " + card.id)
		_expect(not card.effect_id.is_empty() and card.magnitude > 0.0, "defined card effect " + card.id)
		_expect(card.weapon_id.is_empty() or card.weapon_id in Tech.BRANCHES, "valid branch for " + card.id)
		card_ids[card.id] = card
		cards_per_branch[card.weapon_id] = int(cards_per_branch.get(card.weapon_id, 0)) + 1
		if card.weapon_id.is_empty() and card.max_copies == 0:
			repeatable_common += 1
	_expect(card_ids.size() == 24 and cards_per_branch.get("", 0) == 8, "24 cards, eight universal")
	_expect(repeatable_common == 0, "all V3 cards have a cap")

	for weapon in Content.weapons:
		var id := weapon.id
		weapons.append(id)
		modes[weapon.fire_mode] = true
		_expect(not weapon.mode_parameters.is_empty() and weapon.milestone_bonuses.size() == 4, "weapon mode and milestones " + id)
		_expect(cards_per_branch.get(id, 0) == 2, "two branch cards " + id)
		var spent_cards: Array[String] = []
		for card in Content.gold_cards:
			if card.max_copies > 0 and card.weapon_id in ["", id]:
				for _copy in card.max_copies:
					spent_cards.append(card.id)
		var fallback := Content.card_choices(id, spent_cards, 301)
		_expect(fallback.is_empty(), "no card exceeds its cap after exhaustion " + id)
		for seed_value in 8:
			var offer := Content.card_choices(id, [], seed_value)
			_expect(offer.size() == 3 and offer == Content.card_choices(id, [], seed_value), "repeatable three-card offer " + id)
			_expect(offer.any(func(cid): return card_ids[cid].weapon_id == id), "special guaranteed " + id)
			for selected in offer:
				_expect(card_ids[selected].weapon_id in ["", id], "compatible card " + selected)

		var base := Combat.build_combat_modifiers(Content, {"weapon_id": id}, {})
		var same_branch := Combat.build_combat_modifiers(Content, {"weapon_id": id}, {"branch_nodes": {id: 20}})
		_expect(base["weapon_def"].id == id and base["weapon_effects"].is_empty(), "runtime base definition " + id)
		for milestone in weapon.milestone_bonuses:
			for key in milestone:
				_expect(float(same_branch["weapon_effects"].get(key, 0)) >= float(milestone[key]), "active branch milestone %s:%s" % [id, key])

	_expect(weapons == Tech.BRANCHES and modes.size() == 8, "all eight unique playable definitions")
	var selected_cards := ["pulse_overclock", "pulse_overclock", "civilization_fire", "gravity_horizon"]
	var pulse := Combat.build_combat_modifiers(Content, {"weapon_id": "pulse_assault", "selected_cards": selected_cards}, {})
	_expect(is_equal_approx(pulse["weapon_def"].shots_per_second, 7.5 * 1.18), "rate card applied once to runtime weapon")
	_expect(is_equal_approx(Content.weapons[0].shots_per_second, 7.5), "base resource never mutated")
	_expect(is_equal_approx(pulse["damage_mult"], 1.12) and "pull_radius_bonus" not in pulse["weapon_effects"], "universal damage and foreign effect ignored")
	var rank_max := Combat.build_combat_modifiers(Content, {"upgrade_steps": 23}, {})
	var rank_overflow := Combat.build_combat_modifiers(Content, {"upgrade_steps": 24}, {})
	_expect(is_equal_approx(rank_overflow["damage_mult"] - rank_max["damage_mult"], 0.02), "one overflow increment applied")


func _test_v3_loadouts() -> void:
	var balance := preload("res://scripts/systems/balance_config.gd")
	var max_nodes := {}
	for id in Tech.BRANCHES:
		max_nodes[id] = 20
	var bad: Dictionary = balance.weapons.duplicate(true)
	bad.gravity_collapse.mode_parameters.erase("tick_ratio")
	_expect(not balance.validate("weapons", bad).is_empty(), "reject missing mode field")
	bad = balance.weapons.duplicate(true)
	bad.sophon_scatter.mode_parameters.pellet_count = 1.5
	_expect(not balance.validate("weapons", bad).is_empty(), "reject fractional counts")
	bad = balance.weapons.duplicate(true)
	bad.floating_sentry.milestone_bonuses[0] = {"typo": 1}
	_expect(not balance.validate("weapons", bad).is_empty(), "reject unknown milestone")
	bad = balance.skills.duplicate(true)
	bad.weapons.light_sniper.active.erase("leap")
	_expect(not balance.validate("weapon_skills", bad).is_empty(), "reject missing leap")
	_expect(balance.weapons.is_read_only() and balance.skills.weapons.sophon_scatter.active.base.is_read_only(), "frozen V3 data")
	var arena := Arena.instantiate()
	add_child(arena)
	arena.setup_stage("battle_1", "battle", {"chapter": 1}, {}, true, true)
	var player: Node3D = arena.get_player()
	var w: Node3D = player.weapon
	var skills := {}
	for definition in Content.weapons:
		var id := definition.id
		var base: Dictionary = balance.weapons[id]
		var mods := Combat.build_combat_modifiers(Content, {"weapon_id": id}, {})
		var original: Node3D = w.visual.model
		player.apply_run_modifiers(mods, arena, arena.camera)
		_expect(not is_instance_valid(original), "previous visual released " + id)
		_expect(w.weapon_id == id and w.fire_mode == definition.fire_mode, "mode " + id)
		_expect(is_equal_approx(w.base_damage, base.damage) and is_equal_approx(w.damage_mult, 1.0), "base " + id)
		_expect(is_equal_approx(w.shots_per_second, base.shots_per_second) and w.max_ammo == base.magazine_size and is_equal_approx(w.reload_duration, base.reload_seconds), "cadence " + id)
		_expect(definition.model_path.get_file().get_basename() == id, "asset id " + id)
		var visual: Node3D = w.visual
		_expect(visual.get_parent() is BoneAttachment3D and visual.get_parent().bone_name == "ArmR", "arm attachment " + id)
		_expect(visual.get_child_count() == 1 and visual.model != null, "single model " + id)
		if visual.model == null:
			continue
		var meshes: Array = visual.model.find_children("*", "MeshInstance3D", true, false)
		_expect(meshes.size() == 1, "single body without display satellites " + id)
		if meshes.is_empty():
			continue
		var mesh: Mesh = meshes[0].mesh
		var box := mesh.get_aabb()
		_expect(box.size.z > 0.95 and box.size.z < 1.4 and box.position.z < -0.68, "scale and facing " + id)
		_expect(mesh.get_surface_count() <= 2, "material budget " + id)
		var triangles := 0
		var palette := false
		var transparent := false
		var gradient := {}
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			triangles += arrays[Mesh.ARRAY_INDEX].size() / 3
			var mat := meshes[0].get_active_material(surface) as StandardMaterial3D
			if mat:
				if mat.albedo_texture and mat.emission_enabled and mat.emission_texture and mat.metallic_texture:
					palette = true
				if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					transparent = true
				if mat.vertex_color_use_as_albedo and arrays[Mesh.ARRAY_COLOR]:
					for color in arrays[Mesh.ARRAY_COLOR]:
						gradient[color] = true
		_expect(palette and triangles > 0 and triangles < 5000, "palette and triangle budget " + id)
		_expect(transparent == (id in ["gravity_collapse", "dimensional_blockade"]), "transparent detail " + id)
		if id == "droplet_resonance":
			_expect(gradient.size() > 10, "water gradient preserved")
		var full := Combat.build_combat_modifiers(Content, {"weapon_id": id, "upgrade_steps": 18}, {"branch_nodes": max_nodes})
		player.apply_run_modifiers(full, arena, arena.camera)
		_expect(is_equal_approx(w.damage_mult, 3.108), "rank 18 full tech damage once " + id)
		_expect(is_equal_approx(w.crit_chance, 0.374 if id == "light_sniper" else 0.294), "crit " + id)
		match id:
			"pulse_assault":
				_expect(w.max_ammo == 28 and is_equal_approx(w.shots_per_second, 8.4) and is_equal_approx(w.chain_ratio, 0.35), id)
			"light_sniper":
				_expect(w.pierce_count == 6 and is_equal_approx(w.charge_duration, 0.48 / 1.12), id)
			"sophon_scatter":
				_expect(w.pellet_count == 10 and is_equal_approx(w.scatter_knockback, 5.4) and is_equal_approx(w.spread_degrees, 33.44), id)
			"curvature_laser":
				_expect(w.beam_range == 17 and is_equal_approx(w.max_heat_damage_bonus, 1.25) and is_equal_approx(w.heat_ramp_seconds, 1.3 / 1.18), id)
			"gravity_collapse":
				_expect(w.pull_radius == 5.25 and is_equal_approx(w.echo_ratio, 0.35), id)
			"droplet_resonance":
				_expect(w.bounce_count == 6 and is_equal_approx(w.bounce_radius, 5.9) and is_equal_approx(w.bounce_damage_retention, 0.85), id)
			"floating_sentry":
				_expect(w._drones.size() == 4 and visual.satellites.size() == 2 and is_equal_approx(w.drone_rate, 2.82) and w.mark_seconds == 5, id)
				for drone in w._drones:
					_expect(drone.node.get_child(0).mesh in visual.satellites, "satellite copied from GLB")
			"dimensional_blockade":
				_expect(is_equal_approx(w.trap_radius, 2.6) and w.trap_seconds == 4 and is_equal_approx(w.wave_width, 3.7) and is_equal_approx(w.trap_slow_ratio, 0.52), id)
		for slot in ["passive", "active", "ultimate"]:
			var skill: Dictionary = balance.skills.weapons[id][slot]
			skills[skill.name] = true
			skills[skill.leap_name] = true
		var with_card := Combat.build_combat_modifiers(Content, {"weapon_id": id, "upgrade_steps": 18, "selected_cards": ["civilization_fire"]}, {"branch_nodes": max_nodes})
		_expect(is_equal_approx(with_card.damage_mult, 2.22 * 1.52) and definition.magazine_size == base.magazine_size, "stack without baseline mutation " + id)
		var before := int(w.current_ammo)
		_expect(w.try_fire(Vector3.FORWARD) and w.current_ammo == before - 1, "fire full-tech loadout " + id)
		_expect(is_equal_approx(w.fire_cooldown, 1.0 / w.shots_per_second) and is_equal_approx(w.post_fire_recovery, base.recovery_seconds), "cooldown and recovery " + id)
		_expect(not w.try_fire(Vector3.FORWARD) and w.current_ammo == before - 1, "no duplicate one-frame shot " + id)
		w.start_reload()
		w._physics_process(w.reload_duration)
		_expect(not w.is_reloading and w.current_ammo == w.max_ammo, "reload " + id)
	_expect(skills.size() == 48, "24 skills and 24 named leaps")
	arena.queue_free()
	await get_tree().process_frame


func _test_weights_and_affixes() -> void:
	var nodes := {}
	var branch_costs := {}
	for id in Tech.BRANCHES:
		var total := 0
		for index in range(1, 21):
			var data := Tech.node_definition(id, index)
			_expect(data["amount"] > 0.0 and data["stat"] in Tech.STAT_KEYS, "valid tech stat %s:%d" % [id, index])
			_expect(not nodes.has(data["id"]), "unique tech node " + data["id"])
			nodes[data["id"]] = true
			total += data["cost"]
		branch_costs[id] = total
	_expect(nodes.size() == 160 and branch_costs.values().min() == 50 and branch_costs.values().max() == 50, "160 entries and previous price curve")
	_expect(Tech.node_definition("light_sniper", 1)["stat"] != Tech.node_definition("gravity_collapse", 1)["stat"], "branch-specific progression")

	var expected := [
		[[0, 0, 1, 0], [0, 0, 2, 0], [0, 0, 3, 0]],
		[[0, 0, 1, 0], [0, 0, 2, 0], [0, 0, 3, 0], [0, 0, 4, 0]],
		[[0, 0, 1, 0], [0, 0, 2, 0], [0, 0, 3, 0], [0, 0, 4, 0]],
	]
	var covered_affixes := {}
	for chapter in range(1, 4):
		for tier in expected[chapter - 1].size():
			var quality = Content.map_qualities[tier]
			for seed_value in 16:
				var map := Map.generate(Content, seed_value, chapter, tier)
				var affixes: Array = map["enemy_affixes"]
				_expect(affixes.size() == quality.elite_affix_count, "affix density %d/%d" % [chapter, tier])
				var distinct := {}
				for affix in affixes:
					_expect(affix in quality.enemy_affix_weights and affix in Encounters.ENEMY_AFFIXES and not distinct.has(affix), "weighted unique affix " + affix)
					distinct[affix] = true
					covered_affixes[affix] = true
			var row: Array = expected[chapter - 1][tier]
			var weighted_map := Map.generate(Content, 117, chapter, tier)
			var kinds := [Map.BATTLE, Map.ELITE, Map.BOSS, Map.PUZZLE]
			for index in kinds.size():
				_expect(Rewards.clear_points(weighted_map, kinds[index]) == row[index], "reward weight %d/%d/%s" % [chapter, tier, kinds[index]])
	_expect(covered_affixes.size() == Encounters.ENEMY_AFFIXES.size(), "seed sweep exercises all affixes")
	var high := Encounters.affix_modifiers(["reinforced", "overcharged", "void_tempered"])
	_expect(high["health"] > 1.0 and high["cadence"] > 1.0 and high["hazard_taken"] < 1.0, "high-tier affixes change combat tuning")


func _test_all_encounters() -> void:
	var counts := []
	var distinct := {}
	var mods := Combat.build_combat_modifiers(Content, {}, {})
	for chapter in range(1, 4):
		var map := Map.generate(Content, 41, chapter, Map.Tier.GOLD)
		var chapter_count := 0
		var chapter_models := {}
		var transformation_count := 0
		var expected_health_factor := float(map["enemy_strength_percent"]) / 100.0
		expected_health_factor *= float(Encounters.affix_modifiers(map["enemy_affixes"])["health"])
		for id in map["nodes"]:
			var kind: String = map["nodes"][id]["kind"]
			if not Map.is_effective(kind):
				continue
			chapter_count += 1
			mods["battle_number"] = counts.reduce(func(a, b): return a + b, 0) + chapter_count
			var waves := Encounters.waves(chapter, id, mods["battle_number"])
			_expect(not waves.is_empty(), "waves configured %d:%s" % [chapter, id])
			if waves.is_empty():
				continue
			distinct[str(waves)] = true
			var arena := Arena.instantiate()
			add_child(arena)
			var completed: Array[String] = []
			arena.combat_won.connect(func(node_id: String): completed.append(node_id))
			arena.setup_stage(id, kind, map, mods, false, true)
			if chapter == 1 and id == "battle_1":
				var animator: AnimationPlayer = arena.get_player()._anim_player
				for state in ["idle", "move", "dash"]:
					var clip := ModelLoader.resolve_anim_name(animator, state)
					var expected_loop := Animation.LOOP_NONE if state == "dash" else Animation.LOOP_LINEAR
					_expect(clip != &"" and animator.get_animation(clip).loop_mode == expected_loop,
						"Pioneer %s animation loop mode" % state)
			for expected_wave in waves:
				var live: Array[Node3D] = arena.get_living_enemies()
				var spawned: Array[String] = []
				for enemy in live:
					spawned.append(enemy.archetype)
					_expect(enemy._uses_chapter_model and enemy._visual_root != null,
						"new enemy model loads for chapter %d:%s %s" % [chapter, id, enemy.archetype])
					if enemy._uses_chapter_model:
						var visual: Node3D = enemy._visual_root
						chapter_models[visual.name] = true
						_expect(not visual.find_children("*", "MeshInstance3D", true, false).is_empty(),
							"enemy has visible mesh " + String(visual.name))
					var collider := enemy.find_child("*", false, false) as CollisionShape3D
					_expect(collider != null and is_equal_approx(collider.shape.radius, enemy.hit_radius),
						"enemy retains combat hit radius")
					if enemy._transform_clip != &"":
						transformation_count += 1
						var clip: StringName = enemy._transform_clip
						var anim: AnimationPlayer = enemy._transform_player
						enemy.take_damage(enemy.max_hp * 0.45 / enemy._damage_taken)
						_expect(not anim.is_playing(), "transformation waits for half health")
						enemy.take_damage(enemy.max_hp * 0.08 / enemy._damage_taken)
						_expect(anim.current_animation == clip, "transformation plays at half health")
						anim.advance(0.3)
						enemy.take_damage(0.1)
						_expect(anim.current_animation_position > 0.2, "subsequent damage does not restart transformation")
					if enemy.is_boss:
						_expect(enemy.boss_ai.id == Encounters.boss_id(chapter), "chapter Boss attached to arena")
						_expect(is_equal_approx(enemy.max_hp, 6000.0 * [1, 2, 4][chapter - 1] * expected_health_factor), "Boss receives quality and elite affixes")
					elif enemy.archetype == "elite":
						_expect(is_equal_approx(enemy.max_hp, 900.0 * [1, 2, 4][chapter - 1] * expected_health_factor), "elite receives quality and affixes")
				_expect(spawned == expected_wave, "actual enemy order %d:%s" % [chapter, id])
				_expect(completed.is_empty(), "completion waits for last enemy")
				for enemy in live:
					enemy.take_damage(1_000_000.0)
			_expect(completed == [id], "arena emits one clear for " + id)
			arena.queue_free()
			await get_tree().process_frame
		counts.append(chapter_count)
		_expect(chapter_models.size() == 10, "all ten models spawn in chapter %d (found %d)" % [chapter, chapter_models.size()])
		_expect(transformation_count == (6 if chapter == 1 else 0), "chapter %d transformation count" % chapter)
	_expect(counts == [6, 6, 7] and distinct.size() == 19, "all 19 distinct chapter encounters")


func _test_boss_patterns() -> void:
	var first_patterns := ["ring", "broadcast_fan", "fracture_sweep"]
	var second_phase_patterns := ["charge", "broadcast_dense", "fracture_dense"]
	var movement := []
	for chapter in range(1, 4):
		var boss_id := Encounters.boss_id(chapter)
		var arena := Arena.instantiate()
		add_child(arena)
		var mods := Combat.build_combat_modifiers(Content, {}, {})
		var map := Map.generate(Content, 71, chapter, Map.Tier.WHITE)
		arena.setup_stage("boss", "boss", map, mods, true, true)
		var boss: Node3D = arena.spawn_enemy("boss", Vector3(0, 0, -6), 100, [], boss_id)
		boss.set_physics_process(false)
		var warnings: Array[String] = []
		boss.boss_attack_telegraphed.connect(func(pattern: String, _dir: Vector3, _seconds: float): warnings.append(pattern))
		movement.append(boss.boss_ai.movement(Vector3.RIGHT, 6.5))
		var at_start: float = boss.pull_resistance_scale
		boss._tick_boss(1.0, Vector3.RIGHT)
		_expect(warnings == [first_patterns[chapter - 1]] and arena.get_enemy_projectiles().is_empty(), "Boss telegraphs before firing " + boss_id)
		boss._tick_boss(0.15, Vector3.LEFT)
		_expect(arena.get_enemy_projectiles().is_empty(), "no attack during windup")
		boss._tick_boss(1.0, Vector3.LEFT)
		var first_attack: Dictionary = BossAI.ATTACKS[first_patterns[chapter - 1]]
		_expect(arena.get_enemy_projectiles().size() == first_attack["orbs"], "Boss uses its unique first attack")
		_expect(boss.boss_ai.aim == Vector3.RIGHT, "projectile aim is locked at telegraph")

		boss.take_damage(boss.max_hp * 0.65)
		_expect(boss.boss_ai.phase == 1 and boss.pull_resistance_scale < at_start, "phase threshold tightens control resistance")
		boss._tick_boss(3.0, Vector3.BACK)
		_expect(warnings.back() == second_phase_patterns[chapter - 1], "phase two switches attack " + boss_id)
		boss._tick_boss(1.0, Vector3.BACK)
		var second_attack: Dictionary = BossAI.ATTACKS[second_phase_patterns[chapter - 1]]
		_expect(arena.get_enemy_projectiles().size() == first_attack["orbs"] + second_attack["orbs"], "phase two attack emits projectiles")
		arena.queue_free()
		await get_tree().process_frame
	_expect(movement[0] != movement[1] and movement[1] != movement[2] and movement[0] != movement[2], "three distinct Boss movement patterns")


func _test_peak_threat() -> void:
	var arena := Arena.instantiate()
	add_child(arena)
	var map := Map.generate(Content, 82, 3, Map.Tier.RED)
	map.enemy_affixes = []
	var mods := Combat.build_combat_modifiers(Content, {"threat_level":26, "effective_clears":18}, {})
	arena.setup_stage("boss", "boss", map, mods, false, true)
	var live: Array[Node3D] = arena.get_living_enemies()
	_expect(live.size() == 7 and live[0].is_boss, "real final room support slots")
	for enemy in live:
		var baseline := {"boss":6000, "elite":900, "rusher":300, "sentinel":300, "warden":420, "interceptor":240, "artillery":330}
		_expect(is_equal_approx(enemy.max_hp, baseline[enemy.archetype] * 4 * 1.9 * 3), "max threat health " + enemy.archetype)
		_expect(is_equal_approx(enemy._damage_scale, 1.45 * 1.36 * 1.145), "damage never uses HP factors")
	var boss: Node3D = arena.spawn_enemy("boss", Vector3.ZERO, 190, ["reinforced","phase_guard"], "deadline_sentinel")
	_expect(is_equal_approx(boss.max_hp, 166896.0) and is_equal_approx(boss._damage_taken, 0.86), "affixes stack once on peak threat")
	arena.queue_free()
	await get_tree().process_frame


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + label)
