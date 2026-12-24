extends StaticBody3D
class_name RegionGate
## 区域门（技术文档 2.7）：前置区域已净化 → 自动开启；穿过后切换到下一区域。
##
## 外观：两侧金属立柱 + 中间半透明能量场（着色器动画）：
##   · 锁定：橙红能量场 + 红色灯条，玩家被挡在门外；
##   · 开启：能量场收起，立柱灯条转青色，靠近 3m 内自动进入下一区域。

const FIELD_SHADER := "res://assets/shaders/gate_field.gdshader"

const COLOR_LOCKED := Color(0.95, 0.3, 0.2)
const COLOR_OPENED := Color(0.3, 0.95, 0.75)

var target_region: String = ""
var gate_size: Vector3 = Vector3(6.0, 4.4, 0.8)
var opened: bool = false
var _mesh: MeshInstance3D
var _shape: CollisionShape3D
var _mat: ShaderMaterial
var _label: Label3D
var _strip_mat: StandardMaterial3D
var _cooldown: float = 0.0


func setup(target: String, size: Vector3 = Vector3(6.0, 4.4, 0.8)) -> void:
	target_region = target
	gate_size = size


func _ready() -> void:
	add_to_group("gates")
	collision_layer = 1
	collision_mask = 0
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = gate_size
	_shape.shape = box
	_shape.position = Vector3(0, gate_size.y * 0.5, 0)
	add_child(_shape)

	# 两侧立柱（深色金属）+ 发光灯条（前后各一条，相机从 +Z 看过来，正面那条最显眼）
	var pillar_w := 0.6
	var pillar_h := gate_size.y + 0.5
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.13, 0.17, 0.21)
	pillar_mat.metallic = 0.55
	pillar_mat.roughness = 0.45
	_strip_mat = StandardMaterial3D.new()
	_strip_mat.albedo_color = COLOR_LOCKED
	_strip_mat.emission_enabled = true
	_strip_mat.emission = COLOR_LOCKED
	_strip_mat.emission_energy_multiplier = 2.2
	for side in [-1.0, 1.0]:
		var px: float = side * (gate_size.x * 0.5 - pillar_w * 0.5)
		var pillar := MeshInstance3D.new()
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(pillar_w, pillar_h, gate_size.z + 0.25)
		pmesh.material = pillar_mat
		pillar.mesh = pmesh
		pillar.position = Vector3(px, pillar_h * 0.5, 0)
		add_child(pillar)
		for zs in [1.0, -1.0]:
			var strip := MeshInstance3D.new()
			var smesh := BoxMesh.new()
			smesh.size = Vector3(0.14, pillar_h * 0.82, 0.06)
			smesh.material = _strip_mat
			strip.mesh = smesh
			strip.position = Vector3(px, pillar_h * 0.5, zs * (gate_size.z * 0.5 + 0.16))
			add_child(strip)

	# 中间能量场（半透明叠加发光）
	_mesh = MeshInstance3D.new()
	_mesh.name = "EnergyField"
	var quad := QuadMesh.new()
	quad.size = Vector2(gate_size.x - pillar_w - 0.15, gate_size.y - 0.25)
	_mat = ShaderMaterial.new()
	_mat.shader = load(FIELD_SHADER)
	_mat.set_shader_parameter("field_color", Vector3(COLOR_LOCKED.r, COLOR_LOCKED.g, COLOR_LOCKED.b))
	quad.material = _mat
	_mesh.mesh = quad
	_mesh.position = Vector3(0, gate_size.y * 0.5, 0)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)

	_label = Label3D.new()
	_label.font = load("res://assets/ui/default_font.tres")
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 40
	_label.pixel_size = 0.0075
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.8)
	_label.position = Vector3(0, gate_size.y + 0.9, 0)
	add_child(_label)
	_refresh_visual()


func _refresh_visual() -> void:
	if _mat == null:
		return
	if opened:
		_mat.set_shader_parameter("field_color", Vector3(COLOR_OPENED.r, COLOR_OPENED.g, COLOR_OPENED.b))
		_strip_mat.albedo_color = COLOR_OPENED
		_strip_mat.emission = COLOR_OPENED
		_label.text = "通往「%s」" % GameState.region_name(target_region)
		_label.modulate = Color(0.55, 1.0, 0.85)
	else:
		_mat.set_shader_parameter("field_color", Vector3(COLOR_LOCKED.r, COLOR_LOCKED.g, COLOR_LOCKED.b))
		_strip_mat.albedo_color = COLOR_LOCKED
		_strip_mat.emission = COLOR_LOCKED
		_label.text = "区域门 · 完成左侧「区域目标」后开启"
		_label.modulate = Color(1.0, 0.6, 0.5)


func get_locked_hint() -> String:
	return "区域门未解锁：重启能源节点 + 击败所有怪物 + 拾取所有装备"


func _physics_process(delta: float) -> void:
	if target_region == "":
		return
	_cooldown = max(0.0, _cooldown - delta)
	var unlocked: bool = GameState.is_region_unlocked(target_region)
	if unlocked != opened:
		opened = unlocked
		if opened:
			AudioManager.play_sfx_global("pickup_chip")
		_refresh_visual()
		_shape.set_deferred("disabled", opened)
		_mesh.visible = not opened
		_label.visible = opened

	if not opened or _cooldown > 0.0:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var d := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length()
	if d <= 2.2:
		_cooldown = 1.5
		var main := get_tree().get_first_node_in_group("main")
		if main != null and main.has_method("go_to_region"):
			main.go_to_region(target_region, "start")
