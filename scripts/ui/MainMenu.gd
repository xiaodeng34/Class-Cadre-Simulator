extends Control

## 主界面（0.5）：邀请码校验通过后进入。
## 职责：左上角显示 Logo，右侧竖排 新游戏 / 加载游戏 / 选项 / 关于 / 退出；
## 左下角显示版本号；背景用 assets/room 里的房间图轮换并做交叉淡入。
## 界面节点全部摆在 scenes/MainMenu.tscn 里，这个脚本只负责填数据、切图和按钮反馈。

## 版本号常量。改版本只改这里。
const VERSION_TEXT := "Dev0.5.1"
## 新游戏进入的开局设置页
const NEW_GAME_SCENE := "res://scenes/NewGame.tscn"
## 加载游戏进入的存档列表页
const LOAD_SCENE := "res://scenes/LoadGame.tscn"
## Logo 矢量源文件
const LOGO_PATH := "res://logo.svg"
## 背景轮换图（顺序即播放顺序）
const BG_PATHS := [
	"res://assets/room/classroom.png",
	"res://assets/room/classroom2.png",
	"res://assets/room/bedroom.png",
]
## 每张背景停留时长（秒）
const BG_INTERVAL := 7.0
## 交叉淡入时长（秒）
const BG_FADE := 1.2

@onready var bg_a: TextureRect = $BleedLayer/BgA
@onready var bg_b: TextureRect = $BleedLayer/BgB
@onready var logo: TextureRect = $SafeLayout/Logo
@onready var version_label: Label = $SafeLayout/VersionLabel
@onready var new_game_btn: Button = $SafeLayout/RightColumn/NewGameBtn
@onready var load_btn: Button = $SafeLayout/RightColumn/LoadGameBtn
@onready var options_btn: Button = $SafeLayout/RightColumn/OptionsBtn
@onready var about_btn: Button = $SafeLayout/RightColumn/AboutBtn
@onready var exit_btn: Button = $SafeLayout/RightColumn/ExitBtn

## 当前显示在前的背景层 / 下一张要淡入的层
var _front: TextureRect
var _back: TextureRect
## 当前背景下标
var _bg_index := 0
## 轮换计时器
var _timer: Timer
## 正在淡入时不接受下一次切换
var _fading := false


func _ready() -> void:
	version_label.text = VERSION_TEXT
	_load_logo()

	_front = bg_a
	_back = bg_b
	_front.modulate.a = 1.0
	_back.modulate.a = 0.0
	_front.texture = load(BG_PATHS[0])
	_back.texture = _front.texture

	_timer = Timer.new()
	_timer.wait_time = BG_INTERVAL
	_timer.one_shot = false
	_timer.timeout.connect(_on_bg_timeout)
	add_child(_timer)
	_timer.start()

	new_game_btn.pressed.connect(_on_new_game)
	load_btn.pressed.connect(_on_load_game)
	exit_btn.pressed.connect(_on_exit)
	for btn in [new_game_btn, load_btn, options_btn, about_btn, exit_btn]:
		_wire_feedback(btn)
	new_game_btn.grab_focus()


#region 背景轮换
################################################################################

## logo.svg 没有走导入流程，直接按矢量文本读出来渲染成纹理。
func _load_logo() -> void:
	if not FileAccess.file_exists(LOGO_PATH):
		push_warning("[MainMenu] 找不到 %s" % LOGO_PATH)
		return
	var svg_text := FileAccess.get_file_as_string(LOGO_PATH)
	var img := Image.new()
	if img.load_svg_from_string(svg_text) != OK:
		push_warning("[MainMenu] logo.svg 解析失败")
		return
	logo.texture = ImageTexture.create_from_image(img)


func _on_bg_timeout() -> void:
	if _fading or _front == null or _back == null:
		return
	_bg_index = (_bg_index + 1) % BG_PATHS.size()
	var next_tex: Texture2D = load(BG_PATHS[_bg_index])
	if next_tex == null:
		return
	# 后层先贴好新图、透明度归零，再淡入盖住前层
	_back.texture = next_tex
	_back.modulate.a = 0.0
	_fading = true
	var tween := create_tween()
	tween.tween_property(_back, "modulate:a", 1.0, BG_FADE)
	tween.finished.connect(_on_bg_faded)


func _on_bg_faded() -> void:
	# 淡入完成后交换前后层，旧图降到 0 透明度备用
	var old := _front
	_front = _back
	_back = old
	_back.modulate.a = 0.0
	_fading = false

#endregion


#region 按钮反馈
################################################################################

## 悬停 / 按下时轻微放大，离开 / 松开复原；只动 scale，不动布局。
func _wire_feedback(btn: Button) -> void:
	btn.resized.connect(func() -> void: btn.pivot_offset = btn.size * 0.5)
	btn.mouse_entered.connect(_on_btn_hover.bind(btn, true))
	btn.mouse_exited.connect(_on_btn_hover.bind(btn, false))
	btn.focus_entered.connect(_on_btn_hover.bind(btn, true))
	btn.focus_exited.connect(_on_btn_hover.bind(btn, false))
	btn.button_down.connect(_on_btn_scale.bind(btn, 0.98))
	btn.button_up.connect(_on_btn_scale.bind(btn, 1.03))


func _on_btn_hover(btn: Button, entered: bool) -> void:
	_on_btn_scale(btn, 1.03 if entered else 1.0)


func _on_btn_scale(btn: Button, target: float) -> void:
	btn.pivot_offset = btn.size * 0.5
	var tween := create_tween()
	tween.tween_property(btn, "scale", Vector2.ONE * target, 0.12)

#endregion


#region 按钮行为
################################################################################

## 先去开局设置页填存档名 / 玩家名，点「创建游戏」才真正开档
func _on_new_game() -> void:
	get_tree().change_scene_to_file(NEW_GAME_SCENE)


## 打开存档列表页，选一个存档再进游戏
func _on_load_game() -> void:
	get_tree().change_scene_to_file(LOAD_SCENE)


func _on_exit() -> void:
	get_tree().quit()

#endregion
