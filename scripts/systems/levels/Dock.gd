extends LevelBase
## 码头登陆区（入口 / 安全区）：出生点、教学终端、能源信标、通往光伏阵列的区域门


func _init() -> void:
	region_id = "dock"


func _ground_color() -> Color:
	return Color(0.16, 0.32, 0.34)


func _sky_color() -> Color:
	return Color(0.04, 0.11, 0.15)


func _fog_color() -> Color:
	return Color(0.3, 0.55, 0.58)


func _build_layout() -> void:
	# 陆地范围约 X[-24,24] Z[-12,12]（岛屿南端码头地块；全岛统一缩放，陆地铺满场地）
	add_spawn("start", Vector3(2, 0.05, 4.0))
	add_spawn("beacon", Vector3(-15, 0.05, 1.0))
	add_spawn("checkpoint", Vector3(-15, 0.05, 1.0))

	# 能源信标 / 引导终端 / 能源节点
	add_beacon("dock", Vector3(-15, 0, 1.0), false)
	add_terminal(Vector3(10, 0, 6.0), "按 E 查看操作指引", Callable(self, "_on_guide"))
	add_power_node(Vector3(4, 0, -2.0))

	# 通往光伏阵列区（北侧陆缘）
	add_gate("solar_array", Vector3(0, 0, -11.0))


func _on_guide(_player: Node) -> void:
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	main.show_dialog("操作指引", [
		"移动：W A S D　　冲刺：Shift（消耗能量）",
		"普通攻击：J　　净化脉冲：K（消耗 30 能量，范围伤害）",
		"交互：E　　靠近装备、信标、终端时会出现按键提示",
		"目标：沿主路线净化四个区域，最后进入岛心平息污染母巢。",
		"进入下一关要满足三个条件：重启能源节点、击败所有怪物、拾取所有装备（进度见左侧「区域目标」）。",
		"提示：区域门要完成本区三个目标才会解锁；支线里有装备和存档点。",
	])
