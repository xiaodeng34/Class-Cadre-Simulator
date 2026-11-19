extends Node

## 临时集成测试（不属于游戏本体，跑通后可删）。
## 验证：时段推进 / 事件只在允许的时段出现 / 一个时段只播一个事件 / 结算与进度条。

func _ready() -> void:
	await get_tree().process_frame

	# 每次跑测试都从干净开局开始（否则会被上一次跑出来的自动存档接着往下走）
	SaveManager.delete_save(1)
	SaveManager.reset_to_defaults()
	await get_tree().process_frame

	var main_scene: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main_scene)
	await get_tree().create_timer(0.5).timeout

	for step in 12:
		var t := _now()
		if main_scene._in_event:
			print("### [%d] 事件=%s | %s | 进度条=%.0f%%" % [
				step, GameState.current_event_data.get("title", "?"), t, main_scene.day_progress.value])
			await _play_one_event()
			print("    结算后数值：", GameState.stats)
			print("    结束后时间（应不变）：%s | 进度条=%.0f%%" % [_now(), main_scene.day_progress.value])
		else:
			print("### [%d] 空闲 | %s | 进度条=%.0f%% | %s" % [
				step, t, main_scene.day_progress.value, main_scene.tips_label.text])
			main_scene._on_next_pressed()
			await get_tree().create_timer(0.3).timeout

	# 清理本测试产生的自动存档，避免污染正式游戏
	SaveManager.delete_save(1)
	get_tree().quit()


func _now() -> String:
	return "第%d周 第%d天 %s" % [
		GameState.current_week, GameState.current_day,
		EventManager.get_slot_name(GameState.current_slot)]


## 把当前事件推完并选第 pick 个选项
func _play_one_event(pick := 1) -> void:
	await _pump(20)
	var question: Dictionary = Dialogic.Choices.last_question_info
	if question.has("choices"):
		var texts := []
		for c in question["choices"]:
			texts.append(c["text"])
		print("    选项：", texts)
	else:
		print("    !! 没有出现选项面板：", question)
		return

	await get_tree().create_timer(0.4).timeout
	Dialogic.Choices.select_choice(pick)
	await get_tree().create_timer(1.2).timeout


## 反复触发 Dialogic 的「继续」动作，把文字推过去
func _pump(times: int) -> void:
	for i in times:
		if Dialogic.current_state == Dialogic.States.AWAITING_CHOICE:
			return
		Dialogic.Inputs.dialogic_action.emit()
		for j in 4:
			await get_tree().process_frame
