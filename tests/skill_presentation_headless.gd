extends Node
## V3 技能表现层全量无头自动化验收套件（隔离存档，不污染正式局与玩家数据）：
## 覆盖：8 流派 × 3 技能 × 基础/跃升、8 觉醒 3 阶段、粒子预算（300/120）、高低画质切换、
## 跨场清理 0 残留、双声道音效合成、技能详情动态读表与重名消歧、跃升 3选1/2选1 焦点、
## 战斗 HUD 与触控按钮仅发意图、正式局零假数据污染、独立预览器端到端验证。

const Balance := preload("res://scripts/systems/balance_config.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const BusScript := preload("res://scripts/systems/skill_presentation_bus.gd")
const DirectorScript := preload("res://scripts/vfx/skill_vfx_director.gd")
const SfxScript := preload("res://scripts/audio/sfx_synth.gd")
const HudScript := preload("res://scripts/ui/hud_overlay.gd")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")
const DetailPanelScript := preload("res://scripts/ui/skill_detail_panel.gd")
const LeapOverlayScript := preload("res://scripts/ui/leap_choice_overlay.gd")
const PreviewScene := preload("res://scenes/tools/skill_preview.tscn")
const MainScene := preload("res://scenes/main/main.tscn")
const GraphicsSettings := preload("res://scripts/systems/graphics_settings.gd")

var _checks: int = 0
var _failures: int = 0
var _temp: DirAccess


func _ready() -> void:
	call_deferred("_run_all")


func _expect(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: %s" % label)


func _run_all() -> void:
	_temp = DirAccess.create_temp("hajimi-skill-pres")
	if _temp == null:
		printerr("FAIL: unable to create temp dir")
		get_tree().quit(1)
		return
	SaveManager.save_path = _temp.get_current_dir().path_join("skill_pres.dat")
	preload("res://scripts/systems/player_preferences.gd").config_path = _temp.get_current_dir().path_join("skill_pres_prefs.cfg")
	SaveManager.load_state()
	GameManager.restore_run()

	_test_catalog_reads_balance_single_source()
	_test_sfx_synth_skill_and_priority_pool()
	await _test_vfx_director_all_weapons_quality_and_cleanup()
	await _test_ui_panels_hud_touch_and_intent_only()
	await _test_formal_run_has_no_simulated_skill_state()
	await _test_preview_scene_end_to_end()

	print("SkillPresentation headless: %d checks, %d failures" % [_checks, _failures])
	_temp = null
	get_tree().quit(0 if _failures == 0 else 1)


func _test_catalog_reads_balance_single_source() -> void:
	var ids := Catalog.weapon_ids()
	_expect(ids.size() == 8, "catalog exposes all 8 weapons")
	var danger_col := VfxManager.COL_DANGER
	var flare_col := VfxManager.COL_FLARE_OUTER
	for wid in ids:
		var pal := Catalog.palette(wid)
		var c1: Color = pal["primary"]
		_expect(not c1.is_equal_approx(danger_col), "weapon %s primary avoids danger red" % wid)
		_expect(not c1.is_equal_approx(flare_col), "weapon %s primary avoids flare orange" % wid)
		var row: Dictionary = Balance.skills.weapons[wid]
		_expect(Catalog.awakening_name(wid) == String(row.awakening_name), "awakening name synced for %s" % wid)
		_expect(is_equal_approx(Catalog.active_cooldown(wid), float(row.active.cooldown)), "active cooldown synced for %s" % wid)
		for slot in Catalog.SLOTS:
			var entry := Catalog.build_skill_entry(wid, slot)
			var raw_base := String(row[slot].name)
			var raw_leap := String(row[slot].leap_name)
			_expect(String(entry["raw_base_name"]) == raw_base, "raw base name %s.%s" % [wid, slot])
			_expect(String(entry["raw_leap_name"]) == raw_leap, "raw leap name %s.%s" % [wid, slot])
			_expect(not String(entry["base_desc"]).is_empty(), "non-empty base description %s.%s" % [wid, slot])
			_expect(not String(entry["leap_desc"]).is_empty(), "non-empty leap description %s.%s" % [wid, slot])
			if slot == "ultimate":
				_expect(String(entry["base_name"]).begins_with("终极 · "), "ultimate base prefixed %s" % wid)
				_expect(String(entry["leap_name"]).begins_with("终极 · "), "ultimate leap prefixed %s" % wid)
	# 专项核验金卡重名项前缀消歧
	_expect(Catalog.skill_name("gravity_collapse", "ultimate", false, true) == "终极 · 事件视界", "gravity ultimate disambiguated from gold card")
	_expect(Catalog.skill_name("floating_sentry", "ultimate", false, true) == "终极 · 星际阵列", "sentry ultimate disambiguated from gold card")


func _test_sfx_synth_skill_and_priority_pool() -> void:
	var sfx := SfxScript.new()
	add_child(sfx)
	sfx.headless_mode = true

	var tags := sfx.list_skill_sfx_tags()
	# 8*3*2 = 48 技能与跃升 + 8 全局 = 56
	_expect(tags.size() == 56, "56 skill/leap/awakening sfx tags listed")
	for tag in tags:
		var wav := sfx.get_or_build_stream(tag)
		_expect(wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS and wav.data.size() >= 512, "valid 16-bit WAV built for %s" % tag)

	# 验证优先级分池识别（技能/觉醒走高优先池，普攻走常规池）
	sfx.play_sfx("pulse", -10.0)
	_expect(not sfx.last_priority, "regular pulse uses regular pool")
	var used_tag: String = sfx.play_skill_sfx("pulse_assault", "ultimate", true)
	_expect(used_tag == "skill_pulse_assault_ultimate_leap" and sfx.last_priority, "skill ultimate uses priority pool")
	var awak_tag: String = sfx.play_awakening_sfx("burst")
	_expect(awak_tag == "awakening_start" and sfx.last_priority, "awakening uses priority pool")
	var summary := sfx.get_pool_summary()
	_expect(int(summary["regular_pool"]) >= 8 and int(summary["priority_pool"]) >= 6, "dual audio pools configured")
	sfx.queue_free()


func _test_vfx_director_all_weapons_quality_and_cleanup() -> void:
	var stage := Node3D.new()
	var cam := Camera3D.new()
	stage.add_child(cam)
	add_child(stage)
	# 开启非 headless VFX 分支以真正验证节点生成、粒子预算与清理（仅无渲染器时 CPUParticles3D 依然安全）
	VfxManager.bind_stage(stage, cam, false)

	var bus := BusScript.new()
	var sfx := SfxScript.new()
	sfx.headless_mode = true
	add_child(sfx)
	var director := DirectorScript.new()
	add_child(director)
	director.bind(bus, sfx)

	# 高画质：遍历 8 流派 × 3 技能 × 2 态（48 次事件），粒子预算永不超 300
	GraphicsSettings.low_quality = false
	VfxManager.refresh_quality_settings()
	var max_seen_high := 0
	for wid in Catalog.weapon_ids():
		for slot in Catalog.SLOTS:
			for leaped in [false, true]:
				var etype := "passive_trigger" if slot == "passive" else ("active_cast" if slot == "active" else "ultimate_cast")
				bus.emit_skill_event(etype, wid, slot, leaped, {
					"origin": Vector3(0.0, 0.0, 5.0),
					"direction": Vector3.FORWARD,
					"target": Vector3(0.0, 0.0, -2.0),
				})
				max_seen_high = maxi(max_seen_high, VfxManager.get_active_particle_count())
	_expect(director.get_played_event_count() == 48, "director processed all 48 weapon/slot/leap events")
	_expect(max_seen_high <= VfxManager.MAX_PARTICLES_HIGH, "high quality particle budget <= 300 (max=%d)" % max_seen_high)
	_expect(director.get_active_effect_count() > 0, "persistent skill VFX nodes spawned")

	# 切换低画质并校验预算 ≤ 120 且次要装饰正确隐藏
	GraphicsSettings.low_quality = true
	VfxManager.refresh_quality_settings()
	director.apply_quality_settings()
	_expect(VfxManager.get_active_particle_count() <= VfxManager.MAX_PARTICLES_LOW, "low quality rebalanced particles <= 120")

	# 觉醒 3 阶段生命周期验证
	bus.emit_skill_event("awakening_start", "pulse_assault", "ultimate", true, {"origin": Vector3.ZERO})
	_expect(director.get_awakening_stage() == "burst", "awakening enters burst stage")
	bus.emit_skill_event("awakening_burst_to_sustain", "pulse_assault", "", true, {"origin": Vector3.ZERO})
	_expect(director.get_awakening_stage() == "sustain", "awakening transitions to sustain stage")
	bus.emit_skill_event("awakening_end", "pulse_assault", "", false, {})
	_expect(director.get_awakening_stage() == "none", "awakening exits cleanly")

	# 跨场清理 0 残留
	bus.emit_skill_event("awakening_start", "dimensional_blockade", "ultimate", true, {"origin": Vector3.ZERO})
	bus.emit_skill_event("ultimate_cast", "dimensional_blockade", "ultimate", true, {"origin": Vector3.ZERO, "target": Vector3(0, 0, -3)})
	VfxManager.clear_stage_vfx()
	await get_tree().process_frame
	_expect(director.get_active_effect_count() == 0, "cross-stage clear leaves 0 skill VFX nodes")
	_expect(director.get_awakening_stage() == "none", "cross-stage clear resets awakening stage")
	_expect(VfxManager.get_active_particle_count() == 0, "cross-stage clear leaves 0 particles")
	_expect(VfxManager.get_active_hit_stop_count() == 0 and is_equal_approx(Engine.time_scale, 1.0), "cross-stage clear restores time_scale")

	GraphicsSettings.low_quality = false
	director.queue_free()
	sfx.queue_free()
	stage.queue_free()
	await get_tree().process_frame


func _test_ui_panels_hud_touch_and_intent_only() -> void:
	# 1. 技能详情面板（同时防回归：所有自动换行 Label 必须启用 SIZE_EXPAND_FILL 杜绝单字竖排）
	var detail := DetailPanelScript.new()
	add_child(detail)
	detail.configure("gravity_collapse", ["active"], true)
	var cards := detail.find_child("SkillDetailCards", true, false)
	_expect(cards != null and cards.get_child_count() == 3, "skill detail renders 3 slot cards")
	_expect(detail.find_child("AwakeningSummaryCard", true, false) != null, "skill detail renders awakening card")
	for lbl_node in detail.find_children("*", "Label", true, false):
		var lbl := lbl_node as Label
		if lbl.autowrap_mode != TextServer.AUTOWRAP_OFF:
			_expect((lbl.size_flags_horizontal & Control.SIZE_EXPAND_FILL) == Control.SIZE_EXPAND_FILL, "wrapped detail label expands horizontally: " + lbl.text.left(12))
	detail.queue_free()

	# 2. 跃升选择 3选1 & 2选1
	var leap := LeapOverlayScript.new()
	add_child(leap)
	var picked := [""]
	leap.leap_selected.connect(func(slot: String): picked[0] = slot)
	leap.show_offer("pulse_assault", ["passive", "active", "ultimate"], 1, true)
	_expect(leap.get_choice_count() == 3, "chapter 1 leap offers 3 choices")
	leap.select_slot("active")
	var confirm := leap.find_child("ConfirmLeapChoice", true, false) as Button
	_expect(confirm != null and not confirm.disabled, "confirm button enabled after selecting leap card")
	confirm.emit_signal("pressed")
	_expect(picked[0] == "active", "leap overlay emits selected slot intent")

	leap.show_offer("light_sniper", ["passive", "ultimate"], 2, true)
	_expect(leap.get_choice_count() == 2, "chapter 2 leap offers 2 choices")
	leap.queue_free()

	# 3. HUD 技能栏 + 觉醒横幅 + 触控按钮：只发意图，绝不自扣冷却或能量
	var bus := BusScript.new()
	var hud := HudScript.new()
	var touch := TouchScript.new()
	add_child(hud)
	add_child(touch)
	hud.bind_skill_bus(bus)
	touch.bind_skill_bus(bus)

	var bar := hud.get_skill_hud_bar()
	var banner := hud.get_awakening_banner()
	_expect(bar != null and not bar.visible, "skill HUD hidden before external state push")
	_expect(not touch.skill_buttons_enabled, "touch skill buttons disabled before external state push")

	var req_counts := {"active": 0, "ultimate": 0}
	bus.active_skill_requested.connect(func(): req_counts["active"] += 1)
	bus.ultimate_skill_requested.connect(func(): req_counts["ultimate"] += 1)

	var pushed := bus.push_hud_state({
		"enabled": true,
		"weapon_id": "droplet_resonance",
		"leaped_slots": ["active"],
		"active_cooldown": 0.0,
		"active_ready": true,
		"ult_energy": 100.0,
		"ult_ready": true,
	})
	_expect(bar.visible and touch.skill_buttons_enabled, "external state push activates skill HUD and touch skill buttons")
	bar.trigger_active_request()
	bar.trigger_ultimate_request()
	_expect(req_counts["active"] == 1 and req_counts["ultimate"] == 1, "HUD skill triggers emit intents")
	# 确认 UI 绝未自改能量或冷却
	_expect(is_equal_approx(float(bar.get_state()["ult_energy"]), float(pushed["ult_energy"])), "HUD never mutates energy on click")
	_expect(is_equal_approx(float(bar.get_state()["active_cooldown"]), 0.0), "HUD never mutates cooldown on click")

	# 触控双技能按钮与既有五键安全区防重叠核验（确保任意按钮不压右摇杆外圈）
	var vp := Vector2(1280.0, 720.0)
	var right_stick := Vector2(vp.x - 140.0, vp.y - 110.0)
	var centers: Dictionary = touch.get_skill_button_centers(vp)
	var a_pos: Vector2 = centers["active"]
	var u_pos: Vector2 = centers["ultimate"]
	_expect(hud.anchor_right == 1.0 and hud.anchor_bottom == 1.0, "HUD root anchored full rect")
	_expect(banner.anchor_right == 1.0 and banner.anchor_bottom == 1.0, "awakening banner anchored full rect")
	_expect(a_pos.distance_to(u_pos) >= 85.0, "active and ultimate touch buttons spaced >= 85px")
	_expect(a_pos.distance_to(right_stick) >= TouchScript.STICK_RADIUS + TouchScript.SKILL_BTN_RADIUS + 16.0, "active touch button clear of right stick")
	_expect(touch._reload_center(vp).distance_to(right_stick) >= TouchScript.STICK_RADIUS + TouchScript.BTN_RADIUS + 16.0, "reload touch button clear of right stick")
	_expect(a_pos.distance_to(Vector2(920.0, 560.0)) >= 70.0, "active touch button clear of existing whitebox aim test point")
	InputRouter.set_touch_preview(true)
	var tap_a := InputEventScreenTouch.new()
	tap_a.index = 4
	tap_a.pressed = true
	tap_a.position = a_pos
	touch.process_touch_event(tap_a, vp)
	var tap_u := InputEventScreenTouch.new()
	tap_u.index = 5
	tap_u.pressed = true
	tap_u.position = u_pos
	touch.process_touch_event(tap_u, vp)
	_expect(req_counts["active"] == 2 and req_counts["ultimate"] == 2, "touch skill buttons emit intents via bus")
	_expect(InputRouter.consume_buffered(&"skill") and InputRouter.consume_buffered(&"ultimate"), "touch skill buttons buffer skill and ultimate actions")
	InputRouter.set_touch_preview(false)

	# 觉醒横幅两阶段 & 重置
	bus.emit_skill_event("awakening_start", "pulse_assault", "ultimate", true, {"burst_seconds": 10.0, "burst_left": 10.0})
	_expect(banner.visible and banner.get_stage() == "burst", "awakening banner shows burst stage")
	bus.emit_skill_event("awakening_burst_to_sustain", "pulse_assault", "", true, {})
	_expect(banner.visible and banner.get_stage() == "sustain", "awakening banner switches to sustain stage")
	bus.reset_battle_presentation()
	_expect(not bar.visible and not banner.visible and not touch.skill_buttons_enabled, "reset clears HUD, banner and touch skill buttons")

	hud.queue_free()
	touch.queue_free()
	await get_tree().process_frame


func _test_formal_run_has_no_simulated_skill_state() -> void:
	GameManager.finish_run(false)
	var main := MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	# 整备界面含「技能详情」入口且仍保持 4 列 8 武器网格
	var detail_btn := main.menus.find_child("OpenSkillDetail", true, false) as Button
	_expect(detail_btn != null, "prep screen provides OpenSkillDetail button")
	detail_btn.emit_signal("pressed")
	await get_tree().process_frame
	_expect(main.menus.find_child("SkillDetailPanel", true, false) != null, "clicking OpenSkillDetail opens SkillDetailPanel")
	# 正式开局进入战斗：核验真实技能状态，不接入演示值
	main._on_start_run(9191, 0, "pulse_assault")
	main._launch_arena("battle_1", "battle", false)
	await get_tree().physics_frame
	var skill_bar: Control = main.hud.get_skill_hud_bar()
	var awak_banner: Control = main.hud.get_awakening_banner()
	_expect(skill_bar != null and skill_bar.visible and skill_bar.get_state().ult_energy == 0 and skill_bar.get_state().active_ready, "formal battle has fresh real state")
	_expect(awak_banner != null and not awak_banner.visible, "formal battle does not display simulated awakening banner")
	_expect(main.touch_ui.skill_buttons_enabled, "formal battle enables real skill buttons")
	main._clear_stage()
	main.queue_free()
	await get_tree().process_frame


func _test_preview_scene_end_to_end() -> void:
	var preview := PreviewScene.instantiate()
	add_child(preview)
	await get_tree().process_frame
	for wid in Catalog.weapon_ids():
		preview._select_weapon(wid)
		preview.trigger_skill("passive")
		preview.trigger_skill("active")
		preview.trigger_skill("ultimate")
	preview.trigger_awakening_start()
	preview.trigger_awakening_sustain()
	preview.open_skill_detail()
	preview.open_leap_offer(1)
	preview.set_low_quality(true)
	preview.set_low_quality(false)
	preview.reset_stage_cleanup()
	await get_tree().process_frame
	_expect(preview._director.get_active_effect_count() == 0, "preview scene cleans up cleanly")
	preview.queue_free()
	await get_tree().process_frame
