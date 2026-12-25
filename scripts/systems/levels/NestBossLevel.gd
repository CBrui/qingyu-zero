extends LevelBase
## 岛心 · 污染母巢（Boss 区）
## 任务链「岛心 · 归零」：先到母巢外环锚点登记，再击破护盾击败 Boss（三节点破盾）。
## 场景 = level_s4_core.glb（母巢环 + 电缆）；任务链并入原储能站核心内容，见 data/missions.json。


func _init() -> void:
	region_id = "nest"
	needs_node = false  # Boss 区没有能源节点（也由 missions.json 的 needs_node 决定）


func _ground_color() -> Color:
	return Color(0.17, 0.1, 0.2)


func _sky_color() -> Color:
	return Color(0.05, 0.03, 0.08)


func _fog_color() -> Color:
	return Color(0.32, 0.2, 0.38)


func _on_boss_defeated() -> void:
	await get_tree().create_timer(1.6).timeout
	var main := get_tree().get_first_node_in_group("main")
	if main != null and main.has_method("show_ending"):
		main.show_ending()
