class_name LevelSystem
extends RefCounted
## 区域解锁规则（技术文档 2.7）：前置区域已净化 → 本区解锁

static func is_unlocked(region_id: String, cleared_regions: Array, regions_db: Dictionary) -> bool:
	if not regions_db.has(region_id):
		return false
	var region: Dictionary = regions_db[region_id]
	for req in region.get("requires", []):
		if not cleared_regions.has(String(req)):
			return false
	return true


static func region_requires_text(region_id: String) -> String:
	var region: Dictionary = GameState.regions_db.get(region_id, {})
	var names: Array = []
	for req in region.get("requires", []):
		names.append(GameState.region_name(String(req)))
	if names.is_empty():
		return ""
	return "、".join(names)
