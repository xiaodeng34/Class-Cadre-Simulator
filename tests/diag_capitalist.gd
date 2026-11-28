extends Node

## 诊断：读档后主场景的真实状态（事件锁 / 点击链路）。
## 只打印，不做断言，用来定位「点了资本家没反应、也没对话」。


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	var lobby: Node2D = main.get_node("Lobby")
	print("--- 读档后状态 ---")
	print("current_slot=%d（%s）" % [GameState.current_slot, EventManager.get_slot_id(GameState.current_slot)])
	print("current_position=%s tier=%d can_use_finance=%s" % [
		GameState.current_position, GameState.get_job_tier(), str(GameState.can_use_finance())])
	print("met_capitalist=%s" % str(GameState.met_capitalist))
	print("_in_event=%s battle_active=%s interaction_enabled=%s" % [
		str(main.get("_in_event")), str(GameState.battle_active), str(lobby.interaction_enabled)])
	print("tips=%s" % str(main.get_node("Tips").text))
	print("capitalist.visible=%s" % str(lobby.get_node("NPCContainer/Capitalist").visible))

	var sprite: Sprite2D = lobby.get_node("NPCContainer/Capitalist/Visual/Sprite")
	var world_pos: Vector2 = sprite.global_position
	print("--- 直接调 _input 点立绘中心（绕开 interaction_enabled 之外的一切）---")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = world_pos
	lobby._input(ev)
	print("命中后 _capitalist=%s" % str(main.get("_capitalist")))

	print("--- 现在放行交互再点一次 ---")
	lobby.interaction_enabled = true
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = true
	ev2.position = world_pos
	lobby._input(ev2)
	print("放行后 _capitalist=%s met_capitalist=%s" % [
		str(main.get("_capitalist")), str(GameState.met_capitalist)])

	get_tree().quit(0)
