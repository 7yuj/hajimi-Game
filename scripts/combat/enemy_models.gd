extends RefCounted
## Enemy visuals reuse existing combat archetypes and hit radii.

# Runtime GLBs mirror the approved exports under art/enemies.
const ASSET_PATH := "res://assets/models/enemies/EN_Chapter%d_%s.glb"
const CHAPTER_MODELS := {
	1: {
		"rusher": ["Cutter", 0.78],
		"sentinel": ["Sentry", 0.72],
		"interceptor": ["Interceptor", 0.72],
		"warden": ["Loader", 0.90],
		"artillery": ["Artillery", 0.60],
		"elite": ["Shear", 1.04],
	},
	2: {
		"rusher": ["ArrayRusher", 0.64],
		"sentinel": ["SpectralLookout", 0.85],
		"interceptor": ["VectorInterceptor", 0.91],
		"warden": ["BulkheadScreen", 0.65],
		"artillery": ["PhaseProjector", 0.70],
		"elite": ["FoldBoomHunter", 0.84],
	},
	3: {
		"rusher": ["RailCleaver", 0.63],
		"sentinel": ["BeaconSentry", 1.10],
		"interceptor": ["EdgeInterceptor", 0.61],
		"warden": ["NullBulwark", 0.95],
		"artillery": ["FractureMortar", 0.74],
		"elite": ["PhaseTuningGuard", 0.92],
	},
}
const BOSS_MODELS := {
	"shelter_guardian": [1, "ShelterGuardian", 0.87],
	"broadcast_warden": [2, "BroadcastWarden", 0.74],
	"deadline_sentinel": [3, "DeadlineSentinel", 0.67],
}
# The keys identify the encounter, wave, and spawn slot. Visual variants keep the slot's behavior.
const WAVE_MODELS := {
	1: {
		"battle_1/1/1": ["Artillery", 0.60],
		"battle_2/1/2": ["Inspection", 0.62],
		"elite_1/0/0": ["Shield", 0.82],
		"elite_1/1/2": ["MagneticLifter", 0.62],
	},
	2: {
		"battle_2/0/2": ["WakeSampler", 0.41],
		"elite_1/0/0": ["DualRingWarden", 0.64],
		"elite_1/1/1": ["PrismVeilGuard", 0.61],
	},
	3: {
		"battle_2/1/3": ["DebrisWeaver", 0.79],
		"elite_1/1/1": ["DeadlineObserver", 0.80],
		"elite_2/1/0": ["FoldwallEnforcer", 0.91],
	},
}


static func wave_variant(chapter: int, node_id: String, wave: int, slot: int) -> Array:
	return WAVE_MODELS.get(chapter, {}).get("%s/%d/%d" % [node_id, wave, slot], [])


static func for_spawn(chapter: int, archetype: String, boss_id: String, variant: Array) -> Array:
	if archetype == "boss":
		return BOSS_MODELS.get(boss_id, [])
	var model: Array = CHAPTER_MODELS.get(chapter, {}).get(archetype, []) if variant.is_empty() else variant
	if model.is_empty():
		return []
	return [chapter, model[0], model[1]]
