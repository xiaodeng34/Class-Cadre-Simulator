extends Node

## 临时自检：主界面（0.5）结构是否完整。
## 跑法：godot --headless --path . tests/test_main_menu.tscn

func _ready() -> void:
	await get_tree().process_frame

	var menu: Control = load("res://scenes/MainMenu.tscn").instantiate()
	get_tree().root.add_child(menu)
	await get_tree().process_frame

	var errors: Array[String] = []

	var logo: TextureRect = menu.get_node_or_null("SafeLayout/Logo")
	if logo == null or logo.texture == null:
		errors.append("Logo 缺失")

	var expected_buttons := {
		"SafeLayout/RightColumn/NewGameBtn": "新游戏",
		"SafeLayout/RightColumn/LoadGameBtn": "加载游戏",
		"SafeLayout/RightColumn/OptionsBtn": "选项",
		"SafeLayout/RightColumn/AboutBtn": "关于",
		"SafeLayout/RightColumn/ExitBtn": "退出",
	}
	for path in expected_buttons:
		var btn: Button = menu.get_node_or_null(path)
		if btn == null:
			errors.append("按钮缺失：%s" % path)
		elif btn.text != expected_buttons[path]:
			errors.append("按钮文字不对：%s = %s" % [path, btn.text])

	var version: Label = menu.get_node_or_null("SafeLayout/VersionLabel")
	if version == null:
		errors.append("版本号节点缺失")
	elif version.text != menu.VERSION_TEXT:
		errors.append("版本号不一致：%s != %s" % [version.text, menu.VERSION_TEXT])

	var bg_a: TextureRect = menu.get_node_or_null("BleedLayer/BgA")
	var bg_b: TextureRect = menu.get_node_or_null("BleedLayer/BgB")
	if bg_a == null or bg_a.texture == null or bg_b == null or bg_b.texture == null:
		errors.append("背景层缺失或没贴图")

	# 轮换一次：应当换成另一张图，且淡入层开始显现
	if not errors.is_empty():
		for e in errors:
			print("=== 失败：%s" % e)
		get_tree().quit(1)
		return

	var first_path: String = bg_a.texture.resource_path
	menu._on_bg_timeout()
	if bg_b.texture.resource_path == first_path:
		print("=== 失败：背景轮换后仍是同一张图")
		get_tree().quit(1)
		return

	print("=== 主界面自检通过：Logo/5 个按钮/版本号 %s/背景 %s -> %s" % [
		version.text, first_path, bg_b.texture.resource_path])
	get_tree().quit(0)
