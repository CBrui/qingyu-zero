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
	# 陆地：西块 X[-18,8] Z[-14,4] + 东块 X[14,30] Z[-2,14]，中部相连（X[-14,26] Z[-10,-4]），
	# 其余是海面。所有点位都放在陆地上。
	add_spawn("start", Vector3(-4, 0.05, -2.0))
	add_spawn("beacon", Vector3(-10, 0.05, -3.0))
	add_spawn("checkpoint", Vector3(-10, 0.05, -3.0))

	# 怪物：怪① 漏电巡检无人机 ×3（西块两只 + 东块一只）
	add_enemy_spawn("drone", Vector3(-3, 0.0, -8.0))
	add_enemy_spawn("drone", Vector3(2, 0.0, -3.0))
	add_enemy_spawn("drone", Vector3(18, 0.0, 2.0))

	# 支线 · 维修通道（绝缘护甲，东块远端）
	add_equipment_pickup("insulated_armor", Vector3(24, 0, 10), "maintenance_tunnel")

	# 能源节点（光伏阵列的清洁能源节点）
	add_power_node(Vector3(16.0, 0, -2.0))

	# 通往风电坡地（西北陆缘）
	add_gate("wind_slope", Vector3(-12.0, 0, -10.0))
