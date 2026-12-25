extends Interactable
class_name MissionSite
## 任务地标（巡检 / 剧情终端）：按整岛地图分配到具体位置，靠近后按 E 完成当前任务步骤。
## 未轮到的地标会提示「先完成当前任务」，已完成地标不再可交互。

const FONT_PATH := "res://assets/ui/default_font.tres"

var site_id: String = ""
var site_name: String = ""
var detail: String = ""
var kind: String = "survey"
var island_pos: Array = []
var level: Node = null
var _core: MeshInstance3D
var _core_mat: StandardMaterial3D
var _label: Label3D
var _t: float = 0.0
var _done: bool = false


func setup_site(def: Dictionary, p_level: Node) -> void:
	site_id = String(def.get("id", ""))
	site_name = String(def.get("name", site_id))
	detail = String(def.get("detail", ""))
	kind = String(def.get("kind", "survey"))
	island_pos = def.get("island_pos", [])
	level = p_level
	# 人类尺度交互距离（与 Beacon / Equipment / PowerNode 一致）
	radius = 2.8


func _ready() -> void:
	add_to_group("interactables")
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.14, 0.2, 0.26)
	dark.metallic = 0.5

	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.55
	bm.bottom_radius = 0.7
	bm.height = 0.22
	bm.material = dark
	base.mesh = bm
	base.position = Vector3(0, 0.11, 0)
	add_child(base)

	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.1
	pm.bottom_radius = 0.16
	pm.height = 1.1
	pm.material = dark
	pole.mesh = pm
	pole.position = Vector3(0, 0.7, 0)
	add_child(pole)

	_core = MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.24
	cm.height = 0.48
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(1.0, 0.72, 0.3)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(1.0, 0.6, 0.25)
	_core_mat.emission_energy_multiplier = 2.4
	cm.material = _core_mat
	_core.mesh = cm
	_core.position = Vector3(0, 1.5, 0)
	add_child(_core)

	_label = Label3D.new()
	_label.text = site_name
	_label.font = load(FONT_PATH)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 30
	_label.pixel_size = 0.0045
	_label.modulate = Color(0.95, 0.88, 0.65)
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.8)
	_label.position = Vector3(0, 2.0, 0)
	add_child(_label)

	# 实体碰撞：终端基座 + 立柱（机甲不能穿过任务地标；交互半径 2.8m 仍可正常触发）
	var body := StaticBody3D.new()
	body.name = "SiteBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.62
	cyl.height = 1.8
	cs.shape = cyl
	cs.position = Vector3(0, 0.9, 0)
	body.add_child(cs)
	add_child(body)


func _process(delta: float) -> void:
	_t += delta
	if _core != null:
		_core.position.y = 1.5 + sin(_t * 2.4) * 0.07
		_core.rotation.y += delta * 1.2


func get_prompt() -> String:
	if level == null or level.mission_system == null:
		return ""
	if level.mission_system.is_done(site_id):
		return ""
	if not level.mission_system.is_active(site_id):
		return "%s · 先完成：%s" % [site_name, level.mission_system.active_label()]
	var verb: String = "校准" if kind == "survey" else "读取"
	return "按 E %s · %s" % [verb, site_name]


func interact(_player: Node) -> void:
	if level == null or level.mission_system == null:
		return
	if level.mission_system.is_done(site_id):
		GameState.toast("「%s」已校准" % site_name)
		return
	if not level.mission_system.is_active(site_id):
		GameState.toast("先完成：%s" % level.mission_system.active_label())
		return
	AudioManager.play_sfx_global("powerup", -3.0)
	level.complete_mission_site(site_id, self)


func mark_done() -> void:
	_done = true
	if _core_mat != null:
		_core_mat.albedo_color = Color(0.35, 0.95, 0.7)
		_core_mat.emission = Color(0.3, 0.9, 0.65)
		_core_mat.emission_energy_multiplier = 1.4
	if _label != null:
		_label.modulate = Color(0.55, 0.9, 0.75)
		_label.text = site_name + " √"
