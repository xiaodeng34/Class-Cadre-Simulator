extends Node

## 临时测试（跑通后可删）。
## 验证：存档会写出全部 var、读档能完整还原、重新开始能回到开局状态。
## 用 slot 9，避免覆盖 playing 用的 slot 1。

const TEST_SLOT := 9

func _ready() -> void:
	await get_tree().process_frame

	# ---------- 先改一堆状态 ----------
	GameState.current_week = 2
	GameState.current_day = 3
	GameState.current_slot = 4
	GameState.current_position = "副班长"
	GameState.stats["grade"] = 87.5
	GameState.stats["reputation"] = 66.0
	GameState.flags = ["talked_in_class", "bought_snack"]
	BuffManager.add_buff({"buff_id": "buff_test_a", "duration_hours": 6, "trigger_on_expire": "e_fatigue_exam"})
	EventManager.last_random_event_id = "e_late"
	EventManager.forced_queue = [{"event_id": "e_resentment_payback", "waited": 1, "source": "测试"}]

	print("=== 存档前的状态")
	_dump()

	# ---------- 存档 ----------
	var ok := SaveManager.save_game(TEST_SLOT)
	print("=== save_game 返回：", ok, "，文件存在：", SaveManager.has_save(TEST_SLOT))

	var raw := FileAccess.get_file_as_string(SaveManager.get_save_path(TEST_SLOT))
	print("=== 存档文件内容（%d 字节）：" % raw.length())
	print(raw)

	# ---------- 把状态全破坏 ----------
	GameState.current_week = 9
	GameState.current_day = 9
	GameState.current_slot = 0
	GameState.current_position = "???".substr(0, 0)
	GameState.stats["grade"] = 0.0
	GameState.flags = []
	BuffManager.active_buffs.clear()
	EventManager.forced_queue.clear()
	EventManager.last_random_event_id = ""
	print("=== 破坏后的状态")
	_dump()

	# ---------- 读档 ----------
	var loaded := SaveManager.load_game(TEST_SLOT)
	print("=== load_game 返回：", loaded)
	print("=== 读档后的状态（应与存档前一致）")
	_dump()

	print("=== 读档摘要 peek_save():", SaveManager.peek_save(TEST_SLOT))

	# ---------- 重新开始 ----------
	SaveManager.reset_to_defaults()
	print("=== reset_to_defaults 之后（应回到第1周第1天第1格、数值 60/60/50/50/30、无 Buff、无 Flag）")
	_dump()

	SaveManager.delete_save(TEST_SLOT)
	print("=== 清理测试存档：", not SaveManager.has_save(TEST_SLOT))

	get_tree().quit()


func _dump() -> void:
	print("    周=%d 天=%d 时段=%d(%s) 职位=%s" % [
		GameState.current_week, GameState.current_day, GameState.current_slot,
		EventManager.get_slot_name(GameState.current_slot), GameState.current_position])
	print("    类型：current_day=%s(%s) current_slot=%s(%s) grade=%s(%s)" % [
		GameState.current_day, type_string(typeof(GameState.current_day)),
		GameState.current_slot, type_string(typeof(GameState.current_slot)),
		GameState.stats.get("grade"), type_string(typeof(GameState.stats.get("grade")))])
	print("    数值=", GameState.stats)
	print("    flags=", GameState.flags, "  npc数=", GameState.npcs.size())
	print("    buffs=", BuffManager.active_buffs)
	print("    连锁队列=", EventManager.forced_queue, " 上次随机=", EventManager.last_random_event_id)
