extends Control

## 金融面板（覆盖层）：两个页签
##   流水：班费 / 零食余额 + 最近三天的资金流水
##   投资：进行中的投资（每天按回报率波动），可以按现价卖出
## 节点全部写在 scenes/Finance.tscn 里（3 天 × 5 行流水、4 行投资都已经摆好），
## 本脚本只把 GameState 的数据填进去，多出来的行隐藏，不创建任何节点。

@onready var dim: ColorRect = $Dim
@onready var rate_label: Label = $Card/RateLabel
@onready var banfei_label: Label = $Card/BanfeiLabel
@onready var snack_label: Label = $Card/SnackLabel
@onready var close_btn: Button = $Card/CloseBtn
@onready var tabs: TabContainer = $Card/Tabs
## 场景里预摆好的三天区块
@onready var day_blocks: Array = [
	$Card/Tabs/Flow/List/Day1,
	$Card/Tabs/Flow/List/Day2,
	$Card/Tabs/Flow/List/Day3,
]
## 场景里预摆好的四行投资
@onready var invest_rows: Array = [
	$Card/Tabs/Invest/List/Row1,
	$Card/Tabs/Invest/List/Row2,
	$Card/Tabs/Invest/List/Row3,
	$Card/Tabs/Invest/List/Row4,
]
@onready var invest_empty: Label = $Card/Tabs/Invest/Empty


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_on_dim_input)
	close_btn.pressed.connect(_close_overlay)
	tabs.set_tab_title(0, "流水")
	tabs.set_tab_title(1, "投资")
	for i in invest_rows.size():
		var btn: Button = invest_rows[i].get_node("SellBtn")
		btn.pressed.connect(_on_sell_pressed.bind(i))
	GameState.ensure_finance()
	refresh()


## 打开 / 卖出后刷新：余额、三天流水、进行中的投资。
## 组长 / 委员 / 课代表能进金融，但班费相关的内容（余额、流水里的班费列）一律不显示。
func refresh() -> void:
	var can_banfei: bool = GameState.can_use_banfei()
	if can_banfei:
		banfei_label.text = "班费  %d" % roundi(GameState.banfei)
		rate_label.text = "班费 ｜ 零食    兑换比 1 班费 = 2 零食"
	else:
		banfei_label.text = "班费  —"
		rate_label.text = GameState.get_banfei_lock_tip()
	snack_label.text = "零食  %d" % roundi(GameState.snacks)

	var groups: Array = GameState.get_finance_flow_by_day()
	for i in day_blocks.size():
		var block: Control = day_blocks[i]
		if i >= groups.size():
			block.hide()
			continue
		block.show()
		_fill_day(block, groups[i], i == 0, can_banfei)

	_refresh_investments()


## 投资页：逐行填进行中的投资，多余的行隐藏
func _refresh_investments() -> void:
	var list: Array = GameState.get_active_investments()
	invest_empty.visible = list.is_empty()
	for i in invest_rows.size():
		var row: Control = invest_rows[i]
		if i >= list.size():
			row.hide()
			continue
		row.show()
		var inv: Dictionary = list[i]
		var info: Label = row.get_node("Info")
		var value_label: Label = row.get_node("ValueLabel")
		info.text = "本金 %d ｜ 回报率 %d%%/天 ｜ 已投 %d 天（第 %d 天开始）" % [
			roundi(float(inv.get("principal", 0.0))),
			roundi(float(inv.get("rate", 0.0))),
			int(inv.get("days", 0)),
			int(inv.get("day_started", 0)) + 1,
		]
		var value := float(inv.get("value", 0.0))
		var principal := float(inv.get("principal", 0.0))
		value_label.text = "现值 %d 零食（%s%d）" % [
			roundi(value),
			"+" if value >= principal else "",
			roundi(value - principal),
		]
		value_label.add_theme_color_override("font_color",
				Color(0.258824, 0.521569, 0.337255) if value >= principal
				else Color(0.776471, 0.32549, 0.32549))


## 卖出某一笔（按当前现值换回零食），然后整页刷新
func _on_sell_pressed(index: int) -> void:
	var list: Array = GameState.get_active_investments()
	if index < 0 or index >= list.size():
		return
	var sold := GameState.cash_out_investment(str(list[index].get("id", "")))
	if sold.is_empty():
		return
	SaveManager.save_game()
	refresh()


## 一天的区块：标题写「第几周第几天（今天）」+ 当天合计，下面逐条列流水
func _fill_day(block: Control, group: Dictionary, is_today: bool, can_banfei: bool) -> void:
	var entries: Array = group.get("entries", [])
	var header: Label = block.get_node("Header")
	if can_banfei:
		header.text = "%s%s    班费 %s ｜ 零食 %s" % [
			str(group.get("day_label", "")),
			"（今天）" if is_today else "",
			_signed(_sum(entries, "banfei")),
			_signed(_sum(entries, "snacks")),
		]
	else:
		header.text = "%s%s    零食 %s" % [
			str(group.get("day_label", "")),
			"（今天）" if is_today else "",
			_signed(_sum(entries, "snacks")),
		]

	var rows: Array = block.get_node("Rows").get_children()
	for j in rows.size():
		var row: Label = rows[j]
		if j >= entries.size():
			row.hide()
			continue
		row.show()
		row.text = _format_entry(entries[j], can_banfei)


func _sum(entries: Array, key: String) -> float:
	var total := 0.0
	for entry in entries:
		total += float(entry.get(key, 0.0))
	return total


## 一条流水的显示：「· 开学班级结余    班费 +100 ｜ 零食 +200」
## 没有班费权限时只显示零食那一列
func _format_entry(entry: Dictionary, can_banfei: bool) -> String:
	if not can_banfei:
		return "· %s    零食 %s" % [
			str(entry.get("desc", "")),
			_signed(float(entry.get("snacks", 0.0))),
		]
	return "· %s    班费 %s ｜ 零食 %s" % [
		str(entry.get("desc", "")),
		_signed(float(entry.get("banfei", 0.0))),
		_signed(float(entry.get("snacks", 0.0))),
	]


## 带符号的整数：0 就写 0，避免出现 +0 / -0
func _signed(value: float) -> String:
	var v: int = roundi(value)
	if v > 0:
		return "+%d" % v
	return "%d" % v


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_overlay()


## 关掉整个面板。脚本挂在 CanvasLayer 下面的 Root 上，直接 queue_free() 只会删掉 Root，
## 空的 CanvasLayer 还留在主场景里：主场景以为面板还开着，之后按钮就点不动了。
func _close_overlay() -> void:
	var scene_root: Node = get_parent()
	if scene_root is CanvasLayer:
		scene_root.queue_free()
	else:
		queue_free()
