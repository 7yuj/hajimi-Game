extends Node
## 零依赖程序化科幻音效合成器：16-bit PCM AudioStreamWAV 缓存，headless 模式自动静默。

const SAMPLE_RATE := 22050
const POOL_SIZE := 6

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

var headless_mode: bool = false
var last_tag: String = ""
var play_count: int = 0

var _cache: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _cursor: int = 0


func play_sfx(tag: String, volume_db: float = -9.0) -> void:
	last_tag = tag
	play_count += 1
	if headless_mode or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return
	_ensure_players()
	var stream: AudioStreamWAV = _get_or_build(tag)
	if stream == null or _players.is_empty():
		return
	var player: AudioStreamPlayer = _players[_cursor % _players.size()]
	_cursor = (_cursor + 1) % _players.size()
	player.stream = stream
	player.volume_db = volume_db
	player.play()


func _ensure_players() -> void:
	if not _players.is_empty():
		return
	for _i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_players.append(p)


func _get_or_build(tag: String) -> AudioStreamWAV:
	if _cache.has(tag):
		return _cache[tag]
	var cfg: Dictionary = PRESETS.get(tag, PRESETS["pulse"])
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
	_cache[tag] = wav
	return wav
