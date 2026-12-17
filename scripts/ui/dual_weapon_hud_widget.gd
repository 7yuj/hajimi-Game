extends Control
## V3 局内主副武器独立 HUD 叠层（副武器状态缩略卡 + 触控模式独立切枪圆键）：
## - 零冲突叠加设计：全屏锚定且 mouse_filter = IGNORE，仅在点中副武器卡或触控切枪键时发出 swap_weapon_requested 意图
## - 纯外部状态驱动：正式局未启用或副槽为空时自动隐藏，不展示演示数值、不改战斗逻辑
## - 桌面模式紧邻底部 SkillHudBar 左侧对齐；触控模式自动移至左摇杆上方安全位、隐藏 [TAB] 键帽并在右侧弧线上沿点亮切枪圆键

signal swap_weapon_requested

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

const CARD_SIZE := Vector2(232.0, 74.0)
const SKILL_BAR_TOTAL_WIDTH := 516.0
const SKILL_BAR_GAP := 14.0
const DESKTOP_BOTTOM_MARGIN := 20.0 # 与 HudOverlay (margin_bottom=16) + SkillHudBar (内部4px) 像素级严格齐平
const SWAP_BTN_RADIUS := 34.0

const SHORT_NAMES := {
	"pulse_assault": "脉冲",
	"light_sniper": "光粒",
	"sophon_scatter": "智子",
	"curvature_laser": "曲率",
	"gravity_collapse": "引力",
	"droplet_resonance": "水滴",
	"floating_sentry": "哨兵",
	"dimensional_blockade": "二向",
}

var _state: Dictionary = {}
var _pulse_time: float = 0.0
var _card_rect := Rect2()
var _swap_btn_center := Vector2.ZERO
var _swap_btn_visible: bool = false
var _hovered_card: bool = false
var _touch_mode_override: int = -1 # -1 自动读取 InputRouter, 0 强制桌面, 1 强制触控


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	if InputRouter.has_signal("touch_mode_changed"):
		InputRouter.touch_mode_changed.connect(_on_touch_mode_changed)


func _on_touch_mode_changed(_enabled: bool) -> void:
	queue_redraw()


func set_touch_mode_override(mode: int) -> void:
	# 仅供独立预览与无头布局测试使用：-1 自动 / 0 桌面 / 1 触控
	_touch_mode_override = clampi(mode, -1, 1)
	queue_redraw()


func is_touch_mode() -> bool:
	if _touch_mode_override == 0:
		return false
	if _touch_mode_override == 1:
		return true
	return InputRouter.is_touch_ui_visible()


func apply_state(state: Dictionary) -> void:
	_state = state.duplicate(true)
	var enabled := bool(_state.get("enabled", false))
	var sec_id := String(_state.get("secondary_weapon_id", ""))
	visible = enabled and not sec_id.is_empty()
	queue_redraw()


func clear_state() -> void:
	_state.clear()
	_card_rect = Rect2()
	_swap_btn_visible = false
	visible = false
	queue_redraw()


func get_state() -> Dictionary:
	return _state.duplicate(true)


func trigger_swap_request() -> void:
	if not is_visible_in_tree():
		return
	swap_weapon_requested.emit()


func get_secondary_card_rect(vp_size: Vector2) -> Rect2:
	var touch := is_touch_mode()
	if touch:
		var inset_l := _safe_bottom_left_inset(vp_size)
		return Rect2(
			Vector2(20.0 + inset_l.x, vp_size.y - 294.0 - inset_l.y),
			CARD_SIZE
		)
	var skill_left := (vp_size.x - SKILL_BAR_TOTAL_WIDTH) * 0.5
	var x := maxf(16.0, skill_left - CARD_SIZE.x - SKILL_BAR_GAP)
	var y := vp_size.y - CARD_SIZE.y - DESKTOP_BOTTOM_MARGIN
	return Rect2(Vector2(x, y), CARD_SIZE)


func get_touch_swap_center(vp_size: Vector2) -> Vector2:
	var inset := _safe_bottom_right_inset(vp_size)
	return Vector2(vp_size.x - 110.0 - inset.x, vp_size.y - 328.0 - inset.y)


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_time += delta
	var ult_ready := bool(_state.get("secondary_ult_ready", false))
	var escort_active := bool(_state.get("escort_drone_active", false))
	var swap_cd := float(_state.get("swap_cooldown", 0.0))
	var summon_left := float(_state.get("summon_remaining", 0.0))
	if ult_ready or escort_active or swap_cd > 0.0 or summon_left > 0.0:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var vp := get_viewport_rect().size
	_card_rect = get_secondary_card_rect(vp)
	_swap_btn_visible = is_touch_mode()
	_swap_btn_center = get_touch_swap_center(vp)

	if event is InputEventMouseMotion:
		var next_hover := _card_rect.has_point(event.position)
		if next_hover != _hovered_card:
			_hovered_card = next_hover
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _hit_test(event.position):
			swap_weapon_requested.emit()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed:
		if _hit_test(event.position):
			swap_weapon_requested.emit()
			get_viewport().set_input_as_handled()


func _hit_test(pos: Vector2) -> bool:
	if _swap_btn_visible and pos.distance_to(_swap_btn_center) <= SWAP_BTN_RADIUS * 1.15:
		return true
	if _card_rect.has_point(pos):
		return true
	return false


func _draw() -> void:
	if not visible or _state.is_empty():
		return
	var sec_id := String(_state.get("secondary_weapon_id", ""))
	if sec_id.is_empty():
		return
	var vp := get_viewport_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		vp = Vector2(1280.0, 720.0)
	var font: Font = BOLD if BOLD != null else ThemeDB.fallback_font
	var touch := is_touch_mode()

	_card_rect = get_secondary_card_rect(vp)
	_swap_btn_visible = touch
	_swap_btn_center = get_touch_swap_center(vp)

	_draw_secondary_card(_card_rect, sec_id, font, touch)
	if touch:
		_draw_touch_swap_button(_swap_btn_center, sec_id, font)


func _draw_secondary_card(rect: Rect2, sec_id: String, font: Font, touch: bool) -> void:
	var c1 := Catalog.primary_color(sec_id)
	var pal := Catalog.palette(sec_id)
	var swap_cd := maxf(float(_state.get("swap_cooldown", 0.0)), 0.0)
	var swap_max := maxf(float(_state.get("swap_max_cooldown", 0.8)), 0.05)
	var act_cd := maxf(float(_state.get("secondary_active_cooldown", 0.0)), 0.0)
	var act_charges := int(_state.get("secondary_active_charges", 1))
	var act_max_charges := int(_state.get("secondary_active_max_charges", 1))
	var act_ready := bool(_state.get("secondary_active_ready", act_cd <= 0.001))
	var ult_energy := clampf(float(_state.get("secondary_ult_energy", 0.0)), 0.0, 100.0)
	var ult_cost := maxf(float(_state.get("secondary_ult_cost", 100.0)), 1.0)
	var ult_ratio := clampf(ult_energy / ult_cost, 0.0, 1.0)
	var ult_ready := bool(_state.get("secondary_ult_ready", ult_energy >= ult_cost - 0.001))
	var escort_active := bool(_state.get("escort_drone_active", false))
	var escort_pct := int(round(float(_state.get("escort_damage_scale", 0.4)) * 100.0))
	var summon_label := String(_state.get("summon_label", ""))
	var summon_left := maxf(float(_state.get("summon_remaining", 0.0)), 0.0)
	var cooling_ratio := clampf(float(_state.get("secondary_heat_ratio", 0.0)), 0.0, 1.0)
	var is_cooling := bool(_state.get("secondary_heat_cooling", false)) and cooling_ratio > 0.01

	var pulse := 0.5 + 0.5 * sin(_pulse_time * 5.2)
	var border := UI.GOLD if ult_ready else (c1 if _hovered_card else Color(c1, 0.70))
	var bg := Color("#0a1426", 0.92)
	if ult_ready:
		bg = Color("#16192c", 0.95)

	var cut := 10.0
	var p := rect.position
	var e := rect.end
	var poly := PackedVector2Array([
		Vector2(p.x, p.y), Vector2(e.x - cut, p.y), Vector2(e.x, p.y + cut),
		Vector2(e.x, e.y), Vector2(p.x + cut, e.y), Vector2(p.x, e.y - cut),
	])
	draw_colored_polygon(poly, bg)
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, border, 2.0 if (ult_ready or _hovered_card) else 1.2, true)
	draw_line(Vector2(p.x + 2.0, p.y + 1.5), Vector2(p.x + 56.0, p.y + 1.5), UI.GOLD if ult_ready else c1, 2.6, true)

	# 顶部行：副槽标记 + 武器名 + [TAB]（仅桌面）
	var slot_badge := Rect2(p.x + 8.0, p.y + 6.0, 32.0, 16.0)
	var slot_label := "主槽" if _state.get("standby_slot") == "primary" else "副槽"
	draw_rect(slot_badge, Color(UI.MINT, 0.22), true)
	draw_rect(slot_badge, Color(UI.MINT, 0.72), false, 1.0)
	draw_string(font, Vector2(slot_badge.position.x, slot_badge.position.y + 12.0), slot_label, HORIZONTAL_ALIGNMENT_CENTER, slot_badge.size.x, 10, UI.MINT)

	var name_txt := "%s %s" % [String(pal.get("glyph", "◈")), Catalog.weapon_display_name(sec_id)]
	draw_string_outline(font, Vector2(p.x + 45.0, p.y + 19.0), name_txt, HORIZONTAL_ALIGNMENT_LEFT, 134.0, 13, 3, Color(0.02, 0.04, 0.09, 0.92))
	draw_string(font, Vector2(p.x + 45.0, p.y + 19.0), name_txt, HORIZONTAL_ALIGNMENT_LEFT, 134.0, 13, c1.lerp(Color.WHITE, 0.22))

	if not touch:
		var key_rect := Rect2(e.x - 46.0, p.y + 6.0, 36.0, 16.0)
		draw_rect(key_rect, Color(UI.CYAN, 0.14), true)
		draw_rect(key_rect, Color(UI.CYAN, 0.55), false, 1.0)
		draw_string(font, Vector2(key_rect.position.x, key_rect.position.y + 12.0), "TAB", HORIZONTAL_ALIGNMENT_CENTER, key_rect.size.x, 10, UI.TEXT)

	# 中间行：主动状态 + 特殊徽标（护航 40% / 限时留场 / 缓降温）
	var act_txt := "主动就绪" if act_ready else ("主动 %.1fs" % act_cd)
	if act_max_charges > 1:
		if act_charges <= 0 and act_cd > 0.05:
			act_txt = "主动 0/%d (%.1fs)" % [act_max_charges, act_cd]
		else:
			act_txt = "主动 %d/%d" % [act_charges, act_max_charges]
	var act_col := UI.MINT if act_ready else UI.AMBER
	draw_string(font, Vector2(p.x + 9.0, p.y + 39.0), act_txt, HORIZONTAL_ALIGNMENT_LEFT, 108.0, 11, act_col)

	var tag_txt := ""
	var tag_col := c1
	if escort_active:
		tag_txt = "护航 %d%%" % escort_pct
		tag_col = Color("#38D6C4").lerp(Color.WHITE, 0.18 * pulse)
	elif summon_left > 0.05 and not summon_label.is_empty():
		tag_txt = "%s %.1fs" % [summon_label, summon_left]
		tag_col = UI.CYAN
	elif is_cooling:
		tag_txt = "缓降温 %d%%" % int(round(cooling_ratio * 100.0))
		tag_col = UI.AMBER

	if not tag_txt.is_empty():
		var measured_w := font.get_string_size(tag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 14.0
		var badge_w := clampf(measured_w, 92.0, 112.0)
		var b_rect := Rect2(e.x - badge_w - 8.0, p.y + 26.0, badge_w, 16.0)
		draw_rect(b_rect, Color(tag_col, 0.22), true)
		draw_rect(b_rect, Color(tag_col, 0.78), false, 1.0)
		draw_string(font, Vector2(b_rect.position.x, b_rect.position.y + 12.0), tag_txt, HORIZONTAL_ALIGNMENT_CENTER, b_rect.size.x, 10, tag_col.lerp(Color.WHITE, 0.28))

	# 底部行：加高至 20px 的独立终极能量条；满能亮金底用深空暗字，浅色流派充能中压深底条并留顶边流派高光保 AAA 对比度
	var bar_rect := Rect2(p.x + 10.0, e.y - 25.0, rect.size.x - 20.0, 19.0)
	draw_rect(bar_rect, Color("#131e33", 0.96), true)
	var bar_fill_col := Color("#F4CC52").lerp(Color("#FFE484"), 0.25 * pulse) if ult_ready else c1.darkened(0.48 if c1.get_luminance() > 0.52 else 0.16)
	var fill_w := bar_rect.size.x * ult_ratio
	if fill_w > 0.5:
		draw_rect(Rect2(bar_rect.position, Vector2(fill_w, bar_rect.size.y)), bar_fill_col, true)
		if not ult_ready:
			draw_line(bar_rect.position + Vector2(0.0, 1.0), bar_rect.position + Vector2(fill_w, 1.0), c1, 2.0, true)
	draw_rect(bar_rect, Color(UI.GOLD if ult_ready else c1, 0.78), false, 1.2)

	var ult_lbl := "独立终极就绪 · 100%" if ult_ready else ("%s终极 %d%%" % [slot_label, int(round(ult_ratio * 100.0))])
	var text_y := bar_rect.position.y + 13.5
	if ult_ready:
		draw_string(font, Vector2(bar_rect.position.x, text_y), ult_lbl, HORIZONTAL_ALIGNMENT_CENTER, bar_rect.size.x, 11, Color("#0A101E"))
	else:
		draw_string_outline(font, Vector2(bar_rect.position.x, text_y), ult_lbl, HORIZONTAL_ALIGNMENT_CENTER, bar_rect.size.x, 11, 3, Color(0.02, 0.04, 0.09, 0.96))
		draw_string(font, Vector2(bar_rect.position.x, text_y), ult_lbl, HORIZONTAL_ALIGNMENT_CENTER, bar_rect.size.x, 11, Color.WHITE)

	# 切枪 0.8s 冷却覆盖层
	if swap_cd > 0.001:
		var frac := clampf(swap_cd / swap_max, 0.0, 1.0)
		draw_rect(Rect2(p.x, p.y, rect.size.x * frac, rect.size.y), Color(0.03, 0.06, 0.12, 0.56), true)
		var cd_txt := "切枪 %.1fs" % swap_cd
		draw_string_outline(font, Vector2(p.x, p.y + rect.size.y * 0.56), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 14, 3, Color(0.02, 0.04, 0.08, 0.95))
		draw_string(font, Vector2(p.x, p.y + rect.size.y * 0.56), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 14, UI.GOLD)


func _draw_touch_swap_button(center: Vector2, sec_id: String, font: Font) -> void:
	var c1 := Catalog.primary_color(sec_id)
	var swap_cd := maxf(float(_state.get("swap_cooldown", 0.0)), 0.0)
	var swap_max := maxf(float(_state.get("swap_max_cooldown", 0.8)), 0.05)
	var ult_energy := clampf(float(_state.get("secondary_ult_energy", 0.0)), 0.0, 100.0)
	var ult_cost := maxf(float(_state.get("secondary_ult_cost", 100.0)), 1.0)
	var ult_ratio := clampf(ult_energy / ult_cost, 0.0, 1.0)
	var ult_ready := bool(_state.get("secondary_ult_ready", ult_energy >= ult_cost - 0.001))
	var act_ready := bool(_state.get("secondary_active_ready", true))
	var pulse := 0.5 + 0.5 * sin(_pulse_time * 5.2)

	draw_circle(center, SWAP_BTN_RADIUS, Color(c1, 0.34 if swap_cd <= 0.001 else 0.16))
	draw_arc(center, SWAP_BTN_RADIUS, 0.0, TAU, 32, UI.GOLD if ult_ready else Color(c1, 0.82), 2.4)
	if ult_ratio > 0.01:
		draw_arc(center, SWAP_BTN_RADIUS - 4.0, -PI * 0.5, -PI * 0.5 + TAU * ult_ratio, 28, UI.GOLD.lerp(Color.WHITE, 0.25 * pulse) if ult_ready else c1, 3.0)

	if act_ready:
		draw_circle(center + Vector2(SWAP_BTN_RADIUS * 0.68, -SWAP_BTN_RADIUS * 0.68), 5.0, UI.MINT)

	if swap_cd > 0.001:
		var prog := clampf(1.0 - swap_cd / swap_max, 0.0, 1.0)
		draw_arc(center, SWAP_BTN_RADIUS - 8.0, -PI * 0.5, -PI * 0.5 + TAU * prog, 24, UI.AMBER, 2.5)
		draw_string_outline(font, center + Vector2(-24.0, 5.0), "%.1fs" % swap_cd, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 13, 3, Color(0.02, 0.04, 0.08, 0.95))
		draw_string(font, center + Vector2(-24.0, 5.0), "%.1fs" % swap_cd, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 13, UI.AMBER)
	else:
		var short_nm := String(SHORT_NAMES.get(sec_id, "副枪"))
		var sub_col := UI.GOLD.lerp(Color.WHITE, 0.35) if ult_ready else c1.lerp(Color.WHITE, 0.78)
		draw_string_outline(font, center + Vector2(-26.0, -2.0), "切枪", HORIZONTAL_ALIGNMENT_CENTER, 52.0, 12, 3, Color(0.01, 0.02, 0.06, 0.98))
		draw_string(font, center + Vector2(-26.0, -2.0), "切枪", HORIZONTAL_ALIGNMENT_CENTER, 52.0, 12, Color.WHITE)
		draw_string_outline(font, center + Vector2(-26.0, 14.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, 52.0, 12, 3, Color(0.01, 0.02, 0.06, 0.98))
		draw_string(font, center + Vector2(-26.0, 14.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, 52.0, 12, sub_col)


func _safe_bottom_right_inset(vp: Vector2) -> Vector2:
	if not OS.has_feature("mobile"):
		return Vector2.ZERO
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return Vector2.ZERO
	var win := Rect2(Vector2(DisplayServer.window_get_position()), win_size)
	var safe := Rect2(InputRouter.get_safe_area_rect()).intersection(win)
	if not safe.has_area():
		return Vector2.ZERO
	var to_ui := vp / win_size
	return Vector2(maxf(0.0, (win.end.x - safe.end.x) * to_ui.x), maxf(0.0, (win.end.y - safe.end.y) * to_ui.y))


func _safe_bottom_left_inset(vp: Vector2) -> Vector2:
	if not OS.has_feature("mobile"):
		return Vector2.ZERO
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return Vector2.ZERO
	var win := Rect2(Vector2(DisplayServer.window_get_position()), win_size)
	var safe := Rect2(InputRouter.get_safe_area_rect()).intersection(win)
	if not safe.has_area():
		return Vector2.ZERO
	var to_ui := vp / win_size
	return Vector2(maxf(0.0, (safe.position.x - win.position.x) * to_ui.x), maxf(0.0, (win.end.y - safe.end.y) * to_ui.y))
