extends Control

## 新游戏页（0.5.1）。
## 职责：填存档名字、存档内的玩家名，点「创建游戏」按这些设置开一个新档并进游戏。
## 难度 / 极限模式 / 速通模式本轮只预留位置，节点禁用，旁边标灰字说明。
## 界面节点全部摆在 scenes/NewGame.tscn 里，这个脚本只负责取输入、切场景。

const MAIN_MENU_SCENE := "res://scenes/MainMenu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"

@onready var back_btn: Button = $SafeLayout/BackBtn
@onready var save_name_edit: LineEdit = $SafeLayout/Card/Body/ListScroll/FormList/SaveNameRow/Row/SaveNameEdit
@onready var player_name_edit: LineEdit = $SafeLayout/Card/Body/ListScroll/FormList/PlayerNameRow/Row/PlayerNameEdit
@onready var create_btn: Button = $SafeLayout/Card/Body/CreateBtn


func _ready() -> void:
	back_btn.pressed.connect(_on_back_pressed)
	create_btn.pressed.connect(_on_create_pressed)
	save_name_edit.grab_focus()


func _on_create_pressed() -> void:
	SaveManager.begin_new_game_named(save_name_edit.text, player_name_edit.text)
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
