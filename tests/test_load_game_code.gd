extends Node

## 加载存档页「从存档码加载游戏」自检：
## 按钮在选择此存档下面、点了弹出输入框、取消能收起。

var _failed := 0


func _ready() -> void:
	print("=== 存档码入口自检开始 ===")
	var page = load("res://scenes/LoadGame.tscn").instantiate()
	add_child(page)
	await get_tree().process_frame

	var select_btn: Button = page.get_node_or_null("SafeLayout/Card/Body/SelectBtn")
	var from_code_btn: Button = page.get_node_or_null("SafeLayout/Card/Body/FromCodeBtn")
	var code_layer: Control = page.get_node_or_null("CodeLayer")
	var code_edit: LineEdit = page.get_node_or_null("CodeLayer/Card/Body/CodeEdit")
	var cancel_btn: Button = page.get_node_or_null("CodeLayer/Card/Body/Buttons/CodeCancelBtn")

	_check(select_btn != null, "「选择此存档」按钮存在")
	_check(from_code_btn != null, "「从存档码加载游戏」按钮存在")
	_check(from_code_btn != null and from_code_btn.text == "从存档码加载游戏", "按钮文案正确")
	if from_code_btn == null or select_btn == null:
		_finish()
		return

	# 顺序：必须排在「选择此存档」下面
	var body: VBoxContainer = page.get_node("SafeLayout/Card/Body")
	_check(body.get_children().find(from_code_btn) > body.get_children().find(select_btn),
		"按钮在「选择此存档」下方")

	_check(code_layer != null and not code_layer.visible, "输入框默认隐藏")

	from_code_btn.pressed.emit()
	await get_tree().process_frame
	_check(code_layer.visible, "点按钮弹出存档码输入框")
	_check(code_edit != null, "输入框里有可输入的 LineEdit")

	if code_edit != null:
		code_edit.text = "ABC-123"
	cancel_btn.pressed.emit()
	await get_tree().process_frame
	_check(not code_layer.visible, "点「取消」收起输入框")

	_finish()


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [OK] " + msg)
	else:
		_failed += 1
		print("  [FAIL] " + msg)


func _finish() -> void:
	print("=== 存档码入口自检结束：%s ===" % ("全部通过" if _failed == 0 else "失败 %d 项" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)
