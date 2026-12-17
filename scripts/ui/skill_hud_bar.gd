extends Control
## V3 战斗技能 HUD 条（底部居中，纯外部状态驱动）：
## - 展示被动（叠层/触发状态）、主动（冷却/充能/就绪）、终极（0-100 能量环/激活状态）与曲率热量微条
## - 按钮点击仅发出 *_requested 意图信号，绝不自行扣除冷却、能量或修改战斗逻辑
## - 正式局未推送技能状态时保持隐藏，不展示演示/虚假数值

signal active_skill_requested
signal ultimate_skill_requested
signal heat_vent_requested

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

var _state: Dictionary = {}
var _pulse_time: float = 0.0
var _active_rect := Rect2()
var _ult_rect := Rect2()
var _heat_rect := Rect2()
var _passive_rect := Rect2()
var _hover_slot: String = ""
var _status_flash_timer: float = 0.0
var _status_flash_text: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(520.0, 108.0)
	visible = false


func apply_state(state: Dictionary) -> void:
	_state = state.duplicate(true)
	var enabled := bool(_state.get("enabled", false))
	visible = enabled
	var hint := String(_state.get("status_hint", ""))
	if not hint.is_empty():
		_status_flash_text = hint
		_status_flash_timer = 1.8
	queue_redraw()


func clear_state() -> void:
	_state.clear()
	_status_flash_timer = 0.0
	_status_flash_text = ""
	visible = false
	queue_redraw()


func get_state() -> Dictionary:
	return _state.duplicate(true)


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_time += delta
	if _status_flash_timer > 0.0:
		_status_flash_timer = maxf(_status_flash_timer - delta, 0.0)
	if bool(_state.get("ult_ready", false)) or bool(_state.get("ult_active", false)) or bool(_state.get("passive_active", false)) or _status_flash_timer > 0.0:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		var pos: Vector2 = event.position
		var next_hover := ""
		if _active_rect.has_point(pos):
			next_hover = "active"
		elif _ult_rect.has_point(pos):
			next_hover = "ultimate"
		elif _heat_rect.has_area() and _heat_rect.has_point(pos):
			next_hover = "heat"
		if next_hover != _hover_slot:
			_hover_slot = next_hover
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not _hover_slot.is_empty() else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_handle_tap(event.position)
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		_handle_tap(event.position)
		accept_event()


func _handle_tap(pos: Vector2) -> void:
	if _active_rect.has_point(pos):
		active_skill_requested.emit()
	elif _ult_rect.has_point(pos):
		ultimate_skill_requested.emit()
	elif _heat_rect.has_area() and _heat_rect.has_point(pos):
		heat_vent_requested.emit()


func trigger_active_request() -> void:
	active_skill_requested.emit()


func trigger_ultimate_request() -> void:
	ultimate_skill_requested.emit()


func _draw() -> void:
	if not visible or _state.is_empty():
		return
	var wid := String(_state.get("weapon_id", "pulse_assault"))
	var leaped_slots: Array = _state.get("leaped_slots", [])
	var accent := Catalog.primary_color(wid)
	var accent2 := Catalog.secondary_color(wid)
	var font: Font = BOLD if BOLD != null else ThemeDB.fallback_font

	var w := size.x
	var h := size.y
	var card_h := 74.0
	var base_y := h - card_h - 4.0
	var touch_mode := InputRouter.is_touch_ui_visible()

	var p_w := 140.0
	var a_w := 152.0
	var u_w := 204.0
	var gap := 10.0
	var total_w := p_w + a_w + u_w + gap * 2.0
	var start_x := (w - total_w) * 0.5

	_passive_rect = Rect2(start_x, base_y, p_w, card_h)
	_active_rect = Rect2(start_x + p_w + gap, base_y, a_w, card_h)
	_ult_rect = Rect2(start_x + p_w + a_w + gap * 2.0, base_y, u_w, card_h)
	_heat_rect = Rect2()

	# 顶部状态提示或曲率热量条
	if bool(_state.get("heat_visible", false)):
		_heat_rect = Rect2(start_x, base_y - 26.0, total_w, 20.0)
		_draw_heat_bar(_heat_rect, accent, accent2, font, touch_mode)
	elif _status_flash_timer > 0.0 and not _status_flash_text.is_empty():
		var alpha := clampf(_status_flash_timer, 0.0, 1.0)
		draw_string_outline(font, Vector2(start_x, base_y - 8.0), _status_flash_text, HORIZONTAL_ALIGNMENT_CENTER, total_w, 13, 3, Color(0.02, 0.04, 0.08, 0.9 * alpha))
		draw_string(font, Vector2(start_x, base_y - 8.0), _status_flash_text, HORIZONTAL_ALIGNMENT_CENTER, total_w, 13, Color(UI.GOLD, alpha))

	_draw_passive_slot(_passive_rect, wid, "passive" in leaped_slots, accent, accent2, font)
	_draw_active_slot(_active_rect, wid, "active" in leaped_slots, accent, accent2, font, touch_mode)
	_draw_ultimate_slot(_ult_rect, wid, "ultimate" in leaped_slots, accent, accent2, font, touch_mode)


func _draw_slot_shell(rect: Rect2, border_col: Color, bg_col: Color, leaped: bool, highlighted: bool) -> void:
	var cut := 10.0
	var p := rect.position
	var e := rect.end
	var poly := PackedVector2Array([
		Vector2(p.x, p.y), Vector2(e.x - cut, p.y), Vector2(e.x, p.y + cut),
		Vector2(e.x, e.y), Vector2(p.x + cut, e.y), Vector2(p.x, e.y - cut),
	])
	draw_colored_polygon(poly, bg_col)
	var line := poly.duplicate()
	line.append(poly[0])
	draw_polyline(line, border_col, 2.0 if highlighted else 1.2, true)
	draw_line(Vector2(p.x + 1.0, p.y + 1.5), Vector2(p.x + 36.0, p.y + 1.5), UI.GOLD if leaped else border_col, 2.5, true)


func _draw_passive_slot(rect: Rect2, wid: String, leaped: bool, c1: Color, c2: Color, font: Font) -> void:
	var active := bool(_state.get("passive_active", false))
	var stacks := int(_state.get("passive_stacks", 0))
	var max_s := int(_state.get("passive_max_stacks", 0))
	var ratio := float(_state.get("passive_ratio", 0.0))
	var border := UI.GOLD if leaped else (c1 if active else Color(UI.SECONDARY, 0.55))
	var bg := Color("#101b30", 0.90) if active else Color("#0a1222", 0.84)
	_draw_slot_shell(rect, border, bg, leaped, active)

	var p := rect.position
	var title := Catalog.skill_name(wid, "passive", leaped, false)
	draw_string(font, p + Vector2(10.0, 19.0), "被动" + (" ★" if leaped else ""), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 20.0, 11, UI.GOLD if leaped else UI.SECONDARY)
	draw_string(font, p + Vector2(10.0, 39.0), title, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 20.0, 14, UI.TEXT)

	var bar := Rect2(p.x + 10.0, p.y + 50.0, rect.size.x - 20.0, 6.0)
	draw_rect(bar, Color("#1b2842", 0.9))
	var fill_ratio := ratio if max_s <= 0 else clampf(float(stacks) / float(maxi(max_s, 1)), 0.0, 1.0)
	if fill_ratio > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * fill_ratio, bar.size.y)), c2 if active else c1)

	var status_txt := String(_state.get("passive_status", ""))
	if status_txt.is_empty():
		status_txt = "层数 %d/%d" % [stacks, max_s] if max_s > 0 else ("激活中" if active else "常驻")
	draw_string(font, p + Vector2(10.0, 68.0), status_txt, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 20.0, 11, c1 if active else UI.SECONDARY)


func _draw_active_slot(rect: Rect2, wid: String, leaped: bool, c1: Color, c2: Color, font: Font, touch_mode: bool = false) -> void:
	var cd := float(_state.get("active_cooldown", 0.0))
	var max_cd := maxf(float(_state.get("active_max_cooldown", Catalog.active_cooldown(wid))), 0.05)
	var charges := int(_state.get("active_charges", 1))
	var max_charges := maxi(int(_state.get("active_max_charges", 1)), 1)
	var ready := bool(_state.get("active_ready", cd <= 0.001 or charges > 0)) and not bool(_state.get("active_locked", false))
	var hovered := _hover_slot == "active"

	var border := UI.GOLD if (leaped and ready) else (c1 if ready else Color(UI.MUTED, 0.55))
	var bg := Color("#122238", 0.92) if (ready or hovered) else Color("#0a111f", 0.86)
	_draw_slot_shell(rect, border, bg, leaped, ready or hovered)

	var p := rect.position
	if not ready and cd > 0.0:
		var frac := clampf(cd / max_cd, 0.0, 1.0)
		draw_rect(Rect2(p.x + 2.0, p.y + rect.size.y * (1.0 - frac), rect.size.x - 4.0, rect.size.y * frac), Color("#040812", 0.56))

	var key_badge := ("主动" if touch_mode else "[Q] 主动") + (" ★" if leaped else "")
	draw_string(font, p + Vector2(10.0, 19.0), key_badge, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 20.0, 11, c1 if ready else UI.MUTED)
	if max_charges > 1:
		draw_string(font, p + Vector2(10.0, 19.0), "×%d/%d" % [charges, max_charges], HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 20.0, 12, UI.GOLD if charges > 0 else UI.MUTED)

	var title := Catalog.skill_name(wid, "active", leaped, false)
	var title_sz := 13 if title.length() >= 6 else 15
	draw_string(font, p + Vector2(10.0, 41.0), title, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 18.0, title_sz, UI.TEXT if ready else UI.SECONDARY)

	var foot_txt := ("就绪" if touch_mode else "就绪 · 点击/Q 施放") if ready else "冷却 %.1fs" % cd
	draw_string(font, p + Vector2(10.0, 64.0), foot_txt, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 18.0, 12, c2 if ready else UI.AMBER)


func _draw_ultimate_slot(rect: Rect2, wid: String, leaped: bool, c1: Color, c2: Color, font: Font, touch_mode: bool = false) -> void:
	var energy := float(_state.get("ult_energy", 0.0))
	var cost := maxf(float(_state.get("ult_cost", Catalog.ultimate_cost())), 1.0)
	var ratio := clampf(energy / cost, 0.0, 1.0)
	var ready := bool(_state.get("ult_ready", energy >= cost))
	var active := bool(_state.get("ult_active", false))
	var rem := float(_state.get("ult_remaining", 0.0))
	var pulse := 0.5 + 0.5 * sin(_pulse_time * 6.0)

	var border := UI.GOLD if (ready or active) else Color(c1, 0.45)
	if ready:
		border = border.lerp(c2, pulse * 0.45)
	var bg := Color("#1b1f38", 0.94) if (ready or active) else Color("#0a1222", 0.86)
	_draw_slot_shell(rect, border, bg, leaped, ready or active or _hover_slot == "ultimate")

	var p := rect.position
	# 左侧能量圆环
	var center := Vector2(p.x + 28.0, p.y + rect.size.y * 0.5 + 2.0)
	var r := 20.0
	draw_arc(center, r, 0.0, TAU, 28, Color("#1b2842", 0.95), 4.0)
	if ratio > 0.001:
		var arc_col := UI.GOLD if (ready or active) else c1
		draw_arc(center, r, -PI * 0.5, -PI * 0.5 + TAU * ratio, 28, arc_col, 4.2)
	var pct_txt := "满" if ready else ("%d" % int(roundf(energy)))
	draw_string(font, center + Vector2(-18.0, 5.0), pct_txt, HORIZONTAL_ALIGNMENT_CENTER, 36.0, 13, UI.GOLD if ready else UI.TEXT)

	var tx := p.x + 56.0
	var tw := rect.size.x - 64.0
	draw_string(font, Vector2(tx, p.y + 19.0), ("终极" if touch_mode else "[F] 终极") + (" ★" if leaped else ""), HORIZONTAL_ALIGNMENT_LEFT, tw, 11, UI.GOLD if (ready or leaped) else UI.AMBER)
	var title := Catalog.raw_skill_name(wid, "ultimate", leaped)
	var title_sz := 13 if title.length() >= 6 else 15
	draw_string(font, Vector2(tx, p.y + 41.0), title, HORIZONTAL_ALIGNMENT_LEFT, tw, title_sz, UI.TEXT if (ready or active) else UI.SECONDARY)

	var sub_txt := "运行中 %.1fs" % rem if active else (("满能就绪" if touch_mode else "就绪 · 按 F 释放") if ready else "能量 %d / %d" % [int(roundf(energy)), int(roundf(cost))])
	draw_string(font, Vector2(tx, p.y + 64.0), sub_txt, HORIZONTAL_ALIGNMENT_LEFT, tw, 11, UI.GOLD if (ready or active) else UI.SECONDARY)


func _draw_heat_bar(rect: Rect2, c_cool: Color, c_hot: Color, font: Font, touch_mode: bool = false) -> void:
	var ratio := clampf(float(_state.get("heat_ratio", 0.0)), 0.0, 1.0)
	var perfect := bool(_state.get("heat_in_perfect", false))
	var overheated := bool(_state.get("heat_overheated", false))
	draw_rect(rect, Color("#060c1a", 0.94))
	draw_rect(rect, Color(UI.AMBER if overheated else c_cool, 0.72), false, 1.2)
	var heat: Dictionary = Catalog.skill_row("curvature_laser").passive.base
	var z_start: float = rect.position.x + 2.0 + (rect.size.x - 4.0) * heat.perfect_low
	var z_w: float = (rect.size.x - 4.0) * (heat.perfect_high - heat.perfect_low)
	var fill_col := UI.RED if overheated else (Color("#2798C8").lerp(Color("#D4B048"), 0.55) if perfect else c_cool.lerp(c_hot, ratio * 0.65))
	draw_rect(Rect2(rect.position.x + 2.0, rect.position.y + 2.0, (rect.size.x - 4.0) * ratio, rect.size.y - 4.0), fill_col)
	draw_rect(Rect2(z_start, rect.position.y + 1.0, z_w, rect.size.y - 2.0), Color(UI.GOLD, 0.88), false, 1.5)
	var vent_key := "" if touch_mode else " [R]"
	var label := "过热停机" if overheated else ("完美泄热窗%s · %d%%" % [vent_key, int(roundf(ratio * 100.0))] if perfect else "曲率热量 %d%%" % int(roundf(ratio * 100.0)))
	draw_string_outline(font, rect.position + Vector2(8.0, 14.5), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 12, 3, Color(0.02, 0.04, 0.08, 0.98))
	draw_string(font, rect.position + Vector2(8.0, 14.5), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 12, UI.TEXT)
