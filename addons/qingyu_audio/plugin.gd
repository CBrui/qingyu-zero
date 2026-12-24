@tool
extends EditorPlugin
## 青屿归零 音效包 — 启用插件即自动完成合并：
##   1. 注册 Autoload 单例 AudioManager（指向本插件内的脚本）
##   2. 若工程没有自定义音频总线布局，则启用本插件的 Master/SFX/Music 布局
## 两步都是「只在需要时才改」，不会覆盖伙伴工程已有的同名配置。

const AUTOLOAD_NAME := "AudioManager"
const AUTOLOAD_PATH := "res://addons/qingyu_audio/scripts/AudioManager.gd"
const BUS_LAYOUT := "res://addons/qingyu_audio/audio_bus_layout.tres"


func _enter_tree() -> void:
	_ensure_autoload()
	_ensure_bus_layout()


func _ensure_autoload() -> void:
	var setting: String = "autoload/" + AUTOLOAD_NAME
	var target: String = "*" + AUTOLOAD_PATH
	if ProjectSettings.has_setting(setting):
		var cur: String = str(ProjectSettings.get_setting(setting))
		if cur == target:
			print("[青屿音效包] Autoload 已就绪：", cur)
		else:
			push_warning("[青屿音效包] Autoload '%s' 已被工程占用（%s），未覆盖。" % [AUTOLOAD_NAME, cur])
			push_warning("[青屿音效包] 如需本插件音频，请改用 merge_audio_pack.py，或手动把本脚本挂到另一个名字下。")
		return
	ProjectSettings.set_setting(setting, target)
	ProjectSettings.save()
	print("[青屿音效包] 已注册 Autoload：%s → %s（重启编辑器后生效）" % [AUTOLOAD_NAME, target])


func _ensure_bus_layout() -> void:
	var setting: String = "audio/buses/default_bus_layout"
	var cur: String = str(ProjectSettings.get_setting(setting, ""))
	var has_custom: bool = cur != "" and cur != BUS_LAYOUT and ResourceLoader.exists(cur)
	if has_custom:
		print("[青屿音效包] 检测到工程已有自定义总线布局，未改动：", cur)
		print("[青屿音效包] 若没有 SFX / Music 总线，音效会自动回退到 Master，仍可正常出声。")
		return
	ProjectSettings.set_setting(setting, BUS_LAYOUT)
	ProjectSettings.save()
	print("[青屿音效包] 已启用音频总线布局：", BUS_LAYOUT)
