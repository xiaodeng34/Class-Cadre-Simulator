extends Node

## 暂停菜单自检：
## 1) 五个按钮齐全、二次确认默认隐藏
## 2) ESC 打开时整局真的暂停，点「继续游戏」恢复
## 3) 「立即保存」当场落盘；「选项」「导出存档码」先给占位提示
## 4) 「保存并退出游戏」弹出取消 / 退出到主界面 / 退出并关闭游戏，取消能收回

const MAIN_SCENE := preload("res://scenes/main.tscn")
const PAUSE_SCENE := preload("res://scenes/PauseMenu.tscn")

var _fail := 0
var _pass := 0


func _ready() -> void:
	print("=== 暂停菜单自检开始 ===")

	# --- 独立打开面板：按钮与二次确认 ---
	var panel = PAUSE_SCENE.instantiate()
	add_child(panel)
	await get_tree().process_frame

	var body := panel.get_node("Root/Card/Body")
	var texts := ["继续游戏", "立即保存", "选项", "导出存档码", "保存并退出游戏"]
	var buttons: Array[Button] = []
	for child in body.get_children():
		if child is Button:
			buttons.append(child)
	_check("按钮数量为 5", buttons.size() == 5)
	for i in texts.size():
		_check("第 %d 个按钮是「%s」" % [i + 1, texts[i]],
				i < buttons.size() and buttons[i].text == texts[i])

	var exit_layer: Control = panel.get_node("Root/ExitLayer")
	_check("退出确认默认隐藏", not exit_layer.visible)

	var hint: Label = panel.get_node("Root/Card/Body/Hint")
	panel.get_node("Root/Card/Body/OptionsBtn").pressed.emit()
	await get_tree().process_frame
	_check("点「选项」有占位提示", hint.text != "")
	panel.get_node("Root/Card/Body/ExportBtn").pressed.emit()
	await get_tree().process_frame
	_check("点「导出存档码」有占位提示", hint.text != "")

	# 立即保存：应当真的写出一份存档
	SaveManager.delete_save()
	panel.get_node("Root/Card/Body/SaveBtn").pressed.emit()
	await get_tree().process_frame
	_check("「立即保存」写出了存档", SaveManager.has_save())

	# 保存并退出：二次确认
	panel.get_node("Root/Card/Body/ExitBtn").pressed.emit()
	await get_tree().process_frame
	_check("点「保存并退出游戏」弹出二次确认", exit_layer.visible)
	var cancel_btn: Button = panel.get_node("Root/ExitLayer/Card/Body/Buttons/CancelBtn")
	var to_menu_btn: Button = panel.get_node("Root/ExitLayer/Card/Body/Buttons/ToMenuBtn")
	var close_btn: Button = panel.get_node("Root/ExitLayer/Card/Body/Buttons/CloseBtn")
	_check("确认框有「取消」", cancel_btn.text == "取消")
	_check("确认框有「退出到主界面」", to_menu_btn.text == "退出到主界面")
	_check("确认框有「退出并关闭游戏」", close_btn.text == "退出并关闭游戏")
	cancel_btn.pressed.emit()
	await get_tree().process_frame
	_check("点「取消」收回确认框", not exit_layer.visible)
	panel.queue_free()
	await get_tree().process_frame

	# --- 主场景里的 ESC 暂停 / 继续 ---
	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("主场景一开始没暂停", not get_tree().paused)

	main.open_pause_menu()
	await get_tree().process_frame
	_check("打开暂停菜单后整局暂停", get_tree().paused)
	var pause_node = main.get("_pause_menu")
	_check("暂停菜单挂在主场景上", pause_node != null)
	if pause_node != null:
		pause_node.get_node("Root/Card/Body/ContinueBtn").pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		_check("点「继续游戏」解除暂停", not get_tree().paused)
		_check("点「继续游戏」后菜单关闭", main.get("_pause_menu") == null)

	_finish()


func _check(name: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  ✅ %s" % name)
	else:
		_fail += 1
		print("  ❌ %s" % name)


func _finish() -> void:
	print("----------------------------------------")
	if _fail == 0:
		print("✅ 暂停菜单自检全部通过（%d 项）" % _pass)
	else:
		print("❌ 失败 %d 项 / 通过 %d 项" % [_fail, _pass])
	get_tree().quit(0 if _fail == 0 else 1)
