extends PanelContainer
## V3 六项永久武器解锁任务进度与领券面板（纯 UI 表现与意图组件）：
## - 完整呈现 V3 正式版定稿第 1 节六项并行永久任务 + 主副武器「三路协同」参战规则
## - 支持外部传入 L4 任务定义与 L5 账户进度快照，同时内置定稿默认阈值兜底（零存档写入）
## - 点击领取仅发出 claim_task_requested(task_id) 或 open_weapon_picker_requested() 意图信号

signal claim_task_requested(task_id: String)
signal open_weapon_picker_requested
signal close_requested

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const Chamfer := preload("res://scripts/ui/title_button.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")

const DEFAULT_TASK_DEFS := [
	{
		"id": "restart_voyage",
		"title": "再度启航",
		"condition": "任意路线通关 3 局",
		"reason": "给刚拿到第二把武器的玩家一个短目标",
		"type": "clears",
		"target": 3,
	},
	{
		"id": "engineer_gift",
		"title": "工程师的回礼",
		"condition": "交付曲率工程师委托 5 次，且跨至少 3 局",
		"reason": "首章必遇、后两章随机；仅交付有效，接取不计",
		"type": "engineer",
		"target_deliveries": 5,
		"target_runs": 3,
	},
	{
		"id": "research_permit",
		"title": "研究许可",
		"condition": "科技树实付累计 40 点",
		"reason": "不额外扣点、不限分支；未持有也可提前研究",
		"type": "tech_spent",
		"target": 40,
	},
	{
		"id": "tri_path_synergy",
		"title": "三路协同",
		"condition": "3 把不同武器打过第二章，或累计通关 7 局",
		"reason": "主槽必计；副槽须在第二章切出命中敌人/Boss",
		"type": "ch2_or_clears",
		"target_weapons": 3,
		"target_clears": 7,
	},
	{
		"id": "expedition_veteran",
		"title": "远征老手",
		"condition": "任意路线通关 9 局",
		"reason": "稳定的中期永久武器奖励",
		"type": "clears",
		"target": 9,
	},
	{
		"id": "starmap_collector",
		"title": "星图收藏家",
		"condition": "通关 12 局且含 ≥1 次末章金/红，或任意路线通关 15 局",
		"reason": "高品质路线可提前集齐，全白路线也可稳定拿全",
		"type": "collector",
		"target_high_clears": 12,
		"target_any_clears": 15,
	},
]

var _snapshot: Dictionary = {}
var _task_rows: Array[Dictionary] = []
var _claim_buttons: Dictionary = {}
var _picker_btn: Button
var _close_btn: Button
var _embedded: bool = false
var _frame: Control
var _pad: MarginContainer
var _root_box: VBoxContainer


func _ready() -> void:
	add_theme_stylebox_override("panel", EMPTY)
	custom_minimum_size = Vector2(1080.0, 610.0)

	_frame = Control.new()
	_frame.show_behind_parent = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.draw.connect(_draw_panel_frame)

	_pad = MarginContainer.new()
	var m := 14 if OS.has_feature("mobile") else 18
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_pad.add_theme_constant_override(side, m)
	add_child(_pad)

	_root_box = VBoxContainer.new()
	_root_box.add_theme_constant_override("separation", 10)
	_pad.add_child(_root_box)
	resized.connect(func():
		if is_instance_valid(_frame):
			_frame.queue_redraw()
	)


func configure(snapshot: Dictionary) -> void:
	_snapshot = snapshot.duplicate(true)
	_embedded = bool(_snapshot.get("embedded", false))
	_apply_layout_mode()
	_task_rows = _resolve_tasks(_snapshot)
	_rebuild()
	if is_instance_valid(_frame):
		_frame.queue_redraw()


func _apply_layout_mode() -> void:
	if _embedded:
		custom_minimum_size = Vector2(960.0, 0.0)
	else:
		custom_minimum_size = Vector2(1080.0, 610.0)
	if is_instance_valid(_frame):
		_frame.visible = not _embedded
	if is_instance_valid(_pad):
		var m := 2 if _embedded else (14 if OS.has_feature("mobile") else 18)
		for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
			_pad.add_theme_constant_override(side, m)
	if is_instance_valid(_root_box):
		_root_box.add_theme_constant_override("separation", 8 if _embedded else 10)


func get_preferred_focus_button() -> Button:
	if is_instance_valid(_picker_btn):
		return _picker_btn
	for row in _task_rows:
		var btn: Button = _claim_buttons.get(String(row.get("id", "")), null) as Button
		if is_instance_valid(btn):
			return btn
	return _close_btn


func get_task_rows() -> Array[Dictionary]:
	return _task_rows.duplicate(true)


func get_claim_button(task_id: String) -> Button:
	return _claim_buttons.get(task_id, null) as Button


func get_open_picker_button() -> Button:
	return _picker_btn


func _resolve_tasks(snap: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var owned: Array = snap.get("owned_weapons", ["pulse_assault"])
	var all_owned := owned.size() >= Catalog.weapon_ids().size()
	var first_cleared := bool(snap.get("first_clear_completed", false))
	var claimed_ids: Array = snap.get("claimed_tasks", [])

	var raw_tasks: Variant = snap.get("tasks", null)
	if raw_tasks is Array and not raw_tasks.is_empty():
		for item in raw_tasks:
			if item is Dictionary:
				var row := (item as Dictionary).duplicate(true)
				row["all_owned"] = all_owned
				row["first_clear_completed"] = first_cleared
				out.append(row)
		return out

	var stats: Dictionary = snap.get("stats", {})
	var clears := int(stats.get("clears_total", 0))
	var high_clears := int(stats.get("final_gold_or_red_clears", 0))
	var eng_deliveries := int(stats.get("engineer_deliveries", 0))
	var eng_runs := int(stats.get("engineer_delivery_runs", 0))
	var tech_spent := int(stats.get("tech_spent", 0))
	var ch2_weapons: Array = stats.get("ch2_cleared_weapons", [])

	for def_raw in DEFAULT_TASK_DEFS:
		var def: Dictionary = def_raw
		var tid := String(def["id"])
		var row := {
			"id": tid,
			"title": String(def["title"]),
			"condition": String(def["condition"]),
			"reason": String(def["reason"]),
			"claimed": tid in claimed_ids,
			"completed": false,
			"progress_ratio": 0.0,
			"progress_text": "",
			"alt_ratio": -1.0,
			"alt_text": "",
			"badges": [],
			"all_owned": all_owned,
			"first_clear_completed": first_cleared,
		}
		match String(def["type"]):
			"clears":
				var tgt := int(def["target"])
				row["completed"] = clears >= tgt
				row["progress_ratio"] = clampf(float(clears) / maxf(float(tgt), 1.0), 0.0, 1.0)
				row["progress_text"] = "累计通关：%d / %d 局" % [mini(clears, tgt), tgt]
			"engineer":
				var td := int(def["target_deliveries"])
				var tr := int(def["target_runs"])
				row["completed"] = eng_deliveries >= td and eng_runs >= tr
				var r1 := clampf(float(eng_deliveries) / maxf(float(td), 1.0), 0.0, 1.0)
				var r2 := clampf(float(eng_runs) / maxf(float(tr), 1.0), 0.0, 1.0)
				row["progress_ratio"] = r1
				row["alt_ratio"] = r2
				row["progress_text"] = "有效交付：%d / %d 次" % [mini(eng_deliveries, td), td]
				row["alt_text"] = "跨局要求：%d / %d 局" % [mini(eng_runs, tr), tr]
			"tech_spent":
				var tt := int(def["target"])
				row["completed"] = tech_spent >= tt
				row["progress_ratio"] = clampf(float(tech_spent) / maxf(float(tt), 1.0), 0.0, 1.0)
				row["progress_text"] = "科技树实付：%d / %d 点" % [mini(tech_spent, tt), tt]
			"ch2_or_clears":
				var tw := int(def["target_weapons"])
				var tc := int(def["target_clears"])
				var w_cnt := ch2_weapons.size()
				row["completed"] = w_cnt >= tw or clears >= tc
				var rw := clampf(float(w_cnt) / maxf(float(tw), 1.0), 0.0, 1.0)
				var rc := clampf(float(clears) / maxf(float(tc), 1.0), 0.0, 1.0)
				row["progress_ratio"] = rw
				row["alt_ratio"] = rc
				row["progress_text"] = "不同武器过第2章：%d / %d 把" % [mini(w_cnt, tw), tw]
				row["alt_text"] = "或 累计通关：%d / %d 局" % [mini(clears, tc), tc]
				row["badges"] = ch2_weapons.duplicate()
			"collector":
				var th := int(def["target_high_clears"])
				var ta := int(def["target_any_clears"])
				var high_done := clears >= th and high_clears >= 1
				var any_done := clears >= ta
				row["completed"] = high_done or any_done
				var rh := clampf((float(mini(clears, th)) / maxf(float(th), 1.0)) * 0.8 + (0.2 if high_clears >= 1 else 0.0), 0.0, 1.0)
				var ra := clampf(float(clears) / maxf(float(ta), 1.0), 0.0, 1.0)
				row["progress_ratio"] = rh
				row["alt_ratio"] = ra
				row["progress_text"] = "通关 %d / %d 局 · 末章金/红 %s" % [mini(clears, th), th, "✓" if high_clears >= 1 else "0/1"]
				row["alt_text"] = "或 任意路线通关：%d / %d 局" % [mini(clears, ta), ta]
		out.append(row)
	return out


func _rebuild() -> void:
	if _root_box == null:
		return
	for child in _root_box.get_children():
		_root_box.remove_child(child)
		child.queue_free()
	_claim_buttons.clear()
	_picker_btn = null

	var owned: Array = _snapshot.get("owned_weapons", ["pulse_assault"])
	var owned_count := owned.size()
	var total_weapons := Catalog.weapon_ids().size()
	var all_owned := owned_count >= total_weapons
	var pending_picks := mini(maxi(int(_snapshot.get("pending_weapon_picks", 0)), 0), maxi(total_weapons - owned_count, 0))
	var first_cleared := bool(_snapshot.get("first_clear_completed", false))
	var first_rewarded := bool(_snapshot.get("first_clear_rewarded", false))

	# 顶部标题与待领自选券入口
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_root_box.add_child(head)

	head.add_child(_pill("永久解锁中心", UI.GOLD, true))
	if _embedded:
		head.add_child(_pill("六项并行 · 永久生效", UI.GOLD, true))
		head.add_child(_label("按任意顺序推进，每完成一项自选 1 把未持有武器", 13, UI.SECONDARY))
	else:
		head.add_child(_label("六项并行武器解锁任务", 22, UI.TEXT, true))
	var hsp := Control.new()
	hsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hsp)

	head.add_child(_pill("军械收集 %d / %d" % [owned_count, total_weapons], UI.MINT if all_owned else UI.CYAN, true))
	if pending_picks > 0 and not all_owned:
		_picker_btn = Chamfer.new()
		_picker_btn.name = "UsePendingWeaponPickBtn"
		_picker_btn.text = "立即自选新武器（剩 %d 张）" % pending_picks
		_picker_btn.accent = UI.GOLD
		_picker_btn.custom_minimum_size = Vector2(214.0, 32.0 if _embedded else 38.0)
		_picker_btn.pressed.connect(func(): open_weapon_picker_requested.emit())
		head.add_child(_picker_btn)

	# 首通七选一总览横幅
	var banner := PanelContainer.new()
	banner.name = "FirstClearMilestoneBanner"
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color("#121c32", 0.94) if first_cleared else Color("#0c1424", 0.90)
	bstyle.border_color = Color(UI.MINT if first_rewarded else UI.GOLD, 0.72)
	bstyle.set_border_width_all(1)
	bstyle.border_width_left = 4
	bstyle.set_corner_radius_all(3)
	bstyle.set_content_margin_all(7 if _embedded else 10)
	banner.add_theme_stylebox_override("panel", bstyle)
	_root_box.add_child(banner)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 10)
	banner.add_child(brow)

	var fc_status_txt := "首通里程碑 · 已领取" if first_rewarded else ("首通里程碑 · 待领七选一" if first_cleared else "首通里程碑 · 进行中")
	var fc_col := UI.MINT if first_rewarded else UI.GOLD
	brow.add_child(_pill(fc_status_txt, fc_col, true))
	var fc_desc := ""
	if all_owned:
		fc_desc = "全部 8 把武器已集齐！旧档与已满收集账号不会补发空券，所有流派均已开放自由双槽搭配。"
	elif first_rewarded:
		fc_desc = "首通永久七选一已完成，以下六项并行任务均可按任意顺序推进，每完成一项自选 1 把尚未拥有的武器。"
	elif first_cleared:
		fc_desc = "已通关三章！请点击右上「立即自选新武器」领取首通永久七选一；下方六项并行任务同步开放领取。"
	else:
		fc_desc = "以白图或更高起始品质通关三章即赠「永久七选一」。以下六项任务的累计计数已从第 1 局开始记录，首通后开放领取。"
	var fc_lbl := _label(fc_desc, 12, UI.TEXT.lerp(UI.SECONDARY, 0.22), false, true)
	fc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(fc_lbl)

	# 3×2 六项并行任务网格
	var grid := GridContainer.new()
	grid.name = "UnlockTasksGrid"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8 if _embedded else 10)
	grid.add_theme_constant_override("v_separation", 8 if _embedded else 10)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_box.add_child(grid)

	for row in _task_rows:
		grid.add_child(_build_task_card(row))

	# 底栏说明与返回
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	_root_box.add_child(foot)
	var foot_lbl := _label(
		"去重与保底规则：失败保留已交付工程师委托与已过第二章武器记录（不计整局通关）；序号无前置限制，先选最喜欢的武器不会浪费后续任务奖励。",
		12, UI.MUTED.lerp(UI.SECONDARY, 0.35), false, true
	)
	foot_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(foot_lbl)

	var close_btn := Chamfer.new()
	close_btn.name = "CloseUnlockTasksBtn"
	close_btn.text = "返回"
	close_btn.accent = UI.CYAN
	close_btn.custom_minimum_size = Vector2(128.0, 38.0 if _embedded else 42.0)
	close_btn.pressed.connect(func(): close_requested.emit())
	foot.add_child(close_btn)
	_close_btn = close_btn


func _build_task_card(row: Dictionary) -> PanelContainer:
	var tid := String(row["id"])
	var claimed := bool(row.get("claimed", false))
	var completed := bool(row.get("completed", false))
	var all_owned := bool(row.get("all_owned", false))
	var first_cleared := bool(row.get("first_clear_completed", false))
	var claimable := completed and not claimed and first_cleared and not all_owned
	var ratio := clampf(float(row.get("progress_ratio", 0.0)), 0.0, 1.0)

	var card := PanelContainer.new()
	card.name = "UnlockTaskCard_%s" % tid
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(310.0, 166.0) if _embedded else Vector2(320.0, 178.0)

	var border := UI.MINT if claimed else (UI.GOLD if claimable else (UI.AMBER if completed else Color(UI.CYAN, 0.32)))
	var bg := Color("#0d1c1d", 0.90) if claimed else (Color("#171d32", 0.97) if claimable else Color("#0b1322", 0.92))
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2 if claimable else 1)
	style.border_width_top = 3 if (claimable or claimed) else 2
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	# 任务名 + 状态徽章
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	vbox.add_child(top)
	var title_lbl := _label(String(row["title"]), 16, UI.GOLD if claimable else (UI.MINT if claimed else UI.TEXT), true)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_lbl)

	if claimed:
		top.add_child(_pill("✓ 已领取", UI.MINT, true))
	elif all_owned:
		top.add_child(_pill("已满收集", UI.CYAN, false))
	elif claimable:
		top.add_child(_pill("可领取武器", UI.GOLD, true))
	elif completed and not first_cleared:
		top.add_child(_pill("待首通开放", UI.AMBER, false))
	else:
		top.add_child(_pill("进行中", UI.CYAN, false))

	# 固定高度说明槽，保证两排 6 张卡片的进度条严格水平对齐
	var desc_slot := VBoxContainer.new()
	desc_slot.custom_minimum_size.y = 46.0 if _embedded else 50.0
	desc_slot.add_theme_constant_override("separation", 2 if _embedded else 3)
	vbox.add_child(desc_slot)

	var cond_lbl := _label(String(row["condition"]), 12, UI.TEXT, false, true)
	cond_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_slot.add_child(cond_lbl)

	var reason_lbl := _label(String(row["reason"]), 11, UI.SECONDARY, false, true)
	reason_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_slot.add_child(reason_lbl)

	# 主进度条
	var bar_bg := ColorRect.new()
	bar_bg.color = Color("#1a253d", 0.95)
	bar_bg.custom_minimum_size.y = 7.0
	vbox.add_child(bar_bg)
	var bar_fill := ColorRect.new()
	bar_fill.color = UI.MINT if claimed else (UI.GOLD if completed else UI.CYAN)
	bar_fill.anchor_left = 0.0
	bar_fill.anchor_top = 0.0
	bar_fill.anchor_bottom = 1.0
	bar_fill.anchor_right = ratio
	bar_bg.add_child(bar_fill)

	# 主轨进度文字
	var prog_lbl := _label(String(row.get("progress_text", "")), 12, UI.MINT if (claimed or completed) else UI.CYAN, true, true)
	prog_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(prog_lbl)

	# 双轨/跨局第二可视化副进度条 + 说明
	var alt := String(row.get("alt_text", ""))
	var alt_ratio := float(row.get("alt_ratio", -1.0))
	if not alt.is_empty():
		if alt_ratio >= 0.0:
			var alt_bg := ColorRect.new()
			alt_bg.color = Color("#162034", 0.92)
			alt_bg.custom_minimum_size.y = 4.0
			vbox.add_child(alt_bg)
			var alt_fill := ColorRect.new()
			alt_fill.color = UI.MINT if alt_ratio >= 0.999 else UI.AMBER.lerp(UI.CYAN, 0.45)
			alt_fill.anchor_left = 0.0
			alt_fill.anchor_top = 0.0
			alt_fill.anchor_bottom = 1.0
			alt_fill.anchor_right = clampf(alt_ratio, 0.0, 1.0)
			alt_bg.add_child(alt_fill)
		var alt_lbl := _label(alt, 11, UI.SECONDARY.lerp(UI.TEXT, 0.12), false, true)
		alt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(alt_lbl)

	# 三路协同已达成的武器微徽章
	var badges: Array = row.get("badges", [])
	if not badges.is_empty():
		var bwrap := HBoxContainer.new()
		bwrap.add_theme_constant_override("separation", 4)
		vbox.add_child(bwrap)
		var limit := mini(badges.size(), 3)
		for i in limit:
			var wid := String(badges[i])
			bwrap.add_child(_pill(Catalog.weapon_display_name(wid), Catalog.primary_color(wid), false))
		if badges.size() > 3:
			bwrap.add_child(_pill("+%d" % (badges.size() - 3), UI.SECONDARY, false))

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(sp)

	if claimable:
		var btn := Chamfer.new()
		btn.name = "ClaimTaskBtn_%s" % tid
		btn.text = "领取自选武器券"
		btn.accent = UI.GOLD
		btn.custom_minimum_size = Vector2(0.0, 32.0)
		btn.pressed.connect(func(): claim_task_requested.emit(tid))
		vbox.add_child(btn)
		_claim_buttons[tid] = btn
	return card


func _draw_panel_frame() -> void:
	var w := size.x - 1.0
	var h := size.y - 1.0
	if w <= 24.0 or h <= 24.0:
		return
	var cut := 14.0
	var corners := PackedVector2Array([
		Vector2(0.5, 0.5), Vector2(w - cut, 0.5), Vector2(w, cut + 0.5),
		Vector2(w, h), Vector2(cut + 0.5, h), Vector2(0.5, h - cut),
	])
	_frame.draw_colored_polygon(corners, Color("#070e1c", 0.98))
	corners.append(corners[0])
	_frame.draw_polyline(corners, Color(UI.GOLD, 0.65), 1.6, true)
	_frame.draw_line(Vector2(1.0, 2.0), Vector2(minf(300.0, w * 0.42), 2.0), UI.GOLD, 3.0, true)


func _pill(text: String, col: Color, filled: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(col, 0.22 if filled else 0.10)
	s.border_color = Color(col, 0.78 if filled else 0.45)
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	var lbl := _label(text, 11, col.lerp(Color.WHITE, 0.22) if filled else col, filled)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lbl)
	return p


func _label(text: String, pt: int, col: Color, bold: bool = false, wrap: bool = false) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", pt)
	lbl.add_theme_color_override("font_color", col)
	if bold and BOLD != null:
		lbl.add_theme_font_override("font", BOLD)
	if wrap:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl
