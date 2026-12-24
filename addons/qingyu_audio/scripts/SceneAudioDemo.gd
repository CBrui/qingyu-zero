extends Control
## 全量音效包 · 场景自动匹配 + 自适应选音演示
## 打开本场景即可看到「当前场景 → 匹配到哪些音效包」，按键亲耳试听。
##
##   1 探索 / 非战斗    2 遇敌战斗    3 Boss 战    4 追逐推进    5 污染区
##   Q 枪声单发   W 连发突突（4 连）   E 重炮     R 电子激光
##   A 挥刀       S 刀刃命中           D 命中金属  F 命中怪物   G 玩家受击
##   Z 技能爆炸   X Boss 护盾          C 推进器    V 界面点击   B 拾取/开门
##   空格  脚步循环开关        M 停止 BGM        ESC 退出
##
## 每次播放都会显示「这次选了哪个变体 + 真实度」，用来验证自适应选音：
## 同一个键连按，会在多个变体间切换，且偏向真实度更高的录音。

const SCENE_IDS: Array[String] = ["explore", "combat", "boss", "chase", "contaminated"]

const SFX_KEYS: Array[String] = [
	"gun_shot", "gun_burst", "gun_heavy", "gun_energy",
	"blade_swing", "blade_hit", "hit_metal", "hit_soft", "hit_helmet",
	"skill_purge", "boss_shield_hit", "thruster", "ui_click", "pickup_chip",
]
const SFX_HOTKEYS: Array[int] = [
	KEY_Q, KEY_W, KEY_E, KEY_R,
	KEY_A, KEY_S, KEY_D, KEY_F, KEY_G,
	KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B,
]
## 需要连发的键（按 burst 播）
const BURST_KEYS: Dictionary = {"gun_burst": 4}

## 音频单例：Autoload 名可能是 AudioManager，合并时若与伙伴工程冲突会被注册成 QingyuAudio
var am: Node = null

var title_label: Label
var info_label: Label
var hint_label: Label
var toast_label: Label
var footstep_on: bool = false


func _ready() -> void:
	am = _resolve_audio_manager()

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.984, 0.969, 0.937)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	title_label = _make_label(32, Color(0.17, 0.17, 0.17), Vector2(48, 32))
	title_label.text = "《青屿·归零》全量音效包 · 场景自动匹配 + 自适应选音"
	add_child(title_label)

	info_label = _make_label(20, Color(0.20, 0.20, 0.20), Vector2(48, 92))
	info_label.size = Vector2(1100, 300)
	add_child(info_label)

	toast_label = _make_label(26, Color(0.76, 0.38, 0.23), Vector2(48, 400))
	toast_label.size = Vector2(1100, 90)
	toast_label.text = "按 1-5 切换场景，Q/W/E/R 枪声，A/S/D/F/G 刀与命中，Z/X/C/V/B 其它"
	add_child(toast_label)

	hint_label = _make_label(18, Color(0.40, 0.40, 0.40), Vector2(48, 500))
	hint_label.size = Vector2(1100, 220)
	hint_label.text = (
		"1 探索 / 2 战斗 / 3 Boss / 4 追逐 / 5 污染区\n"
		+ "Q 单发枪  W 连发突突  E 重炮  R 电子激光\n"
		+ "A 挥刀  S 刀命中  D 命中金属  F 命中怪物  G 玩家受击\n"
		+ "Z 技能爆炸  X Boss 护盾  C 推进器  V 界面  B 拾取\n"
		+ "空格 脚步循环开关    M 停止 BGM    ESC 退出"
	)
	add_child(hint_label)

	if am == null:
		info_label.text = "未找到音频单例。\n请确认已在 项目设置 → 插件 中启用「青屿归零 音效包」，\n或已运行 merge_audio_pack.py 注册 Autoload，然后重启编辑器。"
		toast_label.text = "Autoload 未注册"
		return

	am.scene_changed.connect(_on_scene_changed)
	if am.has_signal("sfx_played"):
		am.sfx_played.connect(_on_sfx_played)
	_refresh()


func _make_label(size: int, color: Color, pos: Vector2) -> Label:
	var l: Label = Label.new()
	l.position = pos
	l.size = Vector2(1100, 60)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _on_scene_changed(_sid: String, _name: String, _bgm: String, _packs: Array) -> void:
	_refresh()


func _on_sfx_played(key: String, code: String, realism: float) -> void:
	var entry: Dictionary = am.sfx_table.get(key, {}) as Dictionary
	toast_label.text = "▶ %s → 变体 %s（真实度 %.2f）· %s" % [
		key, code, realism, String(entry.get("usage", ""))]


func _refresh() -> void:
	info_label.text = am.get_scene_report()
	toast_label.text = "已自动加载该场景音效包，并切换到 %s BGM" % am.current_bgm_key


func _input(event: InputEvent) -> void:
	if am == null:
		return
	if not (event is InputEventKey):
		return
	var e: InputEventKey = event as InputEventKey
	if not e.pressed or e.echo:
		return
	var k: int = e.keycode

	if k >= KEY_1 and k <= KEY_5:
		var idx: int = k - KEY_1
		if footstep_on:
			am.stop_footstep_loop()
			footstep_on = false
		am.enter_scene(SCENE_IDS[idx])
		toast_label.text = "→ 进入 %s，自动匹配音效包 + BGM" % am.current_scene_name
		return

	for i in range(SFX_KEYS.size()):
		if k == SFX_HOTKEYS[i]:
			var key: String = SFX_KEYS[i]
			if not am.current_sfx_keys.has(key):
				toast_label.text = "✗ %s 不在当前场景的包里（匹配生效）" % key
				return
			if BURST_KEYS.has(key):
				am.play_burst(key, int(BURST_KEYS[key]), 0.085)
			else:
				am.play_sfx(key)
			return

	if k == KEY_SPACE:
		footstep_on = not footstep_on
		if footstep_on:
			am.start_footstep_loop()
			toast_label.text = "▶ 快走/小跑循环开始（footstep_run，循环播放）"
		else:
			am.stop_footstep_loop()
			toast_label.text = "■ 脚步循环已停止"
		return

	if k == KEY_M:
		am.stop_bgm()
		toast_label.text = "■ BGM 已停止"
		return

	if k == KEY_ESCAPE:
		get_tree().quit()


## 只认脚本路径是本插件 AudioManager.gd 的单例；伙伴工程可能已有同名 Autoload。
func _resolve_audio_manager() -> Node:
	var want: String = get_script().resource_path.get_base_dir().get_base_dir() + "/scripts/AudioManager.gd"
	for n in ["/root/AudioManager", "/root/QingyuAudio"]:
		var node: Node = get_node_or_null(String(n))
		if node != null and _is_plugin_audio(node, want):
			return node
	for child in get_tree().root.get_children():
		if _is_plugin_audio(child, want):
			return child
	return null


func _is_plugin_audio(node: Node, want_path: String) -> bool:
	var scr: Variant = node.get_script()
	if scr == null:
		return false
	return String((scr as Script).resource_path) == want_path
