extends Node
## AudioManager.gd — 场景感知的全局音频单例（Autoload 注册后即可全项目调用）
## 《青屿·归零》全量音效包：读取 data/scene_audio.json，按当前场景自动匹配音效包 + BGM。
##
## 注册方式：project.godot 的 [autoload] 段添加
##   AudioManager="*res://scripts/AudioManager.gd"
##
## 常用调用：
##   AudioManager.enter_scene("boss")              # 进入 Boss 场景：自动加载对应音效包 + 切 BGM
##   AudioManager.enter_scene(get_tree().current_scene.name)  # 直接用场景名自动匹配
##   AudioManager.play_sfx("gun_shot")             # 枪声：自动在变体里按真实度加权挑一个
##   AudioManager.play_burst("gun_burst", 4, 0.085)  # 连发突突：连播 4 发，间隔 0.085 秒
##   AudioManager.play_sfx("blade_swing")          # 挥刀
##   AudioManager.start_footstep_loop()           # 玩家开始跑动
##   AudioManager.stop_footstep_loop()            # 玩家停下
##   AudioManager.play_bgm("combat")
##   AudioManager.set_bus_volume("SFX", 0.8)
##
## 自适应选音：每个逻辑音效有多个变体（variants），带 realism 真实度评分。
## 播放时按 realism^power 加权随机 —— 优先更真实的录音，同时避免永远只响同一个文件。

const SFX_BUS := "SFX"
const BGM_BUS := "Music"

## 资源根目录在 _ready() 里按脚本自身位置推导：无论放在 res://scripts/
## 还是 res://addons/qingyu_audio/scripts/，都能找到同级的 data/ 与 audio/。
var base_dir: String = "res://"
var config_path: String = "res://data/scene_audio.json"
var sfx_dir: String = "res://audio/sfx/"
var bgm_dir: String = "res://audio/bgm/"

signal scene_changed(scene_id: String, scene_name: String, bgm_key: String, packs: Array)
signal sfx_played(key: String, code: String, realism: float)

var config: Dictionary = {}
var sfx_table: Dictionary = {}
var bgm_table: Dictionary = {}
var packs_table: Dictionary = {}
var scenes_table: Dictionary = {}
var adaptive: Dictionary = {}

var current_scene_id: String = ""
var current_scene_name: String = ""
var current_packs: Array = []
var current_sfx_keys: Array = []
var current_bgm_key: String = ""

## key → Array[Dictionary{stream, code, realism, file}]
var _sfx_variants: Dictionary = {}
## key → 上一次播的变体编号，用于避免连续重复
var _last_variant: Dictionary = {}
var _bgm_cache: Dictionary = {}
var _current_bgm_player: AudioStreamPlayer = null
var _footstep_player: AudioStreamPlayer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_resolve_base_dir()
	_load_config()
	enter_scene(String(config.get("default_scene", "explore")))


## 按脚本自身路径推导资源根目录（脚本位于 <base>/scripts/AudioManager.gd）。
func _resolve_base_dir() -> void:
	var script_path: String = get_script().resource_path
	if script_path.is_empty():
		return
	base_dir = script_path.get_base_dir().get_base_dir() + "/"
	config_path = base_dir + "data/scene_audio.json"
	sfx_dir = base_dir + "audio/sfx/"
	bgm_dir = base_dir + "audio/bgm/"


## 目标总线不存在时回退到 Master，保证合并进没有 SFX/Music 总线的工程也能出声。
func _safe_bus(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return bus_name
	return "Master"


## 退出时把还在播的音频全部停掉并断开流引用，避免引擎退出时报
## "resources still in use at exit"（退出时仍有音频资源被占用）。
func _exit_tree() -> void:
	_footstep_player = null
	_current_bgm_player = null
	_current_bgm_key_playing = ""
	for child in get_children():
		if child is AudioStreamPlayer:
			var p: AudioStreamPlayer = child
			p.stop()
			p.stream = null
	_sfx_variants.clear()
	_bgm_cache.clear()
	_last_variant.clear()


# ---------------------------------------------------------------- 配置读取
func _load_config() -> void:
	if not FileAccess.file_exists(config_path):
		push_error("[AudioManager] 找不到配置: " + config_path)
		return
	var text: String = FileAccess.get_file_as_string(config_path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("[AudioManager] scene_audio.json 解析失败")
		return
	config = parsed as Dictionary
	sfx_table = config.get("sfx", {}) as Dictionary
	bgm_table = config.get("bgm", {}) as Dictionary
	packs_table = config.get("packs", {}) as Dictionary
	scenes_table = config.get("scenes", {}) as Dictionary
	adaptive = config.get("adaptive", {}) as Dictionary


# -------------------------------------------------- 场景识别与音效包匹配
## 用场景名（或场景节点名）按 match 关键词打分，返回最合适的场景 ID。
func match_scene(scene_name: String) -> String:
	var best_id: String = ""
	var best_score: int = 0
	var lower: String = scene_name.to_lower()
	for sid in scenes_table.keys():
		var entry: Dictionary = scenes_table[sid] as Dictionary
		var kws: Array = entry.get("match", []) as Array
		var score: int = 0
		for kw in kws:
			var k: String = String(kw).to_lower()
			if not k.is_empty() and lower.contains(k):
				score += 1
		if score > best_score:
			best_score = score
			best_id = String(sid)
	if best_score > 0:
		return best_id
	return String(config.get("default_scene", "explore"))


## 进入场景：可传场景 ID（explore/combat/boss/chase/contaminated）或任意场景名自动匹配。
## 会自动预加载该场景所需音效包，并交叉淡入对应 BGM。
func enter_scene(target: String) -> void:
	var sid: String = target
	if not scenes_table.has(sid):
		sid = match_scene(target)
	if not scenes_table.has(sid):
		push_warning("[AudioManager] 配置未加载或找不到场景: " + target)
		return
	var entry: Dictionary = scenes_table[sid] as Dictionary
	current_scene_id = sid
	current_scene_name = String(entry.get("name", sid))
	current_packs = entry.get("packs", []) as Array
	current_bgm_key = String(entry.get("bgm", ""))
	current_sfx_keys = _collect_pack_sfx(current_packs)
	_preload_scene_packs()
	if not current_bgm_key.is_empty():
		play_bgm(current_bgm_key)
	scene_changed.emit(current_scene_id, current_scene_name, current_bgm_key, current_packs)


func _collect_pack_sfx(pack_ids: Array) -> Array:
	var keys: Array = []
	for pid in pack_ids:
		var p: Dictionary = packs_table.get(String(pid), {}) as Dictionary
		var items: Array = p.get("sfx", []) as Array
		for k in items:
			var key: String = String(k)
			if not keys.has(key):
				keys.append(key)
	return keys


## 只预加载「当前场景匹配到的音效包」，不加载其它场景的音，减少内存占用。
func _preload_scene_packs() -> void:
	for key in current_sfx_keys:
		_load_variants(String(key))
	if not current_bgm_key.is_empty():
		_load_bgm(current_bgm_key)


func get_scene_report() -> String:
	var pack_names: Array = []
	for pid in current_packs:
		var p: Dictionary = packs_table.get(String(pid), {}) as Dictionary
		pack_names.append(String(p.get("name", pid)))
	var lines: PackedStringArray = PackedStringArray()
	lines.append("当前场景：%s [%s]" % [current_scene_name, current_scene_id])
	lines.append("匹配音效包：%s" % ", ".join(PackedStringArray(pack_names)))
	lines.append("可用音效：%s" % ", ".join(PackedStringArray(current_sfx_keys)))
	lines.append("场景 BGM：%s" % current_bgm_key)
	var scene_entry: Dictionary = scenes_table.get(current_scene_id, {}) as Dictionary
	lines.append("说明：%s" % String(scene_entry.get("hint", "")))
	return "\n".join(lines)


# ---------------------------------------------------------------- 资源加载
## 载入某个逻辑音效的全部变体，返回 [{stream, code, realism, file}]。
func _load_variants(key: String) -> Array:
	if _sfx_variants.has(key):
		return _sfx_variants[key]
	var entry: Dictionary = sfx_table.get(key, {}) as Dictionary
	var raw: Array = entry.get("variants", []) as Array
	var out: Array = []
	if raw.is_empty():
		# 兼容只有 file 的旧格式
		var only: String = String(entry.get("file", ""))
		if not only.is_empty():
			raw = [{"file": only, "code": String(entry.get("code", "")), "realism": 0.5}]
	for v in raw:
		var d: Dictionary = v as Dictionary
		var fname: String = String(d.get("file", ""))
		if fname.is_empty():
			continue
		var path: String = sfx_dir + fname
		if not ResourceLoader.exists(path):
			push_warning("[AudioManager] 音效文件缺失: " + path)
			continue
		var stream: AudioStream = load(path)
		if bool(entry.get("loop", false)) and stream is AudioStreamWAV:
			_set_wav_loop(stream as AudioStreamWAV)
		out.append({
			"stream": stream,
			"code": String(d.get("code", "")),
			"realism": float(d.get("realism", 0.5)),
			"file": fname,
		})
	_sfx_variants[key] = out
	return out


## 自适应挑一个变体：按 realism^power 加权随机，并避开上一次刚播过的那个。
func _pick_variant(key: String) -> Dictionary:
	var list: Array = _load_variants(key)
	if list.is_empty():
		return {}
	if list.size() == 1:
		return list[0]
	var power: float = float(adaptive.get("realism_power", 3.0))
	var avoid: bool = bool(adaptive.get("avoid_repeat", true))
	var last_code: String = String(_last_variant.get(key, ""))
	var weights: Array = []
	var total: float = 0.0
	for v in list:
		var d: Dictionary = v as Dictionary
		var w: float = pow(maxf(0.01, float(d.get("realism", 0.5))), power)
		if avoid and String(d.get("code", "")) == last_code:
			w *= 0.15  # 刚播过的降权，避免听感重复
		weights.append(w)
		total += w
	var roll: float = randf() * total
	var acc: float = 0.0
	var chosen: Dictionary = list[list.size() - 1]
	for i in range(list.size()):
		acc += float(weights[i])
		if roll <= acc:
			chosen = list[i]
			break
	_last_variant[key] = String(chosen.get("code", ""))
	return chosen


## 兼容旧接口：返回真实度最高的那个变体（不做随机）。
func _load_sfx(key: String) -> AudioStream:
	var list: Array = _load_variants(key)
	if list.is_empty():
		return null
	return (list[0] as Dictionary).get("stream") as AudioStream


func _load_bgm(key: String) -> AudioStream:
	if _bgm_cache.has(key):
		return _bgm_cache[key]
	var entry: Dictionary = bgm_table.get(key, {}) as Dictionary
	var fname: String = String(entry.get("file", ""))
	if fname.is_empty():
		return null
	var path: String = bgm_dir + fname
	if not ResourceLoader.exists(path):
		push_warning("[AudioManager] BGM 文件缺失: " + path)
		return null
	var stream: AudioStream = load(path)
	if stream is AudioStreamWAV:
		_set_wav_loop(stream as AudioStreamWAV)  # BGM 一律循环
	_bgm_cache[key] = stream
	return stream


func _set_wav_loop(w: AudioStreamWAV) -> void:
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = int(w.get_length() * float(w.mix_rate))


# ---------------------------------------------------------------- 播放接口
## 播放音效。只允许播放当前场景匹配包内的音效；需要跨场景强制播放用 play_sfx_global。
func play_sfx(key: String, volume_db: float = 0.0, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if not current_sfx_keys.has(key):
		push_warning("[AudioManager] '%s' 不属于当前场景 [%s] 的音效包，已忽略" % [key, current_scene_id])
		return null
	return _spawn_sfx(key, volume_db, pitch_scale)


func play_sfx_global(key: String, volume_db: float = 0.0, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	return _spawn_sfx(key, volume_db, pitch_scale)


func _spawn_sfx(key: String, volume_db: float, pitch_scale: float) -> AudioStreamPlayer:
	var v: Dictionary = _pick_variant(key)
	if v.is_empty():
		push_warning("[AudioManager] 音效不存在: " + key)
		return null
	var entry: Dictionary = sfx_table.get(key, {}) as Dictionary
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = v.get("stream") as AudioStream
	player.bus = _safe_bus(String(entry.get("bus", SFX_BUS)))
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	sfx_played.emit(key, String(v.get("code", "")), float(v.get("realism", 0.0)))
	return player


## 连发：按间隔连续播 count 次，每次都重新按真实度挑变体（枪声「突突突」用）。
## 例：AudioManager.play_burst("gun_burst", 4, 0.085)
func play_burst(key: String, count: int = 3, interval: float = 0.085,
		volume_db: float = 0.0, pitch_scale: float = 1.0) -> void:
	if not current_sfx_keys.has(key):
		push_warning("[AudioManager] '%s' 不属于当前场景 [%s] 的音效包，已忽略" % [key, current_scene_id])
		return
	play_burst_global(key, count, interval, volume_db, pitch_scale)


func play_burst_global(key: String, count: int = 3, interval: float = 0.085,
		volume_db: float = 0.0, pitch_scale: float = 1.0) -> void:
	for i in range(maxi(1, count)):
		_spawn_sfx(key, volume_db, pitch_scale * randf_range(0.97, 1.03))
		if i < count - 1:
			await get_tree().create_timer(maxf(0.01, interval)).timeout


## 玩家跑动：循环播放脚步，停下时调用 stop_footstep_loop()。
## key 可换成其它地面循环：footstep_loop_metal / _concrete / _grass / _wood / _heavy。
func start_footstep_loop(volume_db: float = -3.0, pitch_scale: float = 1.0, key: String = "footstep_run") -> void:
	if _footstep_player and _footstep_player.playing:
		_footstep_player.pitch_scale = pitch_scale
		return
	var stream: AudioStream = _load_sfx(key)
	if stream == null:
		return
	_footstep_player = AudioStreamPlayer.new()
	_footstep_player.stream = stream
	_footstep_player.bus = _safe_bus(SFX_BUS)
	_footstep_player.volume_db = volume_db
	_footstep_player.pitch_scale = pitch_scale
	add_child(_footstep_player)
	_footstep_player.play()


func stop_footstep_loop() -> void:
	if _footstep_player:
		_footstep_player.queue_free()
		_footstep_player = null


func set_footstep_pitch(pitch_scale: float) -> void:
	if _footstep_player:
		_footstep_player.pitch_scale = clampf(pitch_scale, 0.5, 2.0)


## 播放 BGM，交叉淡入淡出；重复调用同一首不会重播。
func play_bgm(key: String, fade_seconds: float = 1.0, volume_db: float = -6.0) -> void:
	if not bgm_table.has(key):
		push_warning("[AudioManager] BGM 不存在: " + key)
		return
	if _current_bgm_player and _current_bgm_player.playing and _current_bgm_key_playing == key:
		return
	var stream: AudioStream = _load_bgm(key)
	if stream == null:
		return
	if _current_bgm_player:
		_fade_out_and_free(_current_bgm_player, fade_seconds)
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = stream
	player.bus = _safe_bus(BGM_BUS)
	player.volume_db = volume_db - 40.0
	add_child(player)
	player.play()
	_tween_volume(player, volume_db, fade_seconds)
	_current_bgm_player = player
	_current_bgm_key_playing = key


var _current_bgm_key_playing: String = ""


func stop_bgm(fade_seconds: float = 1.0) -> void:
	if _current_bgm_player:
		_fade_out_and_free(_current_bgm_player, fade_seconds)
		_current_bgm_player = null
		_current_bgm_key_playing = ""


func _tween_volume(player: AudioStreamPlayer, target_db: float, dur: float) -> void:
	var t: Tween = create_tween()
	t.tween_property(player, "volume_db", target_db, maxf(0.01, dur))


func _fade_out_and_free(player: AudioStreamPlayer, dur: float) -> void:
	var t: Tween = create_tween()
	t.tween_property(player, "volume_db", -60.0, maxf(0.01, dur))
	t.tween_callback(player.queue_free)


## 设置总线音量（0~1），用于设置界面。bus_name 为 "SFX" 或 "Music"。
func set_bus_volume(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(linear, 0.0001, 1.0)))
