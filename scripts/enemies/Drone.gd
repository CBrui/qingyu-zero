extends EnemyBase
## 怪① 漏电巡检无人机（技术文档 2.3）
## PATROL → CHASE → ATTACK；悬浮正弦浮动；高速低血近身电击

var state: String = "PATROL"
var hover_t: float = 0.0
var attack_cd: float = 0.0
var patrol_target: Vector3 = Vector3.ZERO
var _patrol_wait: float = 0.0


func _ready() -> void:
	hurt_radius = 0.85
	hurt_center_y = 1.55
	collision_radius = 0.4
	collision_height = 1.2
	collision_center_y = 1.0
	super._ready()
	patrol_target = _spawn_pos


func _build_visual() -> void:
	super._build_visual()
	# 机体（暗红 / 锈橙）
	_add_box(_visual, Vector3(0.62, 0.26, 0.62), Vector3(0, 1.55, 0), Color(0.42, 0.16, 0.12), 0.25)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_cylinder(_visual, 0.2, 0.05, Vector3(0.42 * sx, 1.74, 0.42 * sz), Color(0.35, 0.12, 0.1), 0.4)
			_add_box(_visual, Vector3(0.06, 0.06, 0.62), Vector3(0.42 * sx, 1.7, 0.42 * sz), Color(0.3, 0.1, 0.08))
	# 电弧核心与红色单眼
	_add_sphere(_visual, 0.16, Vector3(0, 1.48, 0), Color(1.0, 0.42, 0.18), 3.0)
	_add_sphere(_visual, 0.09, Vector3(0, 1.56, -0.34), Color(1.0, 0.25, 0.2), 3.0)


func _physics_process(delta: float) -> void:
	if not ai_active():
		return
	hover_t += delta
	_visual.position.y = sin(hover_t * float(params.get("hover_frequency", 2.0))) * float(params.get("hover_amplitude", 0.3))
	attack_cd = max(0.0, attack_cd - delta)

	var d: float = dist_to_player()
	var detect_range: float = aggro_range(float(params.get("detect_range", 10.0)))
	var attack_range: float = float(params.get("attack_range", 2.2))
	var dir: Vector3 = dir_to_player()

	if d <= detect_range and player != null:
		if d <= attack_range:
			state = "ATTACK"
			face(dir, delta)
			move_horizontal(Vector3.ZERO, 0.0, delta)
			if attack_cd <= 0.0:
				attack_cd = float(params.get("attack_cooldown", 1.2))
				player.receive_attack(attack, "electric")
				_spawn_zap()
		else:
			state = "CHASE"
			move_horizontal(dir, speed, delta)
			face(dir, delta)
	else:
		state = "PATROL"
		if _patrol_wait > 0.0:
			_patrol_wait -= delta
			move_horizontal(Vector3.ZERO, 0.0, delta)
		elif global_position.distance_to(patrol_target) < 0.6:
			_patrol_wait = 1.2
			patrol_target = _spawn_pos + Vector3(randf_range(-3.0, 3.0), 0.0, randf_range(-3.0, 3.0))
			move_horizontal(Vector3.ZERO, 0.0, delta)
		else:
			var pd: Vector3 = patrol_target - global_position
			pd.y = 0.0
			pd = pd.normalized()
			move_horizontal(pd, speed * 0.4, delta)
			face(pd, delta)


func _spawn_zap() -> void:
	# 电击音（creature 包 zap）
	AudioManager.play_sfx_global("zap", -4.0, randf_range(0.95, 1.1))
	# 电击瞬时光效
	var zap := _add_box(get_parent(), Vector3(0.1, 0.1, 1.4), Vector3.ZERO, Color(1.0, 0.5, 0.2), 3.0)
	if player != null:
		zap.global_position = (global_position + player.global_position) * 0.5 + Vector3(0, 1.2, 0)
		zap.look_at(player.global_position + Vector3(0, 1.0, 0), Vector3.UP)
	var tw := zap.create_tween()
	tw.tween_property(zap, "scale", Vector3(0.01, 0.01, 0.01), 0.16)
	tw.tween_callback(zap.queue_free)
