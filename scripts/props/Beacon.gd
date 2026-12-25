extends Node3D
class_name Beacon
## 能源信标：传送点 / 存档点（技术文档 2.7 / 2.8）

var region_id: String = ""
var is_checkpoint: bool = false
var radius: float = 2.8
var _top: MeshInstance3D
var _t: float = 0.0


func setup(rid: String, checkpoint: bool = false) -> void:
	region_id = rid
	is_checkpoint = checkpoint


func _ready() -> void:
	add_to_group("interactables")
	# 人类尺度（1.0）：底座约 1.5m 宽、总高约 3.5m
	scale = Vector3.ONE * 1.0
	var mat_dark := StandardMaterial3D.new()
	mat_dark.albedo_color = Color(0.16, 0.24, 0.3)

	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.9
	bm.bottom_radius = 1.05
	bm.height = 0.28
	bm.material = mat_dark
	base.mesh = bm
	base.position = Vector3(0, 0.14, 0)
	add_child(base)

	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.12
	pm.bottom_radius = 0.18
	pm.height = 2.5
	pm.material = mat_dark
	pole.mesh = pm
	pole.position = Vector3(0, 1.5, 0)
	add_child(pole)

	_top = MeshInstance3D.new()
	var tm := SphereMesh.new()
	tm.radius = 0.36
	tm.height = 0.72
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.35, 0.9, 1.0)
	tmat.emission_enabled = true
	tmat.emission = Color(0.3, 0.85, 1.0)
	tmat.emission_energy_multiplier = 3.0
	tm.material = tmat
	_top.mesh = tm
	_top.position = Vector3(0, 2.95, 0)
	add_child(_top)

	var label := Label3D.new()
	label.text = "能源信标" if not is_checkpoint else "存档信标"
	label.font = load("res://assets/ui/default_font.tres")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 36
	label.pixel_size = 0.0055
	label.modulate = Color(0.6, 0.95, 1.0)
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.position = Vector3(0, 3.6, 0)
	add_child(label)

	# 实体碰撞：信标底座 + 立柱（机甲不能穿过信标；交互半径 2.8m 仍可触发）
	var body := StaticBody3D.new()
	body.name = "BeaconBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.95
	cyl.height = 3.0
	cs.shape = cyl
	cs.position = Vector3(0, 1.5, 0)
	body.add_child(cs)
	add_child(body)


func _process(delta: float) -> void:
	_t += delta
	if _top != null:
		_top.position.y = 2.95 + sin(_t * 2.2) * 0.08
		_top.rotation.y += delta * 1.5


func get_prompt() -> String:
	if is_checkpoint:
		return "按 E 存档 · 打开能源信标"
	return "按 E 使用能源信标（传送）"


func interact(_player: Node) -> void:
	AudioManager.play_sfx_global("ui_click")
	if is_checkpoint:
		GameState.save_checkpoint(region_id)
		GameState.heal_full()
		GameState.toast("已存档并补给：%s" % GameState.region_name(region_id))
		FloatingText.spawn(get_parent(), global_position + Vector3(0, 3.4, 0), "已存档 · 生命能量回满", Color(0.5, 0.95, 1.0), 36)
	var main := get_tree().get_first_node_in_group("main")
	if main != null and main.has_method("open_beacon_menu"):
		main.open_beacon_menu()
