extends CanvasLayer
## HUD（技术文档 2.9）：左上生命 / 能量，右上等级 / 经验，右侧属性面板（变化时高亮），
## 底部装备与技能冷却，中间交互提示与 Toast

const FONT_PATH := "res://assets/ui/default_font.tres"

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
var _toast_tween: Tween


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

	# ---- 左上：生命 / 能量 ----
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

	# ---- 右侧：属性面板 ----
	var panel := PanelContainer.new()
	panel.position = Vector2(1280 - 262, 132)
	panel.custom_minimum_size = Vector2(240, 0)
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

	# ---- 底部：装备 / 技能 / 提示 ----
	equip_label = _make_label("装备：无", 18, Color(0.9, 0.85, 0.65))
	equip_label.position = Vector2(22, 720 - 46)
	equip_label.size = Vector2(600, 30)
	root.add_child(equip_label)

	skill_label = _make_label("", 18, Color(0.65, 0.9, 1.0))
	skill_label.position = Vector2(340, 660)
	skill_label.size = Vector2(600, 28)
	skill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(skill_label)

	prompt_label = _make_label("", 22, Color(1.0, 0.95, 0.7))
	prompt_label.position = Vector2(240, 612)
	prompt_label.size = Vector2(800, 36)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.visible = false
	root.add_child(prompt_label)

	toast_label = _make_label("", 28, Color(0.6, 0.95, 1.0))
	toast_label.position = Vector2(190, 86)
	toast_label.size = Vector2(900, 40)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate.a = 0.0
	root.add_child(toast_label)

	# ---- 信号 ----
	GameState.hp_changed.connect(_on_hp_changed)
	GameState.energy_changed.connect(_on_energy_changed)
	GameState.exp_changed.connect(_on_exp_changed)
	GameState.stats_changed.connect(_on_stats_changed)
	GameState.equipment_changed.connect(_on_equipment_changed)
	GameState.toast_requested.connect(_on_toast)

	_on_hp_changed(GameState.hp, GameState.stat_max_hp)
	_on_energy_changed(GameState.energy, GameState.max_energy)
	_on_exp_changed(GameState.exp, GameState.exp_to_next, GameState.level)
	_on_stats_changed()
	_on_equipment_changed(GameState.equipped)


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
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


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


func _on_equipment_changed(ids: Array) -> void:
	if ids.is_empty():
		equip_label.text = "装备：无"
		return
	var names: Array = []
	for id in ids:
		names.append(GameState.equipment_name(String(id)))
	equip_label.text = "装备：" + "、".join(names)


func _on_toast(text: String) -> void:
	toast_label.text = text
	toast_label.modulate = Color(1, 1, 1, 1)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.9)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.55)
