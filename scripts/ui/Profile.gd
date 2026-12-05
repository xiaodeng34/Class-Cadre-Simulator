extends Control

## 个人主页（覆盖层）。
## 所有节点都写在 scenes/Profile.tscn 里，本脚本只负责把 GameState 的数值填进标签，
## 不创建任何节点（约定：界面用场景直接摆，代码只管数据）。

@onready var dim: ColorRect = $Dim
@onready var name_label: Label = $Card/NameLabel
@onready var job_label: Label = $Card/JobLabel
@onready var level_label: Label = $Card/LevelLabel
@onready var level_bar: ProgressBar = $Card/LevelBar
@onready var close_btn: Button = $Card/CloseBtn

## 每一行：进度条 + 数值标签
@onready var favor_bar: ProgressBar = $Card/StatsGrid/RowFavor/Bar
@onready var favor_value: Label = $Card/StatsGrid/RowFavor/Value
@onready var chinese_bar: ProgressBar = $Card/StatsGrid/RowChinese/Bar
@onready var chinese_value: Label = $Card/StatsGrid/RowChinese/Value
@onready var math_bar: ProgressBar = $Card/StatsGrid/RowMath/Bar
@onready var math_value: Label = $Card/StatsGrid/RowMath/Value
@onready var grade_bar: ProgressBar = $Card/StatsGrid/RowGrade/Bar
@onready var grade_value: Label = $Card/StatsGrid/RowGrade/Value
@onready var rep_bar: ProgressBar = $Card/StatsGrid/RowReputation/Bar
@onready var rep_value: Label = $Card/StatsGrid/RowReputation/Value


func _ready() -> void:
	# 覆盖层铺满屏幕，点击不要漏到底下的场景
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 进度条不显示「57%」这种百分比文字，数字由右边的 Value 标签负责
	for bar in [level_bar, favor_bar, chinese_bar, math_bar, grade_bar, rep_bar]:
		bar.show_percentage = false
	close_btn.pressed.connect(_on_close_pressed)
	dim.gui_input.connect(_on_dim_input)
	refresh()


## 把当前状态重新填到界面上（打开时调一次就够）
func refresh() -> void:
	name_label.text = "姓名：%s" % str(GameState.player_name)
	job_label.text = "职位：%s" % str(GameState.current_position)
	# 等级是浮点值，直接显示一位小数；进度条显示「离下一级还差多少」
	level_label.text = "等级 %.1f" % GameState.level
	level_bar.value = fmod(maxf(GameState.level, 0.0), 1.0) * 100.0

	var s: Dictionary = GameState.stats
	_set_row(favor_bar, favor_value, s.get("classmate_favor", 0.0))
	_set_row(chinese_bar, chinese_value, s.get("chinese_teacher", 0.0))
	_set_row(math_bar, math_value, s.get("math_teacher", 0.0))
	_set_row(grade_bar, grade_value, s.get("grade", 0.0))
	_set_row(rep_bar, rep_value, s.get("reputation", 0.0))


## 一行数值：标签写数字，进度条按 0~100 显示
func _set_row(bar: ProgressBar, value_label: Label, value) -> void:
	var v: float = float(value)
	value_label.text = "%d" % roundi(v)
	bar.value = clampf(v, 0.0, 100.0)


func _on_close_pressed() -> void:
	_close_overlay()


## 点遮罩（卡片外的暗色区域）也关闭
func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_overlay()


## 关掉整个覆盖层。脚本挂在 CanvasLayer 下面的 Root 上，直接 queue_free() 只会删掉 Root，
## 空的 CanvasLayer 还留在主场景里：主场景以为还开着，之后按钮就点不动了。
func _close_overlay() -> void:
	var scene_root: Node = get_parent()
	if scene_root is CanvasLayer:
		scene_root.queue_free()
	else:
		queue_free()
