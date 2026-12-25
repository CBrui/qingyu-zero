extends EnemyBase
## Boss「污染母巢」（技术文档 2.4）
## 状态机：SHIELDED → NODE_BREAK → EXPOSED → PHASE_RESET → DEFEATED
## 护盾开启时对本体减伤 90%；击破 3 个泄能节点 → 护盾破碎；血量阈值 66% / 33% 重新展开护盾

signal shield_broken

const STATE_SHIELDED := "SHIELDED"
const STATE_EXPOSED := "EXPOSED"
const STATE_PHASE_RESET := "PHASE_RESET"
const STATE_DEFEATED := "DEFEATED"

var state: String = STATE_SHIELDED
var nodes: Array = []
var node_hp: float = 60.0
var node_defense: float = 0.0
var node_radius: float = 5.6
var shield: MeshInstance3D
var core_mesh_instance: MeshInstance3D
var wave_ring: MeshInstance3D
var wave_ring_mat: StandardMaterial3D
var shield_reduction: float = 0.9
var wave_interval: float = 8.0
var wave_radius: float = 6.0
var wave_damage: float = 14.0
var wave_cd: float = 8.0
var wave_warning: float = 0.0
var wave_pending: bool = false
var summon_interval: float = 15.0
var summon_cd: float = 15.0
var summon_count: int = 2
var summon_enemy: String = "drone"
var re_shield_ratios: Array = [0.66, 0.33]
var _next_ratio_idx: int = 0
var _t: float = 0.0


func _ready() -> void:
	hurt_radius = 2.9
	hurt_center_y = 2.2
	collision_radius = 1.7
	collision_height = 3.2
	collision_center_y = 1.6
	# 头顶血条加宽加粗：4.8m 宽 · 0.42m 厚，位置略高于护盾顶（不会顶到屏幕外/HUD 后面）
	hp_bar_width = 4.8
	hp_bar_thickness = 0.42
	hp_bar_y = 5.75
	free_on_death = false
	shield_reduction = float(params.get("shield_damage_reduction", 0.9))
	node_hp = float(params.get("node_hp", 60.0))
	node_defense = float(params.get("node_defense", 0.0))
	wave_interval = float(params.get("wave_interval", 8.0))
	wave_radius = float(params.get("wave_radius", 6.0))
	wave_damage = float(params.get("wave_damage", 14.0))
	summon_interval = float(params.get("summon_interval", 15.0))
	summon_count = int(params.get("summon_count", 2))
	summon_enemy = String(params.get("summon_enemy", "drone"))
	re_shield_ratios = params.get("re_shield_hp_ratios", [0.66, 0.33])
	super._ready()
	_spawn_nodes()
	_build_wave_ring()
	wave_cd = wave_interval
	summon_cd = summon_interval


func _build_visual() -> void:
	super._build_visual()
	# 母巢主体：缠绕电缆 + 电池残骸的聚合体（浊紫 + 暗红）
	_add_sphere(_visual, 2.2, Vector3(0, 2.4, 0), Color(0.24, 0.11, 0.28), 0.35)
	_add_sphere(_visual, 1.6, Vector3(1.1, 1.5, 0.4), Color(0.3, 0.12, 0.22), 0.25)
	_add_sphere(_visual, 1.4, Vector3(-1.2, 3.1, -0.5), Color(0.22, 0.1, 0.26), 0.25)
	# 缠绕的电缆
	for i in 6:
		var ang: float = TAU * float(i) / 6.0
		_add_cylinder(_visual, 0.16, 2.8, Vector3(cos(ang) * 1.6, 2.4 + sin(ang * 2.0) * 0.7, sin(ang) * 1.6),
			Color(0.16, 0.08, 0.18), 0.15, Vector3(0.5 * cos(ang), ang, 0.5 * sin(ang)))
	# 跳动的核心
	core_mesh_instance = _add_sphere(_visual, 0.72, Vector3(0, 2.4, -1.9), Color(1.0, 0.45, 0.15), 3.2)
	# 过载护盾
	shield = MeshInstance3D.new()
	var shield_mesh := SphereMesh.new()
	shield_mesh.radius = 3.5
	shield_mesh.height = 7.0
	var shield_mat := StandardMaterial3D.new()
	shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.22)
	shield_mesh.material = shield_mat
	shield.mesh = shield_mesh
	shield.position = Vector3(0, 2.4, 0)
	_visual.add_child(shield)


func _spawn_nodes() -> void:
	var node_count: int = int(params.get("node_count", 3))
	for i in node_count:
		var ang: float = TAU * float(i) / float(node_count) + PI * 0.5
		var offset := Vector3(cos(ang) * node_radius, 0.0, sin(ang) * node_radius)
		var n := EnergyNode.new()
		get_parent().add_child(n)
		n.global_position = global_position + offset
		n.setup(node_hp, node_defense)
		n.destroyed.connect(_on_node_destroyed)
		nodes.append(n)


func _build_wave_ring() -> void:
	wave_ring = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = wave_radius
	mesh.bottom_radius = wave_radius
	mesh.height = 0.08
	wave_ring_mat = StandardMaterial3D.new()
	wave_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wave_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wave_ring_mat.albedo_color = Color(0.85, 0.25, 0.75, 0.28)
	mesh.material = wave_ring_mat
	wave_ring.mesh = mesh
	wave_ring.position = Vector3(0, 0.12, 0)
	wave_ring.visible = false
	add_child(wave_ring)


func _physics_process(delta: float) -> void:
	if dead:
		return
	_t += delta
	if core_mesh_instance != null:
		core_mesh_instance.scale = Vector3.ONE * (1.0 + 0.1 * sin(_t * 3.0))
	if shield.visible:
		shield.scale = Vector3.ONE * (1.0 + 0.02 * sin(_t * 2.0))
	if not ai_active():
		return

	face(dir_to_player(), delta, 2.0)

	if state == STATE_EXPOSED:
		wave_cd -= delta
		summon_cd -= delta
		if wave_warning > 0.0:
			wave_warning -= delta
			wave_ring_mat.albedo_color.a = 0.2 + 0.35 * (1.0 - clampf(wave_warning / 1.0, 0.0, 1.0))
			if wave_warning <= 0.0 and wave_pending:
				wave_pending = false
				wave_ring.visible = false
				if player != null and dist_to_player() <= wave_radius:
					player.receive_attack(wave_damage, "pollution")
				_spawn_wave_fx()
		if wave_cd <= 0.0:
			wave_cd = wave_interval
			_start_wave()
		if summon_cd <= 0.0:
			summon_cd = summon_interval
			_summon()


func _start_wave() -> void:
	wave_warning = 1.0
	wave_pending = true
	wave_ring.visible = true
	wave_ring_mat.albedo_color = Color(0.85, 0.25, 0.75, 0.22)
	GameState.toast("污染波来袭！离开红圈")
	# 污染波蓄力（boss 包 boss_lowfreq）
	AudioManager.play_sfx_global("boss_lowfreq", -3.0)


func _spawn_wave_fx() -> void:
	# 污染波落地（boss 包 boss_rumble）
	AudioManager.play_sfx_global("boss_rumble", -2.0)
	var fx := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = wave_radius
	mesh.bottom_radius = wave_radius
	mesh.height = 0.12
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.9, 0.35, 0.8, 0.5)
	mesh.material = mat
	fx.mesh = mesh
	fx.position = global_position + Vector3(0, 0.2, 0)
	get_parent().add_child(fx)
	var tw := fx.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	tw.tween_property(fx, "scale", Vector3(1.12, 1.0, 1.12), 0.45)
	tw.chain().tween_callback(fx.queue_free)


func _summon() -> void:
	var alive_summons: int = 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e != self and not e.get("dead"):
			alive_summons += 1
	if alive_summons >= 4:
		return
	# 召唤嘶吼（creature 包 creature_roar）
	AudioManager.play_sfx_global("creature_roar", -4.0, 1.1)
	var scene_path := "res://scenes/enemies/Drone.tscn"
	if summon_enemy == "wisp":
		scene_path = "res://scenes/enemies/Wisp.tscn"
	var packed: PackedScene = load(scene_path)
	if packed == null:
		return
	for i in summon_count:
		var ang: float = TAU * float(i) / float(max(1, summon_count)) + randf() * 0.8
		var pos := global_position + Vector3(cos(ang) * 5.0, 0.0, sin(ang) * 5.0)
		var e := packed.instantiate()
		get_parent().add_child(e)
		e.global_position = Vector3(pos.x, 0.0, pos.z)
		e.setup(summon_enemy, region_id)
	GameState.toast("母巢召来了失控无人机！")


func modify_incoming_damage(amount: int) -> int:
	if state == STATE_SHIELDED:
		FloatingText.spawn(get_parent(), global_position + Vector3(0, 5.6, 0), "护盾免疫", Color(1.0, 0.55, 0.45), 38)
		AudioManager.play_sfx_global("boss_shield_hit")
		return max(1, int(round(float(amount) * (1.0 - shield_reduction))))
	return amount


func take_damage(amount: int, is_crit: bool = false, source: Node = null) -> void:
	super.take_damage(amount, is_crit, source)
	if dead or state != STATE_EXPOSED:
		return
	var ratio: float = hp / max_hp
	if _next_ratio_idx < re_shield_ratios.size() and ratio <= float(re_shield_ratios[_next_ratio_idx]):
		_next_ratio_idx += 1
		_re_shield()


func _on_node_destroyed(_node: Node) -> void:
	AudioManager.play_sfx_global("boss_shield_hit")
	var all_dead: bool = true
	for n in nodes:
		if is_instance_valid(n) and not n.dead:
			all_dead = false
			break
	if all_dead and state == STATE_SHIELDED:
		_break_shield()


func _break_shield() -> void:
	state = STATE_EXPOSED
	shield.visible = false
	wave_cd = wave_interval
	summon_cd = summon_interval
	wave_warning = 0.0
	wave_pending = false
	wave_ring.visible = false
	GameState.toast("护盾破碎！核心暴露，全力输出")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 5.8, 0), "护盾破碎！", Color(0.45, 0.95, 1.0), 54)
	AudioManager.play_sfx_global("boss_shield_hit", 0.0, 0.8)
	AudioManager.play_sfx_global("boss_rumble", -3.0)
	shield_broken.emit()


func _re_shield() -> void:
	state = STATE_PHASE_RESET
	for n in nodes:
		if is_instance_valid(n):
			n.reset_node()
	shield.visible = true
	state = STATE_SHIELDED
	wave_warning = 0.0
	wave_pending = false
	wave_ring.visible = false
	GameState.toast("污染母巢重新展开护盾！击破 3 个泄能节点")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 5.8, 0), "重新展开护盾", Color(1.0, 0.5, 0.45), 44)
	AudioManager.play_sfx_global("boss_shield_hit", 0.0, 1.15)
	AudioManager.play_sfx_global("boss_lowfreq", -4.0)


func die() -> void:
	if dead:
		return
	dead = true
	state = STATE_DEFEATED
	if _hp_bar != null:
		_hp_bar.visible = false
	# 尸体不再阻挡玩家
	collision_layer = 0
	collision_mask = 0
	shield.visible = false
	wave_ring.visible = false
	wave_pending = false
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	GameState.add_exp(exp_reward)
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 6.0, 0), "污染母巢 已平息", Color(0.5, 1.0, 0.8), 60)
	died.emit(self)
