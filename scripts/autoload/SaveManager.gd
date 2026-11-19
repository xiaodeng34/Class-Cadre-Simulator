extends Node

## 存档系统（JSON）。
##
## 设计要点：**不手写字段列表**。每次存档时遍历各单例的所有 `var`，自动收集。
## 所以以后在 GameState / BuffManager 里新加 `var xxx`，不用改这个文件也会被存上。
## 只有明确不想存的变量才写进下面的 exclude（比如正在播放的事件是临时的）。

const SAVE_DIR := "user://saves"
const SAVE_VERSION := 1
const DEFAULT_SLOT := 1

## 哪些单例要存：
##   include 非空 → 只存列出的变量（白名单，用于有很多运行期缓存的单例）
##   include 为空 → 存所有 var，减去 exclude（黑名单，用于状态类单例）
const PERSIST := {
	"GameState": {
		"include": [],
		"exclude": ["current_event_data"], # 当前正在播的事件，属于临时的，读档后重新从排期取
	},
	"BuffManager": {
		"include": [],
		"exclude": [],
	},
	"EventManager": {
		# 这个单例大部分变量是加载进来的事件表/排期表，不该进存档
		"include": ["last_random_event_id", "forced_queue"],
		"exclude": [],
	},
}

signal game_saved(slot: int, path: String)
signal game_loaded(slot: int, path: String)

## 开局时的状态快照，用于「重新开始」
var _defaults := {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	# 必须在这里同步拍快照，不能 await 一帧：Main 的 _ready 会先自动 load_game，
	# 等下一帧再拍下来的就是「读档后的进度」，点「重新开始」等于回到读档那一刻，
	# 天数（current_week/current_day）就重置不掉。
	# 此时 CharacterManager（注册在 SaveManager 之前）已经生成好 npcs，开局状态是完整的。
	_capture_defaults()


#region 对外接口
################################################################################

func save_game(slot: int = DEFAULT_SLOT) -> bool:
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"summary": {
			"week": GameState.current_week,
			"day": GameState.current_day,
			"slot_index": GameState.current_slot,
			"slot_name": EventManager.get_slot_name(GameState.current_slot),
		},
		"singletons": {},
	}

	for singleton_name in PERSIST.keys():
		var node := get_node_or_null("/root/" + str(singleton_name))
		if node == null:
			push_warning("[存档] 找不到单例 %s，跳过" % singleton_name)
			continue
		var cfg: Dictionary = PERSIST[singleton_name]
		data["singletons"][singleton_name] = _collect_vars(
				node, cfg.get("include", []), cfg.get("exclude", []))

	var path := get_save_path(slot)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[存档] 写入失败：%s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()

	print("💾 存档已写入：%s（%s）" % [ProjectSettings.globalize_path(path), data["saved_at"]])
	game_saved.emit(slot, path)
	return true


func load_game(slot: int = DEFAULT_SLOT) -> bool:
	var path := get_save_path(slot)
	if not FileAccess.file_exists(path):
		return false

	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("[存档] 文件损坏，无法解析：%s" % path)
		return false

	var version := int(data.get("version", 0))
	if version > SAVE_VERSION:
		push_warning("[存档] 存档版本 %d 高于当前 %d，可能有字段读不出来" % [version, SAVE_VERSION])

	var singletons: Dictionary = data.get("singletons", {})
	for singleton_name in singletons.keys():
		var node := get_node_or_null("/root/" + str(singleton_name))
		if node == null:
			push_warning("[存档] 找不到单例 %s，跳过" % singleton_name)
			continue
		var cfg: Dictionary = PERSIST.get(str(singleton_name), {})
		_apply_vars(node, singletons[singleton_name], cfg.get("exclude", []))

	print("📂 存档已读取：%s（存于 %s）" % [ProjectSettings.globalize_path(path), data.get("saved_at", "?")])
	game_loaded.emit(slot, path)
	return true


func has_save(slot: int = DEFAULT_SLOT) -> bool:
	return FileAccess.file_exists(get_save_path(slot))


func delete_save(slot: int = DEFAULT_SLOT) -> bool:
	var path := get_save_path(slot)
	if not FileAccess.file_exists(path):
		return false
	var err := DirAccess.remove_absolute(path)
	return err == OK


func get_save_path(slot: int = DEFAULT_SLOT) -> String:
	return SAVE_DIR.path_join("slot_%d.json" % slot)


## 读档摘要（给 UI 用）：{"week":1,"day":1,"slot_name":"早上","saved_at":"..."}
func peek_save(slot: int = DEFAULT_SLOT) -> Dictionary:
	var path := get_save_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return {}
	var summary: Dictionary = data.get("summary", {})
	summary["saved_at"] = data.get("saved_at", "")
	return summary


## 把所有单例恢复到开局状态（配合重新开始）
func reset_to_defaults() -> void:
	for singleton_name in _defaults.keys():
		var node := get_node_or_null("/root/" + str(singleton_name))
		if node == null:
			continue
		_apply_vars(node, _defaults[singleton_name], [])
	print("♻️ 已恢复到开局状态")


#endregion


#region 变量自动收集 / 写回
################################################################################

## 收集一个对象上所有脚本变量（var），按白名单/黑名单过滤，并编码成 JSON 安全的值
func _collect_vars(obj: Object, include: Array, exclude: Array) -> Dictionary:
	var result := {}
	for prop in obj.get_property_list():
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var var_name := str(prop.name)
		if var_name.begins_with("_"):
			continue
		if not include.is_empty() and not (var_name in include):
			continue
		if var_name in exclude:
			continue
		result[var_name] = _encode(obj.get(var_name))
	return result


## 把存档里的字典写回对象。存档里多出来的未知变量会被跳过（老存档不会报错）
func _apply_vars(obj: Object, data: Dictionary, exclude: Array) -> void:
	for key in data.keys():
		var var_name := str(key)
		if var_name in exclude:
			continue
		if not _has_script_var(obj, var_name):
			push_warning("[存档] %s 上没有变量「%s」，跳过（可能是旧存档）" % [obj.name, var_name])
			continue
		var decoded = _decode(data[key])
		# JSON 没有整数类型，Godot 解析后一律是 float。这里按对象里当前的类型纠回来，
		# 否则 current_day 会从 3 变成 3.0，后续 int 运算和字符串拼 key 都可能出岔子。
		obj.set(var_name, _coerce_like(obj.get(var_name), decoded))


## 按「原来的值」的类型纠正读回来的值（主要处理 int / float 被 JSON 抹平的问题）
func _coerce_like(current, decoded) -> Variant:
	match typeof(current):
		TYPE_INT:
			if typeof(decoded) == TYPE_FLOAT:
				return int(round(decoded))
		TYPE_FLOAT:
			if typeof(decoded) == TYPE_INT:
				return float(decoded)
		TYPE_DICTIONARY:
			if decoded is Dictionary:
				var dict := {}
				for key in decoded.keys():
					if current.has(key):
						dict[key] = _coerce_like(current[key], decoded[key])
					else:
						dict[key] = decoded[key]
				return dict
		TYPE_ARRAY:
			if decoded is Array and not current.is_empty():
				var arr := []
				for i in decoded.size():
					if i < current.size():
						arr.append(_coerce_like(current[i], decoded[i]))
					else:
						arr.append(decoded[i])
				return arr
	return decoded


func _has_script_var(obj: Object, var_name: String) -> bool:
	for prop in obj.get_property_list():
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if str(prop.name) == var_name:
			return true
	return false


func _capture_defaults() -> void:
	_defaults = {}
	for singleton_name in PERSIST.keys():
		var node := get_node_or_null("/root/" + str(singleton_name))
		if node == null:
			continue
		var cfg: Dictionary = PERSIST[singleton_name]
		var collected := _collect_vars(node, cfg.get("include", []), cfg.get("exclude", []))
		# 存一份解码后的真实值，避免以后改编码格式影响快照
		var decoded := {}
		for key in collected.keys():
			decoded[key] = _decode(collected[key])
		_defaults[singleton_name] = decoded


#endregion


#region 类型编码（JSON 只认基础类型，Vector/Color 之类要打标记）
################################################################################

func _encode(value) -> Variant:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return value
		TYPE_STRING_NAME:
			return String(value)
		TYPE_ARRAY:
			var arr := []
			for item in value:
				arr.append(_encode(item))
			return arr
		TYPE_DICTIONARY:
			var dict := {}
			for key in value.keys():
				dict[str(key)] = _encode(value[key])
			return dict
		TYPE_VECTOR2:
			return {"__type": "Vector2", "x": value.x, "y": value.y}
		TYPE_VECTOR2I:
			return {"__type": "Vector2i", "x": value.x, "y": value.y}
		TYPE_VECTOR3:
			return {"__type": "Vector3", "x": value.x, "y": value.y, "z": value.z}
		TYPE_COLOR:
			return {"__type": "Color", "r": value.r, "g": value.g, "b": value.b, "a": value.a}
		_:
			return {"__type": "unsupported", "type_name": type_string(typeof(value)), "value": str(value)}


func _decode(value) -> Variant:
	if value is Dictionary:
		var type_tag := str(value.get("__type", ""))
		match type_tag:
			"Vector2": return Vector2(value.get("x", 0.0), value.get("y", 0.0))
			"Vector2i": return Vector2i(int(value.get("x", 0)), int(value.get("y", 0)))
			"Vector3": return Vector3(value.get("x", 0.0), value.get("y", 0.0), value.get("z", 0.0))
			"Color": return Color(value.get("r", 1.0), value.get("g", 1.0), value.get("b", 1.0), value.get("a", 1.0))
			"unsupported":
				push_warning("[存档] 不支持的类型 %s 已按字符串读回" % value.get("type_name", "?"))
				return value.get("value", null)

		var dict := {}
		for key in value.keys():
			dict[str(key)] = _decode(value[key])
		return dict
	elif value is Array:
		var arr := []
		for item in value:
			arr.append(_decode(item))
		return arr
	return value


#endregion
