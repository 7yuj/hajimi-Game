extends RefCounted

const Balance = preload("res://scripts/systems/balance_config.gd")

const Map = preload("res://scripts/systems/star_map.gd")

# Node clears accrue only completed chapters. Full victory is booked with the final Boss.
static func chapter_points(tier: int) -> int:
	return int(Balance.rewards.chapter[tier])


static func clear_points(map: Dictionary, kind: String) -> int:
	return chapter_points(map["tier"]) if kind == Map.BOSS else 0


static func completion_points(maps: Array) -> int:
	var last: int = maps.back()["tier"]
	var amount := int(Balance.rewards.completion[last])
	if last == Map.Tier.RED and maps[-2]["tier"] == Map.Tier.RED:
		amount += int(Balance.rewards.red_route_bonus)
	return amount


static func settlement_points(run: Dictionary) -> int:
	if int(run.get("effective_clears", 0)) < 1:
		return 0
	return maxi(int(run.get("earned_tech_points", 0)), 0)
