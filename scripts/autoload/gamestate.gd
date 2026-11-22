extends Node

var current_week = 1
var current_day = 1
## 当前时段在一天中的下标（0 = 一天的第一个时段）。时段定义见 data/timeslots.json
var current_slot = 0
var current_position = "组长"

## 玩家名字。以后做开局取名时改这个变量即可，存档会自动带上（见 SaveManager）
var player_name = "陈晓"

## 等级：浮点值，每做成一件事都会涨一点。见 add_level()
var level := 1.0

## 等级增长量：事件选项结算涨一点，战斗胜利涨得多一些
const LEVEL_GAIN_EVENT_OPTION := 0.2
const LEVEL_GAIN_BATTLE_WIN := 0.5

## 同学好感是一个「派生值」：它等于全班每个同学各自好感（npcs[id].favor）的平均值（四舍五入）。
## 想改它请走 add_classmate_favor() / modify_stat()，不要直接改 stats，否则会和同学录对不上。
var stats = {
	"classmate_favor": 60.0,
	"grade": 60.0,
	"chinese_teacher": 50.0,
	"math_teacher": 50.0,
	"reputation": 30.0
}

## 没有 favor 字段时用的兜底单人体好感（老存档迁移用）
const NPC_DEFAULT_FAVOR := 60.0

var npcs = {}
var flags = []

## 「条件触发类事件」的冷却记录：{ "事件id": 最近一次触发的绝对天序号 }。
## 事件表里写了 trigger 字段的事件（比如好感过低被老师找上门）靠它避免每个时段都触发。
var event_trigger_state := {}

## 当前正在播放的事件数据（来自 events.json 的原始字典），供 UI / Dialogic 读取
var current_event_data := {}

## 是否有立场对决（战斗）正在进行。战斗期间主场景的 Dialogic 回调要全部让路
var battle_active := false

## 等待播放的立场对决（Buff 到期等来源会往这里塞）。
## Main 在推进时段 / 事件结束后取出一场，打完再继续正常流程。
var pending_battles: Array = []

## 金融玩法：班费与零食两种货币。1 班费 = 2 零食（兑换比见 FINANCE_SNACK_PER_BANFEI）
## 零食是玩家自己的钱，每个人起步都是 10 零食（投资门槛 5 零食）
var banfei := 100.0
var snacks := 10.0
const FINANCE_SNACK_PER_BANFEI := 2.0

## 流水只保留最近几天（含今天）
const FINANCE_FLOW_DAYS := 3

## 资金流水：每笔 {day, day_label, desc, banfei, snacks}。只记录，不改余额（改余额由调用方做）
var finance_flow: Array = []
## 开局那条「班级结余」只记一次，读档重进不会重复追加
var finance_seeded := false

## 是否已经和资本家交互过。交互一次后解锁大厅底部的「金融」按钮
var met_capitalist := false

#region 投资玩法
################################################################################

## 资本家在班里是一个固定职位：npcs 里 job == 这个值的那位就是他
const CAPITALIST_JOB := "资本家"
const CAPITALIST_PORTRAIT := "res://assets/portraits/capitalist.png"

## 起投门槛（零食）
const INVEST_MIN_SNACKS := 5.0
## 和资本家商议出来的每日回报率区间（百分比，越大越赚但风险也高）
const INVEST_RATE_MIN := 10.0
const INVEST_RATE_MAX := 40.0
## 每天被老师发现的概率：一旦发现，本钱 + 收益全部没收
const INVEST_DETECT_CHANCE := 0.08
## 对资本家的好感低于这个值，他会卷款跑路（投进去的钱同样全没）
const CAPITALIST_RUNAWAY_FAVOR := 30.0

## 进行中的投资：每笔 {id, principal, rate, value, day_started, days, alive, status, last_change}
## alive=false 表示已经结束（status: sold 已卖出 / caught 被老师发现 / runaway 卷款跑路）
var investments: Array = []


## 找到班里的资本家（job == 资本家）。老存档里没有他时把一位平民转成资本家
## （保持全班人数不变），实在没有平民才追加一位。
func get_capitalist_npc() -> Dictionary:
	for npc_id in npcs:
		var npc: Dictionary = npcs[npc_id]
		if str(npc.get("job", "")) == CAPITALIST_JOB:
			return npc
	for npc_id in npcs:
		var npc: Dictionary = npcs[npc_id]
		if str(npc.get("job", "")) == "平民":
			npc["job"] = CAPITALIST_JOB
			npc["job_tier"] = "特殊"
			npc["job_level"] = 3
			npc["is_capitalist"] = true
			npc["portrait"] = CAPITALIST_PORTRAIT
			if not npc.has("favor"):
				npc["favor"] = NPC_DEFAULT_FAVOR
			print("💰 老存档里没有资本家，已把一位平民转成资本家")
			return npc
	# 单独跑大厅 / 测试时名单可能还没生成：按职位表补一位，保证投资入口一直可用
	var npc := {
		"name": "资本家",
		"is_capitalist": true,
		"portrait": CAPITALIST_PORTRAIT,
		"gender": "boy",
		"job": CAPITALIST_JOB,
		"job_tier": "特殊",
		"job_level": 3,
		"favor": NPC_DEFAULT_FAVOR,
	}
	npcs["npc_capitalist"] = npc
	print("💰 同学名单里没有资本家，已按固定职位补上")
	return npc


## 资本家对玩家的好感（投资跑路的风险来源）
func get_capitalist_favor() -> float:
	var npc := get_capitalist_npc()
	return float(npc.get("favor", NPC_DEFAULT_FAVOR))


## 和资本家商议今天这笔投资的回报率（每天，百分比）
func negotiate_invest_rate() -> float:
	return snappedf(randf_range(INVEST_RATE_MIN, INVEST_RATE_MAX), 1.0)


## 还在进行中的投资
func get_active_investments() -> Array:
	var list := []
	for inv in investments:
		if bool(inv.get("alive", false)):
			list.append(inv)
	return list


## 投一笔钱进去。amount 小于门槛或零食不够时返回空字典，调用方自己给提示
func start_investment(amount: float) -> Dictionary:
	if amount < INVEST_MIN_SNACKS or snacks < amount:
		return {}
	var rate := negotiate_invest_rate()
	snacks -= amount
	var inv := {
		"id": "inv_%d_%d_%d" % [get_day_index(), investments.size(), randi() % 1000],
		"principal": amount,
		"rate": rate,
		"value": amount,
		"day_started": get_day_index(),
		"days": 0,
		"alive": true,
		"status": "active",
		"last_change": 0.0,
	}
	investments.append(inv)
	add_finance_flow("投资 %d 零食（回报率 %d%%/天）" % [roundi(amount), roundi(rate)], 0.0, -amount)
	print("📈 投资开始：%d 零食，每天 %.0f%%，第 %d 天" % [roundi(amount), rate, get_day_index()])
	return inv


## 结算一笔投资：按现价卖回零食
func cash_out_investment(inv_id: String) -> Dictionary:
	for inv in investments:
		if str(inv.get("id", "")) != inv_id or not bool(inv.get("alive", false)):
			continue
		var value := float(inv.get("value", 0.0))
		snacks += value
		inv["alive"] = false
		inv["status"] = "sold"
		var principal := float(inv.get("principal", 0.0))
		add_finance_flow("卖出投资（本金 %d，回报 %d）"
				% [roundi(principal), roundi(value - principal)], 0.0, value)
		print("💵 卖出投资：+%d 零食（本金 %d）" % [roundi(value), roundi(principal)])
		return inv
	return {}


## 每天结算所有投资：先按回报率波动价格，再判「好感太低跑路」和「被老师发现」。
## 由 advance_time() 在跨天时调用。detect_chance 可传入（测试用）。
func tick_investments(detect_chance: float = INVEST_DETECT_CHANCE) -> void:
	if investments.is_empty():
		return
	var favor := get_capitalist_favor()
	for inv in investments:
		if not bool(inv.get("alive", false)):
			continue
		var rate := float(inv.get("rate", 0.0))
		# 当天的涨跌：以商议的回报率为基准上下浮动，所以价格每天都不一样
		var change := rate * randf_range(-0.6, 1.4)
		var value := float(inv.get("value", 0.0)) * (1.0 + change / 100.0)
		inv["value"] = maxf(0.0, value)
		inv["last_change"] = change
		inv["days"] = int(inv.get("days", 0)) + 1

		# 好感太低：资本家拿着钱跑了
		if favor < CAPITALIST_RUNAWAY_FAVOR:
			inv["alive"] = false
			inv["status"] = "runaway"
			inv["value"] = 0.0
			add_finance_flow("资本家卷款跑路（好感 %d）" % roundi(favor), 0.0, 0.0)
			print("🏃 资本家卷款跑路：好感 %.0f < %.0f" % [favor, CAPITALIST_RUNAWAY_FAVOR])
			continue

		# 被老师发现：本钱 + 收益全部清零
		if randf() < detect_chance:
			inv["alive"] = false
			inv["status"] = "caught"
			inv["value"] = 0.0
			add_finance_flow("投资被老师发现，本钱与收益全部没收", 0.0, 0.0)
			print("🚨 投资被老师发现，全部没收")
			continue

		print("📊 投资第 %d 天：%+.1f%%，现值 %d 零食"
				% [int(inv.get("days", 0)), change, roundi(float(inv["value"]))])

#endregion


#region 职位阶梯（从低到高：组长 → 委员 → 课代表 → 副班长 → 大班长）
################################################################################

## 职级：数字越大官越大。差生 / 平民没有职位，所以是负数。
## 顺序按策划要求：组长 < 委员 < 课代表 < 副班长 < 大班长。
const JOB_TIER_POOR := -1
const JOB_TIER_COMMON := 0
const JOB_TIER_LEADER := 1
const JOB_TIER_COMMITTEE := 2
const JOB_TIER_REP := 3
const JOB_TIER_VICE_MONITOR := 4
const JOB_TIER_MONITOR := 5

## 金融玩法（资本家 / 投资 / 零食）从组长这一级就开放
const FINANCE_MIN_JOB_TIER := JOB_TIER_LEADER

## 班费（货币「班费」「班费换零食」「班费流水」）要副班长这一级才有权限。
## 也就是说：组长 / 委员 / 课代表能玩投资，但碰不到班费。
const BANFEI_MIN_JOB_TIER := JOB_TIER_VICE_MONITOR


## 把职位名（可以是 positions.json 里的任意具体职位，比如「心理委员」）换算成职级。
## 传空字符串就按玩家当前职位算。
func get_job_tier(job: String = "") -> int:
	var job_name: String = job if job != "" else str(current_position)
	if job_name == "差生":
		return JOB_TIER_POOR
	if job_name == "平民":
		return JOB_TIER_COMMON
	# 从高往低判，顺序不能乱：「副班长」「大班长」里都有「班长」，
	# 「课代表」也不能先被「委员」吃掉
	if "大班长" in job_name:
		return JOB_TIER_MONITOR
	if "副班长" in job_name:
		return JOB_TIER_VICE_MONITOR
	if "课代表" in job_name:
		return JOB_TIER_REP
	if "委员" in job_name:
		return JOB_TIER_COMMITTEE
	if "组长" in job_name:
		return JOB_TIER_LEADER
	return JOB_TIER_POOR


## 当前职位是不是「有官职」（组长及以上）
func has_office() -> bool:
	return get_job_tier() >= JOB_TIER_LEADER


## 当前职位能不能进金融玩法（组长及以上）
func can_use_finance() -> bool:
	return get_job_tier() >= FINANCE_MIN_JOB_TIER


## 当前职位能不能碰班费（副班长及以上）
func can_use_banfei() -> bool:
	return get_job_tier() >= BANFEI_MIN_JOB_TIER


## 点同学时对方对玩家的称呼：有官职就直接叫职位（「心理委员，有啥事？」），
## 没官职才叫「同学」。
func get_address_title() -> String:
	return current_position if has_office() else "同学"


## 金融玩法被职位锁住时的提示（组长以下）
func get_finance_lock_tip() -> String:
	return "金融的玩法得组长以上，你现在的职位是「%s」" % current_position


## 班费被职位锁住时的提示（组长 / 委员 / 课代表）
func get_banfei_lock_tip() -> String:
	return "班费得副班长以上才能管，你现在的职位是「%s」" % current_position

#endregion


## 开局补一条初始资金流水（余额初始值见 banfei / snacks）
func ensure_finance() -> void:
	if not finance_seeded:
		finance_seeded = true
		add_finance_flow("开学班级结余", banfei, snacks)
	prune_finance_flow()


## 记一笔资金流水并丢掉超过 FINANCE_FLOW_DAYS 天的旧记录。
## 注意：这里只记流水，不动 banfei / snacks，余额变动请在调用前自己加减。
func add_finance_flow(desc: String, banfei_delta: float, snacks_delta: float) -> void:
	finance_flow.append({
		"day": get_day_index(),
		"day_label": "第 %d 周 · 第 %d 天" % [current_week, current_day],
		"desc": desc,
		"banfei": banfei_delta,
		"snacks": snacks_delta,
	})
	prune_finance_flow()


## 只保留「今天 + 前两天」的流水
func prune_finance_flow() -> void:
	var today := get_day_index()
	var kept := []
	for entry in finance_flow:
		if int(entry.get("day", today)) > today - FINANCE_FLOW_DAYS:
			kept.append(entry)
	finance_flow = kept


## 按时段顺序取最近三天的流水，返回 [{day, day_label, entries: []}]，最新的那天排最前
func get_finance_flow_by_day() -> Array:
	var days := []
	var today := get_day_index()
	for offset in FINANCE_FLOW_DAYS:
		var index := today - offset
		if index < 0:
			continue
		var entries := []
		for entry in finance_flow:
			if int(entry.get("day", -1)) == index:
				entries.append(entry)
		days.append({
			"day": index,
			"day_label": "第 %d 周 · 第 %d 天" % [int(floor(index / 7.0)) + 1, index % 7 + 1],
			"entries": entries,
		})
	return days


## 塞一场待处理的对决。battle_data 与 events.json 里的 "battle" 字段同构
func queue_pending_battle(battle_data: Dictionary, source := "") -> void:
	if battle_data.is_empty():
		return
	pending_battles.append(battle_data.duplicate(true))
	print("⚔️ 待处理对决入队：%s（来源：%s，队列 %d 场）"
			% [str(battle_data.get("title", "立场对决")), source, pending_battles.size()])

## 涨等级。amount 可正可负，但等级不会掉到 0 以下
func add_level(amount: float) -> void:
	if is_zero_approx(amount):
		return
	level = maxf(0.0, level + amount)
	print("⭐ 等级 %+.1f -> %.1f" % [amount, level])


## 绝对天序号（从第 1 周第 1 天 = 0 开始），给冷却计时用
func get_day_index() -> int:
	return (current_week - 1) * 7 + (current_day - 1)


#region 同学好感（全班平均）
################################################################################

## 全班每个人好感取浮点平均（不四舍五入）。名单为空时退回 stats 里现有的值。
func get_class_favor_average() -> float:
	var total := 0.0
	var count := 0
	for npc_id in npcs:
		var npc: Dictionary = npcs[npc_id]
		total += float(npc.get("favor", NPC_DEFAULT_FAVOR))
		count += 1
	if count == 0:
		return float(stats.get("classmate_favor", NPC_DEFAULT_FAVOR))
	return total / float(count)


## 把全班平均好感（四舍五入）写回 stats["classmate_favor"]。
## 名单 / 单个同学好感变化后都要调一次，HUD、个人主页、「同学好感」事件效果都读这个值。
func sync_classmate_favor() -> void:
	stats["classmate_favor"] = float(roundi(get_class_favor_average()))


## 事件 / 战斗里的「同学好感 ±X」：平摊到每个同学身上，再重算平均。
## 平摊而不是只改一个数，是因为现在全班每个同学都有自己的好感。
func add_classmate_favor(delta: float) -> void:
	if is_zero_approx(delta):
		return
	if npcs.is_empty():
		stats["classmate_favor"] = float(stats.get("classmate_favor", 0.0)) + delta
		return
	for npc_id in npcs:
		var npc: Dictionary = npcs[npc_id]
		npc["favor"] = clampf(float(npc.get("favor", NPC_DEFAULT_FAVOR)) + delta, 0.0, 100.0)
	sync_classmate_favor()


## 统一改五维数值：classmate_favor 走「平摊到全班 + 重算平均」，其余直接加减。
## 事件选项和战斗结算都用这个入口，保证平均值不会和同学录脱节。
func modify_stat(stat: String, delta: float) -> void:
	if not stats.has(stat):
		return
	if stat == "classmate_favor":
		add_classmate_favor(delta)
	else:
		stats[stat] = float(stats[stat]) + delta


## 老存档里的同学没有 favor 字段：按存档当时的全局好感补齐，再重算平均。
## 读档后调一次即可；字段齐全时平均值会被原样写回，不会丢进度。
func ensure_npc_favors() -> void:
	var fallback := clampf(float(stats.get("classmate_favor", NPC_DEFAULT_FAVOR)), 0.0, 100.0)
	var missing := false
	for npc_id in npcs:
		var npc: Dictionary = npcs[npc_id]
		if not npc.has("favor"):
			npc["favor"] = fallback
			missing = true
	if missing:
		print("👥 同学名单里缺少 favor 字段，已按 %d 补齐" % roundi(fallback))
	sync_classmate_favor()

#endregion


## 推进一个时段：先记下当前时段有多长（给 Buff 用），再往后挪一格
func advance_time():
	var elapsed_hours: float = EventManager.get_slot_hours(current_slot)

	current_slot += 1
	var day_changed := false
	if current_slot >= EventManager.get_slots_count():
		current_slot = 0
		current_day += 1
		day_changed = true
		if current_day > 7:
			current_day = 1
			current_week += 1

	# 把本时段经过的小时数交给 BuffManager 倒计时
	if has_node("/root/BuffManager"):
		BuffManager.advance_time(elapsed_hours)

	# 投资以「天」推进：跨天时结算价格波动、老师检查、资本家跑路
	if day_changed:
		tick_investments()

	print("时间推进 -> 第%d周 第%d天 %s（刚过去的时段耗时 %.1f 小时）"
			% [current_week, current_day, EventManager.get_slot_name(current_slot), elapsed_hours])
