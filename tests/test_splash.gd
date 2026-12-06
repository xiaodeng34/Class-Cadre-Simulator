extends Node

## 临时自检：开屏界面 + 邀请码配置。
## 跑法：godot --headless --path . tests/test_splash.tscn
## 检查：配置表能被读到、Made by/Made with Godot 文案在、邀请码校验逻辑正确。

var _failures := 0
var _checks := 0


func _ready() -> void:
	await get_tree().process_frame

	# ---------- 1. 配置表 ----------
	var raw := FileAccess.get_file_as_string("res://data/app_config.json")
	print("=== 配置表内容：\n", raw)
	var cfg = JSON.parse_string(raw)
	_check(cfg is Dictionary, "app_config.json 能解析成字典")

	var invite: Dictionary = cfg.get("invite_code", {}) if cfg is Dictionary else {}
	_check(invite.get("enabled", null) != null, "配置里有 invite_code.enabled")
	var codes: Array = invite.get("codes", [])
	_check(codes.size() >= 1, "配置里至少有一个邀请码")

	# ---------- 2. 开屏场景 ----------
	var splash: Control = load("res://scenes/Splash.tscn").instantiate()
	add_child(splash)
	await get_tree().process_frame

	var made_by: Label = splash.get_node("CenterWrap/Card/Body/MadeBy")
	var made_with: Label = splash.get_node("CenterWrap/Card/Body/MadeWith")
	var invite_box: Control = splash.get_node("CenterWrap/Card/Body/InviteBox")
	var title: Label = splash.get_node("CenterWrap/Card/Body/Title")
	_check(made_by.text == "Made by Deng1234", "显示 Made by Deng1234（实际：%s）" % made_by.text)
	_check(made_with.text == "Made with Godot", "显示 Made with Godot（实际：%s）" % made_with.text)
	_check(not title.text.is_empty(), "有开屏标题")
	_check(invite_box.visible == bool(invite.get("enabled", false)),
			"邀请码开启状态与配置一致（visible=%s）" % str(invite_box.visible))

	# ---------- 3. 邀请码校验（关掉邀请码时没有校验，跳过） ----------
	if bool(invite.get("enabled", false)):
		var good: String = str(codes[0])
		_check(splash.verify_code(good), "正确邀请码放行：%s" % good)
		_check(splash.verify_code("  " + good.to_lower() + " "), "邀请码忽略首尾空白和大小写")
		_check(not splash.verify_code("THIS-IS-WRONG"), "错误邀请码被拒绝")
		_check(not splash.verify_code(""), "空邀请码被拒绝")

		# ---------- 4. 错误提示 ----------
		var code_edit: LineEdit = splash.get_node("CenterWrap/Card/Body/InviteBox/CodeEdit")
		var error_label: Label = splash.get_node("CenterWrap/Card/Body/InviteBox/ErrorLabel")
		code_edit.text = "THIS-IS-WRONG"
		splash._on_enter_pressed()
		_check(error_label.visible and not error_label.text.is_empty(), "输错邀请码后显示错误提示")
		_check(code_edit.text.is_empty(), "输错后清空输入框")
	else:
		print("  [SKIP] 邀请码已关闭，跳过校验相关检查")

	splash.queue_free()
	await get_tree().process_frame

	print("\n=== 结果：%d 项检查，%d 项失败" % [_checks, _failures])
	if _failures == 0:
		print("=== 开屏/邀请码自检通过")
	else:
		push_error("=== 开屏/邀请码自检失败 %d 项" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("  [OK] ", label)
	else:
		_failures += 1
		print("  [FAIL] ", label)
