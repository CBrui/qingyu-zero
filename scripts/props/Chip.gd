extends Node3D
class_name EnergyChip
## 能量芯片（经验掉落）：靠近吸附，拾取后 add_exp（技术文档 2.5）

var value: int = 15
var _mi: MeshInstance3D
var _t: float = 0.0
var _collected: bool = false


func setup(exp_value: int) -> void:
	value = exp_value


func _ready() -> void:
	add_to_group("pickups")
	# 与角色同比例（×1.5）
	scale = Vector3.ONE * 1.5
	_mi = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.26, 0.26, 0.26)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.8, 0.25)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.2)
	mat.emission_energy_multiplier = 2.8
	mesh.material = mat
	_mi.mesh = mesh
	_mi.rotation = Vector3(deg_to_rad(45), deg_to_rad(45), 0)
	_mi.position = Vector3(0, 0.45, 0)
	add_child(_mi)


func _physics_process(delta: float) -> void:
	if _collected:
		return
	_t += delta
	_mi.rotation.y += delta * 2.6
	_mi.position.y = 0.45 + sin(_t * 3.0) * 0.1
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var d: float = global_position.distance_to(player.global_position)
	if d < 5.0:
		var target: Vector3 = player.global_position + Vector3(0, 1.4, 0)
		global_position = global_position.lerp(target, clampf(delta * 9.0, 0.0, 1.0))
	if d < 1.3:
		_collect()


func _collect() -> void:
	if _collected:
		return
	_collected = true
	AudioManager.play_sfx_global("pickup_chip")
	GameState.add_exp(value)
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 1.6, 0), "+%d 经验" % value, Color(1.0, 0.85, 0.35), 34)
	queue_free()
