extends CanvasLayer
## 剧情 / 提示对话框（技术文档 2.9）：按 E / 空格 / J 翻页，读完后关闭

signal closed

const FONT_PATH := "res://assets/ui/default_font.tres"

var _title: Label
var _text: Label
var _hint: Label
var _panel: PanelContainer
var _pages: Array = []
var _index: int = 0
var _open: bool = false


func _ready() -> void:
	layer = 10
	visible = false
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font = load(FONT_PATH)
	th.default_font_size = 20
	root.theme = th

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.42)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.position = Vector2(140, 420)
	_panel.custom_minimum_size = Vector2(1000, 200)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.08, 0.12, 0.94)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.35, 0.75, 0.9, 0.6)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 16
	sb.content_margin_bottom = 14
	_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	v.add_child(_title)

	_text = Label.new()
	_text.add_theme_font_size_override("font_size", 22)
	_text.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(940, 100)
	v.add_child(_text)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.add_theme_color_override("font_color", Color(0.6, 0.72, 0.8))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(_hint)


func open(title: String, pages: Array) -> void:
	_pages = pages
	_index = 0
	_open = true
	visible = true
	_title.text = title
	_render()


func _render() -> void:
	if _pages.is_empty():
		_text.text = ""
		_hint.text = ""
		return
	_text.text = String(_pages[_index])
	_hint.text = "按 E / 空格 / J 继续（%d / %d）" % [_index + 1, _pages.size()]


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	var advance := false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept") \
				or event.is_action_pressed("attack") or event.keycode == KEY_SPACE:
			advance = true
	elif event is InputEventMouseButton and event.pressed:
		advance = true
	if advance:
		get_viewport().set_input_as_handled()
		_next()


func _next() -> void:
	AudioManager.play_sfx_global("ui_click")
	_index += 1
	if _index >= _pages.size():
		close()
	else:
		_render()


func close() -> void:
	_open = false
	visible = false
	closed.emit()
