extends Control
## 最终选定音效包 · 场景自动匹配演示
## 打开本场景即可看到「当前场景 → 匹配到哪些音效包」，按 1-5 切换场景亲耳试听。
##
##   1 探索 / 非战斗    2 遇敌战斗    3 Boss 战    4 追逐推进    5 污染区
##   Z X C V B  依次试播 footstep_run / boss_shield_hit / skill_purge / ui_click / pickup_chip
##              不属于当前场景包的音效会被 AudioManager 拒绝，用来验证「匹配」是否生效
##   空格  开始 / 停止快走脚步循环
##   M     停止 BGM        ESC 退出

const SCENE_IDS: Array[String] = ["explore", "combat", "boss", "chase", "contaminated"]
const SFX_KEYS: Array[String] = ["footstep_run", "boss_shield_hit", "skill_purge", "ui_click", "pickup_chip"]
const SFX_HOTKEYS: Array[int] = [KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B]

## 音频单例：Autoload 名可能是 AudioManager，合并时若与伙伴工程冲突会被注册成 QingyuAudio
var am: Node = null

var title_label: Label
var info_label: Label
var hint_label: Label
var toast_label: Label
var footstep_on: bool = false


func _ready() -> void:
	am = get_node_or_null("/root/AudioManager")
	if am == null:
		am = get_node_or_null("/root/QingyuAudio")

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.984, 0.969, 0.937)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	title_label = _make_label(34, Color(0.17, 0.17, 0.17), Vector2(48, 36))
	title_label.text = "《青屿·归零》最终音效包 · 场景自动匹配"
	add_child(title_label)

	info_label = _make_label(24, Color(0.20, 0.20, 0.20), Vector2(48, 108))
	info_label.size = Vector2(1100, 340)
	add_child(info_label)

	toast_label = _make_label(28, Color(0.76, 0.38, 0.23), Vector2(48, 470))
	toast_label.size = Vector2(1100, 70)
	toast_label.text = "按 1-5 切换场景，Z/X/C/V/B 试播音效"
	add_child(toast_label)

	hint_label = _make_label(19, Color(0.40, 0.40, 0.40), Vector2(48, 570))
	hint_label.size = Vector2(1100, 200)
	hint_label.text = "1 探索 / 2 战斗 / 3 Boss / 4 追逐 / 5 污染区\nZ 脚步  X 护盾  C 技能  V 界面  B 拾取\n空格 脚步循环开关    M 停止 BGM    ESC 退出"
	add_child(hint_label)

	if am == null:
		info_label.text = "未找到音频单例。\n请确认已在 项目设置 → 插件 中启用「青屿归零 音效包」，\n或已运行 merge_audio_pack.py 注册 Autoload，然后重启编辑器。"
		toast_label.text = "Autoload 未注册"
		return

	am.scene_changed.connect(_on_scene_changed)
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
			var p: AudioStreamPlayer = am.play_sfx(key)
			if p:
				var entry: Dictionary = am.sfx_table.get(key, {}) as Dictionary
				toast_label.text = "▶ %s  [%s] %s" % [key, String(entry.get("code", "")), String(entry.get("label", ""))]
			return

	if k == KEY_SPACE:
		footstep_on = not footstep_on
		if footstep_on:
			am.start_footstep_loop()
			toast_label.text = "▶ 快走/小跑循环开始（B26，循环播放）"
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
