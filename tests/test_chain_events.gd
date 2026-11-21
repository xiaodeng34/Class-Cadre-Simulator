extends Node

## 临时测试（跑通后可删）。
## 验证：兜底事件 / 连锁事件立即触发 / 连锁事件等待合适时段 / Buff 到期真的入队。

func _ready() -> void:
	await get_tree().process_frame

	GameState.current_week = 1
	GameState.current_day = 1
	var saved_schedule: Dictionary = EventManager.schedule.duplicate(true)

	# ---------- 1. 兜底 ----------
	EventManager.schedule = {}
	GameState.current_slot = 3 # break
	EventManager.clear_forced_queue()
	var ev1: Dictionary = EventManager.get_event_for_current_time()
	print("1. 排期清空 @break → ", ev1.get("title", "(空)"), "（应为「平静的一天」）")

	EventManager.schedule = saved_schedule

	# ---------- 2. 连锁事件：当前时段允许 → 立刻播 ----------
	EventManager.clear_forced_queue()
	EventManager.queue_forced_event("e_fatigue_exam", "测试-立刻")
	GameState.current_slot = 2 # class_am（e_fatigue_exam 允许 class_am）
	var ev2: Dictionary = EventManager.get_event_for_current_time()
	print("2. @class_am → ", ev2.get("title", "(空)"), "（应为「疲劳考试」，队列剩余 ", EventManager.forced_queue.size(), "）")

	# ---------- 3. 连锁事件：当前时段不允许 → 等一下个允许的时段 ----------
	EventManager.clear_forced_queue()
	EventManager.queue_forced_event("e_fatigue_exam", "测试-等待")
	var trail := []
	for slot in [3, 4, 5, 6, 0, 1, 2]: # break → ... → 第二天 class_am
		GameState.current_slot = slot
		var e: Dictionary = EventManager.get_event_for_current_time()
		trail.append("%s:%s" % [EventManager.get_slot_name(slot), e.get("title", "空")])
	print("3. 等待过程：", trail)
	print("   队列剩余（应为 0）：", EventManager.forced_queue.size())

	# ---------- 4. Buff 到期 → 真的入队 ----------
	EventManager.clear_forced_queue()
	BuffManager.active_buffs.clear()
	BuffManager.add_buff({"buff_id": "buff_test", "duration_hours": 0.5, "trigger_on_expire": "e_resentment_payback"})
	BuffManager.advance_time(1.0)
	print("4. Buff 到期后队列（应为 1 条 e_resentment_payback）：", EventManager.forced_queue)

	# ---------- 5. 部分 Buff 到期 → 触发立场对决 ----------
	GameState.pending_battles.clear()
	BuffManager.active_buffs.clear()
	BuffManager.add_buff({
		"buff_id": "buff_battle_test", "duration_hours": 1.0,
		"trigger_battle": {"title": "测试对决", "enemy_job": "纪律委员"}
	})
	BuffManager.advance_time(2.0)
	print("5. Buff 到期后排队对决（应为 1 场）：", GameState.pending_battles)
	_check("Buff 触发对决入队 1 场", GameState.pending_battles.size() == 1)
	_check("入队的是带 enemy_job 的对决",
			GameState.pending_battles.size() == 1
			and str(GameState.pending_battles[0].get("enemy_job", "")) == "纪律委员")
	GameState.pending_battles.clear()

	# ---------- 6. 等太久会丢弃：把它限制在一个永远轮不到的时段 ----------
	EventManager.clear_forced_queue()
	var saved = EventManager.all_events["e_fatigue_exam"]
	var cloned: Dictionary = saved.duplicate(true)
	cloned["allowed_slots"] = ["never_a_slot"]
	EventManager.all_events["e_fatigue_exam"] = cloned
	EventManager.queue_forced_event("e_fatigue_exam", "测试-丢弃")
	for i in 12:
		GameState.current_slot = i % 7
		EventManager.get_event_for_current_time()
	print("5. 等了 12 个时段后队列（应为 0，已被丢弃）：", EventManager.forced_queue.size())
	EventManager.all_events["e_fatigue_exam"] = saved

	get_tree().quit(0 if _fail == 0 else 1)


var _fail := 0


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ✅ ", label)
	else:
		_fail += 1
		print("  ❌ ", label)
