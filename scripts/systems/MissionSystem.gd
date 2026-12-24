extends RefCounted
class_name MissionSystem
## 区域任务链（策划 owns：data/missions.json）
##
## 任务点按「整张岛屿地图」的真实地貌分配（island_pos 为整岛模型坐标，pos 为关卡局部米制坐标）。
## 任务链按顺序推进：只有 active（当前）任务可交互；但计数型目标（清怪 / 拾装备 / 重启节点 /
## 击败 Boss）允许玩家提前达成，条件记在 satisfied 里，轮到该步时自动结算，不要求重做。
## 全部完成 → LevelBase.is_advance_ready() 为真 → 区域净化、区域门开启。

var region_id: String = ""
var chain: Array = []
var title: String = ""
var brief: String = ""
var satisfied: Dictionary = {}
var done: Dictionary = {}


func setup(rid: String) -> void:
	region_id = rid
	var data: Dictionary = GameState.mission_data(rid)
	chain = data.get("chain", []).duplicate(true)
	title = String(data.get("title", ""))
	brief = String(data.get("brief", ""))
	satisfied.clear()
	done.clear()
	for c in chain:
		var id := String(c.get("id", ""))
		satisfied[id] = false
		done[id] = false


func set_condition(id: String, ok: bool) -> void:
	if satisfied.has(id):
		satisfied[id] = ok


func sync() -> void:
	## 按 chain 顺序把已满足的连续步骤结算为 done，直到遇到第一个未满足的
	for c in chain:
		var id := String(c.get("id", ""))
		if bool(done.get(id, false)):
			continue
		if not bool(satisfied.get(id, false)):
			break
		done[id] = true


func active_id() -> String:
	for c in chain:
		var id := String(c.get("id", ""))
		if not bool(done.get(id, false)):
			return id
	return ""


func is_active(id: String) -> bool:
	return active_id() == id


func is_done(id: String) -> bool:
	return bool(done.get(id, false))


func is_all_done() -> bool:
	for c in chain:
		if not bool(done.get(String(c.get("id", "")), false)):
			return false
	return true


func entry(id: String) -> Dictionary:
	for c in chain:
		if String(c.get("id", "")) == id:
			return c
	return {}


func active_label() -> String:
	var e := entry(active_id())
	return String(e.get("label", ""))


func entries() -> Array:
	## 给 HUD 的动态任务清单
	var out: Array = []
	var active := active_id()
	for c in chain:
		var id := String(c.get("id", ""))
		out.append({
			"id": id,
			"label": String(c.get("label", "")),
			"type": String(c.get("type", "")),
			"landmark": String(c.get("landmark", "")),
			"pos": c.get("pos", []),
			"island_pos": c.get("island_pos", []),
			"done": bool(done.get(id, false)),
			"active": id == active,
		})
	return out
