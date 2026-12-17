extends Node
## 零依赖程序化科幻音效合成器（V3 技能扩展版）：
## 16-bit PCM AudioStreamWAV 缓存；双声道池隔离高频普攻与高优先级技能/觉醒音效；headless 模式自动静默。

const Catalog := preload("res://scripts/vfx/skill_vfx_catalog.gd")

const SAMPLE_RATE := 22050
const POOL_SIZE := 8
const PRIORITY_POOL_SIZE := 6

const PRESETS := {
	"pulse": {"f0": 720.0, "f1": 280.0, "dur": 0.07, "noise": 0.08},
	"sniper": {"f0": 1150.0, "f1": 180.0, "dur": 0.16, "noise": 0.14},
	"scatter": {"f0": 420.0, "f1": 130.0, "dur": 0.11, "noise": 0.32},
	"beam": {"f0": 560.0, "f1": 620.0, "dur": 0.06, "noise": 0.04},
	"singularity": {"f0": 260.0, "f1": 90.0, "dur": 0.20, "noise": 0.12},
	"ricochet": {"f0": 1380.0, "f1": 880.0, "dur": 0.08, "noise": 0.04},
	"drone_mark": {"f0": 860.0, "f1": 1120.0, "dur": 0.07, "noise": 0.03},
	"drone_shot": {"f0": 980.0, "f1": 520.0, "dur": 0.06, "noise": 0.05},
	"shockwave": {"f0": 320.0, "f1": 110.0, "dur": 0.18, "noise": 0.22},
	"flare": {"f0": 340.0, "f1": 120.0, "dur": 0.20, "noise": 0.28},
	"gravity_wave": {"f0": 210.0, "f1": 440.0, "dur": 0.18, "noise": 0.10},
	"orbit": {"f0": 480.0, "f1": 140.0, "dur": 0.19, "noise": 0.20},
	"boss_warn": {"f0": 520.0, "f1": 390.0, "dur": 0.15, "noise": 0.06},
}

# V3 技能、跃升与觉醒程序化复合配方（多谐波 / FM / 脉冲 / 子低频 / 跃升晶体泛音）
const SKILL_RECIPES := {
	# 01 脉冲突击：高频电流、扇面脉冲扫频、轨道雷暴网
	"skill_pulse_assault_passive": {"f0": 860.0, "f1": 1420.0, "dur": 0.16, "noise": 0.10, "harm": 1.5, "fm_rate": 38.0, "fm_depth": 55.0, "sub": 0.12},
	"skill_pulse_assault_active": {"f0": 980.0, "f1": 240.0, "dur": 0.28, "noise": 0.20, "harm": 2.0, "fm_rate": 28.0, "fm_depth": 90.0, "sub": 0.25},
	"skill_pulse_assault_ultimate": {"f0": 420.0, "f1": 1260.0, "dur": 0.56, "noise": 0.24, "harm": 1.5, "fm_rate": 22.0, "fm_depth": 140.0, "sub": 0.36, "chord": [1.0, 1.25, 1.5]},
	# 02 光粒狙击：冷白锐利锁焦、空间锚折跃、相对论光粒贯穿轰鸣
	"skill_light_sniper_passive": {"f0": 1340.0, "f1": 1960.0, "dur": 0.15, "noise": 0.05, "harm": 2.0, "fm_rate": 16.0, "fm_depth": 22.0, "sub": 0.06},
	"skill_light_sniper_active": {"f0": 1480.0, "f1": 540.0, "dur": 0.26, "noise": 0.14, "harm": 2.5, "fm_rate": 18.0, "fm_depth": 45.0, "sub": 0.22},
	"skill_light_sniper_ultimate": {"f0": 1820.0, "f1": 140.0, "dur": 0.62, "noise": 0.22, "harm": 2.0, "fm_rate": 14.0, "fm_depth": 110.0, "sub": 0.42, "chord": [1.0, 1.5, 2.0]},
	# 03 智子散射：薄荷微观护盾、扁平冲压拆弹、多面体穹顶展开
	"skill_sophon_scatter_passive": {"f0": 620.0, "f1": 940.0, "dur": 0.16, "noise": 0.14, "harm": 1.33, "fm_rate": 24.0, "fm_depth": 32.0, "sub": 0.18},
	"skill_sophon_scatter_active": {"f0": 520.0, "f1": 150.0, "dur": 0.29, "noise": 0.34, "harm": 1.5, "fm_rate": 32.0, "fm_depth": 80.0, "sub": 0.32},
	"skill_sophon_scatter_ultimate": {"f0": 340.0, "f1": 1080.0, "dur": 0.54, "noise": 0.18, "harm": 1.498, "fm_rate": 19.0, "fm_depth": 70.0, "sub": 0.30, "chord": [1.0, 1.2, 1.5]},
	# 04 曲率激光：临界热流嘶鸣、棱镜分光折射、曲率超频死光
	"skill_curvature_laser_passive": {"f0": 740.0, "f1": 1220.0, "dur": 0.19, "noise": 0.18, "harm": 1.5, "fm_rate": 42.0, "fm_depth": 35.0, "sub": 0.10},
	"skill_curvature_laser_active": {"f0": 920.0, "f1": 1380.0, "dur": 0.27, "noise": 0.08, "harm": 2.0, "fm_rate": 12.0, "fm_depth": 40.0, "sub": 0.14, "chord": [1.0, 1.5]},
	"skill_curvature_laser_ultimate": {"f0": 480.0, "f1": 1520.0, "dur": 0.58, "noise": 0.16, "harm": 2.0, "fm_rate": 26.0, "fm_depth": 95.0, "sub": 0.34, "chord": [1.0, 1.33, 2.0]},
	# 05 引力坍缩：重质量低频压迫、强制坍缩撕裂、事件视界黑洞吞星
	"skill_gravity_collapse_passive": {"f0": 230.0, "f1": 115.0, "dur": 0.20, "noise": 0.10, "harm": 1.5, "fm_rate": 11.0, "fm_depth": 28.0, "sub": 0.45},
	"skill_gravity_collapse_active": {"f0": 310.0, "f1": 72.0, "dur": 0.34, "noise": 0.18, "harm": 1.25, "fm_rate": 15.0, "fm_depth": 65.0, "sub": 0.52},
	"skill_gravity_collapse_ultimate": {"f0": 195.0, "f1": 58.0, "dur": 0.68, "noise": 0.20, "harm": 1.5, "fm_rate": 9.0, "fm_depth": 50.0, "sub": 0.60, "chord": [1.0, 1.19, 1.5]},
	# 06 水滴共振：绝对光滑晶鸣、镜面信标部署、末日航迹锐角齐鸣
	"skill_droplet_resonance_passive": {"f0": 1580.0, "f1": 2240.0, "dur": 0.14, "noise": 0.03, "harm": 2.5, "fm_rate": 20.0, "fm_depth": 18.0, "sub": 0.04},
	"skill_droplet_resonance_active": {"f0": 1240.0, "f1": 1860.0, "dur": 0.25, "noise": 0.05, "harm": 2.0, "fm_rate": 14.0, "fm_depth": 28.0, "sub": 0.10, "chord": [1.0, 1.5]},
	"skill_droplet_resonance_ultimate": {"f0": 1680.0, "f1": 840.0, "dur": 0.56, "noise": 0.08, "harm": 2.5, "fm_rate": 30.0, "fm_depth": 75.0, "sub": 0.22, "chord": [1.0, 1.25, 1.5, 2.0]},
	# 07 浮游哨兵：协同锁定嘟声、战术变阵扇齐射、星际阵列轨道炮
	"skill_floating_sentry_passive": {"f0": 960.0, "f1": 1320.0, "dur": 0.14, "noise": 0.04, "harm": 1.5, "fm_rate": 24.0, "fm_depth": 24.0, "sub": 0.08},
	"skill_floating_sentry_active": {"f0": 780.0, "f1": 1460.0, "dur": 0.27, "noise": 0.12, "harm": 1.5, "fm_rate": 34.0, "fm_depth": 60.0, "sub": 0.20, "chord": [1.0, 1.25]},
	"skill_floating_sentry_ultimate": {"f0": 520.0, "f1": 1360.0, "dur": 0.58, "noise": 0.16, "harm": 2.0, "fm_rate": 18.0, "fm_depth": 85.0, "sub": 0.34, "chord": [1.0, 1.25, 1.5]},
	# 08 二向封锁：纸面晶格侵蚀、空间折痕折叠、微型二向箔降维压平
	"skill_dimensional_blockade_passive": {"f0": 1020.0, "f1": 680.0, "dur": 0.17, "noise": 0.08, "harm": 1.414, "fm_rate": 16.0, "fm_depth": 30.0, "sub": 0.15},
	"skill_dimensional_blockade_active": {"f0": 640.0, "f1": 210.0, "dur": 0.31, "noise": 0.16, "harm": 1.414, "fm_rate": 20.0, "fm_depth": 72.0, "sub": 0.32},
	"skill_dimensional_blockade_ultimate": {"f0": 1160.0, "f1": 175.0, "dur": 0.66, "noise": 0.18, "harm": 1.414, "fm_rate": 12.0, "fm_depth": 90.0, "sub": 0.44, "chord": [1.0, 1.414, 2.0]},
	# 跃升与觉醒全局反馈
	"leap_select": {"f0": 680.0, "f1": 1020.0, "dur": 0.14, "noise": 0.04, "harm": 1.5, "fm_rate": 12.0, "fm_depth": 15.0, "sub": 0.12, "chord": [1.0, 1.25]},
	"leap_unlock": {"f0": 520.0, "f1": 1560.0, "dur": 0.46, "noise": 0.08, "harm": 2.0, "fm_rate": 14.0, "fm_depth": 40.0, "sub": 0.28, "chord": [1.0, 1.25, 1.5, 2.0]},
	"awakening_start": {"f0": 260.0, "f1": 1320.0, "dur": 0.85, "noise": 0.16, "harm": 2.0, "fm_rate": 16.0, "fm_depth": 65.0, "sub": 0.50, "chord": [1.0, 1.25, 1.5, 2.0], "attack": 0.04, "shimmer": true},
	"awakening_sustain": {"f0": 880.0, "f1": 520.0, "dur": 0.44, "noise": 0.06, "harm": 1.5, "fm_rate": 10.0, "fm_depth": 22.0, "sub": 0.24, "chord": [1.0, 1.5]},
	"awakening_end": {"f0": 560.0, "f1": 180.0, "dur": 0.36, "noise": 0.08, "harm": 1.25, "fm_rate": 8.0, "fm_depth": 18.0, "sub": 0.26},
	"skill_ready": {"f0": 840.0, "f1": 1180.0, "dur": 0.11, "noise": 0.02, "harm": 1.5, "fm_rate": 0.0, "fm_depth": 0.0, "sub": 0.05},
	"ult_ready": {"f0": 620.0, "f1": 1240.0, "dur": 0.28, "noise": 0.04, "harm": 2.0, "fm_rate": 10.0, "fm_depth": 14.0, "sub": 0.16, "chord": [1.0, 1.25, 1.5]},
	"skill_denied": {"f0": 240.0, "f1": 180.0, "dur": 0.09, "noise": 0.08, "harm": 1.15, "fm_rate": 0.0, "fm_depth": 0.0, "sub": 0.15},
}

var headless_mode: bool = false
var last_tag: String = ""
var play_count: int = 0
var last_priority: bool = false

static var _cache: Dictionary = {}
static var _warm_worker: Thread
var _players: Array[AudioStreamPlayer] = []
var _priority_players: Array[AudioStreamPlayer] = []
var _cursor: int = 0
var _priority_cursor: int = 0


static func start_cache_warmup() -> void:
	if _warm_worker != null or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return
	var tags: Array[String] = ["awakening_start", "awakening_sustain", "awakening_end"]
	for tag in PRESETS:
		tags.append(tag)
	for tag in SKILL_RECIPES:
		if tag not in tags:
			tags.append(tag)
		if tag.begins_with("skill_") and tag not in ["skill_ready", "skill_denied"]:
			tags.append(tag + "_leap")
	_warm_worker = Thread.new()
	if _warm_worker.start(_build_cache.bind(tags), Thread.PRIORITY_LOW) != OK:
		_warm_worker = null


static func finish_cache_warmup(wait := false) -> void:
	if _warm_worker != null and (wait or not _warm_worker.is_alive()):
		var prepared: Dictionary = _warm_worker.wait_to_finish()
		_warm_worker = null
		_cache.merge(prepared)


static func _build_cache(tags: Array[String]) -> Dictionary:
	# A worker owns all mutable samples/resources until they are handed back.
	var result := {}
	for tag in tags:
		result[tag] = _build_stream(tag)
	return result


func play_sfx(tag: String, volume_db: float = -9.0) -> void:
	var priority := _is_priority_tag(tag)
	last_tag = tag
	last_priority = priority
	play_count += 1
	if headless_mode or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return
	_ensure_players()
	var stream: AudioStreamWAV = _get_or_build(tag)
	if stream == null:
		return
	var pool: Array[AudioStreamPlayer] = _priority_players if priority else _players
	if pool.is_empty():
		return
	var player: AudioStreamPlayer
	if priority:
		player = pool[_priority_cursor % pool.size()]
		_priority_cursor = (_priority_cursor + 1) % pool.size()
	else:
		player = pool[_cursor % pool.size()]
		_cursor = (_cursor + 1) % pool.size()
	player.stream = stream
	player.volume_db = volume_db
	player.play()


func play_skill_sfx(weapon_id: String, slot: String, leaped: bool = false, volume_db: float = -6.5) -> String:
	var tag := Catalog.sfx_tag(weapon_id, slot, leaped)
	var db := volume_db
	if slot == "passive":
		db = volume_db - 2.0
	elif slot == "ultimate":
		db = volume_db + 1.5
	play_sfx(tag, db)
	return tag


func play_awakening_sfx(stage: String, volume_db: float = -4.5) -> String:
	var tag := "awakening_start"
	match stage:
		"burst", "start", "awakening_start":
			tag = "awakening_start"
		"sustain", "burst_to_sustain", "awakening_burst_to_sustain":
			tag = "awakening_sustain"
			volume_db -= 2.0
		_:
			tag = "awakening_end"
			volume_db -= 3.0
	play_sfx(tag, volume_db)
	return tag


func warm_loadout_tags(weapon_ids: Array[String]) -> void:
	if headless_mode or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return
	finish_cache_warmup(false)
	var tags: Array[String] = [
		"hit", "crit", "kill", "dash", "boss_warn",
		"awakening_start", "awakening_sustain", "awakening_end",
		"pulse", "sniper", "scatter", "beam", "singularity", "ricochet",
		"drone_mark", "drone_shot", "shockwave",
	]
	for wid in weapon_ids:
		if wid.is_empty():
			continue
		for slot in Catalog.SLOTS:
			tags.append(Catalog.sfx_tag(wid, slot, false))
			tags.append(Catalog.sfx_tag(wid, slot, true))
	for tag in tags:
		_get_or_build(tag)


func get_or_build_stream(tag: String) -> AudioStreamWAV:
	return _get_or_build(tag)


func list_skill_sfx_tags(weapon_id: String = "") -> Array[String]:
	var tags: Array[String] = []
	var ids: Array[String] = [weapon_id] if not weapon_id.is_empty() else Catalog.weapon_ids()
	for wid in ids:
		for slot in Catalog.SLOTS:
			tags.append(Catalog.sfx_tag(wid, slot, false))
			tags.append(Catalog.sfx_tag(wid, slot, true))
	if weapon_id.is_empty():
		tags.append_array([
			"leap_select", "leap_unlock",
			"awakening_start", "awakening_sustain", "awakening_end",
			"skill_ready", "ult_ready", "skill_denied",
		])
	return tags


func get_pool_summary() -> Dictionary:
	return {
		"regular_pool": POOL_SIZE,
		"priority_pool": PRIORITY_POOL_SIZE,
		"cached_streams": _cache.size(),
		"play_count": play_count,
		"last_tag": last_tag,
		"last_priority": last_priority,
	}


func _is_priority_tag(tag: String) -> bool:
	return (
		tag.begins_with("skill_")
		or tag.begins_with("awakening_")
		or tag.begins_with("leap_")
		or tag == "ult_ready"
		or tag == "boss_warn"
	)


func _ensure_players() -> void:
	var target_bus: StringName = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	if _players.is_empty():
		for _i in POOL_SIZE:
			var p := AudioStreamPlayer.new()
			p.bus = target_bus
			add_child(p)
			_players.append(p)
	if _priority_players.is_empty():
		for _i in PRIORITY_POOL_SIZE:
			var p := AudioStreamPlayer.new()
			p.bus = target_bus
			add_child(p)
			_priority_players.append(p)


static func _resolve_recipe(tag: String) -> Dictionary:
	if SKILL_RECIPES.has(tag):
		var out: Dictionary = (SKILL_RECIPES[tag] as Dictionary).duplicate(true)
		out["is_skill"] = true
		out["leaped"] = false
		return out
	if tag.ends_with("_leap"):
		var base_tag := tag.trim_suffix("_leap")
		if SKILL_RECIPES.has(base_tag):
			var cfg: Dictionary = (SKILL_RECIPES[base_tag] as Dictionary).duplicate(true)
			cfg["is_skill"] = true
			cfg["leaped"] = true
			cfg["f0"] = float(cfg.get("f0", 720.0)) * 1.14
			cfg["f1"] = float(cfg.get("f1", 320.0)) * 1.12
			cfg["dur"] = float(cfg.get("dur", 0.25)) * 1.18
			cfg["sub"] = minf(float(cfg.get("sub", 0.18)) + 0.10, 0.65)
			cfg["shimmer"] = true
			return cfg
	var legacy: Dictionary = PRESETS.get(tag, PRESETS["pulse"])
	return legacy


func _get_or_build(tag: String) -> AudioStreamWAV:
	finish_cache_warmup()
	if not _cache.has(tag):
		_cache[tag] = _build_stream(tag)
	return _cache[tag]


static func _build_stream(tag: String) -> AudioStreamWAV:
	var cfg := _resolve_recipe(tag)
	return _build_rich_wav(tag, cfg) if bool(cfg.get("is_skill", false)) else _build_legacy_wav(tag, cfg)


static func _build_legacy_wav(tag: String, cfg: Dictionary) -> AudioStreamWAV:
	var f0: float = float(cfg.get("f0", 640.0))
	var f1: float = float(cfg.get("f1", 260.0))
	var dur: float = float(cfg.get("dur", 0.08))
	var noise_amt: float = float(cfg.get("noise", 0.08))

	var total_samples: int = maxi(int(SAMPLE_RATE * dur), 128)
	var data := PackedByteArray()
	data.resize(total_samples * 2)

	var phase: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(tag)
	for i in total_samples:
		var t: float = float(i) / float(total_samples)
		var freq: float = lerpf(f0, f1, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = (1.0 - t) * (1.0 - t)
		if i < 64:
			env *= float(i) / 64.0
		var tone: float = sin(phase) * 0.72 + (2.0 * absf(fmod(phase / TAU, 1.0) - 0.5) - 0.5) * 0.28
		var sample_f: float = (tone * (1.0 - noise_amt) + rng.randf_range(-1.0, 1.0) * noise_amt) * env * 0.55
		var s16: int = clampi(int(sample_f * 32767.0), -32767, 32767)
		data.encode_s16(i * 2, s16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav


static func _build_rich_wav(tag: String, cfg: Dictionary) -> AudioStreamWAV:
	var f0: float = float(cfg.get("f0", 720.0))
	var f1: float = float(cfg.get("f1", 280.0))
	var dur: float = clampf(float(cfg.get("dur", 0.24)), 0.06, 1.2)
	var noise_amt: float = clampf(float(cfg.get("noise", 0.12)), 0.0, 0.55)
	var harm: float = float(cfg.get("harm", 1.5))
	var fm_rate: float = float(cfg.get("fm_rate", 18.0))
	var fm_depth: float = float(cfg.get("fm_depth", 40.0))
	var sub_amt: float = clampf(float(cfg.get("sub", 0.18)), 0.0, 0.7)
	var attack_frac: float = clampf(float(cfg.get("attack", 0.03)), 0.01, 0.2)
	var shimmer: bool = bool(cfg.get("shimmer", false))
	var leaped: bool = bool(cfg.get("leaped", false))
	var chord: Array = cfg.get("chord", [1.0])

	var total_samples: int = maxi(int(SAMPLE_RATE * dur), 256)
	var data := PackedByteArray()
	data.resize(total_samples * 2)

	var phase_main: float = 0.0
	var phase_harm: float = 0.0
	var phase_sub: float = 0.0
	var phase_shimmer: float = 0.0
	var chord_phases: Array[float] = []
	for _c in chord:
		chord_phases.append(0.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(tag)
	var attack_samples := maxi(48, int(float(total_samples) * attack_frac))
	var echo_delay_samples := maxi(120, int(SAMPLE_RATE * 0.065))
	var history := PackedFloat32Array()
	history.resize(total_samples)

	for i in total_samples:
		var t: float = float(i) / float(total_samples)
		var time_s: float = float(i) / float(SAMPLE_RATE)
		# 非线性扫频让科幻起音更有张力
		var curve_t: float = pow(t, 0.78)
		var base_freq: float = lerpf(f0, f1, curve_t)
		var fm: float = sin(TAU * fm_rate * time_s) * fm_depth * (1.0 - t * 0.5)
		var freq: float = maxf(base_freq + fm, 32.0)

		phase_main += TAU * freq / float(SAMPLE_RATE)
		phase_harm += TAU * (freq * harm) / float(SAMPLE_RATE)
		phase_sub += TAU * (freq * 0.5) / float(SAMPLE_RATE)

		var env: float = pow(1.0 - t, 1.55)
		if i < attack_samples:
			env *= float(i) / float(attack_samples)
		if i > total_samples - 96:
			env *= float(total_samples - i) / 96.0

		var voice := 0.0
		if chord.size() > 1:
			var weight := 1.0 / float(chord.size())
			for ci in chord.size():
				var ratio := float(chord[ci])
				chord_phases[ci] += TAU * (freq * ratio) / float(SAMPLE_RATE)
				voice += sin(chord_phases[ci]) * weight
		else:
			voice = sin(phase_main)

		var tri: float = 2.0 * absf(fmod(phase_main / TAU, 1.0) - 0.5) - 0.5
		var overtone: float = sin(phase_harm) * 0.34 + tri * 0.24
		var sub_wave: float = sin(phase_sub) * sub_amt
		var crystal := 0.0
		if shimmer:
			var shimmer_freq := maxf(freq * (2.5 if leaped else 2.0), 220.0)
			phase_shimmer += TAU * shimmer_freq / float(SAMPLE_RATE)
			var pulse := 0.5 + 0.5 * sin(TAU * (12.0 if leaped else 8.0) * time_s)
			crystal = sin(phase_shimmer) * (0.24 if leaped else 0.18) * pulse * (1.0 - t * 0.35)

		var tone: float = voice * 0.62 + overtone + sub_wave + crystal
		var noise: float = rng.randf_range(-1.0, 1.0) * noise_amt * (1.0 - t * 0.45)
		var dry: float = (tone * (1.0 - noise_amt * 0.65) + noise) * env * 0.52
		var wet: float = dry
		if (leaped or shimmer) and i >= echo_delay_samples:
			wet += history[i - echo_delay_samples] * (0.28 if leaped else 0.22)
		history[i] = wet
		# 软限幅防削波失真
		var limited: float = clampf(wet / (1.0 + absf(wet) * 0.45), -0.96, 0.96)
		var s16: int = clampi(int(limited * 32767.0), -32767, 32767)
		data.encode_s16(i * 2, s16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav
