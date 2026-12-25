extends CharacterBody3D
class_name PlayerController

const MechaAnimatorScript := preload("res://scripts/player/MechaAnimator.gd")
## 玩家机甲「青鸾-07」（技术文档 2.1 / 2.2）
## 移动：WASD 相对相机朝向；相机：弹簧平滑跟随（top_level + lerp）；冲刺：Shift 耗能；
## 攻击：J（Hitbox 判定）；技能：K「净化脉冲」（AoE）；交互：E

const GRAVITY := 24.0
## 人物比例（2026-12-25 比例修正）：机甲「青鸾-07」按「比正常人类（1.75m）略高一点」设成
## 1.9m 身高（BODY_SCALE = 1.0，1:1 米制）；全岛地形整体放大 3 倍（全岛统一缩放 0.28698），
## 仓库大厅 ~6.3m、储能主厂房 ~8.9m，人与仓库的比例恢复正常（人约到仓库 1/3 高）。
const BODY_SCALE := 1.0
const PLAYER_HEIGHT := 1.9
const CAM_OFFSET := Vector3(0.0, 6.4, 8.8)
## 鼠标轨道相机：俯仰限制（约 9°–66°）、灵敏度（弧度/像素）
const CAM_PITCH_MIN := 0.16
const CAM_PITCH_MAX := 1.15
const MOUSE_SENS := 0.0026
## 相机防穿墙：射线命中世界后与墙面保留的间距、最近距离
const CAM_WALL_MARGIN := 0.35
const CAM_MIN_DIST := 2.0
## 右键锁敌范围
const LOCK_RANGE := 14.0
const DASH_TIME := 0.18
const SKILL_RADIUS := 4.6
## 固定移动速度（角色没有“速度”属性）
const MOVE_SPEED := 5.0

var invincible_timer := 0.0
var attack_cd := 0.0
var attack_cooldown := 0.45
var damage_multiplier := 1.0
var range_scale := 1.0
var swing_timer := 0.0
var swing_window := 0.16
var dash_timer := 0.0
var dash_cd := 0.0
var dash_dir := Vector3.ZERO
var skill_cd := SkillCooldown.new()
var skill_radius := SKILL_RADIUS
var camera: Camera3D
var visual: Node3D
var weapon_pivot: Node3D
var weapon_model: Node3D
var tip_node: MeshInstance3D
var animator: MechaAnimatorScript
var _weapon_glow_mats: Array[StandardMaterial3D] = []
var _weapon_spin_nodes: Array[Node3D] = []
var _weapon_anim_t: float = 0.0
var hitbox: Hitbox
var hitbox_shape: SphereShape3D
var hit_set: Dictionary = {}
var arc_done := false
var _flash_timer := 0.0
var _dead := false
var _bob_t := 0.0
var _dash_sfx: AudioStreamPlayer = null
var _camera_trauma: float = 0.0
var parry_count: int = 0
## 轨道相机状态：水平角 yaw（0 = 相机在玩家 +Z 侧看向 -Z）、俯仰 pitch、距离 dist
var cam_yaw := 0.0
var cam_pitch := 0.5339
var cam_dist := 10.22
var _cam_cur_dist := 10.22
var _mouse_captured := false
## 右键锁定的目标与头顶标记
var locked_target: Node3D = null
var _lock_marker: MeshInstance3D = null
# 水域兜底：机甲只能站在陆地上（_last_safe_pos = 最近一次在陆地上的落点）
var _last_safe_pos := Vector3.ZERO
var _water_tip_cd := 0.0


func _ready() -> void:
	add_to_group("player")
	# 碰撞层：1 世界 / 2 玩家 / 4 敌人 / 8 受击盒；玩家被地形与敌人身体阻挡，不被受击盒阻挡
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = 0.3

	# 碰撞胶囊按机甲实际宽度设定：真机模型宽 1.21m（肩宽）→ 半径 0.60m，贴墙时肩甲不会插进建筑
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.60 * BODY_SCALE
	capsule.height = 1.85 * BODY_SCALE
	col.shape = capsule
	col.position = Vector3(0, 0.925 * BODY_SCALE, 0)
	add_child(col)

	_build_visual()

	hitbox = Hitbox.new()
	var hb_shape := CollisionShape3D.new()
	hitbox_shape = SphereShape3D.new()
	hitbox_shape.radius = 1.45
	hb_shape.shape = hitbox_shape
	hitbox.add_child(hb_shape)
	hitbox.position = Vector3(0, 1.0, -1.0)
	visual.add_child(hitbox)

	camera = Camera3D.new()
	camera.fov = 55.0
	camera.far = 360.0  # 关卡 96×96m + 远景山（350m）/ 海面（420m），远景不被裁切
	camera.current = true
	add_child(camera)
	camera.top_level = true
	# 轨道相机初始姿态：与原固定偏移 (0, 6.4, 8.8) 等价（聚焦点在脚上 1.2m）
	cam_yaw = 0.0
	cam_pitch = atan2(CAM_OFFSET.y - 1.2 * BODY_SCALE, Vector2(CAM_OFFSET.x, CAM_OFFSET.z).length())
	cam_dist = Vector3(CAM_OFFSET.x, CAM_OFFSET.y - 1.2 * BODY_SCALE, CAM_OFFSET.z).length()
	_cam_cur_dist = cam_dist
	camera.global_position = global_position + CAM_OFFSET
	camera.look_at(global_position + Vector3(0, 1.2 * BODY_SCALE, 0), Vector3.UP)

	GameState.hp_changed.connect(_on_hp_changed)
	GameState.weapon_changed.connect(_on_weapon_changed)
	_apply_weapon(false)
	_last_safe_pos = global_position


func _on_hp_changed(hp: float, _max_hp: float) -> void:
	if hp <= 0.0:
		_dead = true


func _exit_tree() -> void:
	# 切区域 / 死亡重试时玩家被销毁，脚步循环与冲刺推进器音也要停
	AudioManager.stop_footstep_loop()
	_stop_dash_sfx()
	# 释放鼠标，避免切区域 / 重试后光标仍被捕获
	if _mouse_captured:
		_mouse_captured = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# =====================================================================
# 外观（灰盒原型：青白主色 + 橙黄能量核心 + 肩部净化模块）
# =====================================================================

func _mat(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


## 玩家模型（humanoid_mecha.glb，原始 2.5m 高）；缺失时退回灰盒几何体。
## 世界身高 = PLAYER_HEIGHT（1.9m，略高于 1.75m 的正常人类）→ 局部缩放 1.9 / 2.5 = 0.76
## 带骨骼版（tools/rig_mecha.py 用 Blender 绑定：16 根人形骨骼 + 刚性权重）
const PLAYER_MODEL_PATH := "res://assets/models/player/humanoid_mecha_rigged.glb"
const PLAYER_MODEL_HEIGHT := 2.5


func _build_visual() -> void:
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)

	var model_scene: PackedScene = load(PLAYER_MODEL_PATH) as PackedScene
	if model_scene != null:
		var model: Node3D = model_scene.instantiate() as Node3D
		model.name = "MechaModel"
		# visual 已按 BODY_SCALE 放大，这里换算成局部缩放，让模型世界身高 = PLAYER_HEIGHT
		model.scale = Vector3.ONE * (PLAYER_HEIGHT / PLAYER_MODEL_HEIGHT / BODY_SCALE)
		# 模型正面朝 +Z，游戏里前方是 -Z → 转 180°
		model.rotation.y = PI
		visual.add_child(model)
	else:
		_build_fallback_body()

	# 右臂武器挂点（挥击时转动；不同武器由 _rebuild_weapon_model 生成独立模型）
	weapon_pivot = Node3D.new()
	# 武器挂点：真机模型右手位置（原 1.75m 换算 0.54, 0.84, -0.16；按 1.9m 身高等比略抬）
	weapon_pivot.position = Vector3(0.59, 0.91, -0.17)
	visual.add_child(weapon_pivot)
	weapon_model = Node3D.new()
	weapon_model.name = "WeaponModel"
	weapon_pivot.add_child(weapon_model)

	# 整个外观（含挂在 visual 下的 Hitbox）统一放大
	visual.scale = Vector3.ONE * BODY_SCALE

	# 程序化动作（模型无骨骼，按状态驱动刚性变换 + 冲刺尾焰）
	animator = MechaAnimatorScript.new()
	animator.name = "MechaAnimator"
	add_child(animator)
	animator.setup(self)


## 灰盒替身（模型缺失时的兜底）：胶囊身体 + 面罩 + 能量核心 + 肩部净化模块
func _build_fallback_body() -> void:
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.42
	body_mesh.height = 1.35
	body_mesh.material = _mat(Color(0.86, 0.96, 1.0), 0.15)
	body.mesh = body_mesh
	body.position = Vector3(0, 1.0, 0)
	visual.add_child(body)

	var visor := MeshInstance3D.new()
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.38, 0.14, 0.28)
	visor_mesh.material = _mat(Color(0.1, 0.25, 0.4), 0.2)
	visor.mesh = visor_mesh
	visor.position = Vector3(0, 1.58, -0.08)
	visual.add_child(visor)

	# 橙黄能量核心
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.15
	core_mesh.height = 0.3
	core_mesh.material = _mat(Color(1.0, 0.72, 0.2), 3.0)
	core.mesh = core_mesh
	core.position = Vector3(0, 1.18, -0.36)
	visual.add_child(core)

	# 肩部净化模块
	var shoulder := MeshInstance3D.new()
	var shoulder_mesh := BoxMesh.new()
	shoulder_mesh.size = Vector3(0.36, 0.24, 0.4)
	shoulder_mesh.material = _mat(Color(0.35, 0.85, 1.0), 1.2)
	shoulder.mesh = shoulder_mesh
	shoulder.position = Vector3(-0.52, 1.42, 0)
	visual.add_child(shoulder)


# =====================================================================
# 武器切换（1–4 选槽位，Q 快速切换；数值来自 data/equipment.json）
# =====================================================================

func _on_weapon_changed(_weapon_id: String) -> void:
	_apply_weapon(true)


func _apply_weapon(show_text: bool) -> void:
	var params: Dictionary = GameState.active_weapon_params()
	attack_cooldown = float(params.get("attack_cooldown", 0.45))
	range_scale = float(params.get("range_scale", 1.0))
	damage_multiplier = float(params.get("damage_multiplier", 1.0))
	if hitbox_shape != null:
		# 与 1.9m 机甲（略高于人类 1.75m）尺度一致：基准判定半径 1.45m、前伸 1.0m（随武器 range_scale 缩放）
		hitbox_shape.radius = 1.45 * range_scale
		hitbox.position = Vector3(0, 0.95, -1.0 * range_scale)
	_update_weapon_visual()
	if show_text and get_parent() != null:
		FloatingText.spawn(get_parent(), global_position + Vector3(0, 2.7, 0), GameState.active_weapon_name(), Color(0.55, 0.92, 1.0), 36)


func _update_weapon_visual() -> void:
	if weapon_pivot == null:
		return
	if weapon_model != null and is_instance_valid(weapon_model):
		weapon_pivot.remove_child(weapon_model)
		weapon_model.queue_free()
	_weapon_glow_mats.clear()
	_weapon_spin_nodes.clear()
	tip_node = null
	weapon_model = Node3D.new()
	weapon_model.name = "WeaponModel"
	weapon_pivot.add_child(weapon_model)
	match GameState.active_weapon:
		"pulse_blade":
			_build_pulse_blade()
		"overload_spear":
			_build_overload_spear()
		"purify_hammer":
			_build_purify_hammer()
		_:
			_build_standard_tool()


# =====================================================================
# 武器建模（程序化几何体，全部沿 -Z 朝前；不同武器轮廓 / 长度 / 发光点不同）
# =====================================================================

func _weapon_material(color: Color, emission: float = 0.0, metallic: float = 0.3, roughness: float = 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


func _weapon_glow(color: Color, emission: float = 2.4) -> StandardMaterial3D:
	var m := _weapon_material(color, emission, 0.1, 0.35)
	m.set_meta("base_emission", emission)
	_weapon_glow_mats.append(m)
	return m


func _add_weapon_part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, node_name: String = "", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	if node_name != "":
		mi.name = node_name
	if mat != null:
		mi.material_override = mat
	parent.add_child(mi)
	return mi


func _wbox(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, node_name: String = "", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_weapon_part(parent, mesh, pos, mat, node_name, rot)


func _wcyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, node_name: String = "", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	return _add_weapon_part(parent, mesh, pos, mat, node_name, rot)


func _wcone(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, mat: Material, node_name: String = "", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	return _add_weapon_part(parent, mesh, pos, mat, node_name, rot)


func _wsphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, node_name: String = "") -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return _add_weapon_part(parent, mesh, pos, mat, node_name)


func _wtorus(parent: Node3D, inner: float, outer: float, pos: Vector3, mat: Material, node_name: String = "", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 20
	mesh.ring_segments = 6
	return _add_weapon_part(parent, mesh, pos, mat, node_name, rot)


func _build_standard_tool() -> void:
	## 标准检修工具：短握把 + 电机壳 + 方形机身 + 凿头
	var root := weapon_model
	var dark := _weapon_material(Color(0.15, 0.18, 0.21), 0.0, 0.55, 0.4)
	var metal := _weapon_material(Color(0.62, 0.68, 0.72), 0.0, 0.65, 0.35)
	var grip := _weapon_material(Color(0.07, 0.09, 0.11), 0.0, 0.1, 0.9)
	var glow := _weapon_glow(Color(0.35, 0.85, 1.0), 2.2)
	var amber := _weapon_glow(Color(1.0, 0.8, 0.3), 2.6)
	_wbox(root, Vector3(0.11, 0.14, 0.26), Vector3(0, 0, -0.10), grip, "ToolGrip")
	_wcyl(root, 0.075, 0.28, Vector3(0, 0, -0.34), dark, "ToolMotor", Vector3(deg_to_rad(-90), 0, 0))
	_wbox(root, Vector3(0.16, 0.16, 0.30), Vector3(0, 0, -0.56), metal, "ToolBody")
	for i in 3:
		_wbox(root, Vector3(0.19, 0.03, 0.05), Vector3(0, 0, -0.48 - float(i) * 0.07), dark)
	_wbox(root, Vector3(0.06, 0.03, 0.16), Vector3(0.085, 0.06, -0.34), glow, "ToolLight")
	_wcone(root, 0.02, 0.065, 0.24, Vector3(0, 0, -0.83), metal, "ToolChisel", Vector3(deg_to_rad(-90), 0, 0))
	tip_node = _wsphere(root, 0.045, Vector3(0, 0, -0.97), amber, "ToolTip")


func _build_pulse_blade() -> void:
	## 脉冲切割刃：握把 + 护手 + 扁平长刃 + 青色刃边 + 发射环
	var root := weapon_model
	var metal := _weapon_material(Color(0.58, 0.64, 0.68), 0.0, 0.7, 0.3)
	var grip := _weapon_material(Color(0.07, 0.09, 0.11), 0.0, 0.1, 0.9)
	var glow := _weapon_glow(Color(0.35, 0.9, 1.0), 2.8)
	var amber := _weapon_glow(Color(1.0, 0.78, 0.3), 2.0)
	_wbox(root, Vector3(0.10, 0.13, 0.28), Vector3(0, 0, -0.12), grip, "BladeGrip")
	_wbox(root, Vector3(0.40, 0.07, 0.08), Vector3(0, 0, -0.28), metal, "BladeGuard")
	_wbox(root, Vector3(0.13, 0.035, 1.15), Vector3(0, 0, -0.86), metal, "PulseBladeBlade")
	_wbox(root, Vector3(0.055, 0.012, 1.02), Vector3(0, 0.026, -0.87), glow, "PulseBladeEdge")
	_wbox(root, Vector3(0.055, 0.012, 1.02), Vector3(0, -0.026, -0.87), glow, "PulseBladeEdge2")
	tip_node = _wbox(root, Vector3(0.09, 0.035, 0.16), Vector3(0, 0, -1.49), glow, "PulseBladeTip")
	var ring := _wtorus(root, 0.075, 0.10, Vector3(0, 0, -0.34), amber, "BladeEmitter", Vector3(deg_to_rad(90), 0, 0))
	_weapon_spin_nodes.append(ring)
	ring.set_meta("spin_speed", 2.4)
	_wbox(root, Vector3(0.24, 0.035, 0.03), Vector3(0, 0, -0.40), amber, "BladeEmitterFin")


func _build_overload_spear() -> void:
	## 高压电矛：长杆 + 后置电容 + 三道发光线圈 + 细长矛头
	var root := weapon_model
	var dark := _weapon_material(Color(0.14, 0.17, 0.20), 0.0, 0.55, 0.4)
	var metal := _weapon_material(Color(0.62, 0.7, 0.74), 0.0, 0.7, 0.3)
	var grip := _weapon_material(Color(0.07, 0.09, 0.11), 0.0, 0.1, 0.9)
	var glow := _weapon_glow(Color(0.55, 0.9, 1.0), 3.0)
	_wcyl(root, 0.035, 1.60, Vector3(0, 0, -0.86), dark, "SpearShaft", Vector3(deg_to_rad(-90), 0, 0))
	_wcyl(root, 0.055, 0.30, Vector3(0, 0, -0.16), grip, "SpearGrip", Vector3(deg_to_rad(-90), 0, 0))
	_wbox(root, Vector3(0.13, 0.13, 0.20), Vector3(0, 0, 0.04), metal, "SpearCapacitor")
	_wbox(root, Vector3(0.05, 0.05, 0.06), Vector3(0, 0, 0.16), glow, "SpearCapacitorTip")
	_wcone(root, 0.012, 0.095, 0.34, Vector3(0, 0, -1.83), metal, "SpearHead", Vector3(deg_to_rad(-90), 0, 0))
	tip_node = _wsphere(root, 0.04, Vector3(0, 0, -2.01), glow, "SpearTip")
	for i in 3:
		var ring := _wtorus(root, 0.062, 0.09, Vector3(0, 0, -0.55 - float(i) * 0.35), glow, "SpearCoil%d" % i, Vector3(deg_to_rad(90), 0, 0))
		_weapon_spin_nodes.append(ring)
		ring.set_meta("spin_speed", 3.0 + float(i) * 0.6)
	_wbox(root, Vector3(0.22, 0.025, 0.03), Vector3(0, 0, -1.66), glow, "SpearCollar")


func _build_purify_hammer() -> void:
	## 净化重锤：长柄 + 方重锤头 + 贯穿能量核心 + 警示灯
	var root := weapon_model
	var dark := _weapon_material(Color(0.13, 0.16, 0.19), 0.0, 0.55, 0.45)
	var metal := _weapon_material(Color(0.5, 0.56, 0.6), 0.0, 0.65, 0.35)
	var grip := _weapon_material(Color(0.07, 0.09, 0.11), 0.0, 0.1, 0.9)
	var glow := _weapon_glow(Color(1.0, 0.7, 0.25), 2.8)
	var cyan := _weapon_glow(Color(0.35, 0.85, 1.0), 2.0)
	_wcyl(root, 0.045, 1.15, Vector3(0, 0, -0.62), dark, "HammerShaft", Vector3(deg_to_rad(-90), 0, 0))
	_wbox(root, Vector3(0.10, 0.12, 0.28), Vector3(0, 0, -0.12), grip, "HammerGrip")
	_wbox(root, Vector3(0.56, 0.42, 0.30), Vector3(0, 0, -1.24), metal, "HammerHead")
	_wbox(root, Vector3(0.48, 0.34, 0.05), Vector3(0, 0, -1.41), dark, "HammerFace")
	_wcyl(root, 0.10, 0.62, Vector3(0, 0, -1.24), glow, "HammerCore", Vector3(0, 0, deg_to_rad(90)))
	_wbox(root, Vector3(0.62, 0.06, 0.34), Vector3(0, 0.25, -1.24), dark, "HammerTopFin")
	_wbox(root, Vector3(0.62, 0.06, 0.34), Vector3(0, -0.25, -1.24), dark, "HammerBottomFin")
	tip_node = _wbox(root, Vector3(0.30, 0.08, 0.04), Vector3(0, 0, -1.44), glow, "HammerTip")
	_wbox(root, Vector3(0.05, 0.05, 0.16), Vector3(-0.30, 0.16, -1.24), cyan, "HammerLightL")
	_wbox(root, Vector3(0.05, 0.05, 0.16), Vector3(0.30, 0.16, -1.24), cyan, "HammerLightR")
	var ring := _wtorus(root, 0.06, 0.085, Vector3(0, 0, -0.96), glow, "HammerRing", Vector3(deg_to_rad(90), 0, 0))
	_weapon_spin_nodes.append(ring)
	ring.set_meta("spin_speed", 1.8)


func _update_weapon_animation(delta: float) -> void:
	_weapon_anim_t += delta
	for m in _weapon_glow_mats:
		if is_instance_valid(m):
			var base: float = float(m.get_meta("base_emission", 2.4))
			m.emission_energy_multiplier = base * (0.85 + 0.20 * sin(_weapon_anim_t * 4.0))
	for n in _weapon_spin_nodes:
		if is_instance_valid(n):
			n.rotate_z(delta * float(n.get_meta("spin_speed", 2.0)))


# =====================================================================
# 主循环
# =====================================================================

func _physics_process(delta: float) -> void:
	_sync_mouse_mode()
	# 锁定目标失效（死亡 / 被移除）自动解除
	if locked_target != null and (not is_instance_valid(locked_target) or locked_target.get("dead") == true):
		_clear_lock()
	if _dead:
		AudioManager.stop_footstep_loop()
		_stop_dash_sfx()
		return

	attack_cd = max(0.0, attack_cd - delta)
	dash_cd = max(0.0, dash_cd - delta)
	invincible_timer = max(0.0, invincible_timer - delta)
	_water_tip_cd = max(0.0, _water_tip_cd - delta)
	skill_cd.tick(delta)
	GameState.skill_cd_remaining = skill_cd.remaining
	GameState.skill_cd_total = skill_cd.total
	_update_weapon_animation(delta)

	if _flash_timer > 0.0:
		_flash_timer -= delta
		visual.scale = Vector3.ONE * (BODY_SCALE * 1.12) if _flash_timer > 0.0 else Vector3.ONE * BODY_SCALE
	else:
		visual.scale = Vector3.ONE * BODY_SCALE

	_update_camera(delta)
	_bob_t += delta
	_update_prompt()

	if GameState.ui_blocked or GameState.game_over or GameState.victory:
		AudioManager.stop_footstep_loop()
		_stop_dash_sfx(0.06)
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_gravity(delta)
		move_and_slide()
		return

	GameState.regen_energy(6.0 * delta)

	# ---- 输入（WASD 相对相机朝向：W 始终朝相机前方）----
	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var cam_forward := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var cam_right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
	var dir := cam_right * input_vec.x + cam_forward * (-input_vec.y)
	if dir.length() > 0.1:
		dir = dir.normalized()

	# 武器切换：1–4 选槽位，Q 快速切换
	if Input.is_action_just_pressed("weapon_quick"):
		GameState.quick_switch_weapon()
	for slot in range(1, 5):
		var action := "weapon_%d" % slot
		if InputMap.has_action(action) and Input.is_action_just_pressed(action):
			GameState.select_weapon_slot(slot)

	if Input.is_action_just_pressed("dodge"):
		_try_dash(dir)
	if Input.is_action_just_pressed("attack") and attack_cd <= 0.0:
		_start_attack()
	if Input.is_action_just_pressed("skill"):
		_try_skill()
	if Input.is_action_just_pressed("interact"):
		_try_interact()

	# ---- 移动 ----
	if dash_timer > 0.0:
		dash_timer -= delta
		var dash_cfg: Dictionary = GameState.combat_cfg().get("dash", {})
		var dash_speed: float = float(dash_cfg.get("distance", 4.0)) / DASH_TIME
		velocity.x = dash_dir.x * dash_speed
		velocity.z = dash_dir.z * dash_speed
	else:
		velocity.x = dir.x * MOVE_SPEED
		velocity.z = dir.z * MOVE_SPEED
	_apply_gravity(delta)
	move_and_slide()
	_enforce_land()

	# 脚步循环：移动 / 冲刺时循环，停下即停（Kenney CC0 音效包 movement 包）
	if dir.length() > 0.1 or dash_timer > 0.0:
		AudioManager.start_footstep_loop()
	else:
		AudioManager.stop_footstep_loop()

	if dir.length() > 0.1:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-dir.x, -dir.z), 14.0 * delta)
	else:
		# 待机时人物朝向跟随视角（面向相机前方），鼠标转动视角时人物跟着转
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-cam_forward.x, -cam_forward.z), 6.0 * delta)

	# ---- 挥击窗口 ----
	if swing_timer > 0.0:
		swing_timer -= delta
		hitbox.set_active(true)
		_process_hits()
		_try_parry_projectiles()
		var t: float = 1.0 - clampf(swing_timer / swing_window, 0.0, 1.0)
		weapon_pivot.rotation.y = lerp_angle(deg_to_rad(55.0), deg_to_rad(-75.0), t)
	else:
		hitbox.set_active(false)
		# 待机 55°：工具斜持在身前不朝正前方伸，贴墙时刃尖也不会戳进建筑（挥击起手同为 55°，衔接自然）
		weapon_pivot.rotation.y = lerp_angle(weapon_pivot.rotation.y, deg_to_rad(55.0), 12.0 * delta)


func _enforce_land() -> void:
	## 只有在陆地上才能站人：万一因冲刺速度 / 碰撞缝隙落到海面格（level.is_walkable 为假），
	## 立刻拉回上一帧的安全落点、清零速度，并给一次水花 + 提示（岸线围墙之外的第二道保险）。
	var lvl: Node = get_parent()
	if lvl == null or not lvl.has_method("is_walkable"):
		return
	if bool(lvl.is_walkable(global_position.x, global_position.z)):
		if is_on_floor() or global_position.y <= 0.12:
			_last_safe_pos = global_position
		return
	global_position = _last_safe_pos
	velocity = Vector3.ZERO
	if dash_timer > 0.0:
		dash_timer = 0.0
		_stop_dash_sfx(0.05)
	if _water_tip_cd <= 0.0:
		_water_tip_cd = 1.6
		GameState.toast("前方是海面，机甲不能涉水通行")
		_spawn_water_splash(global_position)
		AudioManager.play_sfx_global("boss_rumble", -10.0, 1.45)


func _spawn_water_splash(pos: Vector3) -> void:
	## 岸边 / 海面的水花圈（纯视觉，短暂扩散后消失）
	var parent: Node = get_parent()
	if parent == null:
		return
	var fx := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.55
	mesh.bottom_radius = 0.55
	mesh.height = 0.04
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.78, 0.93, 1.0, 0.55)
	mesh.material = mat
	fx.mesh = mesh
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(fx)
	fx.global_position = Vector3(pos.x, -0.27, pos.z)
	var tw := fx.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.5)
	tw.tween_property(fx, "scale", Vector3(2.8, 1.0, 2.8), 0.5)
	tw.chain().tween_callback(fx.queue_free)


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta


func add_camera_shake(amount: float) -> void:
	_camera_trauma = clampf(_camera_trauma + amount, 0.0, 1.0)


func _update_camera(delta: float) -> void:
	# 鼠标轨道相机：以玩家（脚上 1.2m）为焦点，按 yaw / pitch 绕球面；射线防穿墙
	var focus := global_position + Vector3(0.0, 1.2 * BODY_SCALE, 0.0)
	var dir := Vector3(
		sin(cam_yaw) * cos(cam_pitch),
		sin(cam_pitch),
		cos(cam_yaw) * cos(cam_pitch))
	var want_dist: float = _ray_cam_dist(focus, dir, cam_dist)
	# 遮挡时快速拉近，遮挡解除后缓慢回弹
	var rate: float = 20.0 if want_dist < _cam_cur_dist else 4.0
	_cam_cur_dist = lerpf(_cam_cur_dist, want_dist, 1.0 - exp(-rate * delta))
	var target := focus + dir * _cam_cur_dist
	var k: float = 1.0 - exp(-7.0 * delta)
	camera.global_position = camera.global_position.lerp(target, k)
	camera.look_at(focus, Vector3.UP)
	_camera_trauma = maxf(0.0, _camera_trauma - delta * 2.4)
	if _camera_trauma > 0.001:
		var s: float = _camera_trauma * _camera_trauma
		camera.global_position += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * (0.5 * s)
		camera.rotate_object_local(Vector3.FORWARD, randf_range(-1.0, 1.0) * 0.04 * s)


## 防穿墙：从焦点沿相机方向打一条射线（只撞世界层 1），命中则返回墙前距离
func _ray_cam_dist(focus: Vector3, dir: Vector3, want: float) -> float:
	var space := get_world_3d().direct_space_state
	if space == null:
		return want
	var q := PhysicsRayQueryParameters3D.create(focus, focus + dir * want, 1)
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return want
	var d: float = focus.distance_to(hit.position) - CAM_WALL_MARGIN
	return clampf(d, CAM_MIN_DIST, want)


## 鼠标操控：移动转视角；左键攻击（未捕获时点击重新捕获）；右键锁敌 / 解除
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var mm: InputEventMouseMotion = event
		cam_yaw -= mm.relative.x * MOUSE_SENS
		cam_pitch = clampf(cam_pitch + mm.relative.y * MOUSE_SENS, CAM_PITCH_MIN, CAM_PITCH_MAX)
	elif event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event
		var blocked: bool = GameState.ui_blocked or GameState.game_over or GameState.victory or _dead
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if _mouse_captured:
				# 左键攻击（与 J 等价）
				if not blocked and attack_cd <= 0.0:
					_start_attack()
			elif not blocked:
				# 点击窗口重新捕获鼠标（UI 关闭 / 失焦后）
				_sync_mouse_mode()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and _mouse_captured and not blocked:
			_toggle_lock()


## 右键锁敌：未锁定 → 锁定附近最近目标；已锁定 → 解除
func _toggle_lock() -> void:
	if locked_target != null and is_instance_valid(locked_target) and locked_target.get("dead") != true:
		_clear_lock()
		GameState.toast("已解除锁定")
		return
	var t: Node3D = _nearest_damageable(LOCK_RANGE)
	if t == null:
		GameState.toast("附近没有可锁定的目标")
		return
	_set_lock(t)


func _set_lock(t: Node3D) -> void:
	_clear_lock()
	locked_target = t
	_lock_marker = _make_lock_marker()
	var y := 3.8 if String(t.get("enemy_id")) == "nest_boss" else 2.3
	_lock_marker.position = Vector3(0.0, y, 0.0)
	t.add_child(_lock_marker)
	GameState.toast("已锁定目标（右键解除）")


func _clear_lock() -> void:
	if _lock_marker != null and is_instance_valid(_lock_marker):
		_lock_marker.queue_free()
	_lock_marker = null
	locked_target = null


## 锁定标记：目标头顶的红色光环（圆环，俯视不挡目标）
func _make_lock_marker() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = "LockMarker"
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.55
	mesh.outer_radius = 0.74
	mesh.rings = 24
	mesh.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.32, 0.28)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.28, 0.22)
	mat.emission_energy_multiplier = 2.6
	mesh.material = mat
	m.mesh = mesh
	return m


## 鼠标模式：可操作时捕获（鼠标转动视角），UI 弹窗 / 结算 / 死亡时释放以便点击按钮
func _sync_mouse_mode() -> void:
	var want: bool = not (GameState.ui_blocked or GameState.game_over or GameState.victory or _dead)
	if want == _mouse_captured:
		return
	_mouse_captured = want
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if want else Input.MOUSE_MODE_VISIBLE


# =====================================================================
# 攻击
# =====================================================================

func _start_attack() -> void:
	attack_cd = attack_cooldown
	swing_timer = swing_window
	hit_set.clear()
	arc_done = false
	_play_swing_sfx()
	if animator != null:
		animator.play_swing_arc(GameState.active_weapon)
	# 自动面向：优先右键锁定的目标，否则最近的敌人，手感更稳
	var aim: Node3D = null
	if locked_target != null and is_instance_valid(locked_target) and locked_target.get("dead") != true:
		aim = locked_target
	else:
		aim = _nearest_damageable(5.0)
	if aim != null:
		var to := aim.global_position - global_position
		to.y = 0.0
		if to.length() > 0.05:
			visual.rotation.y = atan2(-to.x, -to.z)


## 挥击音（attack 包 blade_swing）：按当前武器调音高 —— 重锤低沉、电矛清脆
func _play_swing_sfx() -> void:
	var pitch: float = 1.0
	var vol: float = -4.0
	match GameState.active_weapon:
		"pulse_blade":
			pitch = 1.18
			vol = -3.0
		"overload_spear":
			pitch = 1.35
		"purify_hammer":
			pitch = 0.78
			vol = -1.0
	AudioManager.play_sfx_global("blade_swing", vol, pitch)


func _try_parry_projectiles() -> void:
	## 挥击窗口内，落入前方判定范围的敌方弹幕会被弹反回射手
	if swing_timer <= 0.0 or hitbox == null or hitbox_shape == null:
		return
	var center: Vector3 = hitbox.global_position
	var reach: float = hitbox_shape.radius + 0.7
	for proj in get_tree().get_nodes_in_group("enemy_projectiles"):
		if not is_instance_valid(proj):
			continue
		if proj.global_position.distance_to(center) > reach:
			continue
		if proj.has_method("deflect") and proj.deflect(self):
			parry_count += 1
			HitFeedback.parry(proj.global_position, GameState.active_weapon, self)


func _process_hits() -> void:
	for area in hitbox.get_targets():
		if not (area is Area3D) or not area.has_method("apply_hit"):
			continue
		if hit_set.has(area):
			continue
		var target: Node = area.get("target")
		if target == null or not is_instance_valid(target):
			continue
		if target.get("dead") == true:
			continue
		hit_set[area] = true
		var combat: Dictionary = GameState.combat_cfg()
		var res: Dictionary = DamageCalculator.player_attack(
			GameState.stat_attack, damage_multiplier, combat, GameState.rng.randf(), GameState.rng.randf())
		if res.get("hit", false):
			area.apply_hit(int(res.damage), bool(res.crit), self)
			HitFeedback.play(target, int(res.damage), bool(res.crit), self, GameState.active_weapon)
			_try_arc_aoe(target, int(res.damage))
		else:
			FloatingText.spawn(get_parent(), target.global_position + Vector3(0, 2.1, 0), "MISS", Color(0.78, 0.84, 0.9), 36)


func _try_arc_aoe(primary: Node, base_damage: int) -> void:
	if arc_done or not GameState.has_trait("arc_aoe"):
		return
	arc_done = true
	var params: Dictionary = GameState.active_weapon_params()
	var radius: float = float(params.get("arc_radius", 2.5))
	var ratio: float = float(params.get("arc_damage_ratio", 0.3))
	for node in get_tree().get_nodes_in_group("damageable"):
		if node == primary or not is_instance_valid(node):
			continue
		if node.get("dead") == true:
			continue
		if node.global_position.distance_to(primary.global_position) <= radius:
			var arc_dmg: int = max(1, int(round(float(base_damage) * ratio)))
			if node.has_method("take_damage"):
				node.take_damage(arc_dmg, false, self)
				HitFeedback.play(node, arc_dmg, false, self, "arc_aoe")


func _try_skill() -> void:
	if not skill_cd.is_ready():
		GameState.toast("净化脉冲冷却中")
		return
	var combat: Dictionary = GameState.combat_cfg()
	var skill: Dictionary = combat.get("skill", {})
	var cost: float = float(skill.get("energy_cost", 30.0))
	if not GameState.consume_energy(cost):
		GameState.toast("能量不足")
		return
	var cd: float = float(skill.get("cooldown", 5.0))
	skill_cd.start(cd)
	_spawn_pulse_ring()
	AudioManager.play_sfx_global("skill_purge")
	for node in get_tree().get_nodes_in_group("damageable"):
		if not is_instance_valid(node) or node.get("dead") == true:
			continue
		if node.global_position.distance_to(global_position) > skill_radius:
			continue
		var res: Dictionary = DamageCalculator.player_attack(
			GameState.stat_attack, float(skill.get("multiplier", 1.5)), combat,
			GameState.rng.randf(), GameState.rng.randf())
		if res.get("hit", false):
			node.take_damage(int(res.damage), bool(res.crit), self)
			HitFeedback.play(node, int(res.damage), bool(res.crit), self, "purify_pulse")
		else:
			FloatingText.spawn(get_parent(), node.global_position + Vector3(0, 2.1, 0), "MISS", Color(0.78, 0.84, 0.9), 36)


func _spawn_pulse_ring() -> void:
	var ring := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = skill_radius
	mesh.bottom_radius = skill_radius
	mesh.height = 0.08
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.3, 0.9, 1.0, 0.45)
	mesh.material = mat
	ring.mesh = mesh
	ring.position = global_position + Vector3(0, 0.12, 0)
	get_parent().add_child(ring)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(1.05, 1.0, 1.05), 0.35)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(ring.queue_free)


func _try_dash(dir: Vector3) -> void:
	if dash_cd > 0.0:
		return
	var dash_cfg: Dictionary = GameState.combat_cfg().get("dash", {})
	var cost: float = float(dash_cfg.get("energy_cost", 20.0))
	if not GameState.consume_energy(cost):
		return
	var cd: float = float(dash_cfg.get("cooldown", 1.5))
	if GameState.has_trait("dash_cd_reduce"):
		cd *= 0.7
	dash_cd = cd
	dash_timer = DASH_TIME
	if dir.length() > 0.1:
		dash_dir = dir
	else:
		dash_dir = -visual.global_transform.basis.z
		dash_dir.y = 0.0
		dash_dir = dash_dir.normalized()
	_play_dash_sfx()


## 冲刺推进器音：thruster 素材本身是 5 秒的持续喷射声，只在冲刺段（DASH_TIME≈0.18s）内播放，
## 冲刺结束立刻用 0.15 秒淡出收尾，避免冲完了还在响。
func _play_dash_sfx() -> void:
	_stop_dash_sfx()
	var p: AudioStreamPlayer = AudioManager.play_sfx_global("thruster", -3.0, randf_range(1.0, 1.08))
	if p == null:
		return
	_dash_sfx = p
	var tw: Tween = p.create_tween()
	tw.tween_interval(DASH_TIME)
	tw.tween_property(p, "volume_db", -45.0, 0.15)
	tw.tween_callback(_on_dash_sfx_done.bind(p))


func _on_dash_sfx_done(p: AudioStreamPlayer) -> void:
	if _dash_sfx == p:
		_dash_sfx = null
	if is_instance_valid(p):
		p.queue_free()


## 立即（或短暂淡出）停掉冲刺推进器音：再次冲刺 / 死亡 / 弹窗 / 切区域时调用
func _stop_dash_sfx(fade: float = 0.0) -> void:
	if _dash_sfx == null or not is_instance_valid(_dash_sfx):
		_dash_sfx = null
		return
	var p: AudioStreamPlayer = _dash_sfx
	_dash_sfx = null
	if fade <= 0.0:
		p.stop()
		p.queue_free()
		return
	var tw: Tween = p.create_tween()
	tw.tween_property(p, "volume_db", -45.0, fade)
	tw.tween_callback(p.queue_free)


# =====================================================================
# 受击
# =====================================================================

func receive_attack(enemy_attack_value: float, damage_type: String = "physical") -> void:
	if _dead or invincible_timer > 0.0 or GameState.game_over or GameState.victory:
		return
	var inv: float = float(GameState.combat_cfg().get("invincible_time", 0.4))
	invincible_timer = inv
	_flash_timer = 0.12
	var resistance: float = float(GameState.stat_resistances.get(damage_type, 0.0))
	var dmg: int = DamageCalculator.enemy_attack(enemy_attack_value, resistance)
	GameState.damage_player(dmg)
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 2.0, 0), "-%d" % dmg, Color(1.0, 0.36, 0.3), 50)
	AudioManager.play_sfx_global("hit_helmet", -2.0, randf_range(0.95, 1.05))


# =====================================================================
# 交互
# =====================================================================

func _nearest_interactable(max_dist: float = 2.8) -> Node:
	var best: Node = null
	var best_d: float = 9999.0
	for n in get_tree().get_nodes_in_group("interactables"):
		if not is_instance_valid(n) or not n.has_method("interact"):
			continue
		var radius: float = float(n.get("radius")) if n.get("radius") != null else max_dist
		var d: float = n.global_position.distance_to(global_position)
		if d <= min(radius, max_dist) and d < best_d:
			best_d = d
			best = n
	return best


func _update_prompt() -> void:
	if GameState.ui_blocked or GameState.game_over or GameState.victory:
		GameState.prompt_text = ""
		return
	var n := _nearest_interactable()
	if n != null:
		GameState.prompt_text = String(n.get_prompt())
		return
	# 未解锁的区域门提示
	for gate in get_tree().get_nodes_in_group("gates"):
		if not is_instance_valid(gate) or bool(gate.get("opened")):
			continue
		var d: float = Vector2(gate.global_position.x - global_position.x, gate.global_position.z - global_position.z).length()
		if d <= 4.5:
			GameState.prompt_text = String(gate.get_locked_hint())
			return
	GameState.prompt_text = ""


func _try_interact() -> void:
	var n := _nearest_interactable()
	if n != null:
		n.interact(self)


func _nearest_damageable(max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = max_dist
	for node in get_tree().get_nodes_in_group("damageable"):
		if not is_instance_valid(node) or node.get("dead") == true:
			continue
		var d: float = node.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = node
	return best
