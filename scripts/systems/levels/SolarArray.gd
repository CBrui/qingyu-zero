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
	add_spawn("start", Vector3(0, 0.05, 9))
	add_spawn("beacon", Vector3(0, 0.05, 9))
	add_spawn("checkpoint", Vector3(0, 0.05, 9))

	# 光伏阵列（成排倾斜面板，部分碎裂渗出电弧）
	add_solar_panel(Vector3(-8, 0, 1), 0.15)
	add_solar_panel(Vector3(8, 0, 0), -0.15)
	add_solar_panel(Vector3(-9, 0, -10), 0.1)
	add_solar_panel(Vector3(9, 0, -11), -0.1)
	add_solar_panel(Vector3(0, 0, -15), 0.0)
	add_box_visual(self, Vector3(2.4, 0.1, 0.12), Vector3(-8, 1.42, 1), Color(1.0, 0.55, 0.25), 3.0)
	add_box_visual(self, Vector3(0.12, 0.1, 1.6), Vector3(8, 1.42, 0), Color(1.0, 0.45, 0.2), 3.0)

	# 怪物：怪① 漏电巡检无人机 ×3
	add_enemy_spawn("drone", Vector3(-7, 0.0, -4))
	add_enemy_spawn("drone", Vector3(6, 0.0, -7))
	add_enemy_spawn("drone", Vector3(0, 0.0, -12))

	# 支线 · 维修通道（绝缘护甲）
	add_box_collider(self, Vector3(0.8, 2.6, 7.0), Vector3(-15.2, 1.3, -8), Color(0.2, 0.14, 0.13))
	add_box_collider(self, Vector3(0.8, 2.6, 7.0), Vector3(-20.0, 1.3, -8), Color(0.2, 0.14, 0.13))
	add_box_visual(self, Vector3(4.0, 0.1, 7.0), Vector3(-17.6, 0.03, -8), Color(0.2, 0.2, 0.24))
	add_equipment_pickup("insulated_armor", Vector3(-17.6, 0, -10), "maintenance_tunnel")

	# 能源节点（光伏阵列的清洁能源节点）
	add_power_node(Vector3(13.0, 0, 5.5))

	# 通往风电坡地
	add_gate("wind_slope", Vector3(0, 0, -18))
