extends LevelBase
## 码头登陆区（入口 / 安全区）
## 任务点由 data/missions.json 分配：码头调度塔（东侧广场）、配电节点、北端区域门；场景 = level_s1_dock.glb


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
	main.show_dialog("操作指引", [
		"移动：W A S D　　冲刺：Shift　　普通攻击：J　　净化脉冲：K",
		"挥击（J）可弹反敌方弹幕，并将其反弹回敌人。",
		"主目标：靠近能源节点，按住 E 修复。",
		"受击会打断读条；节点附近的怪物会拖慢读条。",
		"修复完成即开启区域门；任务地标、装备与存档点为可选内容。",
		"按 M / Tab 打开区域地图，Esc 关闭。",
	])
