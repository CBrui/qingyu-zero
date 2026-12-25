extends CanvasLayer
## HUD（技术文档 2.9）：左上生命 / 能量 / 被动装备，右上等级 / 经验，
## 右侧属性面板（变化时高亮）+ 当前装备面板（武器 / 盔甲 / 靴子的属性实时刷新），
## 底部武器栏（1–4 切换，Q 快速切换）、技能冷却、交互提示与 Toast

const FONT_PATH := "res://assets/ui/default_font.tres"
# 无头测试进程没有 global class 缓存，用 preload 常量而非 class_name 引用
const LevelMapScript := preload("res://scripts/ui/LevelMap.gd")

var hp_bar: ProgressBar
var hp_label: Label
var energy_bar: ProgressBar
var energy_label: Label
var exp_bar: ProgressBar
var level_label: Label
var exp_label: Label
var attr_labels: Dictionary = {}
var attr_last: Dictionary = {}
var equip_label: Label
var prompt_label: Label
var toast_label: Label
var skill_label: Label
var weapon_bar: HBoxContainer
var weapon_labels: Dictionary = {}
var objective_panel: PanelContainer
var obj_title: Label
var obj_primary: Label
var obj_optional: Label
var obj_equip: Label
var obj_threat: Label
var obj_ready: Label
var _last_objectives: Dictionary = {}
var weapon_title: Label
var weapon_stats: Label
var armor_title: Label
var armor_stats: Label
var boots_title: Label
var boots_stats: Label
var _toast_tween: Tween
# Boss 血条（顶部中央，仅 Boss 存活时显示）
var boss_panel: PanelContainer
var boss_name: Label
var boss_state: Label
var boss_bar: ProgressBar
var boss_value: Label
var boss_fill_style: StyleBoxFlat
var map_hint_label: Label
# 区域全局地图（按 M / Tab 打开，打开时暂停游戏）
var map_layer: Control
var map_canvas: LevelMapScript
var map_title: Label
var map_region: Label
var map_brief: Label
var map_goal: Label
var map_overview: TextureRect
var map_open: bool = false
var _map_level: Node = null


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.name = "Root"
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font = load(FONT_PATH)
	th.default_font_size = 20
	root.theme = th

	# ---- 左上：生命 / 能量 / 被动装备 ----
	var left := VBoxContainer.new()
	left.position = Vector2(22, 16)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 4)
	root.add_child(left)
	hp_label = _make_label("生命 100 / 100", 20, Color(1.0, 0.86, 0.86))
	left.add_child(hp_label)
	hp_bar = _make_bar(Color(0.9, 0.28, 0.3))
	left.add_child(hp_bar)
	energy_label = _make_label("能量 100 / 100", 18, Color(0.75, 0.93, 1.0))
	left.add_child(energy_label)
	energy_bar = _make_bar(Color(0.25, 0.75, 0.95))
	left.add_child(energy_bar)
	equip_label = _make_label("装备：无", 18, Color(0.9, 0.85, 0.65))
	left.add_child(equip_label)

	# ---- 右上：等级 / 经验 ----
	var right := VBoxContainer.new()
	right.position = Vector2(1280 - 322, 16)
	right.custom_minimum_size = Vector2(300, 0)
	right.add_theme_constant_override("separation", 4)
	root.add_child(right)
	level_label = _make_label("Lv.1", 26, Color(1.0, 0.9, 0.55))
	right.add_child(level_label)
	exp_bar = _make_bar(Color(0.95, 0.8, 0.3))
	right.add_child(exp_bar)
	exp_label = _make_label("经验 0 / 100", 18, Color(0.95, 0.92, 0.8))
	right.add_child(exp_label)

	# ---- 顶部中央：Boss 大血条（污染母巢，进入 Boss 区且存活时显示） ----
	boss_panel = _make_panel(Vector2(1280 * 0.5 - 260, 10), Vector2(520, 0))
	boss_panel.name = "BossPanel"
	boss_panel.visible = false
	var boss_sb: StyleBoxFlat = boss_panel.get_theme_stylebox("panel")
	boss_sb.content_margin_top = 7
	boss_sb.content_margin_bottom = 7
	root.add_child(boss_panel)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 2)
	boss_panel.add_child(bv)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bv.add_child(bh)
	boss_name = _make_label("污染母巢", 20, Color(1.0, 0.72, 0.55))
	boss_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(boss_name)
	boss_state = _make_label("过载护盾", 14, Color(1.0, 0.82, 0.62))
	boss_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bh.add_child(boss_state)
	boss_bar = _make_bar(Color(0.92, 0.25, 0.22))
	boss_bar.custom_minimum_size = Vector2(492, 20)
	boss_fill_style = boss_bar.get_meta("fill_style", null) as StyleBoxFlat
	bv.add_child(boss_bar)
	boss_value = _make_label("生命 0 / 0", 13, Color(1.0, 0.9, 0.88))
	boss_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bv.add_child(boss_value)

	# ---- 右下角：区域地图入口提示 ----
	map_hint_label = _make_label("按 M 打开区域地图", 15, Color(0.62, 0.82, 0.92))
	map_hint_label.position = Vector2(1280 - 190, 692)
	map_hint_label.size = Vector2(170, 22)
	map_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(map_hint_label)

	# ---- 右侧：属性面板 ----
	var panel := _make_panel(Vector2(1280 - 262, 132), Vector2(240, 0))
	root.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 2)
	panel.add_child(pv)
	var ptitle := _make_label("属性面板", 17, Color(0.6, 0.85, 0.95))
	pv.add_child(ptitle)
	for key in ["max_hp", "attack", "defense", "speed"]:
		var l := _make_label("", 20, Color(1, 1, 1))
		pv.add_child(l)
		attr_labels[key] = l

	# ---- 右侧：当前装备（武器 / 盔甲 / 靴子 属性实时显示） ----
	var eq_panel := _make_panel(Vector2(1280 - 262, 318), Vector2(240, 0))
	root.add_child(eq_panel)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 1)
	eq_panel.add_child(ev)
	var etitle := _make_label("当前装备", 17, Color(0.6, 0.85, 0.95))
	ev.add_child(etitle)

	weapon_title = _make_label("", 19, Color(1.0, 0.86, 0.35))
	ev.add_child(weapon_title)
	weapon_stats = _make_label("", 15, Color(0.9, 0.95, 1.0))
	weapon_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	weapon_stats.custom_minimum_size = Vector2(212, 0)
	ev.add_child(weapon_stats)

	armor_title = _make_label("", 19, Color(0.65, 0.9, 1.0))
	ev.add_child(armor_title)
	armor_stats = _make_label("", 15, Color(0.9, 0.95, 1.0))
	armor_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	armor_stats.custom_minimum_size = Vector2(212, 0)
	ev.add_child(armor_stats)

	boots_title = _make_label("", 19, Color(0.65, 0.9, 1.0))
	ev.add_child(boots_title)
	boots_stats = _make_label("", 15, Color(0.9, 0.95, 1.0))
	boots_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boots_stats.custom_minimum_size = Vector2(212, 0)
	ev.add_child(boots_stats)

	# ---- 左侧：交互提示 / 技能提示 / Toast（统一左对齐，紧贴左上状态栏下方） ----
	prompt_label = _make_label("", 20, Color(1.0, 0.95, 0.7))
	prompt_label.position = Vector2(22, 162)
	prompt_label.size = Vector2(620, 34)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	prompt_label.visible = false
	root.add_child(prompt_label)

	skill_label = _make_label("", 17, Color(0.65, 0.9, 1.0))
	skill_label.position = Vector2(22, 198)
	skill_label.size = Vector2(620, 26)
	skill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	root.add_child(skill_label)

	toast_label = _make_label("", 24, Color(0.6, 0.95, 1.0))
	toast_label.position = Vector2(22, 232)
	toast_label.size = Vector2(680, 36)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	toast_label.modulate.a = 0.0
	root.add_child(toast_label)

	# ---- 左侧：任务目标（主目标 / 可选任务 / 威胁，精简） ----
	objective_panel = _make_panel(Vector2(22, 274), Vector2(320, 0))
	root.add_child(objective_panel)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 2)
	objective_panel.add_child(ov)
	obj_title = _make_label("任务目标", 16, Color(0.6, 0.85, 0.95))
	ov.add_child(obj_title)
	obj_primary = _make_label("", 16, Color(0.9, 0.95, 1.0))
	obj_primary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj_primary.custom_minimum_size = Vector2(292, 0)
	ov.add_child(obj_primary)
	obj_optional = _make_label("", 14, Color(0.9, 0.84, 0.6))
	obj_optional.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj_optional.custom_minimum_size = Vector2(292, 0)
	ov.add_child(obj_optional)
	obj_equip = _make_label("", 14, Color(0.9, 0.84, 0.6))
	ov.add_child(obj_equip)
	obj_threat = _make_label("", 13, Color(0.75, 0.78, 0.82))
	obj_threat.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj_threat.custom_minimum_size = Vector2(292, 0)
	ov.add_child(obj_threat)
	obj_ready = _make_label("→ 区域门开启", 15, Color(1.0, 0.86, 0.3))
	obj_ready.visible = false
	ov.add_child(obj_ready)

	weapon_bar = HBoxContainer.new()
	weapon_bar.position = Vector2(240, 676)
	weapon_bar.size = Vector2(800, 30)
	weapon_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	weapon_bar.add_theme_constant_override("separation", 16)
	weapon_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(weapon_bar)
	_rebuild_weapon_bar()

	# ---- 区域全局地图（M / Tab 打开；打开时暂停游戏） ----
	map_layer = Control.new()
	map_layer.name = "MapLayer"
	map_layer.visible = false
	map_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(map_layer)
	map_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.07, 0.93)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_layer.add_child(dim)
	map_canvas = LevelMapScript.new()
	map_canvas.name = "MapCanvas"
	map_canvas.position = Vector2(40, 58)
	map_layer.add_child(map_canvas)
	var side := _make_panel(Vector2(668, 34), Vector2(574, 0))
	map_layer.add_child(side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 5)
	side.add_child(sv)
	map_title = _make_label("区域地图", 22, Color(0.6, 0.92, 1.0))
	sv.add_child(map_title)
	map_region = _make_label("", 21, Color(1.0, 0.9, 0.55))
	sv.add_child(map_region)
	map_brief = _make_label("", 15, Color(0.86, 0.9, 0.94))
	map_brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_brief.custom_minimum_size = Vector2(540, 0)
	sv.add_child(map_brief)
	map_goal = _make_label("", 16, Color(1.0, 0.86, 0.35))
	map_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_goal.custom_minimum_size = Vector2(540, 0)
	sv.add_child(map_goal)
	var legend_title := _make_label("图例", 15, Color(0.6, 0.85, 0.95))
	sv.add_child(legend_title)
	var legend := GridContainer.new()
	legend.columns = 2
	legend.add_theme_constant_override("h_separation", 16)
	legend.add_theme_constant_override("v_separation", 1)
	sv.add_child(legend)
	for item in [
		["● 当前任务目标（数字＝步骤）", Color(1.0, 0.84, 0.25)],
		["√ 已完成地标", Color(0.42, 0.95, 0.62)],
		["● 玩家（箭头＝朝向）", Color(0.35, 0.95, 1.0)],
		["● 怪物 / 母巢 Boss", Color(0.95, 0.3, 0.3)],
		["■ 能源节点", Color(1.0, 0.55, 0.2)],
		["◆ 装备拾取", Color(0.45, 0.78, 1.0)],
		["▲ 信标 / 存档点", Color(0.55, 0.92, 1.0)],
		["▣ 区域门", Color(0.4, 0.95, 0.72)],
	]:
		var ll := _make_label(String(item[0]), 14, item[1])
		ll.custom_minimum_size = Vector2(250, 0)
		legend.add_child(ll)
	var ov_title := _make_label("整岛 5 区位置（高亮为本区）", 14, Color(0.6, 0.85, 0.95))
	sv.add_child(ov_title)
	map_overview = TextureRect.new()
	map_overview.custom_minimum_size = Vector2(420, 291)
	map_overview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_overview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map_overview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(map_overview)
	var map_hint := _make_label("M / Tab / Esc 关闭　·　上 = 北（-Z）　·　打开时游戏暂停", 14, Color(0.62, 0.8, 0.9))
	sv.add_child(map_hint)

	# ---- 信号 ----
	GameState.hp_changed.connect(_on_hp_changed)
	GameState.energy_changed.connect(_on_energy_changed)
	GameState.exp_changed.connect(_on_exp_changed)
	GameState.stats_changed.connect(_on_stats_changed)
	GameState.equipment_changed.connect(_on_equipment_changed)
	GameState.weapon_changed.connect(_on_weapon_changed)
	GameState.toast_requested.connect(_on_toast)

	_on_hp_changed(GameState.hp, GameState.stat_max_hp)
	_on_energy_changed(GameState.energy, GameState.max_energy)
	_on_exp_changed(GameState.exp, GameState.exp_to_next, GameState.level)
	_on_stats_changed()
	_on_equipment_changed(GameState.equipped)
	_on_weapon_changed(GameState.active_weapon)


func _make_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(300, 20)
	bar.max_value = 100.0
	bar.value = 100.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.07, 0.1, 0.85)
	bg.set_corner_radius_all(4)
	bg.set_border_width_all(1)
	bg.border_color = Color(1, 1, 1, 0.22)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	bar.set_meta("fill_style", fill)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _make_panel(pos: Vector2, min_size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = pos
	panel.custom_minimum_size = min_size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.1, 0.78)
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.5, 0.75, 0.9, 0.35)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)
	return panel


func _process(_delta: float) -> void:
	# 交互提示
	if GameState.prompt_text != "":
		prompt_label.text = GameState.prompt_text
		prompt_label.visible = true
	else:
		prompt_label.visible = false
	# 技能冷却
	var cost: float = float(GameState.combat_cfg().get("skill", {}).get("energy_cost", 30.0))
	if GameState.skill_cd_remaining > 0.0:
		skill_label.text = "净化脉冲 [K]　冷却 %.1f 秒" % GameState.skill_cd_remaining
	elif GameState.energy < cost:
		skill_label.text = "净化脉冲 [K]　能量不足"
	else:
		skill_label.text = "净化脉冲 [K]　就绪（消耗 %d 能量）" % int(cost)
	_update_objectives()
	_update_boss_bar()
	if map_open:
		var main_now := get_tree().get_first_node_in_group("main")
		var lvl_now: Node = main_now.get("current_level") if main_now != null else null
		if lvl_now == null or not is_instance_valid(lvl_now) or lvl_now != _map_level:
			close_map()
		else:
			_render_map_goal(lvl_now)


# =====================================================================
# 区域全局地图（M / Tab 开关）
# =====================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	var is_map_key: bool = ke.keycode == KEY_M or ke.physical_keycode == KEY_M or ke.keycode == KEY_TAB or ke.physical_keycode == KEY_TAB
	if is_map_key:
		if map_open:
			close_map()
			get_viewport().set_input_as_handled()
		elif not GameState.ui_blocked and not GameState.game_over and not GameState.victory:
			open_map()
			get_viewport().set_input_as_handled()
	elif map_open and (ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE):
		close_map()
		get_viewport().set_input_as_handled()


func is_map_open() -> bool:
	return map_open


func toggle_map() -> void:
	if map_open:
		close_map()
	else:
		open_map()


func open_map() -> void:
	if map_open or GameState.ui_blocked or GameState.game_over or GameState.victory:
		return
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	var lvl: Node = main.get("current_level")
	if lvl == null or not is_instance_valid(lvl):
		return
	var rid := String(lvl.get("region_id"))
	map_canvas.setup(rid)
	map_canvas.level = lvl
	var md: Dictionary = GameState.mission_data(rid)
	map_title.text = "区域地图 · %s" % String(md.get("title", ""))
	map_region.text = "「%s」　全场 ±72m（144×144m）" % GameState.region_name(rid)
	map_brief.text = String(md.get("brief", ""))
	map_overview.texture = map_canvas.overview_texture
	map_layer.visible = true
	map_open = true
	_map_level = lvl
	GameState.ui_blocked = true
	GameState.prompt_text = ""
	_render_map_goal(lvl)


func close_map() -> void:
	if not map_open:
		return
	map_open = false
	_map_level = null
	map_layer.visible = false
	GameState.ui_blocked = false


func _render_map_goal(lvl: Node) -> void:
	if lvl == null or not is_instance_valid(lvl) or not lvl.has_method("get_objectives"):
		return
	var o: Dictionary = lvl.get_objectives()
	var missions: Array = o.get("missions", [])
	var active_line := ""
	var done_n := 0
	for m in missions:
		if bool(m.get("done", false)):
			done_n += 1
		elif active_line == "" and bool(m.get("active", false)):
			active_line = String(m.get("label", ""))
			var pos: Array = m.get("pos", [])
			if pos.size() >= 2:
				var hint := _direction_hint(o.get("player_pos", []), pos)
				if hint != "":
					active_line += "　（%s）" % hint
	var ready_txt := "\n区域已净化 → 前往区域门" if bool(o.get("ready", false)) else ""
	map_goal.text = "当前目标：%s\n任务进度：%d / %d%s" % [active_line if active_line != "" else "全部完成", done_n, missions.size(), ready_txt]


func _update_boss_bar() -> void:
	## Boss 大血条：Boss 存活时显示，随受伤实时缩短；护盾期紫色、暴露期红色
	var boss: Node = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and String(e.get("enemy_id")) == "nest_boss" and not bool(e.get("dead")):
			boss = e
			break
	if boss == null:
		if boss_panel.visible:
			boss_panel.visible = false
		return
	boss_panel.visible = true
	var max_hp: float = maxf(float(boss.get("max_hp")), 1.0)
	var hp: float = clampf(float(boss.get("hp")), 0.0, max_hp)
	boss_bar.max_value = max_hp
	boss_bar.value = hp
	boss_value.text = "生命  %d / %d" % [int(ceil(hp)), int(round(max_hp))]
	var st := String(boss.get("state"))
	if st == "SHIELDED":
		boss_state.text = "过载护盾 · 击破 3 个泄能节点"
		if boss_fill_style != null:
			boss_fill_style.bg_color = Color(0.70, 0.38, 0.82)
	else:
		boss_state.text = "核心暴露 · 全力输出"
		if boss_fill_style != null:
			boss_fill_style.bg_color = Color(0.92, 0.25, 0.22)


func _update_objectives() -> void:
	## 轮询当前关卡的任务目标，有变化才刷新
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	var lvl: Node = main.get("current_level")
	if lvl == null or not is_instance_valid(lvl) or not lvl.has_method("get_objectives"):
		return
	var o: Dictionary = lvl.get_objectives()
	# 玩家坐标按 1m 取整后再比：距离指引每米刷新一次，不逐帧重绘
	var sig := o.duplicate(true)
	var pp: Array = o.get("player_pos", [])
	if pp.size() >= 2:
		sig["player_pos"] = [round(float(pp[0])), round(float(pp[1]))]
	if sig == _last_objectives:
		return
	_last_objectives = sig
	_render_objectives(o)


func _render_objectives(o: Dictionary) -> void:
	obj_title.text = "任务目标 · 「%s」" % String(o.get("region_name", ""))
	var ptype: String = String(o.get("primary_type", "repair"))
	var ptext: String = String(o.get("primary_text", "修复能源节点"))
	var done: bool = bool(o.get("primary_done", false))
	if ptype == "boss":
		_set_obj_line(obj_primary, done, ptext, "")
	else:
		var pct: int = int(round(float(o.get("repair_progress", 0.0)) * 100.0))
		var suffix: String = " · 按住 E"
		if done:
			suffix = ""
		elif bool(o.get("interrupted", false)):
			suffix = " · 中断（%d%%）" % pct
		elif bool(o.get("repairing", false)):
			suffix = " · 修复中 %d%%" % pct
		elif pct > 0:
			suffix = " · %d%%" % pct
		_set_obj_line(obj_primary, done, ptext, suffix)
		if not done and (bool(o.get("repairing", false)) or bool(o.get("interrupted", false))):
			obj_primary.add_theme_color_override("font_color",
				Color(0.55, 0.9, 1.0) if not bool(o.get("interrupted", false)) else Color(1.0, 0.65, 0.4))

	# 可选任务：只显示当前一项（带方位距离），全部完成则显示已完成
	var active: Dictionary = o.get("optional_active", {})
	var opt_text: String = ""
	if not active.is_empty():
		opt_text = "可选：" + String(active.get("label", ""))
		var hint := _direction_hint(o.get("player_pos", []), active.get("pos", []))
		if hint != "":
			opt_text += "  " + hint
	elif int(o.get("optional_steps_total", 0)) > 0:
		opt_text = "可选：已完成" if int(o.get("optional_steps_done", 0)) >= int(o.get("optional_steps_total", 0)) else "可选：进行中"
	obj_optional.text = opt_text
	obj_optional.visible = opt_text != ""

	# 装备回收
	var od: int = int(o.get("optional_done", 0))
	var ot: int = int(o.get("optional_total", 0))
	obj_equip.visible = ot > 0
	if ot > 0:
		obj_equip.text = "装备：%d/%d" % [od, ot]
		obj_equip.add_theme_color_override("font_color", Color(0.55, 0.95, 0.7) if od >= ot else Color(0.9, 0.84, 0.6))

	# 威胁与近身干扰
	var alive: int = int(o.get("enemies_alive", 0))
	var interference: int = int(o.get("interference_count", 0))
	var speed_scale: float = float(o.get("repair_speed_scale", 1.0))
	if ptype == "boss":
		obj_threat.text = "威胁：母巢会召唤援军"
		obj_threat.add_theme_color_override("font_color", Color(1.0, 0.75, 0.55))
	elif alive > 0:
		obj_threat.text = "威胁：%d 只怪物" % alive
		if interference > 0:
			obj_threat.text += " · 近身 %d 只拖慢 ×%.2f" % [interference, speed_scale]
		obj_threat.add_theme_color_override("font_color", Color(1.0, 0.75, 0.55))
	else:
		obj_threat.text = "威胁：暂无"
		obj_threat.add_theme_color_override("font_color", Color(0.6, 0.66, 0.7))

	obj_ready.visible = done
	if done:
		obj_ready.text = "→ 母巢已平息" if ptype == "boss" else "→ 区域门开启"


func _direction_hint(player_pos: Array, target_pos: Array) -> String:
	## 当前任务地标相对玩家的方位与距离（相机固定从 +Z 看向 -Z：上=北/-Z，右=东/+X）
	if player_pos.size() < 2 or target_pos.size() < 2:
		return ""
	var dx: float = float(target_pos[0]) - float(player_pos[0])
	var dz: float = float(target_pos[1]) - float(player_pos[1])
	var d: float = Vector2(dx, dz).length()
	if d < 1.0:
		return "就在附近"
	var ang: float = atan2(dx, -dz)  # 0=北，顺时针增大
	var names := ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
	var idx: int = wrapi(int(round(ang / (TAU / 8.0))), 0, 8)
	return "%s %dm" % [names[idx], int(round(d))]


func _set_obj_line(label: Label, done: bool, text: String, suffix: String) -> void:
	label.text = ("√ " if done else "× ") + text + suffix
	label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.7) if done else Color(0.88, 0.9, 0.94))


func _on_hp_changed(hp: float, max_hp: float) -> void:
	hp_bar.max_value = max_hp
	hp_bar.value = hp
	hp_label.text = "生命  %d / %d" % [int(ceil(hp)), int(round(max_hp))]


func _on_energy_changed(energy: float, max_energy: float) -> void:
	energy_bar.max_value = max_energy
	energy_bar.value = energy
	energy_label.text = "能量  %d / %d" % [int(energy), int(max_energy)]


func _on_exp_changed(exp: int, exp_to_next: int, level: int) -> void:
	level_label.text = "Lv.%d" % level
	exp_bar.max_value = exp_to_next
	exp_bar.value = exp
	exp_label.text = "经验  %d / %d" % [exp, exp_to_next]


func _on_stats_changed() -> void:
	var values := {
		"max_hp": "生命  %d" % int(round(GameState.stat_max_hp)),
		"attack": "攻击  %d" % int(round(GameState.stat_attack)),
		"defense": "防御  %d" % int(round(GameState.stat_defense)),
		"speed": "速度  %.1f" % GameState.stat_speed,
	}
	for key in values:
		var label: Label = attr_labels.get(key)
		if label == null:
			continue
		label.text = values[key]
		if attr_last.has(key) and attr_last[key] != values[key]:
			_flash(label)
		attr_last[key] = values[key]


func _flash(label: Label) -> void:
	label.modulate = Color(1.0, 0.86, 0.3)
	var tw := label.create_tween()
	tw.tween_property(label, "modulate", Color(1, 1, 1), 0.7)


# =====================================================================
# 装备 / 武器显示
# =====================================================================

func _equipped_by_slot(slot: String) -> String:
	for id in GameState.equipped:
		var item: Dictionary = GameState.equipment_db.get(String(id), {})
		if String(item.get("slot", "")) == slot:
			return String(id)
	return ""


func _on_equipment_changed(ids: Array) -> void:
	# 左下角只列被动装备（武器在底部武器栏 + 当前装备面板）
	var names: Array = []
	for id in ids:
		var item: Dictionary = GameState.equipment_db.get(String(id), {})
		if String(item.get("slot", "")) == "weapon":
			continue
		names.append(GameState.equipment_name(String(id)))
	equip_label.text = "装备：" + ("、".join(names) if not names.is_empty() else "无")
	_refresh_equipment_panel()


func _on_weapon_changed(weapon_id: String) -> void:
	_refresh_weapon_bar()
	_refresh_equipment_panel()


func _rebuild_weapon_bar() -> void:
	for c in weapon_bar.get_children():
		c.queue_free()
	weapon_labels.clear()
	var slots: Array = GameState.weapon_slots()
	for i in slots.size():
		var wid: String = String(slots[i])
		var l := _make_label("", 17, Color(0.8, 0.85, 0.9))
		weapon_bar.add_child(l)
		weapon_labels[wid] = l
	_refresh_weapon_bar()


func _refresh_weapon_bar() -> void:
	var slots: Array = GameState.weapon_slots()
	for i in slots.size():
		var wid: String = String(slots[i])
		var label: Label = weapon_labels.get(wid)
		if label == null:
			continue
		var name_text: String = String(GameState.weapon_def(wid).get("name", wid))
		var owned: bool = GameState.is_weapon_owned(wid)
		var active: bool = wid == GameState.active_weapon
		if active:
			label.text = "▶ %d %s" % [i + 1, name_text]
			label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.3))
		elif owned:
			label.text = "%d %s" % [i + 1, name_text]
			label.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0))
		else:
			label.text = "%d %s（未获得）" % [i + 1, name_text]
			label.add_theme_color_override("font_color", Color(0.48, 0.53, 0.58))


func _refresh_equipment_panel() -> void:
	# ---- 武器（当前激活） ----
	var wid: String = GameState.active_weapon
	var wdef: Dictionary = GameState.weapon_def(wid)
	var wparams: Dictionary = wdef.get("params", {})
	var slot_index: int = GameState.weapon_slots().find(wid) + 1
	weapon_title.text = "武器 [%d] %s" % [slot_index, String(wdef.get("name", wid))]
	var parts: Array = []
	var wb: Dictionary = wdef.get("bonuses", {})
	if wb.has("attack"):
		parts.append("攻击 +%d" % int(wb.attack))
	parts.append("冷却 %.2f 秒" % float(wparams.get("attack_cooldown", 0.45)))
	var rs: float = float(wparams.get("range_scale", 1.0))
	if abs(rs - 1.0) > 0.001:
		parts.append("范围 ×%.2f" % rs)
	if wdef.get("traits", []).has("arc_aoe"):
		parts.append("电弧 AOE")
	weapon_stats.text = " · ".join(parts)

	# ---- 盔甲 ----
	var armor_id: String = _equipped_by_slot("armor")
	if armor_id == "":
		armor_title.text = "盔甲　无"
		armor_stats.text = "在支线·维修通道拾取"
	else:
		var adef: Dictionary = GameState.equipment_db.get(armor_id, {})
		armor_title.text = "盔甲　%s" % String(adef.get("name", armor_id))
		armor_stats.text = _passive_stats_text(adef)

	# ---- 靴子 ----
	var boots_id: String = _equipped_by_slot("boots")
	if boots_id == "":
		boots_title.text = "靴子　无"
		boots_stats.text = "在储能站核心拾取"
	else:
		var bdef: Dictionary = GameState.equipment_db.get(boots_id, {})
		boots_title.text = "靴子　%s" % String(bdef.get("name", boots_id))
		boots_stats.text = _passive_stats_text(bdef)


func _passive_stats_text(def: Dictionary) -> String:
	var parts: Array = []
	var bonuses: Dictionary = def.get("bonuses", {})
	if bonuses.has("defense"):
		parts.append("防御 +%d" % int(bonuses.defense))
	if bonuses.has("attack"):
		parts.append("攻击 +%d" % int(bonuses.attack))
	if bonuses.has("speed"):
		parts.append("速度 +%.1f" % float(bonuses.speed))
	var res: Dictionary = def.get("resistances", {})
	for key in res:
		var label_name: String = "抗电击" if String(key) == "electric" else "抗%s" % String(key)
		parts.append("%s −%d%%" % [label_name, int(round(float(res[key]) * 100.0))])
	for trait_name in def.get("traits", []):
		if String(trait_name) == "dash_cd_reduce":
			parts.append("冲刺冷却 −30%")
		elif String(trait_name) == "arc_aoe":
			parts.append("电弧 AOE")
	return " · ".join(parts) if not parts.is_empty() else "无附加属性"


func _on_toast(text: String) -> void:
	toast_label.text = text
	toast_label.modulate = Color(1, 1, 1, 1)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.9)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.55)
