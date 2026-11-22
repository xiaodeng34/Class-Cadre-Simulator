extends Node

## 金融玩法自检：起步零食、资本家同学、投资（商议 / 跨天波动 / 被老师发现 / 卷款跑路 / 卖出）、
## 三天流水、场景填空。
## 跑法：godot --headless --path . tests/test_finance.tscn

var _failed := 0


func _ready() -> void:
	print("=== 金融玩法自检开始 ===")
	_test_state()
	await _test_finance_scene()
	await _test_capitalist_scene()
	await _test_invest_scene_flow()
	_test_investment_rules()
	_test_prune()
	if _failed == 0:
		print("=== 全部通过 ===")
	else:
		printerr("=== 失败 %d 项 ===" % _failed)
	get_tree().quit(1 if _failed > 0 else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ✅ ", label)
	else:
		_failed += 1
		printerr("  ❌ ", label)


func _test_state() -> void:
	GameState.ensure_finance()
	_check(GameState.banfei == 100.0, "班费初始 100")
	_check(GameState.snacks == 10.0, "零食起步 10")
	_check(GameState.FINANCE_SNACK_PER_BANFEI == 2.0, "兑换比 1 班费 = 2 零食")
	_check(GameState.met_capitalist == false, "初始未解锁金融")
	_check(GameState.finance_flow.size() == 1, "开局只有一条初始流水")
	# 重复调用不会重复追加入场流水
	GameState.ensure_finance()
	_check(GameState.finance_flow.size() == 1, "ensure_finance 幂等")
	_check(GameState.INVEST_MIN_SNACKS == 5.0, "投资门槛 5 零食")

	# 资本家也是同学：在名单里、有独立好感、职位固定为资本家
	var cap := GameState.get_capitalist_npc()
	_check(not cap.is_empty(), "名单里有资本家")
	_check(str(cap.get("job", "")) == "资本家", "资本家是班里的固定职位")
	_check(cap.has("favor"), "资本家有独立好感")
	_check(GameState.npcs.size() == CharacterManager.NPC_COUNT,
			"全班仍是 %d 人（含资本家）" % CharacterManager.NPC_COUNT)
	var capitalist_count := 0
	for npc in GameState.npcs.values():
		if str(npc.get("job", "")) == "资本家":
			capitalist_count += 1
	_check(capitalist_count == 1, "全班只有一个资本家")


func _test_finance_scene() -> void:
	var finance = load("res://scenes/Finance.tscn").instantiate()
	add_child(finance)
	await get_tree().process_frame
	# 开局职位「组长」：能进金融，但班费被锁
	_check(GameState.current_position == "组长", "开局职位是组长")
	_check(GameState.can_use_finance(), "组长能进金融玩法")
	_check(not GameState.can_use_banfei(), "组长不能碰班费")
	var card: Control = finance.get_node("Root/Card")
	_check(card.get_node("BanfeiLabel").text == "班费  —", "组长看不到班费余额")
	_check("班费得副班长以上" in card.get_node("RateLabel").text, "组长看到班费锁定提示")
	_check(card.get_node("SnackLabel").text == "零食  10", "金融面板显示零食 10")
	_check(card.get_node("Tabs").get_tab_count() == 2, "金融面板有流水 / 投资两个页签")
	var flow_day1: Control = card.get_node("Tabs/Flow/List/Day1")
	_check("开学班级结余" in flow_day1.get_node("Rows/Row1").text, "流水行显示记录")
	_check(not ("班费" in flow_day1.get_node("Rows/Row1").text), "组长流水行不显示班费列")
	_check("+10" in flow_day1.get_node("Rows/Row1").text, "组长流水行仍显示零食")
	_check(flow_day1.visible, "今天区块可见")
	_check(not card.get_node("Tabs/Flow/List/Day2").visible, "空白的昨天区块隐藏")
	_check(flow_day1.get_node("Rows").get_child(1).visible == false, "多余流水行隐藏")
	_check(card.get_node("Tabs/Invest/Empty").visible, "没有投资时显示空提示")

	# 换副班长：班费恢复可见
	GameState.current_position = "副班长"
	finance.get_node("Root").refresh()
	_check(GameState.can_use_banfei(), "副班长能碰班费")
	_check(card.get_node("BanfeiLabel").text == "班费  100", "金融面板显示班费")
	_check("+100" in flow_day1.get_node("Rows/Row1").text, "流水行带班费正号")
	_check("班费" in flow_day1.get_node("Header").text, "副班长区块合计带班费")
	finance.queue_free()
	GameState.current_position = "组长"


func _test_capitalist_scene() -> void:
	# 第一次交互：只解锁金融，不能谈投资
	GameState.met_capitalist = false
	GameState.snacks = 10.0
	var first = load("res://scenes/Capitalist.tscn").instantiate()
	add_child(first)
	await get_tree().process_frame
	var first_card: Control = first.get_node("Root/Card")
	_check(GameState.met_capitalist, "打开资本家面板即视为交互过")
	_check(first_card.get_node("Portrait").texture != null, "资本家立绘加载成功")
	_check(first_card.get_node("Invest5Btn").disabled, "第一次交互还不能投资")
	_check("解锁" in first_card.get_node("UnlockLabel").text, "第一次交互提示解锁金融")
	first.queue_free()
	await get_tree().process_frame

	# 再次交互：可以商议投资
	var second = load("res://scenes/Capitalist.tscn").instantiate()
	add_child(second)
	await get_tree().process_frame
	var card: Control = second.get_node("Root/Card")
	_check(not card.get_node("Invest5Btn").disabled, "再次交互可以商议投资")
	_check("回报率" in card.get_node("DealLabel").text, "面板显示商议出来的回报率")
	_check("零食：10" in card.get_node("AmountLabel").text, "面板显示零食余额")
	second.queue_free()


func _test_invest_scene_flow() -> void:
	GameState.snacks = 10.0
	GameState.investments.clear()
	var cap := GameState.get_capitalist_npc()
	cap["favor"] = 80.0

	var capitalist = load("res://scenes/Capitalist.tscn").instantiate()
	add_child(capitalist)
	await get_tree().process_frame
	var card: Control = capitalist.get_node("Root/Card")
	card.get_node("Invest5Btn").pressed.emit()
	_check(GameState.get_active_investments().size() == 1, "点「投 5 零食」开始投资")
	_check(is_equal_approx(GameState.snacks, 5.0), "投资扣掉 5 零食")
	_check("谈成了" in card.get_node("ResultLabel").text, "投资成功有结果提示")
	_check(card.get_node("Invest10Btn").disabled, "零食不够 10 时「投 10」按钮禁用")
	capitalist.queue_free()

	# 金融面板的投资页：显示这笔投资，能按现价卖出
	var finance = load("res://scenes/Finance.tscn").instantiate()
	add_child(finance)
	await get_tree().process_frame
	var invest_tab: Control = finance.get_node("Root/Card/Tabs/Invest")
	var row: Control = invest_tab.get_node("List/Row1")
	_check(row.visible, "投资页显示进行中的投资")
	_check("本金 5" in row.get_node("Info").text, "投资行显示本金")
	_check("现值" in row.get_node("ValueLabel").text, "投资行显示现值")
	_check(not invest_tab.get_node("Empty").visible, "有投资时隐藏空提示")
	row.get_node("SellBtn").pressed.emit()
	_check(GameState.get_active_investments().is_empty(), "卖出后投资结束")
	_check(GameState.snacks >= 5.0, "卖出后零食回来了")
	finance.queue_free()


func _test_investment_rules() -> void:
	GameState.snacks = 20.0
	GameState.investments.clear()
	var cap := GameState.get_capitalist_npc()
	cap["favor"] = 80.0

	# 门槛 5 零食：4 零食不扣钱也不进列表
	var too_small := GameState.start_investment(4.0)
	_check(too_small.is_empty(), "4 零食低于门槛，投不进去")
	_check(is_equal_approx(GameState.snacks, 20.0), "投不进去时不扣钱")

	var inv := GameState.start_investment(5.0)
	_check(not inv.is_empty(), "5 零食起投成功")
	_check(is_equal_approx(GameState.snacks, 15.0), "投资扣掉本金")
	_check(float(inv.get("rate", 0.0)) >= GameState.INVEST_RATE_MIN
			and float(inv.get("rate", 0.0)) <= GameState.INVEST_RATE_MAX, "回报率在配置区间内")
	var inv_id := str(inv.get("id", ""))

	# 跨天：价格按回报率波动，天数 +1
	var before := float(inv["value"])
	GameState.tick_investments(0.0)
	_check(int(inv.get("days", 0)) == 1, "投资按天推进（已投 1 天）")
	_check(not is_equal_approx(float(inv["value"]), before), "每天价格都会变")
	_check(float(inv["value"]) > 0.0, "没出事时投资还在")

	# 卖出：按现值换回零食
	var value := float(inv["value"])
	var snacks_before := GameState.snacks
	GameState.cash_out_investment(inv_id)
	_check(GameState.get_active_investments().is_empty(), "卖出后不再算进行中")
	_check(is_equal_approx(GameState.snacks, snacks_before + value), "卖出按现值加回零食")

	# 被老师发现：本钱 + 收益全没
	GameState.snacks = 20.0
	var caught := GameState.start_investment(10.0)
	_check(not caught.is_empty(), "再投一笔 10 零食")
	var snacks_before_caught := GameState.snacks
	GameState.tick_investments(1.0)
	_check(str(caught.get("status", "")) == "caught", "被老师发现后投资结束")
	_check(float(caught.get("value", -1.0)) == 0.0, "被老师发现后现值清零")
	_check(is_equal_approx(GameState.snacks, snacks_before_caught), "被老师发现不退回零食")
	_check(GameState.get_active_investments().is_empty(), "被老师发现后列表清空")

	# 好感过低：资本家卷款跑路
	GameState.snacks = 20.0
	cap["favor"] = 10.0
	var runaway := GameState.start_investment(10.0)
	_check(not runaway.is_empty(), "好感低也能投（但很危险）")
	GameState.tick_investments(0.0)
	_check(str(runaway.get("status", "")) == "runaway", "好感过低时资本家卷款跑路")
	_check(float(runaway.get("value", -1.0)) == 0.0, "跑路后现值清零")
	_check(GameState.get_active_investments().is_empty(), "跑路后列表清空")

	cap["favor"] = 60.0
	GameState.snacks = 10.0


func _test_prune() -> void:
	# 造 4 天前和 10 天前的记录，只应留下最近三天
	GameState.current_day = 10
	GameState.add_finance_flow("四天前", 1.0, 0.0)
	GameState.finance_flow.append({
		"day": GameState.get_day_index() - 4,
		"day_label": "旧",
		"desc": "四天前",
		"banfei": 1.0,
		"snacks": 0.0,
	})
	GameState.finance_flow.append({
		"day": GameState.get_day_index() - 10,
		"day_label": "旧",
		"desc": "十天前",
		"banfei": 1.0,
		"snacks": 0.0,
	})
	GameState.prune_finance_flow()
	var kept_days := {}
	for entry in GameState.finance_flow:
		kept_days[int(entry["day"])] = true
	_check(kept_days.size() <= GameState.FINANCE_FLOW_DAYS, "流水最多保留三天")
	_check(not kept_days.has(GameState.get_day_index() - 4), "四天前的记录被清掉")
	var groups: Array = GameState.get_finance_flow_by_day()
	_check(groups.size() >= 1 and groups[0]["day"] == GameState.get_day_index(), "最新一天排最前")
	GameState.current_day = 1
