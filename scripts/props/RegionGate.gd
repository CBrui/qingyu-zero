extends StaticBody3D
class_name RegionGate
## 区域门（技术文档 2.7）：前置区域已净化 → 自动开启；穿过后切换到下一区域

var target_region: String = ""
var gate_size: Vector3 = Vector3(6.0, 4.4, 0.8)
var opened: bool = false
var _mesh: MeshInstance3D
var _shape: CollisionShape3D
var _mat: StandardMaterial3D
var _label: Label3D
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

	_mesh = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = gate_size
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.75, 0.2, 0.18)
	_mat.emission_enabled = true
	_mat.emission = Color(0.9, 0.25, 0.2)
	_mat.emission_energy_multiplier = 0.9
	mesh.material = _mat
	_mesh.mesh = mesh
	_mesh.position = Vector3(0, gate_size.y * 0.5, 0)
	add_child(_mesh)

	_label = Label3D.new()
	_label.font = load("res://assets/ui/default_font.tres")
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 40
	_label.pixel_size = 0.0055
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.8)
	_label.position = Vector3(0, gate_size.y + 0.6, 0)
	add_child(_label)
	_refresh_visual()


func _refresh_visual() -> void:
	if _mat == null:
		return
	if opened:
		_mat.albedo_color = Color(0.2, 0.7, 0.55)
		_mat.emission = Color(0.3, 0.9, 0.7)
		_label.text = "通往「%s」" % GameState.region_name(target_region)
		_label.modulate = Color(0.55, 1.0, 0.85)
	else:
		_mat.albedo_color = Color(0.75, 0.2, 0.18)
		_mat.emission = Color(0.9, 0.25, 0.2)
		_label.text = "区域门 · 需净化「%s」" % LevelSystem.region_requires_text(target_region)
		_label.modulate = Color(1.0, 0.6, 0.5)


func get_locked_hint() -> String:
	return "区域门未解锁：需先净化「%s」" % LevelSystem.region_requires_text(target_region)


func _physics_process(delta: float) -> void:
	if target_region == "":
		return
	_cooldown = max(0.0, _cooldown - delta)
	var unlocked: bool = GameState.is_region_unlocked(target_region)
	if unlocked != opened:
		opened = unlocked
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
	if d <= 2.0:
		_cooldown = 1.5
		var main := get_tree().get_first_node_in_group("main")
		if main != null and main.has_method("go_to_region"):
			main.go_to_region(target_region, "start")
