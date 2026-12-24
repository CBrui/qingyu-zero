extends Node3D
class_name Projectile
## 怪② 的酸液投射物（技术文档 2.3）

var target: Node3D = null
var velocity: Vector3 = Vector3.ZERO
var damage: float = 10.0
var damage_type: String = "acid"
var life: float = 4.0
var speed: float = 8.0


func _ready() -> void:
	# 与角色同比例（1.0：1.75m 人类尺度）
	scale = Vector3.ONE * 1.0
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.26
	mesh.height = 0.52
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.9, 0.35)
	mat.emission_enabled = true
	mat.emission = Color(0.5, 0.95, 0.3)
	mat.emission_energy_multiplier = 2.6
	mesh.material = mat
	mi.mesh = mesh
	add_child(mi)


func setup(p_target: Node3D, p_speed: float, p_damage: float, p_type: String = "acid") -> void:
	target = p_target
	speed = p_speed
	damage = p_damage
	damage_type = p_type
	if target != null and is_instance_valid(target):
		var aim: Vector3 = (target.global_position + Vector3(0, 1.0, 0)) - global_position
		velocity = aim.normalized() * speed


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	global_position += velocity * delta
	if target != null and is_instance_valid(target):
		if global_position.distance_to(target.global_position + Vector3(0, 1.0, 0)) <= 0.95:
			if target.has_method("receive_attack"):
				target.receive_attack(damage, damage_type)
			queue_free()
