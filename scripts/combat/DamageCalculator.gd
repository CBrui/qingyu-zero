class_name DamageCalculator
extends RefCounted
## 伤害公式集中实现（技术文档 2.2）—— 纯函数，便于单测
## 玩家 → 敌人：max(1, 攻击 × 倍率 − 目标防御)，暴击再乘暴击倍率
## 敌人 → 玩家：max(1, 敌人攻击 − 玩家防御) × (1 − 抗性)

static func player_attack(attack: float, skill_multiplier: float, target_defense: float,
		combat: Dictionary, roll_hit: float, roll_crit: float) -> Dictionary:
	var hit_rate: float = float(combat.get("hit_rate", 1.0))
	if roll_hit >= hit_rate:
		return {"hit": false, "crit": false, "damage": 0}
	var dmg: float = max(1.0, attack * skill_multiplier - target_defense)
	var crit: bool = roll_crit < float(combat.get("crit_chance", 0.0))
	if crit:
		dmg *= float(combat.get("crit_multiplier", 1.0))
	return {"hit": true, "crit": crit, "damage": max(1, int(round(dmg)))}


static func enemy_attack(enemy_attack_value: float, player_defense: float, resistance: float = 0.0) -> int:
	var dmg: float = max(1.0, enemy_attack_value - player_defense)
	dmg *= 1.0 - clampf(resistance, 0.0, 0.9)
	return max(1, int(round(dmg)))
