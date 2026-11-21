extends Node

## 临时诊断：走真实链路——主场景播事件 -> 选项带 battle -> 进对决 -> 玩家出招。
## 跑法：godot --headless --path . tests/test_event_battle_flow.tscn

const MAIN_SCENE := preload("res://scenes/main.tscn")


func _ready() -> void:
	await get_tree().process_frame

	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	print("[诊断] 开局事件 = ", GameState.current_event_data.get("title", ""))

	# 切到能用「楼梯口的对峙」的时段，强制播它
	var idx := -1
	for i in EventManager.get_slots_count():
		if EventManager.get_slot_id(i) == "after_school":
			idx = i
	GameState.current_slot = max(idx, 0)
	GameState.current_week = 1
	GameState.current_day = 3
	EventManager.queue_forced_event("e_showdown", "诊断")
	main._play_current_event()
	await get_tree().create_timer(0.6).timeout
	# 事件正文是文字事件，要推进到选项为止（不能推过头，否则会把选项跳过）
	for i in 6:
		if _choice_count() >= 2:
			break
		Dialogic.handle_next_event()
		await get_tree().create_timer(0.4).timeout
	print("[诊断] 现在的事件 = ", GameState.current_event_data.get("title", ""))
	print("[诊断] 选项数 = ", Dialogic.Choices.last_question_info.get("choices", []).size())

	# 选第一个选项：跟他辩到底（带 battle）
	Dialogic.Choices.select_choice(1)
	await get_tree().create_timer(2.5).timeout

	var battle = main.get("_battle")
	print("[诊断] battle 节点 = ", battle)
	print("[诊断] battle_active = ", GameState.battle_active)	if battle == null:
		print("[诊断] ❌ 对决根本没起来")
		get_tree().quit(1)
		return

	var core = battle.get_core()
	print("[诊断] 对手 = ", core.enemy.get("name", ""), " / ", core.enemy.get("job", ""),
			" 技能=", core.enemy.get("skill_name", ""))
	print("[诊断] 对决里的选项数 = ", Dialogic.Choices.last_question_info.get("choices", []).size())
	print("[诊断] choice_pending = ", battle.get("_choice_pending"))

	# 玩家出招
	Dialogic.Choices.select_choice(1)
	await get_tree().create_timer(2.0).timeout
	print("[诊断] 玩家出招 = ", core.player_choices)
	print("[诊断] 对手出招 = ", core.enemy_choices)
	print("[诊断] 玩家HP = ", core.player["hp"], " / 对手HP = ", core.enemy["hp"])
	if core.player_choices.is_empty():
		print("[诊断] ❌ 点了出招但这一回合没结算")
	else:
		print("[诊断] ✅ 回合正常结算")

	get_tree().quit(0)


func _choice_count() -> int:
	return int(Dialogic.Choices.last_question_info.get("choices", []).size())
