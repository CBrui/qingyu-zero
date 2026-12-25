extends LevelBase
## 码头登陆区（入口 / 安全区）
## 任务点由 data/missions.json（整张岛屿地图）分配：码头调度塔、配电节点、北缘区域门


func _init() -> void:
	region_id = "dock"


func _ground_color() -> Color:
	return Color(0.16, 0.32, 0.34)


func _sky_color() -> Color:
	return Color(0.04, 0.11, 0.15)


func _fog_color() -> Color:
	return Color(0.3, 0.55, 0.58)


func _on_site_interacted(site_id: String, _player: Node) -> void:
	if site_id != "dock_briefing":
		return
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	main.show_dialog("操作指引 · 登陆校验", [
		"移动：W A S D　　冲刺：Shift（消耗能量）",
		"普通攻击：J　　净化脉冲：K（消耗 30 能量，范围伤害）",
		"交互：E　　靠近任务地标、装备、信标、终端时会出现按键提示",
		"任务按左侧「区域目标」清单顺序推进：先到地标校准，再清怪 / 拾装备 / 重启能源节点。",
		"按 M / Tab 打开区域地图：整块地形、建筑、任务目标（黄点）、怪物与装备位置一目了然。",
		"地标都标在整岛地图上（data/missions.json 的 island_pos 为整岛模型坐标）。",
		"全部完成后区域净化、区域门开启；支线里有装备和存档点，别错过。",
	])
