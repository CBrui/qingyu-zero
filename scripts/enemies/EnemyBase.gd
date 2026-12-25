extends CharacterBody3D
class_name EnemyBase
## 敌人基类（技术文档 2.3）：读 data/enemies.json 初始化，子类只写外观与 AI
## 受击通过 Hurtbox(Area3D, layer 8) → apply_hit → take_damage

signal died(enemy: Node)

## 敌人模型比例：1.0（与 1.75m 玩家同米制：无人机 / 浮游体约 1.5m、电容兽约 1.9m、Boss 约 3.3m）
const MODEL_SCALE := 1.0

var enemy_id: String = ""
var def: Dictionary = {}
var params: Dictionary = {}
var hp: float = 1.0
var max_hp: float = 1.0
var attack: float = 0.0
var defense: float = 0.0
var speed: float = 0.0
var exp_reward: int = 0
var region_id: String = ""
var player: Node3D = null
var dead: bool = false
var free_on_death: bool = true
var gravity: float = 20.0

# 受击盒（球形，子类按体型覆盖）
var hurt_radius: float = 0.9
var hurt_center_y: float = 1.0
var collision_radius: float = 0.45
var collision_height: float = 1.4
var collision_center_y: float = 0.7

var _visual: Node3D
var _spawn_pos: Vector3
var _flash_timer: float = 0.0
var _flashing: bool = false
var _knockback: Vector3 = Vector3.ZERO
var _squash_timer: float = 0.0
var _squash_duration: float = 0.1
var _squash_scale: Vector3 = Vector3.ONE

# 头顶 3D 血条（子类可覆盖宽度 / 厚度 / 高度；hp_bar_y < 0 时按体型自动计算）
var hp_bar_width: float = 1.5
var hp_bar_thickness: float = 0.2
var hp_bar_y: float = -1.0
var _hp_bar: Node3D
var _hp_fill: MeshInstance3D
var _hp_fill_mat: StandardMaterial3D


func setup(id: String, region: String = "") -> void:
	enemy_id = id
	region_id = region
	def = GameState.enemies_db.get(id, {})
	params = def.get("behavior_params", {})
	max_hp = float(def.get("hp", 10.0))
	hp = max_hp
	attack = float(def.get("attack", 0.0))
	defense = float(def.get("defense", 0.0))
	speed = float(def.get("speed", 1.0))
	exp_reward = int(def.get("exp_reward", 0))
	_update_hp_bar()


func _ready() -> void:
	add_to_group("enemies")
	add_to_group("damageable")
	# 碰撞层：1 世界 / 2 玩家 / 4 敌人 / 8 受击盒；敌人与地形、玩家、其他敌人互相阻挡
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	_spawn_pos = global_position
	_build_collision()
	_build_visual()
	_visual.scale = Vector3.ONE * MODEL_SCALE
	_build_hurtbox()
	_build_hp_bar()
	player = get_tree().get_first_node_in_group("player")


func _build_collision() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = collision_radius * MODEL_SCALE
	cap.height = collision_height * MODEL_SCALE
	col.shape = cap
	col.position = Vector3(0, collision_center_y * MODEL_SCALE, 0)
	add_child(col)


func _build_hurtbox() -> void:
	var hb := Hurtbox.new()
	hb.target = self
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = hurt_radius * MODEL_SCALE
	cs.shape = sph
	cs.position = Vector3(0, hurt_center_y * MODEL_SCALE, 0)
	hb.add_child(cs)
	add_child(hb)


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)


func _build_hp_bar() -> void:
	_hp_bar = Node3D.new()
	_hp_bar.name = "HPBar"
	var y: float = (hp_bar_y if hp_bar_y >= 0.0 else (hurt_center_y + hurt_radius + 0.55)) * MODEL_SCALE
	_hp_bar.position = Vector3(0, y, 0)
	add_child(_hp_bar)

	# 背景条（深色薄盒，不透明无光照，确保任何角度可见）
	var bg := MeshInstance3D.new()
	var bg_mesh := BoxMesh.new()
	bg_mesh.size = Vector3((hp_bar_width + 0.12) * MODEL_SCALE, hp_bar_thickness * MODEL_SCALE, 0.04)
	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.05, 0.04, 0.08)
	bg_mesh.material = bg_mat
	bg.mesh = bg_mesh
	_hp_bar.add_child(bg)

	# 前景条（血量，从左向右缩短，稍微前移避免与背景重叠）
	_hp_fill = MeshInstance3D.new()
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(hp_bar_width * MODEL_SCALE, hp_bar_thickness * 0.65 * MODEL_SCALE, 0.06)
	_hp_fill_mat = StandardMaterial3D.new()
	_hp_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hp_fill_mat.albedo_color = Color(0.95, 0.26, 0.22)
	fill_mesh.material = _hp_fill_mat
	_hp_fill.mesh = fill_mesh
	_hp_fill.position = Vector3(0, 0.0, -0.03)
	_hp_bar.add_child(_hp_fill)
	_update_hp_bar()


func _update_hp_bar() -> void:
	if _hp_fill == null or max_hp <= 0.0:
		return
	var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
	_hp_fill.scale.x = maxf(ratio, 0.0001)
	_hp_fill.position.x = hp_bar_width * MODEL_SCALE * (1.0 - ratio) * 0.5


# =====================================================================
# 通用：受击 / 死亡 / 飘字闪烁
# =====================================================================

func get_defense() -> float:
	return defense


func get_hit_center() -> Vector3:
	return global_position + Vector3(0, hurt_center_y * MODEL_SCALE, 0)


func apply_hit_reaction(kind: String, dir: Vector3, force: float, is_crit: bool = false) -> void:
	## 不同材质的受击反馈：金属轻压缩，血肉明显挤压，重甲几乎不动
	if dead:
		return
	if force > 0.01 and dir.length() > 0.01:
		_knockback = Vector3(dir.x, 0.0, dir.z).normalized() * force
	match kind:
		"flesh":
			_squash_scale = Vector3(1.22, 0.78, 1.22)
			_squash_duration = 0.14
		"heavy":
			_squash_scale = Vector3(1.04, 0.96, 1.04)
			_squash_duration = 0.07
		"metal":
			_squash_scale = Vector3(1.08, 0.93, 1.08)
			_squash_duration = 0.08
		_:
			_squash_scale = Vector3(1.1, 0.9, 1.1)
			_squash_duration = 0.1
	if is_crit:
		_squash_scale = Vector3(
			1.0 + (_squash_scale.x - 1.0) * 1.4,
			1.0 - (1.0 - _squash_scale.y) * 1.4,
			1.0 + (_squash_scale.z - 1.0) * 1.4)
	_squash_timer = _squash_duration
	_flash_timer = maxf(_flash_timer, 0.14)
	_flashing = true


func modify_incoming_damage(amount: int) -> int:
	return amount


func take_damage(amount: int, is_crit: bool = false, _source: Node = null) -> void:
	if dead:
		return
	var final_damage: int = modify_incoming_damage(amount)
	hp -= float(final_damage)
	_update_hp_bar()
	_flash_timer = 0.12
	_flashing = true
	var color := Color(1.0, 0.86, 0.25) if is_crit else Color(1.0, 1.0, 1.0)
	var text: String = str(final_damage) + ("!" if is_crit else "")
	FloatingText.spawn(get_parent(), global_position + Vector3(0, (hurt_center_y + hurt_radius) * MODEL_SCALE + 0.6, 0), text, color, 58 if is_crit else 44)
	if hp <= 0.0:
		die()


func die() -> void:
	if dead:
		return
	dead = true
	if _hp_bar != null:
		_hp_bar.visible = false
	var drops: Array = DropSystem.roll(def, GameState.rng, GameState.dropped_once)
	DropSystem.spawn_drops(get_parent(), global_position, drops, exp_reward)
	# 无掉落表的敌人（Boss）直接结算经验
	if def.get("drop_table", []).is_empty():
		GameState.add_exp(exp_reward)
	died.emit(self)
	if free_on_death:
		queue_free()


func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
	if _squash_timer > 0.0:
		_squash_timer -= delta
		var k: float = clampf(_squash_timer / maxf(0.001, _squash_duration), 0.0, 1.0)
		var s: Vector3 = Vector3.ONE.lerp(_squash_scale, k)
		_visual.scale = s * MODEL_SCALE * (1.08 if _flash_timer > 0.0 else 1.0)
		if _squash_timer <= 0.0:
			_squash_timer = 0.0
			_flashing = false
			_visual.scale = Vector3.ONE * MODEL_SCALE
	elif _flash_timer > 0.0:
		_visual.scale = Vector3.ONE * (MODEL_SCALE * 1.08)
	elif _flashing:
		_flashing = false
		_visual.scale = Vector3.ONE * MODEL_SCALE
	if _hp_bar != null and _hp_bar.visible:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_hp_bar.look_at(cam.global_position)


# =====================================================================
# AI 辅助
# =====================================================================

func ai_active() -> bool:
	return not GameState.ui_blocked and not GameState.game_over and not GameState.victory and not dead


func refresh_player() -> void:
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player")


func aggro_range(base_range: float) -> float:
	## 玩家修复能源节点时，怪物扩大索敌主动阻挠
	return base_range * (1.5 if GameState.repair_active else 1.0)


func dist_to_player() -> float:
	refresh_player()
	if player == null:
		return 9999.0
	var d: Vector3 = player.global_position - global_position
	d.y = 0.0
	return d.length()


func dir_to_player() -> Vector3:
	refresh_player()
	if player == null:
		return Vector3.ZERO
	var d: Vector3 = player.global_position - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.001 else Vector3.ZERO


func move_horizontal(dir: Vector3, spd: float, delta: float) -> void:
	velocity.x = dir.x * spd + _knockback.x
	velocity.z = dir.z * spd + _knockback.z
	if _knockback.length_squared() > 0.0001:
		_knockback = _knockback.move_toward(Vector3.ZERO, 22.0 * delta)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()


func face(dir: Vector3, delta: float, rate: float = 10.0) -> void:
	if dir.length() > 0.05 and _visual != null:
		_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-dir.x, -dir.z), rate * delta)


# =====================================================================
# 灰盒建模小工具
# =====================================================================

func _make_mat(color: Color, emission: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emission: float = 0.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _make_mat(color, emission)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _add_sphere(parent: Node3D, radius: float, pos: Vector3, color: Color, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = _make_mat(color, emission)
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color, emission: float = 0.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.material = _make_mat(color, emission)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
