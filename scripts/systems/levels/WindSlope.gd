extends LevelBase
## 风电坡地（主路线 · 怪物区 2）：3 只污染浮游体（掉落脉冲电刃）；
## 支线·净化观测台 → 存档点 + 回血补给 + 能源信标


func _init() -> void:
	region_id = "wind_slope"


func _ground_color() -> Color:
	return Color(0.16, 0.28, 0.24)


func _sky_color() -> Color:
	return Color(0.05, 0.1, 0.13)


func _fog_color() -> Color:
	return Color(0.36, 0.52, 0.52)


func _build_layout() -> void:
	# 陆地范围约 X[-36,34] Z[-16,14]（岛屿西北地块；北侧陆地在东半边）
	add_spawn("start", Vector3(0, 0.05, 2.0))
	add_spawn("beacon", Vector3(-21, 0.05, 3.0))
	add_spawn("checkpoint", Vector3(-21, 0.05, 3.0))

	# 怪物：怪② 污染浮游体 ×3
	add_enemy_spawn("wisp", Vector3(-10, 0.0, 0.0))
	add_enemy_spawn("wisp", Vector3(8, 0.0, -6.0))
	add_enemy_spawn("wisp", Vector3(-20, 0.0, -2.0))

	# 支线 · 净化观测台（存档 + 回血 + 信标）
	add_beacon("wind_slope", Vector3(-21, 0, 3.0), true)
	# 武器④ 净化重锤（支线拾取）
	add_equipment_pickup("purify_hammer", Vector3(-21, 0, -1.0), "purification_deck")

	# 能源节点（风电坡地的清洁能源节点）
	add_power_node(Vector3(-18.0, 0, 4.0))

	# 通往储能站核心（东北陆缘）
	add_gate("storage_core", Vector3(14, 0, -10.0))
