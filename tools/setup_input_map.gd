extends SceneTree
## 把输入映射写回 project.godot（技术文档 2.1：move_forward/back/left/right、attack、skill、interact、dodge）
## 用法：godot --headless --path . -s tools/setup_input_map.gd
## 说明：初版运行时也会在 GameState._setup_input_map() 兜底注册，本脚本用于生成工程配置。

const ACTIONS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"attack": [KEY_J],
	"skill": [KEY_K],
	"interact": [KEY_E],
	"dodge": [KEY_SHIFT],
	"weapon_1": [KEY_1],
	"weapon_2": [KEY_2],
	"weapon_3": [KEY_3],
	"weapon_4": [KEY_4],
	"weapon_quick": [KEY_Q],
}


func _initialize() -> void:
	for action in ACTIONS:
		var events: Array = []
		for k in ACTIONS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			events.append(ev)
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": events})
	var err: int = ProjectSettings.save()
	print("input map saved: ", err, " (", ACTIONS.size(), " actions)")
	quit(0 if err == OK else 1)
