class_name FloatingText
extends RefCounted
## 战斗飘字（伤害数字 / 提示 / 拾取反馈）

static func spawn(parent: Node, pos: Vector3, text: String, color: Color = Color.WHITE, font_size: int = 44) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var label := Label3D.new()
	label.text = text
	label.font = load("res://assets/ui/default_font.tres")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = font_size
	label.pixel_size = 0.0075
	label.modulate = color
	label.outline_size = 10
	label.outline_modulate = Color(0.02, 0.03, 0.05, 0.9)
	label.no_depth_test = true
	parent.add_child(label)
	label.global_position = pos
	var tw := label.create_tween()
	tw.set_parallel(true)
	tw.tween_property(label, "global_position:y", pos.y + 2.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.4)
	tw.chain().tween_callback(label.queue_free)
