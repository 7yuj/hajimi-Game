extends SceneTree

const Content = preload("res://scripts/resources/mvp/run_content.tres")
const Map = preload("res://scripts/systems/star_map.gd")
const Tech = preload("res://scripts/systems/tech_tree.gd")
const Rewards = preload("res://scripts/systems/tech_rewards.gd")
const Store = preload("res://scripts/autoload/save_manager.gd")
const Game = preload("res://scripts/autoload/game_manager.gd")

var _failures := 0
var _checks := 0
var _temp: DirAccess


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_temp = DirAccess.create_temp("hajimi-core")
	if _temp == null:
		printerr("Unable to create isolated test directory.")
		quit(1)
		return
	_test_resources()
	_test_maps()
	_test_tech_tree()
	_test_full_run()
	_test_v3_balance()
	await _test_disk_recovery()
	print("Core headless: %d checks, %d failures" % [_checks, _failures])
	_temp = null
	quit(0 if _failures == 0 else 1)


func _test_resources() -> void:
	_expect(Content.has_weapon("pulse_assault") and Content.has_weapon("gravity_collapse"), "two MVP weapons")
	var quality = Content.weapon_quality
	_expect(quality.max_upgrade_steps() == 23, "exactly 23 upgrades from white-1")
	var labels := [
		"白-1", "白-2", "绿-1", "绿-2", "绿-3", "蓝-1", "蓝-2", "蓝-3", "蓝-4",
		"紫-1", "紫-2", "紫-3", "紫-4", "紫-5", "金-1", "金-2", "金-3", "金-4",
		"金-5", "红-1", "红-2", "红-3", "红-4", "红-5",
	]
	for step in labels.size():
		_expect(quality.label(step) == labels[step], "weapon step %d" % step)
	_expect(quality.label(24) == "红-5（超限 +1）", "first overflow is +1")
	_expect(quality.rank(25)["overflow_damage_percent"] == 4.0, "overflow grants configured damage")
	for weapon in Content.weapons:
		for seed_value in 32:
			var choices = Content.card_choices(weapon.id, [], seed_value)
			var repeated = Content.card_choices(weapon.id, [], seed_value)
			_expect(choices.size() == 3 and choices == repeated, "fixed-seed compatible card roll")
			_expect(choices[0] != choices[1] and choices[0] != choices[2] and choices[1] != choices[2], "unique card choices")
			for choice in choices:
				for card in Content.gold_cards:
					if card.id == choice:
						_expect(card.weapon_id.is_empty() or card.weapon_id == weapon.id, "compatible card")
	_expect("pulse_chain" not in Content.card_choices("pulse_assault", ["pulse_chain"], 0), "one-copy card removed")


func _test_maps() -> void:
	var cases := 0
	for seed_value in range(-128, 128):
		for chapter in range(1, 4):
			for tier in range(4 if chapter > 1 else 3):
				var map := Map.generate(Content, seed_value, chapter, tier)
				var ok := not map.is_empty() and Map.validate(map).is_empty()
				_expect(ok, "connected map and reachable NPC: %d/%d/%d" % [seed_value, chapter, tier])
				if not ok:
					continue
				_expect(map == Map.generate(Content, seed_value, chapter, tier), "repeatable route seed")
				cases += 1
	_expect(cases == 2816, "all chapter, tier and seed combinations")
	var broken := Map.generate(Content, 42, 1, Map.Tier.GOLD)
	broken["quests"]["curvature_engineer"]["materials"] = [Map.BOSS]
	_expect(not Map.validate(broken).is_empty(), "material behind chapter exit rejected")
	broken = Map.generate(Content, 42, 1, Map.Tier.GOLD)
	var turn_in: String = broken["quests"]["curvature_engineer"]["turn_in"]
	broken["nodes"]["elite_1"]["links"].erase(turn_in)
	broken["nodes"][turn_in]["links"] = [Map.BOSS]
	broken["nodes"][Map.BOSS]["links"].append(turn_in)
	_expect(not Map.validate(broken).is_empty(), "turn-in reachable only from Boss rejected")
	_expect(Map.generate(Content, 42, 1, Map.Tier.RED).is_empty(), "red denied at opening")
	_expect(Map.next_options(1, Map.Tier.GOLD, false) == [Map.Tier.GOLD], "locked red")
	_expect(Map.next_options(2, Map.Tier.GOLD, true) == [Map.Tier.GOLD, Map.Tier.RED], "voluntary red")
	_expect(Map.next_options(2, Map.Tier.RED, true) == [Map.Tier.RED], "red carries forward")
	_expect(Map.next_options(3, Map.Tier.RED, true).is_empty(), "chapter III is final")
	print("Map generation: %d validated seeds/chapter/tier combinations" % cases)


func _test_tech_tree() -> void:
	var meta := {"tech_points": 500, "branch_nodes": {}}
	var weapon_unlocks := 0
	var character_unlocks := 0
	for branch in Tech.BRANCHES:
		for node in range(1, 21):
			var purchase := Tech.purchase(meta, branch)
			var total := Tech.total_nodes(meta["branch_nodes"])
			_expect(not purchase.is_empty(), "available tech node %s:%d" % [branch, node])
			_expect((purchase["weapon_milestone"] != "") == (node % 5 == 0), "branch-only unlock")
			_expect((purchase["character_milestone"] != "") == (total % 15 == 0), "account-only unlock")
			if purchase["weapon_milestone"] != "":
				weapon_unlocks += 1
			if purchase["character_milestone"] != "":
				character_unlocks += 1
			if total == 15:
				_expect(purchase["weapon_milestone"] != "" and purchase["character_milestone"] != "", "both milestones may trigger together")
		_expect(Tech.purchase(meta, branch).is_empty(), "cap branch at 20")
	_expect(Tech.total_nodes(meta["branch_nodes"]) == 160, "160 tech nodes")
	_expect(weapon_unlocks == 32 and character_unlocks == 10, "32 branch and 10 character unlocks")
	_expect(meta["tech_points"] == 100, "sequential purchase cost")
	_expect(Tech.global_stats({"pulse_assault": 1}) == {"max_health": 2.0}, "small nodes grant global stats")
	_expect(Tech.purchase(meta, "missing").is_empty(), "unknown branch rejected")
	var distributed := {"tech_points": 100, "branch_nodes": {"pulse_assault": 7, "gravity_collapse": 7}}
	var unlock := Tech.purchase(distributed, "gravity_collapse")
	_expect(unlock["character_milestone"] == "double_dash" and unlock["weapon_milestone"] == "", "cross-branch character unlock without weapon unlock")
	_expect(Rewards.clear_points({"chapter": 1, "tier": 0}, Map.BATTLE) == 0, "regular clears grant no chapter reward")
	_expect(Rewards.clear_points({"chapter": 2, "tier": 2}, Map.ELITE) == 0, "elite grants no chapter reward")
	_expect(Rewards.clear_points({"chapter": 2, "tier": 2}, Map.BOSS) == 3, "gold chapter")


func _test_full_run() -> void:
	var store := _new_store("campaign.dat")
	var game := _new_game(store)
	var seed_value := 9223372036854775000
	_expect(game.start_choices(seed_value).size() == 3, "three opening choices")
	_expect(game.begin_run(seed_value, Map.Tier.RED, "pulse_assault") != OK, "locked red start")
	var start_error := game.begin_run(seed_value, Map.Tier.GOLD, "pulse_assault")
	_expect(start_error == OK, "begin gold run: " + error_string(start_error))
	if start_error != OK:
		game.free()
		store.free()
		return
	_expect(game.finish_run(true) != OK, "refuse premature victory")
	_expect(game.clear_node(Map.BOSS) != OK, "Boss cannot be cleared early")
	var quest_id := "curvature_engineer"
	var quest: Dictionary = game.get_run_state()["maps"][0]["quests"][quest_id]
	var first_material: String = quest["materials"][0]
	_expect(game.clear_node(first_material) == OK, "material planet cleared before accepting")
	_expect(game.accept_quest(quest_id) == OK, "accept after clearing a material node")
	_expect(game.collect_quest_material(quest_id, first_material) == OK, "revisit previously cleared planet")
	_expect(game.collect_quest_material(quest_id, first_material) == ERR_ALREADY_EXISTS, "no repeat material")
	_expect(game.turn_in_quest(quest_id) != OK, "incomplete hand-in rejected")
	_expect(game.clear_node(first_material) == ERR_ALREADY_EXISTS, "no repeat upgrade or reward")

	var milestone_clears: Array[int] = []
	for chapter in range(1, 4):
		var map: Dictionary = game.get_run_state()["maps"].back()
		for node_id in map["nodes"]:
			if not Map.is_effective(map["nodes"][node_id]["kind"]) or node_id == Map.BOSS:
				continue
			if chapter == 1 and node_id == first_material:
				continue
			_expect(game.clear_node(node_id) == OK, "campaign clear %d:%s" % [chapter, node_id])
			_drain_cards(game, milestone_clears)

		if chapter == 1:
			var before := game.valid_clears_count
			_expect(game.clear_node("resupply") == OK and game.clear_node("puzzle") == OK, "optional nodes clear")
			_expect(game.valid_clears_count == before, "optional nodes do not count")
			_expect(game.clear_node("puzzle") == ERR_ALREADY_EXISTS, "puzzle reward paid once")
			_expect(game.collect_quest_material(quest_id, quest["materials"][1]) == OK, "second material")
			_expect(game.turn_in_quest(quest_id) == OK, "complete quest before Boss")
			_expect(game.get_run_state()["pending_cards"].size() == 1, "gold tier NPC adds a card")
			_drain_cards(game, milestone_clears)
			_expect(game.turn_in_quest(quest_id) != OK, "no repeat NPC payout")
		_expect(game.clear_node(Map.BOSS) == OK, "chapter Boss clear")
		_drain_cards(game, milestone_clears)
		if chapter < 3:
			_expect(game.advance_chapter(Map.Tier.GOLD) != OK, "must select a leap first")
			_expect(game.leap_choices().size() == 4 - chapter, "three then two")
			var selected := String(game.leap_choices()[0])
			_expect(game.choose_leap(selected) == OK and game.choose_leap(selected) != OK, "atomic chapter leap")
			game.restore_run()
			_expect(selected in game.get_run_state().skills.leaps, "persisted chapter leap")
			_expect(game.next_chapter_choices() == [Map.Tier.GOLD], "new red unlock applies next run")
			_expect(game.advance_chapter(Map.Tier.GOLD) == OK, "advance chapter")
	_expect(game.valid_clears_count == 19 and game.get_weapon_tier_label() == "红-1", "6+6+7 yields red-1")
	_expect(milestone_clears == [4, 8, 12, 16], "standard gold card schedule")
	_expect(game.get_run_state()["selected_cards"].size() == 5, "four clear cards plus NPC card")
	_expect(game.get_run_state()["earned_tech_points"] == 15, "gold completion with optional nodes")
	var completed_id: String = game.get_run_state()["id"]
	_expect(game.finish_run(true) == OK and store.meta_data["tech_points"] == 15, "victory awards recorded amount once")
	_expect(store.settle_active_run(completed_id) == ERR_ALREADY_EXISTS, "victory replay rejected")

	_expect(store.redeem_weapon_pick("gravity_collapse") == OK, "first-clear voucher equips chosen path")
	_expect(game.begin_run(2, Map.Tier.GOLD, "gravity_collapse") == OK, "later run can start gold")
	_expect(game.accept_quest(quest_id) == OK, "optional quest can remain open")
	_expect(game.unfinished_quests() == [quest_id], "Boss UI can warn about open quest")
	_play_chapter(game)
	_expect(game.next_chapter_choices() == [Map.Tier.GOLD, Map.Tier.RED], "red reachable in later run")
	_expect(game.advance_chapter(Map.Tier.RED) == OK, "opt in to red chapter II")
	_expect(game.current_map_tier == Map.Tier.RED, "red became active")
	_expect(game.finish_run(false) == OK, "loss still settles earned points")
	_expect(store.meta_data["tech_points"] == 18, "loss awards earned points")
	var balance: int = store.meta_data["tech_points"]
	_expect(game.begin_run(0, Map.Tier.WHITE, "pulse_assault") == OK and game.finish_run(false) == OK, "zero-progress restart")
	_expect(store.meta_data["tech_points"] == balance, "no payout for zero progress")
	_expect(store.buy_tech_node("pulse_assault")["error"] == OK, "persist a purchase")
	_expect(store.load_state() == OK and store.get_total_tech_nodes() == 1, "purchase survives reload")
	game.free()
	store.free()


func _test_v3_balance() -> void:
	const Balance = preload("res://scripts/systems/balance_config.gd")
	const Encounters = preload("res://scripts/combat/encounter_catalog.gd")
	const Combat = preload("res://scripts/combat/combat_defs.gd")
	for spent in 401:
		_expect(Balance.threat_level(spent) == floori(spent / 15.0), "threat floor %d" % spent)
	var bad: Dictionary = Balance.units.duplicate(true)
	bad.enemies.elite.erase("hp_ratio")
	_expect(not Balance.validate("units_balance", bad).is_empty(), "reject missing health")
	var broken: Dictionary = Balance.growth.duplicate(true)
	broken.threat.levels[4][0] = 0
	_expect(not Balance.validate("growth_curve", broken).is_empty(), "reject broken curve")
	var short_tree: Dictionary = Balance.tree.duplicate(true)
	short_tree.branches.pulse_assault.pop_back()
	_expect(not Balance.validate("tech_tree", short_tree).is_empty(), "reject missing tech node")
	_expect(Balance.units.enemies.is_read_only(), "static balance cannot be mutated by save data")
	var meta := {"branch_nodes": {}, "tech_points": 400}
	for id in Tech.BRANCHES:
		for _n in 20:
			Tech.purchase(meta, id)
	_expect(meta.tech_points == 0 and meta.tech_spent == 400, "actual spend ledger")
	var stats := Tech.global_stats(meta.branch_nodes)
	_expect(is_equal_approx(stats.max_shield, 93.0) and is_equal_approx(stats.max_health, 97.0), "full tree durability")
	_expect(is_equal_approx(stats.damage_percent, 40.0) and is_equal_approx(stats.crit_chance_percent, 21.4) and is_equal_approx(stats.move_speed_percent, 21.0), "full tree output")
	for pair in [[0, 1.0], [5, 1.41], [11, 1.79], [18, 2.22], [19, 2.35], [23, 2.55], [24, 2.57]]:
		var mods := Combat.build_combat_modifiers(Content, {"upgrade_steps": pair[0]}, {})
		_expect(is_equal_approx(mods.damage_mult, pair[1]), "upgrade step %d" % pair[0])
	var number := 0
	for chapter in range(1, 4):
		var count := {"normal": 0, "elite": 0, "boss": 0}
		var map := Map.generate(Content, 1, chapter, 0)
		for id in map.nodes:
			if not Map.is_effective(map.nodes[id].kind):
				continue
			number += 1
			var elites := 0
			for wave in Encounters.waves(chapter, id, number):
				for unit in wave:
					count[unit if unit in ["elite", "boss"] else "normal"] += 1
					if unit == "elite":
						elites += 1
			_expect(elites >= 1 if number >= 3 else elites == 0, "real battle index %d" % number)
		_expect(count.normal == [45,46,63][chapter-1] and count.elite == [5,7,11][chapter-1] and count.boss == 1, "chapter totals %d" % chapter)
		for tier in (3 if chapter == 1 else 4):
			var quality = Content.map_qualities[tier]
			for level in 27:
				var factors := Balance.scaling(chapter, level, quality.enemy_strength_percent, quality.enemy_damage_percent)
				_expect(factors.x > 0 and factors.y > 0 and factors.y < 3, "valid independent HP/damage scaling")
	_expect("elite" in Encounters.waves(1,"battle_1",3).back() and "elite" not in Encounters.waves(1,"battle_4",1).back(), "branch order determines reinforcements")
	_expect(Encounters.waves(1,"elite_1",2).back().count("elite") == 1, "early elite still gains support")
	var routes := {"000":5, "001":8, "011":9, "012":12, "111":10, "112":13, "122":14, "123":17, "222":15, "223":18, "233":20}
	for route in routes:
		var store := _new_store("route-" + route + ".dat")
		store._state.meta.red_map_unlocked = true
		var game := _new_game(store)
		_expect(game.begin_run(23, int(route[0]), "pulse_assault") == OK, "route start " + route)
		for i in 3:
			if i > 0:
				_expect(game.advance_chapter(int(route[i])) == OK, "route advance " + route)
			_play_chapter(game)
			var snapshot := game.get_run_state()
			_expect(store.load_state() == OK and snapshot == store.active_run(), "rehydrate save " + route)
			var raw: Dictionary = store._read_snapshot(store._live_path).state.run
			for entry in raw.maps:
				_expect(not entry.has("reward_percent") and not entry.has("enemy_strength_percent") and not entry.has("simultaneous_hazards") and not entry.has("enemy_damage_percent"), "static map properties excluded")
		_expect(game.finish_run(true) == OK and store.meta_data.tech_points == routes[route], "exact net payout " + route)
		game.free()
		store.free()
	_test_v3_legacy()


func _test_v3_legacy() -> void:
	var store := _new_store("legacy.dat")
	var game := _new_game(store)
	_expect(game.begin_run(99, 0, "pulse_assault") == OK, "legacy fixture")
	var state: Dictionary = store._state.duplicate(true)
	state.meta.erase("tech_spent")
	state.meta.branch_nodes = {"pulse_assault": 9, "light_sniper": 1}
	state.meta.tech_points = 80
	state.run.erase("threat_level")
	state.run.maps[0].enemy_strength_percent = 777
	state.run.maps[0].reward_percent = 150
	state.run.maps[0].quests.curvature_engineer.reward_weight = 4
	state.run.earned_tech_points = 9
	state.run.effective_clears = 4
	state.run.cleared_nodes = ["battle_1","battle_2","battle_3","battle_4"]
	state.run.pending_cards = [{"choices":["pulse_chain","shield_on_kill","dash_recovery"],"source":"clear:4"}]
	var payload := var_to_bytes(state)
	var file := FileAccess.open(store._live_path, FileAccess.WRITE)
	file.store_buffer(Store.MAGIC.to_ascii_buffer() + store._digest(payload) + payload)
	file.close()
	var before := FileAccess.get_sha256(store._live_path)
	_expect(store.load_state() == OK and before == FileAccess.get_sha256(store._live_path), "V2 read does not modify disk")
	game.restore_run()
	_expect(store.meta_data.tech_spent == 14 and store.meta_data.tech_points == 80, "V2 price history, unspent excluded")
	_expect(game.get_run_state().maps[0].enemy_strength_percent == 100 and game.get_run_state().pending_cards == state.run.pending_cards, "no stale baseline or card reroll")
	_expect(store.buy_tech_node("light_sniper").error == OK and store.meta_data.tech_spent == 15, "cross threshold")
	_expect(store.load_state() == OK and store.active_run().threat_level == 0, "mid-run purchases and reload keep threat")
	_expect(game.choose_gold_card("pulse_chain") == OK and game.finish_run(false) == OK and store.meta_data.tech_points == 88, "legacy amount retained once")
	_expect(game.begin_run(100, 0, "pulse_assault") == OK and game.get_run_state().threat_level == 1, "new threat applies on departure")
	_play_chapter(game)
	_expect(game.advance_chapter(0) == OK and store.active_run().threat_level == 1, "chapter cannot reset threat")
	_expect(game.finish_run(false) == OK and store.meta_data.tech_points == 89, "loss after one Boss keeps one point")
	game.free()
	store.free()


func _test_disk_recovery() -> void:
	var store := _new_store("recovery.dat")
	var game := _new_game(store)
	var seed_value := -9223372036854775000
	var start_error := game.begin_run(seed_value, Map.Tier.WHITE, "pulse_assault")
	_expect(start_error == OK, "start recovery run: " + error_string(start_error))
	if start_error != OK:
		game.free()
		store.free()
		return
	_expect(game.accept_quest("curvature_engineer") == OK, "persist accepted quest")
	for node_id in ["battle_1", "battle_2", "battle_3", "battle_4"]:
		_expect(game.clear_node(node_id) == OK, "persisted battle " + node_id)
	_drain_cards(game, [])
	_expect(game.clear_node("elite_1") == OK and game.clear_node("boss") == OK, "save paid chapter")
	_expect(game.choose_leap("passive") == OK, "save recovery leap")
	_expect(game.advance_chapter(Map.Tier.WHITE) == OK, "recovery in second chapter")
	for id in ["battle_1","battle_2"]:
		_expect(game.clear_node(id) == OK, "continue to eighth battle")
	var committed := game.get_run_state()
	_expect(committed.earned_tech_points == 1, "nonzero crash settlement")
	_expect(committed["pending_cards"].size() == 1, "unclaimed offers in checkpoint")
	var run_id: String = committed["id"]
	var earned: int = committed["earned_tech_points"]
	game.free()

	await _kill_at_marker(store.save_path, "before")
	_expect(store.load_state() == OK, "load after forced termination during prepare")
	game = _new_game(store)
	_expect(game.get_run_state() == committed, "seed/routes/cards/quests restored exactly")
	_expect(store.meta_data["tech_points"] == 0, "interruption did not pay out")
	_expect(not store.settle_run_tech_points(run_id, earned + 1), "forged amount rejected")
	_expect(DirAccess.remove_absolute(store.save_path + ".tmp") == OK, "remove test interrupted file")
	_expect(DirAccess.make_dir_absolute(store.save_path + ".tmp") == OK, "inject temporary-write failure")
	var card_id: String = committed["pending_cards"][0]["choices"][0]
	_expect(game.choose_gold_card(card_id) != OK, "bad I/O reported")
	_expect(game.get_run_state() == committed, "failed commit does not change memory")
	_expect(DirAccess.remove_absolute(store.save_path + ".tmp") == OK, "clear test write blocker")
	_expect(game.choose_gold_card(card_id) == OK, "retry failed operation")
	_expect(game.choose_gold_card(card_id) != OK, "card cannot be claimed twice")
	game.free()

	await _kill_at_marker(store.save_path, "after")
	_expect(store.load_state() == OK, "load after forced termination just after settlement")
	_expect(store.active_run().is_empty(), "post-settlement run does not resume")
	_expect(store.meta_data["tech_points"] == earned, "committed points survive forced termination")
	_expect(store.settle_active_run(run_id) == ERR_ALREADY_EXISTS, "settlement marker survives forced termination")
	_expect(store.meta_data["tech_points"] == earned, "no duplicate tech points after restart")
	store.free()


func _play_chapter(game: Game) -> void:
	var map: Dictionary = game.get_run_state()["maps"].back()
	for node_id in map["nodes"]:
		if Map.is_effective(map["nodes"][node_id]["kind"]) and node_id != Map.BOSS:
			_expect(game.clear_node(node_id) == OK, "side run clear " + node_id)
			_drain_cards(game, [])
	_expect(game.clear_node(Map.BOSS) == OK, "side run Boss")
	_drain_cards(game, [])
	if not game.leap_choices().is_empty():
		_expect(game.choose_leap(game.leap_choices()[0]) == OK, "side run leap")


func _drain_cards(game: Game, milestone_clears: Array[int]) -> void:
	var pending: Array = game.get_run_state()["pending_cards"]
	for offer in pending:
		if offer["source"].begins_with("clear:"):
			milestone_clears.append(game.valid_clears_count)
		_expect(game.choose_gold_card("invalid") == ERR_INVALID_PARAMETER, "invalid card denied")
		_expect(game.choose_gold_card(offer["choices"][0]) == OK, "claim a legal card")


func _kill_at_marker(save_file: String, phase: String) -> void:
	var marker := save_file + "." + phase + ".ready"
	var pid := OS.create_process(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/save_crash_worker.gd", "--", save_file, phase, marker,
	])
	_expect(pid > 0, "start headless child: " + phase)
	if pid <= 0:
		return
	var deadline := Time.get_ticks_msec() + 7000
	while not FileAccess.file_exists(marker) and OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout
	_expect(FileAccess.file_exists(marker) and OS.is_process_running(pid), "child reached crash point: " + phase)
	if OS.is_process_running(pid):
		_expect(OS.kill(pid) == OK, "force terminate child: " + phase)
		var reap_deadline := Time.get_ticks_msec() + 3000
		while OS.is_process_running(pid) and Time.get_ticks_msec() < reap_deadline:
			await create_timer(0.02).timeout
		_expect(not OS.is_process_running(pid), "child exited after kill: " + phase)


func _new_store(filename: String) -> Store:
	var store := Store.new()
	store.save_path = _temp.get_current_dir().path_join(filename)
	_expect(store.load_state() == OK, "open isolated save " + filename)
	return store


func _new_game(store: Store) -> Game:
	var game := Game.new()
	game.state_store = store
	game.restore_run()
	return game


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
