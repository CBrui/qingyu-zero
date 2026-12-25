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

var player: PlayerController
var model: Node3D
var weapon_base_z := -0.17
var flames: Array[MeshInstance3D] = []
var _t := 0.0
var _death := 0.0
var _hit := 0.0
var _state := "idle"


func setup(p: PlayerController) -> void:
	player = p
	model = player.visual.get_node_or_null("MechaModel") as Node3D
	# 武器挂点基准随身高比例修正变化，运行时读取而非硬编码
	weapon_base_z = player.weapon_pivot.position.z
	_build_flames()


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
		# 0→1 的挥击进度：前段蓄力后仰、中段前刺并扭转上身、末段回收
		var k: float = 1.0 - clampf(player.swing_timer / max(player.swing_window, 0.001), 0.0, 1.0)
		var s: float = sin(k * PI)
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
