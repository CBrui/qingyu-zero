extends Node3D
class_name PowerNode
## 能源节点（清洁能源节点）：进入下一关的条件之一 —— 按 E 重启
## 未重启：橙红熄灭态；重启后：青色运转态（环旋转 + 灯光亮起）

signal restarted(node: Node)

const FONT_PATH := "res://assets/ui/default_font.tres"

var region_id: String = ""
var radius: float = 2.9
var is_on: bool = false
var _t: float = 0.0
var _core_mat: StandardMaterial3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _label: Label3D


func setup(rid: String) -> void:
	region_id = rid


func _ready() -> void:
	add_to_group("interactables")
	# 人类尺度（1.0）：基座约 1.8m 宽、总高约 3.7m
	scale = Vector3.ONE * 1.0
	is_on = GameState.is_node_restarted(region_id)

	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.18, 0.24, 0.3)

	# 基座
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 1.0
	bm.bottom_radius = 1.2
	bm.height = 0.32
	bm.material = dark
	base.mesh = bm
	base.position = Vector3(0, 0.16, 0)
	add_child(base)

	# 立柱
	var pillar := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.2
	pm.bottom_radius = 0.3
	pm.height = 2.3
	pm.material = dark
	pillar.mesh = pm
	pillar.position = Vector3(0, 1.45, 0)
	add_child(pillar)

	# 能量核心
	var core := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.5
	cm.height = 1.0
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(1.0, 0.45, 0.2)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(1.0, 0.45, 0.2)
	_core_mat.emission_energy_multiplier = 1.2
	cm.material = _core_mat
	core.mesh = cm
	core.position = Vector3(0, 3.05, 0)
	add_child(core)

	# 旋转能量环
	_ring = MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.78
	rm.outer_radius = 0.98
	rm.rings = 24
	rm.ring_segments = 8
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.35, 0.9, 1.0)
	rmat.emission_enabled = true
	rmat.emission = Color(0.3, 0.85, 1.0)
	rmat.emission_energy_multiplier = 2.0
	rm.material = rmat
	_ring.mesh = rm
	_ring.position = Vector3(0, 2.55, 0)
	_ring.rotation = Vector3(deg_to_rad(12), 0, deg_to_rad(10))
	add_child(_ring)

	# 点光源
	_light = OmniLight3D.new()
	_light.position = Vector3(0, 3.1, 0)
	_light.omni_range = 6.0
	_light.light_energy = 0.0
	add_child(_light)

	# 名牌
	_label = Label3D.new()
	_label.font = load(FONT_PATH)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 38
	_label.pixel_size = 0.0055
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.8)
	_label.position = Vector3(0, 4.0, 0)
	add_child(_label)

	# 实体碰撞：基座 + 立柱（半径 0.75m），玩家不能穿过能源节点
	var body := StaticBody3D.new()
	body.name = "NodeBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.75
	cyl.height = 2.6
	shape.shape = cyl
	shape.position = Vector3(0, 1.3, 0)
	body.add_child(shape)
	add_child(body)

	_apply_visual()


func _apply_visual() -> void:
	if _core_mat == null:
		return
	if is_on:
		_core_mat.albedo_color = Color(0.35, 0.95, 1.0)
		_core_mat.emission = Color(0.3, 0.9, 1.0)
		_core_mat.emission_energy_multiplier = 3.2
		_light.light_color = Color(0.4, 0.9, 1.0)
		_light.light_energy = 2.2
		_label.text = "能源节点 · 运行中"
		_label.modulate = Color(0.55, 0.95, 1.0)
		_ring.visible = true
	else:
		_core_mat.albedo_color = Color(1.0, 0.45, 0.2)
		_core_mat.emission = Color(1.0, 0.45, 0.2)
		_core_mat.emission_energy_multiplier = 1.2
		_light.light_color = Color(1.0, 0.5, 0.25)
		_light.light_energy = 0.8
		_label.text = "能源节点 · 待重启"
		_label.modulate = Color(1.0, 0.7, 0.5)
		_ring.visible = true


func get_prompt() -> String:
	if is_on:
		return ""
	return "按 E 重启能源节点"


func interact(_player: Node) -> void:
	if is_on:
		return
	is_on = true
	GameState.restart_energy_node(region_id)
	_apply_visual()
	AudioManager.play_sfx_global("powerup", -2.0)
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 2.9, 0), "能源节点已重启", Color(0.45, 0.95, 1.0), 38)
	GameState.toast("「%s」能源节点已重启" % GameState.region_name(region_id))
	restarted.emit(self)


func _process(delta: float) -> void:
	_t += delta
	if _ring != null:
		_ring.rotation.y += delta * (2.4 if is_on else 0.5)
	if _core_mat != null:
		_core_mat.emission_energy_multiplier = (3.2 if is_on else 1.2) + 0.35 * sin(_t * 3.0)
