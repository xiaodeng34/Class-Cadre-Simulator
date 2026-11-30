extends Node

## 临时自检：新游戏页（0.5.1）结构 + 用填写的名字开档。
## 跑法：godot --headless --path . tests/test_new_game.tscn

func _ready() -> void:
	await get_tree().process_frame

	var page: Control = load("res://scenes/NewGame.tscn").instantiate()
	get_tree().root.add_child(page)
	await get_tree().process_frame

	var errors: Array[String] = []
	var base_path := "SafeLayout/Card/Body/ListScroll/FormList/"

	var save_edit: LineEdit = page.get_node_or_null(base_path + "SaveNameRow/Row/SaveNameEdit")
	var player_edit: LineEdit = page.get_node_or_null(base_path + "PlayerNameRow/Row/PlayerNameEdit")
	if save_edit == null:
		errors.append("存档名字输入框缺失")
	if player_edit == null:
		errors.append("玩家名输入框缺失")

	var difficulty_hint: Label = page.get_node_or_null(base_path + "DifficultyRow/Row/Hint")
	if difficulty_hint == null or difficulty_hint.text != "测试版暂不开放":
		errors.append("难度预留提示不对")

	for row in ["ExtremeRow", "SpeedrunRow"]:
		var check: CheckBox = page.get_node_or_null(base_path + row + "/Row/Check")
		var hint: Label = page.get_node_or_null(base_path + row + "/Row/Hint")
		if check == null:
			errors.append("%s 勾选按钮缺失" % row)
		elif not check.disabled:
			errors.append("%s 勾选按钮没禁用" % row)
		if hint == null or hint.text != "测试版暂不开放":
			errors.append("%s 灰字提示不对" % row)

	var create_btn: Button = page.get_node_or_null("SafeLayout/Card/Body/CreateBtn")
	if create_btn == null or create_btn.text != "创建游戏":
		errors.append("创建游戏按钮缺失或文字不对")

	if not errors.is_empty():
		for e in errors:
			print("=== 失败：%s" % e)
		get_tree().quit(1)
		return

	# 用填写的名字开档：玩家名要进 GameState，存档文件要真的落盘
	var target := "自检新游戏存档"
	if SaveManager.has_save(target):
		SaveManager.delete_save(target)
	SaveManager.begin_new_game_named(target, "自检玩家")
	var ok := SaveManager.has_save(target) and str(GameState.player_name) == "自检玩家"
	var summary := SaveManager.peek_save(target)
	SaveManager.delete_save(target)

	if not ok:
		print("=== 失败：开档后存档不存在或玩家名没写入（player_name=%s）" % GameState.player_name)
		get_tree().quit(1)
		return
	if summary.is_empty():
		print("=== 失败：新存档摘要读不出来")
		get_tree().quit(1)
		return

	print("=== 新游戏自检通过：输入框/三行预留灰字/创建按钮正常，开档「%s」玩家名 %s" % [
		target, GameState.player_name])
	get_tree().quit(0)
