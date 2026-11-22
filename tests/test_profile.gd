extends Node

## 自检：个人主页场景能实例化、能读到 GameState 的数值、等级能涨。
## 跑法：godot --headless --path . tests/test_profile.tscn

const PROFILE_SCENE := preload("res://scenes/Profile.tscn")
const MAIN_SCENE := preload("res://scenes/main.tscn")


func _ready() -> void:
	var fails := 0
	fails += _check_profile_scene()

	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame

	var btn = main.get_node_or_null("BottomContainer/BottomBar/ProfileBtn")
	if btn == null:
		_fail("主界面里找不到「个人主页」按钮 ProfileBtn")
		fails += 1
	else:
		print("[profile] 入口按钮存在：", btn.text)

	# 点一下入口：应该挂出一个 Profile 覆盖层
	btn.pressed.emit()
	await get_tree().process_frame
	var profile = null
	for child in main.get_children():
		if child.scene_file_path == "res://scenes/Profile.tscn":
			profile = child
	if profile == null:
		_fail("点了入口按钮但没打开个人主页")
		fails += 1
	else:
		print("[profile] 打开成功；姓名=", profile.get_node("Card/NameLabel").text,
				" 职位=", profile.get_node("Card/JobLabel").text,
				" 等级=", profile.get_node("Card/LevelLabel").text)

	# 等级浮点增长
	var before: float = GameState.level
	GameState.add_level(GameState.LEVEL_GAIN_BATTLE_WIN)
	if not is_equal_approx(GameState.level, before + GameState.LEVEL_GAIN_BATTLE_WIN):
		_fail("等级没有按浮点值增长")
		fails += 1
	else:
		print("[profile] 等级 %.1f -> %.1f" % [before, GameState.level])

	print("[profile] 完成，失败 %d 项" % fails)
	get_tree().quit(0 if fails == 0 else 1)


func _check_profile_scene() -> int:
	var profile = PROFILE_SCENE.instantiate()
	add_child(profile)
	var fails := 0
	for path in ["Card/NameLabel", "Card/JobLabel", "Card/LevelLabel",
			"Card/StatsGrid/RowFavor/Bar", "Card/StatsGrid/RowChinese/Bar",
			"Card/StatsGrid/RowMath/Bar", "Card/StatsGrid/RowGrade/Bar",
			"Card/StatsGrid/RowReputation/Bar", "Card/CloseBtn"]:
		if profile.get_node_or_null(path) == null:
			_fail("场景里缺节点：" + path)
			fails += 1
	print("[profile] 场景节点检查完成，姓名显示：", profile.get_node("Card/NameLabel").text)
	profile.queue_free()
	return fails


func _fail(msg: String) -> void:
	push_error("[profile] ✗ " + msg)
