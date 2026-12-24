extends CanvasLayer
## 能源信标传送菜单（技术文档 2.7）：列出已净化区域，选择后传送

signal region_chosen(region_id: String)
signal closed

const FONT_PATH := "res://assets/ui/default_font.tres"

var _list: VBoxContainer
var _panel: PanelContainer
var _open: bool = false


func _ready() -> void:
	layer = 15
	visible = false
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var th := Theme.new()
	th.default_font = load(FONT_PATH)
	th.default_font_size = 20
	root.theme = th

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.position = Vector2(430, 110)
	_panel.custom_minimum_size = Vector2(420, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.09, 0.13, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.35, 0.8, 0.95, 0.6)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)

	var title := Label.new()
	title.text = "能源信标 · 选择目的地"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	v.add_child(_list)

	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(0, 46)
	close_btn.pressed.connect(_on_close_pressed)
	v.add_child(close_btn)


func open() -> void:
	for c in _list.get_children():
		c.queue_free()
	var shown: int = 0
	for rid in GameState.regions_order:
		var id: String = String(rid)
		if id == "maintenance_tunnel" or id == "purification_deck":
			continue
		if id == "dock" or GameState.is_region_cleared(id):
			var btn := Button.new()
			btn.text = GameState.region_name(id)
			btn.custom_minimum_size = Vector2(0, 48)
			btn.pressed.connect(_on_pick.bind(id))
			_list.add_child(btn)
			shown += 1
	if shown == 0:
		var l := Label.new()
		l.text = "还没有已净化的区域"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(l)
	_open = true
	visible = true


func _on_pick(region_id: String) -> void:
	AudioManager.play_sfx_global("ui_click")
	region_chosen.emit(region_id)


func _on_close_pressed() -> void:
	AudioManager.play_sfx_global("ui_click")
	close()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	closed.emit()
