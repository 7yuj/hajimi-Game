extends Control
## V3 终章完全觉醒免弹窗提示与持续状态指示器：
## - 阶段 burst（前 10 战斗秒 ×2.0）：顶中展开高光航电横幅 + 四角极窄光边脉冲（不遮挡场地中央与预警），2.6s 后自动收为紧凑胶囊
## - 阶段 sustain（10 秒后 ×1.5 至局末）：切换为沉稳常驻青金胶囊
## - 阶段 none / reset：干净归零隐藏

const UI := preload("res://scripts/ui/ui_tokens.gd")
const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")

var _stage: String = "none"
var _weapon_id: String = "pulse_assault"
var _final_slot: String = "ultimate"
var _burst_left: float = 0.0
var _burst_total: float = Catalog.rules().burst_seconds
var _banner_timer: float = 0.0
var _pulse: float = 0.0
var _accent: Color = UI.CYAN
var _boss_visible: bool = false


func set_boss_visible(shown: bool) -> void:
	if _boss_visible == shown:
		return
	_boss_visible = shown
	if visible:
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func show_awakening_start(weapon_id: String, payload: Dictionary = {}) -> void:
	_weapon_id = weapon_id
	_accent = Catalog.primary_color(weapon_id)
	_stage = "burst"
	_final_slot = String(payload.get("final_slot", "ultimate"))
	var rules := Catalog.rules()
	_burst_total = maxf(float(payload.get("burst_seconds", rules.burst_seconds)), 0.1)
	_burst_left = float(payload.get("burst_left", _burst_total))
	_banner_timer = 2.8
	visible = true
	queue_redraw()


func show_awakening_sustain(weapon_id: String, _payload: Dictionary = {}) -> void:
	_weapon_id = weapon_id
	_accent = Catalog.primary_color(weapon_id)
	_stage = "sustain"
	_burst_left = 0.0
	_banner_timer = 1.6
	visible = true
	queue_redraw()


func update_burst_remaining(seconds_left: float) -> void:
	if _stage == "burst":
		_burst_left = maxf(seconds_left, 0.0)
		queue_redraw()


func reset() -> void:
	_stage = "none"
	_burst_left = 0.0
	_banner_timer = 0.0
	visible = false
	queue_redraw()


func get_stage() -> String:
	return _stage


func _process(delta: float) -> void:
	if not visible or _stage == "none":
		return
	_pulse += delta
	if _banner_timer > 0.0:
		_banner_timer = maxf(_banner_timer - delta, 0.0)
	queue_redraw()


func _draw() -> void:
	if not visible or _stage == "none":
		return
	var vp := size
	if vp.x < 64.0 or vp.y < 64.0:
		vp = get_viewport_rect().size
	var safe := InputRouter.get_safe_viewport_rect(vp)
	var safe_cx := safe.position.x + safe.size.x * 0.5
	var font: Font = BOLD if BOLD != null else ThemeDB.fallback_font
	var awak := Catalog.build_awakening_entry(_weapon_id)
	var burst_mult := Catalog._num(awak["burst_multiplier"])
	var sustain_mult := Catalog._num(awak["sustain_multiplier"])
	var wave := 0.5 + 0.5 * sin(_pulse * 5.2)

	# 清晰可见的屏幕安全区四角窄边航电光饰（避开左挖孔与右上角 FPS/DC）
	var corner_col := UI.GOLD.lerp(_accent, 0.25) if _stage == "burst" else _accent
	var edge_a := (0.62 + 0.28 * wave) if _stage == "burst" else 0.42
	var col := Color(corner_col, edge_a)
	var glow := Color(corner_col, edge_a * 0.24)
	var leg := 34.0 if _stage == "burst" else 24.0
	var frame := safe.grow(-4.0)
	for corner in [
		[Vector2(frame.position.x, frame.position.y), Vector2(1, 0), Vector2(0, 1)],
		[Vector2(frame.end.x, frame.position.y), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(frame.position.x, frame.end.y), Vector2(1, 0), Vector2(0, -1)],
		[Vector2(frame.end.x, frame.end.y), Vector2(-1, 0), Vector2(0, -1)],
	]:
		var c: Vector2 = corner[0]
		var dx: Vector2 = corner[1]
		var dy: Vector2 = corner[2]
		draw_line(c, c + dx * (leg + 8.0), glow, 6.0, true)
		draw_line(c, c + dy * (leg + 8.0), glow, 6.0, true)
		draw_line(c, c + dx * leg, col, 3.0, true)
		draw_line(c, c + dy * leg, col, 3.0, true)

	# 顶部居中紧凑常驻胶囊（与顶中标题/Boss血条共享安全区中轴）
	var pill_w := 396.0
	var pill_h := 32.0
	var pill_y := safe.position.y + (98.0 if _boss_visible else 46.0)
	var pill_rect := Rect2(safe_cx - pill_w * 0.5, pill_y, pill_w, pill_h)
	var border_col := UI.GOLD if _stage == "burst" else _accent
	draw_rect(pill_rect, Color("#0a1222", 0.90))
	draw_rect(pill_rect, Color(border_col, 0.90), false, 1.8)
	if _stage == "burst":
		var ratio := clampf(_burst_left / maxf(_burst_total, 0.1), 0.0, 1.0)
		draw_rect(Rect2(pill_rect.position.x + 2.0, pill_rect.end.y - 4.0, (pill_rect.size.x - 4.0) * ratio, 3.0), UI.GOLD)
		var txt := "完全觉醒 · %s · 爆发 ×%s (%.1fs)" % [String(awak["name"]), burst_mult, _burst_left]
		draw_string(font, pill_rect.position + Vector2(8.0, 21.0), txt, HORIZONTAL_ALIGNMENT_CENTER, pill_w - 16.0, 13, UI.GOLD)
	else:
		var txt := "完全觉醒 · %s · 持续增幅 ×%s" % [String(awak["name"]), sustain_mult]
		draw_string(font, pill_rect.position + Vector2(8.0, 21.0), txt, HORIZONTAL_ALIGNMENT_CENTER, pill_w - 16.0, 13, _accent.lerp(UI.TEXT, 0.25))

	# 阶段转换瞬间高光横幅（顶部居中安全带，自动淡出）
	if _banner_timer > 0.0:
		var alpha := clampf(_banner_timer * 1.6, 0.0, 1.0)
		var bw := 540.0
		var bh := 72.0 if _stage == "burst" else 46.0
		var brect := Rect2(safe_cx - bw * 0.5, pill_rect.end.y + 8.0, bw, bh)
		draw_rect(brect, Color("#081020", 0.92 * alpha))
		draw_rect(brect, Color(border_col, 0.92 * alpha), false, 2.0)
		if _stage == "burst":
			var final_name := Catalog.skill_name(_weapon_id, _final_slot, true, _final_slot == "ultimate")
			draw_string(font, brect.position + Vector2(12.0, 28.0), "★ 完全觉醒 · %s ★" % String(awak["name"]), HORIZONTAL_ALIGNMENT_CENTER, bw - 24.0, 21, Color(UI.GOLD, alpha))
			draw_string(font, brect.position + Vector2(12.0, 53.0), "已自动跃升「%s」· 主动刷新 · 终极 100%% · 全伤害 ×%s" % [final_name, burst_mult], HORIZONTAL_ALIGNMENT_CENTER, bw - 24.0, 13, Color(UI.TEXT, alpha))
		else:
			draw_string(font, brect.position + Vector2(12.0, 29.0), "觉醒爆发转入持续阶段 · 全伤害 ×%s 至局末" % sustain_mult, HORIZONTAL_ALIGNMENT_CENTER, bw - 24.0, 16, Color(_accent.lerp(UI.TEXT, 0.2), alpha))
