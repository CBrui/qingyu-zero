extends CanvasLayer
## 结算面板（技术文档 2.8 / 2.9）：失败重试 / 通关统计

signal retry_pressed
signal quit_pressed

const FONT_PATH := "res://assets/ui/default_font.tres"

var _title: Label
var _body: Label
var _retry_btn: Button
var _quit_btn: Button
var _panel: PanelContainer


func _ready() -> void:
	layer = 20
	visible = false
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var th := Theme.new()
	th.default_font = load(FONT_PATH)
	th.default_font_size = 20
	root.theme = th

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.78)
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.position = Vector2(340, 150)
	_panel.custom_minimum_size = Vector2(600, 420)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.1, 0.14, 0.97)
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.4, 0.75, 0.9, 0.55)
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 26
	sb.content_margin_bottom = 26
	_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	_panel.add_child(v)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 38)
	_title.add_theme_color_override("font_color", Color(0.6, 0.92, 1.0))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title)

	_body = Label.new()
	_body.add_theme_font_size_override("font_size", 21)
	_body.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(530, 220)
	v.add_child(_body)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 24)
	v.add_child(hb)

	_retry_btn = Button.new()
	_retry_btn.text = "从存档点重试"
	_retry_btn.custom_minimum_size = Vector2(210, 52)
	_retry_btn.pressed.connect(_on_retry)
	hb.add_child(_retry_btn)

	_quit_btn = Button.new()
	_quit_btn.text = "退出游戏"
	_quit_btn.custom_minimum_size = Vector2(160, 52)
	_quit_btn.pressed.connect(_on_quit)
	hb.add_child(_quit_btn)


func show_defeat() -> void:
	_title.text = "机体离线"
	_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	_body.text = "青鸾-07 被污染体压制。\n\n已保留：等级、装备与已净化区域进度。\n将重置：当前区域怪物。\n\n最近存档点：%s\n复活后生命与能量回满。" % GameState.region_name(GameState.checkpoint_region)
	_retry_btn.visible = true
	_quit_btn.text = "退出游戏"
	visible = true


func show_victory() -> void:
	_title.text = "青屿 · 归零"
	_title.add_theme_color_override("font_color", Color(0.55, 0.95, 0.85))
	var minutes: int = int(GameState.play_time) / 60
	var seconds: int = int(GameState.play_time) % 60
	var names: Array = []
	for id in GameState.equipped:
		names.append(GameState.equipment_name(String(id)))
	var equip_text: String = "、".join(names) if not names.is_empty() else "无"
	var cleared_names: Array = []
	for rid in GameState.cleared_regions:
		cleared_names.append(GameState.region_name(String(rid)))
	_body.text = "通关奖励：净化核心 ×1 · 经验结算完成\n\n最终等级：Lv.%d\n生命 %d · 攻击 %d · 防御 %d · 速度 %.1f\n装备：%s\n用时：%02d:%02d\n已净化：%s" % [
		GameState.level, int(GameState.stat_max_hp), int(GameState.stat_attack),
		int(GameState.stat_defense), GameState.stat_speed, equip_text, minutes, seconds,
		"、".join(cleared_names)]
	_retry_btn.visible = false
	_quit_btn.text = "结束演示（退出）"
	visible = true


func _on_retry() -> void:
	AudioManager.play_sfx_global("ui_click")
	visible = false
	retry_pressed.emit()


func _on_quit() -> void:
	AudioManager.play_sfx_global("ui_click")
	visible = false
	quit_pressed.emit()
