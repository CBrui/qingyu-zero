extends LevelBase
## 光伏阵列区（主路线 · 怪物区 1）
## 任务链「光伏阵列巡检」：西块 → 中部 → 东块三处汇流箱校准，再清怪 / 拾护甲 / 重启节点。
## 场景 = level_s2_solar.glb；点位见 data/missions.json（西块 / 中部 / 东块三处汇流箱）。


func _init() -> void:
	region_id = "solar_array"


func _ground_color() -> Color:
	return Color(0.27, 0.17, 0.15)


func _sky_color() -> Color:
	return Color(0.09, 0.04, 0.05)


func _fog_color() -> Color:
	return Color(0.42, 0.24, 0.2)
