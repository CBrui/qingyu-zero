extends CanvasLayer
## 暂停菜单（Esc 打开 / 关闭）：暂停场景树、释放鼠标，可继续或退出。
## 地图开着时 Esc 优先留给 HUD 关地图；对话 / 结算 / 胜利时不能打开。

const FONT_PATH := "res://assets/ui/default_font.tres"

## 窗口失焦时自动暂停（切到其他窗口 / 最小化，回来看到暂停菜单）
var auto_pause_on_focus_out: bool = true
var _open: bool = false
var _hud: Node = null
var _resume_btn: Button


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_auto_pause_on_focus_out()


## 失焦自动暂停：仅在正常游玩状态打开（地图 / 对话 / 结算 / 死亡时不抢）
func _auto_pause_on_focus_out() -> void:
	if not auto_pause_on_focus_out or _open or not is_inside_tree():
		return
	if GameState.ui_blocked or GameState.game_over or GameState.victory:
		return
	open()


func _ready() -> void:
	layer = 30
	visible = false
	# 场景树暂停后仍要能响应 Esc / 按钮点击
	process_mode = Node.PROCESS_MODE_ALWAYS
	var par := get_parent()
	if par != null and par.get("hud") != null:
		_hud = par.get("hud")

	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var th := Theme.new()
	th.default_font = load(FONT_PATH)
	th.default_font_size = 20
	root.theme = th

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.position = Vector2(440, 140)
	panel.custom_minimum_size = Vector2(400, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.09, 0.13, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.35, 0.8, 0.95, 0.6)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	var title := Label.new()
	title.text = "已暂停"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)

	var hint := Label.new()
	hint.text = "鼠标已释放，可点击按钮；按 Esc 返回游戏"
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(0.7, 0.78, 0.85))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)

	_resume_btn = Button.new()
	_resume_btn.text = "继续游戏"
	_resume_btn.custom_minimum_size = Vector2(0, 48)
	_resume_btn.pressed.connect(_on_resume_pressed)
	v.add_child(_resume_btn)

	var quit_btn := Button.new()
	quit_btn.text = "退出游戏"
	quit_btn.custom_minimum_size = Vector2(0, 48)
	quit_btn.pressed.connect(_on_quit_pressed)
	v.add_child(quit_btn)


func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 场景树暂停后 PlayerController 不再跑 _sync_mouse_mode，这里同步标记为未捕获
	_set_players_captured(false)
	if _resume_btn != null:
		_resume_btn.grab_focus()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false
	# 让 PlayerController 在下一物理帧重新捕获鼠标（置 false 触发 _sync_mouse_mode）
	_set_players_captured(false)


func _set_players_captured(flag: bool) -> void:
	for pl in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(pl):
			pl._mouse_captured = flag


func _on_resume_pressed() -> void:
	close()


func _on_quit_pressed() -> void:
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode != KEY_ESCAPE and ke.physical_keycode != KEY_ESCAPE:
		return
	if _open:
		close()
		get_viewport().set_input_as_handled()
		return
	# 地图开着时把 Esc 留给 HUD 关地图
	if _hud != null and _hud.has_method("is_map_open") and _hud.is_map_open():
		return
	if GameState.ui_blocked or GameState.game_over or GameState.victory:
		return
	open()
	get_viewport().set_input_as_handled()
