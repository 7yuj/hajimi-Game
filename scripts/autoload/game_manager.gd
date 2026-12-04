extends Node
## 全局游戏状态管理器：维护单局星图进度、有效清关计数、枪械子品质与科技树里程碑。

enum StarMapTier { WHITE, GREEN, GOLD, RED }

## 枪械主品质名称与各自包含的子品质数：白2、绿3、蓝4、紫/金/红各5
const WEAPON_TIERS: Array[Dictionary] = [
	{"name": "白", "sub_count": 2},
	{"name": "绿", "sub_count": 3},
	{"name": "蓝", "sub_count": 4},
	{"name": "紫", "sub_count": 5},
	{"name": "金", "sub_count": 5},
	{"name": "红", "sub_count": 5},
]

var current_chapter: int = 1
var current_map_tier: StarMapTier = StarMapTier.WHITE
var valid_clears_count: int = 0
var weapon_upgrade_steps: int = 0
var red_map_unlocked: bool = false


func get_weapon_tier_label(steps: int = weapon_upgrade_steps) -> String:
	var remaining := maxi(steps, 0)
	for tier in WEAPON_TIERS:
		var count: int = tier["sub_count"]
		if remaining < count:
			return "%s-%d" % [tier["name"], remaining + 1]
		remaining -= count
	return "红-5（超限 +%d）" % remaining


func should_trigger_gold_card(clears: int = valid_clears_count) -> bool:
	return clears > 0 and clears % 4 == 0
