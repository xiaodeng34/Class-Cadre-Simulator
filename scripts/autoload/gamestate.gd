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
	if current_slot >= EventManager.get_slots_count():
		current_slot = 0
		current_day += 1
		if current_day > 7:
			current_day = 1
			current_week += 1

	# 把本时段经过的小时数交给 BuffManager 倒计时
	if has_node("/root/BuffManager"):
		BuffManager.advance_time(elapsed_hours)

	print("时间推进 -> 第%d周 第%d天 %s（刚过去的时段耗时 %.1f 小时）"
			% [current_week, current_day, EventManager.get_slot_name(current_slot), elapsed_hours])
