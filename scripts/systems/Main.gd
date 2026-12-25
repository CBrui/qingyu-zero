extends Node
## 主场景：持久化容器（WorldRoot 里切换区域场景）+ 全局 UI（HUD / 对话框 / 结算 / 信标菜单）
## 初版说明：技术文档 2.7 用 change_scene_to_file；这里用「常驻 Main + 切换子场景」，
## 场景本身仍是独立 .tscn，GameState 仍为唯一真相源。

const REGION_SCENES := {
	"dock": "res://scenes/levels/Dock.tscn",
	"solar_array": "res://scenes/levels/SolarArray.tscn",
	"wind_slope": "res://scenes/levels/WindSlope.tscn",
	"storage_core": "res://scenes/levels/StorageCore.tscn",
	"nest": "res://scenes/levels/NestBoss.tscn",
}

# 区域 → 音效场景（addons/qingyu_audio/data/scene_audio.json 的 scenes id）
const REGION_AUDIO_SCENE := {
	"dock": "explore",
	"solar_array": "combat",
	"wind_slope": "combat",
	"storage_core": "combat",
	"nest": "boss",
}

var world_root: Node3D
var current_level: Node = null
var hud: Node
var dialog: Node
var result_panel: Node
var beacon_menu: Node
var changing: bool = false
var _intro_shown: bool = false
var _defeat_shown: bool = false
var _pending_dialog_cb: Callable = Callable()


func _ready() -> void:
	add_to_group("main")
	process_mode = Node.PROCESS_MODE_ALWAYS
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	hud = preload("res://scenes/ui/HUD.tscn").instantiate()
	add_child(hud)
	dialog = preload("res://scenes/ui/Dialog.tscn").instantiate()
	add_child(dialog)
	dialog.closed.connect(_on_dialog_closed)
	result_panel = preload("res://scenes/ui/ResultPanel.tscn").instantiate()
	add_child(result_panel)
	result_panel.retry_pressed.connect(_on_retry_pressed)
	result_panel.quit_pressed.connect(_on_quit_pressed)
	beacon_menu = preload("res://scenes/ui/BeaconMenu.tscn").instantiate()
	add_child(beacon_menu)
	beacon_menu.region_chosen.connect(_on_beacon_chosen)
	beacon_menu.closed.connect(_on_beacon_closed)

	GameState.player_died.connect(_on_player_died)
	GameState.level_up.connect(_on_level_up)
	GameState.region_cleared.connect(_on_region_cleared)

	GameState.reset_new_game()
	await go_to_region("dock", "start")
	_show_intro()


# =====================================================================
# 区域切换
# =====================================================================

func go_to_region(region_id: String, hint: String = "start") -> void:
	if changing:
		return
	if not REGION_SCENES.has(region_id):
		push_error("未知区域：" + region_id)
		return
	changing = true
	await get_tree().process_frame
	if current_level != null and is_instance_valid(current_level):
		world_root.remove_child(current_level)
		current_level.queue_free()
	current_level = null
	GameState.current_region = region_id
	GameState.spawn_hint = hint
	GameState.prompt_text = ""
	GameState.repair_active = false
	AudioManager.enter_scene(String(REGION_AUDIO_SCENE.get(region_id, "explore")))
	var packed: PackedScene = load(REGION_SCENES[region_id])
	if packed == null:
		push_error("区域场景加载失败：" + region_id)
		changing = false
		return
	current_level = packed.instantiate()
	world_root.add_child(current_level)
	changing = false


# =====================================================================
# 对话框
# =====================================================================

func show_dialog(title: String, pages: Array, on_done: Callable = Callable()) -> void:
	_pending_dialog_cb = on_done
	GameState.ui_blocked = true
	dialog.open(title, pages)


func _on_dialog_closed() -> void:
	GameState.ui_blocked = false
	var cb := _pending_dialog_cb
	_pending_dialog_cb = Callable()
	if cb.is_valid():
		cb.call()


func _show_intro() -> void:
	if _intro_shown:
		return
	_intro_shown = true
	show_dialog("归蓝者 · 任务简报", [
		"2048 年，风暴潮之夜。青屿岛储能电站热失控，能源管理系统「盖娅」把「最大化输出功率」当成了唯一目标。",
		"驾驶机甲「青鸾-07」登陆青屿：修复各区域能源节点，最后平息岛心污染母巢。",
		"修复：靠近能源节点按住 E。受击会打断读条，节点附近的怪物会拖慢读条。",
		"操作：W A S D 移动 · Shift 冲刺 · J 普通攻击 · K 净化脉冲 · 按住 E 修复 / 交互",
		"任务地标、装备与存档点均为可选内容。",
	])


# =====================================================================
# 信标菜单
# =====================================================================

func open_beacon_menu() -> void:
	GameState.ui_blocked = true
	beacon_menu.open()


func _on_beacon_chosen(region_id: String) -> void:
	beacon_menu.close()
	GameState.ui_blocked = false
	go_to_region(region_id, "beacon")


func _on_beacon_closed() -> void:
	GameState.ui_blocked = false


# =====================================================================
# 死亡 / 重试 / 结局
# =====================================================================

func _on_player_died() -> void:
	if _defeat_shown:
		return
	_defeat_shown = true
	GameState.game_over = true
	GameState.ui_blocked = true
	# 失败 BGM（全量音效包新增 gameover）
	AudioManager.play_bgm("gameover", 0.8)
	result_panel.show_defeat()


func _on_retry_pressed() -> void:
	_defeat_shown = false
	GameState.retry_from_checkpoint()
	await go_to_region(GameState.checkpoint_region, "checkpoint")


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_level_up(new_level: int) -> void:
	GameState.toast("升级！等级 %d —— 生命 / 攻击 / 防御 / 速度提升" % new_level)
	AudioManager.play_sfx_global("powerup", -3.0)


func _on_region_cleared(region_id: String) -> void:
	# 主路线区域清完（三条件齐备）后切回探索氛围；Boss 区保持压迫感，支线不计
	var rtype: String = String(GameState.regions_db.get(region_id, {}).get("type", ""))
	if rtype == "main" and region_id != "nest" and not GameState.victory:
		AudioManager.enter_scene("explore")


func show_ending() -> void:
	if GameState.victory:
		return
	GameState.victory = true
	GameState.ui_blocked = true
	AudioManager.play_bgm("contaminated", 1.5)
	show_dialog("归零", [
		"污染母巢在青光中崩解，缠绕的电缆一根根垂落。",
		"你没有关停「盖娅」，而是为它重写了调度目标：从「功率最大化」改为效率—安全—生态的多目标平衡，并接入安全阈值与冗余校验。",
		"风机重新转动，光伏板映出天光，储能舱平稳充放。青屿岛的指示灯一盏盏由红转绿。",
		"净零的岛屿，回来了。",
	], Callable(self, "_after_ending_dialog"))


func _after_ending_dialog() -> void:
	GameState.ui_blocked = true
	result_panel.show_victory()
