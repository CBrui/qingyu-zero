extends Node3D
class_name Projectile
## 怪② 的酸液投射物（技术文档 2.3）
## 可被玩家在挥击窗口内弹反：弹反后变为友方弹道，飞回射手并造成 1.5 倍伤害。

var target: Node3D = null
var shooter: Node3D = null
var player_ref: Node = null
var velocity: Vector3 = Vector3.ZERO
var damage: float = 10.0
var damage_type: String = "acid"
var life: float = 4.0
var speed: float = 8.0
var friendly: bool = false
var _mesh: MeshInstance3D
var _mat: StandardMaterial3D


func _ready() -> void:
	if not friendly:
		add_to_group("enemy_projectiles")
	# 与角色同比例（1.0：1.75m 人类尺度）
	scale = Vector3.ONE * 1.0
	_mesh = MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.26
	mesh.height = 0.52
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.55, 0.9, 0.35)
	_mat.emission_enabled = true
	_mat.emission = Color(0.5, 0.95, 0.3)
	_mat.emission_energy_multiplier = 2.6
	mesh.material = _mat
	_mesh.mesh = mesh
	add_child(_mesh)


func setup(p_target: Node3D, p_speed: float, p_damage: float, p_type: String = "acid") -> void:
	target = p_target
	speed = p_speed
	damage = p_damage
	damage_type = p_type
	_aim_at(target)


func _aim_at(t: Node3D) -> void:
	if t != null and is_instance_valid(t):
		var aim: Vector3 = (t.global_position + Vector3(0, 1.0, 0)) - global_position
		if aim.length() > 0.01:
			velocity = aim.normalized() * speed


func deflect(player: Node) -> bool:
	## 玩家挥击弹反：反弹回射手（或最近敌人），伤害 ×1.5
	if friendly:
		return false
	friendly = true
	player_ref = player
	remove_from_group("enemy_projectiles")
	damage = maxf(1.0, round(damage * 1.5))
	life = 2.5
	speed = maxf(speed * 1.25, 10.0)
	if shooter != null and is_instance_valid(shooter) and shooter.get("dead") != true:
		target = shooter
	elif not _retarget_nearest_enemy():
		target = null
	if target != null and target is Node3D:
		_aim_at(target)
	else:
		velocity = -velocity
	if _mat != null:
		_mat.albedo_color = Color(0.45, 0.92, 1.0)
		_mat.emission = Color(0.35, 0.9, 1.0)
		_mat.emission_energy_multiplier = 3.4
	return true


func _retarget_nearest_enemy() -> bool:
	var best: Node3D = null
	var best_d: float = INF
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.get("dead") == true:
			continue
		var d: float = global_position.distance_squared_to((e as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = e as Node3D
	target = best
	return best != null


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return

	if friendly:
		if target == null or not is_instance_valid(target) or target.get("dead") == true:
			if not _retarget_nearest_enemy():
				global_position += velocity * delta
				return
		var aim: Vector3 = (target.global_position + Vector3(0, 1.0, 0)) - global_position
		if aim.length() > 0.01:
			var desired: Vector3 = aim.normalized() * speed
			velocity = velocity.lerp(desired, clampf(delta * 10.0, 0.0, 1.0))
			if velocity.length() > 0.01:
				velocity = velocity.normalized() * speed
		global_position += velocity * delta
		if global_position.distance_to(target.global_position + Vector3(0, 1.0, 0)) <= 1.0:
			var dmg: int = max(1, int(round(damage)))
			if target.has_method("take_damage"):
				target.take_damage(dmg, false, player_ref)
			if player_ref != null and is_instance_valid(player_ref):
				HitFeedback.play(target, dmg, false, player_ref, "parry")
			queue_free()
		return

	global_position += velocity * delta
	if target != null and is_instance_valid(target):
		if global_position.distance_to(target.global_position + Vector3(0, 1.0, 0)) <= 0.95:
			if target.has_method("receive_attack"):
				target.receive_attack(damage, damage_type)
			queue_free()
