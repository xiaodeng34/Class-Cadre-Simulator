extends Node

## 资本家点击的真实输入链路自检：
## 走 Viewport 的输入分发（而不是直接调 lobby._input），玩家真正点鼠标的那条路
## 必须能打开资本家面板，包括「关掉再开一次」，并且窗口缩放后依然点得中。
##
## 两个 headless 坑（都是测试环境的，不是游戏的）：
## 1) headless 窗口尺寸是假的（64x36 之类），Viewport 会按「窗口 -> 视口」缩放把
##    合成坐标放大 30 倍 —— 所以先把窗口设成真实分辨率；
## 2) push_input() 收的是窗口坐标，不是视口坐标 —— 要自己按缩放折算。

var _failed := 0


func _ready() -> void:
	print("=== 资本家真实输入自检开始 ===")
	for win_size in [Vector2i(1920, 1080), Vector2i(1280, 720)]:
		await _probe(win_size)
	print("=== 资本家真实输入自检结束：%s ===" % ("全部通过" if _failed == 0 else "失败 %d 项" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)


func _probe(win_size: Vector2i) -> void:
	var tag := "窗口 %dx%d" % [win_size.x, win_size.y]
	get_window().size = win_size
	await get_tree().process_frame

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
	if break_idx < 0:
		_fail("%s：找不到课间时段" % tag)
		main.queue_free()
		return
	GameState.current_slot = break_idx
	main.set("_in_event", false)
	main.set("_options", [])
	GameState.current_event_data = {}
	main.lobby.refresh_background()
	main.lobby.refresh_for_current_slot()
	main.lobby.interaction_enabled = true
	await get_tree().process_frame

	var lobby: Node2D = main.get_node("Lobby")
	var capitalist: Node2D = lobby.get_node("NPCContainer/Capitalist")
	var sprite: Sprite2D = capitalist.get_node("Visual/Sprite")
	_check(capitalist.visible, "%s：课间资本家可见" % tag)
	_check(sprite.texture != null, "%s：资本家立绘纹理已加载" % tag)
	if not capitalist.visible or sprite.texture == null:
		main.queue_free()
		await get_tree().process_frame
		return

	_click(lobby, sprite.global_position, win_size)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.get("_capitalist") != null, "%s：真实点击立绘打开资本家面板" % tag)
	if main.get("_capitalist") == null:
		main.queue_free()
		await get_tree().process_frame
		return

	# 关掉再点一次：玩家最常做的一步，也是历史上「点了没反应」的复现场景。
	# 必须用面板自己的关闭按钮（玩家就是这么关的）——面板脚本挂在 CanvasLayer 下的 Root 上，
	# 以前 queue_free() 只删 Root，空的 CanvasLayer 留在大厅里，_capitalist 永远不为 null，
	# 于是之后再点资本家全被当成「已经开着」直接 return。
	var close_btn: Button = main.get("_capitalist").get_node("Root/Card/CloseBtn")
	close_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.get("_capitalist") == null, "%s：关按钮把整个面板（含 CanvasLayer）一起关掉" % tag)

	main.lobby.refresh_for_current_slot()
	main.lobby.interaction_enabled = true
	await get_tree().process_frame
	_click(lobby, sprite.global_position, win_size)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.get("_capitalist") != null, "%s：关闭后再次点击还能打开面板" % tag)

	main.queue_free()
	await get_tree().process_frame


## 走 Viewport 的真实输入分发。world -> 视口坐标 -> 窗口坐标（push_input 要窗口的）
func _click(lobby: Node2D, world_pos: Vector2, win_size: Vector2i) -> void:
	var viewport_pos: Vector2 = lobby.get_canvas_transform() * world_pos
	var view_size: Vector2 = get_viewport().get_visible_rect().size
	var to_window := Vector2(win_size) / view_size
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = viewport_pos * to_window
	get_viewport().push_input(ev)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [OK] " + msg)
	else:
		_fail(msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] " + msg)
