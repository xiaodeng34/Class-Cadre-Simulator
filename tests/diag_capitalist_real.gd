extends Node

## 诊断：走真实输入链路（Input.parse_input_event -> Viewport -> 节点 _input）
## 点课间的资本家，看看真实玩家路径下到底开不开面板。
## 只打印，不做断言。


func _ready() -> void:
	# headless 的窗口尺寸是假的（64x36 之类），Viewport 分发时会按窗口->视口的缩放
	# 把坐标放大 30 倍。先把窗口设成设计分辨率，合成的点击坐标才有意义。
	get_window().size = Vector2i(1920, 1080)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	# 强制进课间，并清掉正在播的事件锁
	var break_idx := -1
	for i in range(EventManager.get_slots_count()):
		if EventManager.get_slot_id(i) == "break":
			break_idx = i
			break
	GameState.current_slot = break_idx
	main.set("_in_event", false)
	main.set("_options", [])
	GameState.current_event_data = {}
	main.lobby.refresh_background()
	main.lobby.refresh_for_current_slot()
	main.lobby.interaction_enabled = true
	await get_tree().process_frame

	var lobby: Node2D = main.get_node("Lobby")
	var sprite: Sprite2D = lobby.get_node("NPCContainer/Capitalist/Visual/Sprite")
	print("--- 真实输入前 ---")
	print("slot=%s capitalist.visible=%s interaction_enabled=%s _in_event=%s battle_active=%s" % [
		EventManager.get_slot_id(GameState.current_slot),
		str(lobby.get_node("NPCContainer/Capitalist").visible),
		str(lobby.interaction_enabled), str(main.get("_in_event")), str(GameState.battle_active)])
	print("sprite.texture=%s rect=%s" % [
		"ok" if sprite.texture != null else "null", str(sprite.get_rect())])
	print("viewport=%s canvas_transform=%s stretch=%s" % [
		str(get_viewport().get_visible_rect().size),
		str(lobby.get_canvas_transform()),
		ProjectSettings.get_setting("display/window/stretch/mode", "?")])

	var world_pos: Vector2 = sprite.global_position
	var screen_pos: Vector2 = lobby.get_canvas_transform() * world_pos
	print("world=%s -> screen=%s" % [str(world_pos), str(screen_pos)])

	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = screen_pos
	# 和真实点击一样走 Viewport 的输入分发（parse_input_event 会再过一层窗口/屏幕变换，
	# headless 下窗口尺寸是假的，会把坐标放大成 30 倍，不能用）
	get_viewport().push_input(ev)
	await get_tree().process_frame
	await get_tree().process_frame

	print("--- 真实输入后 ---")
	print("_capitalist=%s met_capitalist=%s input_handled=%s" % [
		str(main.get("_capitalist")), str(GameState.met_capitalist), str(get_viewport().is_input_handled())])

	# 直接喂给 Lobby._input：验证命中判定本身有没有问题
	print("--- 直接喂 Lobby._input ---")
	lobby._input(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	print("直喂后 _capitalist=%s met_capitalist=%s" % [
		str(main.get("_capitalist")), str(GameState.met_capitalist)])
	var panel = main.get("_capitalist")
	if panel != null and is_instance_valid(panel):
		print("面板节点=%s visible=%s size=%s" % [panel.name, str(panel.visible), str(panel.size)])

	# 关掉面板，再点一次（模拟玩家开→关→再开）
	if panel != null and is_instance_valid(panel):
		panel.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		var ev2 := InputEventMouseButton.new()
		ev2.button_index = MOUSE_BUTTON_LEFT
		ev2.pressed = true
		ev2.position = screen_pos
		get_viewport().push_input(ev2)
		await get_tree().process_frame
		await get_tree().process_frame
		print("二次点击后 _capitalist=%s" % str(main.get("_capitalist")))

	get_tree().quit(0)
