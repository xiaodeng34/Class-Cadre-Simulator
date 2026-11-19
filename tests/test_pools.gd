extends Node

## 临时测试（跑通后可删）。
## 验证多池抽取：每个时段 200 次抽样，看抽到了哪些事件、有没有越界（不该出现的时段出现了）。

func _ready() -> void:
	await get_tree().process_frame

	GameState.current_week = 1
	GameState.current_day = 1

	var all_titles := {}
	var violations := []

	for slot_idx in EventManager.get_slots_count():
		GameState.current_slot = slot_idx
		var slot_id := EventManager.get_slot_id(slot_idx)
		var seen := []
		var empty := 0

		for i in 200:
			var ev: Dictionary = EventManager.get_event_for_current_time()
			if ev.is_empty():
				empty += 1
				continue
			var title := str(ev.get("title", "?"))
			if not (title in seen):
				seen.append(title)
			all_titles[title] = true
			if not EventManager.is_event_allowed_at(ev, slot_id):
				violations.append("%s @ %s" % [title, slot_id])

		print("[%s] %d 种：%s%s" % [slot_id, seen.size(), seen, "" if empty == 0 else "（空 %d 次）" % empty])

	print("--- 越界（不该出现在该时段却出现了）次数，必须为 0：", violations.size())
	if violations.size() > 0:
		print("    ", violations)

	var never_seen := []
	for event_id in EventManager.all_events.keys():
		var ev = EventManager.all_events[event_id]
		if not ev is Dictionary:
			continue
		if not all_titles.has(str(ev.get("title", "?"))):
			never_seen.append(str(event_id))
	print("--- 200 次抽样里从未出现过的事件 id：", never_seen)

	get_tree().quit()
