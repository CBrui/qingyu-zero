class_name SaveSystem
extends RefCounted
## 存档点持久化（技术文档 2.8）—— 写 user://save.json

const SAVE_PATH := "user://save.json"


static func save_state(data: Dictionary) -> bool:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("无法写入存档：" + SAVE_PATH)
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


static func load_state() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed
