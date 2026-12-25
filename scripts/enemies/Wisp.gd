extends EnemyBase
## 怪② 污染浮游体（技术文档 2.3）
## 保持中距离 IDEAL_DISTANCE，定时发射投射物；玩家靠近则后撤

var hover_t: float = 0.0
var attack_cd: float = 1.0
var strafe_sign: float = 1.0


func _ready() -> void:
	hurt_radius = 0.85
	hurt_center_y = 1.55
	collision_radius = 0.45
	collision_height = 1.2
	collision_center_y = 1.0
	super._ready()
	strafe_sign = 1.0 if randf() > 0.5 else -1.0


func _build_visual() -> void:
	super._build_visual()
	# 半透明凝胶球体（浊紫）
	var gel := _add_sphere(_visual, 0.55, Vector3(0, 1.55, 0), Color(0.55, 0.35, 0.75), 0.6)
	var mat := gel.mesh.material as StandardMaterial3D
	mat.albedo_color = Color(0.55, 0.35, 0.75, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# 内嵌污染物
	_add_sphere(_visual, 0.22, Vector3(0.1, 1.5, -0.1), Color(0.25, 0.5, 0.2), 1.2)
	_add_sphere(_visual, 0.14, Vector3(-0.2, 1.65, 0.1), Color(0.35, 0.65, 0.25), 1.2)
	# 触须
	for i in 4:
		var ang: float = TAU * float(i) / 4.0
		_add_cylinder(_visual, 0.05, 0.55, Vector3(cos(ang) * 0.3, 1.05, sin(ang) * 0.3),
			Color(0.42, 0.28, 0.6), 0.4, Vector3(0.25 * cos(ang), 0, 0.25 * sin(ang)))


func _physics_process(delta: float) -> void:
	if not ai_active():
		return
	hover_t += delta
	_visual.position.y = sin(hover_t * 1.6) * 0.16
	attack_cd = max(0.0, attack_cd - delta)

	var d: float = dist_to_player()
	var dir: Vector3 = dir_to_player()
	var ideal: float = float(params.get("ideal_distance", 6.0))
	var retreat: float = float(params.get("retreat_distance", 3.5))
	var move := Vector3.ZERO
	var move_speed: float = speed
	if d < retreat:
		move = -dir
		move_speed = speed * 2.0
	elif d > ideal + 1.0:
		move = dir
	else:
		move = Vector3(-dir.z, 0.0, dir.x) * strafe_sign
		move_speed = speed * 1.4
	move_horizontal(move, move_speed, delta)
	face(dir, delta)

	if attack_cd <= 0.0 and player != null and d <= aggro_range(12.0):
		attack_cd = float(params.get("attack_interval", 2.5))
		_shoot()


func _shoot() -> void:
	AudioManager.play_sfx_global("slime_spit", -3.0, randf_range(0.95, 1.08))
	var proj := Projectile.new()
	get_parent().add_child(proj)
	proj.global_position = global_position + Vector3(0, 1.55, 0) + dir_to_player() * 0.7
	proj.shooter = self
	proj.setup(player, float(params.get("projectile_speed", 8.0)), float(params.get("projectile_damage", 10.0)), "acid")
