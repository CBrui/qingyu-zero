extends Node3D
class_name EnergyNode
## Boss「污染母巢」的泄能节点：3 个全部击破后护盾破碎（技术文档 2.4）
## 可被玩家 Hitbox / AoE 命中：挂 Hurtbox(layer 8)，自身加入 damageable 组

signal destroyed(node: Node)

var max_hp: float = 60.0
var hp: float = 60.0
var defense: float = 0.0
var dead: bool = false
var hurt_radius: float = 1.25
var _visual: Node3D
var _core_mat: StandardMaterial3D
var _flash_timer: float = 0.0
var _t: float = 0.0


func setup(hp_value: float, def_value: float, radius: float = 1.25) -> void:
	max_hp = hp_value
	hp = hp_value
	defense = def_value
	hurt_radius = radius


func _ready() -> void:
	add_to_group("damageable")
	_visual = Node3D.new()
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
	sph.radius = hurt_radius
	cs.shape = sph
	cs.position = Vector3(0, 1.4, 0)
	hb.add_child(cs)
	add_child(hb)


func get_defense() -> float:
	return defense


func take_damage(amount: int, is_crit: bool = false, _source: Node = null) -> void:
	if dead:
		return
	hp -= float(amount)
	_flash_timer = 0.12
	var color := Color(1.0, 0.86, 0.25) if is_crit else Color(1.0, 0.9, 0.75)
	var text: String = str(amount) + ("!" if is_crit else "")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 3.0, 0), text, color, 46 if is_crit else 38)
	if hp <= 0.0:
		dead = true
		visible = false
		destroyed.emit(self)


func reset_node() -> void:
	dead = false
	hp = max_hp
	visible = true


func _process(delta: float) -> void:
	if dead:
		return
	_t += delta
	_visual.rotation.y += delta * 1.2
	_visual.position.y = sin(_t * 2.4) * 0.12
	if _flash_timer > 0.0:
		_flash_timer -= delta
		_visual.scale = Vector3.ONE * 1.15
		if _flash_timer <= 0.0:
			_visual.scale = Vector3.ONE
