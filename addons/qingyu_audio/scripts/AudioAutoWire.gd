extends Node
## AudioAutoWire.gd — 零代码自动接线（Autoload，需注册在 AudioManager 之后）
## 《青屿·归零》音效包：合并进工程后**不用改伙伴任何一行代码**，自动完成：
##   1. 监听场景切换 → 按场景名自动匹配音效包 + 切换 BGM
##   2. 扫描场景里的按钮（BaseButton）→ 自动接上 ui_click 点击音
##   3. 找到玩家刚体（CharacterBody2D/3D）→ 按移动速度自动开关脚步循环
##   4. 按 data/auto_wire.json 的 rules，用「节点名关键词 + 信号」自动接
##      枪声 / 连发 / 重炮 / 挥刀 / 刀命中 / 命中金属 / 命中怪物 / 玩家受击 /
##      拾取 / Boss 护盾 / 技能 / 推进器 / 怪物嘶吼 / 电弧
##   5. 规则里配了 burst_count 的（如连发枪）会自动按间隔连播
##
## 只做「连接信号」，不修改伙伴工程的任何场景或脚本文件。
## 想关掉某项：改 data/auto_wire.json 里的 enabled / auto_scene / auto_ui_click / auto_footstep。
## 手动补事件：直接调 AudioManager.play_sfx("gun_shot") 或 AudioManager.play_burst("gun_burst", 4, 0.085)。

const CFG_FILE := "auto_wire.json"

var base_dir: String = "res://"
var cfg: Dictionary = {}
var rules: Array = []
var am: Node = null
## sfx → {count, interval}，来自规则里的 burst_count / burst_interval
var burst_cfg: Dictionary = {}

var _wired: Dictionary = {}
## 「节点实例 + 信号」→ 音效名，防止同一信号被多条规则重复接线
var _node_sig: Dictionary = {}
var _last_play: Dictionary = {}
var _foot_body: Node = null
var _foot_on: bool = false
var _min_interval: float = 0.05


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_resolve_base_dir()
	_load_cfg()

	am = _resolve_audio_manager()
	if am == null:
		push_warning("[AudioAutoWire] 未找到本插件的音频单例（AudioManager / QingyuAudio），自动接线已停用")
		return

	if not bool(cfg.get("enabled", true)):
		print("[AudioAutoWire] enabled=false，自动接线已关闭")
		return

	_min_interval = float(cfg.get("min_interval", 0.05))
	if bool(cfg.get("auto_scene", true)):
		get_tree().scene_changed.connect(_on_scene_changed)
	get_tree().node_added.connect(_on_node_added)

	var cur: Node = get_tree().current_scene
	if cur:
		_apply_scene.call_deferred(cur)


func _resolve_base_dir() -> void:
	var script_path: String = get_script().resource_path
	if script_path.is_empty():
		return
	base_dir = script_path.get_base_dir().get_base_dir() + "/"


## 只认「脚本路径就是本插件 AudioManager.gd」的单例：
## 伙伴工程可能已有自己的 AudioManager，不能只看节点名。
func _resolve_audio_manager() -> Node:
	var want: String = base_dir + "scripts/AudioManager.gd"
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


func _load_cfg() -> void:
	var path: String = base_dir + "data/" + CFG_FILE
	if not FileAccess.file_exists(path):
		push_warning("[AudioAutoWire] 找不到配置: " + path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_warning("[AudioAutoWire] auto_wire.json 解析失败")
		return
	cfg = parsed as Dictionary
	rules = cfg.get("rules", []) as Array
	burst_cfg = {}
	for rule in rules:
		var r: Dictionary = rule as Dictionary
		var sfx: String = String(r.get("sfx", ""))
		var count: int = int(r.get("burst_count", 0))
		if sfx.is_empty() or count <= 1:
			continue
		burst_cfg[sfx] = {
			"count": count,
			"interval": float(r.get("burst_interval", 0.085)),
		}


# ---------------------------------------------------------------- 场景切换
## 注意：Godot 4.8 的 SceneTree.scene_changed 不带参数，场景要自己从 current_scene 取。
func _on_scene_changed() -> void:
	_apply_scene.call_deferred(get_tree().current_scene)


func _apply_scene(scene: Node) -> void:
	if scene == null or not is_instance_valid(scene):
		return
	if bool(cfg.get("auto_scene", true)):
		am.enter_scene(String(scene.name))
	_foot_body = null
	_wire_tree(scene)


func _wire_tree(root_node: Node) -> void:
	if root_node == null or not is_instance_valid(root_node):
		return
	_try_wire(root_node)
	for child in root_node.get_children():
		_wire_tree(child)


func _on_node_added(node: Node) -> void:
	_try_wire(node)


# ---------------------------------------------------------------- 规则接线
func _try_wire(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if bool(cfg.get("auto_ui_click", true)) and node is BaseButton:
		_claim(node, "pressed", "ui_click")
		_connect_once(node, "pressed", "ui_click", 0, bool(cfg.get("ui_click_global", true)))
	# 规则按 JSON 里的顺序匹配：同一个「节点 + 信号」只归第一条命中的规则，
	# 避免一个节点同时被接上多个音效（例如刀命中 + 挥刀一起响）。
	for rule in rules:
		var r: Dictionary = rule as Dictionary
		var sfx: String = String(r.get("sfx", ""))
		if sfx.is_empty():
			continue
		if not _match_rule(node, r):
			continue
		var use_global: bool = bool(r.get("global", false))
		for sig in (r.get("signals", []) as Array):
			var sig_name: String = String(sig)
			var arity: int = _signal_arity(node, sig_name)
			if arity < 0:
				continue
			if not _claim(node, sig_name, sfx):
				continue
			_connect_once(node, sig_name, sfx, arity, use_global)


## 记录「节点 + 信号」归属；已被更优先规则占用则返回 false。
func _claim(node: Node, sig: String, sfx: String) -> bool:
	var key: String = "%d|%s" % [node.get_instance_id(), sig]
	if _node_sig.has(key):
		return false
	_node_sig[key] = sfx
	return true


func _match_rule(node: Node, r: Dictionary) -> bool:
	var types: Array = r.get("node_types", []) as Array
	if not types.is_empty():
		var hit: bool = false
		for t in types:
			if node.is_class(String(t)):
				hit = true
				break
		if not hit:
			return false
	var kws: Array = r.get("name_contains", []) as Array
	if kws.is_empty():
		return true
	var lower: String = String(node.name).to_lower()
	for kw in kws:
		var k: String = String(kw).to_lower()
		if not k.is_empty() and lower.contains(k):
			return true
	return false


func _signal_arity(node: Object, sig: String) -> int:
	for d in node.get_signal_list():
		if String((d as Dictionary).get("name", "")) == sig:
			return ((d as Dictionary).get("args", []) as Array).size()
	return -1


func _connect_once(node: Node, sig: String, sfx: String, arity: int, use_global: bool) -> void:
	if not node.has_signal(sig):
		return
	var key: String = "%d|%s|%s" % [node.get_instance_id(), sig, sfx]
	if _wired.has(key):
		return
	_wired[key] = true
	if arity == 0:
		node.connect(sig, _on_sig0.bind(sfx, use_global))
	else:
		node.connect(sig, _on_sig1.bind(sfx, use_global))


func _on_sig0(sfx: String, use_global: bool) -> void:
	play(sfx, use_global)


func _on_sig1(_arg: Variant, sfx: String, use_global: bool) -> void:
	play(sfx, use_global)


## 播放音效：先按当前场景包放行，被拒绝时回退到全局强制播放，保证自动接线一定能出声。
## 规则里配了 burst_count 的音效（如连发枪）会自动按间隔连播。
func play(sfx: String, use_global: bool = false) -> void:
	if am == null:
		return
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var last: float = float(_last_play.get(sfx, -999.0))
	if now - last < _min_interval:
		return
	_last_play[sfx] = now

	if burst_cfg.has(sfx):
		var b: Dictionary = burst_cfg[sfx] as Dictionary
		var count: int = int(b.get("count", 3))
		var interval: float = float(b.get("interval", 0.085))
		if use_global or not (am.current_sfx_keys as Array).has(sfx):
			am.play_burst_global(sfx, count, interval)
		else:
			am.play_burst(sfx, count, interval)
		return

	if use_global:
		am.play_sfx_global(sfx)
		return
	var p: Variant = am.play_sfx(sfx)
	if p == null:
		am.play_sfx_global(sfx)


# ---------------------------------------------------------------- 脚步自动开关
func _process(_delta: float) -> void:
	if am == null or not bool(cfg.get("auto_footstep", true)):
		return
	var body: Node = _find_body()
	if body == null:
		if _foot_on:
			am.stop_footstep_loop()
			_foot_on = false
		return
	var v: Variant = body.get("velocity")
	if v == null:
		return
	var speed: float = 0.0
	if v is Vector2:
		speed = (v as Vector2).length()
	elif v is Vector3:
		speed = (v as Vector3).length()
	var fcfg: Dictionary = cfg.get("footstep", {}) as Dictionary
	var threshold: float = float(fcfg.get("velocity_threshold", 80.0))
	var foot_key: String = String(fcfg.get("sfx_key", "footstep_run"))
	if speed > threshold:
		if not _foot_on:
			am.start_footstep_loop(-3.0, 1.0, foot_key)
			_foot_on = true
		if bool(fcfg.get("pitch_by_speed", true)):
			var ref: float = maxf(1.0, float(fcfg.get("speed_for_max_pitch", 600.0)))
			am.set_footstep_pitch(clampf(0.92 + 0.16 * speed / ref, 0.9, 1.12))
	elif _foot_on:
		am.stop_footstep_loop()
		_foot_on = false


func _find_body() -> Node:
	if _foot_body != null and is_instance_valid(_foot_body) and _foot_body.is_inside_tree():
		return _foot_body
	var fcfg: Dictionary = cfg.get("footstep", {}) as Dictionary
	for g in (fcfg.get("body_groups", []) as Array):
		var nodes: Array = get_tree().get_nodes_in_group(String(g))
		for n in nodes:
			if n is CharacterBody2D or n is CharacterBody3D:
				_foot_body = n
				return _foot_body
	var scene: Node = get_tree().current_scene
	if scene:
		var found: Node = _search_body(scene, fcfg)
		if found:
			_foot_body = found
			return _foot_body
	return null


func _search_body(node: Node, fcfg: Dictionary) -> Node:
	if node is CharacterBody2D or node is CharacterBody3D:
		var kws: Array = fcfg.get("body_name_contains", []) as Array
		if kws.is_empty():
			return node
		var lower: String = String(node.name).to_lower()
		for kw in kws:
			var k: String = String(kw).to_lower()
			if not k.is_empty() and lower.contains(k):
				return node
	for child in node.get_children():
		var r: Node = _search_body(child, fcfg)
		if r:
			return r
	return null


## 供 Agent / 伙伴手动触发（等价于 play_sfx，但带防抖与回退）。
func trigger(sfx: String) -> void:
	play(sfx, false)


## 返回自动接线状态，供自检与 Agent 报告使用。
func get_report() -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("自动接线：%s" % ("已启用" if am != null and bool(cfg.get("enabled", true)) else "未启用"))
	lines.append("规则数：%d" % rules.size())
	lines.append("已连接信号：%d" % _wired.size())
	lines.append("脚步循环：%s" % ("播放中" if _foot_on else "停止"))
	lines.append("当前场景：%s" % String(am.current_scene_id) if am != null else "当前场景：未知")
	return "\n".join(lines)
