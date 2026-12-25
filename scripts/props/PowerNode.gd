extends Node3D
class_name PowerNode
## 能源节点（主目标）：靠近后【按住 E】读条修复。
## 松手衰减、受击打断；节点附近的存活怪物会拖慢读条；修复完成即开启区域门。

signal restarted(node: Node)
signal repair_started(node: Node)
signal repair_interrupted(node: Node, reason: String)

const FONT_PATH := "res://assets/ui/default_font.tres"

var region_id: String = ""
var radius: float = 2.9
var repair_time: float = 0.0
var repair_progress: float = 0.0
var is_on: bool = false
var repairing: bool = false
## 受击打断后的锁定时间
var interrupt_lockout_time: float = 1.0
var damage_progress_loss: float = 0.15
var decay_rate: float = 0.12
## 节点附近的存活怪物数量与读条速度倍率
var interference_radius: float = 7.0
var interference_per_enemy: float = 0.2
var interference_cap: float = 0.8
var interference_count: int = 0
var speed_scale: float = 1.0

var _t: float = 0.0
var _interrupt_timer: float = 0.0
var _player_node: Node3D = null
var _core_mat: StandardMaterial3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _label: Label3D
var _progress_root: Node3D
var _progress_fill: MeshInstance3D


func setup(rid: String, time_override: float = 0.0) -> void:
	region_id = rid
	if time_override > 0.0:
		repair_time = time_override


func _ready() -> void:
	add_to_group("interactables")
	# 人类尺度（1.0）：基座约 1.8m 宽、总高约 3.7m
	scale = Vector3.ONE * 1.0
	var rc: Dictionary = GameState.mission_cfg().get("repair", {})
	radius = float(rc.get("range", 2.9))
	if repair_time <= 0.0:
		repair_time = float(rc.get("channel_time", 4.0))
	damage_progress_loss = float(rc.get("damage_progress_loss", 0.15))
	interrupt_lockout_time = float(rc.get("interrupt_lockout", 1.0))
	decay_rate = float(rc.get("decay_rate", 0.12))
	interference_radius = float(rc.get("interference_radius", 7.0))
	interference_per_enemy = float(rc.get("interference_per_enemy", 0.2))
	interference_cap = float(rc.get("interference_cap", 0.8))

	is_on = GameState.is_node_restarted(region_id)
	if is_on:
		repair_progress = 1.0
	GameState.player_hit.connect(_on_player_hit)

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

	_build_progress_bar()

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


func _build_progress_bar() -> void:
	_progress_root = Node3D.new()
	_progress_root.name = "RepairBar"
	_progress_root.position = Vector3(0, 4.55, 0)
	add_child(_progress_root)

	var bg := MeshInstance3D.new()
	var bg_mesh := BoxMesh.new()
	bg_mesh.size = Vector3(2.2, 0.2, 0.04)
	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.05, 0.08, 0.1)
	bg_mesh.material = bg_mat
	bg.mesh = bg_mesh
	_progress_root.add_child(bg)

	_progress_fill = MeshInstance3D.new()
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(2.1, 0.14, 0.06)
	var fill_mat := StandardMaterial3D.new()
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.albedo_color = Color(0.35, 0.9, 1.0)
	fill_mesh.material = fill_mat
	_progress_fill.mesh = fill_mesh
	_progress_fill.position = Vector3(0, 0, -0.03)
	_progress_root.add_child(_progress_fill)
	_progress_root.visible = false


func _apply_visual() -> void:
	if _core_mat == null:
		return
	if is_on:
		_core_mat.albedo_color = Color(0.35, 0.95, 1.0)
		_core_mat.emission = Color(0.3, 0.9, 1.0)
		_core_mat.emission_energy_multiplier = 3.2
		_light.light_color = Color(0.4, 0.9, 1.0)
		_light.light_energy = 2.2
		_label.modulate = Color(0.55, 0.95, 1.0)
		_ring.visible = true
	else:
		_core_mat.albedo_color = Color(1.0, 0.45, 0.2)
		_core_mat.emission = Color(1.0, 0.45, 0.2)
		_core_mat.emission_energy_multiplier = 1.2
		_light.light_color = Color(1.0, 0.5, 0.25)
		_light.light_energy = 0.8
		_label.modulate = Color(1.0, 0.7, 0.5)
		_ring.visible = true
	_refresh_text()


func _refresh_text() -> void:
	if _label == null:
		return
	if is_on:
		_label.text = "能源节点 · 运行中"
	elif _interrupt_timer > 0.0:
		_label.text = "修复中断"
	elif repairing:
		_label.text = "修复中 %d%%" % int(round(repair_progress * 100.0))
		if interference_count > 0:
			_label.text += " · 受干扰"
	elif repair_progress > 0.0:
		_label.text = "待修复 %d%%" % int(round(repair_progress * 100.0))
	else:
		_label.text = "能源节点 · 待修复"


func get_prompt() -> String:
	if is_on:
		return ""
	if _interrupt_timer > 0.0:
		return "修复中断，%.1f 秒后恢复" % _interrupt_timer
	var slow_text: String = ""
	if interference_count > 0:
		slow_text = " · 近身 %d 只拖慢 ×%.2f" % [interference_count, speed_scale]
	if repair_progress > 0.0:
		return "按住 E 继续修复（%d%%）%s" % [int(round(repair_progress * 100.0)), slow_text]
	return "按住 E 修复能源节点%s" % slow_text


func interact(player: Node) -> void:
	# 修复进度由 _process 在「按住 E 且在范围内」时推进；这里只记录玩家
	if player is Node3D:
		_player_node = player


func is_repairing() -> bool:
	return repairing


func is_interrupted() -> bool:
	return _interrupt_timer > 0.0


func get_interference_count() -> int:
	return interference_count


func get_speed_scale() -> float:
	return speed_scale


func _on_player_hit(_amount: float) -> void:
	if is_on or not repairing or repair_progress <= 0.0:
		return
	repair_progress = maxf(0.0, repair_progress - damage_progress_loss)
	_interrupt_timer = interrupt_lockout_time
	repairing = false
	GameState.repair_active = repair_progress > 0.0
	repair_interrupted.emit(self, "damage")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 2.9, 0), "修复中断", Color(1.0, 0.55, 0.35), 38)


func _update_interference() -> void:
	interference_count = 0
	if not is_on:
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e) or bool(e.get("dead")):
				continue
			var flat_d: float = Vector2(e.global_position.x - global_position.x, e.global_position.z - global_position.z).length()
			if flat_d <= interference_radius:
				interference_count += 1
	var slow: float = minf(interference_cap, float(interference_count) * interference_per_enemy)
	speed_scale = 1.0 / (1.0 + slow)


func _process(delta: float) -> void:
	_t += delta
	if _ring != null:
		var spin: float = 0.5
		if is_on:
			spin = 2.4
		elif repairing:
			spin = 4.0
		_ring.rotation.y += delta * spin
	if _core_mat != null:
		_core_mat.emission_energy_multiplier = (3.2 if is_on else 1.2) + 0.35 * sin(_t * 3.0)

	if is_on:
		_update_progress_visual()
		return

	if _interrupt_timer > 0.0:
		_interrupt_timer = maxf(0.0, _interrupt_timer - delta)

	_update_interference()

	var p: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if p == null and _player_node != null and is_instance_valid(_player_node):
		p = _player_node
	var can_repair := false
	if p != null and not GameState.ui_blocked and not GameState.game_over and not GameState.victory and _interrupt_timer <= 0.0:
		var flat_d: float = Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z).length()
		can_repair = flat_d <= radius and Input.is_action_pressed("interact")

	if can_repair:
		if not repairing:
			repairing = true
			repair_started.emit(self)
		repair_progress = minf(1.0, repair_progress + delta / maxf(0.05, repair_time) * speed_scale)
		GameState.repair_active = true
		if repair_progress >= 1.0:
			_finish_repair()
	else:
		repairing = false
		GameState.repair_active = repair_progress > 0.0 and not is_on
		if repair_progress > 0.0:
			repair_progress = maxf(0.0, repair_progress - decay_rate * delta)

	_update_progress_visual()
	_refresh_text()


func _update_progress_visual() -> void:
	var show: bool = not is_on and repair_progress > 0.0
	if _progress_root != null:
		_progress_root.visible = show
		if show and _progress_fill != null:
			var r: float = clampf(repair_progress, 0.0, 1.0)
			_progress_fill.scale.x = maxf(r, 0.0001)
			_progress_fill.position.x = -2.1 * (1.0 - r) * 0.5
			var cam := get_viewport().get_camera_3d()
			if cam != null:
				_progress_root.look_at(cam.global_position)


func _finish_repair() -> void:
	if is_on:
		return
	is_on = true
	repairing = false
	repair_progress = 1.0
	_interrupt_timer = 0.0
	interference_count = 0
	speed_scale = 1.0
	GameState.repair_active = false
	GameState.restart_energy_node(region_id)
	_apply_visual()
	_update_progress_visual()
	AudioManager.play_sfx_global("powerup", -2.0)
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 2.9, 0), "能源节点已修复", Color(0.45, 0.95, 1.0), 38)
	GameState.toast("「%s」能源节点已修复" % GameState.region_name(region_id))
	restarted.emit(self)


func _exit_tree() -> void:
	if not is_on:
		GameState.repair_active = false
