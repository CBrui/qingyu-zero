extends EnemyBase
## Boss「污染母巢」（技术文档 2.4）
## 状态机：SHIELDED → NODE_BREAK → EXPOSED → PHASE_RESET → DEFEATED
## 护盾开启时对本体减伤 90%；击破 3 个泄能节点 → 护盾破碎；血量阈值 66% / 33% 重新展开护盾

signal shield_broken

const STATE_SHIELDED := "SHIELDED"
const STATE_EXPOSED := "EXPOSED"
const STATE_PHASE_RESET := "PHASE_RESET"
const STATE_DEFEATED := "DEFEATED"

## 召唤池：前面几关出现过的全部怪物（光伏阵列无人机 / 风电坡地浮游体 / 储能站电容兽）
const ENEMY_SCENE_BY_ID := {
	"drone": "res://scenes/enemies/Drone.tscn",
	"wisp": "res://scenes/enemies/Wisp.tscn",
	"capacitor_beast": "res://scenes/enemies/CapacitorBeast.tscn",
}
const LASER_IDLE := 0
const LASER_AIM := 1
const LASER_FIRE := 2

var state: String = STATE_SHIELDED
var nodes: Array = []
var node_hp: float = 60.0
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
var summon_pool: Array = ["drone", "wisp", "capacitor_beast"]
var summon_max: int = 8
var summon_range: float = 26.0
var _summon_bag: Array = []
## 激光束（蓄能瞄准预警 → 发射光束），护盾期 / 暴露期都会放
var laser_cd: float = 2.5
var laser_interval: float = 6.5
var laser_warning: float = 1.1
var laser_duration: float = 0.28
var laser_range: float = 22.0
var laser_width: float = 1.5
var laser_damage: float = 16.0
var laser_state: int = LASER_IDLE
var laser_timer: float = 0.0
var laser_dir: Vector3 = Vector3(0, 0, -1)
var laser_hit_done: bool = false
var laser_aim: MeshInstance3D
var laser_beam: MeshInstance3D
var laser_charge: MeshInstance3D
var laser_aim_mat: StandardMaterial3D
var laser_beam_mat: StandardMaterial3D
var laser_charge_mat: StandardMaterial3D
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
	wave_interval = float(params.get("wave_interval", 8.0))
	wave_radius = float(params.get("wave_radius", 6.0))
	wave_damage = float(params.get("wave_damage", 14.0))
	summon_interval = float(params.get("summon_interval", 15.0))
	summon_count = int(params.get("summon_count", 2))
	summon_enemy = String(params.get("summon_enemy", "drone"))
	var pool_opt = params.get("summon_pool", [])
	if pool_opt is Array and not (pool_opt as Array).is_empty():
		summon_pool = (pool_opt as Array).duplicate()
	else:
		summon_pool = [summon_enemy]
	summon_max = int(params.get("summon_max", 8))
	summon_range = float(params.get("summon_range", 26.0))
	laser_interval = float(params.get("laser_interval", 6.5))
	laser_warning = float(params.get("laser_warning", 1.1))
	laser_duration = float(params.get("laser_duration", 0.28))
	laser_range = float(params.get("laser_range", 22.0))
	laser_width = float(params.get("laser_width", 1.5))
	laser_damage = float(params.get("laser_damage", 16.0))
	re_shield_ratios = params.get("re_shield_hp_ratios", [0.66, 0.33])
	super._ready()
	_spawn_nodes()
	_build_wave_ring()
	_build_laser_fx()
	wave_cd = wave_interval
	summon_cd = minf(summon_interval, 5.0)
	laser_cd = minf(laser_interval, 2.5)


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
		n.setup(node_hp)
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

	var d_to_player: float = dist_to_player()
	# 污染波只在破盾暴露期施放；激光与召唤在护盾期就持续压迫玩家，不再站桩挨打
	if state == STATE_EXPOSED:
		wave_cd -= delta
		if wave_warning > 0.0:
			wave_warning -= delta
			wave_ring_mat.albedo_color.a = 0.2 + 0.35 * (1.0 - clampf(wave_warning / 1.0, 0.0, 1.0))
			if wave_warning <= 0.0 and wave_pending:
				wave_pending = false
				wave_ring.visible = false
				if player != null and d_to_player <= wave_radius:
					player.receive_attack(wave_damage, "pollution")
				_spawn_wave_fx()
		if wave_cd <= 0.0:
			wave_cd = wave_interval
			_start_wave()
	if player != null:
		if summon_cd > 0.0:
			summon_cd -= delta
		elif d_to_player <= summon_range:
			summon_cd = summon_interval
			_summon()
	_update_laser(delta, d_to_player)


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
	## 任意召唤前面几关的怪物：从 summon_pool（无人机 / 浮游体 / 电容兽）里洗牌抽取，
	## 同一轮内不重复、把前几关的兵种混编成波次；护盾期与暴露期都会召唤。
	var alive_others: int = 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e != self and not bool(e.get("dead")):
			alive_others += 1
	var room: int = summon_max - alive_others
	if room <= 0:
		return
	var n: int = mini(summon_count, room)
	var pool: Array = []
	for id in summon_pool:
		if ENEMY_SCENE_BY_ID.has(String(id)):
			pool.append(String(id))
	if pool.is_empty():
		pool = ["drone"]
	# 召唤嘶吼（creature 包 creature_roar）
	AudioManager.play_sfx_global("creature_roar", -4.0, 1.1)
	var lvl: Node = get_parent()
	var names: Array = []
	for i in n:
		var enemy_id: String = _next_summon_id(pool)
		var packed: PackedScene = load(ENEMY_SCENE_BY_ID[enemy_id])
		if packed == null:
			continue
		var ang: float = TAU * float(i) / float(maxi(1, n)) + randf() * 0.9
		var pos := global_position + Vector3(cos(ang) * 5.5, 0.0, sin(ang) * 5.5)
		if lvl != null and lvl.has_method("is_walkable") and not bool(lvl.is_walkable(pos.x, pos.z)):
			pos = global_position + Vector3(cos(ang) * 3.5, 0.0, sin(ang) * 3.5)
		var e := packed.instantiate()
		get_parent().add_child(e)
		e.global_position = Vector3(pos.x, 0.0, pos.z)
		e.setup(enemy_id, region_id)
		var dn: String = String((GameState.enemies_db.get(enemy_id, {}) as Dictionary).get("name", enemy_id))
		if not names.has(dn):
			names.append(dn)
	if not names.is_empty():
		GameState.toast("母巢召来了增援：" + "、".join(names) + "！")


func _next_summon_id(pool: Array) -> String:
	## 洗牌袋：一轮内每种前几关怪物各出现一次（用 GameState.rng 保证可复现）
	if _summon_bag.is_empty():
		_summon_bag = pool.duplicate()
		for i in range(_summon_bag.size() - 1, 0, -1):
			var j: int = GameState.rng.randi_range(0, i)
			var tmp: Variant = _summon_bag[i]
			_summon_bag[i] = _summon_bag[j]
			_summon_bag[j] = tmp
	return String(_summon_bag.pop_back())


# =====================================================================
# 激光束（蓄能瞄准预警 → 发射）
# =====================================================================

func _build_laser_fx() -> void:
	# 蓄能瞄准线：细、半透明、闪烁，提示玩家提前侧移
	laser_aim = MeshInstance3D.new()
	laser_aim.name = "LaserAim"
	var aim_mesh := BoxMesh.new()
	aim_mesh.size = Vector3(1.0, 1.0, 1.0)
	laser_aim_mat = StandardMaterial3D.new()
	laser_aim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	laser_aim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	laser_aim_mat.albedo_color = Color(1.0, 0.22, 0.18, 0.55)
	aim_mesh.material = laser_aim_mat
	laser_aim.mesh = aim_mesh
	laser_aim.top_level = true
	laser_aim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	laser_aim.visible = false
	add_child(laser_aim)

	# 发射光束：粗、高亮、淡出
	laser_beam = MeshInstance3D.new()
	laser_beam.name = "LaserBeam"
	var beam_mesh := BoxMesh.new()
	beam_mesh.size = Vector3(1.0, 1.0, 1.0)
	laser_beam_mat = StandardMaterial3D.new()
	laser_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	laser_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	laser_beam_mat.albedo_color = Color(1.0, 0.36, 0.78, 0.92)
	laser_beam_mat.emission_enabled = true
	laser_beam_mat.emission = Color(1.0, 0.3, 0.72)
	laser_beam_mat.emission_energy_multiplier = 4.0
	beam_mesh.material = laser_beam_mat
	laser_beam.mesh = beam_mesh
	laser_beam.top_level = true
	laser_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	laser_beam.visible = false
	add_child(laser_beam)

	# 蓄能光球：核心处随预警进度变大
	laser_charge = MeshInstance3D.new()
	laser_charge.name = "LaserCharge"
	var ch_mesh := SphereMesh.new()
	ch_mesh.radius = 0.45
	ch_mesh.height = 0.9
	laser_charge_mat = StandardMaterial3D.new()
	laser_charge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	laser_charge_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	laser_charge_mat.albedo_color = Color(1.0, 0.45, 0.82, 0.88)
	laser_charge_mat.emission_enabled = true
	laser_charge_mat.emission = Color(1.0, 0.35, 0.78)
	laser_charge_mat.emission_energy_multiplier = 3.5
	ch_mesh.material = laser_charge_mat
	laser_charge.mesh = ch_mesh
	laser_charge.top_level = true
	laser_charge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	laser_charge.visible = false
	add_child(laser_charge)


func _laser_origin() -> Vector3:
	return global_position + Vector3(0.0, 2.5, 0.0)


func _place_laser_fx(node: MeshInstance3D, dir: Vector3, length: float, w: float, h: float) -> void:
	if node == null:
		return
	var origin: Vector3 = _laser_origin()
	var target: Vector3 = origin + dir * length
	node.global_position = origin + dir * (length * 0.5)
	if node.global_position.distance_to(target) > 0.01:
		node.look_at(target, Vector3.UP)
	node.scale = Vector3(w, h, length)


func _update_laser(delta: float, d_to_player: float) -> void:
	if laser_state == LASER_AIM:
		laser_timer -= delta
		var k: float = 1.0 - clampf(laser_timer / maxf(laser_warning, 0.01), 0.0, 1.0)
		if laser_aim_mat != null:
			laser_aim_mat.albedo_color.a = 0.28 + 0.45 * absf(sin(laser_timer * 16.0))
		if laser_aim != null:
			laser_aim.scale.x = 0.08 + 0.1 * k
		if laser_charge != null:
			laser_charge.scale = Vector3.ONE * (0.45 + 1.7 * k)
			laser_charge.global_position = _laser_origin() + laser_dir * 1.2
		if laser_timer <= 0.0:
			_fire_laser()
	elif laser_state == LASER_FIRE:
		laser_timer -= delta
		if laser_beam_mat != null:
			laser_beam_mat.albedo_color.a = clampf(laser_timer / maxf(laser_duration, 0.01), 0.0, 1.0) * 0.92
		if laser_timer <= 0.0:
			_end_laser()
	if laser_cd > 0.0:
		laser_cd -= delta
	elif laser_state == LASER_IDLE and player != null and d_to_player <= laser_range:
		_start_laser()


func _start_laser() -> void:
	## 预警：锁定玩家当前方向（不再追踪），显示闪烁射线 + 蓄能光球，给玩家 1.1s 侧移窗口
	if player == null:
		return
	var d: Vector3 = dir_to_player()
	d.y = 0.0
	if d.length() < 0.05:
		d = Vector3(0, 0, -1)
	laser_dir = d.normalized()
	laser_state = LASER_AIM
	laser_timer = laser_warning
	laser_hit_done = false
	laser_cd = laser_interval * (0.75 if state == STATE_EXPOSED else 1.0)
	_place_laser_fx(laser_aim, laser_dir, laser_range, 0.1, 0.06)
	laser_aim.visible = true
	laser_charge.visible = true
	laser_charge.global_position = _laser_origin() + laser_dir * 1.2
	laser_charge.scale = Vector3.ONE * 0.45
	AudioManager.play_sfx_global("gun_energy", -3.0, 0.8)
	GameState.toast("母巢蓄能激光！离开红色射线")


func _fire_laser() -> void:
	laser_state = LASER_FIRE
	laser_timer = laser_duration
	if laser_aim != null:
		laser_aim.visible = false
	if laser_charge != null:
		laser_charge.visible = false
	_place_laser_fx(laser_beam, laser_dir, laser_range, laser_width, 0.6)
	laser_beam_mat.albedo_color.a = 0.92
	laser_beam.visible = true
	AudioManager.play_sfx_global("gun_heavy", -1.0, 1.3)
	AudioManager.play_sfx_global("zap", -4.0, 0.85)
	if player != null and not laser_hit_done:
		var rel: Vector3 = player.global_position - global_position
		rel.y = 0.0
		var along: float = rel.dot(laser_dir)
		var perp: float = (rel - laser_dir * along).length()
		# 玩家胶囊半径 0.60m 计入命中宽度：站在射线半宽 + 0.6m 内即被击中
		if along >= 0.0 and along <= laser_range and perp <= laser_width * 0.5 + 0.6:
			laser_hit_done = true
			player.receive_attack(laser_damage, "electric")
	_spawn_laser_impact()


func _end_laser() -> void:
	laser_state = LASER_IDLE
	if laser_beam != null:
		laser_beam.visible = false
	if laser_aim != null:
		laser_aim.visible = false
	if laser_charge != null:
		laser_charge.visible = false


func _spawn_laser_impact() -> void:
	var tip: Vector3 = _laser_origin() + laser_dir * laser_range
	var fx := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 1.1
	mesh.height = 2.2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.5, 0.8, 0.8)
	mesh.material = mat
	fx.mesh = mesh
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(fx)
	fx.global_position = Vector3(tip.x, 0.6, tip.z)
	fx.scale = Vector3.ONE * 0.4
	var tw := fx.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_property(fx, "scale", Vector3.ONE * 2.2, 0.35)
	tw.chain().tween_callback(fx.queue_free)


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
	summon_cd = minf(summon_cd, 2.5)
	laser_cd = minf(laser_cd, 1.2)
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
	summon_cd = minf(summon_cd, 4.0)
	laser_cd = minf(laser_cd, 1.5)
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
	_end_laser()
	laser_cd = 9999.0
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	FloatingText.spawn(get_parent(), global_position + Vector3(0, 6.0, 0), "污染母巢 已平息", Color(0.5, 1.0, 0.8), 60)
	died.emit(self)
