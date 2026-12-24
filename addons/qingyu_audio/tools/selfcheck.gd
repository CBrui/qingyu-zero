extends SceneTree
## 命令行自检：验证分类、场景匹配、变体加载、自适应选音与资源可读性。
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


func _variant_count(key: String) -> int:
	return (am._load_variants(key) as Array).size()


func _run_checks() -> void:
	print("=== 《青屿·归零》全量音效包自检 ===")
	print("--- 1. 配置读取 ---")
	_check(am.config.size() > 0, "scene_audio.json 已解析")
	_check(am.sfx_table.size() == 35, "逻辑音效 35 个（%d）" % am.sfx_table.size())
	_check(am.bgm_table.size() == 8, "BGM 8 个（%d）" % am.bgm_table.size())
	_check(am.packs_table.size() == 7, "音效包 7 类（%d）" % am.packs_table.size())
	_check(am.scenes_table.size() == 5, "场景 5 类（%d）" % am.scenes_table.size())
	_check(am.adaptive.has("realism_power"), "自适应配置存在（realism_power）")

	print("--- 2. 分类完整性（每个音效必须归属一个包） ---")
	for key in am.sfx_table.keys():
		var entry: Dictionary = am.sfx_table[key] as Dictionary
		var pid: String = String(entry.get("pack", ""))
		_check(am.packs_table.has(pid) and (am.packs_table[pid] as Dictionary).get("sfx", []).has(key),
			"%s → %s 包" % [String(key), pid])

	print("--- 3. 变体与真实度 ---")
	var total_variants: int = 0
	var all_have_realism: bool = true
	var all_loadable: bool = true
	for key in am.sfx_table.keys():
		var list: Array = am._load_variants(String(key))
		total_variants += list.size()
		if list.is_empty():
			all_loadable = false
			print("      无可用变体: ", key)
		for v in list:
			var d: Dictionary = v as Dictionary
			if d.get("stream") == null:
				all_loadable = false
			if not (d.get("realism", 0.0) as float) > 0.0:
				all_have_realism = false
	_check(total_variants == 106, "变体文件 106 个（%d）" % total_variants)
	_check(all_loadable, "全部变体资源可加载")
	_check(all_have_realism, "全部变体带 realism 评分")

	print("--- 4. 攻击包（枪声 / 刀） ---")
	_check(_variant_count("gun_shot") == 5, "gun_shot 单发 5 变体")
	_check(_variant_count("gun_burst") == 5, "gun_burst 连发 5 变体")
	_check(_variant_count("gun_heavy") == 5, "gun_heavy 重炮 5 变体")
	_check(_variant_count("gun_energy") == 5, "gun_energy 电子 5 变体")
	_check(_variant_count("blade_swing") == 3, "blade_swing 挥刀 3 变体")
	_check(_variant_count("blade_hit") == 2, "blade_hit 刀命中 2 变体")
	var blade_top: Dictionary = (am._load_variants("blade_swing") as Array)[0]
	_check(float(blade_top.get("realism", 0.0)) > 0.6, "挥刀首选为实录拟音（realism %.2f）" % float(blade_top.get("realism", 0.0)))

	print("--- 5. 自适应选音 ---")
	var picked: Dictionary = am._pick_variant("gun_shot")
	_check(not picked.is_empty() and picked.get("stream") != null, "gun_shot 能选出变体")
	var seen: Dictionary = {}
	for i in range(40):
		var v: Dictionary = am._pick_variant("gun_shot")
		seen[String(v.get("code", ""))] = true
	_check(seen.size() >= 3, "40 次抽取覆盖 %d 个不同变体（不重复单调）" % seen.size())
	var top_code: String = String(((am._load_variants("gun_shot") as Array)[0] as Dictionary).get("code", ""))
	var top_hits: int = 0
	for i in range(200):
		if String(am._pick_variant("gun_shot").get("code", "")) == top_code:
			top_hits += 1
	_check(top_hits > 200 / 5, "真实度最高的变体被优先（%d/200 次）" % top_hits)

	print("--- 6. 场景关键词匹配 ---")
	var probes: Dictionary = {
		"BossArea": "boss", "污染区入口": "contaminated", "MainWorld": "explore",
		"ChaseLevel": "chase", "战斗波次": "combat", "太阳能阵列": "explore",
	}
	for p in probes.keys():
		var got: String = am.match_scene(String(p))
		_check(got == String(probes[p]), "%s → %s（期望 %s）" % [String(p), got, String(probes[p])])

	print("--- 7. 各场景音效包 + BGM 自动匹配 ---")
	var expect: Dictionary = {
		"explore": [["movement", "attack", "impact", "ui"], "explore"],
		"combat": [["movement", "attack", "impact", "skill", "creature", "ui"], "combat"],
		"boss": [["movement", "attack", "impact", "boss", "skill", "creature", "ui"], "boss"],
		"chase": [["movement", "attack", "impact", "skill", "ui"], "chase"],
		"contaminated": [["movement", "attack", "impact", "creature", "ui"], "contaminated"],
	}
	for sid in expect.keys():
		var want: Array = expect[sid]
		am.enter_scene(String(sid))
		var got_packs: Array = []
		for x in am.current_packs:
			got_packs.append(String(x))
		_check(got_packs == want[0], "[%s] 音效包 %s" % [String(sid), str(got_packs)])
		_check(am.current_bgm_key == String(want[1]), "[%s] BGM = %s" % [String(sid), am.current_bgm_key])
		_check(am.current_sfx_keys.has("gun_shot"), "[%s] 含枪声" % String(sid))
		_check(am.current_sfx_keys.has("blade_swing"), "[%s] 含挥刀声" % String(sid))
		_check(am._load_bgm(am.current_bgm_key) != null, "[%s] BGM 资源可加载" % String(sid))

	print("--- 8. 跨场景包限制 ---")
	am.enter_scene("explore")
	_check(am.play_sfx("boss_shield_hit") == null, "探索场景拒绝 Boss 护盾音")
	_check(am.play_sfx("gun_shot") != null, "探索场景允许枪声")
	_check(am.play_sfx("ui_click") != null, "探索场景允许 UI 点击音")
	_check(am.play_sfx_global("boss_shield_hit") != null, "全局强制播放可用")

	print("--- 9. 连发 ---")
	am.enter_scene("combat")
	_check(am.current_sfx_keys.has("gun_burst"), "战斗场景含连发枪声")
	var before: int = am.get_child_count()
	am.play_burst_global("gun_burst", 3, 0.02)
	_check(am.get_child_count() >= before + 1, "连发已启动（至少播出 1 发）")

	print("--- 10. 总线 ---")
	_check(am._safe_bus("SFX") in ["SFX", "Master"], "SFX 总线可用或已回退 Master")
	_check(am._safe_bus("Music") in ["Music", "Master"], "Music 总线可用或已回退 Master")

	print("--- 11. 自动接线配置 ---")
	var aw_path: String = "res://addons/qingyu_audio/data/auto_wire.json"
	_check(FileAccess.file_exists(aw_path), "auto_wire.json 存在")
	if FileAccess.file_exists(aw_path):
		var aw_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(aw_path))
		_check(aw_parsed is Dictionary, "auto_wire.json 可解析")
		if aw_parsed is Dictionary:
			var aw: Dictionary = aw_parsed as Dictionary
			_check(bool(aw.get("enabled", false)), "自动接线 enabled=true")
			_check(bool(aw.get("auto_scene", false)), "场景自动切换开启")
			_check(bool(aw.get("auto_ui_click", false)), "按钮点击音开启")
			_check(bool(aw.get("auto_footstep", false)), "脚步自动开关开启")
			var aw_rules: Array = aw.get("rules", []) as Array
			_check(aw_rules.size() > 0, "接线规则 %d 条" % aw_rules.size())
			var all_sfx_ok: bool = true
			for r in aw_rules:
				var sfx_key: String = String((r as Dictionary).get("sfx", ""))
				if not am.sfx_table.has(sfx_key):
					all_sfx_ok = false
					print("      规则指向不存在的音效: ", sfx_key)
			_check(all_sfx_ok, "规则音效名都存在于 sfx 表")
	_check(ResourceLoader.exists("res://addons/qingyu_audio/scripts/AudioAutoWire.gd"), "AudioAutoWire.gd 存在")
	_check(ResourceLoader.exists("res://addons/qingyu_audio/tools/wire_report.gd"), "wire_report.gd 存在")
	_check(ResourceLoader.exists("res://addons/qingyu_audio/data/library_index.json"), "library_index.json 存在")

	# 清理自检过程中创建的播放器，避免 --script 模式退出时的资源占用警告
	for child in am.get_children():
		if child is AudioStreamPlayer:
			child.free()

	print("=== 结果：%d 通过 / %d 失败 ===" % [passed, failed])
