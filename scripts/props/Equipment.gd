extends Node3D
class_name EquipmentPickup
## 可拾取装备：靠近提示「按 E 装备」，交互后调用 GameState.equip()（技术文档 2.6）

signal picked_up(item_id: String)

var item_id: String = ""
var region_id: String = ""
var radius: float = 2.8
var _t: float = 0.0
var _visual: Node3D
var _taken: bool = false


func setup(id: String, region: String = "") -> void:
	item_id = id
	region_id = region


func _ready() -> void:
	add_to_group("interactables")
	# 人类尺度（1.0）
	scale = Vector3.ONE * 1.0
	_visual = Node3D.new()
	add_child(_visual)

	# 基座
	var pedestal := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.55
	pm.bottom_radius = 0.7
	pm.height = 0.25
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.22, 0.3, 0.36)
	pm.material = pmat
	pedestal.mesh = pm
	pedestal.position = Vector3(0, 0.125, 0)
	_visual.add_child(pedestal)

	# 装备本体（金色发光）
	var item := MeshInstance3D.new()
	var im := BoxMesh.new()
	im.size = Vector3(0.62, 0.2, 0.86)
	var imat := StandardMaterial3D.new()
	imat.albedo_color = Color(1.0, 0.82, 0.3)
	imat.emission_enabled = true
	imat.emission = Color(1.0, 0.75, 0.25)
	imat.emission_energy_multiplier = 1.6
	im.material = imat
	item.mesh = im
	item.position = Vector3(0, 0.95, 0)
	item.rotation = Vector3(deg_to_rad(18), 0, deg_to_rad(8))
	_visual.add_child(item)

	# 名牌
	var label := Label3D.new()
	label.text = GameState.equipment_name(item_id)
	label.font = load("res://assets/ui/default_font.tres")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 42
	label.pixel_size = 0.0055
	label.modulate = Color(1.0, 0.88, 0.5)
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.position = Vector3(0, 1.9, 0)
	add_child(label)

	# 实体碰撞：装备基座（机甲不能穿过基座；交互半径 2.8m 仍可触发）
	var body := StaticBody3D.new()
	body.name = "EquipBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.72
	cyl.height = 1.0
	cs.shape = cyl
	cs.position = Vector3(0, 0.5, 0)
	body.add_child(cs)
	add_child(body)


func _process(delta: float) -> void:
	_t += delta
	_visual.rotation.y += delta * 0.9
	_visual.position.y = sin(_t * 2.0) * 0.06


func get_prompt() -> String:
	return "按 E 装备「%s」" % GameState.equipment_name(item_id)


func interact(_player: Node) -> void:
	if _taken:
		return
	_taken = true
	# 装备到手用强化提示音（skill 包 powerup），比通用点击音更有「变强了」的反馈
	AudioManager.play_sfx_global("powerup", -2.0)
	if GameState.equip(item_id):
		var item_def: Dictionary = GameState.equipment_db.get(item_id, {})
		var is_weapon: bool = String(item_def.get("slot", "")) == "weapon"
		if is_weapon:
			GameState.toast("获得武器「%s」—— 按 %d 切换 · Q 快速切换" % [
				GameState.equipment_name(item_id), int(item_def.get("weapon_slot", 1))])
		else:
			GameState.toast("已装备「%s」—— 生命 %d · 攻击 %d" % [
				GameState.equipment_name(item_id), int(round(GameState.stat_max_hp)), int(round(GameState.stat_attack))])
		FloatingText.spawn(get_parent(), global_position + Vector3(0, 1.8, 0), "已装备", Color(1.0, 0.85, 0.35), 40)
	picked_up.emit(item_id)
	queue_free()
