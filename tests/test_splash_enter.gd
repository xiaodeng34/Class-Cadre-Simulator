extends Node

## 临时自检：在开屏输入正确邀请码后，能否真的切换到主场景。
## 跑法：godot --headless --path . tests/test_splash_enter.tscn

func _ready() -> void:
	await get_tree().process_frame

	var splash: Control = load("res://scenes/Splash.tscn").instantiate()
	get_tree().root.add_child(splash)
	get_tree().current_scene = splash
	await get_tree().process_frame

	splash.get_node("CenterWrap/Card/Body/InviteBox/CodeEdit").text = "DENG1234"
	splash._on_enter_pressed()

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout

	var cur := get_tree().current_scene
	var ok := cur != null and cur.scene_file_path == "res://scenes/MainMenu.tscn"
	print("=== 切场景后 current_scene：%s" % (cur.scene_file_path if cur != null else "<null>"))
	print("=== %s" % ("正确邀请码后成功进入主界面" if ok else "进入主界面失败"))
	get_tree().quit(0 if ok else 1)
