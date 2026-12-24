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
	add_spawn("start", Vector3(0, 0.05, 10))
	add_spawn("beacon", Vector3(-7, 0.05, 8))
	add_spawn("checkpoint", Vector3(-7, 0.05, 8))

	# 入口信标（Boss 战失败可直接在岛心入口重试）
	add_beacon("nest", Vector3(-7, 0, 8), false)

	# 场地四周的残骸柱
	for p in [Vector3(-15, 0, -10), Vector3(15, 0, -10), Vector3(-16, 0, 2), Vector3(16, 0, 2)]:
		add_box_collider(self, Vector3(1.8, 5.0, 1.8), p + Vector3(0, 2.5, 0), Color(0.2, 0.12, 0.24))
		add_box_visual(self, Vector3(0.3, 0.3, 0.3), p + Vector3(0, 5.2, 0), Color(1.0, 0.45, 0.2), 2.5)

	# Boss：污染母巢（3 个泄能节点由 Boss 自己生成）
	add_enemy_spawn("nest_boss", Vector3(0, 0, -4))


func _on_boss_defeated() -> void:
	await get_tree().create_timer(1.6).timeout
	var main := get_tree().get_first_node_in_group("main")
	if main != null and main.has_method("show_ending"):
		main.show_ending()
