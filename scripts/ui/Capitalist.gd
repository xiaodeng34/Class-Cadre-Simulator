extends Control

## 资本家面板（覆盖层）：点击大厅里的资本家弹出。
## 第一次交互只解锁大厅底部的「金融」按钮；从第二次起就能在这里商议投资，
## 谈成后到「金融 → 投资」里看行情、卖出。
##
## 节点全部写在 scenes/Capitalist.tscn 里，本脚本只填数据、不创建节点。
## 立绘不在场景里挂贴图：新加的 png 可能还没被编辑器 import，这里走和 Lobby 背景一样的兜底加载。

const PORTRAIT_PATH := "res://assets/portraits/capitalist.png"

@onready var dim: ColorRect = $Dim
@onready var portrait: TextureRect = $Card/Portrait
@onready var deal_label: Label = $Card/DealLabel
@onready var amount_label: Label = $Card/AmountLabel
@onready var invest_5_btn: Button = $Card/Invest5Btn
@onready var invest_10_btn: Button = $Card/Invest10Btn
@onready var invest_all_btn: Button = $Card/InvestAllBtn
@onready var result_label: Label = $Card/ResultLabel
@onready var unlock_label: Label = $Card/UnlockLabel
@onready var close_btn: Button = $Card/CloseBtn

## 今天商议出来的回报率（每次打开面板重新谈一次，有波动）
var _rate := 0.0
## 这次能不能谈投资：解锁「金融」之前的第一次交互不谈钱
var _invest_unlocked := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 打开面板的那一次点击还会继续走 GUI 分发，落到这个全屏 Dim 上。
	# 若一上来就拦截，面板会在同一帧里被自己「点空白处关闭」的逻辑关掉，
	# 玩家看到的就是「点了没反应」。所以先让它穿透，下一帧再恢复拦截。
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arm_dim_later()
	dim.gui_input.connect(_on_dim_input)
	close_btn.pressed.connect(_close_overlay)
	invest_5_btn.pressed.connect(_on_invest_pressed.bind(5.0))
	invest_10_btn.pressed.connect(_on_invest_pressed.bind(10.0))
	# 0 表示「全部零食」，按按钮时的余额算
	invest_all_btn.pressed.connect(_on_invest_pressed.bind(0.0))
	portrait.texture = _load_portrait()

	# 交互一次就解锁「金融」按钮，并立刻落盘（下次读档还是解锁状态）
	_invest_unlocked = GameState.met_capitalist
	GameState.met_capitalist = true
	GameState.ensure_finance()
	_rate = GameState.negotiate_invest_rate()
	SaveManager.save_game()
	refresh()


## 刷新面板：好感 / 回报率 / 零食余额 / 按钮可用状态
func refresh() -> void:
	var favor := GameState.get_capitalist_favor()
	deal_label.text = "好感 %d ｜ 今天商议的回报率 %d%%/天 ｜ %d 零食起投" % [
		roundi(favor), roundi(_rate), roundi(GameState.INVEST_MIN_SNACKS)]
	if favor < GameState.CAPITALIST_RUNAWAY_FAVOR:
		deal_label.add_theme_color_override("font_color", Color(0.776471, 0.32549, 0.32549))
	else:
		deal_label.remove_theme_color_override("font_color")

	amount_label.text = "你手上的零食：%d" % roundi(GameState.snacks)
	if not _invest_unlocked:
		unlock_label.text = "已解锁大厅底部的「金融」按钮，下次再来就能谈投资"
	else:
		unlock_label.text = "已解锁大厅底部的「金融」按钮"

	# 按每个按钮的金额分别判断够不够，不够的那颗直接点不动
	invest_5_btn.disabled = not (_invest_unlocked and GameState.snacks >= GameState.INVEST_MIN_SNACKS)
	invest_10_btn.disabled = not (_invest_unlocked and GameState.snacks >= 10.0)
	invest_all_btn.disabled = not (_invest_unlocked and GameState.snacks >= GameState.INVEST_MIN_SNACKS)


## 谈成一笔投资。amount = 0 表示把手上零食全投进去
func _on_invest_pressed(amount: float) -> void:
	var total: float = amount if amount > 0.0 else floorf(GameState.snacks)
	if total < GameState.INVEST_MIN_SNACKS:
		result_label.text = "谈不成：%d 零食起投，你手上只有 %d。" % [
			roundi(GameState.INVEST_MIN_SNACKS), roundi(GameState.snacks)]
		return
	var inv := GameState.start_investment(total)
	if inv.is_empty():
		result_label.text = "谈不成：零食不够（%d 零食起投，你手上只有 %d）。" % [
			roundi(GameState.INVEST_MIN_SNACKS), roundi(GameState.snacks)]
		return
	result_label.text = "谈成了：投入 %d 零食，每天 %d%% 回报。去「金融 → 投资」看行情，随时能卖出。" % [
		roundi(total), roundi(float(inv.get("rate", 0.0)))]
	SaveManager.save_game()
	refresh()


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_overlay()


## 关掉整个面板。脚本挂在 CanvasLayer 下面的 Root 上，直接 queue_free() 只会删掉 Root，
## 空的 CanvasLayer 还留在主场景里：主场景以为面板还开着，之后点资本家就再也没反应了。
## 所以这里连场景根（CanvasLayer）一起删。
func _close_overlay() -> void:
	var scene_root: Node = get_parent()
	if scene_root is CanvasLayer:
		scene_root.queue_free()
	else:
		queue_free()


## 下一帧把 Dim 恢复成可拦截：从那以后点空白处才是「关闭」。
## 用帧而不是计时器，避免掉帧/卡顿时保护窗口失效。
func _arm_dim_later() -> void:
	await get_tree().process_frame
	if not is_instance_valid(dim):
		return
	dim.mouse_filter = Control.MOUSE_FILTER_STOP


## 优先走正常资源加载，没被 import 过就直接读 png，免得必须先开一次编辑器
func _load_portrait() -> Texture2D:
	var tex: Texture2D = null
	if ResourceLoader.exists(PORTRAIT_PATH):
		tex = load(PORTRAIT_PATH) as Texture2D
	if tex == null:
		var img := Image.load_from_file(ProjectSettings.globalize_path(PORTRAIT_PATH))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	return tex
