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
	add_spawn("start", Vector3(0, 0.05, 9))
	add_spawn("beacon", Vector3(12, 0.05, 5))
	add_spawn("checkpoint", Vector3(12, 0.05, 5))

	# 巨大的白色风机塔
	add_turbine(Vector3(-14, 0, -3), 1.2)
	add_turbine(Vector3(13, 0, -13), 1.4)
	add_turbine(Vector3(-13, 0, -14), 1.0)

	# 缓坡（视觉）
	add_box_visual(self, Vector3(11.0, 0.3, 6.0), Vector3(-4, 0.15, -8), Color(0.2, 0.33, 0.28))
	add_box_visual(self, Vector3(8.0, 0.25, 5.0), Vector3(6, 0.12, -11), Color(0.19, 0.31, 0.26))

	# 怪物：怪② 污染浮游体 ×3
	add_enemy_spawn("wisp", Vector3(-6, 0.0, -5))
	add_enemy_spawn("wisp", Vector3(6, 0.0, -8))
	add_enemy_spawn("wisp", Vector3(0, 0.0, -12))

	# 支线 · 净化观测台（存档 + 回血 + 信标）
	add_box_collider(self, Vector3(4.0, 0.4, 4.0), Vector3(13, 0.2, 5), Color(0.24, 0.4, 0.42))
	add_beacon("wind_slope", Vector3(12, 0, 5), true)
	# 武器④ 净化重锤（支线拾取）
	add_equipment_pickup("purify_hammer", Vector3(16.5, 0, 5.5), "purification_deck")

	# 能源节点（风电坡地的清洁能源节点）
	add_power_node(Vector3(-11.0, 0, 5.5))

	# 通往储能站核心
	add_gate("storage_core", Vector3(0, 0, -18))
