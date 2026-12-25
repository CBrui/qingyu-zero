extends Node
## 动作截图脚本：godot --path . res://tests/ActionCapture.tscn
## 逐个摆出 idle / run / dash / attack / hit / death 姿态，存到 user://shots/action_*.png
## 用于核对 MechaAnimator 的程序化动作在实机画面里是否可辨识。

var _main: Node


func _ready() -> void:
	await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute("user://shots")
	_main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(_main)
	await _wait(25)
	if _main.dialog.visible:
		_main.dialog.close()
	await _wait(10)

	var p: Node = _main.current_level.player
	p.global_position = Vector3(0, 0.05, 0)
	p.camera.fov = 32.0
	await _wait(40)

	# idle（待机呼吸）
	await _shot("action_idle")

	# 鼠标轨道相机：cam_yaw 转 35°（相机绕到玩家侧后方）拍一张，再转回
	p.cam_yaw = deg_to_rad(35.0)
	await _wait(45)
	await _shot("action_view_rotated")
	p.cam_yaw = 0.0
	await _wait(45)

	# 右键锁敌：在玩家前方放一只无人机并锁定，拍头顶 LockMarker 标记
	var drone: Node = load("res://scenes/enemies/Drone.tscn").instantiate()
	drone.setup("drone", "dock")
	_main.current_level.add_child(drone)
	drone.global_position = p.global_position + Vector3(3.5, 0.0, -3.5)
	await _wait(6)
	p._toggle_lock()
	await _wait(12)
	await _shot("action_lock")
	p._clear_lock()
	drone.queue_free()
	await _wait(6)

	# 暂停菜单（Esc）：拍一张暂停画面后恢复
	_main.pause_menu.open()
	await _wait(8)
	await _shot("action_pause")
	_main.pause_menu.close()
	await _wait(8)

	# run（移动：步频起伏 + 侧摆 + 前倾）
	Input.action_press("move_forward")
	await _wait(18)
	await _shot("action_run")
	Input.action_release("move_forward")
	await _wait(12)

	# dash（前倾 + 尾焰）
	p.dash_timer = 0.18
	await _wait(5)
	await _shot("action_dash")
	p.dash_timer = 0.0
	await _wait(12)

	# attack（武器前刺 + 刀光）
	p._start_attack()
	await _wait(3)
	await _shot("action_attack")
	p.swing_timer = 0.0
	await _wait(16)

	# hit（后仰）
	p.invincible_timer = 0.4
	p._flash_timer = 0.12
	await _wait(5)
	await _shot("action_hit")
	p.invincible_timer = 0.0
	p._flash_timer = 0.0
	await _wait(12)

	# death（前倒）
	p._dead = true
	await _wait(38)
	await _shot("action_death")

	print("ACTION_STATE=", p.animator.current_state())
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
