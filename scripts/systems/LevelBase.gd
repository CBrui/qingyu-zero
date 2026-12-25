extends Node3D
class_name LevelBase
## 关卡基类（技术文档 2.7）：搭环境、按 data/missions.json 生成点位、任务链与区域门。
##
## 主目标（完成即净化本区并开启区域门）：
##   · 普通区：按住 E 读条修复能源节点；怪物阻挠读条，任务链其余步骤为可选目标
##   · Boss 区：平息污染母巢

## 场地半宽（米）：新关卡是 96×96m 的独立小岛场景（assets/models/levels/level_s*.glb），
## 可玩区域为中心平地（地形高度约 0–3.5m，四周是 12–19m 山脊），围墙放在 ±30m。
const ARENA := 30.0
## 关卡 GLB（96×96m 完整场景：Terrain / DistantRim / SeaSurface / Rotor_* / Static_* 建筑）
const LEVEL_DIR := "res://assets/models/levels/"
const LEVEL_GLB := {
	"dock": "level_s1_dock.glb",
	"solar_array": "level_s2_solar.glb",
	"wind_slope": "level_s3_energy.glb",
	"nest": "level_s4_core.glb",
}
## 1m 可行走格 / 建筑障碍格（tools/level_map.py 从 GLB 生成）
const LEVEL_GRID_FILE := "res://assets/models/levels/level_grid.json"
## GLB 自带 SeaSurface 在 y=0，与中心平地（地形高度 0）共面；运行时下移露出地面
const SEA_DROP := -0.35
## 建筑碰撞：这些 Static_* 是纯装饰 / 低矮 / 水面，不生成 trimesh 碰撞
const NO_COLLISION_PREFIX := ["Static_rock", "Static_foliage", "Static_cloud", "Static_bay", "Static_road", "Static_line", "Static_curb", "Static_bark"]

var region_id: String = ""
var region: Dictionary = {}
var player: CharacterBody3D = null
var spawn_points: Dictionary = {}
var enemy_spawns: Array = []
var enemy_total: int = 0
var enemy_dead: int = 0
var pickups_total: int = 0
var pickups_taken: int = 0
var power_node: PowerNode = null
var needs_node: bool = true
var cleared: bool = false
var island_terrain: Node3D = null      # 关卡 GLB 实例（名字沿用旧字段，语义 = 关卡模型）
var island_collision: Node3D = null    # 碰撞容器（trimesh 碰撞体挂在各 MeshInstance 下）
var collider_stats: Dictionary = {}
var sea: MeshInstance3D = null
var ground_body: StaticBody3D = null
var mission_system: MissionSystem = null
var mission_layout: Dictionary = {}
var mission_sites: Array = []
var map_details: Node3D = null
var map_detail_stats: Dictionary = {}
var boss_defeated: bool = false
var _enemy_scene_cache: Dictionary = {}
var _rotors: Array = []                # [{node, axis, speed}] 风机 / 雷达 / 母巢环旋转装饰

# ---------- 主目标 / 增援 / 撤离 ----------
var primary_type: String = "repair"  # repair（修复能源节点）| boss（平息污染母巢）
var primary_text: String = "修复能源节点"
var primary_done: bool = false
var extraction_started: bool = false
var _reinforce_id: String = ""
var _reinforce_interval: float = 5.5
var _reinforce_count: int = 2
var _swarm_max_alive: int = 8
var _extraction_count: int = 4
var _wave_timer: float = 0.0


func _ready() -> void:
	region = GameState.regions_db.get(region_id, {})
	cleared = GameState.is_region_cleared(region_id)
	primary_done = cleared
	_build_environment()
	_build_level_model()
	# 任务地点 / 怪物 / 装备 / 门统一由 data/missions.json（新四关）驱动
	mission_system = MissionSystem.new()
	mission_system.setup(region_id)
	_apply_mission_layout()
	primary_type = "repair" if needs_node else "boss"
	primary_text = String(region.get("primary", "修复能源节点" if needs_node else "平息污染母巢"))
	boss_defeated = cleared and primary_type == "boss"
	var swarm: Dictionary = GameState.mission_cfg().get("swarm", {})
	_reinforce_id = String(region.get("reinforce", ""))
	_reinforce_interval = float(region.get("reinforce_interval", swarm.get("interval", 5.5)))
	_reinforce_count = int(region.get("reinforce_count", swarm.get("count", 2)))
	_swarm_max_alive = int(swarm.get("max_alive", 8))
	_extraction_count = int(swarm.get("extraction_count", 4))
	_build_layout()
	_build_map_details()
	_spawn_player()
	_spawn_enemies()
	_sync_missions()
	_check_ready()


# =====================================================================
# 子类覆盖
# =====================================================================

func _build_layout() -> void:
	## 子类可选：只放额外剧情 / 装饰，玩法点位已由 _apply_mission_layout() 生成
	pass


func _on_site_interacted(_site_id: String, _player: Node) -> void:
	## 任务地标被校准后调用（子类可覆盖弹对话 / 记剧情）
	pass


func _ground_color() -> Color:
	return Color(0.16, 0.22, 0.26)


func _sky_color() -> Color:
	return Color(0.04, 0.07, 0.1)


func _fog_color() -> Color:
	return Color(0.3, 0.42, 0.48)


func _on_boss_defeated() -> void:
	pass


# =====================================================================
# 环境
# =====================================================================

func _build_environment() -> void:
	var sky_col := _sky_color()
	var fog_col := _fog_color()
	var env := Environment.new()
	# 天空：程序化天空（天顶 = 区域主色、地平线 = 雾色），比纯色背景更有层次
	# 地平线 / 雾色：区域雾色压暗（FILMIC 色调映射会把中间调提亮，压暗后天空与远海才是深色）
	var horizon: Color = fog_col.darkened(0.66)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = sky_col.lightened(0.06)
	sky_mat.sky_horizon_color = horizon
	sky_mat.sky_curve = 0.12
	sky_mat.ground_horizon_color = horizon.darkened(0.12)
	sky_mat.ground_bottom_color = sky_col
	sky_mat.ground_curve = 0.08
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.12
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.76, 0.86)
	env.ambient_light_energy = 0.26
	env.fog_enabled = true
	env.fog_light_color = horizon
	env.fog_density = 0.0018  # 96×96m 小岛场景：薄雾把远山 / 远景收进画面层次
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.86
	# 泛光：发光道具 / 能量场 / 信标有柔光（SSAO 实测会把天空整体提亮、冲淡区域配色，不启用）
	env.glow_enabled = true
	env.glow_intensity = 0.15
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.45
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0  # 96×96m 小岛：阴影覆盖整片可玩区与山脊
	add_child(sun)

	# 四周围墙（看不见的兜底墙；地形山脊与建筑碰撞由 _build_level_model 生成）
	_add_wall(Vector3(ARENA * 2.0, 8.0, 1.0), Vector3(0, 4.0, -ARENA))
	_add_wall(Vector3(ARENA * 2.0, 8.0, 1.0), Vector3(0, 4.0, ARENA))
	_add_wall(Vector3(1.0, 8.0, ARENA * 2.0), Vector3(-ARENA, 4.0, 0))
	_add_wall(Vector3(1.0, 8.0, ARENA * 2.0), Vector3(ARENA, 4.0, 0))


# =====================================================================
# 海水材质（替换 GLB 自带 SeaSurface 的纯色海面）
# =====================================================================

const SEA_SHADER := "res://assets/shaders/water.gdshader"


func make_sea_material() -> ShaderMaterial:
	## 按区域配色生成海水材质：深水 = 地面色压暗，浅水 = 雾色混地面色，高光 = 雾色提亮
	var mat := ShaderMaterial.new()
	mat.shader = load(SEA_SHADER)
	# 以「深海蓝」为基底，混入区域配色（污染的区偏红 / 偏紫，但整体仍然读作海水）
	var deep: Color = _ground_color().darkened(0.68).lerp(Color(0.02, 0.07, 0.11), 0.5)
	var shallow: Color = _fog_color().darkened(0.62).lerp(_ground_color(), 0.3).lerp(Color(0.06, 0.2, 0.26), 0.4)
	mat.set_shader_parameter("deep_color", Vector3(deep.r, deep.g, deep.b))
	mat.set_shader_parameter("shallow_color", Vector3(shallow.r, shallow.g, shallow.b))
	var glint: Color = _fog_color().lightened(0.45).lerp(Color(0.75, 0.9, 1.0), 0.5)
	mat.set_shader_parameter("glint_color", Vector3(glint.r, glint.g, glint.b))
	return mat


# =====================================================================
# 关卡模型（96×96m 小岛 GLB：地形 / 远景 / 海面 / 风机 / 建筑）
# =====================================================================

static var _walk_cache: Dictionary = {}


func _build_level_model() -> void:
	## 实例化本关 GLB（assets/models/levels/level_s*.glb）：
	##   · Terrain → trimesh 地形碰撞（玩家 / 敌人在真实起伏地面上行走）；
	##   · Static_* 建筑 → trimesh 碰撞（树 / 草 / 云 / 岩石 / 道路 / 路缘不生成，避免卡人）；
	##   · SeaSurface → 动态海水材质并下移 SEA_DROP（GLB 自带海面在 y=0，与中心平地共面）；
	##   · Rotor_* → 记录到 _rotors，_process 里绕自身轴旋转（风机 / 雷达 / 母巢环）。
	var glb_name: String = String(LEVEL_GLB.get(region_id, ""))
	if glb_name == "":
		return
	var path := LEVEL_DIR + glb_name
	if not ResourceLoader.exists(path):
		push_error("缺少关卡模型：" + path)
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var model := packed.instantiate() as Node3D
	model.name = "LevelModel"
	add_child(model)
	island_terrain = model
	var col_root := Node3D.new()
	col_root.name = "IslandCollision"
	add_child(col_root)
	island_collision = col_root
	var n_terrain := 0
	var n_build := 0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_i := mi as MeshInstance3D
		var nm := String(mesh_i.name)
		var mesh := mesh_i.mesh
		if mesh == null:
			continue
		if nm == "SeaSurface":
			mesh_i.material_override = make_sea_material()
			mesh_i.position.y = SEA_DROP
			mesh_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sea = mesh_i
			continue
		if nm == "Static_cloud":
			# 3d66 素材的白色云块（y 30–53m）会盖住小岛天空，隐藏
			mesh_i.visible = false
			continue
		if nm == "DistantRim":
			mesh_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		mesh_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var want_col := false
		if nm == "Terrain":
			want_col = true
			n_terrain += 1
		elif nm.begins_with("Static_") and not _no_collision(nm):
			want_col = true
			n_build += 1
		if want_col:
			mesh_i.create_trimesh_collision()
			var sb := mesh_i.get_child(mesh_i.get_child_count() - 1) as StaticBody3D
			if sb != null:
				sb.collision_layer = 1
				sb.collision_mask = 0
				sb.name = "Col_" + nm
				mesh_i.remove_child(sb)
				col_root.add_child(sb)
	collider_stats = {"terrain": n_terrain, "buildings": n_build, "meshes": n_terrain + n_build}
	# 风机 / 雷达 / 母巢环：收集可旋转部件
	for c in model.get_children():
		if c is Node3D and String(c.name).begins_with("Rotor_"):
			_setup_rotor(c as Node3D)


func _no_collision(nm: String) -> bool:
	for p in NO_COLLISION_PREFIX:
		if nm.begins_with(p):
			return true
	return false


func _setup_rotor(rotor: Node3D) -> void:
	## 解析 Rotor_<轴>_<速度×100>_<名字>（如 Rotor_z_075_DockWT：绕 Z 轴 0.75 rad/s）。
	## 两类结构：
	##   · 容器节点 + 若干 Part_* 子网格（风机 / 雷达）：绕节点原点旋转；
	##   · 单个 MeshInstance3D（母巢环 / 观测台光环，顶点用绝对坐标）：包一层 pivot 绕网格中心转。
	var parts := String(rotor.name).split("_")
	if parts.size() < 3:
		return
	var axis := Vector3.UP
	if parts[1] == "z":
		axis = Vector3.BACK
	elif parts[1] == "y":
		axis = Vector3.UP
	else:
		return
	var speed: float = float(parts[2]) / 100.0
	if rotor is MeshInstance3D:
		var mi := rotor as MeshInstance3D
		if mi.mesh == null:
			return
		var center: Vector3 = mi.mesh.get_aabb().get_center()
		var parent := mi.get_parent()
		if parent == null:
			return
		var pivot := Node3D.new()
		pivot.name = "Pivot_" + String(mi.name)
		parent.add_child(pivot)
		pivot.position = mi.position + center
		mi.position = -center
		parent.remove_child(mi)
		pivot.add_child(mi)
		_rotors.append({"node": pivot, "axis": axis, "speed": speed})
		return
	var center := Vector3.ZERO
	var n := 0
	for ch in rotor.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null:
			center += (ch as MeshInstance3D).mesh.get_aabb().get_center()
			n += 1
	if n == 0:
		return
	center /= float(n)
	if center.length() > 0.3:
		# 部件顶点用绝对坐标（父节点无 translation）→ 把枢轴移到部件中心，初始画面不变
		rotor.position += center
		for ch in rotor.get_children():
			if ch is Node3D:
				(ch as Node3D).position -= center
	_rotors.append({"node": rotor, "axis": axis, "speed": speed})


func _process(delta: float) -> void:
	for r in _rotors:
		var nd := r.get("node") as Node3D
		if nd == null or not is_instance_valid(nd):
			continue
		nd.rotate_object_local(r.get("axis", Vector3.UP), float(r.get("speed", 0.5)) * delta)


func _walk_set(rid: String) -> Dictionary:
	## 1m 可行走格集合（来自 assets/models/levels/level_grid.json，由 tools/level_map.py 从 GLB 生成）。
	if _walk_cache.has(rid):
		return _walk_cache[rid]
	var cells := {}
	var f := FileAccess.open(LEVEL_GRID_FILE, FileAccess.READ)
	if f != null:
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			for c in (parsed as Dictionary).get("levels", {}).get(rid, {}).get("walk", []):
				cells[Vector2i(int(c[0]), int(c[1]))] = true
	_walk_cache[rid] = cells
	return cells


func is_walkable(x: float, z: float) -> bool:
	## 该点是否在可玩陆地上（不在海里 / 山坡 / 建筑障碍格）。玩家 / 怪物的移动用它做兜底：
	## 即使高速冲刺或碰撞缝隙穿过去，也不会出现「机甲在海面上行走」。
	var ws := _walk_set(region_id)
	if ws.is_empty():
		return true
	return ws.has(Vector2i(int(floor(x)), int(floor(z))))


func _add_wall(size: Vector3, pos: Vector3) -> StaticBody3D:
	## 场地边界：只留碰撞（看不见的墙），不画 6m 高的灰墙 ——
	## 地形已经铺到场地外，画出来的墙会横切岛屿、非常出戏。
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	return body


# =====================================================================
# 建模小工具
# =====================================================================

func make_material(color: Color, emission: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func add_box_visual(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emission: float = 0.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = make_material(color, emission)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func add_cylinder_visual(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color, emission: float = 0.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.material = make_material(color, emission)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func add_sphere_visual(parent: Node3D, radius: float, pos: Vector3, color: Color, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = make_material(color, emission)
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_box_collider(parent: Node3D, size: Vector3, pos: Vector3, color: Color = Color(0.22, 0.26, 0.3), rot: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation = rot
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = make_material(color)
	mi.mesh = mesh
	body.add_child(mi)
	parent.add_child(body)
	return body


# =====================================================================
# 地图细节（纯视觉，不参与碰撞）
# =====================================================================

func _build_map_details() -> void:
	## 新关卡场景自带建筑 / 道路 / 风机 / 浮标 / 运维船，这里只补两样：
	##   · 出生点 → 首个任务地标：贴地导向光带 + 地面「>」箭头（创意文档 4.2 地图可读性）；
	##   · 统计可旋转部件（Rotor_* 风机 / 雷达 / 母巢环，见 _setup_rotor）。
	## 全部是 MeshInstance3D 视觉节点，无碰撞体。
	var root := Node3D.new()
	root.name = "MapDetails"
	add_child(root)
	map_details = root
	map_detail_stats = {"guides": _build_guide_marks(root), "rotors": _rotors.size()}


func _signal_color() -> Color:
	## 污染区警示橙 / 净化区安全青（创意文档 4.1）
	return Color(0.35, 0.82, 0.9) if cleared else Color(0.95, 0.42, 0.16)


func _guide_target() -> Vector3:
	## 导向终点：首个任务地标，没有地标时退到区域门
	for s in mission_layout.get("sites", []):
		return _v3(s.get("pos", []))
	var gate: Variant = mission_layout.get("gate", null)
	if gate is Dictionary:
		return _v3((gate as Dictionary).get("pos", []))
	return Vector3.ZERO


func _build_guide_marks(root: Node3D) -> int:
	## 出生点 → 首个任务地标：贴地光带 + 地面「>」箭头（1:1 人类尺度，4.2 地图可读性）
	var from: Vector3 = spawn_points.get("start", Vector3.ZERO)
	var target := _guide_target()
	var delta := target - from
	var dist: float = Vector2(delta.x, delta.z).length()
	if dist < 2.0:
		return 0
	var dir := Vector3(delta.x / dist, 0.0, delta.z / dist)
	var yaw: float = atan2(dir.x, dir.z)
	var col := Color(0.3, 0.85, 0.95) if cleared else Color(0.95, 0.68, 0.28)
	var n: int = mini(int(dist / 1.4), 30)
	for i in range(1, n + 1):
		var p: Vector3 = from + dir * (float(i) * dist / float(n + 1))
		add_box_visual(root, Vector3(0.26, 0.05, 0.72), Vector3(p.x, 0.06, p.z), col, 0.9, Vector3(0, yaw, 0))
	var ap: Vector3 = from + dir * 1.6
	add_box_visual(root, Vector3(0.12, 0.05, 0.62), Vector3(ap.x, 0.07, ap.z), col, 1.1, Vector3(0, yaw, 0))
	var side := Vector3(dir.z, 0.0, -dir.x)
	for s in [-1.0, 1.0]:
		var q: Vector3 = ap - dir * 0.26 + side * (s * 0.2)
		add_box_visual(root, Vector3(0.1, 0.05, 0.42), Vector3(q.x, 0.07, q.z), col, 1.1, Vector3(0, yaw + s * 0.75, 0))
	return n + 3


# =====================================================================
# 任务地点（新四关 → data/missions.json → 关卡局部坐标）
# =====================================================================

func _v3(p: Variant, y_offset: float = 0.0) -> Vector3:
	## 数据里的点位坐标：新四关用 [x, y, z]（y = 地形高度，tools/level_map.py 采样写入），
	## 也兼容旧的 [x, z]（y 取 y_offset）
	if p is Array and p.size() >= 3:
		return Vector3(float(p[0]), float(p[1]) + y_offset, float(p[2]))
	if p is Array and p.size() == 2:
		return Vector3(float(p[0]), y_offset, float(p[1]))
	return Vector3.ZERO


func _apply_mission_layout() -> void:
	## 由 missions.json 生成全部玩法点位：出生 / 信标 / 怪物 / 装备 / 能源节点 / 门 / 任务地标。
	## 关卡脚本不再硬编码坐标，改点位只需改策划数据（tools/level_map.py --check 可复核）。
	mission_layout = GameState.mission_data(region_id)
	if mission_layout.is_empty():
		push_error("缺少任务布局：" + region_id)
		return
	var spawn_d: Dictionary = mission_layout.get("spawn", {})
	var beacon_d: Dictionary = mission_layout.get("beacon", {})
	var checkpoint_d: Dictionary = mission_layout.get("checkpoint", {})
	add_spawn("start", _v3(spawn_d.get("pos", []), 0.05))
	add_spawn("beacon", _v3(beacon_d.get("pos", []), 0.05))
	add_spawn("checkpoint", _v3(checkpoint_d.get("pos", []), 0.05))
	if bool(mission_layout.get("beacon_entity", false)):
		add_beacon(region_id, _v3(beacon_d.get("pos", [])), bool(mission_layout.get("beacon_checkpoint", false)))
	for e in mission_layout.get("enemies", []):
		add_enemy_spawn(String(e.get("id", "")), _v3(e.get("pos", [])))
	for p in mission_layout.get("pickups", []):
		add_equipment_pickup(String(p.get("id", "")), _v3(p.get("pos", [])), String(p.get("region", "")))
	needs_node = bool(mission_layout.get("needs_node", false))
	if needs_node:
		add_power_node(_v3(mission_layout.get("power_node", {}).get("pos", [])))
	var gate: Variant = mission_layout.get("gate", null)
	if gate is Dictionary:
		add_gate(String(mission_layout.get("gate_target", "")), _v3(gate.get("pos", [])))
	for s in mission_layout.get("sites", []):
		var site: MissionSite = MissionSite.new()
		site.setup_site(s, self)
		site.name = "Site_" + String(s.get("id", ""))
		site.position = _v3(s.get("pos", []))
		add_child(site)
		mission_sites.append(site)
		if GameState.is_site_done(String(s.get("id", ""))):
			site.call_deferred("mark_done")


func _sync_missions() -> void:
	## 把实时玩法状态同步到任务链：计数型目标允许提前达成，轮到该步时自动结算
	if mission_system == null:
		return
	mission_system.set_condition("node", (not needs_node) or GameState.is_node_restarted(region_id))
	mission_system.set_condition("clear", enemy_dead >= enemy_total)
	mission_system.set_condition("recover", pickups_taken >= pickups_total)
	mission_system.set_condition("boss", boss_defeated)
	for c in mission_system.chain:
		var sid := String(c.get("site", ""))
		if sid != "":
			mission_system.set_condition(String(c.get("id", "")), GameState.is_site_done(sid))
	mission_system.sync()
	if cleared:
		# 重进已净化区域：任务链直接显示为全部完成，不要求重做
		for c in mission_system.chain:
			mission_system.set_condition(String(c.get("id", "")), true)
		mission_system.sync()


func complete_mission_site(site_id: String, site: Node = null) -> void:
	GameState.complete_site(site_id)
	if site != null and is_instance_valid(site) and site.has_method("mark_done"):
		site.mark_done()
	var e: Dictionary = mission_system.entry(site_id)
	GameState.toast("已完成：%s" % String(e.get("label", site_id)))
	_check_ready()
	_on_site_interacted(site_id, player)


# =====================================================================
# 关卡元素
# =====================================================================

func add_spawn(hint: String, pos: Vector3) -> void:
	spawn_points[hint] = pos


func add_enemy_spawn(id: String, pos: Vector3) -> void:
	enemy_spawns.append({"id": id, "pos": pos})


func add_gate(target: String, pos: Vector3, gap: float = 6.0) -> void:
	var gate: RegionGate = preload("res://scenes/props/RegionGate.tscn").instantiate()
	gate.setup(target, Vector3(gap, 4.4, 0.9))
	gate.position = pos
	add_child(gate)
	# 门两侧的墙：从门洞边缘一直补到场地边界（按门的位置算，门不在 x=0 时也能对齐）
	var left_end: float = pos.x - gap * 0.5
	var right_start: float = pos.x + gap * 0.5
	if left_end > -ARENA:
		var lw: float = left_end + ARENA
		_add_wall(Vector3(lw, 6.0, 1.0), Vector3(-ARENA + lw * 0.5, 3.0, pos.z))
	if right_start < ARENA:
		var rw: float = ARENA - right_start
		_add_wall(Vector3(rw, 6.0, 1.0), Vector3(right_start + rw * 0.5, 3.0, pos.z))


func add_beacon(rid: String, pos: Vector3, checkpoint: bool = false) -> void:
	var beacon: Beacon = preload("res://scenes/props/Beacon.tscn").instantiate()
	beacon.setup(rid, checkpoint)
	beacon.position = pos
	add_child(beacon)


func add_power_node(pos: Vector3) -> void:
	var node: PowerNode = preload("res://scenes/props/PowerNode.tscn").instantiate()
	node.setup(region_id, float(region.get("repair_time", 0.0)))
	node.position = pos
	add_child(node)
	node.restarted.connect(_on_node_restarted)
	node.repair_started.connect(_on_repair_started)
	node.repair_interrupted.connect(_on_repair_interrupted)
	power_node = node


func add_equipment_pickup(item_id: String, pos: Vector3, rid: String = "") -> void:
	pickups_total += 1
	# 已经拿到过的装备不再刷新，并直接计入「已拾取」
	if item_id != "" and GameState.equipped.has(item_id):
		pickups_taken += 1
		return
	var eq: EquipmentPickup = preload("res://scenes/props/Equipment.tscn").instantiate()
	eq.setup(item_id, rid)
	eq.position = pos
	eq.picked_up.connect(_on_pickup_taken)
	add_child(eq)


func _on_pickup_taken(_item_id: String) -> void:
	pickups_taken += 1
	_check_ready()


func _on_node_restarted(_node: Node) -> void:
	primary_done = true
	_check_ready()


func _on_repair_started(_node: Node) -> void:
	if _wave_timer <= 0.0:
		_wave_timer = _reinforce_interval


func _on_repair_interrupted(_node: Node, _reason: String) -> void:
	pass


func is_primary_done() -> bool:
	## 主目标：修复能源节点（Boss 区为平息污染母巢）
	if cleared or primary_done:
		return true
	if needs_node:
		return GameState.is_node_restarted(region_id)
	return boss_defeated


func is_advance_ready() -> bool:
	## 通行只看主目标；任务链其余步骤（地标 / 清怪 / 回收装备）为可选目标
	return is_primary_done()


func _check_ready() -> void:
	_sync_missions()
	if not cleared and is_advance_ready():
		_clear_region()


func get_objectives() -> Dictionary:
	## 给 HUD 左侧「任务目标」面板：主目标 / 可选任务 / 装备回收 / 威胁
	var ppos: Array = []
	if player != null and is_instance_valid(player):
		ppos = [player.global_position.x, player.global_position.z]
	var progress: float = 0.0
	var repairing: bool = false
	var interrupted: bool = false
	var interference: int = 0
	var speed_scale: float = 1.0
	if power_node != null and is_instance_valid(power_node):
		progress = power_node.repair_progress
		repairing = power_node.is_repairing()
		interrupted = power_node.is_interrupted()
		interference = power_node.get_interference_count()
		speed_scale = power_node.get_speed_scale()
	elif not needs_node:
		progress = 1.0 if is_primary_done() else 0.0
	var optional_active: Dictionary = {}
	var optional_done: int = 0
	var optional_total_steps: int = 0
	if mission_system != null:
		for m in mission_system.entries():
			var mtype: String = String(m.get("type", ""))
			if mtype == "restart" or mtype == "boss":
				continue
			optional_total_steps += 1
			if bool(m.get("done", false)):
				optional_done += 1
			elif bool(m.get("active", false)) and optional_active.is_empty():
				optional_active = m
	return {
		"region": region_id,
		"region_name": GameState.region_name(region_id),
		"title": mission_system.title if mission_system != null else "",
		"missions": mission_system.entries() if mission_system != null else [],
		"player_pos": ppos,
		"primary_type": primary_type,
		"primary_text": primary_text,
		"primary_done": is_primary_done(),
		"repair_progress": progress,
		"repairing": repairing,
		"interrupted": interrupted,
		"interference_count": interference,
		"repair_speed_scale": speed_scale,
		"optional_active": optional_active,
		"optional_steps_done": optional_done,
		"optional_steps_total": optional_total_steps,
		"optional_done": pickups_taken,
		"optional_total": pickups_total,
		"enemies_alive": maxi(0, enemy_total - enemy_dead),
		"enemies_total": enemy_total,
		"enemies_dead": enemy_dead,
		"enemies_done": enemy_dead,
		"pickups_done": pickups_taken,
		"pickups_total": pickups_total,
		"needs_node": needs_node,
		"node_done": (not needs_node) or GameState.is_node_restarted(region_id),
		"ready": is_primary_done(),
		"cleared": cleared,
	}


func add_terminal(pos: Vector3, prompt: String, action: Callable, color: Color = Color(0.3, 0.75, 0.95)) -> Interactable:
	var t := Interactable.new()
	t.prompt_text = prompt
	t.action = action
	t.position = pos
	# 终端外观：人类尺度（1.0，高约 1.4m）
	t.scale = Vector3.ONE * 1.0
	add_child(t)
	# 终端外观：底座 + 屏幕 + 发光
	add_box_visual(t, Vector3(1.2, 1.4, 0.4), Vector3(0, 0.7, 0), Color(0.16, 0.2, 0.26))
	add_box_visual(t, Vector3(0.9, 0.6, 0.08), Vector3(0, 1.15, 0.24), color, 1.8)
	add_box_visual(t, Vector3(0.12, 0.1, 0.12), Vector3(0, 1.5, 0.0), color, 2.0)
	return t


func add_turbine(pos: Vector3, s: float = 1.0) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	add_cylinder_visual(root, 0.28 * s, 7.0 * s, Vector3(0, 3.5 * s, 0), Color(0.86, 0.9, 0.92))
	add_sphere_visual(root, 0.45 * s, Vector3(0, 7.0 * s, 0), Color(0.3, 0.42, 0.48))
	for i in 3:
		var ang: float = TAU * float(i) / 3.0
		add_box_visual(root, Vector3(0.35 * s, 3.2 * s, 0.08 * s),
			Vector3(cos(ang) * 1.4 * s, 7.0 * s + sin(ang) * 1.4 * s, 0.35 * s),
			Color(0.9, 0.95, 0.97), 0.0, Vector3(0, 0, ang - PI * 0.5))
	add_box_collider(root, Vector3(0.8 * s, 6.0 * s, 0.8 * s), Vector3(0, 3.0 * s, 0), Color(0.86, 0.9, 0.92))


func add_solar_panel(pos: Vector3, yaw: float = 0.0) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	add_box_visual(root, Vector3(3.2, 0.14, 2.0), Vector3(0, 1.05, 0), Color(0.1, 0.2, 0.42), 0.25, Vector3(deg_to_rad(-28), 0, 0))
	add_cylinder_visual(root, 0.09, 1.0, Vector3(-1.2, 0.5, 0), Color(0.4, 0.44, 0.48))
	add_cylinder_visual(root, 0.09, 1.0, Vector3(1.2, 0.5, 0), Color(0.4, 0.44, 0.48))
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(0, 1.0, 0)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.2, 1.0, 2.0)
	cs.shape = box
	body.add_child(cs)
	root.add_child(body)


# =====================================================================
# 玩家 / 敌人
# =====================================================================

func _spawn_player() -> void:
	var packed: PackedScene = load("res://scenes/player/Player.tscn")
	player = packed.instantiate()
	var hint: String = GameState.spawn_hint
	var pos: Vector3 = spawn_points.get(hint, spawn_points.get("start", Vector3(0, 0.05, 8)))
	player.position = pos
	add_child(player)


func _enemy_scene(id: String) -> PackedScene:
	if _enemy_scene_cache.has(id):
		return _enemy_scene_cache[id]
	var path := ""
	match id:
		"drone":
			path = "res://scenes/enemies/Drone.tscn"
		"wisp":
			path = "res://scenes/enemies/Wisp.tscn"
		"capacitor_beast":
			path = "res://scenes/enemies/CapacitorBeast.tscn"
		"nest_boss":
			path = "res://scenes/enemies/NestBoss.tscn"
	if path == "":
		push_error("未知敌人 id：" + id)
		return null
	var packed: PackedScene = load(path)
	_enemy_scene_cache[id] = packed
	return packed


func _spawn_enemies() -> void:
	enemy_total = enemy_spawns.size()
	enemy_dead = 0
	if cleared:
		enemy_dead = enemy_total
		return
	for s in enemy_spawns:
		_spawn_enemy_at(String(s.id), s.pos)


func _spawn_enemy_at(id: String, pos: Vector3) -> EnemyBase:
	var packed := _enemy_scene(id)
	if packed == null:
		return null
	var e: EnemyBase = packed.instantiate()
	e.setup(id, region_id)
	e.position = pos
	add_child(e)
	e.died.connect(_on_enemy_died)
	return e


func _physics_process(delta: float) -> void:
	## 修复读条期间：按区域配置周期性刷出增援，拖慢/打断修复
	if cleared or _reinforce_id == "":
		return
	if power_node == null or not is_instance_valid(power_node) or not power_node.is_repairing():
		return
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_wave_timer = _reinforce_interval
		_spawn_wave(_reinforce_count)


func _spawn_wave(count: int) -> int:
	if _reinforce_id == "" or count <= 0:
		return 0
	var room: int = maxi(0, _swarm_max_alive - _alive_enemy_count())
	var n: int = mini(count, room)
	for i in n:
		var e := _spawn_enemy_at(_reinforce_id, _random_spawn_pos())
		if e != null:
			enemy_total += 1
	return n


func _alive_enemy_count() -> int:
	var n: int = 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and not bool(e.get("dead")):
			n += 1
	return n


func _random_spawn_pos() -> Vector3:
	var center := Vector3.ZERO
	if power_node != null and is_instance_valid(power_node):
		center = power_node.global_position
	elif player != null and is_instance_valid(player):
		center = player.global_position
	for _attempt in 20:
		var ang: float = GameState.rng.randf_range(0.0, TAU)
		var rad: float = GameState.rng.randf_range(7.0, 13.0)
		var p := center + Vector3(cos(ang) * rad, center.y + 0.05, sin(ang) * rad)
		if absf(p.x) > ARENA - 3.0 or absf(p.z) > ARENA - 3.0:
			continue
		if player != null and is_instance_valid(player) and p.distance_to(player.global_position) < 8.0:
			continue
		return p
	return Vector3(clampf(center.x + 12.0, -ARENA + 3.0, ARENA - 3.0), 0.05,
		clampf(center.z, -ARENA + 3.0, ARENA - 3.0))


func _on_enemy_died(e: Node) -> void:
	enemy_dead += 1
	if String(e.get("enemy_id")) == "nest_boss":
		boss_defeated = true
		primary_done = true
	_check_ready()
	if String(e.get("enemy_id")) == "nest_boss":
		_on_boss_defeated()


func _start_extraction_surge() -> void:
	## 主目标完成后：撤离警报波
	if extraction_started or primary_type == "boss" or _reinforce_id == "" or _extraction_count <= 0:
		return
	extraction_started = true
	_spawn_wave(_extraction_count)


func _clear_region() -> void:
	if cleared:
		return
	cleared = true
	primary_done = true
	GameState.clear_region(region_id)
	GameState.repair_active = false
	if mission_system != null:
		_sync_missions()
	if primary_type == "boss":
		GameState.toast("「%s」已平息" % GameState.region_name(region_id))
	else:
		GameState.toast("「%s」已修复 · 区域门开启" % GameState.region_name(region_id))
	if player != null and is_instance_valid(player):
		var done_text: String = "污染母巢已平息" if primary_type == "boss" else "主目标完成"
		FloatingText.spawn(self, player.global_position + Vector3(0, 2.6, 0), done_text, Color(0.45, 0.95, 1.0), 44)
	_start_extraction_surge()
