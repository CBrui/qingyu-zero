extends Node
## 全局状态单例（Autoload）—— 唯一真相源
## 技术文档 1.3 / 2.5 / 2.6 / 2.8
## 约定：所有数值来自 data/*.json；本类只保存运行态与派生属性。

signal stats_changed
signal hp_changed(hp: float, max_hp: float)
signal energy_changed(energy: float, max_energy: float)
signal exp_changed(exp: int, exp_to_next: int, level: int)
signal level_up(new_level: int)
signal equipment_changed(equipped_ids: Array)
signal weapon_changed(weapon_id: String)
signal region_cleared(region_id: String)
signal player_died
signal player_hit(amount: float)
signal toast_requested(text: String)

const ENEMIES_PATH := "res://data/enemies.json"
const EQUIPMENT_PATH := "res://data/equipment.json"
const LEVEL_UP_PATH := "res://data/level_up.json"
const REGIONS_PATH := "res://data/regions.json"
const MISSIONS_PATH := "res://data/missions.json"

# ---------- 数据表（只读） ----------
var enemies_db: Dictionary = {}
var equipment_db: Dictionary = {}
var regions_db: Dictionary = {}
var regions_order: Array = []
var level_cfg: Dictionary = {}
var missions_db: Dictionary = {}
var island_info: Dictionary = {}

# ---------- 运行态 ----------
var level: int = 1
var exp: int = 0
var exp_to_next: int = 100
var base_max_hp: float = 100.0
var base_attack: float = 10.0
var base_defense: float = 2.0
var base_speed: float = 5.0
var hp: float = 100.0
var energy: float = 100.0
var max_energy: float = 100.0
var equipped: Array = []
var active_weapon: String = "standard_tool"
var previous_weapon: String = ""
var cleared_regions: Array = []
var restarted_regions: Array = []
var dropped_once: Array = []
var story_seen: Array = []
var completed_sites: Array = []
var checkpoint_region: String = "dock"
var current_region: String = "dock"
var play_time: float = 0.0
var game_over: bool = false
var victory: bool = false
var ui_blocked: bool = false
var prompt_text: String = ""
var spawn_hint: String = "start"
var skill_cd_remaining: float = 0.0
var skill_cd_total: float = 0.0
## 当前是否有能源节点正在被修复：怪物会因此扩大索敌，主动阻挠读条
var repair_active: bool = false

# ---------- 派生属性（基础 + 装备） ----------
var stat_max_hp: float = 100.0
var stat_attack: float = 10.0
var stat_defense: float = 2.0
var stat_speed: float = 5.0
var stat_resistances: Dictionary = {}
var stat_traits: Array = []

var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_data()
	_setup_input_map()
	reset_new_game()


func _process(delta: float) -> void:
	if not ui_blocked and not game_over and not victory:
		play_time += delta


# =====================================================================
# 数据加载
# =====================================================================

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("缺少数据文件：" + path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("JSON 解析失败：" + path)
		return {}
	return parsed


func _load_data() -> void:
	enemies_db.clear()
	equipment_db.clear()
	regions_db.clear()
	regions_order.clear()

	for item in _read_json(ENEMIES_PATH).get("enemies", []):
		enemies_db[String(item.get("id", ""))] = item
	for item in _read_json(EQUIPMENT_PATH).get("equipment", []):
		equipment_db[String(item.get("id", ""))] = item
	var regions_data := _read_json(REGIONS_PATH)
	for item in regions_data.get("regions", []):
		var rid := String(item.get("id", ""))
		regions_db[rid] = item
		regions_order.append(rid)
	level_cfg = _read_json(LEVEL_UP_PATH)
	var missions_data := _read_json(MISSIONS_PATH)
	missions_db = missions_data.get("regions", {})
	island_info = missions_data.get("island", {})


# =====================================================================
# 输入映射（技术文档 2.1：move_forward/back/left/right、attack、skill、interact、dodge）
# =====================================================================

func _setup_input_map() -> void:
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("attack", [KEY_J])
	_add_key_action("skill", [KEY_K])
	_add_key_action("interact", [KEY_E])
	_add_key_action("dodge", [KEY_SHIFT])
	# 武器切换：1–4 选槽位，Q 快速切换
	_add_key_action("weapon_1", [KEY_1])
	_add_key_action("weapon_2", [KEY_2])
	_add_key_action("weapon_3", [KEY_3])
	_add_key_action("weapon_4", [KEY_4])
	_add_key_action("weapon_quick", [KEY_Q])


func _add_key_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


# =====================================================================
# 新游戏 / 重开
# =====================================================================

func reset_new_game() -> void:
	var s: Dictionary = level_cfg.get("starting_stats", {})
	level = int(s.get("level", 1))
	exp = int(s.get("exp", 0))
	base_max_hp = float(s.get("max_hp", 100.0))
	base_attack = float(s.get("attack", 10.0))
	base_defense = float(s.get("defense", 2.0))
	base_speed = float(s.get("speed", 5.0))
	max_energy = float(s.get("energy", 100.0))
	energy = max_energy

	equipped.clear()
	active_weapon = "standard_tool"
	previous_weapon = ""
	cleared_regions.clear()
	restarted_regions.clear()
	dropped_once.clear()
	story_seen.clear()
	completed_sites.clear()
	checkpoint_region = "dock"
	current_region = "dock"
	play_time = 0.0
	game_over = false
	victory = false
	ui_blocked = false
	prompt_text = ""
	spawn_hint = "start"
	skill_cd_remaining = 0.0
	skill_cd_total = 0.0
	repair_active = false

	var curve: Dictionary = level_cfg.get("curve", {})
	exp_to_next = int(round(float(curve.get("base", 100.0)) * pow(float(curve.get("growth", 1.0)), float(level - 1))))
	rng.seed = int(level_cfg.get("rng_seed", 20260401))

	_recompute()
	hp = stat_max_hp
	_emit_all()


func _recompute() -> void:
	# 武器只算当前激活的一把；护甲 / 靴子等非武器装备常驻生效
	var effective: Array = []
	for id in equipped:
		var item: Dictionary = equipment_db.get(String(id), {})
		if String(item.get("slot", "")) == "weapon" and String(id) != active_weapon:
			continue
		effective.append(id)
	var f: Dictionary = EquipmentSystem.compute_final_stats(
		{"max_hp": base_max_hp, "attack": base_attack, "defense": base_defense, "speed": base_speed},
		effective, equipment_db)
	stat_max_hp = float(f.get("max_hp", base_max_hp))
	stat_attack = float(f.get("attack", base_attack))
	stat_defense = float(f.get("defense", base_defense))
	stat_speed = float(f.get("speed", base_speed))
	stat_resistances = f.get("resistances", {})
	stat_traits = f.get("traits", [])
	if hp > stat_max_hp:
		hp = stat_max_hp


func _emit_all() -> void:
	stats_changed.emit()
	hp_changed.emit(hp, stat_max_hp)
	energy_changed.emit(energy, max_energy)
	exp_changed.emit(exp, exp_to_next, level)
	equipment_changed.emit(equipped)
	weapon_changed.emit(active_weapon)


# =====================================================================
# 成长 / 装备
# =====================================================================

func add_exp(amount: int) -> void:
	if amount <= 0:
		return
	exp += amount
	var cap: int = int(level_cfg.get("level_cap", 99))
	var per_level: Dictionary = level_cfg.get("per_level", {})
	var curve: Dictionary = level_cfg.get("curve", {})
	var leveled := false
	while exp >= exp_to_next and level < cap:
		exp -= exp_to_next
		level += 1
		leveled = true
		base_max_hp += float(per_level.get("max_hp", 0.0))
		base_attack += float(per_level.get("attack", 0.0))
		base_defense += float(per_level.get("defense", 0.0))
		base_speed += float(per_level.get("speed", 0.0))
		exp_to_next = int(round(float(curve.get("base", 100.0)) * pow(float(curve.get("growth", 1.0)), float(level - 1))))
		_recompute()
		if bool(level_cfg.get("heal_on_level_up", true)):
			hp = stat_max_hp
			energy = max_energy
		level_up.emit(level)
	if leveled:
		_emit_all()
	else:
		exp_changed.emit(exp, exp_to_next, level)


func equip(item_id: String) -> bool:
	if not equipment_db.has(item_id):
		return false
	if equipped.has(item_id):
		return false
	equipped.append(item_id)
	var is_weapon: bool = String(equipment_db.get(item_id, {}).get("slot", "")) == "weapon"
	if is_weapon:
		previous_weapon = active_weapon
		active_weapon = item_id
	_recompute()
	equipment_changed.emit(equipped)
	if is_weapon:
		weapon_changed.emit(active_weapon)
	stats_changed.emit()
	hp_changed.emit(hp, stat_max_hp)
	return true


# =====================================================================
# 武器切换（1–4 选槽位，Q 快速切换）
# =====================================================================

func weapon_slots() -> Array:
	## 按 weapon_slot 升序返回全部武器 id（数据驱动，新增武器自动进槽位）
	var list: Array = []
	for id in equipment_db:
		if String(equipment_db[id].get("slot", "")) == "weapon":
			list.append(String(id))
	list.sort_custom(func(a, b): return int(equipment_db[a].get("weapon_slot", 99)) < int(equipment_db[b].get("weapon_slot", 99)))
	return list


func is_weapon_owned(weapon_id: String) -> bool:
	if weapon_id == "standard_tool":
		return true
	return equipped.has(weapon_id)


func weapon_def(weapon_id: String) -> Dictionary:
	return equipment_db.get(weapon_id, {})


func active_weapon_def() -> Dictionary:
	return weapon_def(active_weapon)


func active_weapon_params() -> Dictionary:
	return active_weapon_def().get("params", {})


func active_weapon_name() -> String:
	return String(active_weapon_def().get("name", active_weapon))


func select_weapon_slot(slot_number: int) -> bool:
	var slots: Array = weapon_slots()
	if slot_number < 1 or slot_number > slots.size():
		return false
	var wid: String = String(slots[slot_number - 1])
	if not is_weapon_owned(wid):
		toast("尚未获得武器：%s" % weapon_def(wid).get("name", wid))
		return false
	if wid == active_weapon:
		return true
	_set_active_weapon(wid)
	return true


func quick_switch_weapon() -> bool:
	## Q：优先切回上一把武器；没有上一把时按槽位顺序循环到下一把已拥有的武器
	if previous_weapon != "" and previous_weapon != active_weapon and is_weapon_owned(previous_weapon):
		_set_active_weapon(previous_weapon)
		return true
	var owned: Array = []
	for wid in weapon_slots():
		if is_weapon_owned(String(wid)):
			owned.append(String(wid))
	if owned.size() <= 1:
		toast("没有可切换的武器")
		return false
	var idx: int = owned.find(active_weapon)
	_set_active_weapon(String(owned[(idx + 1) % owned.size()]))
	return true


func _set_active_weapon(wid: String) -> void:
	if wid == active_weapon or not is_weapon_owned(wid):
		return
	previous_weapon = active_weapon
	active_weapon = wid
	_recompute()
	weapon_changed.emit(active_weapon)
	stats_changed.emit()


func has_trait(trait_name: String) -> bool:
	return stat_traits.has(trait_name)


func equipment_name(item_id: String) -> String:
	return String(equipment_db.get(item_id, {}).get("name", item_id))


# =====================================================================
# 生命 / 能量
# =====================================================================

func damage_player(amount: int) -> void:
	if amount <= 0 or game_over or victory:
		return
	if hp <= 0.0:
		return
	hp = max(0.0, hp - float(amount))
	hp_changed.emit(hp, stat_max_hp)
	player_hit.emit(float(amount))
	if hp <= 0.0:
		player_died.emit()


func heal_full() -> void:
	hp = stat_max_hp
	energy = max_energy
	hp_changed.emit(hp, stat_max_hp)
	energy_changed.emit(energy, max_energy)


func consume_energy(amount: float) -> bool:
	if energy < amount:
		return false
	energy -= amount
	energy_changed.emit(energy, max_energy)
	return true


func regen_energy(amount: float) -> void:
	if amount <= 0.0 or energy >= max_energy:
		return
	energy = min(max_energy, energy + amount)
	energy_changed.emit(energy, max_energy)


# =====================================================================
# 区域进度
# =====================================================================

func clear_region(region_id: String) -> void:
	if region_id == "" or cleared_regions.has(region_id):
		return
	cleared_regions.append(region_id)
	region_cleared.emit(region_id)


func is_region_cleared(region_id: String) -> bool:
	return cleared_regions.has(region_id)


# ---------- 能源节点（主目标：修复能源节点） ----------

func restart_energy_node(region_id: String) -> void:
	if region_id == "" or restarted_regions.has(region_id):
		return
	restarted_regions.append(region_id)


func is_node_restarted(region_id: String) -> bool:
	return restarted_regions.has(region_id)


func is_region_unlocked(region_id: String) -> bool:
	return LevelSystem.is_unlocked(region_id, cleared_regions, regions_db)


func region_name(region_id: String) -> String:
	return String(regions_db.get(region_id, {}).get("name", region_id))


# ---------- 任务地点（整岛地图 / data/missions.json） ----------

func mission_data(region_id: String) -> Dictionary:
	## 该区的任务布局：地标（整岛坐标 + 关卡局部坐标）、点位、任务链
	return missions_db.get(region_id, {})


func is_site_done(site_id: String) -> bool:
	return completed_sites.has(site_id)


func complete_site(site_id: String) -> void:
	if site_id != "" and not completed_sites.has(site_id):
		completed_sites.append(site_id)


func island_to_local(region_id: String, island_pos: Array) -> Vector3:
	## 整岛模型坐标 → 关卡局部坐标（米）：与 tools/mission_map.py 的换算一致
	var center: Array = island_info.get("regions", {}).get(region_id, {}).get("center", [0.0, 0.0])
	var s: float = float(island_info.get("scale", 0.28698))
	return Vector3((float(island_pos[0]) - float(center[0])) * s, 0.0,
		(float(island_pos[1]) - float(center[1])) * s)


func mark_story(story_id: String) -> void:
	if not story_seen.has(story_id):
		story_seen.append(story_id)


func has_story(story_id: String) -> bool:
	return story_seen.has(story_id)


# =====================================================================
# 存档点 / 失败重试
# =====================================================================

func save_checkpoint(region_id: String) -> void:
	checkpoint_region = region_id
	SaveSystem.save_state(to_save_dict())


func retry_from_checkpoint() -> void:
	game_over = false
	ui_blocked = false
	repair_active = false
	hp = stat_max_hp
	energy = max_energy
	_emit_all()


func to_save_dict() -> Dictionary:
	return {
		"level": level,
		"exp": exp,
		"exp_to_next": exp_to_next,
		"base_max_hp": base_max_hp,
		"base_attack": base_attack,
		"base_defense": base_defense,
		"base_speed": base_speed,
		"hp": hp,
		"energy": energy,
		"equipped": equipped.duplicate(),
		"active_weapon": active_weapon,
		"previous_weapon": previous_weapon,
		"cleared_regions": cleared_regions.duplicate(),
		"restarted_regions": restarted_regions.duplicate(),
		"dropped_once": dropped_once.duplicate(),
		"story_seen": story_seen.duplicate(),
		"completed_sites": completed_sites.duplicate(),
		"checkpoint_region": checkpoint_region,
		"current_region": current_region,
		"play_time": play_time,
	}


# =====================================================================
# 便捷方法
# =====================================================================

func toast(text: String) -> void:
	toast_requested.emit(text)


func combat_cfg() -> Dictionary:
	return level_cfg.get("combat", {})


func mission_cfg() -> Dictionary:
	return level_cfg.get("mission", {})
