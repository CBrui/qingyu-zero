extends LevelBase
## 风电坡地（主路线 · 怪物区 2）
## 任务链「风电坡地复核」：北坡 / 东端风机基座校准 → 清浮游体 → 取回净化重锤 → 重启节点。
## 支线·净化观测台（存档信标）与点位见 data/missions.json；场景 = level_s3_energy.glb。


func _init() -> void:
	region_id = "wind_slope"


func _ground_color() -> Color:
	return Color(0.16, 0.28, 0.24)


func _sky_color() -> Color:
	return Color(0.05, 0.1, 0.13)


func _fog_color() -> Color:
	return Color(0.36, 0.52, 0.52)
