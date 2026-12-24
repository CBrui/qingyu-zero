class_name DropSystem
extends RefCounted
## 掉落判定（技术文档 2.3 / 三）
## 只负责「掉了什么」，生成实体由 spawn_drops 完成

static func roll(def: Dictionary, rng: RandomNumberGenerator, dropped_once: Array) -> Array:
	var out: Array = []
	for entry in def.get("drop_table", []):
		var item: String = String(entry.get("item", ""))
		if item == "":
			continue
		var once: bool = bool(entry.get("once", false))
		if once and dropped_once.has(item):
			continue
		var chance: float = float(entry.get("chance", 0.0))
		if rng.randf() <= chance:
			out.append({"item": item, "amount": int(entry.get("amount", 1)), "once": once})
	return out


static func spawn_drops(level: Node, pos: Vector3, drops: Array, exp_reward: int) -> void:
	if level == null or not is_instance_valid(level):
		return
	var chip_scene: PackedScene = load("res://scenes/props/Chip.tscn")
	var equip_scene: PackedScene = load("res://scenes/props/Equipment.tscn")
	for d in drops:
		var item: String = String(d.get("item", ""))
		var amount: int = max(1, int(d.get("amount", 1)))
		if item == "chip_energy":
			var per_chip: int = max(1, int(ceil(float(exp_reward) / float(amount))))
			for i in amount:
				var chip := chip_scene.instantiate()
				level.add_child(chip)
				chip.global_position = pos + Vector3(randf_range(-0.6, 0.6), 0.6, randf_range(-0.6, 0.6))
				chip.setup(per_chip)
		else:
			var eq := equip_scene.instantiate()
			level.add_child(eq)
			eq.global_position = pos + Vector3(0, 0.8, 0)
			eq.setup(item)
			if bool(d.get("once", false)):
				GameState.dropped_once.append(item)
