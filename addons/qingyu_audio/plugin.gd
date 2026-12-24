@tool
extends EditorPlugin
## 青屿归零 音效包 — 启用插件即自动完成接入：
##   1. 注册 Autoload 单例 AudioManager（指向本插件内的脚本）
##   2. 注册 Autoload 单例 AudioAutoWire（零代码自动接线）
##   3. 若工程没有自定义音频总线布局，则启用本插件的 Master/SFX/Music 布局
## 三步都是「只在需要时才改」，不会覆盖伙伴工程已有的同名配置。
## 名字被占用时自动改用备用名（QingyuAudio / QingyuAutoWire），脚本之间按
## 脚本路径互相识别，所以改名后依然能正常工作。

const AUDIO_NAME := "AudioManager"
const AUDIO_FALLBACK := "QingyuAudio"
const AUDIO_PATH := "res://addons/qingyu_audio/scripts/AudioManager.gd"
const WIRE_NAME := "AudioAutoWire"
const WIRE_FALLBACK := "QingyuAutoWire"
const WIRE_PATH := "res://addons/qingyu_audio/scripts/AudioAutoWire.gd"
const BUS_LAYOUT := "res://addons/qingyu_audio/audio_bus_layout.tres"


func _enter_tree() -> void:
	_ensure_autoload(AUDIO_NAME, AUDIO_FALLBACK, AUDIO_PATH)
	_ensure_autoload(WIRE_NAME, WIRE_FALLBACK, WIRE_PATH)
	_ensure_bus_layout()


## 优先用首选名注册；被别的脚本占用时改用备用名；备用名也被占用才放弃并提示。
func _ensure_autoload(preferred: String, fallback: String, script_path: String) -> void:
	var target: String = "*" + script_path

	var pref_setting: String = "autoload/" + preferred
	if ProjectSettings.has_setting(pref_setting):
		if str(ProjectSettings.get_setting(pref_setting)) == target:
			print("[青屿音效包] Autoload 已就绪：%s → %s" % [preferred, script_path])
			return
		print("[青屿音效包] 名称 %s 已被工程占用（%s），改用 %s" % [
			preferred, str(ProjectSettings.get_setting(pref_setting)), fallback])
	else:
		ProjectSettings.set_setting(pref_setting, target)
		ProjectSettings.save()
		print("[青屿音效包] 已注册 Autoload：%s → %s（重启编辑器后生效）" % [preferred, script_path])
		return

	var fb_setting: String = "autoload/" + fallback
	if ProjectSettings.has_setting(fb_setting):
		if str(ProjectSettings.get_setting(fb_setting)) == target:
			print("[青屿音效包] Autoload 已就绪：%s → %s" % [fallback, script_path])
		else:
			push_warning("[青屿音效包] %s 与 %s 都被工程占用（%s / %s），本插件音频未注册。" % [
				preferred, fallback,
				str(ProjectSettings.get_setting(pref_setting)),
				str(ProjectSettings.get_setting(fb_setting))])
			push_warning("[青屿音效包] 请手动在 项目设置 → 自动加载 里把 %s 挂到一个空闲名字下。" % script_path)
		return
	ProjectSettings.set_setting(fb_setting, target)
	ProjectSettings.save()
	print("[青屿音效包] 已注册 Autoload：%s → %s（重启编辑器后生效）" % [fallback, script_path])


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
