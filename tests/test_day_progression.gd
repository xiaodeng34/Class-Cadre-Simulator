extends Node

## 诊断：为什么第 3 天开始只刷「平静的一天」
## 逐天逐时段抽样，统计抽到兜底事件（平静的一天）的次数。
## 期望：任何一天的任何时段都不应该 > 0（除非池子真的空了）。

func _ready() -> void:
	await get_tree().process_frame

	var fallback_id: String = EventManager.fallback_event_id
	print("兜底事件 id = ", fallback_id)
	print("排期里有这些 week：", EventManager.schedule.keys())

	var bad_days := []
	for week in range(1, 3):
		for day in range(1, 8):
			GameState.current_week = week
			GameState.current_day = day
			var fallback_hits := 0
			var sample_ids := {}
			for slot_idx in EventManager.get_slots_count():
				GameState.current_slot = slot_idx
				for i in 20:
					var ev: Dictionary = EventManager.get_event_for_current_time()
					if ev.is_empty():
						continue
					var title := str(ev.get("title", "?"))
					sample_ids[title] = true
					if title == str(EventManager.all_events.get(fallback_id, {}).get("title", "")):
						fallback_hits += 1
			var line := "week_%d day_%d：兜底 %d 次 / 140 次抽样，抽到 %d 种事件 %s" \
					% [week, day, fallback_hits, sample_ids.size(), sample_ids.keys()]
			print(line)
			if fallback_hits > 0:
				bad_days.append("week_%d day_%d" % [week, day])

	print("--- 出现兜底事件的天：", bad_days)
	print("--- 结论：", "✅ 没有整天兜底" if bad_days.is_empty() else "❌ 这些天在兜底")
	get_tree().quit(0 if bad_days.is_empty() else 1)
