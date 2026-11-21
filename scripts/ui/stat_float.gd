extends Label

## 数值飘字：玩家选完事件选项后，在屏幕上飘出「同学好感 +15」这样的提示。
## 增加用绿色、减少用红色，一边上飘一边淡出，播完自己释放。
## 只做表现，不碰任何数值逻辑（数值由 EventManager.execute_option 负责）。

## 上飘距离（像素）
const RISE_DISTANCE := 72.0
## 整个动画时长（秒）
const DURATION := 1.35
## 淡出从动画进度到哪里开始
const FADE_START := 0.32

const COLOR_GAIN := Color(0.18, 0.85, 0.32)
const COLOR_LOSS := Color(0.95, 0.25, 0.25)
const OUTLINE_COLOR := Color(0, 0, 0, 0.85)

const FONT_SIZE := 52
const LABEL_SIZE := Vector2(460, 64)
## 同时多条飘字时相邻两条的竖向间距（像素）
const STACK_GAP := 64.0

## 正在播放的飘字，按出现顺序排列。新的一条会排在最后一条下面，
## 这样一次结算里变化多个数值（好感 +15、成绩 -4…）也不会叠在一起。
static var _active: Array[Label] = []


## 创建并播放一条飘字。parent 一般是一个铺满屏幕的 Control 层。
## anchor_right_top 是这组飘字的右上角锚点（屏幕坐标）：飘字右边缘贴这个点，
## 竖向从锚点开始往下按出现顺序依次错开。
static func spawn(parent: Node, display_name: String, delta: float, anchor_right_top: Vector2) -> Label:
	var label := Label.new()
	label.text = "%s %s%d" % [display_name, "+" if delta > 0.0 else "-", absi(roundi(delta))]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size = LABEL_SIZE
	# 清掉已经释放的，再按当前存活条数算纵向偏移
	var alive: Array[Label] = []
	for old in _active:
		if is_instance_valid(old):
			alive.append(old)
	_active = alive
	label.position = Vector2(
			anchor_right_top.x - LABEL_SIZE.x,
			anchor_right_top.y + float(_active.size()) * STACK_GAP)
	_active.append(label)

	var color := COLOR_GAIN if delta > 0.0 else COLOR_LOSS
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_font_size_override("font_size", FONT_SIZE)

	parent.add_child(label)

	var tween := label.create_tween()
	tween.tween_property(label, "position:y", label.position.y - RISE_DISTANCE, DURATION) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, "modulate:a", 0.0, DURATION * (1.0 - FADE_START)) \
			.set_delay(DURATION * FADE_START)
	tween.tween_callback(func() -> void:
		_active.erase(label)
		label.queue_free()
	)
	return label
