extends SceneTree
## 接线预检报告（静态扫描，不运行游戏）：
## 列出伙伴工程里会被 AudioAutoWire 自动接上的节点、场景匹配结果、可能漏掉的地方。
## 运行：
##   Godot --headless --path <工程目录> --script res://addons/qingyu_audio/tools/wire_report.gd
## 输出：可读文本 + 一段 JSON（供 Agent 解析）

const AM = preload("res://addons/qingyu_audio/scripts/AudioManager.gd")
const SCENE_EXTS: Array[String] = [".tscn", ".scn"]
const SKIP_DIRS: Array[String] = [".godot", "addons", ".git", "export", "build"]

var am: Node
var aw_cfg: Dictionary = {}
var rules: Array = []
var ran: bool = false
var out: Dictionary = {}


func _init() -> void:
	am = AM.new()
	am.name = "AudioManager"
	root.add_child(am)
	am._resolve_base_dir()
	am._load_config()

	var cfg_path: String = "res://addons/qingyu_audio/data/auto_wire.json"
	if FileAccess.file_exists(cfg_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
		if parsed is Dictionary:
			aw_cfg = parsed as Dictionary
			rules = aw_cfg.get("rules", []) as Array


func _process(_delta: float) -> bool:
	if not ran:
		ran = true
		_run()
	quit(0)
	return true


func _run() -> void:
	var scene_files: Array[String] = []
	_collect_scenes("res://", scene_files)

	var scenes_report: Array = []
	var wired_total: int = 0
	var buttons_total: int = 0

	for path in scene_files:
		var info: Dictionary = _scan_scene(path)
		scenes_report.append(info)
		wired_total += (info.get("wired", []) as Array).size()
		buttons_total += int(info.get("buttons", 0))

	var foot: Dictionary = aw_cfg.get("footstep", {}) as Dictionary
	out = {
		"ok": true,
		"auto_wire_enabled": bool(aw_cfg.get("enabled", true)),
		"scenes_scanned": scene_files.size(),
		"scene_matches": scenes_report,
		"signals_to_connect": wired_total,
		"buttons_found": buttons_total,
		"footstep": {
			"auto": bool(aw_cfg.get("auto_footstep", true)),
			"velocity_threshold": float(foot.get("velocity_threshold", 80.0)),
			"body_groups": foot.get("body_groups", []),
			"body_name_contains": foot.get("body_name_contains", []),
		},
		"rules": _rules_summary(),
		"hints": _hints(scenes_report, buttons_total),
	}

	print("=== 青屿归零 音效包 · 自动接线预检 ===")
	print("扫描场景文件：%d" % scene_files.size())
	for info in scenes_report:
		print("  %s" % String(info.get("path")))
		print("    场景名 %s → 匹配 [%s] · BGM=%s · 包=%s" % [
			String(info.get("root_name", "?")),
			String(info.get("matched_scene", "?")),
			String(info.get("bgm", "?")),
			", ".join(PackedStringArray(info.get("packs", [])))
		])
		if int(info.get("buttons", 0)) > 0:
			print("    按钮 %d 个 → ui_click" % int(info.get("buttons", 0)))
		for w in (info.get("wired", []) as Array):
			print("    %s" % String(w))
		if (info.get("bodies", []) as Array).size() > 0:
			print("    玩家候选刚体：%s" % ", ".join(PackedStringArray(info.get("bodies", []))))
	for h in (out.get("hints", []) as Array):
		print("提示：%s" % String(h))
	print("--- JSON ---")
	print(JSON.stringify(out, "  "))


func _rules_summary() -> Array:
	var arr: Array = []
	for r in rules:
		var d: Dictionary = r as Dictionary
		arr.append({
			"name": String(d.get("name", "")),
			"sfx": String(d.get("sfx", "")),
			"signals": d.get("signals", []),
			"node_types": d.get("node_types", []),
			"name_contains": d.get("name_contains", []),
			"global": bool(d.get("global", false)),
			"burst_count": int(d.get("burst_count", 0)),
			"burst_interval": float(d.get("burst_interval", 0.0)),
		})
	return arr


func _hints(scenes_report: Array, buttons_total: int) -> Array:
	var hints: Array = []
	if not bool(aw_cfg.get("enabled", true)):
		hints.append("auto_wire.json 的 enabled=false，自动接线已关闭，音效不会自动触发。")
	if scenes_report.is_empty():
		hints.append("工程里没有找到 .tscn/.scn 场景文件，确认这是正确的 Godot 工程目录。")
	var unmatched: int = 0
	for info in scenes_report:
		if not bool(info.get("matched_by_keyword", false)):
			unmatched += 1
	if unmatched > 0:
		hints.append("%d 个场景靠默认场景兜底，建议在 scene_audio.json 的 scenes.<id>.match 里补伙伴的场景名关键词。" % unmatched)
	if buttons_total == 0:
		hints.append("没扫到按钮节点，UI 点击音不会触发；若 UI 是代码动态创建的，运行时会由 node_added 兜底。")
	var bodies: int = 0
	for info in scenes_report:
		bodies += (info.get("bodies", []) as Array).size()
	if bodies == 0:
		hints.append("没扫到 CharacterBody2D/3D，脚步循环不会触发；确认伙伴玩家节点类型，或在 footstep.body_groups 里补组名。")
	return hints


func _collect_scenes(dir_path: String, result: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var name: String = dir.get_next()
		if name.is_empty():
			break
		if name.begins_with("."):
			continue
		var full: String = dir_path.path_join(name)
		if dir.current_is_dir():
			if SKIP_DIRS.has(name):
				continue
			_collect_scenes(full, result)
		else:
			for ext in SCENE_EXTS:
				if name.ends_with(ext):
					result.append(full)
					break
	dir.list_dir_end()


func _scan_scene(path: String) -> Dictionary:
	var info: Dictionary = {
		"path": path,
		"root_name": "",
		"matched_scene": "",
		"matched_by_keyword": false,
		"bgm": "",
		"packs": [],
		"buttons": 0,
		"wired": [],
		"bodies": [],
	}
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		return info

	var node_re: RegEx = RegEx.new()
	node_re.compile('\\[node name="([^"]+)"(?: type="([^"]+)")?')
	var root_found: bool = false
	for m in node_re.search_all(text):
		var n_name: String = m.get_string(1)
		var n_type: String = m.get_string(2)
		if not root_found:
			root_found = true
			info["root_name"] = n_name
			var sid: String = am.match_scene(n_name)
			info["matched_scene"] = sid
			var entry: Dictionary = am.scenes_table.get(sid, {}) as Dictionary
			info["bgm"] = String(entry.get("bgm", ""))
			var pk: Array = []
			for x in (entry.get("packs", []) as Array):
				pk.append(String(x))
			info["packs"] = pk
			info["matched_by_keyword"] = _keyword_hit(n_name)
		if n_type == "Button" or n_type == "TextureButton" or n_type == "CheckBox" \
				or n_type == "OptionButton" or n_type == "MenuButton" or n_type == "LinkButton":
			info["buttons"] = int(info["buttons"]) + 1
		if n_type == "CharacterBody2D" or n_type == "CharacterBody3D":
			(info["bodies"] as Array).append("%s (%s)" % [n_name, n_type])
		var claimed_sigs: Dictionary = {}
		if n_type == "Button" or n_type == "TextureButton" or n_type == "CheckBox" \
				or n_type == "OptionButton" or n_type == "MenuButton" or n_type == "LinkButton":
			claimed_sigs["%s|pressed" % n_name] = true
		for r in rules:
			var d: Dictionary = r as Dictionary
			if not _rule_hit(n_name, n_type, d):
				continue
			# 与运行时一致：同一个「节点 + 信号」只归第一条命中的规则
			var claimed: Array = []
			for sig in (d.get("signals", []) as Array):
				var sig_name: String = String(sig)
				var claim_key: String = "%s|%s" % [n_name, sig_name]
				if claimed_sigs.has(claim_key):
					continue
				claimed_sigs[claim_key] = true
				claimed.append(sig_name)
			if claimed.is_empty():
				continue
			var burst: int = int(d.get("burst_count", 0))
			var burst_note: String = " ×%d 连发" % burst if burst > 1 else ""
			(info["wired"] as Array).append(
				"%s (%s) → %s%s [%s]" % [n_name, n_type, String(d.get("sfx", "")), burst_note,
				", ".join(PackedStringArray(claimed))])
	return info


func _keyword_hit(scene_name: String) -> bool:
	var lower: String = scene_name.to_lower()
	for sid in am.scenes_table.keys():
		var entry: Dictionary = am.scenes_table[sid] as Dictionary
		for kw in (entry.get("match", []) as Array):
			var k: String = String(kw).to_lower()
			if not k.is_empty() and lower.contains(k):
				return true
	return false


func _rule_hit(node_name: String, node_type: String, r: Dictionary) -> bool:
	var types: Array = r.get("node_types", []) as Array
	if not types.is_empty() and not types.has(node_type):
		return false
	var kws: Array = r.get("name_contains", []) as Array
	if kws.is_empty():
		return true
	var lower: String = node_name.to_lower()
	for kw in kws:
		var k: String = String(kw).to_lower()
		if not k.is_empty() and lower.contains(k):
			return true
	return false
