extends Node

## 临时测试（跑通后可删）。
## 验证升级后的自检：正常状态应全绿；把 morning 的 daily_school 拿掉后，应精确报出 8 个早晨事件。

func _ready() -> void:
	await get_tree().process_frame

	print("=== A. 正常状态")
	EventManager._report_unreachable_events()

	print("=== B. 故意把每一个 morning 都改成只有 random:discipline")
	for week_key in EventManager.schedule.keys():
		if str(week_key).begins_with("_"):
			continue
		var week = EventManager.schedule[week_key]
		if not week is Dictionary:
			continue
		for day_key in week.keys():
			var day = week[day_key]
			if day is Dictionary and day.has("morning"):
				day["morning"] = "random:discipline"
	EventManager._report_unreachable_events()

	get_tree().quit()
