extends Node3D
class_name LevelBase
## 关卡基类（技术文档 2.7）：搭环境、按 data/regions.json 生成怪物与道具、
## 区域净化判定、区域门 / 信标 / 终端 / 能源节点。子类只写 _build_layout() 与配色。
##
## 进入下一关（区域门开启）的条件，三项全部满足才净化本区：
##   1. 重启能源节点（PowerNode，按 E）
##   2. 击败所有怪物
##   3. 拾取所有装备（EquipmentPickup）

const ARENA := 24.0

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
var _enemy_scene_cache: Dictionary = {}


func _ready() -> void:
	region = GameState.regions_db.get(region_id, {})
	cleared = GameState.is_region_cleared(region_id)
	_build_environment()
	_build_island_terrain()
	_build_layout()
	_spawn_player()
	_spawn_enemies()
	_check_ready()


# =====================================================================
# 子类覆盖
# =====================================================================

func _build_layout() -> void:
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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _sky_color()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.76, 0.86)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = _fog_color()
	env.fog_density = 0.006
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	add_child(sun)

	# 地面
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ARENA * 2.0, 1.0, ARENA * 2.0)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(ARENA * 2.0, 1.0, ARENA * 2.0)
	mesh.material = make_material(_ground_color())
	mi.mesh = mesh
	# 视觉地面略微下沉，让地形模型（陆地表面在 y≈0）盖在它上面，避免与地面共面闪烁
	mi.position = Vector3(0, -0.85, 0)
	ground.add_child(mi)
	add_child(ground)

	# 四周围墙
	_add_wall(Vector3(ARENA * 2.0, 6.0, 1.0), Vector3(0, 3.0, -ARENA))
	_add_wall(Vector3(ARENA * 2.0, 6.0, 1.0), Vector3(0, 3.0, ARENA))
	_add_wall(Vector3(1.0, 6.0, ARENA * 2.0), Vector3(-ARENA, 3.0, 0))
	_add_wall(Vector3(1.0, 6.0, ARENA * 2.0), Vector3(ARENA, 3.0, 0))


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


func _build_island_terrain() -> void:
	## 把本区对应的岛屿地形模型放进场景（元数据见 regions_meta.json，由 tools/island_meta.py 计算）：
	##   · scale：全岛统一缩放（同一座岛同一比例，建筑与角色比例一致）；
	##   · center_x / center_z：陆地包围盒中心 → 对到场地中央；
	##   · ground_y：陆地面高度（模型单位）→ 贴到 y=0，与玩家的平地碰撞平面一致。
	## 陆地只占场地的一部分时（码头 / 光伏 / 风电），四周露出的平地就是海面。
	## 地形只做视觉（无碰撞），玩家仍走原来的平地碰撞。
	var info := _terrain_meta(region_id)
	var path: String = "%s%s.glb" % [ISLAND_TERRAIN_DIR, region_id]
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
	# 地形面数较多，关闭它的投影，避免阴影贴图开销
	for mi in terrain.find_children("*", "MeshInstance3D", true, false):
		if mi is GeometryInstance3D:
			(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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
# 关卡元素
# =====================================================================

func add_spawn(hint: String, pos: Vector3) -> void:
	spawn_points[hint] = pos


func add_enemy_spawn(id: String, pos: Vector3) -> void:
	enemy_spawns.append({"id": id, "pos": pos})


func add_gate(target: String, pos: Vector3, gap: float = 8.0) -> void:
	var gate: RegionGate = preload("res://scenes/props/RegionGate.tscn").instantiate()
	gate.setup(target, Vector3(gap, 5.4, 0.9))
	gate.position = pos
	add_child(gate)
	# 门两侧的墙，保证只能从门通过
	var wall_w: float = ARENA - gap * 0.5
	for side in [-1.0, 1.0]:
		_add_wall(Vector3(wall_w, 6.0, 1.0), Vector3(side * (gap * 0.5 + wall_w * 0.5), 3.0, pos.z))


func add_beacon(rid: String, pos: Vector3, checkpoint: bool = false) -> void:
	var beacon: Beacon = preload("res://scenes/props/Beacon.tscn").instantiate()
	beacon.setup(rid, checkpoint)
	beacon.position = pos
	add_child(beacon)


func add_power_node(pos: Vector3) -> void:
	var node: PowerNode = preload("res://scenes/props/PowerNode.tscn").instantiate()
	node.setup(region_id)
	node.position = pos
	add_child(node)
	node.restarted.connect(_on_node_restarted)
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
	_check_ready()


func is_advance_ready() -> bool:
	## 进入下一关的三个条件：重启能源节点 + 击败所有怪物 + 拾取所有装备
	var node_ok: bool = (not needs_node) or GameState.is_node_restarted(region_id)
	return node_ok and enemy_dead >= enemy_total and pickups_taken >= pickups_total


func _check_ready() -> void:
	if not cleared and is_advance_ready():
		_clear_region()


func get_objectives() -> Dictionary:
	## 给 HUD 左侧「区域目标」面板实时显示进度
	return {
		"region": region_id,
		"region_name": GameState.region_name(region_id),
		"needs_node": needs_node,
		"node_done": (not needs_node) or GameState.is_node_restarted(region_id),
		"enemies_done": enemy_dead,
		"enemies_total": enemy_total,
		"pickups_done": pickups_taken,
		"pickups_total": pickups_total,
		"ready": is_advance_ready(),
	}


func add_terminal(pos: Vector3, prompt: String, action: Callable, color: Color = Color(0.3, 0.75, 0.95)) -> Interactable:
	var t := Interactable.new()
	t.prompt_text = prompt
	t.action = action
	t.position = pos
	# 终端外观与角色同比例（×1.5）
	t.scale = Vector3.ONE * 1.5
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
		var packed := _enemy_scene(String(s.id))
		if packed == null:
			continue
		var e: EnemyBase = packed.instantiate()
		e.setup(String(s.id), region_id)
		e.position = s.pos
		add_child(e)
		e.died.connect(_on_enemy_died)


func _on_enemy_died(e: Node) -> void:
	enemy_dead += 1
	_check_ready()
	if String(e.get("enemy_id")) == "nest_boss":
		_on_boss_defeated()


func _clear_region() -> void:
	if cleared:
		return
	cleared = true
	GameState.clear_region(region_id)
	GameState.toast("「%s」已净化 · 区域门开启" % GameState.region_name(region_id))
	if player != null and is_instance_valid(player):
		FloatingText.spawn(self, player.global_position + Vector3(0, 2.6, 0), "区域净化完成", Color(0.45, 0.95, 1.0), 44)
