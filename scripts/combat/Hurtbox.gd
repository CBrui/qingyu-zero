class_name Hurtbox
extends Area3D
## 受击盒：敌人 / Boss 节点 / 可破坏物挂这个 Area3D，玩家的 Hitbox 通过它结算
## 碰撞层：8（Hurtbox 层）；只被检测，不主动检测

var target: Node = null


func _init() -> void:
	collision_layer = 8
	collision_mask = 0
	monitoring = false
	monitorable = true


func apply_hit(amount: int, is_crit: bool, source: Node = null) -> void:
	if target != null and is_instance_valid(target) and target.has_method("take_damage"):
		target.take_damage(amount, is_crit, source)
