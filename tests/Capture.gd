extends Node
## 开发用截图脚本：godot --path . res://tests/Capture.tscn
## 把几个关键画面存到 user://shots/*.png，便于无头环境外的视觉检查

var _main: Node


func _ready() -> void:
	await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute("user://shots")
	_main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(_main)
	await _wait(25)
	if _main.dialog.visible:
		await _shot("01_intro")
		_main.dialog.close()
	await _wait(12)
	await _shot("02_dock")
	# 能源节点 + 任务目标面板：修复前 / 读条中 / 修复后
	var p0: Node3D = _main.current_level.player
	var dock_node: Node3D = _main.current_level.power_node
	p0.global_position = dock_node.global_position + Vector3(0, 0.05, 1.5)
	await _wait(28)
	await _shot("06_objective_before")
	dock_node.repair_time = 0.4
	Input.action_press("interact")
	await _wait(10)
	await _shot("06b_repairing")
	await _wait(90)
	Input.action_release("interact")
	await _wait(26)
	await _shot("07_objective_after")
	# 展示武器栏与当前装备面板（护甲 + 三把武器，切到 2 号脉冲电刃）
	GameState.equip("insulated_armor")
	GameState.equip("pulse_blade")
	GameState.equip("purify_hammer")
	GameState.select_weapon_slot(2)
	# 走到信标旁触发交互提示，并弹一条 Toast，检查左侧提示区排版
	var p: Node3D = _main.current_level.player
	p.global_position = Vector3(15.4, 0.5, 14.2)
	GameState.toast("提示：按 1–4 切换武器 · Q 快速切换")
	await _wait(24)
	await _shot("05_weapons")
	await _main.go_to_region("solar_array", "start")
	await _wait(45)
	await _shot("03_solar_array")
	await _main.go_to_region("wind_slope", "start")
	await _wait(45)
	await _shot("03b_wind_slope")
	await _main.go_to_region("nest", "start")
	await _wait(45)
	await _shot("04_boss")
	print("SHOTS_DIR=", ProjectSettings.globalize_path("user://shots"))
	AudioManager.stop_footstep_loop()
	AudioManager.stop_bgm(0.05)
	for c in AudioManager.get_children():
		if c is AudioStreamPlayer:
			var ap: AudioStreamPlayer = c
			ap.stop()
			ap.stream = null
			ap.queue_free()
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()


func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png("user://shots/%s.png" % shot_name)
	print("saved ", shot_name)
