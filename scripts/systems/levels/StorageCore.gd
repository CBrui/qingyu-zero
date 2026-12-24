extends LevelBase
## 储能站核心（主路线 · 怪物区 3）
## 任务链「储能站核心溯源」：读「盖娅」日志 → 清电容兽 → 收装备 → 校验储能舱 → 重启节点。
## 点位按整岛东北储能站区的陆地 / 舱列分布分配，见 data/missions.json。


func _init() -> void:
	region_id = "storage_core"


func _ground_color() -> Color:
	return Color(0.14, 0.2, 0.24)


func _sky_color() -> Color:
	return Color(0.04, 0.06, 0.09)


func _fog_color() -> Color:
	return Color(0.28, 0.4, 0.46)


func _on_site_interacted(site_id: String, _player: Node) -> void:
	if site_id != "gaia_log":
		return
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
