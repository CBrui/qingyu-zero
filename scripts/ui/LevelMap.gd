extends Control
class_name LevelMap
## 区域全局地图画布（HUD 按 M / Tab 打开）：
##   · 底图：assets/ui/maps/<rid>.png（tools/gen_level_maps.py 由 land_grid.json + colliders.json 生成，
##     覆盖整个场地 ±72m，海面 / 陆地 / 建筑障碍一目了然）；
##   · 上层：每帧用 _draw 画实时标记 —— 玩家（箭头为朝向）/ 任务目标 / 已完成地标 / 怪物 / Boss /
##     泄能节点 / 能源节点 / 装备 / 信标 / 区域门，以及指北针与比例尺。
## 方向约定与 HUD 方位提示一致：上 = 北（-Z），右 = 东（+X）。

const MAP_DIR := "res://assets/ui/maps/"
const FONT_PATH := "res://assets/ui/default_font.tres"
const ARENA := 72.0

const COL_PLAYER := Color(0.35, 0.95, 1.0)
const COL_ACTIVE := Color(1.0, 0.84, 0.25)
const COL_DONE := Color(0.42, 0.95, 0.62)
const COL_PENDING := Color(0.62, 0.68, 0.74)
const COL_ENEMY := Color(0.95, 0.3, 0.28)
const COL_BOSS := Color(0.95, 0.35, 0.75)
const COL_NODE := Color(1.0, 0.55, 0.2)
const COL_NODE_ON := Color(0.35, 0.9, 1.0)
const COL_PICKUP := Color(0.45, 0.78, 1.0)
const COL_BEACON := Color(0.55, 0.92, 1.0)
const COL_GATE := Color(0.4, 0.95, 0.72)

var region_id: String = ""
var map_texture: Texture2D = null
var overview_texture: Texture2D = null
var font: Font = null
var map_px: float = 600.0
var level: Node = null
var _t: float = 0.0


func setup(rid: String) -> void:
	region_id = rid
	map_texture = _load_tex(MAP_DIR + rid + ".png")
	overview_texture = _load_tex(MAP_DIR + "overview_" + rid + ".png")
	if font == null:
		font = load(FONT_PATH)
	custom_minimum_size = Vector2(map_px, map_px)
	size = Vector2(map_px, map_px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func world_to_map(wx: float, wz: float) -> Vector2:
	## 关卡世界坐标 (x, z) → 地图画布像素（上 = 北 = -Z，右 = 东 = +X）
	return Vector2((wx + ARENA) / (ARENA * 2.0) * map_px, (wz + ARENA) / (ARENA * 2.0) * map_px)


func map_to_world(p: Vector2) -> Vector2:
	return Vector2(p.x / map_px * ARENA * 2.0 - ARENA, p.y / map_px * ARENA * 2.0 - ARENA)


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	queue_redraw()


func _draw() -> void:
	var s: float = map_px
	draw_rect(Rect2(0, 0, s, s), Color(0.05, 0.1, 0.14))
	if map_texture != null:
		draw_texture_rect(map_texture, Rect2(0, 0, s, s), false)
	# 外框
	draw_rect(Rect2(1, 1, s - 2, s - 2), Color(0.45, 0.74, 0.9, 0.9), false, 2.0)
	# 指北针（上 = 北）
	if font != null:
		draw_string_outline(font, Vector2(s * 0.5 - 7, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, Color(0, 0, 0, 0.75))
		draw_string(font, Vector2(s * 0.5 - 7, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.85, 0.95, 1.0))
		draw_line(Vector2(s * 0.5, 30), Vector2(s * 0.5, 42), Color(0.85, 0.95, 1.0, 0.85), 2.0)
		# 比例尺 20m
		var bar: float = 20.0 / (ARENA * 2.0) * s
		var x0: float = 16.0
		var y0: float = s - 18.0
		draw_line(Vector2(x0, y0), Vector2(x0 + bar, y0), Color(1, 1, 1, 0.9), 3.0)
		draw_line(Vector2(x0, y0 - 4), Vector2(x0, y0 + 4), Color(1, 1, 1, 0.9), 2.0)
		draw_line(Vector2(x0 + bar, y0 - 4), Vector2(x0 + bar, y0 + 4), Color(1, 1, 1, 0.9), 2.0)
		draw_string_outline(font, Vector2(x0 + bar + 6, y0 + 5), "20m", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.8))
		draw_string(font, Vector2(x0 + bar + 6, y0 + 5), "20m", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.92, 0.96, 1.0))

	if level == null or not is_instance_valid(level):
		return
	var pulse: float = 0.5 + 0.5 * sin(_t * 4.0)

	# ---- 装备拾取 ----
	for c in level.get_children():
		if c is EquipmentPickup:
			var ep: Vector2 = world_to_map((c as Node3D).global_position.x, (c as Node3D).global_position.z)
			_draw_diamond(ep, 6.0, COL_PICKUP)

	# ---- 信标 / 存档点 ----
	for c in level.get_children():
		if c is Beacon:
			var bp: Vector2 = world_to_map((c as Node3D).global_position.x, (c as Node3D).global_position.z)
			_draw_triangle(bp, 7.0, COL_BEACON)

	# ---- 能源节点 ----
	if level.get("power_node") != null and is_instance_valid(level.get("power_node")) and bool(level.get("needs_node")):
		var pn: Node = level.get("power_node")
		var np: Vector2 = world_to_map((pn as Node3D).global_position.x, (pn as Node3D).global_position.z)
		var on: bool = bool(pn.get("is_on"))
		_draw_square(np, 7.0, COL_NODE_ON if on else COL_NODE)
		if not on:
			draw_arc(np, 11.0 + pulse * 3.0, 0.0, TAU, 24, Color(COL_NODE.r, COL_NODE.g, COL_NODE.b, 0.65 - 0.35 * pulse), 2.0)

	# ---- 区域门 ----
	for g in get_tree().get_nodes_in_group("gates"):
		if is_instance_valid(g) and level.is_ancestor_of(g):
			var gp: Vector2 = world_to_map((g as Node3D).global_position.x, (g as Node3D).global_position.z)
			var opened: bool = bool(g.get("opened"))
			_draw_square(gp, 8.0, COL_GATE if opened else Color(0.62, 0.66, 0.7))
			if font != null:
				var gname: String = "区域门" if opened else "区域门·未解锁"
				_draw_text_center(gname, gp + Vector2(0, 24), 13, COL_GATE if opened else Color(0.82, 0.86, 0.9))

	# ---- 怪物 / Boss / 泄能节点 ----
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or not level.is_ancestor_of(e) or bool(e.get("dead")):
			continue
		var en := e as Node3D
		var mp: Vector2 = world_to_map(en.global_position.x, en.global_position.z)
		if String(e.get("enemy_id")) == "nest_boss":
			draw_circle(mp, 10.0, Color(COL_BOSS.r, COL_BOSS.g, COL_BOSS.b, 0.9))
			draw_arc(mp, 14.0 + pulse * 3.0, 0.0, TAU, 28, Color(COL_BOSS.r, COL_BOSS.g, COL_BOSS.b, 0.6 - 0.35 * pulse), 2.5)
			if font != null:
				_draw_text_center("母巢", mp + Vector2(0, -18), 14, Color(1.0, 0.8, 0.9))
		else:
			var st: String = String(e.get("enemy_id"))
			draw_circle(mp, 5.5 if st != "capacitor_beast" else 7.0, COL_ENEMY)
			draw_arc(mp, 7.0, 0.0, TAU, 16, Color(0, 0, 0, 0.6), 1.5)
	for c in level.get_children():
		if c is EnergyNode and not bool(c.get("dead")):
			var npos: Vector3 = (c as Node3D).global_position
			var ep2: Vector2 = world_to_map(npos.x, npos.z)
			draw_circle(ep2, 5.0, COL_BOSS)
			draw_arc(ep2, 7.5, 0.0, TAU, 16, Color(1, 1, 1, 0.7), 1.5)

	# ---- 任务步骤（有坐标的地标型步骤） ----
	var entries: Array = []
	if level.has_method("get_objectives"):
		entries = level.get_objectives().get("missions", [])
	for i in entries.size():
		var m: Dictionary = entries[i]
		var pos: Array = m.get("pos", [])
		if pos.size() < 2:
			continue
		var sp: Vector2 = world_to_map(float(pos[0]), float(pos[1]))
		var done: bool = bool(m.get("done", false))
		var active: bool = bool(m.get("active", false))
		if done:
			draw_circle(sp, 9.0, Color(COL_DONE.r, COL_DONE.g, COL_DONE.b, 0.85))
			if font != null:
				_draw_text_center("√", sp + Vector2(0, 5), 14, Color(0.05, 0.15, 0.08))
		elif active:
			draw_arc(sp, 13.0 + pulse * 5.0, 0.0, TAU, 28, Color(COL_ACTIVE.r, COL_ACTIVE.g, COL_ACTIVE.b, 0.85 - 0.5 * pulse), 3.0)
			draw_circle(sp, 11.0, COL_ACTIVE)
			if font != null:
				_draw_text_center(str(i + 1), sp + Vector2(0, 5), 15, Color(0.12, 0.09, 0.02))
		else:
			draw_circle(sp, 8.0, Color(COL_PENDING.r, COL_PENDING.g, COL_PENDING.b, 0.8))
			if font != null:
				_draw_text_center(str(i + 1), sp + Vector2(0, 5), 13, Color(0.1, 0.12, 0.16))

	# ---- 玩家（箭头 = 朝向） ----
	var lvl_player: Node = level.get("player")
	if lvl_player != null and is_instance_valid(lvl_player):
		var p3d := lvl_player as Node3D
		var pp: Vector2 = world_to_map(p3d.global_position.x, p3d.global_position.z)
		var ry: float = 0.0
		var vis: Variant = lvl_player.get("visual")
		if vis is Node3D:
			ry = (vis as Node3D).rotation.y
		# 世界前方向量 = (-sin(ry), -cos(ry))；地图上 x 向右、z 向下，方向一致
		var fwd := Vector2(-sin(ry), -cos(ry))
		var side := Vector2(-fwd.y, fwd.x)
		draw_circle(pp, 9.0 + pulse * 2.5, Color(COL_PLAYER.r, COL_PLAYER.g, COL_PLAYER.b, 0.22))
		draw_circle(pp, 5.5, COL_PLAYER)
		var tip: Vector2 = pp + fwd * 15.0
		var l: Vector2 = pp + fwd * 5.0 - side * 6.5
		var r: Vector2 = pp + fwd * 5.0 + side * 6.5
		draw_colored_polygon(PackedVector2Array([tip, l, r]), COL_PLAYER)
		draw_polyline(PackedVector2Array([tip, l, r, tip]), Color(0.05, 0.12, 0.16, 0.9), 1.5)
		if font != null:
			_draw_text_center("你", pp + Vector2(0, -15), 13, Color(0.85, 0.98, 1.0))


# =====================================================================
# 绘制小工具
# =====================================================================

func _draw_diamond(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	draw_colored_polygon(pts, col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.65), 1.5)


func _draw_triangle(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.9, r * 0.8), c + Vector2(-r * 0.9, r * 0.8)])
	draw_colored_polygon(pts, col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), Color(0, 0, 0, 0.65), 1.5)


func _draw_square(c: Vector2, r: float, col: Color) -> void:
	draw_rect(Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0), col)
	draw_rect(Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0), Color(0, 0, 0, 0.65), false, 1.5)


func _draw_text_center(text: String, c: Vector2, size: int, col: Color) -> void:
	if font == null or text == "":
		return
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(c.x - w * 0.5, c.y)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
