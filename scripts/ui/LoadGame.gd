extends Control

## 加载游戏页（多存档）。
## 职责：把 SaveManager.list_saves() 的存档逐行摆进可滚动列表；
## 点一行选中它，点底部「选择此存档」进入游戏；
## 点行右侧「删除」弹游戏内确认框，确认后删文件并刷新列表。
## 界面节点全部摆在 scenes/LoadGame.tscn 与 scenes/SaveSlotRow.tscn 里，
## 这个脚本只负责填数据、绑定按钮、切场景。

const MAIN_MENU_SCENE := "res://scenes/MainMenu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"
const ROW_SCENE := preload("res://scenes/SaveSlotRow.tscn")

@onready var back_btn: Button = $SafeLayout/BackBtn
@onready var slot_list: VBoxContainer = $SafeLayout/Card/Body/ListScroll/SlotList
@onready var empty_label: Label = $SafeLayout/Card/Body/EmptyLabel
@onready var select_btn: Button = $SafeLayout/Card/Body/SelectBtn
## 「从存档码加载游戏」：在选择此存档下面，点了弹出存档码输入框
@onready var from_code_btn: Button = $SafeLayout/Card/Body/FromCodeBtn
@onready var code_layer: Control = $CodeLayer
@onready var code_edit: LineEdit = $CodeLayer/Card/Body/CodeEdit
@onready var code_cancel_btn: Button = $CodeLayer/Card/Body/Buttons/CodeCancelBtn
@onready var code_confirm_btn: Button = $CodeLayer/Card/Body/Buttons/CodeConfirmBtn
@onready var confirm_layer: Control = $ConfirmLayer
@onready var confirm_text: Label = $ConfirmLayer/Card/Body/Message
@onready var confirm_cancel_btn: Button = $ConfirmLayer/Card/Body/Buttons/CancelBtn
@onready var confirm_delete_btn: Button = $ConfirmLayer/Card/Body/Buttons/DeleteBtn

## 让列表里的行「单选」：同一时刻最多一行是按下态
var _group := ButtonGroup.new()
## 当前选中的存档名（空 = 没选）
var _selected_name := ""
## 正在确认删除的存档名
var _delete_name := ""


func _ready() -> void:
	back_btn.pressed.connect(_on_back_pressed)
	select_btn.pressed.connect(_on_select_pressed)
	confirm_cancel_btn.pressed.connect(_hide_confirm)
	confirm_delete_btn.pressed.connect(_on_confirm_delete)
	from_code_btn.pressed.connect(_show_code_input)
	code_cancel_btn.pressed.connect(_hide_code_input)
	code_confirm_btn.pressed.connect(_on_code_confirm)
	code_layer.hide()
	confirm_layer.hide()
	_refresh()


#region 列表
################################################################################

## 重新扫描存档目录并重建列表；默认选中第一行（最近保存的）
func _refresh() -> void:
	for child in slot_list.get_children():
		slot_list.remove_child(child)
		child.queue_free()
	_selected_name = ""

	var saves := SaveManager.list_saves()
	empty_label.visible = saves.is_empty()
	select_btn.disabled = saves.is_empty()

	for data in saves:
		var row = ROW_SCENE.instantiate()
		row.button_group = _group
		slot_list.add_child(row)
		row.setup(data)
		row.toggled.connect(_on_row_toggled.bind(row))
		row.delete_requested.connect(_on_delete_requested)

	if not saves.is_empty():
		(slot_list.get_child(0) as Button).button_pressed = true


func _on_row_toggled(pressed: bool, row) -> void:
	if pressed:
		_selected_name = row.save_name

#endregion


#region 删除确认
################################################################################

func _on_delete_requested(save_name: String) -> void:
	_delete_name = save_name
	confirm_text.text = "确定删除存档「%s」吗？\n删除后无法恢复。" % save_name
	confirm_layer.show()
	confirm_cancel_btn.grab_focus()


func _hide_confirm() -> void:
	_delete_name = ""
	confirm_layer.hide()


func _on_confirm_delete() -> void:
	var target := _delete_name
	_hide_confirm()
	if target == "":
		return
	SaveManager.delete_save(target)
	_refresh()

#endregion


#region 存档码
################################################################################

## 「从存档码加载游戏」：弹出输入框，让玩家粘贴/输入存档码
func _show_code_input() -> void:
	code_edit.text = ""
	code_layer.show()
	code_edit.grab_focus()


func _hide_code_input() -> void:
	code_layer.hide()


## 确定：目前只负责收起输入框。存档码的解析与真正载入是下一步的事。
func _on_code_confirm() -> void:
	var code: String = code_edit.text.strip_edges()
	print("[LoadGame] 输入了存档码：%s" % code)
	_hide_code_input()

#endregion


#region 进入 / 返回
################################################################################

func _on_select_pressed() -> void:
	if _selected_name == "":
		return
	SaveManager.begin_load(_selected_name)
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)

#endregion
