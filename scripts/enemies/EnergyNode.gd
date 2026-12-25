extends Node3D
class_name EnergyNode
## Boss「污染母巢」的泄能节点：3 个全部击破后护盾破碎（技术文档 2.4）
## 可被玩家 Hitbox / AoE 命中：挂 Hurtbox(layer 8)，自身加入 damageable 组

signal destroyed(node: Node)

## 与敌人 / 角色同比例（×1.5）
const MODEL_SCALE := 1.0

var max_hp: float = 60.0
var hp: float = 60.0
var dead: bool = false
var hurt_radius: float = 1.25
var _visual: Node3D
var _core_mat: StandardMaterial3D
var _flash_timer: float = 0.0
var _t: float = 0.0
var _hp_bar: Node3D
var _hp_fill: MeshInstance3D
var _body: StaticBody3D


func setup(hp_value: float, radius: float = 1.25) -> void:
	max_hp = hp_value
	hp = hp_value
	hurt_radius = radius
	_update_hp_bar()


func _ready() -> void:
	add_to_group("damageable")
	_visual = Node3D.new()
	_visual.scale = Vector3.ONE * MODEL_SCALE
	add_child(_visual)
	# 基座 + 发光核心
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.5
	base_mesh.bottom_radius = 0.7
	base_mesh.height = 0.5
	base_mesh.material = StandardMaterial3D.new()
	base_mesh.material.albedo_color = Color(0.2, 0.1, 0.22)
	base.mesh = base_mesh
	base.position = Vector3(0, 0.25, 0)
	_visual.add_child(base)

	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.55
	core_mesh.height = 1.1
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(1.0, 0.55, 0.2)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(1.0, 0.5, 0.15)
	_core_mat.emission_energy_multiplier = 3.0
	core_mesh.material = _core_mat
	core.mesh = core_mesh
	core.position = Vector3(0, 1.5, 0)
	_visual.add_child(core)

	# 受击盒
	var hb := Hurtbox.new()
	hb.target = self
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = hurt_radius * MODEL_SCALE
	cs.shape = sph
	cs.position = Vector3(0, 1.4 * MODEL_SCALE, 0)
	hb.add_child(cs)
	add_child(hb)

	_build_hp_bar()

	# 实体碰撞：节点基座（机甲不能穿过泄能节点；击破后关闭，重置后恢复）
	_body = StaticBody3D.new()
	_body.name = "NodeBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	var bcs := CollisionShape3D.new()
	var bcyl := CylinderShape3D.new()
	bcyl.radius = 0.65
	bcyl.height = 2.2
	bcs.shape = bcyl
	bcs.position = Vector3(0, 1.1, 0)
	_body.add_child(bcs)
	add_child(_body)


func _build_hp_bar() -> void:
	var bar_width := 1.1 * MODEL_SCALE
	_hp_bar = Node3D.new()
	_hp_bar.name = "HPBar"
	_hp_bar.position = Vector3(0, 2.9 * MODEL_SCALE, 0)
	add_child(_hp_bar)

	var bg := MeshInstance3D.new()
	var bg_mesh := BoxMesh.new()
	bg_mesh.size = Vector3(bar_width + 0.12, 0.18, 0.04)
	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.05, 0.04, 0.08)
	bg_mesh.material = bg_mat
	bg.mesh = bg_mesh
	_hp_bar.add_child(bg)

	_hp_fill = MeshInstance3D.new()
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(bar_width, 0.12, 0.06)
	var fill_mat := StandardMaterial3D.new()
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.albedo_color = Color(1.0, 0.62, 0.2)
	fill_mesh.material = fill_mat
	_hp_fill.mesh = fill_mesh
	_hp_fill.position = Vector3(0, 0, -0.03)
	_hp_bar.add_child(_hp_fill)
	_update_hp_bar()


func _update_hp_bar() -> void:
	if _hp_fill == null or max_hp <= 0.0:
		return
	var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
	_hp_fill.scale.x = maxf(ratio, 0.0001)
	_hp_fill.position.x = 1.1 * MODEL_SCALE * (1.0 - ratio) * 0.5


func get_hit_center() -> Vector3:
	return global_position + Vector3(0, 1.4 * MODEL_SCALE, 0)


func take_damage(amount: int, is_crit: bool = false, _source: Node = null) -> void:
	if dead:
		return
	hp -= float(amount)
	_update_hp_bar()
	_flash_timer = 0.12
	var color := Color(1.0, 0.86, 0.25) if is_crit else Color(1.0, 0.9, 0.75)
	var text: String = str(amount) + ("!" if is_crit else "")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 3.0, 0), text, color, 46 if is_crit else 38)
	if hp <= 0.0:
		dead = true
		visible = false
		if _body != null:
			_body.collision_layer = 0
		if _hp_bar != null:
			_hp_bar.visible = false
		destroyed.emit(self)


func reset_node() -> void:
	dead = false
	hp = max_hp
	visible = true
	if _body != null:
		_body.collision_layer = 1
	if _hp_bar != null:
		_hp_bar.visible = true
	_update_hp_bar()


func _process(delta: float) -> void:
	if dead:
		return
	_t += delta
	_visual.rotation.y += delta * 1.2
	_visual.position.y = sin(_t * 2.4) * 0.12
	if _hp_bar != null and _hp_bar.visible:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_hp_bar.look_at(cam.global_position)
	if _flash_timer > 0.0:
		_flash_timer -= delta
		_visual.scale = Vector3.ONE * (MODEL_SCALE * 1.15)
		if _flash_timer <= 0.0:
			_visual.scale = Vector3.ONE * MODEL_SCALE
