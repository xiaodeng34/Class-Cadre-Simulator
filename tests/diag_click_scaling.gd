extends Node

## 临时诊断：不同窗口尺寸下点资本家还准不准。
## （stretch=canvas_items 时，_input 里的 event.position 与 get_canvas_transform()
## 的组合一旦算错，窗口不是 1920x1080 的玩家就会点不到人）

func _ready() -> void:
	for size in [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1280, 720), Vector2i(2560, 1440)]:
		await _probe(size)
	get_tree().quit(0)


func _probe(win_size: Vector2i) -> void:
	get_window().size = win_size
	await get_tree().process_frame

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
	var hits := {"n": 0}
	lobby.request_capitalist_interaction.connect(func(_d): hits["n"] += 1)

	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = lobby.get_canvas_transform() * sprite.global_position
	get_viewport().push_input(ev)
	await get_tree().process_frame

	print("win=%s viewport=%s canvas_transform=%s world=%s screen=%s -> hits=%d" % [
		str(win_size), str(get_viewport().get_visible_rect().size),
		str(lobby.get_canvas_transform()), str(sprite.global_position), str(ev.position), hits["n"]])

	main.queue_free()
	await get_tree().process_frame
