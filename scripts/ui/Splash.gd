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
@onready var paste_btn: Button = $CenterWrap/Card/Body/InviteBox/PasteBtn
@onready var enter_btn: Button = $CenterWrap/Card/Body/EnterBtn

## 是否开启邀请码
var _invite_enabled := false
## Builda SDK 桥（平台原生输入面板）
var _builda: Node = null
var _sdk_connected := false
var _native_input_id := -1
## 合法邀请码列表（已在读配置时清洗过：去掉首尾空白、丢掉空串）
var _codes: Array[String] = []


func _ready() -> void:
	_load_config()
	# 邀请码关掉时，开屏整页跳过，直接进主界面。
	# 但只在「Splash 自己是当前场景」时才切场景：自检里它是被实例化进来的子节点，
	# 切场景会把测试场景一起换掉。
	if not _invite_enabled:
		invite_box.visible = false
		if get_tree().current_scene == self:
			call_deferred("_goto_main")
		return
	error_label.text = ""
	error_label.hide()
	invite_box.visible = true
	enter_btn.pressed.connect(_on_enter_pressed)
	code_edit.text_submitted.connect(_on_code_submitted)
	code_edit.gui_input.connect(_on_code_edit_gui_input)
	paste_btn.pressed.connect(_on_paste_pressed)
	code_edit.grab_focus()


func _goto_main() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE)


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


## 点输入框时改走 Builda SDK 的平台原生输入面板（自带键盘），
## 拿到结果后回填输入框。没有宿主（编辑器/浏览器）时 SDK 会返回失败，直接忽略，
## 走回普通 LineEdit 的输入。
func _on_code_edit_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		try_native_input()


func try_native_input() -> void:
	var client: Node = get_node_or_null("/root/BuildaClient")
	if client == null or client.get("builda") == null:
		return
	_builda = client.get("builda")
	if not _sdk_connected:
		_builda.sdk_result.connect(_on_sdk_result)
		_sdk_connected = true
	_native_input_id = _builda.input_show_panel("输入邀请码", code_edit.text, 64)


func _on_sdk_result(request_id: int, result: Dictionary) -> void:
	if _native_input_id < 0 or request_id != _native_input_id:
		return
	_native_input_id = -1
	if not result.get("ok", false):
		# HOST_UNAVAILABLE / UNSUPPORTED_CMD：不在宿主里，退回普通输入
		return
	var data: Dictionary = result.get("data", {})
	if bool(data.get("confirmed", false)):
		code_edit.text = str(data.get("text", "")).strip_edges()
		error_label.hide()


## 「粘贴邀请码」：从系统剪贴板抄一份，玩家不用打字也能进游戏
func _on_paste_pressed() -> void:
	var clip: String = DisplayServer.clipboard_get().strip_edges()
	if clip.is_empty():
		error_label.text = "剪贴板是空的，先复制邀请码再点"
		error_label.show()
		return
	code_edit.text = clip
	error_label.hide()
	code_edit.grab_focus()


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
