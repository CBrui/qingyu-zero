extends SceneTree
## 命令行自检：验证分类、场景匹配、音效包加载与资源可读性。
## 运行：
##   Godot --headless --path <本工程目录> --script res://addons/qingyu_audio/tools/selfcheck.gd

const AM = preload("res://addons/qingyu_audio/scripts/AudioManager.gd")

var am: Node
var passed: int = 0
var failed: int = 0
var ran: bool = false


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("  [OK] ", label)
	else:
		failed += 1
		print("  [FAIL] ", label)


func _init() -> void:
	am = AM.new()
	am.name = "AudioManager"
	root.add_child(am)
	# --script 模式下 _ready() 不会触发，需显式解析路径并加载配置
	am._resolve_base_dir()
	am._load_config()


## 延迟到主循环第一帧执行，此时场景树已就绪，音频播放不会产生报错。
func _process(_delta: float) -> bool:
	if not ran:
		ran = true
		_run_checks()
	quit(1 if failed > 0 else 0)
	return true


func _run_checks() -> void:
	print("=== 《青屿·归零》最终音效包自检 ===")
	print("--- 1. 配置读取 ---")
	_check(am.config.size() > 0, "scene_audio.json 已解析")
	_check(am.sfx_table.size() == 5, "SFX 5 个（%d）" % am.sfx_table.size())
	_check(am.bgm_table.size() == 5, "BGM 5 个（%d）" % am.bgm_table.size())
	_check(am.packs_table.size() == 4, "音效包 4 类（%d）" % am.packs_table.size())
	_check(am.scenes_table.size() == 5, "场景 5 类（%d）" % am.scenes_table.size())

	print("--- 2. 分类完整性（每个音效必须归属一个包） ---")
	for key in am.sfx_table.keys():
		var entry: Dictionary = am.sfx_table[key] as Dictionary
		var pid: String = String(entry.get("pack", ""))
		_check(am.packs_table.has(pid) and (am.packs_table[pid] as Dictionary).get("sfx", []).has(key),
			"%s → %s 包" % [String(key), pid])

	print("--- 3. 场景关键词匹配 ---")
	var probes: Dictionary = {
		"BossArea": "boss", "污染区入口": "contaminated", "MainWorld": "explore",
		"ChaseLevel": "chase", "战斗波次": "combat", "太阳能阵列": "explore",
	}
	for p in probes.keys():
		var got: String = am.match_scene(String(p))
		_check(got == String(probes[p]), "%s → %s（期望 %s）" % [String(p), got, String(probes[p])])

	print("--- 4. 各场景音效包 + BGM 自动匹配 ---")
	var expect: Dictionary = {
		"explore": [["movement", "ui"], "explore"],
		"combat": [["movement", "skill", "ui"], "combat"],
		"boss": [["movement", "boss", "skill", "ui"], "boss"],
		"chase": [["movement", "skill", "ui"], "chase"],
		"contaminated": [["movement", "ui"], "contaminated"],
	}
	for sid in expect.keys():
		var want: Array = expect[sid]
		am.enter_scene(String(sid))
		var got_packs: Array = []
		for x in am.current_packs:
			got_packs.append(String(x))
		_check(got_packs == want[0], "[%s] 音效包 %s" % [String(sid), str(got_packs)])
		_check(am.current_bgm_key == String(want[1]), "[%s] BGM = %s" % [String(sid), am.current_bgm_key])
		var all_ok: bool = true
		for key in am.current_sfx_keys:
			if am._load_sfx(String(key)) == null:
				all_ok = false
		_check(all_ok, "[%s] %d 个音效资源可加载" % [String(sid), am.current_sfx_keys.size()])
		_check(am._load_bgm(am.current_bgm_key) != null, "[%s] BGM 资源可加载" % String(sid))

	print("--- 5. 跨场景包限制 ---")
	am.enter_scene("explore")
	_check(am.play_sfx("boss_shield_hit") == null, "探索场景拒绝 Boss 护盾音")
	_check(am.play_sfx("ui_click") != null, "探索场景允许 UI 点击音")
	_check(am.play_sfx_global("boss_shield_hit") != null, "全局强制播放可用")

	print("--- 6. 总线 ---")
	_check(am._safe_bus("SFX") in ["SFX", "Master"], "SFX 总线可用或已回退 Master")
	_check(am._safe_bus("Music") in ["Music", "Master"], "Music 总线可用或已回退 Master")

	# 清理自检过程中创建的播放器，避免 --script 模式退出时的资源占用警告
	for child in am.get_children():
		if child is AudioStreamPlayer:
			child.free()

	print("=== 结果：%d 通过 / %d 失败 ===" % [passed, failed])
