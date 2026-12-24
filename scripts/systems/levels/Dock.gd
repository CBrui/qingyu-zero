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
	add_spawn("start", Vector3(0, 0.05, 9))
	add_spawn("beacon", Vector3(-5.5, 0.05, 4.5))
	add_spawn("checkpoint", Vector3(-5.5, 0.05, 4.5))

	# 混凝土栈桥
	add_box_visual(self, Vector3(7.0, 0.12, 16.0), Vector3(0, 0.02, 2.0), Color(0.3, 0.36, 0.4))
	# 栈桥两侧的引导灯
	for i in 5:
		var lz: float = 8.0 - float(i) * 3.0
		add_box_visual(self, Vector3(0.2, 0.2, 0.2), Vector3(-3.3, 0.32, lz), Color(0.4, 0.95, 1.0), 2.6)
		add_box_visual(self, Vector3(0.2, 0.2, 0.2), Vector3(3.3, 0.32, lz), Color(0.4, 0.95, 1.0), 2.6)

	# 近处堆放的货箱
	add_box_collider(self, Vector3(1.4, 1.2, 1.4), Vector3(-7.0, 0.6, 11.0), Color(0.24, 0.4, 0.44))
	add_box_collider(self, Vector3(1.0, 0.9, 1.0), Vector3(-8.4, 0.45, 11.6), Color(0.28, 0.44, 0.46))
	add_box_collider(self, Vector3(1.2, 1.0, 1.2), Vector3(7.2, 0.5, 12.0), Color(0.26, 0.42, 0.46))

	# 集装箱
	add_box_collider(self, Vector3(3.2, 2.2, 2.2), Vector3(-12, 1.1, 0), Color(0.2, 0.44, 0.52))
	add_box_collider(self, Vector3(2.4, 1.8, 2.4), Vector3(11, 0.9, 1), Color(0.22, 0.4, 0.46))
	add_box_collider(self, Vector3(3.0, 2.4, 2.4), Vector3(13, 1.2, -9), Color(0.2, 0.42, 0.5))

	# 停靠的运维艇
	add_box_collider(self, Vector3(2.2, 1.0, 4.6), Vector3(-14, 0.5, 12), Color(0.82, 0.86, 0.88))
	add_box_visual(self, Vector3(1.6, 0.8, 1.8), Vector3(-14, 1.4, 12.6), Color(0.35, 0.75, 0.9), 0.4)

	# 风机剪影
	add_turbine(Vector3(-16, 0, -10), 1.1)
	add_turbine(Vector3(17, 0, -15), 1.3)

	# 能源信标 / 引导终端 / 能源节点
	add_beacon("dock", Vector3(-6, 0, 4.5), false)
	add_terminal(Vector3(4.5, 0, 5.0), "按 E 查看操作指引", Callable(self, "_on_guide"))
	add_power_node(Vector3(7.5, 0, -4.0))

	# 通往光伏阵列区
	add_gate("solar_array", Vector3(0, 0, -18))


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
