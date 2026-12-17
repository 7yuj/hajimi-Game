extends RefCounted
## 技能表现层单向事件与状态契约总线（严禁包含任何战斗判定、伤害/冷却结算或存档写入）。
## 外部战斗系统或独立预览器调用 emit_skill_event / push_hud_state 驱动 VFX、SFX、HUD 与觉醒横幅；
## UI 按钮只发出 *_requested 意图信号，由战斗侧决定是否允许施放与结算。

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")

# --- 外部战斗 / 预览器 -> 表现层（只读状态推送与瞬时事件）---
signal skill_event_emitted(event: Dictionary)
signal hud_state_updated(state: Dictionary)
signal awakening_stage_changed(weapon_id: String, stage: String, payload: Dictionary)
signal leap_offer_requested(weapon_id: String, available_slots: Array, leaped_slots: Array, chapter: int)
signal presentation_reset

# --- UI / 触控 -> 外部战斗侧（只发意图，绝不自行扣资源或改存档）---
signal active_skill_requested
signal ultimate_skill_requested
signal heat_vent_requested
signal leap_choice_requested(slot: String)

const VALID_EVENTS := [
	"passive_stack",
	"passive_trigger",
	"active_cast",
	"active_tick",
	"active_end",
	"ultimate_cast",
	"ultimate_tick",
	"ultimate_end",
	"leap_unlocked",
	"awakening_start",
	"awakening_burst_to_sustain",
	"awakening_end",
	"resource_hint",
]

var last_hud_state: Dictionary = {}
var last_event: Dictionary = {}
var event_count: int = 0


func emit_skill_event(event_type: String, weapon_id: String, slot: String, leaped: bool = false, payload: Dictionary = {}) -> Dictionary:
	var normalized_type := event_type if event_type in VALID_EVENTS else "active_cast"
	var event := {
		"type": normalized_type,
		"weapon_id": weapon_id,
		"slot": slot,
		"leaped": leaped,
		"payload": payload.duplicate(true),
		"timestamp_ms": Time.get_ticks_msec(),
	}
	last_event = event
	event_count += 1
	skill_event_emitted.emit(event)
	if normalized_type == "awakening_start":
		awakening_stage_changed.emit(weapon_id, "burst", event["payload"])
	elif normalized_type == "awakening_burst_to_sustain":
		awakening_stage_changed.emit(weapon_id, "sustain", event["payload"])
	elif normalized_type == "awakening_end":
		awakening_stage_changed.emit(weapon_id, "none", event["payload"])
	return event


func push_hud_state(state: Dictionary) -> Dictionary:
	var weapon_id := String(state.get("weapon_id", "pulse_assault"))
	var leaped_slots: Array = []
	var raw_leaped: Variant = state.get("leaped_slots", [])
	if raw_leaped is Array:
		for item in raw_leaped:
			leaped_slots.append(String(item))
	var active_leaped := "active" in leaped_slots
	var default_cd := Catalog.active_cooldown(weapon_id)
	var default_charges := Catalog.active_max_charges(weapon_id, active_leaped)
	var default_cost := Catalog.ultimate_cost()
	var normalized := {
		"enabled": bool(state.get("enabled", true)),
		"weapon_id": weapon_id,
		"leaped_slots": leaped_slots,
		"passive_stacks": int(state.get("passive_stacks", 0)),
		"passive_max_stacks": int(state.get("passive_max_stacks", 0)),
		"passive_active": bool(state.get("passive_active", false)),
		"passive_ratio": clampf(float(state.get("passive_ratio", 0.0)), 0.0, 1.0),
		"passive_status": String(state.get("passive_status", "")),
		"active_cooldown": maxf(float(state.get("active_cooldown", 0.0)), 0.0),
		"active_max_cooldown": maxf(float(state.get("active_max_cooldown", default_cd)), 0.05),
		"active_charges": maxi(int(state.get("active_charges", default_charges)), 0),
		"active_max_charges": maxi(int(state.get("active_max_charges", default_charges)), 1),
		"active_ready": bool(state.get("active_ready", float(state.get("active_cooldown", 0.0)) <= 0.001 or int(state.get("active_charges", default_charges)) > 0)),
		"active_locked": bool(state.get("active_locked", false)),
		"ult_energy": clampf(float(state.get("ult_energy", 0.0)), 0.0, Catalog.energy_cap()),
		"ult_cost": maxf(float(state.get("ult_cost", default_cost)), 1.0),
		"ult_ready": bool(state.get("ult_ready", float(state.get("ult_energy", 0.0)) >= float(state.get("ult_cost", default_cost)))),
		"ult_active": bool(state.get("ult_active", false)),
		"ult_remaining": maxf(float(state.get("ult_remaining", 0.0)), 0.0),
		"awakening_stage": String(state.get("awakening_stage", "none")),
		"awakening_burst_left": maxf(float(state.get("awakening_burst_left", 0.0)), 0.0),
		"awakening_multiplier": float(state.get("awakening_multiplier", 1.0)),
		"heat_visible": bool(state.get("heat_visible", false)),
		"heat_ratio": clampf(float(state.get("heat_ratio", 0.0)), 0.0, 1.0),
		"heat_in_critical": bool(state.get("heat_in_critical", false)),
		"heat_in_perfect": bool(state.get("heat_in_perfect", false)),
		"heat_overheated": bool(state.get("heat_overheated", false)),
		"status_hint": String(state.get("status_hint", "")),
	}
	last_hud_state = normalized
	hud_state_updated.emit(normalized)
	return normalized


func request_leap_offer(weapon_id: String, available_slots: Array, leaped_slots: Array = [], chapter: int = 1) -> void:
	leap_offer_requested.emit(weapon_id, available_slots.duplicate(), leaped_slots.duplicate(), chapter)


func request_active_skill() -> void:
	active_skill_requested.emit()


func request_ultimate_skill() -> void:
	ultimate_skill_requested.emit()


func request_heat_vent() -> void:
	heat_vent_requested.emit()


func request_leap_choice(slot: String) -> void:
	leap_choice_requested.emit(slot)


func reset_battle_presentation() -> void:
	last_hud_state = {}
	last_event = {}
	presentation_reset.emit()


static func make_default_idle_state(weapon_id: String, leaped_slots: Array = []) -> Dictionary:
	var active_leaped := "active" in leaped_slots
	var charges := Catalog.active_max_charges(weapon_id, active_leaped)
	var passive: Dictionary = Catalog.skill_row(weapon_id).passive.base
	return {
		"enabled": true,
		"weapon_id": weapon_id,
		"leaped_slots": leaped_slots.duplicate(),
		"passive_stacks": 0,
		"passive_max_stacks": int(passive.get("stack_cap", passive.get("hits", 0))),
		"passive_active": false,
		"passive_ratio": 0.0,
		"passive_status": "",
		"active_cooldown": 0.0,
		"active_max_cooldown": Catalog.active_cooldown(weapon_id),
		"active_charges": charges,
		"active_max_charges": charges,
		"active_ready": true,
		"active_locked": false,
		"ult_energy": Catalog.rules().initial_energy,
		"ult_cost": Catalog.ultimate_cost(),
		"ult_ready": Catalog.rules().initial_energy >= Catalog.ultimate_cost(),
		"ult_active": false,
		"ult_remaining": 0.0,
		"awakening_stage": "none",
		"awakening_burst_left": 0.0,
		"awakening_multiplier": 1.0,
		"heat_visible": weapon_id == "curvature_laser",
		"heat_ratio": 0.0,
		"heat_in_critical": false,
		"heat_in_perfect": false,
		"heat_overheated": false,
		"status_hint": "",
	}
