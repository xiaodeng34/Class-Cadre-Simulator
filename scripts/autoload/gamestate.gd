extends Node

var current_week = 1
var current_day = 1
## 当前时段在一天中的下标（0 = 一天的第一个时段）。时段定义见 data/timeslots.json
var current_slot = 0
var current_position = "组长"

var stats = {
	"classmate_favor": 60.0,
	"grade": 60.0,
	"chinese_teacher": 50.0,
	"math_teacher": 50.0,
	"reputation": 30.0
}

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

## 绝对天序号（从第 1 周第 1 天 = 0 开始），给冷却计时用
func get_day_index() -> int:
	return (current_week - 1) * 7 + (current_day - 1)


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
