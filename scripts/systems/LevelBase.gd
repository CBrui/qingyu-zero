extends Node3D
class_name LevelBase
## 关卡基类（技术文档 2.7）：搭环境、按 data/missions.json 生成点位、任务链与区域门。
##
## 主目标（完成即净化本区并开启区域门）：
##   · 普通区：按住 E 读条修复能源节点；怪物阻挠读条，任务链其余步骤为可选目标
##   · Boss 区：平息污染母巢

## 场地半宽（米）：2026-12-25 比例修正后全岛整体放大 3 倍（原 ±24m → ±72m），
## 建筑（仓库 ~6.3m、储能主厂房 ~8.9m、母巢 ~17.8m）与 1.9m 机甲的尺寸比例恢复正常。
const ARENA := 72.0
## 地图细节（导向光带 / 岸线灯 / 运维艇 / 风机剪影 / 检修平台）相对基准版本的放大倍数，
## 与地形 / 建筑同比例放大，避免装饰物在放大的岛上看成「玩具」。
const WORLD_K := 3.0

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
var island_terrain: Node3D = null
var island_collision: StaticBody3D = null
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
	_build_island_terrain()
	_build_island_collision()
	# 任务地点 / 怪物 / 装备 / 门统一由 data/missions.json（整岛地图）驱动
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
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_light_color = horizon
	env.fog_density = 0.0013  # 场地放大 3 倍后按同样通透度下调（0.004 / 3）
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# 泛光：发光道具 / 能量场 / 信标有柔光（SSAO 实测会把天空整体提亮、冲淡区域配色，不启用）
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0  # 场地放大到 ±72m 后阴影仍覆盖视野
	add_child(sun)

	# 地面碰撞（看不见的平地：玩家 / 敌人行走面，地形与海面只做视觉）
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ARENA * 2.0, 1.0, ARENA * 2.0)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	# 没有地形模型时（兜底）才画一块平地
	if not ResourceLoader.exists(_terrain_path()):
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(ARENA * 2.0, 1.0, ARENA * 2.0)
		mesh.material = make_material(_ground_color())
		mi.mesh = mesh
		mi.position = Vector3(0, -0.85, 0)
		ground.add_child(mi)
	add_child(ground)
	ground_body = ground

	# 海面（动态海水着色器）
	_build_sea()

	# 四周围墙（看不见，兜底用：地形边缘还有岸线围墙，见 _build_island_collision）
	_add_wall(Vector3(ARENA * 2.0, 6.0, 1.0), Vector3(0, 3.0, -ARENA))
	_add_wall(Vector3(ARENA * 2.0, 6.0, 1.0), Vector3(0, 3.0, ARENA))
	_add_wall(Vector3(1.0, 6.0, ARENA * 2.0), Vector3(-ARENA, 3.0, 0))
	_add_wall(Vector3(1.0, 6.0, ARENA * 2.0), Vector3(ARENA, 3.0, 0))


# =====================================================================
# 海面
# =====================================================================

const SEA_Y := -0.32
const SEA_SIZE := 900.0
const SEA_SHADER := "res://assets/shaders/water.gdshader"


func _build_sea() -> void:
	var water := MeshInstance3D.new()
	water.name = "Sea"
	var plane := PlaneMesh.new()
	plane.size = Vector2(SEA_SIZE, SEA_SIZE)
	water.mesh = plane
	water.material_override = make_sea_material()
	water.position = Vector3(0, SEA_Y, 0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	sea = water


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
# 大地图地形（整座岛按地形切成 5 个区域，见 tools/slice_island.py）
# =====================================================================

const ISLAND_TERRAIN_DIR := "res://assets/models/island/regions/"
const ISLAND_TERRAIN_META := "res://assets/models/island/regions/regions_meta.json"

# 各区地形高度微调（米）：地形按 regions_meta.json 的 ground_y 把陆地面贴到 y=0，
# 这里只做个别区域的毫米级微调（防止与碰撞平面/地面共面闪烁），一般保持 0。
const TERRAIN_Y_TWEAK := {
	"dock": 0.0,
	"solar_array": 0.0,
	"wind_slope": 0.0,
	"storage_core": 0.0,
	"nest": 0.0,
}

static var _terrain_meta_cache: Dictionary = {}


func _terrain_meta(rid: String) -> Dictionary:
	if _terrain_meta_cache.is_empty():
		var f := FileAccess.open(ISLAND_TERRAIN_META, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_terrain_meta_cache = parsed.get("regions", {})
	return _terrain_meta_cache.get(rid, {})


func _terrain_path() -> String:
	return "%s%s.glb" % [ISLAND_TERRAIN_DIR, region_id]


func _build_island_terrain() -> void:
	## 把本区对应的岛屿地形模型放进场景（元数据见 regions_meta.json，由 tools/island_meta.py 计算）：
	##   · scale：全岛统一缩放（同一座岛同一比例，建筑与角色比例一致）；
	##   · center_x / center_z：陆地包围盒中心 → 对到场地中央；
	##   · ground_y：陆地面高度（模型单位）→ 贴到 y=0，与玩家的平地碰撞平面一致。
	## 地形参与投影（建筑有阴影）；模型自带的平铺水面换成动态海水材质（storage_core 等）。
	## 地形碰撞不在这里做，由 _build_island_collision() 读 colliders.json 生成。
	var info := _terrain_meta(region_id)
	var path := _terrain_path()
	if info.is_empty() or not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var terrain := packed.instantiate() as Node3D
	terrain.name = "IslandTerrain"
	var s: float = float(info.get("scale", 0.03))
	terrain.scale = Vector3(s, s, s)
	var ground_y: float = float(info.get("ground_y", info.get("y_median", 0.0)))
	terrain.position = Vector3(
		-float(info.get("center_x", 0.0)) * s,
		-ground_y * s + float(TERRAIN_Y_TWEAK.get(region_id, 0.0)),
		-float(info.get("center_z", 0.0)) * s
	)
	add_child(terrain)
	island_terrain = terrain
	# 地形投影开启（建筑 / 山体投下阴影）；自带的平铺水面换成动态海水材质
	var water_names: Array = _collision_data(region_id).get("water_materials", [])
	var sea_mat: Material = null
	if not water_names.is_empty():
		# 与海面共用同一个海水材质实例（_build_sea 先于本函数执行）
		sea_mat = sea.material_override if sea != null else make_sea_material()
	for mi in terrain.find_children("*", "MeshInstance3D", true, false):
		var gmi := mi as GeometryInstance3D
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if sea_mat == null:
			continue
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var mat := mesh.surface_get_material(si)
			if mat != null and water_names.has(mat.resource_name):
				(mi as MeshInstance3D).set_surface_override_material(si, sea_mat)


# =====================================================================
# 地形碰撞（由 tools/island_collision.py 从区域 GLB 栅格化生成）
# =====================================================================

const ISLAND_COLLISION_FILE := "res://assets/models/island/regions/colliders.json"

static var _collision_data_cache: Dictionary = {}
static var _collision_meta_cache: Dictionary = {}
static var _walk_cache: Dictionary = {}


func _load_collision_file() -> void:
	if not _collision_data_cache.is_empty():
		return
	var f := FileAccess.open(ISLAND_COLLISION_FILE, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_collision_data_cache = parsed.get("regions", {})
		_collision_meta_cache = parsed.get("meta", {})


func _collision_data(rid: String) -> Dictionary:
	_load_collision_file()
	return _collision_data_cache.get(rid, {})


func _add_collision_box(body: StaticBody3D, pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	body.add_child(cs)


func _build_island_collision() -> void:
	## 地形碰撞体积（世界坐标，地面 y=0）：
	##   · obstacles —— 建筑 / 平台 / 太阳能板 / 岩石 / 陡坡：轴对齐盒，高度取该处最高点；
	##   · shore     —— 陆地边缘一圈矮墙，挡住玩家 / 敌人走进海里。
	## 碰撞层 1（世界），玩家 mask 1|4、敌人 mask 1|2|4 都会撞上。
	var data := _collision_data(region_id)
	if data.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "IslandCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	island_collision = body
	var n_obs := 0
	for o in data.get("obstacles", []):
		var h: float = float(o[4])
		_add_collision_box(body, Vector3(float(o[0]), h * 0.5, float(o[1])), Vector3(float(o[2]), h, float(o[3])))
		n_obs += 1
	var shore_h: float = float(_collision_meta().get("shore_height", 3.0))
	var n_shore := 0
	for b in data.get("shore", []):
		_add_collision_box(body, Vector3(float(b[0]), shore_h * 0.5, float(b[1])), Vector3(float(b[2]), shore_h, float(b[3])))
		n_shore += 1
	collider_stats = {"obstacles": n_obs, "shore": n_shore}


func _collision_meta() -> Dictionary:
	_load_collision_file()
	return _collision_meta_cache


func _walk_set(rid: String) -> Dictionary:
	## 1m 可行走格集合（来自 colliders.json 的 walk，由 0.5m 陆地栅格汇总）。
	if _walk_cache.has(rid):
		return _walk_cache[rid]
	var cells := {}
	for c in _collision_data(rid).get("walk", []):
		cells[Vector2i(int(c[0]), int(c[1]))] = true
	_walk_cache[rid] = cells
	return cells


func is_walkable(x: float, z: float) -> bool:
	## 该点是否在陆地上（不在海里）。玩家 / 怪物的移动用它做兜底：岸线围墙是物理阻挡，
	## 这里保证即使高速冲刺或缝隙穿过去，也不会出现「机甲在海面上行走」。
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

const CLEANUP_REPORT_FILE := "res://assets/models/island/regions/cleanup_report.json"


func _build_map_details() -> void:
	## 让地图读起来像「零碳示范岛」而不是通用 3d66 素材包：
	##   · 剔除军机后留下的空位 → 能源检修平台 / 储能柜（读 cleanup_report.json）；
	##   · 出生点 → 首个任务地标：发光导向光带 + 地面导向箭头（创意文档 4.2「地图可读性」）；
	##   · 岸线警示灯：未净化为污染橙、净化后为安全青（对应 4.1 二元色彩叙事）；
	##   · 码头运维艇、光伏碎裂电弧、风电远景风机剪影（4.2 场景美术清单）。
	## 全部是 MeshInstance3D 视觉节点，无碰撞体：地形碰撞只由 colliders.json 生成，
	## 这样 tasks/mission_map.py --check 的 BFS 可达性校核不会被装饰改动破坏。
	var root := Node3D.new()
	root.name = "MapDetails"
	add_child(root)
	map_details = root
	var stat := {"pads": 0, "guides": 0, "shore_lights": 0, "flavor": 0}
	stat["pads"] = _build_replacement_props(root)
	stat["guides"] = _build_guide_marks(root)
	stat["shore_lights"] = _build_shore_lights(root)
	stat["flavor"] = _build_region_flavor(root)
	map_detail_stats = stat


func _signal_color() -> Color:
	## 污染区警示橙 / 净化区安全青（创意文档 4.1）
	return Color(0.35, 0.82, 0.9) if cleared else Color(0.95, 0.42, 0.16)


func _build_replacement_props(root: Node3D) -> int:
	## 军机原位补能源检修设施：低矮基座 + 四角警示灯 + 检修柜 + 状态屏。
	## 坐标来自 tools/island_cleanup.py 的 cleanup_report.json（关卡局部米制坐标）。
	var f := FileAccess.open(CLEANUP_REPORT_FILE, FileAccess.READ)
	if f == null:
		return 0
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return 0
	var info: Dictionary = (parsed as Dictionary).get("regions", {}).get(region_id, {})
	var col := _signal_color()
	var n := 0
	for c in info.get("clusters", []):
		var center: Array = c.get("center", [])
		if center.size() < 2:
			continue
		var k := WORLD_K
		var sz: Array = c.get("size_m", [2.0 * k, 2.0 * k])
		var w: float = clampf(float(sz[0]), 1.4 * k, 4.2 * k)
		var d: float = clampf(float(sz[1]), 1.4 * k, 4.2 * k)
		var pad := Node3D.new()
		pad.name = "ServicePad_%s_%d" % [String(c.get("kind", "jet")), n]
		pad.position = Vector3(float(center[0]), 0.0, float(center[1]))
		root.add_child(pad)
		add_box_visual(pad, Vector3(w, 0.16 * k, d), Vector3(0, 0.08 * k, 0), Color(0.21, 0.26, 0.3))
		add_box_visual(pad, Vector3(w * 0.84, 0.02 * k, d * 0.84), Vector3(0, 0.17 * k, 0), Color(0.3, 0.37, 0.41))
		for sx in [-1.0, 1.0]:
			for sz2 in [-1.0, 1.0]:
				var px: float = sx * w * 0.43
				var pz: float = sz2 * d * 0.43
				add_cylinder_visual(pad, 0.055 * k, 0.32 * k, Vector3(px, 0.34 * k, pz), Color(0.2, 0.24, 0.28))
				add_sphere_visual(pad, 0.08 * k, Vector3(px, 0.54 * k, pz), col, 1.7)
		var bw: float = minf(w * 0.52, 1.15 * k)
		add_box_visual(pad, Vector3(bw, 0.86 * k, 0.58 * k), Vector3(0, 0.61 * k, 0), Color(0.3, 0.36, 0.42))
		add_box_visual(pad, Vector3(bw * 0.72, 0.38 * k, 0.04 * k), Vector3(0, 0.75 * k, 0.31 * k), col, 1.3)
		add_box_visual(pad, Vector3(bw * 0.9, 0.04 * k, 0.66 * k), Vector3(0, 1.06 * k, 0), Color(0.16, 0.22, 0.26))
		n += 1
	return n


func _guide_target() -> Vector3:
	## 导向终点：首个任务地标，没有地标时退到区域门
	for s in mission_layout.get("sites", []):
		return _v3(s.get("pos", []))
	var gate: Variant = mission_layout.get("gate", null)
	if gate is Dictionary:
		return _v3((gate as Dictionary).get("pos", []))
	return Vector3.ZERO


func _build_guide_marks(root: Node3D) -> int:
	## 出生点 → 首个任务地标：贴地光带 + 地面「>」箭头（4.2 地图可读性）
	var from: Vector3 = spawn_points.get("start", Vector3.ZERO)
	var target := _guide_target()
	var delta := target - from
	var k := WORLD_K
	var dist: float = Vector2(delta.x, delta.z).length()
	if dist < 2.0 * k:
		return 0
	var dir := Vector3(delta.x / dist, 0.0, delta.z / dist)
	var yaw: float = atan2(dir.x, dir.z)
	var col := Color(0.3, 0.85, 0.95) if cleared else Color(0.95, 0.68, 0.28)
	var n: int = mini(int(dist / (1.0 * k)), 30)
	for i in range(1, n + 1):
		var p: Vector3 = from + dir * (float(i) * dist / float(n + 1))
		add_box_visual(root, Vector3(0.2 * k, 0.05, 0.56 * k), Vector3(p.x, 0.045, p.z), col, 0.9, Vector3(0, yaw, 0))
	var ap: Vector3 = from + dir * (1.5 * k)
	add_box_visual(root, Vector3(0.09 * k, 0.05, 0.5 * k), Vector3(ap.x, 0.05, ap.z), col, 1.1, Vector3(0, yaw, 0))
	var side := Vector3(dir.z, 0.0, -dir.x)
	for s in [-1.0, 1.0]:
		var q: Vector3 = ap - dir * (0.2 * k) + side * (s * 0.15 * k)
		add_box_visual(root, Vector3(0.08 * k, 0.05, 0.34 * k), Vector3(q.x, 0.05, q.z), col, 1.1, Vector3(0, yaw + s * 0.75, 0))
	return n + 3


func _build_shore_lights(root: Node3D) -> int:
	## 沿 colliders.json 的岸线围墙每若干段放一盏警示灯（污染橙 / 净化青）
	var shore: Array = _collision_data(region_id).get("shore", [])
	if shore.is_empty():
		return 0
	var col := _signal_color()
	var k := WORLD_K
	var step: int = maxi(1, int(shore.size() / 8))
	var n := 0
	for i in range(0, shore.size(), step):
		var b: Array = shore[i]
		if b.size() < 4:
			continue
		var p := Vector3(float(b[0]), 0.0, float(b[1]))
		if absf(p.x) > ARENA - 0.8 or absf(p.z) > ARENA - 0.8:
			continue
		add_cylinder_visual(root, 0.05 * k, 0.46 * k, Vector3(p.x, 0.23 * k, p.z), Color(0.2, 0.24, 0.28))
		add_sphere_visual(root, 0.09 * k, Vector3(p.x, 0.52 * k, p.z), col, 1.9)
		n += 1
	return n


func _build_region_flavor(root: Node3D) -> int:
	## 4.2 场景美术清单里的地标细节（纯视觉）：运维艇 / 碎裂面板电弧 / 远景风机剪影
	var n := 0
	var k := WORLD_K
	if region_id == "dock":
		var shore: Array = _collision_data(region_id).get("shore", [])
		var best: Array = []
		for b in shore:
			if b.size() >= 4 and (best.is_empty() or float(b[1]) > float(best[1])):
				best = b
		if not best.is_empty():
			var boat := Node3D.new()
			boat.name = "ServiceBoat"
			boat.position = Vector3(float(best[0]), -0.02, float(best[1]) + 1.7 * k)
			root.add_child(boat)
			add_box_visual(boat, Vector3(2.7 * k, 0.5 * k, 1.1 * k), Vector3(0, 0, 0), Color(0.82, 0.88, 0.9))
			add_box_visual(boat, Vector3(1.1 * k, 0.55 * k, 0.9 * k), Vector3(-0.35 * k, 0.45 * k, 0), Color(0.2, 0.3, 0.36))
			add_box_visual(boat, Vector3(0.68 * k, 0.28 * k, 0.04 * k), Vector3(-0.35 * k, 0.5 * k, 0.46 * k), Color(0.4, 0.75, 0.85), 0.9)
			add_cylinder_visual(boat, 0.04 * k, 1.1 * k, Vector3(0.95 * k, 0.6 * k, 0), Color(0.7, 0.75, 0.78))
			add_sphere_visual(boat, 0.075 * k, Vector3(0.95 * k, 1.2 * k, 0), _signal_color(), 1.6)
			n += 1
	elif region_id == "solar_array":
		# 碎裂光伏板渗出的不稳定电弧：贴着任务地标放，不凭空猜坐标（偏移 / 尺寸随场地放大）
		for s in mission_layout.get("sites", []):
			var p: Vector3 = _v3(s.get("pos", []))
			var arc := Node3D.new()
			arc.name = "BrokenPanelArc"
			arc.position = p + Vector3(1.5 * k, 0.0, 1.2 * k)
			root.add_child(arc)
			add_box_visual(arc, Vector3(2.4 * k, 0.12 * k, 1.5 * k), Vector3(0, 0.72 * k, 0), Color(0.1, 0.2, 0.42), 0.2, Vector3(deg_to_rad(-26), 0, 0))
			add_box_visual(arc, Vector3(0.05 * k, 0.6 * k, 0.05 * k), Vector3(0.3 * k, 1.05 * k, 0), Color(0.55, 0.85, 1.0), 2.2)
			add_sphere_visual(arc, 0.12 * k, Vector3(0.3 * k, 1.36 * k, 0), Color(0.55, 0.85, 1.0), 2.0)
			n += 1
	elif region_id == "wind_slope":
		# 远景风机剪影（纯视觉，不加碰撞，避免与 colliders.json 冲突；19m 级风机与场地同比例）
		for sx in [-18.0 * k, 17.0 * k]:
			var t := Node3D.new()
			t.name = "TurbineSilhouette"
			t.position = Vector3(sx, 0.0, -14.0 * k)
			root.add_child(t)
			add_cylinder_visual(t, 0.22 * k, 6.4 * k, Vector3(0, 3.2 * k, 0), Color(0.8, 0.86, 0.89))
			add_sphere_visual(t, 0.34 * k, Vector3(0, 6.4 * k, 0), Color(0.3, 0.42, 0.48))
			for i in 3:
				var ang: float = TAU * float(i) / 3.0
				add_box_visual(t, Vector3(0.24 * k, 2.6 * k, 0.06 * k),
					Vector3(cos(ang) * 1.1 * k, 6.4 * k + sin(ang) * 1.1 * k, 0.25 * k),
					Color(0.88, 0.93, 0.95), 0.0, Vector3(0, 0, ang - PI * 0.5))
			n += 1
	return n


# =====================================================================
# 任务地点（整张岛屿地图 → data/missions.json → 关卡局部坐标）
# =====================================================================

func _v3(p: Variant, y: float = 0.0) -> Vector3:
	## 数据里的 [x, z] → 关卡局部坐标（米）；数据的 island_pos 是同一张整岛图上的模型坐标
	if p is Array and p.size() >= 2:
		return Vector3(float(p[0]), y, float(p[1]))
	return Vector3.ZERO


func _apply_mission_layout() -> void:
	## 由 missions.json 生成全部玩法点位：出生 / 信标 / 怪物 / 装备 / 能源节点 / 门 / 任务地标。
	## 关卡脚本不再硬编码坐标，改点位只需改策划数据（tools/mission_map.py --generate 可复核）。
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
		var rad: float = GameState.rng.randf_range(12.0, 20.0)
		var p := center + Vector3(cos(ang) * rad, 0.05, sin(ang) * rad)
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
