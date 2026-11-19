extends Node

## 临时集成测试（不属于游戏本体，跑通后可删）。
## 验证：模组目录自动创建、README 生成、json 事件合并、坏事件被拒绝、能进随机池。

const MOD_JSON := """{
  "_comment": "这是测试用的模组文件",
  "e_mod_test": {
    "pool": "daily_school",
    "allowed_slots": ["break", "class_am"],
    "title": "模组测试事件",
    "desc": "{friend_name} 递给你一张字条。",
    "options": [
      { "text": "收下", "effects": { "classmate_favor": 5.0 } }
    ]
  },
  "e_mod_broken": { "title": "没有 options 的坏事件" },
  "e_mod_no_pool": { "title": "没写 pool 的事件", "options": [{ "text": "好" }] }
}"""

func _ready() -> void:
	await get_tree().process_frame

	# 第一次加载：目录还没建，应该自动创建 + 写 README
	EventManager.load_mod_events()
	print("=== 1. 目录：", EventManager.get_mods_events_path())
	print("    README.txt 已生成：", FileAccess.file_exists("user://mods/events/README.txt"))

	# 放入一个模组文件
	var f := FileAccess.open("user://mods/events/test_mod.json", FileAccess.WRITE)
	f.store_string(MOD_JSON)
	f.close()
	print("=== 2. 已写入 test_mod.json，大小 %d 字节" % FileAccess.get_file_as_string("user://mods/events/test_mod.json").length())

	# 第二次加载：应该把事件合并进来
	EventManager.load_mod_events()
	print("=== 3. mod_event_count =", EventManager.mod_event_count)
	print("    e_mod_test 已加载      :", EventManager.all_events.has("e_mod_test"))
	print("    e_mod_broken 被拒绝    :", not EventManager.all_events.has("e_mod_broken"))
	print("    e_mod_no_pool 已加载   :", EventManager.all_events.has("e_mod_no_pool"))
	print("    事件库总数             :", EventManager.all_events.size())

	# 验证模组事件真的能被抽到
	GameState.current_slot = 3 # break
	var seen := {}
	for i in 30:
		var ev: Dictionary = EventManager.get_random_event_from_pool("daily_school", "break")
		seen[str(ev.get("title", "(空)"))] = true
	print("=== 4. 课间池 30 次抽取到的标题：", seen.keys())
	print("    早读课是否混进课间池  :", seen.has("早读课的危机"))

	# 验证坏 JSON 不会崩游戏
	var bad := FileAccess.open("user://mods/events/zz_bad.json", FileAccess.WRITE)
	bad.store_string("{ this is not json,,, ")
	bad.close()
	EventManager.load_mod_events()
	print("=== 5. 坏 JSON 之后事件库总数仍为：", EventManager.all_events.size())

	# 清理
	DirAccess.remove_absolute("user://mods/events/test_mod.json")
	DirAccess.remove_absolute("user://mods/events/zz_bad.json")
	print("=== 6. 测试文件已清理：", not FileAccess.file_exists("user://mods/events/test_mod.json"))

	get_tree().quit()
