extends LevelBase
## 光伏阵列区（主路线 · 怪物区 1）：3 只漏电巡检无人机；支线·维修通道 → 绝缘护甲


func _init() -> void:
	region_id = "solar_array"


func _ground_color() -> Color:
	return Color(0.27, 0.17, 0.15)


func _sky_color() -> Color:
	return Color(0.09, 0.04, 0.05)


func _fog_color() -> Color:
	return Color(0.42, 0.24, 0.2)


func _build_layout() -> void:
	# 陆地范围约 X[-15,23] Z[-22.6,-3]（岛屿西南地块）
	add_spawn("start", Vector3(9, 0.05, -9.5))
	add_spawn("beacon", Vector3(9, 0.05, -9.5))
	add_spawn("checkpoint", Vector3(9, 0.05, -9.5))

	# 怪物：怪① 漏电巡检无人机 ×3
	add_enemy_spawn("drone", Vector3(2, 0.0, -13.5))
	add_enemy_spawn("drone", Vector3(15, 0.0, -13.5))
	add_enemy_spawn("drone", Vector3(9, 0.0, -19.0))

	# 支线 · 维修通道（绝缘护甲）
	add_equipment_pickup("insulated_armor", Vector3(20, 0, -11), "maintenance_tunnel")

	# 能源节点（光伏阵列的清洁能源节点）
	add_power_node(Vector3(13.0, 0, 5.5))

	# 通往风电坡地
	add_gate("wind_slope", Vector3(9, 0, -22.0))
