class_name SkillCooldown
extends RefCounted
## 技能冷却计时（技术文档 2.2）

var total: float = 0.0
var remaining: float = 0.0


func start(duration: float) -> void:
	total = duration
	remaining = duration


func tick(delta: float) -> void:
	if remaining > 0.0:
		remaining = max(0.0, remaining - delta)


func is_ready() -> bool:
	return remaining <= 0.0
