extends Node

# 结构：{ "buff_id": { "hours_left": 12.0, "trigger_on_expire": "event_id", "trigger_battle": {...} } }
# hours_left 是「还剩多少游戏内小时」，每个时段推进时按该时段的真实小时数扣减
# trigger_on_expire：到期后把该事件挂进连锁队列
# trigger_battle   ：到期后往 GameState.pending_battles 塞一场立场对决（字段同 events.json 的 "battle"）
var active_buffs = {}

func add_buff(buff_data: Dictionary):
	if not buff_data.has("buff_id"):
		push_warning("[BuffManager] 有一条 Buff 缺少 buff_id，已跳过：%s" % str(buff_data))
		return
	var duration_hours := float(buff_data.get("duration_hours", 0))

	# "trigger_battle" 是正式写法，"battle" 作为等价别名，方便写数据时少打字
	var battle_data = buff_data.get("trigger_battle", buff_data.get("battle", {}))
	if not battle_data is Dictionary:
		battle_data = {}

	active_buffs[buff_data["buff_id"]] = {
		"hours_left": duration_hours,
		"trigger_on_expire": buff_data.get("trigger_on_expire", ""),
		"trigger_battle": battle_data.duplicate(true)
	}
	print("⚠️ 添加隐藏Buff: %s（%.1f 小时后到期）" % [buff_data["buff_id"], duration_hours])


func advance_time(elapsed_hours: float = 0.0):
	for b_id in active_buffs.keys():
		active_buffs[b_id]["hours_left"] -= elapsed_hours
		if active_buffs[b_id]["hours_left"] <= 0.0:
			print("💥 Buff到期: ", b_id)
			var trigger = active_buffs[b_id]["trigger_on_expire"]
			if trigger != "":
				# 连锁事件：挂进 EventManager 的强制队列，下一个允许的时段播放
				EventManager.queue_forced_event(trigger, "Buff %s 到期" % b_id)
			# 部分 Buff 到期会直接引发立场对决：交给 Main 在合适时机开打
			var battle_data = active_buffs[b_id].get("trigger_battle", {})
			if battle_data is Dictionary and not battle_data.is_empty():
				GameState.queue_pending_battle(battle_data, "Buff %s 到期" % b_id)
			active_buffs.erase(b_id)
