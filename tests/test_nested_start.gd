extends Node

## 临时诊断：验证「在 Dialogic 的 timeline_ended 回调里直接 start 新时间线」会不会坏掉。
## 战斗就是从 Main._on_timeline_ended 里 start_battle 的，正好是这种嵌套场景。
## 跑法：godot --headless --path . tests/test_nested_start.tscn

var _ended_count := 0
var _selected: Array = []


func _ready() -> void:
	await get_tree().process_frame
	Dialogic.timeline_ended.connect(_on_timeline_ended)
	Dialogic.Choices.choice_selected.connect(func(info): _selected.append(info))

	Dialogic.start(_make("- A1\n- A2\n- A3\n[end_timeline]"))
	await get_tree().create_timer(0.6).timeout
	print("阶段A 选项数 = ", _choice_count())

	# 选一项 A -> 触发 timeline_ended -> 在回调里立刻 start B（模拟战斗开始）
	Dialogic.Choices.select_choice(1)
	await get_tree().create_timer(1.5).timeout

	print("收到 timeline_ended 次数 = ", _ended_count)
	print("阶段B 选项数 = ", _choice_count())
	print("阶段B 已收到选择 = ", _selected)

	# 现在试着再选一次：如果 B 的选项还活着，这里应该能收到第二次选择
	Dialogic.Choices.select_choice(1)
	await get_tree().create_timer(1.0).timeout
	print("再选一次后，选择总数 = ", _selected.size(), " / ", _selected)

	get_tree().quit(0)


func _on_timeline_ended() -> void:
	_ended_count += 1
	if _ended_count == 1:
		# 关键：同步（不加 await）地启动新时间线，和 Main -> start_battle 一样
		Dialogic.start(_make("- B1\n- B2\n- B3\n[end_timeline]"))


func _make(text: String) -> DialogicTimeline:
	var tl := DialogicTimeline.new()
	tl.from_text(text)
	return tl


func _choice_count() -> int:
	return int(Dialogic.Choices.last_question_info.get("choices", []).size())
