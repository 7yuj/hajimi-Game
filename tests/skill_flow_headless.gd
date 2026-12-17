extends Node
const Main := preload("res://scenes/main/main.tscn")
const Map := preload("res://scripts/systems/star_map.gd")
var temp: DirAccess
var failures := 0
var checks := 0


func check(ok: bool, tag: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL: ",tag)


func _ready() -> void:
	test.call_deferred()


func drain() -> void:
	for offer in GameManager.get_run_state().pending_cards:
		check(GameManager.choose_gold_card(offer.choices.front()) == OK, "gold card")


func test() -> void:
	temp = DirAccess.create_temp("hajimi-flow")
	if temp == null:
		get_tree().quit(1)
		return
	SaveManager.save_path = temp.get_current_dir().path_join("flow.dat")
	check(SaveManager.load_state() == OK,"load")
	GameManager.restore_run()
	check(GameManager.begin_run(19126,0,"pulse_assault") == OK,"start")
	var main := Main.instantiate()
	add_child(main)
	main.end_vfx_delay_enabled = false
	for chapter in range(1,4):
		var map: Dictionary = GameManager.get_run_state().maps.back()
		for node in map.nodes:
			if node != Map.BOSS and Map.is_effective(map.nodes[node].kind):
				check(GameManager.clear_node(node) == OK,"progress")
				drain()
		main._launch_arena(Map.BOSS,"boss",false)
		var arena = main.active_stage
		var runtime = main.skills
		check(runtime.leaps.size() == chapter-1,"correct chapter skills")
		var boss
		for enemy in arena.get_living_enemies():
			if enemy.is_boss:
				boss = enemy
		if chapter < 3:
			if chapter == 1:
				runtime.bus.request_active_skill()
				runtime._physics_process(0.1)
				check(runtime.cooldown > 0,"active accepted")
				runtime.basic_hit()
			else:
				check(runtime.energy == 2.5 and runtime.cooldown > 0,"resources across rooms")
		else:
			boss.take_damage(boss.max_hp*0.36)
			check(runtime.awakened and runtime.energy == 100 and runtime.burst == 10,"boss unlock")
			main.hud.get_skill_hud_bar().trigger_ultimate_request()
			runtime._physics_process(0.1)
			check(runtime.energy == 0 and runtime.ult_left > 0,"ultimate HUD")
			runtime.advance(1.25)
			await capture("awake")
			main._clear_stage()
			await get_tree().process_frame
			check(SaveManager.load_state() == OK,"read disk")
			GameManager.restore_run()
			main._launch_arena(Map.BOSS,"boss",false)
			arena = main.active_stage
			runtime = main.skills
			check(runtime.awakened and runtime.burst > 0 and runtime.burst < 9 and runtime.energy == 0, "real resume")
			runtime.advance(10)
			check(runtime.multiplier() == 1.5,"real sustain")
		for enemy in arena.get_living_enemies():
			enemy.take_damage(enemy.max_hp*2)
		if chapter < 3:
			while not GameManager.get_run_state().pending_cards.is_empty():
				main._on_gold_card_chosen(GameManager.get_run_state().pending_cards[0].choices.front())
			check(GameManager.leap_choices().size() == 4-chapter,"boss committed")
			await get_tree().process_frame
			var overlay = main.menus.find_child("LeapChoiceOverlay",true,false)
			check(overlay != null and overlay.get_choice_count() == 4-chapter,"real offer")
			if not overlay:
				break
			overlay.finish_transition()
			await capture("choice"+str(chapter))
			overlay.select_slot("passive" if chapter == 1 else "active")
			overlay._confirm_selection()
			await get_tree().process_frame
			check(GameManager.leap_choices().is_empty(),"confirmed")
			check(GameManager.advance_chapter(0) == OK,"next")
		await get_tree().process_frame
	check(GameManager.get_run_state().is_empty(),"settled")
	check(SaveManager.meta_data.tech_points == 5,"white route")
	main.queue_free()
	await get_tree().process_frame
	print("SkillFlow headless: %d checks, %d failures" % [checks,failures])
	get_tree().quit(0 if failures == 0 else 1)


func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://"+label+".png")
