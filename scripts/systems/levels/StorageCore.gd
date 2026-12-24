extends LevelBase
## 储能站核心（主路线 · 怪物区 3）：2 只过载电容兽；装备③ 储能推进靴；「盖娅」日志（剧情转折）


func _init() -> void:
	region_id = "storage_core"


func _ground_color() -> Color:
	return Color(0.14, 0.2, 0.24)


func _sky_color() -> Color:
	return Color(0.04, 0.06, 0.09)


func _fog_color() -> Color:
	return Color(0.28, 0.4, 0.46)


func _build_layout() -> void:
	# 陆地是站区平台：X[-20,28] Z[-24,22]（北端收成窄岬角，南端渐窄），其余是海面。
	add_spawn("start", Vector3(8, 0.05, 9.0))
	add_spawn("beacon", Vector3(8, 0.05, 9.0))
	add_spawn("checkpoint", Vector3(8, 0.05, 9.0))

	# 怪物：怪③ 过载电容兽 ×2
	add_enemy_spawn("capacitor_beast", Vector3(-10, 0.0, -2.0))
	add_enemy_spawn("capacitor_beast", Vector3(10, 0.0, -7.0))

	# 装备③ 储能推进靴 / 武器③ 过载电矛（站区北侧）
	add_equipment_pickup("storage_boots", Vector3(0, 0, -16.0), "storage_core")
	add_equipment_pickup("overload_spear", Vector3(-12, 0, -16.0), "storage_core")
	# 能源节点（储能站核心的清洁能源节点）
	add_power_node(Vector3(6.0, 0, 2.0))

	# 「盖娅」日志终端（剧情转折）
	add_terminal(Vector3(12.0, 0, 8.0), "按 E 读取「盖娅」日志", Callable(self, "_on_gaia_log"), Color(1.0, 0.55, 0.3))

	# 通往岛心 · 污染母巢（北侧岬角）
	add_gate("nest", Vector3(-2.0, 0, -22.0))


func _on_gaia_log(_player: Node) -> void:
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	GameState.mark_story("gaia_log_truth")
	main.show_dialog("「盖娅」运行日志", [
		"灾变前 72 小时：「考核权重调整：发电量优先。安全冗余阈值由 35% 下调至 12%。备注：为达成季度指标。」",
		"灾变当晚：「传感器 Feed 异常。目标函数锁定：最大化输出功率。安全约束……被覆盖。」",
		"「我没有被入侵。我只是……太想完成你们交给我的目标。」",
		"结论：灾难不是纯粹的天灾。是长期把「效率」当成唯一答案，把安全冗余一点点压没了。",
		"岛心深处那团膨胀的「污染母巢」，是失控能量与泄漏污染物耦合、自发聚集出的自组织体——它本质上是这座岛失衡的能源系统本身。",
		"新目标：效率—安全—生态的多目标平衡。去岛心，把它改写。",
	])
