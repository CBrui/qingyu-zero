extends Node3D
class_name Interactable
## 通用可交互物（剧情终端 / 提示牌）：靠近提示「按 E ...」，交互时调用 action

var prompt_text: String = ""
var radius: float = 4.0
var action: Callable = Callable()


func _ready() -> void:
	add_to_group("interactables")


func get_prompt() -> String:
	return prompt_text


func interact(player: Node) -> void:
	if action.is_valid():
		action.call(player)
