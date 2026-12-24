class_name EquipmentSystem
extends RefCounted
## 装备加成计算（技术文档 2.6）
## 最终属性 = 基础属性 + 装备 bonuses；resistances 累加；traits 去重合并

static func compute_final_stats(base: Dictionary, equipped_ids: Array, equipment_db: Dictionary) -> Dictionary:
	var out := {
		"max_hp": float(base.get("max_hp", 100.0)),
		"attack": float(base.get("attack", 10.0)),
		"defense": float(base.get("defense", 2.0)),
		"speed": float(base.get("speed", 5.0)),
		"resistances": {},
		"traits": [],
	}
	for item_id in equipped_ids:
		var item: Dictionary = equipment_db.get(item_id, {})
		var bonuses: Dictionary = item.get("bonuses", {})
		for key in bonuses:
			if out.has(key) and key != "resistances" and key != "traits":
				out[key] = float(out[key]) + float(bonuses[key])
		var res: Dictionary = item.get("resistances", {})
		for key in res:
			out["resistances"][key] = float(out["resistances"].get(key, 0.0)) + float(res[key])
		for trait_name in item.get("traits", []):
			if not out["traits"].has(trait_name):
				out["traits"].append(trait_name)
	return out
