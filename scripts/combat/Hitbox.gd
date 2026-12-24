class_name Hitbox
extends Area3D
## 攻击判定盒（技术文档 2.2）：挂在玩家身上，只在挥击窗口内生效
## 碰撞掩码：8（Hurtbox 层）

var active: bool = false


func _init() -> void:
	collision_layer = 0
	collision_mask = 8
	monitoring = true
	monitorable = false


func set_active(value: bool) -> void:
	active = value


func get_targets() -> Array:
	if not active:
		return []
	return get_overlapping_areas()
