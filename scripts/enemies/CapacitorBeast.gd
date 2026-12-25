extends EnemyBase
## 怪③ 过载电容兽（技术文档 2.3）
## CHARGE → WINDUP（红圈预警）→ SLAM（范围伤害）→ COOLDOWN；高血高防近战

var state: String = "CHASE"
var windup_left: float = 0.0
var cd_left: float = 0.0
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D


func _ready() -> void:
	hurt_radius = 1.15
	hurt_center_y = 1.05
	collision_radius = 0.9
	collision_height = 1.9
	collision_center_y = 0.95
	super._ready()
	_build_ring()


func _build_visual() -> void:
	super._build_visual()
	# 重型四足机体（暗红 + 过热的电容罐）
	_add_box(_visual, Vector3(1.5, 0.95, 1.9), Vector3(0, 1.0, 0), Color(0.36, 0.15, 0.12), 0.2)
	_add_box(_visual, Vector3(0.9, 0.55, 0.7), Vector3(0, 1.15, -1.1), Color(0.3, 0.12, 0.1), 0.2)
	_add_sphere(_visual, 0.13, Vector3(-0.25, 1.22, -1.44), Color(1.0, 0.3, 0.15), 3.0)
	_add_sphere(_visual, 0.13, Vector3(0.25, 1.22, -1.44), Color(1.0, 0.3, 0.15), 3.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(_visual, Vector3(0.32, 0.75, 0.32), Vector3(0.62 * sx, 0.37, 0.72 * sz), Color(0.24, 0.1, 0.08), 0.1)
	# 背部电容罐（泛红发热）
	for i in 3:
		_add_cylinder(_visual, 0.24, 0.72, Vector3(-0.42 + 0.42 * i, 1.75, 0.35), Color(1.0, 0.28, 0.18), 2.6)


func _build_ring() -> void:
	var slam_radius: float = float(params.get("slam_radius", 3.0))
	ring = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = slam_radius
	mesh.bottom_radius = slam_radius
	mesh.height = 0.06
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(1.0, 0.25, 0.15, 0.32)
	mesh.material = ring_mat
	ring.mesh = mesh
	ring.position = Vector3(0, 0.1, 0)
	ring.visible = false
	add_child(ring)


func _physics_process(delta: float) -> void:
	if not ai_active():
		return
	var d: float = dist_to_player()
	var dir: Vector3 = dir_to_player()
	var charge_range: float = aggro_range(float(params.get("charge_range", 8.0)))
	var slam_radius: float = float(params.get("slam_radius", 3.0))
	var windup_time: float = float(params.get("windup_time", 1.0))
	var cooldown: float = float(params.get("cooldown", 3.0))
	var slam_damage: float = float(params.get("slam_damage", attack))

	match state:
		"CHASE":
			if d <= charge_range and player != null:
				state = "WINDUP"
				windup_left = windup_time
				ring.visible = true
				ring_mat.albedo_color = Color(1.0, 0.25, 0.15, 0.32)
				move_horizontal(Vector3.ZERO, 0.0, delta)
				# 蓄力低吼（creature 包 creature_roar，压低音高）
				AudioManager.play_sfx_global("creature_roar", -4.0, 0.8)
			else:
				move_horizontal(dir, speed, delta)
				face(dir, delta)
		"WINDUP":
			windup_left -= delta
			face(dir, delta, 4.0)
			move_horizontal(Vector3.ZERO, 0.0, delta)
			var t: float = 1.0 - clampf(windup_left / max(0.01, windup_time), 0.0, 1.0)
			ring_mat.albedo_color = Color(1.0, 0.25, 0.15, 0.2 + 0.4 * t)
			if windup_left <= 0.0:
				ring.visible = false
				if player != null and d <= slam_radius:
					player.receive_attack(slam_damage, "physical")
				_spawn_slam_fx(slam_radius)
				# 重砸落地（impact 包 hit_heavy）
				AudioManager.play_sfx_global("hit_heavy", -1.0, 0.9)
				state = "COOLDOWN"
				cd_left = cooldown
		"COOLDOWN":
			cd_left -= delta
			move_horizontal(Vector3.ZERO, 0.0, delta)
			if cd_left <= 0.0:
				state = "CHASE"


func _spawn_slam_fx(slam_radius: float) -> void:
	var fx := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = slam_radius
	mesh.bottom_radius = slam_radius
	mesh.height = 0.1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.4, 0.2, 0.55)
	mesh.material = mat
	fx.mesh = mesh
	fx.position = global_position + Vector3(0, 0.15, 0)
	get_parent().add_child(fx)
	var tw := fx.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_property(fx, "scale", Vector3(1.1, 1.0, 1.1), 0.35)
	tw.chain().tween_callback(fx.queue_free)
