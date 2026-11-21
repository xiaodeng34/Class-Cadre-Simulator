extends Node

## 临时自检：加载项目主题，确认卷 04 的色板 / 圆角 / 按钮四态都在。
## 跑法：godot --headless --path . tests/test_theme.tscn

const THEME_PATH := "res://assets/theme/main_theme.tres"

func _ready() -> void:
	await get_tree().process_frame
	var fails: Array[String] = []
	var theme := load(THEME_PATH) as Theme
	if theme == null:
		print("[theme] 加载失败：", THEME_PATH)
		get_tree().quit(1)
		return

	print("[theme] 加载成功，默认字号 =", theme.default_font_size)

	_check_style(theme, "PanelContainer", "panel", 16, 2, fails)
	_check_style(theme, "PopupPanel", "panel", 24, 2, fails)
	_check_style(theme, "ProgressBar", "background", 4, 0, fails)
	_check_style(theme, "ProgressBar", "fill", 4, 0, fails)

	# 按钮变体要用真实控件查：Theme 资源自身的 get_stylebox 不走变体继承
	var probe := Control.new()
	probe.theme = theme
	add_child(probe)
	for type_name in ["Button", "PrimaryButton", "SecondaryButton", "GhostButton", "DangerButton"]:
		var btn := Button.new()
		btn.theme_type_variation = type_name
		probe.add_child(btn)
		for state in ["normal", "hover", "pressed", "disabled"]:
			var sb := btn.get_theme_stylebox(state) as StyleBoxFlat
			if sb == null:
				fails.append("%s 缺 stylebox %s" % [type_name, state])
			elif sb.corner_radius_top_left != 12:
				fails.append("%s/%s 圆角是 %d，应为 12" % [type_name, state, sb.corner_radius_top_left])
		var focus := btn.get_theme_stylebox("focus") as StyleBoxFlat
		if focus == null or focus.border_color != Color(0.498039, 0.654902, 0.941176, 1):
			fails.append("%s 的 focus 描边不是聚焦色 #7FA7F0" % type_name)

	for variation in ["PrimaryButton", "SecondaryButton", "GhostButton", "DangerButton"]:
		if theme.get_type_variation_base(variation) != "Button":
			fails.append("%s 的 base_type 不是 Button" % variation)

	print("[theme] 主文字色 =", theme.get_color("font_color", "Label"))
	print("[theme] 主按钮字色 =", theme.get_color("font_color", "PrimaryButton"))
	print("[theme] 危险字色 =", theme.get_color("font_color", "DangerButton"))
	print("[theme] 卡片底色 =", (theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat).bg_color)
	print("[theme] 卡片阴影 =", (theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat).shadow_color)

	# 工程设置：1920x1080 + canvas_items + keep + 黑边色
	_check_setting("display/window/size/viewport_width", 1920, fails)
	_check_setting("display/window/size/viewport_height", 1080, fails)
	_check_setting("display/window/stretch/mode", "canvas_items", fails)
	_check_setting("display/window/stretch/aspect", "keep", fails)
	_check_setting("gui/theme/custom", THEME_PATH, fails)

	if fails.is_empty():
		print("[theme] 全部通过")
		get_tree().quit(0)
	else:
		for f in fails:
			printerr("[theme] 失败：", f)
		get_tree().quit(1)


func _check_style(theme: Theme, type_name: String, style_name: String, radius: int, border: int, fails: Array[String]) -> void:
	var sb := theme.get_stylebox(style_name, type_name) as StyleBoxFlat
	if sb == null:
		fails.append("%s 缺 stylebox %s" % [type_name, style_name])
		return
	if sb.corner_radius_top_left != radius:
		fails.append("%s/%s 圆角是 %d，应为 %d" % [type_name, style_name, sb.corner_radius_top_left, radius])
	if sb.border_width_left != border:
		fails.append("%s/%s 描边是 %dpx，应为 %dpx" % [type_name, style_name, sb.border_width_left, border])
	print("[theme] %s/%s 圆角 %d 描边 %d 底色 %s" % [type_name, style_name, sb.corner_radius_top_left, sb.border_width_left, sb.bg_color])


func _check_setting(key: String, expected, fails: Array[String]) -> void:
	var actual = ProjectSettings.get_setting(key)
	if actual != expected:
		fails.append("工程设置 %s = %s，应为 %s" % [key, str(actual), str(expected)])
