extends Node

## 诊断：第一次点开资本家（解锁金融）→ 用面板的关闭按钮关掉 → 第二次点开，
## 连续看几帧，面板是不是「闪一下就没了」。


func _ready() -> void:
	get_window().size = Vector2i(1920, 1080)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var break_idx := -1
	for i in range(EventManager.get_slots_count()):
		if EventManager.get_slot_id(i) == "break":
			break_idx = i
			break
	GameState.current_slot = break_idx
	main.set("_in_event", false)
	main.set("_options", [])
	GameState.current_event_data = {}
	main.lobby.refresh_for_current_slot()
	main.lobby.interaction_enabled = true
	await get_tree().process_frame

	var lobby: Node2D = main.get_node("Lobby")
	var sprite: Sprite2D = lobby.get_node("NPCContainer/Capitalist/Visual/Sprite")
	var win := Vector2i(1920, 1080)

	# 第一次：点开
	_click(lobby, sprite.global_position, win)
	await get_tree().process_frame
	await get_tree().process_frame
	var p1: Node = main.get("_capitalist")
	print("第一次后 panel=%s met=%s" % [str(p1 != null), str(GameState.met_capitalist)])
	if p1 == null:
		get_tree().quit(1)
		return

	# 用面板自带的关闭按钮关掉（玩家最可能的操作）
	print("panel 节点：%s class=%s children=%s" % [
		p1.name, p1.get_class(), str(p1.get_children().map(func(c): return c.name))])
	var close_btn: Button = p1.get_node("Root/Card/CloseBtn")
	close_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	print("关闭按钮后 panel=%s" % str(main.get("_capitalist") != null))
	if main.get("_capitalist") != null:
		var q: Node = main.get("_capitalist")
		print("  还挂着的：%s queued=%s" % [q.name, str(q.is_queued_for_deletion())])

	# 第二次：点开，盯 5 帧
	main.lobby.refresh_background()
	main.lobby.refresh_for_current_slot()
	main.lobby.interaction_enabled = true
	await get_tree().process_frame
	_click(lobby, sprite.global_position, win)
	for i in range(5):
		await get_tree().process_frame
		var p: Node = main.get("_capitalist")
		var dim_state := "-"
		if p != null and is_instance_valid(p) and p.has_node("Root/Dim"):
			dim_state = str((p.get_node("Root/Dim") as ColorRect).mouse_filter)
		print("  第 %d 帧 panel=%s dim_filter=%s" % [i + 1, str(p != null), dim_state])

	get_tree().quit(0)


func _click(lobby: Node2D, world_pos: Vector2, win_size: Vector2i) -> void:
	var vp: Vector2 = lobby.get_canvas_transform() * world_pos
	var to_window := Vector2(win_size) / get_viewport().get_visible_rect().size
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = vp * to_window
	get_viewport().push_input(ev)
