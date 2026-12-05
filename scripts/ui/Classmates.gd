extends Control

## 同学录（覆盖层）：网格列出当前班级的全部同学，每人显示头像、姓名、职位和个人好感度。
## 所有节点都写在 scenes/Classmates.tscn 里（40 张同学卡已经摆好），
## 本脚本只负责把 GameState.npcs 的数据填进去、隐藏多余的卡，不创建任何节点。
##
## 场景根节点是 CanvasLayer（layer=100）：Dialogic 的对话框在 CanvasLayer 里，
## 用普通 Control 会被它盖住，导致底部的「关闭」按钮点不到。

## 两张头像贴图：按 gender 二选一（同学池里目前就这两张）
const PORTRAIT_BOY := preload("res://assets/portraits/classmate1-1.png")
const PORTRAIT_GIRL := preload("res://assets/portraits/classmate2-1.png")

## 好感度配色：低了发红、高了发绿，中间用主题默认色
const FAVOR_LOW := 40
const FAVOR_HIGH := 70
const COLOR_LOW := Color(0.776471, 0.32549, 0.32549)
const COLOR_HIGH := Color(0.258824, 0.521569, 0.337255)

## 本脚本挂在 Root（铺满屏幕的 Control）上，所以下面的路径都相对 Root 写
@onready var dim: ColorRect = $Dim
@onready var close_btn: Button = $Card/CloseBtn
@onready var summary_label: Label = $Card/SummaryLabel
@onready var grid: GridContainer = $Card/Scroll/Grid

## 场景里预摆好的 40 张卡（顺序即显示顺序）
var _cards: Array = []
## 头像贴图缓存（路径 -> Texture2D），免得每次打开都重新读盘
var _portrait_cache := {}


func _ready() -> void:
	# 覆盖层铺满屏幕，点击不要漏到底下的教室
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cards = grid.get_children()
	close_btn.pressed.connect(_on_close_pressed)
	dim.gui_input.connect(_on_dim_input)
	refresh()


## 把当前名单填进卡片里（打开时调一次就够）
func refresh() -> void:
	var list := _sorted_npcs()

	for i in _cards.size():
		var card: Control = _cards[i]
		if i >= list.size():
			# 人数比卡片少（比如以后改成 30 人一班）就藏掉多余的卡
			card.hide()
			continue
		card.show()
		_fill_card(card, list[i])

	summary_label.text = "全班 %d 人 ｜ 平均好感 %d" % [
		list.size(),
		roundi(GameState.get_class_favor_average()),
	]


## 名单排序：职位高的在前，同职位按名字排，看着像个正经名单
func _sorted_npcs() -> Array:
	var list: Array = GameState.npcs.values().duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la := int(a.get("job_level", 0))
		var lb := int(b.get("job_level", 0))
		if la != lb:
			return la > lb
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	return list


func _fill_card(card: Control, npc: Dictionary) -> void:
	var name_label: Label = card.get_node("Body/Info/Name")
	var job_label: Label = card.get_node("Body/Info/Job")
	var favor_label: Label = card.get_node("Body/Info/Favor")
	var portrait: TextureRect = card.get_node("Body/Portrait")

	# 资本家也在名单里，但他有独立立绘；对外统一只显示「资本家」这个职位名
	var is_capitalist := str(npc.get("job", "")) == GameState.CAPITALIST_JOB
	name_label.text = GameState.CAPITALIST_JOB if is_capitalist else str(npc.get("name", "同学"))
	job_label.text = str(npc.get("job", "平民"))

	var favor: int = roundi(float(npc.get("favor", GameState.NPC_DEFAULT_FAVOR)))
	favor_label.text = "好感 %d" % favor
	_paint_favor(favor_label, favor)

	portrait.texture = _portrait_for(npc)


## 头像：名单里带了 portrait 的用他自己的（资本家用专属立绘），
## 新加的图可能还没被编辑器 import，所以加载失败就直接读 png
func _portrait_for(npc: Dictionary) -> Texture2D:
	var path := str(npc.get("portrait", ""))
	if path != "":
		if _portrait_cache.has(path):
			return _portrait_cache[path]
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		if tex == null:
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		if tex != null:
			_portrait_cache[path] = tex
			return tex
	return PORTRAIT_GIRL if str(npc.get("gender", "")) == "girl" else PORTRAIT_BOY


## 好感度按高低染色；中间区间回到主题默认色
func _paint_favor(label: Label, favor: int) -> void:
	if favor < FAVOR_LOW:
		label.add_theme_color_override("font_color", COLOR_LOW)
	elif favor >= FAVOR_HIGH:
		label.add_theme_color_override("font_color", COLOR_HIGH)
	else:
		label.remove_theme_color_override("font_color")


func _on_close_pressed() -> void:
	_close_overlay()


## 点遮罩（卡片外的暗色区域）也关闭；卡片里面的滚动不受影响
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
