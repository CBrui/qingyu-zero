extends LevelBase
## 岛心 · 污染母巢（Boss 区）：Boss「污染母巢」+ 三节点破盾；击败后进入「归零」结局


func _init() -> void:
	region_id = "nest"
	needs_node = false  # Boss 区没有能源节点，击败污染母巢即通关


func _ground_color() -> Color:
	return Color(0.17, 0.1, 0.2)


func _sky_color() -> Color:
	return Color(0.05, 0.03, 0.08)


func _fog_color() -> Color:
	return Color(0.32, 0.2, 0.38)


func _build_layout() -> void:
	# 陆地范围约 X[-24,22] Z[-24,22]（岛心中央地块，基本铺满场地）
	add_spawn("start", Vector3(4, 0.05, 14.0))
	add_spawn("beacon", Vector3(-2, 0.05, 14.0))
	add_spawn("checkpoint", Vector3(-2, 0.05, 14.0))

	# 入口信标（Boss 战失败可直接在岛心入口重试）
	add_beacon("nest", Vector3(-2, 0, 14.0), false)

	# Boss：污染母巢（3 个泄能节点由 Boss 自己生成）
	add_enemy_spawn("nest_boss", Vector3(0, 0, -2.0))


func _on_boss_defeated() -> void:
	await get_tree().create_timer(1.6).timeout
	var main := get_tree().get_first_node_in_group("main")
	if main != null and main.has_method("show_ending"):
		main.show_ending()
