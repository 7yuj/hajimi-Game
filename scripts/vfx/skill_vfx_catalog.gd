extends RefCounted
## V3 武器技能表现目录（L3 表现元数据 + 单向只读 L4 Balance.skills 格式化器）。
## 严禁在此复制硬编码技能数值；所有技能名、冷却、能量、倍率与参数均实时读取 Balance.skills。

const Balance := preload("res://scripts/systems/balance_config.gd")

const SLOTS := ["passive", "active", "ultimate"]
const SLOT_LABELS := {
	"passive": "被动",
	"active": "主动",
	"ultimate": "终极",
}

# 严格沿用 hajimi-GAME 特效设计V2 色板：绝不侵占危险红 #FF2E38、耀斑橙 #FF5920、暗域紫红 #C4478F 与稀有金 #F2D94D
const WEAPON_PALETTES := {
	"pulse_assault": {
		"display_name": "脉冲突击",
		"role": "高频过载电网步枪",
		"primary": Color("#5CE6FF"),
		"secondary": Color("#A8F4FF"),
		"accent": Color("#38B6E8"),
		"awakening_hint": "持续过载，电弧连网",
		"glyph": "⚡",
	},
	"light_sniper": {
		"display_name": "光粒狙击",
		"role": "质点弱点斩杀狙击",
		"primary": Color("#F4F9FF"),
		"secondary": Color("#9AD8FF"),
		"accent": Color("#FFE6B8"),
		"awakening_hint": "满蓄后留下发光裂痕",
		"glyph": "✦",
	},
	"sophon_scatter": {
		"display_name": "智子散射",
		"role": "贴脸拆弹反击霰弹",
		"primary": Color("#73FAE0"),
		"secondary": Color("#B8FFF0"),
		"accent": Color("#46D6BC"),
		"awakening_hint": "反射追踪与多层镜盾",
		"glyph": "◈",
	},
	"curvature_laser": {
		"display_name": "曲率激光",
		"role": "刀尖控温分光射线",
		"primary": Color("#5CE6FF"),
		"secondary": Color("#FFF3DE"),
		"accent": Color("#8CEAFF"),
		"awakening_hint": "高热伴生光束与泄热曲率环",
		"glyph": "≋",
	},
	"gravity_collapse": {
		"display_name": "引力坍缩",
		"role": "微黑洞聚怪质量碾压",
		"primary": Color("#AD47FF"),
		"secondary": Color("#D18CFF"),
		"accent": Color("#7A2EDB"),
		"awakening_hint": "奇点连线形成短暂黑域",
		"glyph": "◎",
	},
	"droplet_resonance": {
		"display_name": "水滴共振",
		"role": "锐角折返台球弹射",
		"primary": Color("#E0F0FF"),
		"secondary": Color("#8CE4FF"),
		"accent": Color("#B8DCFF"),
		"awakening_hint": "星形折线与编队共鸣",
		"glyph": "◇",
	},
	"floating_sentry": {
		"display_name": "浮游哨兵",
		"role": "分布式蜂群协同指挥",
		"primary": Color("#38D6C4"),
		"secondary": Color("#2AA3B8"),
		"accent": Color("#9BF5E8"),
		"awakening_hint": "展开环形星际阵列",
		"glyph": "❖",
	},
	"dimensional_blockade": {
		"display_name": "二向封锁",
		"role": "画布铺设与降维收割",
		"primary": Color("#BFE0FF"),
		"secondary": Color("#E8F4FF"),
		"accent": Color("#7FB8F2"),
		"awakening_hint": "连片扩张的二维星图",
		"glyph": "▦",
	},
}

# 与金卡重名的终极技能在界面统一冠以「终极 · 」前缀（依据 V3正式版定稿 第5节）
const DUPLICATE_CARD_ULTIMATES := ["gravity_collapse", "floating_sentry"]

static func weapon_ids() -> Array[String]:
	var result: Array[String] = []
	for id in Balance.BRANCHES:
		result.append(String(id))
	return result


static func palette(weapon_id: String) -> Dictionary:
	return WEAPON_PALETTES.get(weapon_id, WEAPON_PALETTES["pulse_assault"])


static func primary_color(weapon_id: String) -> Color:
	return palette(weapon_id)["primary"] as Color


static func secondary_color(weapon_id: String) -> Color:
	return palette(weapon_id)["secondary"] as Color


static func weapon_display_name(weapon_id: String) -> String:
	return String(palette(weapon_id).get("display_name", weapon_id))


static func weapon_role(weapon_id: String) -> String:
	return String(palette(weapon_id).get("role", ""))


static func skill_row(weapon_id: String) -> Dictionary:
	var weapons: Dictionary = Balance.skills.weapons
	if weapons.has(weapon_id):
		return weapons[weapon_id]
	return weapons["pulse_assault"]


static func rules() -> Dictionary:
	return Balance.skills.rules


static func awakening_name(weapon_id: String) -> String:
	return String(skill_row(weapon_id).get("awakening_name", "完全觉醒"))


static func awakening_hint(weapon_id: String) -> String:
	return String(palette(weapon_id).get("awakening_hint", ""))


static func skill_name(weapon_id: String, slot: String, leaped: bool = false, prefix_ultimate: bool = true) -> String:
	var row := skill_row(weapon_id)
	var data: Dictionary = row.get(slot, {})
	var raw := String(data.get("leap_name" if leaped else "name", slot))
	if slot == "ultimate" and prefix_ultimate:
		return "终极 · %s" % raw
	return raw


static func raw_skill_name(weapon_id: String, slot: String, leaped: bool = false) -> String:
	var row := skill_row(weapon_id)
	var data: Dictionary = row.get(slot, {})
	return String(data.get("leap_name" if leaped else "name", slot))


static func active_cooldown(weapon_id: String) -> float:
	return float(skill_row(weapon_id).active.cooldown)


static func active_max_charges(weapon_id: String, leaped: bool) -> int:
	var id := weapon_id if Balance.skills.weapons.has(weapon_id) else "pulse_assault"
	return Balance.skill_capacity(id, leaped)


static func ultimate_cost() -> float:
	return float(rules().ultimate_cost)


static func energy_cap() -> float:
	return float(rules().energy_cap)


static func default_geometry(weapon_id: String) -> Dictionary:
	return skill_row(weapon_id).geometry


static func sfx_tag(weapon_id: String, slot: String, leaped: bool = false) -> String:
	return "skill_%s_%s%s" % [weapon_id, slot, "_leap" if leaped else ""]


static func slot_tag_text(weapon_id: String, slot: String, leaped: bool = false) -> String:
	match slot:
		"passive":
			return "被动 · 跃升强化" if leaped else "被动 · 常驻循环"
		"active":
			var cd := _num(active_cooldown(weapon_id))
			var charges := active_max_charges(weapon_id, leaped)
			var charge_txt := " · 储%d次" % charges if charges > 1 else ""
			return "主动 · %s秒%s" % [cd, charge_txt]
		"ultimate":
			return "终极 · %s能量" % _num(ultimate_cost())
	return slot


static func build_skill_entry(weapon_id: String, slot: String) -> Dictionary:
	var row := skill_row(weapon_id)
	var s: Dictionary = row.get(slot, {})
	var base: Dictionary = s.get("base", {})
	var leap: Dictionary = s.get("leap", {})
	return {
		"weapon_id": weapon_id,
		"slot": slot,
		"slot_label": SLOT_LABELS.get(slot, slot),
		"base_name": skill_name(weapon_id, slot, false, slot == "ultimate"),
		"leap_name": skill_name(weapon_id, slot, true, slot == "ultimate"),
		"raw_base_name": raw_skill_name(weapon_id, slot, false),
		"raw_leap_name": raw_skill_name(weapon_id, slot, true),
		"cooldown": active_cooldown(weapon_id) if slot == "active" else 0.0,
		"cost": ultimate_cost() if slot == "ultimate" else 0.0,
		"base_charges": active_max_charges(weapon_id, false) if slot == "active" else 1,
		"leap_charges": active_max_charges(weapon_id, true) if slot == "active" else 1,
		"tag": slot_tag_text(weapon_id, slot, false),
		"leap_tag": slot_tag_text(weapon_id, slot, true),
		"base_desc": describe_skill(weapon_id, slot, false),
		"leap_desc": describe_skill(weapon_id, slot, true),
		"base_params": base,
		"leap_params": leap,
		"primary_color": primary_color(weapon_id),
		"secondary_color": secondary_color(weapon_id),
		"sfx_base": sfx_tag(weapon_id, slot, false),
		"sfx_leap": sfx_tag(weapon_id, slot, true),
	}


static func build_awakening_entry(weapon_id: String) -> Dictionary:
	var r := rules()
	var hp_pct := _pct(float(r.awakening_hp_ratio))
	var burst_s := _num(float(r.burst_seconds))
	var burst_m := _num(float(r.burst_multiplier))
	var sustain_m := _num(float(r.sustain_multiplier))
	return {
		"weapon_id": weapon_id,
		"name": awakening_name(weapon_id),
		"hint": awakening_hint(weapon_id),
		"hp_ratio": float(r.awakening_hp_ratio),
		"burst_seconds": float(r.burst_seconds),
		"burst_multiplier": float(r.burst_multiplier),
		"sustain_multiplier": float(r.sustain_multiplier),
		"summary": "终章死线裁定者生命首次降至 %s 或以下自动跃升最后一项技能（免弹窗），立即刷新主动并将终极能量补满至 %s。全攻击与技能获得独立倍率：前 %s 战斗秒 ×%s，随后 ×%s 至局末（互斥）。" % [
			hp_pct, _num(energy_cap()), burst_s, burst_m, sustain_m
		],
		"visual_note": "觉醒表现方向：%s" % awakening_hint(weapon_id),
		"primary_color": primary_color(weapon_id),
		"secondary_color": secondary_color(weapon_id),
	}


static func describe_skill(weapon_id: String, slot: String, leaped: bool) -> String:
	var row := skill_row(weapon_id)
	var s: Dictionary = row.get(slot, {})
	var b: Dictionary = s.get("base", {})
	var l: Dictionary = s.get("leap", {})
	match weapon_id:
		"pulse_assault":
			match slot:
				"passive":
					if not leaped:
						return "%s秒内续接同目标或%s内邻敌，%d次后过载%s秒、攻速+%s；期间每%d次普攻命中跳电%d敌各%s点（独敌回击自身%s点）。" % [
							_num(b.window), _num(b.radius), int(b.hits), _num(b.overload_seconds), _pct(b.rate_bonus),
							int(b.arc_every), int(b.arc_targets), _num(b.arc_damage), _num(b.solo_damage)
						]
					return "过载期间普攻触发电弧或击杀时，刷新过载至%s秒并回%d发弹药（间隔%s秒，每次装填周期至多回%d发）。" % [
						_num(l.refresh_seconds), int(l.refund), _num(l.interval), int(l.refund_cap)
					]
				"active":
					if not leaped:
						return "前方%s°、距离%s扇面脉冲横扫，造成%s点伤害并推开%s；感电%s秒，普攻或一级电弧触发%s点跳电（间隔%s秒，单目标至多%d次）。" % [
							_num(b.angle), _num(b.range), _num(b.damage), _num(b.push), _num(b.shock_seconds),
							_num(b.arc_damage), _num(b.interval), int(b.hit_cap)
						]
					return "%s后续%d发在%s秒内可贯穿%d名目标，每次命中额外附加%s点脉冲伤害。" % [
						"释放时立即装满弹匣，" if l.refill else "", int(l.shots), _num(l.duration), int(l.targets), _num(l.bonus_damage)
					]
				"ultimate":
					if not leaped:
						return "持续%s秒以自身为信标织出高压电网，每秒发射%d道%s点电弧，优先分散目标（独敌吃满全额）。" % [
							_num(b.duration), int(b.arcs_per_second), _num(b.damage)
						]
					return "电网存续期间每次普攻命中追加全网共振电击，每连接目标%s点（间隔%s秒，最多%d轮）；结束向高血目标合击%s点。" % [
						_num(l.linked_damage), _num(l.interval), int(l.round_cap), _num(l.final_damage)
					]
		"light_sniper":
			match slot:
				"passive":
					if not leaped:
						return "满蓄命中弱点该发伤害+%s；每多贯穿1敌，下发蓄力时间−%s并额外回能%s（最多计%d层）。" % [
							_pct(b.weak_bonus), _pct(b.charge_reduction), _num(b.energy), int(b.stack_cap)
						]
					return "判定宽度+%s并忽略目标%s减伤量；击杀或命中精英/Boss弱点后，%s秒内下%d发获得瞬发满蓄。" % [
						_pct(l.width_bonus), _pct(l.reduction_ignore), _num(l.instant_window), int(l.instant_shots)
					]
				"active":
					if not leaped:
						return "后滑%s拉开身位，原地部署折射锚持续%s秒；光粒穿锚分裂%d束各%s点折射束（可回击Boss，单锚至多%d次）。" % [
							_num(b.slide), _num(b.duration), int(b.beams), _num(b.damage), int(b.trigger_cap)
						]
					return "可储存%d次充能，场上最多%d锚；穿锚重置穿透衰减并震开%s内小怪%s（每发结算%d锚）。" % [
						int(l.charges), int(l.anchor_cap), _num(l.push_radius), _num(l.push), int(l.anchors_per_shot)
					]
				"ultimate":
					if not leaped:
						return "锁轴%s秒后贯通整条轴线造成%s点巨额伤害，留存裂痕每%s秒灼烧%s点共%d次；处决低于%s普怪与%s精英。" % [
							_num(b.lock_seconds), _num(b.damage), _num(b.interval), _num(b.rift_damage), int(b.ticks),
							_pct(b.execute_normal), _pct(b.execute_elite)
						]
					return "在首个精英/Boss或轴端延迟%s秒引发半径%s超新星爆轰（%s点），裂痕向心二次引爆%s点。" % [
						_num(l.delay), _num(l.radius), _num(l.blast_damage), _num(l.rift_burst)
					]
		"sophon_scatter":
			match slot:
				"passive":
					if not leaped:
						return "距离%s内单发命中至少%d粒获%s点临时护盾（上限%s，持续%s秒）；击退碰撞造成%s点伤害与%s秒失衡。" % [
							_num(b.range), int(b.hits), _num(b.shield), _num(b.shield_cap), _num(b.duration),
							_num(b.collision_damage), _num(b.stagger)
						]
					return "持有临时护盾时每粒触发半径%s微爆%s点（同敌每发至多%d次）；近距击杀回%d发（装填周期至多%d发）。" % [
						_num(l.radius), _num(l.damage), int(l.hit_cap), int(l.refund), int(l.refund_cap)
					]
				"active":
					if not leaped:
						return "展开%s°、距离%s低维冲压扇墙，造成%s点伤害、抹除至多%d枚常规敌弹并推开%s；%s秒内下发贯穿%d敌另加%s点。" % [
							_num(b.angle), _num(b.range), _num(b.damage), int(b.erase_cap), _num(b.push),
							_num(b.window), int(b.targets), _num(b.bonus_damage)
						]
					return "前向移动时顺势前突%s并获%s秒规避帧；每枚抹除敌弹转为%s点反向智子弹片（单敌至多受%d枚）。" % [
						_num(l.dash), _num(l.evade_seconds), _num(l.counter_damage), int(l.hit_cap)
					]
				"ultimate":
					if not leaped:
						return "展开半径%s低维穹顶持续%s秒：敌常规弹减速%s、普怪前摇+%s；穹顶内散射无衰减且触壁反弹%d次（每粒%s点，上限%d粒）。" % [
							_num(b.radius), _num(b.duration), _pct(b.orb_slow), _pct(b.windup_bonus),
							int(b.bounces), _num(b.damage), int(b.hit_cap)
						]
					return "穹顶扩至半径%s，回弹自动优先聚焦精英与Boss；结束向内坍缩对穹顶内每敌造成%s点撕裂伤害。" % [
						_num(l.radius), _num(l.final_damage)
					]
		"curvature_laser":
			match slot:
				"passive":
					if not leaped:
						return "热量处于%s～%s临界区时主束+%s、每秒回盾%s；在%s～%s主动散热耗时%s秒，随后%s秒射速+%s。" % [
							_pct(b.min_heat), _pct(b.max_heat), _pct(b.damage_bonus), _num(b.shield_per_second),
							_pct(b.perfect_low), _pct(b.perfect_high), _num(b.vent_seconds), _num(b.boost_seconds), _pct(b.rate_bonus)
						]
					return "完美泄热释放半径%s排热冲击环，造成%s点伤害并推开%s，同时保留临界增伤余温%s秒。" % [
						_num(l.radius), _num(l.damage), _num(l.push), _num(l.retain_seconds)
					]
				"active":
					if not leaped:
						return "部署悬浮棱镜持续%s秒，照射分光出%d束子激光，每%s秒造成%s点伤害（单目标每秒上限%s点，独敌可合流）。" % [
							_num(b.duration), int(b.beams), _num(b.interval), _num(b.damage), _num(b.per_second_cap)
						]
					return "可储存%d次，最多同时部署%d座；双棱连线每秒%s点，穿镜热积累−%s、射程+%s。" % [
						int(l.charges), int(l.prism_cap), _num(l.link_dps), _pct(l.heat_reduction), _num(l.range_bonus)
					]
				"ultimate":
					if not leaped:
						return "持续%s秒锁满热不停机，主束加宽%s%s；地面航迹每%s秒灼烧%s点共%d次。" % [
							_num(b.duration), _pct(b.width_bonus), "并贯穿沿线所有敌人" if b.piercing else "", _num(b.interval), _num(b.trail_damage), int(b.ticks)
						]
					return "%s结束时%s引爆全部地面航迹，造成%s点爆发伤害。" % [
						"棱镜折射子束同样加宽并贯穿。" if l.side_beam_piercing else "",
						"清热并" if l.clear_heat else "", _num(l.final_damage)
					]
		"gravity_collapse":
			match slot:
				"passive":
					if not leaped:
						return "涡流每多吸1敌终爆伤害+%s、半径+%s（上限%d层）；高控抗精英/Boss每次抗牵引受%s点（每%s秒1次，上限%d次）并叠%s易伤（%s秒，上限%d层）。" % [
							_pct(b.damage_bonus), _pct(b.radius_bonus), int(b.stack_cap), _num(b.resist_damage),
							_num(b.interval), int(b.hit_cap), _pct(b.vulnerability), _num(b.duration), int(b.vulnerability_cap)
						]
					return "终爆击杀或易伤叠满时生成%d枚半径%s子奇点，%s秒后二次坍缩爆%s点（触发间隔%s秒）。" % [
						int(l.count), _num(l.radius), _num(l.delay), _num(l.damage), _num(l.interval)
					]
				"active":
					if not leaped:
						return "远程引爆场上奇点并追加%s点；无奇点则在瞄准点生成半径%s引力井，吸附%s秒后爆%s点；相邻爆心撕裂%s点。" % [
							_num(b.damage), _num(b.radius), _num(b.duration), _num(b.damage), _num(b.rift_damage)
						]
					return "爆点间保留%s秒双极引力通道向中点牵引并追加%s点（无副点则生成%d枚镜像点；单敌额外伤害上限%s点）。" % [
						_num(l.link_seconds), _num(l.link_damage), int(l.mirror_points), _num(l.extra_damage_cap)
					]
				"ultimate":
					if not leaped:
						return "投掷半径%s巨型微黑洞持续%s秒，每%s秒造成%s点、终爆%s点；每吞1枚常规敌弹终爆+%s点、半径+%s（至多%d枚）。" % [
							_num(b.radius), _num(b.duration), _num(b.interval), _num(b.damage), _num(b.final_damage),
							_num(b.damage_per_orb), _num(b.radius_per_orb), int(b.orb_cap)
						]
					return "吞并玩家的普通奇点保留基础终爆并触发%s点外扩震波（至多%d次）；结束残留减速%s持续%s秒。" % [
						_num(l.wave_damage), int(l.wave_cap), _pct(l.slow), _num(l.slow_seconds)
					]
		"droplet_resonance":
			match slot:
				"passive":
					if not leaped:
						return "每次弹射速度+%s、暴击+%s（上限%d层）；单发完成%d次弹射返还%d发弹药并回能%s（装填周期至多返%d发）。" % [
							_pct(b.speed_bonus), _pct(b.crit_bonus), int(b.stack_cap), int(b.refund_bounces),
							int(b.refund), _num(b.energy), int(b.refund_cap)
						]
					return "每次锐角折点残留%s秒强互作用力切痕造成%s点伤害（同敌每发上限%d次）；无后续目标时回旋补刺%s点。" % [
						_num(l.trail_seconds), _num(l.damage), int(l.hit_cap), _num(l.return_damage)
					]
				"active":
					if not leaped:
						return "部署%d枚悬浮镜面信标持续%s秒，吸引距离%s，令水滴可在目标与信标间乒乓折返（每发至多%d次信标回击）。" % [
							int(b.count), _num(b.duration), _num(b.radius), int(b.return_cap)
						]
					return "可储存%d次，场上最多%d枚；击中信标恢复满额基础伤害并分裂%d枚%s点副水滴（单敌追加上限%s点）。" % [
						int(l.charges), int(l.beacon_cap), int(l.split_cap), _num(l.split_damage), _num(l.extra_damage_cap)
					]
				"ultimate":
					if not leaped:
						return "释放%d枚自治水滴编队持续%s秒，每枚高速锐角穿刺%d次各%s点（独敌转为星形交叉围攻）。" % [
							int(b.count), _num(b.duration), int(b.hits), _num(b.damage)
						]
					return "编队穿刺结束后短暂停顿共鸣，沿全部蓝白航迹同步引爆%s点空间切裂（同敌至多%d次）。" % [
						_num(l.trail_damage), int(l.hit_cap)
					]
		"floating_sentry":
			match slot:
				"passive":
					if not leaped:
						return "主标记每集火%s秒叠1层（上限%d层），每层哨兵射速+%s、忽略减伤%s；目标阵亡标记跳传%s内最近敌人（间隔%s秒）。" % [
							_num(b.interval), int(b.stack_cap), _pct(b.rate_bonus), _pct(b.reduction_ignore),
							_num(b.transfer_radius), _num(b.transfer_interval)
						]
					return "至少%d台哨兵同时锁定时展开算力光束；主枪命中触发全编队协同补射共%s点（间隔%s秒）。" % [
						int(l.min_drones), _num(l.group_damage), _num(l.interval)
					]
				"active":
					if not leaped:
						return "编队展开扇形同步齐射造成每敌%s点伤害，随后进入%s秒近防态，每%s秒拦截1枚常规敌弹（至多%d枚）。" % [
							_num(b.damage), _num(b.defense_seconds), _num(b.interval), int(b.intercept_cap)
						]
					return "额外派出%d台全息支援哨兵前出压阵%s秒，每秒各%s点并向周围至多%d名敌人扩散标记。" % [
						int(l.count), _num(l.duration), _num(l.dps), int(l.mark_cap)
					]
				"ultimate":
					if not leaped:
						return "召唤%d台重型浮游单元持续%s秒：主标记每秒合计%s点，另扫至多%d名外围敌各%s点/秒；常驻哨兵射速+%s。" % [
							int(b.count), _num(b.duration), _num(b.group_dps), int(b.extra_targets),
							_num(b.peripheral_dps), _pct(b.rate_bonus)
						]
					return "展开青色激光联动围栏，区内每敌每秒%s点%s。结束前全部哨兵合束轰出%s点轨道炮。" % [
						_num(l.field_dps), "并自动满层标记" if l.full_mark else "", _num(l.final_damage)
					]
		"dimensional_blockade":
			match slot:
				"passive":
					if not leaped:
						return "封锁区内每%s秒叠1层印记（上限%d层，每层普怪出手延迟+%s）；被普通波命中引爆每层%s点并续区%s秒（单区至多续%s秒）。" % [
							_num(b.interval), int(b.stack_cap), _pct(b.delay_bonus), _num(b.damage_per_stack),
							_num(b.extend_seconds), _num(b.extend_cap)
						]
					return "相邻重叠封锁区融合成连片二维画布；玩家踏于己方区域时移速+%s、冲刺冷却恢复+%s。" % [
						_pct(l.move_bonus), _pct(l.dash_recovery_bonus)
					]
				"active":
					if not leaped:
						return "横向折痕波推挤敌人至多%s进入最近封锁区（冲击%s点）并引爆区域坍塌%s点且定身%s秒；无区则生成%d层区%s秒。" % [
							_num(b.push), _num(b.damage), _num(b.collapse_damage), _num(b.root_seconds),
							int(b.layers), _num(b.duration)
						]
					return "坍塌%s秒后二次回缩折痕造成%s点并续铺%d层基础区（多区重叠同敌单套上限%s点，不引爆终极画卷）。" % [
						_num(l.delay), _num(l.damage), int(l.new_layers), _num(l.damage_cap)
					]
				"ultimate":
					if not leaped:
						return "展开半径%s微型二向箔画卷持续%s秒：敌人与常规敌弹减速%s，每%s秒受%s点；最终压平%s点并抹除低于%s普怪。" % [
							_num(b.radius), _num(b.duration), _pct(b.slow), _num(b.interval), _num(b.damage),
							_num(b.final_damage), _pct(b.execute_normal)
						]
					return "画卷期间普通波自动展宽覆盖整张画卷；终结压平对精英与Boss额外追加%s点并附加%s易伤持续%s秒。" % [
						_num(l.elite_boss_bonus), _pct(l.vulnerability), _num(l.duration)
					]
	return ""


static func _num(value: Variant) -> String:
	var f := float(value)
	if is_equal_approx(f, roundf(f)):
		return str(int(roundf(f)))
	var text := String.num(f, 2)
	if text.contains("."):
		text = text.rstrip("0").rstrip(".")
	return text


static func _pct(ratio: Variant) -> String:
	return "%s%%" % _num(float(ratio) * 100.0)
