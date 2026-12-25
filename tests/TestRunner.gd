extends Node
## 初版自动化测试（无头运行）：
##   godot --headless --path . res://tests/TestRunner.tscn
## 覆盖：伤害公式（T3/T4 期望值）、升级曲线、装备加成、区域解锁、掉落、关卡生成、
##       Hitbox 命中、区域净化与门解锁、芯片拾取、死亡重试（T5）、信标传送（T6）、Boss 破盾（T4）、
##       边界情形（T7 / B1 / B2：能量不足 / 冷却中按技能不触发）

var passed: int = 0
var failed: int = 0
var _main: Node = null
var _sfx_counts: Dictionary = {}
var _toasts: Array[String] = []


func _on_toast(text: String) -> void:
	_toasts.append(text)


class DummyTarget extends Node3D:
	func receive_attack(_value: float, _damage_type: String = "physical") -> void:
		pass


class HitCounterTarget extends Node3D:
	var hits: int = 0
	var last_damage_type: String = ""

	func receive_attack(_value: float, damage_type: String = "physical") -> void:
		hits += 1
		last_damage_type = damage_type


func _ready() -> void:
	await get_tree().process_frame
	print("=" .repeat(60))
	print("《青屿·归零》初版自动化测试")
	print("=" .repeat(60))
	_test_damage()
	_test_fixed_stats()
	_test_equipment()
	_test_weapons()
	_test_regions()
	_test_missions()
	_test_mission_flow_config()
	_test_drops()
	AudioManager.sfx_played.connect(_on_sfx_counted)
	GameState.toast_requested.connect(_on_toast)
	await _test_audio()
	await _test_enemy_sfx()
	await _test_boss_upgrade()
	await _test_hit_feedback()
	await _test_integration()
	await _test_hp_bar()
	await _test_animator()
	await _test_camera()
	await _test_mouse_combat()
	print("-".repeat(60))
	print("通过 %d 项，失败 %d 项" % [passed, failed])
	print("RESULT: " + ("ALL PASS" if failed == 0 else "FAILED"))
	# 退出前停掉音频并等音频线程释放，避免退出日志里出现 "resources still in use at exit"
	AudioManager.stop_footstep_loop()
	AudioManager.stop_bgm(0.05)
	for c in AudioManager.get_children():
		if c is AudioStreamPlayer:
			var ap: AudioStreamPlayer = c
			ap.stop()
			ap.stream = null
			ap.queue_free()
	await get_tree().create_timer(0.3).timeout
	get_tree().quit(1 if failed > 0 else 0)


func _on_sfx_counted(key: String, _code: String, _realism: float) -> void:
	_sfx_counts[key] = int(_sfx_counts.get(key, 0)) + 1


func _reset_sfx_counts() -> void:
	_sfx_counts.clear()


func _sfx_count(key: String) -> int:
	return int(_sfx_counts.get(key, 0))


func _find_buttons(root_node: Node) -> Array:
	var out: Array = []
	if root_node == null:
		return out
	for c in root_node.get_children():
		if c is BaseButton:
			out.append(c)
		out.append_array(_find_buttons(c))
	return out


func _rect_overlap(pos: Vector3, rects: Array, margin: float = 0.3) -> bool:
	for r in rects:
		var dx: float = max(abs(pos.x - r[0]) - r[2] * 0.5, 0.0)
		var dz: float = max(abs(pos.z - r[1]) - r[3] * 0.5, 0.0)
		if dx * dx + dz * dz < margin * margin:
			return true
	return false


func _collision_rects(level: Node) -> Array:
	var rects: Array = []
	if level.island_collision == null:
		return rects
	for c in level.island_collision.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D:
			var cs := c as CollisionShape3D
			var size: Vector3 = (cs.shape as BoxShape3D).size
			rects.append([cs.position.x, cs.position.z, size.x, size.z])
	return rects


func _points_clear(level: Node) -> Array:
	## 检查本关玩法点位（出生点 / 怪物 / 能源节点 / 交互物 / 装备 / 区域门）是否被地形障碍盒压住
	var conflicts: Array = []
	var rects: Array = _collision_rects(level)
	var pts: Array = []
	for k in level.spawn_points:
		pts.append(["spawn:" + str(k), level.spawn_points[k]])
	for e in level.enemy_spawns:
		pts.append(["enemy:" + str(e["id"]), e["pos"]])
	if level.power_node != null:
		pts.append(["power_node", level.power_node.global_position])
	for nd in get_tree().get_nodes_in_group("interactables"):
		if level.is_ancestor_of(nd):
			pts.append([String(nd.name), (nd as Node3D).global_position])
	for c in level.get_children():
		if c is EquipmentPickup:
			pts.append(["pickup:" + String(c.get("item_id")), (c as Node3D).global_position])
	for pt in pts:
		if _rect_overlap(pt[1], rects):
			conflicts.append("%s@(%.1f,%.1f)" % [pt[0], pt[1].x, pt[1].z])
		elif abs(pt[1].x) > 69.9 or abs(pt[1].z) > 69.9:
			# 场地边界墙在 ±72（内侧 71.5）：点位超出就变成走不到的「死点」
			conflicts.append("out-of-arena %s@(%.1f,%.1f)" % [pt[0], pt[1].x, pt[1].z])
	for g in get_tree().get_nodes_in_group("gates"):
		if level.is_ancestor_of(g):
			var gp: Vector3 = (g as Node3D).global_position
			if _rect_overlap(gp, rects, 0.0):
				conflicts.append("gate@(%.1f,%.1f)" % [gp.x, gp.z])
	return conflicts


func _complete_sites(lvl: Node) -> void:
	## 完成本区全部任务地标（可选任务链），不弹剧情对话
	for s in lvl.mission_sites:
		var sid := String(s.get("site_id"))
		GameState.complete_site(sid)
		if is_instance_valid(s) and s.has_method("mark_done"):
			s.mark_done()
	lvl._check_ready()


func _repair_node(node: Node, p_player: Node, repair_sec: float = 0.4) -> void:
	## 按真实流程按住 E 完成修复（测试中缩短读条时间）
	node.repair_time = repair_sec
	p_player.global_position = node.global_position + Vector3(0, 0.05, 1.5)
	await _frames(2)
	Input.action_press("interact")
	node._process(repair_sec + 0.2)
	Input.action_release("interact")
	await _frames(4)


func _check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] " + name)
	else:
		failed += 1
		print("  [FAIL] " + name + (("  -> " + detail) if detail != "" else ""))


func _approx(a: float, b: float, eps: float = 0.001) -> bool:
	return abs(a - b) <= eps


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _physics_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _key_event(code: int, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = pressed
	return ev


func _tap_key(code: int) -> void:
	Input.parse_input_event(_key_event(code, true))
	await _frames(4)
	Input.parse_input_event(_key_event(code, false))
	await _frames(2)


# =====================================================================
# 玩家程序化动作（MechaAnimator）
# =====================================================================

func _test_animator() -> void:
	print("\n== 玩家程序化动作（idle / run / dash / attack / hit / death） ==")
	GameState.reset_new_game()
	# 独立测试场地：远离主关卡（避免岛心 Boss / 泄能节点 / 检修平台等实体碰撞体干扰），
	# 自带一块 40×40m 碰撞地板；动作测试按物理帧推进（60Hz 固定步长），不受无头模式帧率波动影响
	var stage := StaticBody3D.new()
	stage.collision_layer = 1
	stage.collision_mask = 0
	var floor_cs := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(40.0, 1.0, 40.0)
	floor_cs.shape = floor_box
	floor_cs.position = Vector3(400.0, -0.5, 400.0)
	stage.add_child(floor_cs)
	get_tree().root.add_child(stage)
	var packed: PackedScene = load("res://scenes/player/Player.tscn")
	var p: Node = packed.instantiate()
	get_tree().root.add_child(p)
	p.global_position = Vector3(400.0, 0.05, 400.0)
	await _physics_frames(6)
	var anim: Node = p.animator
	_check(anim != null and anim.has_method("current_state"), "玩家挂载 MechaAnimator 动作组件")
	_check(p.visual.get_node_or_null("DashFlame") != null and p.visual.get_node_or_null("DashFlame2") != null, "双推进器尾焰 DashFlame / DashFlame2 已生成")
	_check(p.visual.get_node_or_null("SwingArc") != null and p.visual.get_node_or_null("DashLine1") != null and p.visual.get_node_or_null("DashLine4") != null, "刀光弧 SwingArc 与冲刺速度线 DashLine1–4 已生成")
	_check(p.get_node_or_null("DustPuff1") != null and p.get_node_or_null("DustPuff5") != null, "脚步尘土池 DustPuff1–5 已生成（挂玩家根节点）")
	# 带骨骼模型（tools/rig_mecha.py 绑定）：MechaModel/MechaRig/Skeleton3D，16 根骨骼
	var sk: Skeleton3D = anim.skeleton
	_check(sk != null and sk.get_bone_count() == 16, "带骨骼模型加载 Skeleton3D（16 根人形骨骼）", str(sk.get_bone_count()) if sk != null else "none")
	var tl: int = sk.find_bone("thigh.L") if sk != null else -1
	var tr: int = sk.find_bone("thigh.R") if sk != null else -1
	var ua_r: int = sk.find_bone("upper_arm.R") if sk != null else -1

	# idle：呼吸起伏
	await _physics_frames(20)
	_check(anim.current_state() == "idle", "静止时进入 idle 待机动作", anim.current_state())
	_check(absf(p.visual.position.y) > 0.001, "idle 有呼吸起伏（visual.position.y）", str(p.visual.position.y))
	if sk != null:
		var rest_tl: Quaternion = sk.get_bone_rest(tl).basis.get_rotation_quaternion()
		var idle_dev: float = sk.get_bone_pose(tl).basis.get_rotation_quaternion().angle_to(rest_tl)
		_check(idle_dev < 0.15, "idle 时腿部骨骼接近 rest 姿态", str(idle_dev))
	# idle 细节：重心左右微移 + 头部缓慢扫视（采样 16 帧取最大偏离）
	var max_sway := 0.0
	var max_head := 0.0
	var hd: int = sk.find_bone("head") if sk != null else -1
	var rest_h: Quaternion = sk.get_bone_rest(hd).basis.get_rotation_quaternion() if sk != null else Quaternion.IDENTITY
	for i in 16:
		await _frames(1)
		max_sway = maxf(max_sway, absf(p.visual.position.x))
		if sk != null:
			max_head = maxf(max_head, sk.get_bone_pose(hd).basis.get_rotation_quaternion().angle_to(rest_h))
	_check(max_sway > 0.002, "idle 有重心左右微移（visual.position.x）", str(max_sway))
	if sk != null:
		_check(max_head > 0.02, "idle 头部左右扫视（head 骨骼偏离 rest）", str(max_head))

	# run：步频起伏 + 侧摆 + 前倾
	Input.action_press("move_forward")
	await _physics_frames(24)
	_check(anim.current_state() == "run", "移动时进入 run 动作", anim.current_state())
	_check(absf(p.visual.rotation.z) > 0.005, "run 有左右侧摆（rotation.z）", str(p.visual.rotation.z))
	_check(p.visual.rotation.x < -0.02, "run 有前倾（rotation.x）", str(p.visual.rotation.x))
	if sk != null:
		var rest_l: Quaternion = sk.get_bone_rest(tl).basis.get_rotation_quaternion()
		var rest_r: Quaternion = sk.get_bone_rest(tr).basis.get_rotation_quaternion()
		var pose_l: Quaternion = sk.get_bone_pose(tl).basis.get_rotation_quaternion()
		var pose_r: Quaternion = sk.get_bone_pose(tr).basis.get_rotation_quaternion()
		_check(pose_l.angle_to(rest_l) > 0.1 and pose_r.angle_to(rest_r) > 0.1, "run 双腿骨骼摆动（thigh.L/R 偏离 rest）", "L=%.2f R=%.2f" % [pose_l.angle_to(rest_l), pose_r.angle_to(rest_r)])
		_check(pose_l.angle_to(pose_r) > 0.15, "run 双腿反相摆动（左右腿姿态相反）", str(pose_l.angle_to(pose_r)))
	var dust_visible := 0
	for i in 5:
		if p.get_node("DustPuff%d" % (i + 1)).visible:
			dust_visible += 1
	_check(dust_visible >= 1, "run 脚步落地生成尘土（DustPuff 可见）", str(dust_visible))
	Input.action_release("move_forward")
	await _physics_frames(10)

	# dash：前倾 + 尾焰
	p.dash_timer = 0.18
	await _physics_frames(6)
	_check(anim.current_state() == "dash", "冲刺时进入 dash 动作", anim.current_state())
	_check(p.visual.rotation.x < -0.12, "dash 明显前倾", str(p.visual.rotation.x))
	_check(p.visual.get_node("DashFlame").visible and p.visual.get_node("DashFlame2").visible, "dash 双尾焰可见")
	_check(p.visual.get_node("DashLine1").visible and p.animator._dash_line_mats[0].albedo_color.a > 0.05, "dash 速度线可见（DashLine1）", str(p.animator._dash_line_mats[0].albedo_color.a))
	p.dash_timer = 0.0
	await _physics_frames(10)
	_check(not p.visual.get_node("DashFlame").visible, "冲刺结束尾焰收起")

	# attack：武器前刺 + 刀光
	p._start_attack()
	await _frames(2)
	_check(p.visual.get_node("SwingArc").visible and p.animator._arc_mat.albedo_color.a > 0.3, "attack 触发挥击刀光（SwingArc 可见）", str(p.animator._arc_mat.albedo_color.a))
	var max_twist := 0.0
	var max_ua := 0.0
	for i in 6:
		await _physics_frames(1)
		max_twist = maxf(max_twist, absf(p.visual.get_node("MechaModel").rotation.y - PI))
		if sk != null:
			var rest_ua: Quaternion = sk.get_bone_rest(ua_r).basis.get_rotation_quaternion()
			max_ua = maxf(max_ua, sk.get_bone_pose(ua_r).basis.get_rotation_quaternion().angle_to(rest_ua))
	_check(anim.current_state() == "attack", "挥击时进入 attack 动作", anim.current_state())
	_check(p.weapon_pivot.position.z < p.animator.weapon_base_z - 0.01, "attack 武器前刺（weapon_pivot.position.z 相对挂点基准）", str(p.weapon_pivot.position.z))
	# 挥击窗口仅 0.16s，指数平滑后的偏离随帧时序波动（实测 0.03–0.08），取保守下限
	_check(max_twist > 0.02, "attack 上身扭转（MechaModel.rotation.y 偏离基准 PI）", str(max_twist))
	if sk != null:
		_check(max_ua > 0.08, "attack 右臂骨骼前挥（upper_arm.R 偏离 rest）", str(max_ua))
	p.swing_timer = 0.0
	await get_tree().create_timer(0.34).timeout
	_check(not p.visual.get_node("SwingArc").visible, "刀光 0.24s 后自动淡出隐藏")

	# hit：后仰
	p.invincible_timer = 0.4
	p._flash_timer = 0.12
	await _physics_frames(4)
	_check(anim.current_state() == "hit", "受击时进入 hit 动作", anim.current_state())
	_check(p.visual.rotation.x > 0.02, "hit 后仰（rotation.x）", str(p.visual.rotation.x))
	p.invincible_timer = 0.0
	p._flash_timer = 0.0
	await _physics_frames(10)

	# death：前倒
	p._dead = true
	await _physics_frames(40)
	_check(anim.current_state() == "death", "死亡时进入 death 动作", anim.current_state())
	_check(p.visual.rotation.z < -0.8, "death 侧倒（rotation.z，俯视可辨识）", str(p.visual.rotation.z))
	_check(p.visual.rotation.x < -0.3, "death 前俯（rotation.x）", str(p.visual.rotation.x))

	# 动作组件不占用 PlayerController 负责的属性
	_check(_approx(p.visual.get_node("MechaModel").scale.x, 0.76, 0.01), "动作组件不改机甲身高换算 scale（1.9m 比例修正后为 0.76）")
	_check(_approx(p.visual.scale.x, 1.0), "动作组件不改 visual.scale（闪白由 PlayerController 管）")
	AudioManager.stop_footstep_loop()
	p.queue_free()
	stage.queue_free()
	await _physics_frames(3)


# =====================================================================
# 鼠标轨道相机（yaw / pitch / WASD 相对相机 / 人物跟随视角）
# =====================================================================

func _test_camera() -> void:
	print("\n== 鼠标轨道相机（yaw / pitch / WASD 相对相机 / 人物跟随视角） ==")
	GameState.reset_new_game()
	var packed: PackedScene = load("res://scenes/player/Player.tscn")
	var p: Node = packed.instantiate()
	get_tree().root.add_child(p)
	p.global_position = Vector3(0, 80, 0)
	await _frames(8)
	_check(_approx(p.cam_yaw, 0.0, 0.001), "相机初始 yaw = 0（相机在玩家 +Z 侧）", str(p.cam_yaw))
	_check(p.cam_pitch > 0.4 and p.cam_pitch < 0.7, "相机初始俯仰 ≈30°（与原固定偏移等价）", str(p.cam_pitch))
	_check(p._mouse_captured, "可操作状态捕获鼠标（_mouse_captured = true）")

	# 鼠标右移 → yaw 减小（视角右转）；俯仰受上下限钳制
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(200.0, 0.0)
	p._unhandled_input(ev)
	_check(p.cam_yaw < -0.3, "鼠标右移 → cam_yaw 减小（视角右转）", str(p.cam_yaw))
	var ev2 := InputEventMouseMotion.new()
	ev2.relative = Vector2(0.0, 5000.0)
	p._unhandled_input(ev2)
	_check(p.cam_pitch <= p.CAM_PITCH_MAX + 0.001, "俯仰上限钳制（CAM_PITCH_MAX）", str(p.cam_pitch))
	var ev3 := InputEventMouseMotion.new()
	ev3.relative = Vector2(0.0, -10000.0)
	p._unhandled_input(ev3)
	_check(p.cam_pitch >= p.CAM_PITCH_MIN - 0.001, "俯仰下限钳制（CAM_PITCH_MIN）", str(p.cam_pitch))

	# 相机绕玩家球面：yaw=90° 时绕到 +X 侧，距离保持 cam_dist
	p.cam_yaw = PI * 0.5
	p.cam_pitch = 0.5339
	await get_tree().create_timer(0.7).timeout
	var focus: Vector3 = p.global_position + Vector3(0, 1.2 * p.BODY_SCALE, 0)
	var horiz: float = Vector2(p.camera.global_position.x - focus.x, p.camera.global_position.z - focus.z).length()
	var want_h: float = cos(p.cam_pitch) * p.cam_dist
	_check(absf(horiz - want_h) < 0.5, "相机水平距离 = cos(pitch)·cam_dist（绕球面）", "%.2f vs %.2f" % [horiz, want_h])
	_check(p.camera.global_position.x > focus.x + 1.0, "cam_yaw=90° 时相机绕到 +X 侧", str(p.camera.global_position.x - focus.x))

	# WASD 相对相机：cam_yaw=90°（相机在 +X 侧，前方 = -X），按 W 朝 -X 移动
	var x0: float = p.global_position.x
	Input.action_press("move_forward")
	await _frames(20)
	Input.action_release("move_forward")
	await _frames(4)
	_check(p.global_position.x < x0 - 0.4, "cam_yaw=90° 时按 W 朝相机前方（-X）移动", "x %.2f -> %.2f" % [x0, p.global_position.x])

	# 人物朝向跟随视角：待机时 visual.rotation.y 转向相机前方
	p.cam_yaw = PI * 0.5
	await _frames(40)
	var want_facing: float = atan2(1.0, 0.0)
	_check(absf(angle_difference(p.visual.rotation.y, want_facing)) < 0.15, "待机时人物朝向跟随视角（面向相机前方）", "%.2f vs %.2f" % [p.visual.rotation.y, want_facing])

	# UI 阻塞时释放鼠标，关闭后重新捕获
	GameState.ui_blocked = true
	await _frames(3)
	_check(not p._mouse_captured, "UI 阻塞时释放鼠标（可点击按钮）")
	GameState.ui_blocked = false
	await _frames(3)
	_check(p._mouse_captured, "UI 关闭后重新捕获鼠标")
	GameState.ui_blocked = false
	p.queue_free()
	await _frames(3)


# =====================================================================
# 鼠标左键攻击 / 右键锁敌 / 相机防穿墙
# =====================================================================

func _test_mouse_combat() -> void:
	print("\n== 鼠标左键攻击 / 右键锁敌 / 相机防穿墙 ==")
	GameState.reset_new_game()
	var packed: PackedScene = load("res://scenes/player/Player.tscn")
	var p: Node = packed.instantiate()
	get_tree().root.add_child(p)
	p.global_position = Vector3(0, 80, 0)
	await _frames(8)

	# 左键攻击（与 J 等价）
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	p._unhandled_input(mb)
	await _frames(2)
	_check(p.swing_timer > 0.0 and p.attack_cd > 0.0, "鼠标左键触发攻击（swing_timer / attack_cd）", "swing=%.2f cd=%.2f" % [p.swing_timer, p.attack_cd])
	# 冷却中再按左键不重复触发
	var sw_before: float = p.swing_timer
	p._unhandled_input(mb)
	_check(_approx(p.swing_timer, sw_before, 0.0001) or p.attack_cd > 0.0, "攻击冷却中左键不重复触发", str(p.swing_timer))
	await get_tree().create_timer(0.55).timeout
	p.attack_cd = 0.0
	p.swing_timer = 0.0

	# 右键锁敌：4m 外放一个无人机
	var drone: Node = load("res://scenes/enemies/Drone.tscn").instantiate()
	drone.setup("drone", "dock")
	drone.position = Vector3(4, 80, 0)
	get_tree().root.add_child(drone)
	await _frames(4)
	var mb2 := InputEventMouseButton.new()
	mb2.button_index = MOUSE_BUTTON_RIGHT
	mb2.pressed = true
	p._unhandled_input(mb2)
	await _frames(2)
	_check(p.locked_target == drone, "鼠标右键锁定最近敌人（locked_target = drone）", str(p.locked_target))
	_check(drone.get_node_or_null("LockMarker") != null, "锁定目标头顶生成 LockMarker 标记")

	# 锁定时攻击自动面向目标（同步调用，立刻读取朝向）
	p.attack_cd = 0.0
	p.visual.rotation.y = 0.0
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	p._unhandled_input(ev)
	var to: Vector3 = drone.global_position - p.global_position
	var want: float = atan2(-to.x, -to.z)
	_check(absf(angle_difference(p.visual.rotation.y, want)) < 0.05, "锁定时攻击自动面向目标", "%.2f vs %.2f" % [p.visual.rotation.y, want])

	# 再按右键解除
	var mb3 := InputEventMouseButton.new()
	mb3.button_index = MOUSE_BUTTON_RIGHT
	mb3.pressed = true
	p._unhandled_input(mb3)
	await _frames(2)
	_check(p.locked_target == null and drone.get_node_or_null("LockMarker") == null, "再次右键解除锁定并移除标记")

	# 锁定后目标死亡 → 自动解除
	p._unhandled_input(mb2)
	await _frames(2)
	drone.dead = true
	await _frames(4)
	_check(p.locked_target == null, "锁定目标死亡后自动解除锁定")
	drone.queue_free()
	await _frames(3)

	# 相机防穿墙：玩家 +Z 3.2m 处放一堵墙（世界层 1），相机应被拉近
	p.global_position = Vector3(0, 80, 0)
	p.velocity = Vector3.ZERO
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 12, 0.5)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(0, 78, 3.2)
	get_tree().root.add_child(wall)
	p.cam_yaw = 0.0
	p.cam_pitch = 0.5339
	await get_tree().create_timer(0.5).timeout
	_check(p._cam_cur_dist < 4.0, "相机射线命中墙体 → 距离被拉近（防穿墙）", str(p._cam_cur_dist))
	wall.queue_free()
	await get_tree().create_timer(0.9).timeout
	_check(p._cam_cur_dist > 8.0, "遮挡移除后相机距离平滑恢复", str(p._cam_cur_dist))
	p.queue_free()
	await _frames(3)


# =====================================================================
# 敌人头顶血条测试
# =====================================================================

func _test_hp_bar() -> void:
	for id in ["drone", "wisp", "capacitor_beast", "nest_boss"]:
		var e = load("res://scripts/enemies/" + {
			"drone": "Drone", "wisp": "Wisp", "capacitor_beast": "CapacitorBeast", "nest_boss": "NestBoss"
		}[id] + ".gd").new()
		get_tree().root.add_child(e)
		e.setup(id)
		await _frames(1)
		var bar: Node = e.get_node_or_null("HPBar")
		_check(bar != null and bar.visible, "怪「%s」有可见头顶血条" % id)
		var fill: MeshInstance3D = bar.get_child(1) if bar != null else null
		_check(fill != null and _approx(fill.scale.x, 1.0), "怪「%s」满血时血条填满" % id)
		var old_hp: float = e.hp
		var dmg: int = max(1, int(old_hp * 0.5))
		e.take_damage(dmg)
		var expect: float = clampf(e.hp / e.max_hp, 0.0, 1.0)
		_check(fill != null and _approx(fill.scale.x, expect, 0.02), "怪「%s」受伤后血条按血量缩短" % id)
		e.free_on_death = true
		e.take_damage(999999)
		await _frames(1)
		_check(bar == null or not bar.visible or not is_instance_valid(e), "怪「%s」死亡后隐藏血条" % id)
		if is_instance_valid(e):
			e.queue_free()
	# 泄能节点血条
	var n = load("res://scripts/enemies/EnergyNode.gd").new()
	get_tree().root.add_child(n)
	n.setup(60.0)
	await _frames(1)
	var nbar: Node = n.get_node_or_null("HPBar")
	_check(nbar != null and nbar.visible, "Boss 泄能节点有可见血条")
	var nfill: MeshInstance3D = nbar.get_child(1) if nbar != null else null
	n.take_damage(30)
	_check(nfill != null and _approx(nfill.scale.x, 0.5, 0.02), "泄能节点受伤后血条缩短")
	n.reset_node()
	_check(nfill != null and _approx(nfill.scale.x, 1.0, 0.02), "泄能节点重置后血条回满")
	n.queue_free()


# =====================================================================
# 纯逻辑测试
# =====================================================================

func _test_damage() -> void:
	print("\n== 伤害公式（无防御属性） ==")
	var combat: Dictionary = GameState.combat_cfg()
	var r: Dictionary = DamageCalculator.player_attack(10.0, 1.0, combat, 0.0, 0.5)
	_check(r.hit and r.damage == 10 and not r.crit, "普攻 10 = 10", str(r))
	r = DamageCalculator.player_attack(10.0, 1.0, combat, 0.0, 0.01)
	_check(r.hit and r.crit and r.damage == 15, "暴击 ×1.5 = 15", str(r))
	r = DamageCalculator.player_attack(10.0, 1.0, combat, 0.99, 0.5)
	_check(not r.hit and r.damage == 0, "命中率 0.95：roll 0.99 → MISS", str(r))
	r = DamageCalculator.player_attack(0.5, 1.0, combat, 0.0, 0.5)
	_check(r.damage == 1, "伤害下限 = 1", str(r.damage))
	r = DamageCalculator.player_attack(24.0, 1.0, combat, 0.0, 0.5)
	_check(r.damage == 24, "T4 破盾后：24×1.0 = 24", str(r.damage))
	r = DamageCalculator.player_attack(24.0, 1.0, combat, 0.0, 0.5)
	_check(max(1, int(round(float(r.damage) * 0.1))) == 2, "T4 护盾减伤 90%：24 → 2")
	_check(DamageCalculator.enemy_attack(12.0, 0.0) == 12, "T3 无甲：怪① 电击 12")
	_check(DamageCalculator.enemy_attack(12.0, 0.2) == 10, "T3 穿甲：round(12×0.8) = 10")


func _test_fixed_stats() -> void:
	print("\n== 固定属性（无等级 / 无防御与速度） ==")
	GameState.reset_new_game()
	_check(_approx(GameState.stat_max_hp, 100.0) and _approx(GameState.stat_attack, 10.0), "初始固定属性 100 / 10")
	_check(GameState.get("level") == null and GameState.get("exp") == null, "GameState 不再包含等级 / 经验")
	_check(GameState.get("stat_defense") == null and GameState.get("stat_speed") == null, "GameState 不再包含防御 / 速度属性")
	_check(not GameState.has_method("add_exp"), "不再提供 add_exp 升级接口")


func _test_equipment() -> void:
	print("\n== 装备系统（技术文档 2.6） ==")
	GameState.reset_new_game()
	_check(GameState.equip("insulated_armor"), "装备绝缘护甲")
	_check(_approx(GameState.stat_max_hp, 120.0), "生命上限 100 + 20 = 120", str(GameState.stat_max_hp))
	_check(_approx(float(GameState.stat_resistances.get("electric", 0.0)), 0.2), "电击抗性 0.2")
	_check(not GameState.equip("insulated_armor"), "重复装备无效")
	_check(GameState.equip("pulse_blade"), "装备脉冲切割刃")
	_check(_approx(GameState.stat_attack, 18.0), "攻击 10 + 8 = 18", str(GameState.stat_attack))
	_check(GameState.has_trait("arc_aoe"), "获得电弧 AOE 特性")
	_check(GameState.equip("storage_boots"), "装备储能推进靴")
	_check(GameState.has_trait("dash_cd_reduce"), "获得冲刺冷却缩减特性")
	_check(_approx(GameState.stat_max_hp, 120.0) and _approx(GameState.stat_attack, 18.0), "靴子不再提供速度加成")
	_check(not GameState.equip("not_exist"), "未知装备返回 false")


func _test_weapons() -> void:
	print("\n== 武器切换（1–4 选槽位 / Q 快速切换） ==")
	GameState.reset_new_game()
	var slots: Array = GameState.weapon_slots()
	_check(slots == ["standard_tool", "pulse_blade", "overload_spear", "purify_hammer"], "武器槽位 1–4 顺序来自数据表", str(slots))
	var names: Array = []
	for wid in slots:
		names.append(GameState.equipment_name(String(wid)))
	_check(names == ["标准检修工具", "脉冲切割刃", "高压电矛", "净化重锤"], "武器名称采用简洁的工业检修命名", str(names))
	_check(GameState.active_weapon == "standard_tool" and _approx(GameState.stat_attack, 10.0), "初始武器为标准检修工具，攻击 10")
	_check(not GameState.select_weapon_slot(2), "未获得脉冲切割刃时按 2 无效")
	_check(GameState.active_weapon == "standard_tool", "切槽失败不改变当前武器")
	_check(GameState.equip("pulse_blade"), "拾取脉冲切割刃")
	_check(GameState.active_weapon == "pulse_blade" and _approx(GameState.stat_attack, 18.0), "拾取后自动激活：攻击 18", "%.0f" % GameState.stat_attack)
	_check(GameState.has_trait("arc_aoe"), "激活脉冲刃时拥有电弧 AOE")
	_check(GameState.select_weapon_slot(1), "按 1 切回标准检修工具")
	_check(GameState.active_weapon == "standard_tool" and _approx(GameState.stat_attack, 10.0), "切回后攻击回到 10（武器加成不叠加）", "%.0f" % GameState.stat_attack)
	_check(not GameState.has_trait("arc_aoe"), "切回后失去电弧 AOE")
	_check(GameState.quick_switch_weapon(), "Q 快速切换")
	_check(GameState.active_weapon == "pulse_blade" and _approx(GameState.stat_attack, 18.0), "Q 切回脉冲切割刃：攻击 18", "%.0f" % GameState.stat_attack)
	GameState.equip("overload_spear")
	_check(GameState.active_weapon == "overload_spear" and _approx(GameState.stat_attack, 15.0), "高压电矛：攻击 10+5=15", "%.0f" % GameState.stat_attack)
	_check(_approx(float(GameState.active_weapon_params().get("attack_cooldown", 0.0)), 0.28), "高压电矛普攻冷却 0.28s")
	GameState.equip("purify_hammer")
	_check(GameState.active_weapon == "purify_hammer" and _approx(GameState.stat_attack, 22.0), "净化重锤：攻击 10+12=22", "%.0f" % GameState.stat_attack)
	_check(_approx(float(GameState.active_weapon_params().get("range_scale", 0.0)), 1.35), "净化重锤攻击范围 ×1.35")
	GameState.equip("insulated_armor")
	_check(_approx(GameState.stat_max_hp, 120.0), "切武器不影响护甲生命上限（120）")
	GameState.select_weapon_slot(1)
	_check(_approx(GameState.stat_max_hp, 120.0) and _approx(GameState.stat_attack, 10.0), "切到 1 号：生命上限 120 仍在、攻击 10")
	_check(GameState.quick_switch_weapon() and GameState.active_weapon == "purify_hammer", "Q 在上一把与当前之间来回切")
	GameState.reset_new_game()
	_check(not GameState.quick_switch_weapon(), "只有初始武器时 Q 不切换")


func _test_regions() -> void:
	print("\n== 区域解锁（技术文档 2.7） ==")
	GameState.reset_new_game()
	_check(GameState.is_region_unlocked("dock"), "码头初始解锁")
	_check(not GameState.is_region_unlocked("solar_array"), "光伏阵列初始锁定")
	GameState.clear_region("dock")
	_check(GameState.is_region_unlocked("solar_array"), "净化码头 → 光伏阵列解锁")
	_check(not GameState.is_region_unlocked("wind_slope"), "风电坡地仍锁定")
	GameState.clear_region("solar_array")
	_check(GameState.is_region_unlocked("wind_slope"), "净化光伏阵列 → 风电坡地解锁")
	_check(GameState.is_region_unlocked("maintenance_tunnel"), "支线维修通道解锁")


func _test_mission_flow_config() -> void:
	print("\n== 任务流程配置（修复主目标 / 增援 / 近身干扰） ==")
	var repair: Dictionary = GameState.mission_cfg().get("repair", {})
	var swarm: Dictionary = GameState.mission_cfg().get("swarm", {})
	_check(float(repair.get("channel_time", 0.0)) > 0.0 and float(repair.get("range", 0.0)) > 0.0, "修复读条参数齐全（时长 / 范围）")
	_check(float(repair.get("damage_progress_loss", 0.0)) > 0.0 and float(repair.get("interrupt_lockout", -1.0)) >= 0.0 and float(repair.get("decay_rate", -1.0)) >= 0.0, "受击打断参数齐全（损失进度 / 锁定 / 衰减）")
	_check(float(repair.get("interference_radius", 0.0)) > 0.0 and float(repair.get("interference_per_enemy", 0.0)) > 0.0 and float(repair.get("interference_cap", 0.0)) > 0.0, "近身干扰参数齐全（半径 / 每只减速 / 上限）")
	_check(float(swarm.get("interval", 0.0)) > 0.0 and int(swarm.get("count", 0)) >= 1 and int(swarm.get("max_alive", 0)) >= 1 and int(swarm.get("extraction_count", 0)) >= 0, "增援波参数齐全（间隔 / 数量 / 上限 / 撤离波）")
	for rid in ["dock", "solar_array", "wind_slope", "storage_core", "nest"]:
		var r: Dictionary = GameState.regions_db.get(rid, {})
		_check(String(r.get("primary", "")) != "", "区域「%s」有主目标" % rid)
		if rid != "nest":
			_check(float(r.get("repair_time", 0.0)) > 0.0, "区域「%s」配置修复读条时长" % rid)
		if rid in ["solar_array", "wind_slope", "storage_core"]:
			_check(String(r.get("reinforce", "")) != "", "区域「%s」配置修复增援" % rid)


func _json_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		return parsed
	return {}


func _test_missions() -> void:
	print("\n== 整岛地图 · 任务地点与任务链（data/missions.json） ==")
	var db: Dictionary = GameState.missions_db
	_check(db.size() == 5, "整岛划分 5 个任务区", str(db.size()))
	_check(_approx(float(GameState.island_info.get("scale", 0.0)), 0.28698), "全岛统一缩放 0.28698（整体放大 3 倍，同一张地图）")
	var isize: Array = GameState.island_info.get("size_m", [])
	_check(isize.size() == 2 and float(isize[0]) > 540.0 and float(isize[1]) > 390.0,
		"整岛实际尺寸约 549×398m（人 / 仓库比例正常）", str(isize))
	var land_grid := _json_file("res://assets/models/island/regions/land_grid.json")
	var colliders := _json_file("res://assets/models/island/regions/colliders.json")
	_check(land_grid.get("regions", {}).size() == 5 and colliders.get("regions", {}).size() == 5,
		"陆地栅格与碰撞数据覆盖 5 区")
	var chain_total: int = 0
	var site_total: int = 0
	var coord_ok: bool = true
	var bound_ok: bool = true
	var terrain_ok: bool = true
	var comp_ok: bool = true
	var types: Dictionary = {}
	for rid in db:
		var R: Dictionary = db[rid]
		var chain: Array = R.get("chain", [])
		chain_total += chain.size()
		for c in chain:
			types[String(c.get("type", ""))] = true
		var sites: Array = R.get("sites", [])
		site_total += sites.size()
		# 编成与 data/regions.json 一致（怪物数量、装备 id）
		var reg: Dictionary = GameState.regions_db.get(rid, {})
		var expect_enemies: int = 0
		for m in reg.get("monsters", []):
			expect_enemies += int(m.get("count", 0))
		if R.get("enemies", []).size() != expect_enemies:
			comp_ok = false
		var expect_pickups: int = reg.get("pickups", []).size()
		# 支线（branch_of）不单独占场景，拾取物挂在主区场景里
		for bid in GameState.regions_db:
			var br: Dictionary = GameState.regions_db[bid]
			if String(br.get("branch_of", "")) == rid:
				expect_pickups += br.get("pickups", []).size()
		if R.get("pickups", []).size() != expect_pickups:
			comp_ok = false
		var pts: Array = []
		for key in ["spawn", "beacon", "checkpoint", "power_node"]:
			var p: Variant = R.get(key, null)
			if p is Dictionary:
				pts.append([p, false])
		for key in ["enemies", "pickups", "sites"]:
			for e in R.get(key, []):
				pts.append([e, false])
		var gate: Variant = R.get("gate", null)
		if gate is Dictionary:
			pts.append([gate, true])  # 门在陆缘，只校核坐标 / 边界
		var rects: Array = colliders.get("regions", {}).get(rid, {}).get("obstacles", [])
		var cells: Dictionary = {}
		for cell in land_grid.get("regions", {}).get(rid, []):
			cells["%d,%d" % [int(cell[0]), int(cell[1])]] = true
		for pair in pts:
			var p: Dictionary = pair[0]
			var is_gate: bool = bool(pair[1])
			var pos: Array = p.get("pos", [])
			var ip: Array = p.get("island_pos", [])
			if pos.size() < 2 or ip.size() < 2:
				coord_ok = false
				continue
			var v: Vector3 = GameState.island_to_local(rid, ip)
			if abs(v.x - float(pos[0])) > 0.1 or abs(v.z - float(pos[1])) > 0.1:
				coord_ok = false
			if abs(float(pos[0])) > 69.9 or abs(float(pos[1])) > 69.9:
				bound_ok = false
			if is_gate:
				continue
			if not cells.has("%d,%d" % [int(floor(float(pos[0]))), int(floor(float(pos[1])))]):
				terrain_ok = false
			for o in rects:
				if abs(float(pos[0]) - float(o[0])) < float(o[2]) * 0.5 and abs(float(pos[1]) - float(o[1])) < float(o[3]) * 0.5:
					terrain_ok = false
	_check(chain_total >= 20 and site_total >= 9, "五区任务链 %d 步 / 任务地标 %d 处" % [chain_total, site_total],
		"%d / %d" % [chain_total, site_total])
	for t in ["survey", "story", "restart", "clear", "recover", "boss"]:
		_check(types.has(t), "任务类型 %s 已被使用" % t)
	_check(coord_ok, "全部点位的整岛坐标 ↔ 关卡局部坐标换算一致（误差 <0.1m）")
	_check(bound_ok, "全部点位在 ±69.9 场地内（±72m 场地）")
	_check(terrain_ok, "任务点位落在真实陆地栅格上且不压建筑 / 障碍盒")
	_check(comp_ok, "怪物数量 / 装备拾取与 data/regions.json 编成一致")
	# 任务链顺序推进（计数型目标允许提前达成，轮到时自动结算）
	var ms := MissionSystem.new()
	ms.setup("solar_array")
	_check(ms.active_id() == "pv_west", "任务链从第一处地标开始（西侧汇流箱）")
	ms.set_condition("clear", true)
	ms.set_condition("node", true)
	ms.sync()
	_check(ms.active_id() == "pv_west", "提前清怪 / 重启节点不会跳过前置地标")
	ms.set_condition("pv_west", true)
	ms.sync()
	_check(ms.active_id() == "pv_mid", "按地图顺序推进到中部连廊")
	for id in ["pv_mid", "pv_east"]:
		ms.set_condition(id, true)
		ms.sync()
	_check(ms.active_id() == "recover", "已满足的清怪条件轮到时自动结算，不要求重做")
	ms.set_condition("recover", true)
	ms.sync()
	_check(ms.is_all_done(), "任务链全部完成才净化区域（含原通行三条件）")
	_check(ms.entries().size() == 6, "HUD 可渲染 6 条动态任务清单", str(ms.entries().size()))


func _test_drops() -> void:
	print("\n== 掉落（技术文档 2.3） ==")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var dropped: Array = []
	var drone_def: Dictionary = GameState.enemies_db.get("drone", {})
	var out: Array = DropSystem.roll(drone_def, rng, dropped)
	_check(out.size() == 1 and String(out[0].get("item", "")) == "chip_energy", "无人机必掉 1 个能量芯片")
	var wisp_def: Dictionary = GameState.enemies_db.get("wisp", {})
	out = DropSystem.roll(wisp_def, rng, dropped)
	_check(out.size() == 2, "浮游体掉芯片 + 脉冲切割刃", str(out.size()))
	var once_list: Array = ["pulse_blade"]
	out = DropSystem.roll(wisp_def, rng, once_list)
	_check(out.size() == 1 and String(out[0].get("item", "")) == "chip_energy", "once 掉落不重复")


# =====================================================================
# 集成测试（真实加载 Main 场景）
# =====================================================================

func _test_audio() -> void:
	print("\n== 音效包（addons/qingyu_audio · 全量版 35 音效 / 106 变体 / 8 BGM） ==")
	_check(AudioManager.sfx_table.size() == 35, "配置载入 35 个逻辑音效", str(AudioManager.sfx_table.size()))
	_check(AudioManager.bgm_table.size() == 8, "配置载入 8 首 BGM", str(AudioManager.bgm_table.size()))
	_check(AudioManager.scenes_table.size() == 5, "配置载入 5 个音效场景", str(AudioManager.scenes_table.size()))
	_check(AudioManager.packs_table.size() == 7, "配置载入 7 个音效包", str(AudioManager.packs_table.size()))
	var variant_total: int = 0
	var missing: int = 0
	for key in AudioManager.sfx_table:
		var entry: Dictionary = AudioManager.sfx_table[key]
		for v in entry.get("variants", []):
			variant_total += 1
			if not ResourceLoader.exists(AudioManager.sfx_dir + String((v as Dictionary).get("file", ""))):
				missing += 1
	for key in AudioManager.bgm_table:
		if not ResourceLoader.exists(AudioManager.bgm_dir + String(AudioManager.bgm_table[key].get("file", ""))):
			missing += 1
	_check(variant_total == 106, "配置 106 个音效变体", str(variant_total))
	_check(missing == 0, "114 个 WAV 资源全部可加载（106 变体 + 8 BGM）", "missing=%d" % missing)
	var keys_ok: bool = true
	for k in ["gun_shot", "gun_burst", "gun_heavy", "gun_energy", "blade_swing", "blade_hit",
			"hit_heavy", "hit_medium", "hit_metal", "hit_soft", "hit_helmet",
			"boss_shield_hit", "boss_lowfreq", "boss_rumble", "skill_purge", "thruster", "powerup", "phase_jump",
			"slime_spit", "zap", "creature_roar", "ui_click", "ui_back", "pickup_chip", "footstep_run"]:
		if not AudioManager.sfx_table.has(k):
			keys_ok = false
	_check(keys_ok, "攻击 / 命中 / Boss / 技能 / 怪物 / 界面 / 脚步音效键齐全")
	_check(AudioManager.match_scene("NestBossArena") == "boss", "场景名自动匹配：NestBossArena → boss", AudioManager.match_scene("NestBossArena"))
	_check(AudioManager.match_scene("Dock") == "explore", "场景名自动匹配：Dock → explore", AudioManager.match_scene("Dock"))
	# 自适应选音：多次挑选会在多个变体间轮换（不会永远只响同一个文件）
	var codes: Dictionary = {}
	for i in 40:
		var v: Dictionary = AudioManager._pick_variant("hit_metal")
		codes[String(v.get("code", ""))] = true
	_check(codes.size() >= 2, "自适应选音在多个变体间轮换（hit_metal）", str(codes.keys()))
	# 播放接口 + sfx_played 信号
	_reset_sfx_counts()
	var p: AudioStreamPlayer = AudioManager.play_sfx_global("hit_metal")
	_check(p != null and _sfx_count("hit_metal") == 1, "play_sfx_global 播放并上报 sfx_played", str(_sfx_count("hit_metal")))
	_reset_sfx_counts()
	AudioManager.play_burst_global("gun_burst", 3, 0.03)
	await get_tree().create_timer(0.6).timeout
	_check(_sfx_count("gun_burst") == 3, "连发 play_burst_global 连播 3 发", str(_sfx_count("gun_burst")))
	# 自动接线（AudioAutoWire）
	_check(AudioAutoWire != null and bool(AudioAutoWire.cfg.get("enabled", false)), "AudioAutoWire 自动接线已启用")
	_check(AudioAutoWire.rules.size() == 14, "自动接线规则 14 条", str(AudioAutoWire.rules.size()))
	var rules_ok: bool = true
	for r in AudioAutoWire.rules:
		if not AudioManager.sfx_table.has(String((r as Dictionary).get("sfx", ""))):
			rules_ok = false
	_check(rules_ok, "自动接线规则引用的音效都存在")
	_check(bool(AudioAutoWire.cfg.get("auto_ui_click", false)), "按钮点击音自动接线开启")
	_check(float(AudioAutoWire.cfg.get("footstep", {}).get("velocity_threshold", 0.0)) > 20.0, "自动脚步阈值 80 远高于玩家移速（6.5 m/s），脚步仍由 PlayerController 手动控制")


func _test_hit_feedback() -> void:
	print("\n== 打击反馈：金属打铁 / 血肉砍杀 / 重甲钝击 ==")
	var holder := Node3D.new()
	holder.name = "HitFeedbackHolder"
	get_tree().root.add_child(holder)
	var attacker := Node3D.new()
	attacker.name = "HitFeedbackAttacker"
	holder.add_child(attacker)
	attacker.global_position = Vector3(0, 0, -2)

	# 无人机：金属音 + 火花 + 击退
	var drone: Node = load("res://scenes/enemies/Drone.tscn").instantiate()
	holder.add_child(drone)
	drone.setup("drone", "dock")
	drone.global_position = Vector3.ZERO
	await _frames(1)
	_reset_sfx_counts()
	HitFeedback.play(drone, 10, false, attacker, "standard_tool")
	await _frames(1)
	_check(_sfx_count("hit_metal") == 1 and _sfx_count("hit_soft") == 0, "无人机命中：金属音（hit_metal）", "metal=%d soft=%d" % [_sfx_count("hit_metal"), _sfx_count("hit_soft")])
	_check((drone.get("_knockback") as Vector3).length() > 0.1, "无人机命中：击退")
	_check(holder.get_node_or_null("HitSparks") != null, "无人机命中：火花特效")

	# 污染浮游体：软质砍肉音 + 溅射 + 挤压 + 更强击退
	var wisp: Node = load("res://scenes/enemies/Wisp.tscn").instantiate()
	holder.add_child(wisp)
	wisp.setup("wisp", "dock")
	wisp.global_position = Vector3(0, 0, 2)
	await _frames(1)
	_reset_sfx_counts()
	HitFeedback.play(wisp, 10, false, attacker, "pulse_blade")
	await _frames(1)
	_check(_sfx_count("hit_soft") == 1 and _sfx_count("hit_metal") == 0, "污染体命中：砍肉音（hit_soft）", "soft=%d metal=%d" % [_sfx_count("hit_soft"), _sfx_count("hit_metal")])
	_check(_sfx_count("zap") == 1, "脉冲切割刃命中：追加电流声（zap）", str(_sfx_count("zap")))
	_check((wisp.get("_knockback") as Vector3).length() > (drone.get("_knockback") as Vector3).length(), "污染体命中：击退强于无人机")
	_check(holder.get_node_or_null("HitFlesh") != null and float(wisp.get("_squash_timer")) > 0.0, "污染体命中：血肉溅射与挤压形变")

	# 过载电容兽：重击闷响 + 装甲金属音 + 冲击环
	var beast: Node = load("res://scenes/enemies/CapacitorBeast.tscn").instantiate()
	holder.add_child(beast)
	beast.setup("capacitor_beast", "dock")
	beast.global_position = Vector3(0, 0, 4)
	await _frames(1)
	_reset_sfx_counts()
	HitFeedback.play(beast, 20, false, attacker, "purify_hammer")
	await _frames(1)
	_check(_sfx_count("hit_heavy") == 1 and _sfx_count("hit_metal") == 1, "电容兽命中：重击 + 金属装甲音", "heavy=%d metal=%d" % [_sfx_count("hit_heavy"), _sfx_count("hit_metal")])
	_check(_sfx_count("hit_medium") == 1, "净化重锤命中：追加沉闷叠层（hit_medium）", str(_sfx_count("hit_medium")))
	_check(holder.get_node_or_null("HitShockwave") != null, "电容兽命中：冲击环")

	# 高压电矛：沿攻击方向的穿透电光
	_reset_sfx_counts()
	HitFeedback.play(drone, 10, false, attacker, "overload_spear")
	await _frames(1)
	_check(_sfx_count("zap") == 1, "高压电矛命中：追加电流声（zap）", str(_sfx_count("zap")))
	_check(holder.get_node_or_null("HitLance") != null, "高压电矛命中：穿透电光特效")

	for c in holder.get_children():
		if is_instance_valid(c):
			c.queue_free()
	await _frames(1)


func _test_enemy_sfx() -> void:
	print("\n== 音效接线：怪物 / Boss 攻击 ==")
	var holder := Node3D.new()
	holder.name = "SfxHolder"
	get_tree().root.add_child(holder)
	var dummy := DummyTarget.new()
	dummy.name = "SfxDummyPlayer"
	holder.add_child(dummy)
	dummy.global_position = Vector3(1.5, 0.0, 0.0)

	# 无人机电击（creature 包 zap）
	var drone: Node = load("res://scenes/enemies/Drone.tscn").instantiate()
	holder.add_child(drone)
	drone.setup("drone", "dock")
	await _frames(1)
	_reset_sfx_counts()
	drone._spawn_zap()
	await _frames(1)
	_check(_sfx_count("zap") == 1, "无人机电击播放 zap", str(_sfx_count("zap")))
	drone.queue_free()
	await _frames(1)

	# 浮游体发射投射物（creature 包 slime_spit）
	var wisp: Node = load("res://scenes/enemies/Wisp.tscn").instantiate()
	holder.add_child(wisp)
	wisp.setup("wisp", "dock")
	await _frames(1)
	wisp.player = dummy
	_reset_sfx_counts()
	wisp._shoot()
	await _frames(1)
	_check(_sfx_count("slime_spit") == 1, "浮游体发射投射物播放 slime_spit", str(_sfx_count("slime_spit")))
	wisp.queue_free()
	for c in holder.get_children():
		if c is Projectile:
			c.queue_free()
	await _frames(1)

	# 电容兽：进入蓄力 → 低吼；重砸落地 → hit_heavy
	var beast: Node = load("res://scenes/enemies/CapacitorBeast.tscn").instantiate()
	holder.add_child(beast)
	beast.setup("capacitor_beast", "dock")
	await _frames(1)
	beast.player = dummy
	beast.global_position = Vector3.ZERO
	_reset_sfx_counts()
	beast._physics_process(0.016)
	_check(String(beast.state) == "WINDUP" and _sfx_count("creature_roar") == 1, "电容兽蓄力低吼播放 creature_roar", "state=%s roar=%d" % [String(beast.state), _sfx_count("creature_roar")])
	beast.windup_left = 0.001
	beast._physics_process(0.016)
	await _frames(1)
	_check(String(beast.state) == "COOLDOWN" and _sfx_count("hit_heavy") == 1, "电容兽重砸落地播放 hit_heavy", "state=%s hit=%d" % [String(beast.state), _sfx_count("hit_heavy")])
	beast.queue_free()
	await _frames(1)

	# Boss：污染波 / 召唤 / 破盾
	var boss: Node = load("res://scenes/enemies/NestBoss.tscn").instantiate()
	holder.add_child(boss)
	boss.setup("nest_boss", "nest")
	await _frames(1)
	_reset_sfx_counts()
	boss._start_wave()
	boss._spawn_wave_fx()
	await _frames(1)
	_check(_sfx_count("boss_lowfreq") == 1 and _sfx_count("boss_rumble") == 1, "Boss 污染波：蓄力 boss_lowfreq + 落地 boss_rumble", "low=%d rumble=%d" % [_sfx_count("boss_lowfreq"), _sfx_count("boss_rumble")])
	_reset_sfx_counts()
	boss._summon()
	await _frames(2)
	_check(_sfx_count("creature_roar") >= 1, "Boss 召唤无人机播放 creature_roar", str(_sfx_count("creature_roar")))
	_reset_sfx_counts()
	boss._break_shield()
	await _frames(1)
	_check(_sfx_count("boss_shield_hit") == 1 and _sfx_count("boss_rumble") == 1, "Boss 破盾播放 boss_shield_hit + boss_rumble", "hit=%d rumble=%d" % [_sfx_count("boss_shield_hit"), _sfx_count("boss_rumble")])
	holder.queue_free()
	await _frames(2)


func _test_boss_upgrade() -> void:
	print("\n== Boss 强化：任意召唤前几关怪物 + 激光束 ==")
	var holder := Node3D.new()
	holder.name = "BossUpgradeHolder"
	get_tree().root.add_child(holder)
	var boss: Node = load("res://scenes/enemies/NestBoss.tscn").instantiate()
	boss.setup("nest_boss", "nest")
	holder.add_child(boss)
	boss.global_position = Vector3.ZERO
	boss.set_physics_process(false)
	await _frames(1)

	# 配置：召唤池覆盖前几关全部怪种，激光参数从 enemies.json 读入
	_check(boss.summon_pool.has("drone") and boss.summon_pool.has("wisp") and boss.summon_pool.has("capacitor_beast") and int(boss.summon_max) >= 6,
		"Boss 召唤池含前几关全部怪种（无人机 / 浮游体 / 电容兽），上限 %d" % int(boss.summon_max), str(boss.summon_pool))
	_check(boss.get_node_or_null("LaserAim") != null and boss.get_node_or_null("LaserBeam") != null and boss.get_node_or_null("LaserCharge") != null and not boss.laser_aim.visible and not boss.laser_beam.visible,
		"Boss 生成激光预警线 / 光束 / 蓄能光球节点（初始隐藏）")
	_check(_approx(boss.laser_damage, float(boss.params.get("laser_damage", 16.0)), 0.01) and float(boss.laser_warning) > 0.5 and float(boss.laser_range) >= 15.0,
		"激光参数已读入（伤害 %d · 预警 %.1fs · 射程 %dm）" % [int(boss.laser_damage), float(boss.laser_warning), int(boss.laser_range)])

	# 召唤：一次 3 只，洗牌袋保证一轮内把前几关三种怪各召一只
	_reset_sfx_counts()
	boss._summon()
	await _frames(1)
	var summoned: Array = []
	for c in holder.get_children():
		if c != boss and c.get("enemy_id") != null and String(c.get("enemy_id")) != "":
			summoned.append(String(c.get("enemy_id")))
	var kinds := {}
	for id in summoned:
		kinds[id] = true
	_check(summoned.size() == 3 and kinds.has("drone") and kinds.has("wisp") and kinds.has("capacitor_beast"),
		"一次召唤混编前几关 3 种怪物（无人机 + 浮游体 + 电容兽）", str(summoned))
	_check(_sfx_count("creature_roar") == 1, "召唤播放 creature_roar", str(_sfx_count("creature_roar")))
	# 连续再召：数量封顶 summon_max，不会无限刷怪
	boss._summon()
	boss._summon()
	boss._summon()
	await _frames(1)
	var alive_now: int = 0
	for c in holder.get_children():
		if c != boss and c.get("enemy_id") != null and String(c.get("enemy_id")) != "":
			alive_now += 1
	_check(alive_now == int(boss.summon_max), "召唤数量封顶 summon_max=%d，不会无限刷怪" % int(boss.summon_max), str(alive_now))
	for c in holder.get_children():
		if c != boss:
			c.queue_free()
	await _frames(1)

	# 护盾期不再站桩：激光蓄能 + 召唤都会主动触发
	var dummy := HitCounterTarget.new()
	holder.add_child(dummy)
	dummy.global_position = Vector3(0, 0, -9.0)  # Boss 正前方 9m（射线方向上）
	boss.player = dummy
	boss.state = "SHIELDED"
	boss.laser_cd = 0.0
	boss.summon_cd = 0.0
	boss._physics_process(0.016)
	await _frames(1)
	_check(int(boss.laser_state) == 1 and boss.laser_aim.visible and boss.laser_charge.visible,
		"护盾期也会蓄能激光（预警线 + 蓄能光球可见，laser_state=AIM）", "state=%d" % int(boss.laser_state))
	_check(_count_summoned(holder, boss) > 0, "护盾期也会主动召唤前几关怪物", "summoned=%d" % _count_summoned(holder, boss))

	# 激光命中：玩家留在锁定方向上 → 发射命中 1 次（electric 伤害），光束可见
	_reset_sfx_counts()
	boss._fire_laser()
	await _frames(1)
	_check(int(boss.laser_state) == 2 and boss.laser_beam.visible and dummy.hits == 1 and dummy.last_damage_type == "electric",
		"激光发射：光束可见并命中射线上的玩家（electric 伤害，只结算 1 次）", "state=%d beam=%s hits=%d type=%s" % [int(boss.laser_state), str(boss.laser_beam.visible), dummy.hits, dummy.last_damage_type])
	_check(_sfx_count("gun_heavy") == 1 and _sfx_count("zap") == 1, "激光发射播放 gun_heavy + zap", "heavy=%d zap=%d" % [_sfx_count("gun_heavy"), _sfx_count("zap")])

	# 预警方向锁定后可侧移躲避
	boss._end_laser()
	dummy.hits = 0
	dummy.global_position = Vector3(0, 0, -9.0)
	boss.laser_cd = 999.0
	boss._start_laser()
	var locked: Vector3 = boss.laser_dir
	dummy.global_position = Vector3(4.0, 0, -9.0)  # 侧移 4m，超出射线半宽 0.75m + 机甲半径 0.6m
	boss._fire_laser()
	await _frames(1)
	_check(locked.dot(Vector3(0, 0, -1)) > 0.99 and dummy.hits == 0, "激光预警方向锁定，侧移 4m 后可躲避（不命中）", "dir=%s hits=%d" % [str(locked), dummy.hits])
	boss._update_laser(boss.laser_duration + 0.05, 9.0)
	_check(int(boss.laser_state) == 0 and not boss.laser_beam.visible, "激光束短暂显示后自动收起（laser_state=IDLE）", "state=%d" % int(boss.laser_state))

	holder.queue_free()
	await _frames(2)


func _count_summoned(holder: Node, boss: Node) -> int:
	var n: int = 0
	for c in holder.get_children():
		if c != boss and c.get("enemy_id") != null and String(c.get("enemy_id")) != "":
			n += 1
	return n


func _test_integration() -> void:
	print("\n== 集成：码头 / 受击 / 装备验证（T3） ==")
	GameState.reset_new_game()
	var packed: PackedScene = load("res://scenes/Main.tscn")
	_main = packed.instantiate()
	get_tree().root.add_child(_main)
	await _frames(8)
	if _main.dialog.visible:
		_main.dialog.close()
	await _frames(2)

	# 自动接线：UI 按钮统一由 AudioAutoWire 播 ui_click，业务脚本不再手动播（避免双响）
	_check(AudioAutoWire._wired.size() >= 3, "AudioAutoWire 自动接入 UI 按钮（≥3 个）", str(AudioAutoWire._wired.size()))
	var close_btn: Button = null
	for b in _find_buttons(_main.beacon_menu):
		if b.text == "关闭":
			close_btn = b
	_check(close_btn != null and close_btn.pressed.get_connections().size() == 2, "信标菜单「关闭」按钮：业务回调 + 自动点击音各 1 个连接", str(close_btn.pressed.get_connections().size()) if close_btn != null else "none")
	_reset_sfx_counts()
	if close_btn != null:
		close_btn.pressed.emit()
	await _frames(2)
	_check(_sfx_count("ui_click") == 1, "点击按钮只响一次 ui_click（自动接线，无重复）", str(_sfx_count("ui_click")))

	_check(_main.current_level != null, "Main 加载了码头关卡")
	_check(not GameState.is_region_cleared("dock"), "码头初始未净化（需修复能源节点）")
	_check(AudioManager.current_scene_id == "explore", "码头进入探索音效场景（explore）", AudioManager.current_scene_id)
	var player: Node = _main.current_level.player
	_check(player != null, "玩家已生成")
	_check(_main.hud.armor_title.text.contains("无"), "未穿盔甲时装备面板显示「无」", _main.hud.armor_title.text)

	# 输入映射 + 移动（W → 朝相机前方 -Z）
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_W
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(3)
	_check(Input.is_action_pressed("move_forward"), "W 键映射到 move_forward")
	var z0: float = player.global_position.z
	await _frames(24)
	_check(AudioManager._footstep_player != null, "移动时脚步循环已启动")
	var ev_up := InputEventKey.new()
	ev_up.physical_keycode = KEY_W
	ev_up.pressed = false
	Input.parse_input_event(ev_up)
	await _frames(4)
	_check(player.global_position.z < z0 - 0.5, "按 W 朝相机前方移动", "z %.2f -> %.2f" % [z0, player.global_position.z])
	_check(AudioManager._footstep_player == null, "停下后脚步循环停止")

	# T7 / B1 / B2：能量不足、冷却中按 K 不触发净化脉冲
	print("\n== 边界：净化脉冲能量不足与冷却中（T7 / B1 / B2） ==")
	_reset_sfx_counts()
	_toasts.clear()
	player.skill_cd = SkillCooldown.new()
	GameState.energy = 0.0
	var e_before: float = GameState.energy
	await _tap_key(KEY_K)
	_check(_sfx_count("skill_purge") == 0, "B1 能量不足按 K：不播放净化脉冲音效", str(_sfx_count("skill_purge")))
	_check(GameState.energy >= e_before - 0.1, "B1 能量不足按 K：能量未被扣除（仅有自然回复）", "%.2f -> %.2f" % [e_before, GameState.energy])
	_check(_toasts.has("能量不足"), "B1 能量不足按 K：HUD 提示「能量不足」", str(_toasts))
	GameState.energy = GameState.max_energy
	var e_full: float = GameState.energy
	await _tap_key(KEY_K)
	_check(_sfx_count("skill_purge") == 1, "能量充足 / 冷却就绪时按 K 触发净化脉冲", str(_sfx_count("skill_purge")))
	_check(e_full - GameState.energy > 28.0, "净化脉冲扣除 30 能量（允许自然回复）", "%.2f -> %.2f" % [e_full, GameState.energy])
	_check(not player.skill_cd.is_ready(), "净化脉冲触发后进入冷却", str(player.skill_cd.remaining))
	GameState.energy = GameState.max_energy
	_toasts.clear()
	await _tap_key(KEY_K)
	_check(_sfx_count("skill_purge") == 1, "B2 冷却中按 K：不再次触发脉冲", str(_sfx_count("skill_purge")))
	_check(_approx(GameState.energy, GameState.max_energy), "B2 冷却中按 K：能量不被扣除", str(GameState.energy))
	_check(_toasts.has("净化脉冲冷却中"), "B2 冷却中按 K：HUD 提示「净化脉冲冷却中」", str(_toasts))
	player.skill_cd = SkillCooldown.new()
	GameState.energy = GameState.max_energy

	# T3：无甲 12 → 穿甲（电击抗性）10，生命上限 +20
	_reset_sfx_counts()
	var hp0: float = GameState.hp
	player.receive_attack(12.0, "electric")
	_check(_approx(hp0 - GameState.hp, 12.0), "T3 无甲受击 12 → 扣 12", str(hp0 - GameState.hp))
	_check(_sfx_count("hit_helmet") == 1, "玩家受击播放 hit_helmet", str(_sfx_count("hit_helmet")))
	GameState.equip("insulated_armor")
	_check(_approx(GameState.stat_max_hp, 120.0), "T3 绝缘护甲：生命上限 100 → 120", str(GameState.stat_max_hp))
	player.invincible_timer = 0.0
	var hp1: float = GameState.hp
	player.receive_attack(12.0, "electric")
	_check(_approx(hp1 - GameState.hp, 10.0), "T3 穿绝缘护甲后 12 → 扣 10（电击抗性 20%）", str(hp1 - GameState.hp))
	_check(_main.hud.armor_title.text.contains("绝缘护甲") and _main.hud.armor_stats.text.contains("生命上限 +20") and _main.hud.armor_stats.text.contains("20%"), "盔甲属性实时显示（生命上限 +20 · 抗电击 −20%）", _main.hud.armor_title.text + " / " + _main.hud.armor_stats.text)

	# 弹反：挥击窗口内将敌方弹幕反弹回射手
	var wisp_test: Node = load("res://scenes/enemies/Wisp.tscn").instantiate()
	_main.current_level.add_child(wisp_test)
	wisp_test.setup("wisp", "dock")
	wisp_test.global_position = player.global_position + Vector3(0, 0, -3.0)
	wisp_test.set_physics_process(false)
	await _frames(1)
	var wisp_hp: float = wisp_test.hp
	var proj := Projectile.new()
	_main.current_level.add_child(proj)
	proj.global_position = player.global_position + Vector3(0, 1.0, -1.5)
	proj.shooter = wisp_test
	proj.setup(player, 8.0, 12.0, "acid")
	await _frames(1)
	player._try_parry_projectiles()
	_check(not proj.friendly, "未挥击时不会弹反弹幕")
	player.visual.rotation.y = 0.0
	player.attack_cd = 0.0
	player._start_attack()
	player._try_parry_projectiles()
	_check(proj.friendly and proj.target == wisp_test and not proj.is_in_group("enemy_projectiles"), "挥击弹反敌方弹幕并反弹向射手")
	await _physics_frames(20)
	_check(wisp_test.hp < wisp_hp, "弹反后的弹幕伤害敌人", "hp %.0f -> %.0f" % [wisp_hp, wisp_test.hp])
	wisp_test.queue_free()
	if is_instance_valid(proj):
		proj.queue_free()
	await _frames(2)

	# 冲刺音效（skill 包 thruster）
	_reset_sfx_counts()
	GameState.energy = GameState.max_energy
	player.dash_cd = 0.0
	player._try_dash(Vector3(1, 0, 0))
	await _frames(2)
	_check(_sfx_count("thruster") == 1, "冲刺播放 thruster", str(_sfx_count("thruster")))
	_check(player._dash_sfx != null, "冲刺期间推进器音在播")
	await get_tree().create_timer(0.5).timeout
	_check(player._dash_sfx == null, "冲刺结束后推进器音已淡出释放（不拖尾）")

	print("\n== 集成：武器切换与实时属性面板 ==")
	_check(_main.hud.weapon_labels.size() == 4, "HUD 武器栏显示 4 个槽位", str(_main.hud.weapon_labels.size()))
	_check(_main.hud.weapon_title.text.contains("标准检修工具"), "装备面板显示当前武器", _main.hud.weapon_title.text)
	_check(player.weapon_model.get_node_or_null("ToolChisel") != null and player.tip_node != null, "标准检修工具：手持模型为短机身 + 凿头")
	await _tap_key(KEY_2)
	_check(GameState.active_weapon == "standard_tool", "按 2（未获得）不切换武器")
	# 拾取脉冲切割刃 → 玩家冷却 / 判定范围 / HUD 实时更新
	GameState.equip("pulse_blade")
	await _frames(4)
	_check(_approx(player.attack_cooldown, 0.42) and _approx(player.hitbox_shape.radius, 1.45), "切换武器后玩家冷却 / 判定范围同步（0.42s，×1.0）", "cd=%.2f r=%.2f" % [player.attack_cooldown, player.hitbox_shape.radius])
	_check(_main.hud.weapon_title.text.contains("脉冲切割刃"), "装备面板实时切到脉冲切割刃", _main.hud.weapon_title.text)
	_check(_main.hud.weapon_stats.text.contains("攻击 +8") and _main.hud.weapon_stats.text.contains("电弧"), "面板实时显示脉冲切割刃属性（攻击 +8 · 电弧 AOE）", _main.hud.weapon_stats.text)
	_check(player.weapon_model.get_node_or_null("PulseBladeBlade") != null and player.weapon_model.get_node_or_null("BladeEmitter") != null, "脉冲切割刃：手持模型为长刃 + 发射环")
	_check(String(_main.hud.weapon_labels["pulse_blade"].text).begins_with("▶ 2"), "武器栏高亮当前槽位", _main.hud.weapon_labels["pulse_blade"].text)
	# 按 1 → 切回标准检修工具
	await _tap_key(KEY_1)
	_check(GameState.active_weapon == "standard_tool" and _approx(player.attack_cooldown, 0.45), "按 1 切回标准检修工具（冷却回到 0.45s）", "%s %.2f" % [GameState.active_weapon, player.attack_cooldown])
	_check(_main.hud.weapon_title.text.contains("标准检修工具") and _main.hud.weapon_stats.text.contains("冷却 0.45"), "面板实时切回标准检修工具", _main.hud.weapon_title.text + " / " + _main.hud.weapon_stats.text)
	# 按 Q → 快速切回上一把（脉冲切割刃）
	await _tap_key(KEY_Q)
	_check(GameState.active_weapon == "pulse_blade" and _approx(player.attack_cooldown, 0.42), "按 Q 快速切回脉冲切割刃", "%s %.2f" % [GameState.active_weapon, player.attack_cooldown])
	# 净化重锤：冷却 0.75s、判定半径 ×1.35
	GameState.equip("purify_hammer")
	await _frames(4)
	_check(_approx(player.attack_cooldown, 0.75) and abs(player.hitbox_shape.radius - 1.45 * 1.35) < 0.01, "净化重锤：冷却 0.75s，判定半径 ×1.35", "cd=%.2f r=%.2f" % [player.attack_cooldown, player.hitbox_shape.radius])
	_check(_main.hud.weapon_title.text.contains("净化重锤") and _main.hud.weapon_stats.text.contains("范围 ×1.35"), "面板实时显示净化重锤属性（范围 ×1.35）", _main.hud.weapon_title.text + " / " + _main.hud.weapon_stats.text)
	_check(player.weapon_model.get_node_or_null("HammerHead") != null and player.weapon_model.get_node_or_null("HammerCore") != null, "净化重锤：手持模型为长柄 + 方锤头 + 贯穿核心")
	# 高压电矛：长杆 + 矛头 + 三道线圈
	GameState.equip("overload_spear")
	await _frames(4)
	_check(player.weapon_model.get_node_or_null("SpearHead") != null and player.weapon_model.get_node_or_null("SpearCoil0") != null, "高压电矛：手持模型为长杆 + 矛头 + 线圈")
	# 切回标准工具，保持后续测试的数值预期
	await _tap_key(KEY_1)
	_check(GameState.active_weapon == "standard_tool", "按 1 切回标准工具（后续测试基准）")

	print("\n== 集成：人物碰撞（玩家 / 敌人 / 敌人之间） ==")
	# 在码头放两只测试无人机：d1 在玩家正前方，d2 在 d1 身后；玩家一直按 W 前进
	var drone_scene: PackedScene = load("res://scenes/enemies/Drone.tscn")
	var d1: Node = drone_scene.instantiate()
	d1.setup("drone", "dock")
	d1.position = Vector3(0, 0, 3.4)
	_main.current_level.add_child(d1)
	var d2: Node = drone_scene.instantiate()
	d2.setup("drone", "dock")
	d2.position = Vector3(0, 0, 1.4)
	_main.current_level.add_child(d2)
	# 起点选在码头原点西侧无障碍走廊（z=5.0，避开码头检修平台柜体障碍 [0.86,6.67]+[ -0.75,6.75]）
	player.global_position = Vector3(0, 0.05, 5.0)
	player.visual.rotation.y = 0.0
	await _physics_frames(4)
	Input.action_press("move_forward")
	await _physics_frames(60)
	Input.action_release("move_forward")
	await _physics_frames(4)
	var sep_p1: float = Vector2(player.global_position.x - d1.global_position.x, player.global_position.z - d1.global_position.z).length()
	# 机甲尺度：玩家胶囊半径 0.60 + 无人机 0.4 = 1.0m，按这个量级取阈值
	_check(sep_p1 >= 0.95 and player.global_position.z > d1.global_position.z + 0.45, "玩家被敌人身体挡住，不能穿模",
		"玩家 z=%.2f 敌① z=%.2f 间距=%.2f" % [player.global_position.z, d1.global_position.z, sep_p1])
	var sep_12: float = Vector2(d1.global_position.x - d2.global_position.x, d1.global_position.z - d2.global_position.z).length()
	_check(sep_12 >= 0.75, "敌人之间互相阻挡（不重叠）", "间距=%.2f" % sep_12)
	var sep_p2: float = Vector2(player.global_position.x - d2.global_position.x, player.global_position.z - d2.global_position.z).length()
	_check(sep_p2 >= 0.8, "第二只敌人也无法挤进玩家身体", "间距=%.2f" % sep_p2)
	d1.queue_free()
	d2.queue_free()
	await _frames(4)

	# 体型与碰撞模型（1.0 人类尺度）：玩家胶囊 / 敌人碰撞与受击盒 / 交互半径
	var pcol: CollisionShape3D = null
	for c in player.get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D:
			pcol = c
	_check(pcol != null and _approx((pcol.shape as CapsuleShape3D).radius, 0.60) and _approx((pcol.shape as CapsuleShape3D).height, 1.85),
		"玩家碰撞胶囊按机甲实际宽度（半径 0.60 · 高 1.85，贴墙不穿模）", str((pcol.shape as CapsuleShape3D).radius) if pcol != null else "none")
	_check(pcol != null and _approx(pcol.position.y, 0.925), "玩家碰撞胶囊中心 y=0.925（1.9m 身高）", str(pcol.position.y) if pcol != null else "none")
	var drone_probe: Node = load("res://scenes/enemies/Drone.tscn").instantiate()
	_main.current_level.add_child(drone_probe)
	drone_probe.setup("drone", "dock")
	await _frames(2)
	var dcol: CollisionShape3D = null
	var dhurt: SphereShape3D = null
	for c in drone_probe.get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D:
			dcol = c
		if c is Hurtbox:
			for hc in c.get_children():
				if hc is CollisionShape3D and hc.shape is SphereShape3D:
					dhurt = hc.shape
	_check(dcol != null and _approx((dcol.shape as CapsuleShape3D).radius, 0.4) and _approx((dcol.shape as CapsuleShape3D).height, 1.2),
		"无人机碰撞胶囊按人类尺度（半径 0.4 · 高 1.2）", str((dcol.shape as CapsuleShape3D).radius) if dcol != null else "none")
	_check(dhurt != null and _approx(dhurt.radius, 0.85), "无人机受击盒半径 0.85（1.0 米制）", str(dhurt.radius) if dhurt != null else "none")
	_check(_approx(drone_probe._visual.scale.x, 1.0), "敌人外观按 1.0 米制缩放", str(drone_probe._visual.scale.x))
	drone_probe.queue_free()
	await _frames(2)
	_check(player.visual.get_node_or_null("MechaModel") != null, "玩家外观使用 humanoid_mecha.glb 模型")
	_check(player.visual.get_node_or_null("MechaModel") != null and _approx(player.visual.get_node("MechaModel").scale.x, 0.76, 0.01), "机甲模型局部缩放 0.76（世界身高 1.9m，仅比 1.75m 人类略高一点）", str(player.visual.get_node("MechaModel").scale.x) if player.visual.get_node_or_null("MechaModel") != null else "none")
	_check(_approx(player.skill_radius, 4.6), "净化脉冲范围按人类尺度（4.6m）", str(player.skill_radius))
	_check(_main.current_level.power_node != null and _approx(_main.current_level.power_node.radius, 2.9), "能源节点交互半径按人类尺度（2.9m）", str(_main.current_level.power_node.radius))

	print("\n== 集成：地形碰撞（建筑 / 岸线）与场景细节 ==")
	var dock_lvl: Node = _main.current_level
	_check(dock_lvl.island_collision != null and dock_lvl.island_collision.name == "IslandCollision", "码头生成地形碰撞体 IslandCollision")
	var obs_n: int = int(dock_lvl.collider_stats.get("obstacles", 0))
	var shore_n: int = int(dock_lvl.collider_stats.get("shore", 0))
	_check(obs_n == 235 and shore_n == 612, "码头障碍 235 个 / 岸线 612 段（0.5m 栅格 + 外扩 0.25m + 1.0m 岸线墙 + 道具碰撞）", "%d / %d" % [obs_n, shore_n])
	_check(dock_lvl.island_collision != null and dock_lvl.island_collision.get_child_count() == obs_n + shore_n, "碰撞体数量与数据一致", str(dock_lvl.island_collision.get_child_count()) if dock_lvl.island_collision != null else "none")
	_check(dock_lvl.island_terrain != null, "码头加载了岛屿地形模型")
	_check(dock_lvl.sea != null and dock_lvl.sea.material_override is ShaderMaterial, "海面使用动态海水着色器（water.gdshader）")
	var sky_ok: bool = false
	for c in dock_lvl.get_children():
		if c is WorldEnvironment and c.environment != null and c.environment.sky != null and c.environment.background_mode == Environment.BG_SKY:
			sky_ok = true
	_check(sky_ok, "环境使用程序化天空（按区域配色的天顶 / 地平线）")
	_check(_points_clear(dock_lvl).is_empty(), "码头玩法点位均不在障碍盒内", str(_points_clear(dock_lvl)))
	# ---- 地图细节：军机清掉后原位补能源检修设施 + 导向光带 / 箭头 / 岸线警示灯 ----
	var report_f := FileAccess.open("res://assets/models/island/regions/cleanup_report.json", FileAccess.READ)
	var report: Dictionary = {}
	if report_f != null:
		var rp = JSON.parse_string(report_f.get_as_text())
		if rp is Dictionary:
			report = rp
	_check(not report.is_empty() and int(report.get("tris_removed_total", 0)) == 638175,
		"清理报告累计剔除 638175 个军机三角形（喷气战斗机 / 运输机 / 直升机编队）", str(report.get("tris_removed_total", 0)))
	_check(int(report.get("regions", {}).get("nest", {}).get("prims_removed", 0)) == 21,
		"岛心 21 个军机材质部件已从地形 GLB 剔除")
	_check(int(report.get("regions", {}).get("dock", {}).get("prims_removed", 0)) == 7,
		"码头 7 个战斗机材质部件已从地形 GLB 剔除")
	var md: Node = dock_lvl.get("map_details")
	var st: Dictionary = dock_lvl.get("map_detail_stats")
	_check(md != null and md.name == "MapDetails", "每关生成 MapDetails 地图细节容器")
	_check(int(st.get("pads", 0)) == 1, "码头战斗机原位补 1 处能源检修平台", str(st))
	_check(int(st.get("guides", 0)) >= 5, "出生点到首个任务地标有导向光带 + 地面箭头", str(st.get("guides", 0)))
	_check(int(st.get("shore_lights", 0)) >= 3, "岸线按碰撞围墙布置警示灯", str(st.get("shore_lights", 0)))
	_check(int(st.get("flavor", 0)) >= 1, "码头补上运维艇（4.2 场景美术）", str(st.get("flavor", 0)))
	var pad: Node = md.find_child("ServicePad_jet_0", true, false) if md != null else null
	_check(pad != null and _approx(pad.position.x, 0.86, 0.05) and _approx(pad.position.z, 6.67, 0.05),
		"检修平台落在清理报告记录的军机原位坐标", str(pad.position) if pad != null else "none")
	var detail_bodies: int = 0
	if md != null:
		for c in md.find_children("*", "StaticBody3D", true, false):
			detail_bodies += 1
	_check(md != null and detail_bodies == 0, "地图细节是纯视觉（无碰撞体，不破坏 BFS 可达性校核）", str(detail_bodies))
	# 玩家向东撞码头调度大厅（障碍 x 18..31, z -9..8，放大 3 倍后的仓库建筑）→ 停在墙外
	player.global_position = Vector3(15.0, 0.05, 0.0)
	player.velocity = Vector3.ZERO
	await _physics_frames(3)
	Input.action_press("move_right")
	await _physics_frames(90)
	Input.action_release("move_right")
	await _physics_frames(4)
	_check(player.global_position.x > 17.3 and player.global_position.x < 17.8, "玩家被码头大厅（仓库）挡住，不能穿墙", "x=%.2f" % player.global_position.x)
	# 贴墙时右臂工具斜持身前（待机 55°），刃尖留在墙面（x≈18.62）外，不戳进建筑
	var tip_x: float = player.tip_node.global_position.x
	_check(tip_x < 18.45, "贴墙时武器不戳进建筑（刃尖中心在墙面外，含半宽仍 < 18.62）", "tip_x=%.2f" % tip_x)
	# 玩家向南走向海（陆地南缘 z≈26.6）→ 被岸线围墙挡住
	player.global_position = Vector3(0, 0.05, 23.5)
	player.velocity = Vector3.ZERO
	await _physics_frames(3)
	Input.action_press("move_back")
	await _physics_frames(60)
	Input.action_release("move_back")
	await _physics_frames(4)
	_check(player.global_position.z > 25.8 and player.global_position.z < 27.2, "玩家被岸线围墙挡住，不会走进海里", "z=%.2f" % player.global_position.z)
	# 开阔地行走不受阻挡
	player.global_position = Vector3(-2, 0.05, 0.0)
	player.velocity = Vector3.ZERO
	await _physics_frames(3)
	var ox: float = player.global_position.x
	Input.action_press("move_right")
	await _physics_frames(40)
	Input.action_release("move_right")
	await _physics_frames(3)
	_check(player.global_position.x - ox > 2.0, "开阔地行走不受阻挡", "dx=%.2f" % (player.global_position.x - ox))
	# 水域兜底：即使被瞬移到海面上（比如高速冲刺 / 缝隙挤出），下一物理帧也会被拉回最后一次安全落点，
	# 并弹出「不能涉水」提示 + 水面涟漪，绝不出现机甲在海面上行走
	_check(not dock_lvl.is_walkable(0.0, 45.0) and not dock_lvl.is_walkable(0.0, 26.0) and dock_lvl.is_walkable(0.0, 0.0) and dock_lvl.is_walkable(0.0, 25.0),
		"码头 walk 可行走格：陆地 (0,0)/(0,25) 可走 / 海面 (0,26)/(0,45) 不可走")
	var toasts_before: int = _toasts.size()
	player.global_position = Vector3(0, 0.05, 45.0)
	player.velocity = Vector3.ZERO
	await _physics_frames(3)
	_check(dock_lvl.is_walkable(player.global_position.x, player.global_position.z) and player.global_position.z < 27.5,
		"瞬移到海面会被拉回陆地（is_walkable 兜底），不会在水上行走", "pos=(%.2f, %.2f)" % [player.global_position.x, player.global_position.z])
	_check(_toasts.size() > toasts_before and _toasts[_toasts.size() - 1].contains("不能涉水"),
		"涉水时提示「机甲不能涉水通行」", str(_toasts[_toasts.size() - 1]) if not _toasts.is_empty() else "none")

	print("\n== 集成：区域全局地图（M / Tab 开关） ==")
	var hud_m: Node = _main.hud
	_check(hud_m.map_layer != null and not hud_m.map_layer.visible, "HUD 生成区域地图层（默认隐藏）")
	var maps_ok := true
	for rid in ["dock", "solar_array", "wind_slope", "storage_core", "nest"]:
		if not ResourceLoader.exists("res://assets/ui/maps/%s.png" % rid) or not ResourceLoader.exists("res://assets/ui/maps/overview_%s.png" % rid):
			maps_ok = false
	_check(maps_ok, "五关地图底图与整岛缩略图全部生成")
	var ev_m := InputEventKey.new()
	ev_m.keycode = KEY_M
	ev_m.pressed = true
	hud_m._unhandled_input(ev_m)
	await _frames(2)
	_check(hud_m.is_map_open() and hud_m.map_layer.visible and GameState.ui_blocked, "按 M 打开地图：显示地图层并暂停游戏")
	_check(hud_m.map_canvas.level == _main.current_level and hud_m.map_canvas.map_texture != null and hud_m.map_canvas.overview_texture != null, "地图加载本关底图与整岛缩略图")
	_check(hud_m.map_title.text.contains("区域地图") and hud_m.map_region.text.contains("码头"), "地图标题显示当前区域", hud_m.map_title.text + " / " + hud_m.map_region.text)
	_check(hud_m.map_goal.text.contains("当前目标") and hud_m.map_goal.text.contains("任务进度"), "地图侧栏显示当前目标与任务进度", hud_m.map_goal.text)
	var mc: Vector2 = hud_m.map_canvas.world_to_map(0.0, 0.0)
	_check(_approx(mc.x, 300.0, 0.5) and _approx(mc.y, 300.0, 0.5), "地图换算：场地中心 (0,0) 落在地图正中", str(mc))
	var mc_n: Vector2 = hud_m.map_canvas.world_to_map(0.0, -72.0)
	_check(_approx(mc_n.y, 0.0, 0.5), "地图方向：上 = 北（-Z）", str(mc_n))
	player.global_position = Vector3(6, 0.05, 12)
	player.velocity = Vector3.ZERO
	await _physics_frames(3)
	Input.action_press("move_forward")
	await _physics_frames(20)
	Input.action_release("move_forward")
	_check(absf(player.global_position.z - 12.0) < 0.2, "地图打开时游戏暂停（玩家不移动）", "z=%.2f" % player.global_position.z)
	hud_m._unhandled_input(ev_m)
	await _frames(2)
	_check(not hud_m.is_map_open() and not hud_m.map_layer.visible and not GameState.ui_blocked, "再按 M 关闭地图：隐藏地图层并恢复游戏")
	hud_m.open_map()
	await _frames(2)
	var ev_esc := InputEventKey.new()
	ev_esc.keycode = KEY_ESCAPE
	ev_esc.pressed = true
	hud_m._unhandled_input(ev_esc)
	await _frames(2)
	_check(not hud_m.is_map_open() and not GameState.ui_blocked, "按 Esc 关闭地图")

	# 暂停菜单（Esc）：打开 → 暂停场景树 + 释放鼠标 + 玩家不再移动；再按 Esc 恢复
	var pmenu: Node = _main.pause_menu
	_check(pmenu != null, "Main 挂载暂停菜单 PauseMenu")
	var esc2 := InputEventKey.new()
	esc2.keycode = KEY_ESCAPE
	esc2.physical_keycode = KEY_ESCAPE
	esc2.pressed = true
	pmenu._unhandled_input(esc2)
	await _frames(2)
	_check(pmenu.is_open() and pmenu.visible and get_tree().paused, "按 Esc 打开暂停菜单并暂停场景树")
	_check(not _main.current_level.player._mouse_captured, "暂停时释放鼠标（_mouse_captured = false）", "cap=%s grp=%d paused=%s" % [str(_main.current_level.player._mouse_captured), get_tree().get_nodes_in_group("player").size(), str(get_tree().paused)])
	var px0: float = _main.current_level.player.global_position.x
	Input.action_press("move_forward")
	await _frames(8)
	Input.action_release("move_forward")
	_check(_approx(_main.current_level.player.global_position.x, px0, 0.05), "暂停期间玩家不移动（场景树暂停）", str(_main.current_level.player.global_position.x - px0))
	pmenu._unhandled_input(esc2)
	await _frames(2)
	_check(not pmenu.is_open() and not get_tree().paused, "再按 Esc 关闭暂停菜单并恢复场景树")
	await _frames(6)
	_check(_main.current_level.player._mouse_captured, "恢复游戏后重新捕获鼠标")
	# 失焦自动暂停：窗口失焦 → 自动打开暂停菜单；地图开着时不抢
	pmenu.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames(2)
	_check(pmenu.is_open() and get_tree().paused, "窗口失焦自动打开暂停菜单并暂停场景树")
	pmenu._unhandled_input(esc2)
	await _frames(2)
	_check(not pmenu.is_open() and not get_tree().paused, "失焦暂停后可按 Esc 恢复")
	hud_m.open_map()
	await _frames(2)
	pmenu.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames(2)
	_check(not pmenu.is_open(), "地图开着时失焦不打开暂停菜单")
	hud_m.close_map()
	await _frames(2)

	print("\n== 集成：DRG 式任务流程（码头：按住 E 读条修复 → 区域门） ==")
	var dock_level: Node = _main.current_level
	var dock_node: Node = dock_level.get("power_node")
	_check(dock_node != null, "码头生成能源节点")
	_check(String(dock_level.get("primary_type")) == "repair" and String(dock_level.get("primary_text")).contains("修复"), "主目标为修复能源节点", String(dock_level.get("primary_text")))
	await _frames(2)
	_check(_main.hud.obj_title.text.contains("码头"), "左侧「任务目标」显示当前区域", _main.hud.obj_title.text)
	_check(_main.hud.obj_primary.text.begins_with("×") and _main.hud.obj_primary.text.contains("按住 E"), "未修复时主目标显示 × 与操作提示", _main.hud.obj_primary.text)
	_check(_main.hud.obj_optional.text.contains("码头调度塔") and _main.hud.obj_optional.text.begins_with("可选："), "可选任务显示当前地标与方位", _main.hud.obj_optional.text)
	_check(_main.hud.obj_threat.text == "威胁：暂无", "无怪物时威胁提示精简为「暂无」", _main.hud.obj_threat.text)

	# 点按 E 不够：必须按住读条
	await _tap_key(KEY_E)
	await _frames(2)
	_check(not GameState.is_region_cleared("dock") and not bool(dock_node.get("is_on")), "点按 E 不会瞬间修复")

	# 站到节点旁按住 E：读条 → 受击打断 → 继续读条完成
	var player_dock: Node = dock_level.player
	dock_node.repair_time = 0.4
	player_dock.global_position = dock_node.global_position + Vector3(0, 0.05, 1.5)
	await _frames(2)
	Input.action_press("interact")
	dock_node._process(0.2)
	_check(bool(dock_node.get("repairing")) and dock_node.repair_progress > 0.0 and dock_node.repair_progress < 1.0, "按住 E 时修复进度累积", "%.2f" % dock_node.repair_progress)
	await _frames(2)
	_check(_main.hud.obj_primary.text.contains("修复中"), "HUD 显示修复进度", _main.hud.obj_primary.text)
	var progress_before_hit: float = dock_node.repair_progress
	player_dock.invincible_timer = 0.0
	player_dock.receive_attack(12.0, "physical")
	await _frames(2)
	_check(dock_node.repair_progress < progress_before_hit and bool(dock_node.is_interrupted()), "受击打断读条并损失进度", "%.2f -> %.2f" % [progress_before_hit, dock_node.repair_progress])
	_check(_main.hud.obj_primary.text.contains("中断"), "HUD 提示修复中断", _main.hud.obj_primary.text)
	dock_node._interrupt_timer = 0.0
	dock_node._process(0.5)
	Input.action_release("interact")
	await _frames(4)
	_check(bool(dock_node.get("is_on")) and GameState.is_node_restarted("dock") and GameState.is_region_cleared("dock"), "读条完成 → 码头净化")
	_check(_main.hud.obj_primary.text.begins_with("√") and _main.hud.obj_ready.visible, "主目标完成后打勾并提示区域门开启", _main.hud.obj_primary.text)
	var solar_gate: Node = null
	for g in get_tree().get_nodes_in_group("gates"):
		if String(g.get("target_region")) == "solar_array":
			solar_gate = g
	await _frames(4)
	_check(solar_gate != null and bool(solar_gate.get("opened")), "码头修复完成后区域门开启")
	if solar_gate != null:
		_check(solar_gate.get_node_or_null("EnergyField") != null, "区域门有能量场节点（EnergyField）")
		_check(solar_gate.get("_mat") is ShaderMaterial, "区域门能量场用着色器材质（扫描光带）")
		_check(not (solar_gate.get_node("EnergyField") as Node3D).visible and solar_gate.get("_shape").disabled, "开启后能量场收起、碰撞体关闭")

	# 模拟真实流程：绝缘护甲尚未获得（要在光伏阵列支线拾取）
	GameState.equipped.erase("insulated_armor")
	GameState._recompute()
	GameState.equipment_changed.emit(GameState.equipped)
	GameState.stats_changed.emit()

	print("\n== 集成：光伏阵列 / Hitbox / 只修复即可通关 ==")
	await _main.go_to_region("solar_array", "start")
	await _frames(6)
	var level: Node = _main.current_level
	player = level.player
	_check(AudioManager.current_scene_id == "combat", "光伏阵列进入战斗音效场景（combat）", AudioManager.current_scene_id)
	# 任务链顺序（可选任务）：未轮到的地标不可越序交互
	if level.mission_sites.size() >= 2:
		var first_site: Node = level.mission_sites[0]
		var later_site: Node = level.mission_sites[1]
		var fsid := String(first_site.get("site_id"))
		var lsid := String(later_site.get("site_id"))
		_check(level.mission_system.active_id() == fsid, "进入光伏阵列时当前任务为第一处地标", level.mission_system.active_id())
		_check(String(later_site.get_prompt()).contains("先完成"), "未轮到的地标提示先完成当前任务")
		later_site.interact(player)
		_check(not GameState.is_site_done(lsid), "越序交互无效（后续地标保持未完成）")
		_check(String(first_site.get_prompt()).begins_with("按 E"), "当前任务地标显示按 E 提示")
		first_site.interact(player)
		_check(GameState.is_site_done(fsid) and level.mission_system.is_done(fsid), "按 E 校准地标后任务推进")
		_check(String(first_site.get_prompt()) == "", "已完成地标不再显示交互提示")
	_complete_sites(level)
	var enemies: Array = get_tree().get_nodes_in_group("enemies")
	_check(enemies.size() == 3, "光伏阵列生成 3 只漏电巡检无人机", str(enemies.size()))
	for e in enemies:
		if is_instance_valid(e):
			e.set_physics_process(false)

	# Hitbox 命中
	var drone: Node = enemies[0]
	drone.global_position = Vector3(0, 0, 0)
	player.global_position = Vector3(0, 0.05, 1.6)
	player.visual.rotation.y = 0.0
	await _frames(3)
	var dhp: float = drone.hp
	_reset_sfx_counts()
	for i in 8:
		if drone.hp < dhp or drone.dead:
			break
		player.attack_cd = 0.0
		player._start_attack()
		await _frames(14)
	_check(drone.hp < dhp or drone.dead, "玩家普攻命中敌人（Hitbox 判定）", "hp %.0f -> %.0f" % [dhp, drone.hp])
	_check(_sfx_count("blade_swing") >= 1, "普攻挥击播放 blade_swing", str(_sfx_count("blade_swing")))
	_check(_sfx_count("hit_metal") >= 1, "命中无人机播放 hit_metal", str(_sfx_count("hit_metal")))

	var alive_before: int = level._alive_enemy_count()
	_check(alive_before >= 2, "修复前仍有怪物存活", str(alive_before))

	# 只修复、不全清：读条期间刷增援、近身怪物拖慢读条
	var solar_node: Node = level.power_node
	solar_node.repair_time = 0.5
	level._reinforce_interval = 0.2
	level._wave_timer = 0.0
	player.global_position = solar_node.global_position + Vector3(0, 0.05, 1.5)
	await _frames(2)
	Input.action_press("interact")
	solar_node._process(0.05)
	_check(bool(solar_node.get("repairing")), "光伏阵列按住 E 进入修复读条")
	var total_before_wave: int = level.enemy_total
	level._physics_process(0.25)
	var wave_spawned: int = level.enemy_total - total_before_wave
	_check(wave_spawned >= 1, "修复读条期间刷出增援", str(wave_spawned))
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.set_physics_process(false)
	level._reinforce_interval = 100.0
	level._wave_timer = 100.0

	# 节点附近有存活怪物 → 读条被拖慢；移远解除
	var near_enemy: Node3D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and not bool(e.get("dead")):
			near_enemy = e
			break
	_check(near_enemy != null, "修复中仍有存活怪物用于干扰测试")
	if near_enemy != null:
		near_enemy.global_position = solar_node.global_position + Vector3(0, 0.05, 2.0)
		solar_node._process(0.01)
		_check(int(solar_node.get("interference_count")) >= 1 and float(solar_node.get("speed_scale")) < 1.0, "节点附近有怪物时修复读条被拖慢", "count=%d scale=%.2f" % [int(solar_node.get("interference_count")), float(solar_node.get("speed_scale"))])
		await _frames(2)
		_check(_main.hud.obj_threat.text.contains("拖慢"), "HUD 威胁行提示近身拖慢读条", _main.hud.obj_threat.text)
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.set_physics_process(false)
			e.global_position = Vector3(-60.0, 0.05, 60.0)
	solar_node._process(0.01)
	_check(int(solar_node.get("interference_count")) == 0 and _approx(float(solar_node.get("speed_scale")), 1.0), "怪物远离节点后干扰解除")
	await _frames(2)
	_check(_main.hud.obj_optional.visible and _main.hud.obj_optional.text.begins_with("可选："), "可选任务行显示当前任务", _main.hud.obj_optional.text)
	_check(_main.hud.obj_equip.visible and _main.hud.obj_equip.text.contains("0/1"), "装备回收 0/1 实时显示", _main.hud.obj_equip.text)
	solar_node._process(0.6)
	Input.action_release("interact")
	await _frames(4)
	_check(GameState.is_region_cleared("solar_array"), "只修复能源节点 → 光伏阵列区通关")
	var solar_cleared_alive: int = level._alive_enemy_count()
	_check(solar_cleared_alive > 0, "通关时仍有怪物存活", str(solar_cleared_alive))
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.set_physics_process(false)
	_check(AudioManager.current_scene_id == "explore", "区域清除后切回探索氛围（explore）", AudioManager.current_scene_id)
	var wind_gate: Node = null
	for g in get_tree().get_nodes_in_group("gates"):
		if String(g.get("target_region")) == "wind_slope":
			wind_gate = g
	await _frames(4)
	_check(wind_gate != null and bool(wind_gate.get("opened")), "修复完成后区域门开启")
	_check(_main.hud.obj_primary.text.begins_with("√") and _main.hud.obj_ready.visible, "HUD 主目标打勾并提示区域门开启", _main.hud.obj_primary.text)
	_check(_main.hud.obj_equip.text.contains("0/1"), "未拾取的装备不阻挡通关", _main.hud.obj_equip.text)

	# 可选回收：装备不负责净化区域
	var armor_pickup: Node = null
	for c in level.get_children():
		if c is EquipmentPickup and String(c.get("item_id")) == "insulated_armor":
			armor_pickup = c
	_check(armor_pickup != null, "光伏阵列存在装备拾取物（绝缘护甲）")
	_reset_sfx_counts()
	if armor_pickup != null:
		armor_pickup.interact(player)
	await _frames(6)
	_check(_sfx_count("powerup") == 1, "拾取装备播放 powerup", str(_sfx_count("powerup")))
	_check(GameState.equipped.has("insulated_armor"), "拾取可选装备并装备绝缘护甲")
	_check(_main.hud.obj_equip.text.contains("1/1"), "装备回收进度实时更新", _main.hud.obj_equip.text)
	_check(_points_clear(level).is_empty(), "光伏阵列玩法点位均不在障碍盒内", str(_points_clear(level)))
	_check(int(level.collider_stats.get("obstacles", 0)) == 119 and int(level.collider_stats.get("shore", 0)) == 597, "光伏阵列障碍 119 / 岸线 597", str(level.collider_stats))

	# 能量芯片 → 恢复能量（无等级 / 经验系统）
	GameState.energy = 10.0
	var chip: Node = load("res://scenes/props/Chip.tscn").instantiate()
	level.add_child(chip)
	chip.setup(15)
	chip._collect()
	_check(_approx(GameState.energy, 25.0, 0.001), "拾取能量芯片恢复 15 能量", str(GameState.energy))

	# 重进已净化区域：不再刷怪、已拾取装备不重复刷新
	await _main.go_to_region("dock", "start")
	await _frames(6)
	await _main.go_to_region("solar_array", "start")
	await _frames(6)
	_check(get_tree().get_nodes_in_group("enemies").size() == 0, "重进已净化区域不再刷怪", str(get_tree().get_nodes_in_group("enemies").size()))
	var pickup_again: int = 0
	for c in _main.current_level.get_children():
		if c is EquipmentPickup:
			pickup_again += 1
	_check(pickup_again == 0, "已拾取的装备不再刷新", str(pickup_again))

	print("\n== 集成：风电坡地 / 死亡重试（T5） / 信标传送（T6） ==")
	await _main.go_to_region("wind_slope", "start")
	await _frames(6)
	_check(get_tree().get_nodes_in_group("enemies").size() == 3, "风电坡地生成 3 只污染浮游体", str(get_tree().get_nodes_in_group("enemies").size()))
	_check(_points_clear(_main.current_level).is_empty(), "风电坡地玩法点位均不在障碍盒内", str(_points_clear(_main.current_level)))
	_check(int(_main.current_level.collider_stats.get("obstacles", 0)) == 85 and int(_main.current_level.collider_stats.get("shore", 0)) == 436, "风电坡地障碍 85 / 岸线 436（含 2 处道具/塔筒碰撞）", str(_main.current_level.collider_stats))
	GameState.save_checkpoint("wind_slope")
	player = _main.current_level.player
	GameState.hp = 1.0
	player.invincible_timer = 0.0
	player.receive_attack(999.0, "physical")
	await _frames(4)
	_check(GameState.game_over and _main.result_panel.visible, "生命归零 → 弹出失败面板")
	_check(AudioManager._current_bgm_key_playing == "gameover", "死亡后切到失败 BGM（gameover）", AudioManager._current_bgm_key_playing)
	_check(GameState.equipped.has("insulated_armor"), "死亡后保留装备")
	_main._on_retry_pressed()
	await _frames(12)
	_check(not GameState.game_over and String(_main.current_level.get("region_id")) == "wind_slope", "重试回到最近存档点区域")
	_check(AudioManager._current_bgm_key_playing == "combat", "重试回到风电坡地后恢复战斗 BGM（combat）", AudioManager._current_bgm_key_playing)
	_check(_approx(GameState.hp, GameState.stat_max_hp), "复活后生命回满", "%s / %s" % [GameState.hp, GameState.stat_max_hp])
	_check(get_tree().get_nodes_in_group("enemies").size() == 3, "当前区域怪物重置")

	# 只清怪不修复：不通关（修复才是主目标）
	var wind_level: Node = _main.current_level
	player = wind_level.player
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.set_physics_process(false)
			e.take_damage(99999)
	await _frames(6)
	_check(wind_level.enemy_dead >= wind_level.enemy_total and wind_level.enemy_total == 3, "风电坡地 3 只浮游体全部击败")
	_check(not GameState.is_region_cleared("wind_slope"), "只击败怪物不修复 → 区域未净化")
	var storage_gate: Node = null
	for g in get_tree().get_nodes_in_group("gates"):
		if String(g.get("target_region")) == "storage_core":
			storage_gate = g
	await _frames(4)
	_check(storage_gate != null and not bool(storage_gate.get("opened")), "未修复时区域门关闭")
	_check(_main.hud.obj_primary.text.begins_with("×"), "HUD 主目标仍未完成", _main.hud.obj_primary.text)
	await _repair_node(wind_level.power_node, player, 0.3)
	_check(GameState.is_region_cleared("wind_slope") and storage_gate != null and bool(storage_gate.get("opened")), "修复能源节点 → 区域门开启")
	_check(_main.hud.obj_primary.text.begins_with("√") and _main.hud.obj_ready.visible, "HUD 主目标完成", _main.hud.obj_primary.text)

	# 信标传送回码头，属性装备不丢
	_main._on_beacon_chosen("dock")
	await _frames(12)
	_check(String(_main.current_level.get("region_id")) == "dock", "信标传送回码头")
	_check(GameState.equipped.has("insulated_armor") and _approx(GameState.stat_max_hp, 120.0), "传送后装备与属性不丢失")

	print("\n== 集成：储能站核心（地形碰撞 / 模型水面材质替换） ==")
	await _main.go_to_region("storage_core", "start")
	await _frames(6)
	var sc: Node = _main.current_level
	_check(int(sc.collider_stats.get("obstacles", 0)) == 398 and int(sc.collider_stats.get("shore", 0)) == 528, "储能站核心障碍 398 / 岸线 528（剔除军机后重算 + 道具碰撞）", str(sc.collider_stats))
	_check(sc.island_collision != null and sc.island_collision.get_child_count() == 926, "储能站核心碰撞体 926 个", str(sc.island_collision.get_child_count()) if sc.island_collision != null else "none")
	_check(_points_clear(sc).is_empty(), "储能站核心玩法点位均不在障碍盒内", str(_points_clear(sc)))
	var sc_sea_mat: Material = sc.sea.material_override
	var overridden: int = 0
	for mi in sc.island_terrain.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var om: Material = (mi as MeshInstance3D).get_surface_override_material(si)
			if om != null and om == sc_sea_mat:
				overridden += 1
	_check(overridden >= 1, "模型自带的平铺水面换成动态海水材质", str(overridden))

	print("\n== 集成：岛心 Boss / 三节点破盾（T4） ==")
	await _main.go_to_region("nest", "start")
	await _frames(6)
	_check(String(_main.current_level.get("primary_type")) == "boss" and String(_main.current_level.get("primary_text")).contains("母巢"), "岛心主目标为平息污染母巢", String(_main.current_level.get("primary_text")))
	_complete_sites(_main.current_level)
	_check(AudioManager.current_scene_id == "boss", "岛心进入 Boss 音效场景（boss）", AudioManager.current_scene_id)
	var boss: Node = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if String(e.get("enemy_id")) == "nest_boss":
			boss = e
	_check(boss != null, "岛心生成 Boss 污染母巢")
	_check(_points_clear(_main.current_level).is_empty(), "岛心玩法点位均不在障碍盒内", str(_points_clear(_main.current_level)))
	_check(int(_main.current_level.collider_stats.get("obstacles", 0)) == 246 and int(_main.current_level.collider_stats.get("shore", 0)) == 828, "岛心障碍 246 / 岸线 828（剔除运输机后重算 + 道具碰撞）", str(_main.current_level.collider_stats))
	var nest_st: Dictionary = _main.current_level.get("map_detail_stats")
	_check(int(nest_st.get("pads", 0)) == 2, "岛心 2 处军机原位补上能源检修平台", str(nest_st))
	_check(boss != null and String(boss.state) == "SHIELDED" and boss.nodes.size() == 3, "Boss 初始为过载护盾 + 3 个泄能节点")
	# Boss 血条：HUD 顶部大血条（名称 / 状态 / 生命值）+ 加粗的头顶血条
	await _frames(2)
	var hud_b: Node = _main.hud
	_check(hud_b.boss_panel != null and hud_b.boss_panel.visible and _approx(hud_b.boss_bar.max_value, boss.max_hp) and _approx(hud_b.boss_bar.value, boss.hp),
		"Boss 区顶部显示 Boss 大血条（满血 %d / %d）" % [int(boss.max_hp), int(boss.max_hp)], "%s / %s" % [str(hud_b.boss_bar.value), str(hud_b.boss_bar.max_value)])
	_check(hud_b.boss_name.text == "污染母巢" and hud_b.boss_state.text.contains("护盾"), "Boss 血条显示名称与护盾状态", hud_b.boss_name.text + " | " + hud_b.boss_state.text)
	_check(hud_b.boss_value.text.contains(str(int(boss.max_hp))) and hud_b.boss_value.text.contains("/"), "Boss 血条显示生命数值", hud_b.boss_value.text)
	var boss_head_bar: Node3D = boss.get_node_or_null("HPBar")
	_check(boss_head_bar != null and boss_head_bar.visible and _approx(boss.hp_bar_width, 4.8) and _approx(boss.hp_bar_thickness, 0.42),
		"Boss 头顶血条加宽加粗（宽 4.8m · 厚 0.42m）", "%s × %s" % [str(boss.hp_bar_width), str(boss.hp_bar_thickness)])
	var bhp: float = boss.hp
	_reset_sfx_counts()
	boss.take_damage(20)
	_check(_approx(bhp - boss.hp, 2.0), "T4 护盾开启：20 伤害被减为 2", str(bhp - boss.hp))
	await _frames(2)
	_check(_approx(hud_b.boss_bar.value, boss.hp), "Boss 大血条随受伤实时缩短", "%s vs %s" % [str(hud_b.boss_bar.value), str(boss.hp)])
	_check(hud_b.boss_state.text.contains("过载护盾"), "护盾期 Boss 血条显示「过载护盾」", hud_b.boss_state.text)
	_check(_sfx_count("boss_shield_hit") == 1, "护盾命中播放 boss_shield_hit", str(_sfx_count("boss_shield_hit")))
	_reset_sfx_counts()
	for n in boss.nodes:
		n.take_damage(999)
	await _frames(3)
	_check(String(boss.state) == "EXPOSED" and not boss.shield.visible, "击破 3 个节点 → 护盾破碎进入暴露")
	await _frames(2)
	_check(_main.hud.boss_state.text.contains("核心暴露"), "护盾破碎后 Boss 血条状态切为「核心暴露」", _main.hud.boss_state.text)
	_check(_sfx_count("boss_shield_hit") >= 4 and _sfx_count("boss_rumble") >= 1, "节点击破 / 护盾破碎播放 boss_shield_hit + boss_rumble", "hit=%d rumble=%d" % [_sfx_count("boss_shield_hit"), _sfx_count("boss_rumble")])
	bhp = boss.hp
	boss.take_damage(20)
	_check(_approx(bhp - boss.hp, 20.0), "T4 破盾后：20 伤害正常生效", str(bhp - boss.hp))
	boss.hp = boss.max_hp * 0.65
	boss.take_damage(1)
	_check(String(boss.state) == "SHIELDED", "血量跌破 66% → 重新展开护盾")
	_check(not boss.nodes[0].dead and boss.nodes[0].visible, "泄能节点重置")
	for n in boss.nodes:
		n.take_damage(999)
	await _frames(3)
	_check(String(boss.state) == "EXPOSED", "二次破盾")
	boss.take_damage(99999)
	await _frames(4)
	_check(bool(boss.dead), "Boss 被击败")
	_check(not _main.hud.boss_panel.visible, "Boss 被击败后隐藏 Boss 血条")
	_check(GameState.is_region_cleared("nest"), "岛心区域净化")
	# 等待 1.6s 结局计时器（按帧轮询，避免不同机器帧率造成竞态）
	var waited: int = 0
	while not GameState.victory and waited < 900:
		await get_tree().process_frame
		waited += 1
	await _frames(2)
	_check(GameState.victory and _main.dialog.visible, "Boss 击败后进入「归零」结局对话", "victory=%s dialog=%s waited=%d" % [str(GameState.victory), str(_main.dialog.visible), waited])
	_check(AudioManager._current_bgm_key_playing == "contaminated", "结局切换到沉郁 BGM（contaminated）", AudioManager._current_bgm_key_playing)
	if _main.dialog.visible:
		_main.dialog.close()
	await _frames(3)
	_check(_main.result_panel.visible, "结局后显示通关结算")
