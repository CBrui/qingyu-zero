extends Node
class_name MechaAnimator
## 玩家机甲「青鸾-07」的程序化动作。
##
## 背景：`assets/models/player/humanoid_mecha.glb` 是 36 个扁平 mesh，无骨骼 / 无 skin /
## 无 animation，且每个 mesh 都横跨全身，无法按节点拆出手脚做骨骼动画。
## 因此按状态驱动整体刚性变换 + 上身扭转 + 武器挂点 + 推进器尾焰，做出可辨识的动作节奏。
##
## 边界（重要）：只写 visual.position.y / rotation.x / rotation.z、
## MechaModel.rotation.y、weapon_pivot.position，以及自己新建的尾焰节点。
## 以下属性由 PlayerController 占用，绝不触碰：
##   visual.rotation.y（朝向）、visual.scale（受击闪白）、
##   weapon_pivot.rotation.y（挥击窗口）、MechaModel.scale（1.9m 身高换算）。

const SMOOTH := 14.0

## 挥击刀光配色与半径倍率（按当前武器）
const WEAPON_ARC := {
	"standard_tool": [Color(0.55, 0.92, 1.0), 1.0],
	"pulse_blade": [Color(0.4, 0.95, 1.0), 1.05],
	"overload_spear": [Color(0.85, 0.8, 1.0), 1.15],
	"purify_hammer": [Color(1.0, 0.82, 0.35), 1.35],
}

var player: PlayerController
var model: Node3D
var weapon_base_z := -0.17
var flames: Array[MeshInstance3D] = []
var skeleton: Skeleton3D = null
var swing_arc: MeshInstance3D = null
var dash_lines: Array[MeshInstance3D] = []
var dust: Array[MeshInstance3D] = []
var _rest: Array[Transform3D] = []
var _angles: Array[Vector3] = []
var _targets: Array[Vector3] = []
var _bone_idx: Dictionary = {}
var _arc_mat: StandardMaterial3D = null
var _arc_tween: Tween = null
var _dash_line_mats: Array[StandardMaterial3D] = []
var _dust_mats: Array[StandardMaterial3D] = []
var _dust_i := 0
var _last_step := -1
var _t := 0.0
var _death := 0.0
var _hit := 0.0
var _state := "idle"


func setup(p: PlayerController) -> void:
	player = p
	model = player.visual.get_node_or_null("MechaModel") as Node3D
	# 武器挂点基准随身高比例修正变化，运行时读取而非硬编码
	weapon_base_z = player.weapon_pivot.position.z
	# 带骨骼模型（humanoid_mecha_rigged.glb）：MechaModel/MechaRig/Skeleton3D
	skeleton = player.visual.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton != null:
		for i in skeleton.get_bone_count():
			_rest.append(skeleton.get_bone_rest(i))
			_angles.append(Vector3.ZERO)
			_targets.append(Vector3.ZERO)
			_bone_idx[skeleton.get_bone_name(i)] = i
	_build_flames()
	_build_swing_arc()
	_build_dash_lines()
	_build_dust_pool()


func _build_flames() -> void:
	# 模型正面是 -Z（MechaModel 转了 PI），推进器尾焰放在背后 +Z；
	# 俯视相机在 +Z 侧，双尾焰分列左右更容易看见。
	for x in [-0.26, 0.26]:
		var m := MeshInstance3D.new()
		m.name = "DashFlame" if x < 0.0 else "DashFlame2"
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.05
		mesh.bottom_radius = 0.30
		mesh.height = 1.15
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.4, 0.92, 1.0, 0.82)
		mat.emission_enabled = true
		mat.emission = Color(0.3, 0.9, 1.0)
		mat.emission_energy_multiplier = 3.0
		mesh.material = mat
		m.mesh = mesh
		# 锥体默认沿 +Y，转成沿 +Z（向身后喷）
		m.rotation.x = deg_to_rad(90.0)
		m.position = Vector3(x, 0.72, 0.52)
		m.visible = false
		player.visual.add_child(m)
		flames.append(m)


## 挥击刀光：前方环形扇区（-Z 为前，覆盖 +62° → -82°），播放时放大并淡出
func _build_swing_arc() -> void:
	swing_arc = MeshInstance3D.new()
	swing_arc.name = "SwingArc"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 24
	var r0 := 0.42
	var r1 := 1.58
	var a0 := deg_to_rad(62.0)
	var a1 := deg_to_rad(-82.0)
	for i in seg:
		var t0 := float(i) / float(seg)
		var t1 := float(i + 1) / float(seg)
		var g0: float = lerpf(a0, a1, t0)
		var g1: float = lerpf(a0, a1, t1)
		var p00 := Vector3(sin(g0) * r0, 0.0, -cos(g0) * r0)
		var p01 := Vector3(sin(g0) * r1, 0.0, -cos(g0) * r1)
		var p10 := Vector3(sin(g1) * r0, 0.0, -cos(g1) * r0)
		var p11 := Vector3(sin(g1) * r1, 0.0, -cos(g1) * r1)
		st.add_vertex(p00)
		st.add_vertex(p01)
		st.add_vertex(p11)
		st.add_vertex(p00)
		st.add_vertex(p11)
		st.add_vertex(p10)
	swing_arc.mesh = st.commit()
	_arc_mat = StandardMaterial3D.new()
	_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arc_mat.albedo_color = Color(0.55, 0.92, 1.0, 0.0)
	_arc_mat.emission_enabled = true
	_arc_mat.emission = Color(0.5, 0.9, 1.0)
	_arc_mat.emission_energy_multiplier = 2.4
	swing_arc.material_override = _arc_mat
	swing_arc.position = Vector3(0.0, 0.95, 0.0)
	swing_arc.visible = false
	player.visual.add_child(swing_arc)


## 冲刺速度线：身后 4 条青白细条，随冲刺剩余时间淡出
func _build_dash_lines() -> void:
	for i in 4:
		var m := MeshInstance3D.new()
		m.name = "DashLine%d" % (i + 1)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.05, 2.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.55, 0.92, 1.0, 0.0)
		mat.emission_enabled = true
		mat.emission = Color(0.4, 0.9, 1.0)
		mat.emission_energy_multiplier = 2.0
		bm.material = mat
		m.mesh = bm
		m.position = Vector3(-0.55 if i % 2 == 0 else 0.55, 0.25 + float(i) * 0.3, 1.25)
		m.visible = false
		player.visual.add_child(m)
		dash_lines.append(m)
		_dash_line_mats.append(mat)


## 脚步尘土池：5 个地面圆环，跑动每半步取一个复用
func _build_dust_pool() -> void:
	for i in 5:
		var m := MeshInstance3D.new()
		m.name = "DustPuff%d" % (i + 1)
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.32
		mesh.bottom_radius = 0.32
		mesh.height = 0.02
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.96, 0.95, 0.9, 0.0)
		mesh.material = mat
		m.mesh = mesh
		m.visible = false
		player.add_child(m)
		dust.append(m)
		_dust_mats.append(mat)


## 触发刀光（PlayerController._start_attack 调用）
func play_swing_arc(weapon_id: String = "") -> void:
	if swing_arc == null or _arc_mat == null:
		return
	var cfg: Array = WEAPON_ARC.get(weapon_id, WEAPON_ARC["standard_tool"])
	var col: Color = cfg[0]
	var rs: float = float(cfg[1])
	if _arc_tween != null and _arc_tween.is_valid():
		_arc_tween.kill()
	swing_arc.visible = true
	swing_arc.scale = Vector3(0.62 * rs, 1.0, 0.62 * rs)
	_arc_mat.albedo_color = Color(col.r, col.g, col.b, 0.85)
	_arc_mat.emission = col
	_arc_mat.emission_energy_multiplier = 2.4
	_arc_tween = swing_arc.create_tween()
	_arc_tween.set_parallel(true)
	_arc_tween.tween_property(swing_arc, "scale", Vector3(1.12 * rs, 1.0, 1.12 * rs), 0.24).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_arc_tween.tween_property(_arc_mat, "albedo_color:a", 0.0, 0.24).set_ease(Tween.EASE_IN)
	_arc_tween.chain().tween_callback(_hide_swing_arc)


func _hide_swing_arc() -> void:
	if swing_arc != null:
		swing_arc.visible = false


## 脚步落地：在脚下生成一个扩散淡出的尘土环
func _spawn_dust(side: float) -> void:
	if dust.is_empty():
		return
	var i: int = _dust_i % dust.size()
	_dust_i += 1
	var m: MeshInstance3D = dust[i]
	var mat: StandardMaterial3D = _dust_mats[i]
	m.position = Vector3(side * 0.24, 0.06, 0.05)
	m.scale = Vector3(0.55, 1.0, 0.55)
	mat.albedo_color = Color(0.96, 0.95, 0.9, 0.68)
	m.visible = true
	var tw: Tween = m.create_tween()
	tw.set_parallel(true)
	tw.tween_property(m, "scale", Vector3(1.5, 1.0, 1.5), 0.34).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.34).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func() -> void: m.visible = false)


## 当前动作状态，供 HUD / 测试 / 答辩讲解读取
func current_state() -> String:
	return _state


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var v: Node3D = player.visual
	var wp: Node3D = player.weapon_pivot
	_t += delta

	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := speed > 0.4
	var dashing := player.dash_timer > 0.0
	var attacking := player.swing_timer > 0.0
	var hurt := player._flash_timer > 0.0 or player.invincible_timer > 0.0
	var dead: bool = player._dead

	var bob_y := 0.0
	var pitch := 0.0
	var roll := 0.0
	var twist := 0.0
	var thrust := 0.0

	if dead:
		_state = "death"
		_death = min(1.0, _death + delta * 2.6)
		var ease_out := 1.0 - pow(1.0 - _death, 3.0)
		# 俯视视角下「朝前倒」会被压缩成变矮，改用侧倒 + 轻微前俯，画面里看得清
		pitch = -0.55 * ease_out
		roll = -1.15 * ease_out
		bob_y = -0.22 * ease_out
		_hit = 0.0
	elif dashing:
		_state = "dash"
		pitch = -0.50
		bob_y = -0.06
		thrust = -0.14
		twist = 0.06
		_hit = 0.0
	elif attacking:
		_state = "attack"
		# 0→1 的挥击进度：快速前挥到位并保持，窗口结束再平滑回收（sin 曲线在 0.16s 窗口里太小）
		var k: float = 1.0 - clampf(player.swing_timer / max(player.swing_window, 0.001), 0.0, 1.0)
		var s: float = clampf(k * 2.4, 0.0, 1.0)
		pitch = lerpf(0.20, -0.30, s)
		# 单向为主的挥击扭转（小幅蓄力回摆 + 明显前挥），避免正负抵消让动作看不出来
		twist = 0.10 * (1.0 - s) - 0.55 * s
		thrust = -0.22 * s
		roll = 0.09 * s
		_hit = 0.0
	elif hurt:
		_state = "hit"
		_hit = min(1.0, _hit + delta * 9.0)
		var decay: float = 1.0 - clampf(player.invincible_timer / 0.4, 0.0, 1.0)
		pitch = 0.42 * (1.0 - decay) + 0.02
		roll = sin(_t * 42.0) * 0.08 * (1.0 - decay)
		twist = 0.12 * (1.0 - decay)
	elif moving:
		_state = "run"
		# 步频随速度提高；起伏 / 侧摆 / 前倾 / 肩部扭转构成跑动节奏
		var phase: float = _t * (8.0 + speed * 0.9)
		bob_y = absf(sin(phase)) * 0.075
		roll = sin(phase) * 0.13
		pitch = -0.16
		twist = sin(phase) * 0.10
		_hit = 0.0
	else:
		_state = "idle"
		# 待机呼吸：轻微上下浮动 + 躯干微俯仰
		bob_y = sin(_t * 2.2) * 0.025
		pitch = sin(_t * 2.2) * 0.015
		twist = sin(_t * 1.1) * 0.02
		_hit = 0.0

	var k: float = 1.0 - exp(-SMOOTH * delta)
	v.position.y = lerpf(v.position.y, bob_y, k)
	# 待机重心左右微移（俯视下更「活」）
	var sway_x: float = sin(_t * 1.1) * 0.012 if _state == "idle" else 0.0
	v.position.x = lerpf(v.position.x, sway_x, k)
	v.rotation.x = lerp_angle(v.rotation.x, pitch, k)
	v.rotation.z = lerp_angle(v.rotation.z, roll, k)
	wp.position.z = lerpf(wp.position.z, weapon_base_z + thrust, k)
	if model != null and is_instance_valid(model):
		model.rotation.y = lerp_angle(model.rotation.y, PI + twist, k)

	# 冲刺尾焰：随冲刺时长脉动，其余状态收起
	var show_flame := dashing and not dead
	var pulse: float = 0.88 + sin(_t * 46.0) * 0.18
	for f in flames:
		if not is_instance_valid(f):
			continue
		f.visible = show_flame
		if f.visible:
			f.scale = Vector3(pulse, 0.95 + pulse * 0.3, pulse)

	# 冲刺速度线：随冲刺剩余时间淡出并向后拉远
	var dash_ratio: float = clampf(player.dash_timer / max(player.DASH_TIME, 0.001), 0.0, 1.0) if dashing else 0.0
	for i in dash_lines.size():
		var ln: MeshInstance3D = dash_lines[i]
		ln.visible = dashing and not dead
		if ln.visible:
			_dash_line_mats[i].albedo_color.a = 0.25 + 0.55 * dash_ratio
			ln.position.z = 0.9 + (1.0 - dash_ratio) * 0.7

	# 脚步尘土：run 时每半个步频周期（一次落地）生成
	if _state == "run":
		var step_phase: float = _t * (8.0 + speed * 0.9)
		var step_idx: int = int(floor(step_phase / PI))
		if step_idx != _last_step:
			_last_step = step_idx
			_spawn_dust(1.0 if step_idx % 2 == 0 else -1.0)
	else:
		_last_step = -1

	_apply_skeleton(delta, speed)


## 把目标角度写到某根骨骼（绕模型 X=前后摆 / Y=扭转 / Z=侧摆，父空间表达）
func _tgt(bone_name: String, rx: float = 0.0, ry: float = 0.0, rz: float = 0.0) -> void:
	if not _bone_idx.has(bone_name):
		return
	_targets[int(_bone_idx[bone_name])] = Vector3(rx, ry, rz)


## 骨骼层：六态驱动 16 根人形骨骼（带骨骼模型才生效；无骨骼时静默跳过）
func _apply_skeleton(delta: float, speed: float) -> void:
	if skeleton == null or _targets.is_empty():
		return
	for i in _targets.size():
		_targets[i] = Vector3.ZERO

	match _state:
		"run":
			var phase: float = _t * (8.0 + speed * 0.9)
			var sw: float = sin(phase)
			# 双腿交替前后摆，后摆侧屈膝；双臂反相摆动
			_tgt("thigh.L", sw * 0.55)
			_tgt("thigh.R", -sw * 0.55)
			_tgt("shin.L", clampf(-sw, 0.0, 1.0) * 0.85)
			_tgt("shin.R", clampf(sw, 0.0, 1.0) * 0.85)
			_tgt("upper_arm.L", -sw * 0.5)
			_tgt("upper_arm.R", sw * 0.5)
			_tgt("forearm.L", 0.2 + clampf(-sw, 0.0, 1.0) * 0.35)
			_tgt("forearm.R", 0.2 + clampf(sw, 0.0, 1.0) * 0.35)
		"dash":
			_tgt("thigh.L", -0.45)
			_tgt("thigh.R", -0.45)
			_tgt("shin.L", 0.7)
			_tgt("shin.R", 0.7)
			_tgt("upper_arm.L", -0.6)
			_tgt("upper_arm.R", -0.6)
			_tgt("forearm.L", 0.35)
			_tgt("forearm.R", 0.35)
		"attack":
			var kk: float = 1.0 - clampf(player.swing_timer / max(player.swing_window, 0.001), 0.0, 1.0)
			var sw2: float = clampf(kk * 2.4, 0.0, 1.0)
			# 右臂前挥（武器挂右手），左臂反向平衡，胸椎扭转
			_tgt("upper_arm.R", -1.7 * sw2)
			_tgt("forearm.R", -0.6 * sw2)
			_tgt("upper_arm.L", 0.5 * sw2)
			_tgt("chest", 0.0, 0.35 * sw2)
		"hit":
			_tgt("upper_arm.L", 0.25, 0.0, 0.3)
			_tgt("upper_arm.R", 0.25, 0.0, -0.3)
			_tgt("forearm.L", 0.5)
			_tgt("forearm.R", 0.5)
		"death":
			_tgt("thigh.L", 0.2)
			_tgt("thigh.R", 0.2)
			_tgt("shin.L", 0.35)
			_tgt("shin.R", 0.35)
			_tgt("upper_arm.L", 0.3)
			_tgt("upper_arm.R", 0.3)
		_:
			# idle：呼吸带动胸椎与双臂轻摆，头部缓慢左右扫视
			var br: float = sin(_t * 2.2) * 0.03
			_tgt("chest", br)
			_tgt("upper_arm.L", br * 0.6)
			_tgt("upper_arm.R", br * 0.6)
			_tgt("head", 0.0, sin(_t * 0.7) * 0.22, 0.0)

	var k: float = 1.0 - exp(-18.0 * delta)
	for i in _targets.size():
		_angles[i] = _angles[i].lerp(_targets[i], k)
		var a: Vector3 = _angles[i]
		var b: Basis = Basis.IDENTITY
		if a.x != 0.0:
			b = b.rotated(Vector3.RIGHT, a.x)
		if a.y != 0.0:
			b = b.rotated(Vector3.UP, a.y)
		if a.z != 0.0:
			b = b.rotated(Vector3.BACK, a.z)
		skeleton.set_bone_pose(i, Transform3D(b * _rest[i].basis, _rest[i].origin))
