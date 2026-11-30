extends Control

## 开屏界面。
## 职责：显示「Made by Deng1234」「Made with Godot」；
## 读 data/app_config.json（源码内的配置表），invite_code.enabled 为 true 时
## 必须输入 codes 里任意一个邀请码才能进入游戏。
## 界面节点全部摆在 scenes/Splash.tscn 里，这个脚本只负责读配置和校验。

## 配置表路径（注意：不是 user://）
const CONFIG_PATH := "res://data/app_config.json"
## 校验通过后进入的主界面（0.5）
const MAIN_SCENE := "res://scenes/MainMenu.tscn"

@onready var invite_box: Control = $CenterWrap/Card/Body/InviteBox
@onready var code_edit: LineEdit = $CenterWrap/Card/Body/InviteBox/CodeEdit
@onready var error_label: Label = $CenterWrap/Card/Body/InviteBox/ErrorLabel
@onready var enter_btn: Button = $CenterWrap/Card/Body/EnterBtn

## 是否开启邀请码
var _invite_enabled := false
## 合法邀请码列表（已在读配置时清洗过：去掉首尾空白、丢掉空串）
var _codes: Array[String] = []


func _ready() -> void:
	_load_config()
	error_label.text = ""
	error_label.hide()
	# 没开邀请码就整块藏起来，开屏只留「进入游戏」
	invite_box.visible = _invite_enabled
	enter_btn.pressed.connect(_on_enter_pressed)
	code_edit.text_submitted.connect(_on_code_submitted)
	if _invite_enabled:
		code_edit.grab_focus()


#region 配置读取
################################################################################

## 读 data/app_config.json。文件缺失或格式不对时按「不开启邀请码」处理，
## 避免配置写坏把玩家锁在开屏外面。
func _load_config() -> void:
	_invite_enabled = false
	_codes.clear()

	if not FileAccess.file_exists(CONFIG_PATH):
		push_warning("[Splash] 找不到配置表 %s，跳过邀请码校验" % CONFIG_PATH)
		return

	var raw := FileAccess.get_file_as_string(CONFIG_PATH)
	var parsed = JSON.parse_string(raw)
	if not parsed is Dictionary:
		push_warning("[Splash] 配置表 %s 解析失败，跳过邀请码校验" % CONFIG_PATH)
		return

	var invite = parsed.get("invite_code", {})
	if not invite is Dictionary:
		push_warning("[Splash] 配置表里 invite_code 不是对象，跳过邀请码校验")
		return

	_invite_enabled = bool(invite.get("enabled", false))
	var codes = invite.get("codes", [])
	if codes is Array:
		for code in codes:
			var text := str(code).strip_edges()
			if not text.is_empty():
				_codes.append(text)

	# 开了邀请码却一个都没填：等于谁都进不来，明确警告一下
	if _invite_enabled and _codes.is_empty():
		push_warning("[Splash] 开启了邀请码但 codes 为空，请在 %s 里补上" % CONFIG_PATH)


## 校验邀请码：忽略首尾空白和大小写（玩家不会在意输入法/大小写）
func verify_code(input: String) -> bool:
	var typed := input.strip_edges()
	if typed.is_empty():
		return false
	for code in _codes:
		if code.nocasecmp_to(typed) == 0:
			return true
	return false

#endregion


#region 进入游戏
################################################################################

func _on_code_submitted(_text: String) -> void:
	_on_enter_pressed()


func _on_enter_pressed() -> void:
	if _invite_enabled and not verify_code(code_edit.text):
		error_label.text = "邀请码不正确，请重新输入"
		error_label.show()
		code_edit.text = ""
		code_edit.grab_focus()
		return

	enter_btn.disabled = true
	code_edit.editable = false
	get_tree().change_scene_to_file(MAIN_SCENE)

#endregion
