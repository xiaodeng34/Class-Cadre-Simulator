extends Control

## 暂停菜单（覆盖层）：ESC 打开，打开时整个游戏暂停（get_tree().paused = true）。
##
## 五个按钮：
##   继续游戏   —— 取消暂停、关掉菜单
##   立即保存   —— 立刻存一次档
##   选项       —— 还没做，先给个提示（占位）
##   导出存档码 —— 还没做，先给个提示（占位）
##   保存并退出游戏 —— 展开二次确认：取消 / 退出到主界面 / 退出并关闭游戏
##                     后两个（不含取消）都会先存一次档

const MAIN_MENU_SCENE := "res://scenes/MainMenu.tscn"

@onready var continue_btn: Button = $Card/Body/ContinueBtn
@onready var save_btn: Button = $Card/Body/SaveBtn
@onready var options_btn: Button = $Card/Body/OptionsBtn
@onready var export_btn: Button = $Card/Body/ExportBtn
@onready var exit_btn: Button = $Card/Body/ExitBtn
@onready var hint_label: Label = $Card/Body/Hint

@onready var exit_layer: Control = $ExitLayer
@onready var exit_cancel_btn: Button = $ExitLayer/Card/Body/Buttons/CancelBtn
@onready var exit_menu_btn: Button = $ExitLayer/Card/Body/Buttons/ToMenuBtn
@onready var exit_close_btn: Button = $ExitLayer/Card/Body/Buttons/CloseBtn


func _ready() -> void:
	continue_btn.pressed.connect(_on_continue_pressed)
	save_btn.pressed.connect(_on_save_pressed)
	options_btn.pressed.connect(_on_options_pressed)
	export_btn.pressed.connect(_on_export_pressed)
	exit_btn.pressed.connect(_on_exit_pressed)
	exit_cancel_btn.pressed.connect(_hide_exit_confirm)
	exit_menu_btn.pressed.connect(_on_exit_to_menu)
	exit_close_btn.pressed.connect(_on_exit_and_close)
	exit_layer.hide()
	hint_label.text = ""
	continue_btn.grab_focus()


## 继续游戏：解除暂停并关掉菜单（场景根是 CanvasLayer，要整块删掉）
func _on_continue_pressed() -> void:
	get_tree().paused = false
	_close()


## 立即保存：存一次档，给个「已保存」的反馈
func _on_save_pressed() -> void:
	var ok: bool = SaveManager.save_game()
	hint_label.text = "已保存" if ok else "保存失败"


## 选项：还没做，先占位
func _on_options_pressed() -> void:
	hint_label.text = "选项还没做"


## 导出存档码：还没做，先占位
func _on_export_pressed() -> void:
	hint_label.text = "导出存档码还没做"


## 保存并退出游戏：先弹出二次确认，别让手快点错
func _on_exit_pressed() -> void:
	exit_layer.show()
	exit_cancel_btn.grab_focus()


func _hide_exit_confirm() -> void:
	exit_layer.hide()
	continue_btn.grab_focus()


## 退出到主界面：先存档，再解除暂停切回主界面
func _on_exit_to_menu() -> void:
	SaveManager.save_game()
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


## 退出并关闭游戏：先存档，再关掉游戏
func _on_exit_and_close() -> void:
	SaveManager.save_game()
	get_tree().paused = false
	get_tree().quit()


## 关掉整个暂停菜单（脚本挂在 CanvasLayer 下的 Root 上，得连场景根一起删）
func _close() -> void:
	var scene_root: Node = get_parent()
	if scene_root is CanvasLayer:
		scene_root.queue_free()
	else:
		queue_free()
