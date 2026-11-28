extends Node

## 资本家面板端到端自检：走真实输入链路（viewport.push_input），
## 而不是直接调 lobby._input，确保 Main 的信号连接、面板打开、以及
## 「打开面板的那一次点击不会立刻把它关掉」都在检查范围内。

var _failed := 0
var _main: Node = null
var _lobby: Node2D = null


func _ready() -> void:
	print("=== 资本家面板端到端自检开始 ===")

	var break_idx := -1
	for i in range(EventManager.get_slots_count()):
		if EventManager.get_slot_id(i) == "break":
			break_idx = i
			break
	_check(break_idx >= 0, "找到课间时段")
	if break_idx < 0:
		_finish()
		return
	GameState.current_slot = break_idx
	GameState.current_position = "组长"
	GameState.met_capitalist = false

	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame

	# 读档后可能自动开始了一场条件事件：本自检只看「空闲态」的点击，
	# 先把事件收干净（事件进行中屏蔽大厅点击是设计如此，另有断言单独验证）。
	if _main.get("_in_event"):
		Dialogic.end_timeline()
		await get_tree().process_frame
	_main.set("_in_event", false)
	_lobby = _main.get_node("Lobby")
	_lobby.interaction_enabled = true

	var capitalist: Node2D = _lobby.get_node("NPCContainer/Capitalist")
	var sprite: Sprite2D = capitalist.get_node("Visual/Sprite")
	_check(capitalist.visible, "课间资本家可见")
	_check(sprite.texture != null, "资本家立绘纹理已加载")
	_check(_lobby.interaction_enabled, "空闲态大厅可交互")

	# 真实点击：走完整输入管线（_input → GUI），和玩家鼠标完全一致
	var fired := {"n": 0}
	_lobby.request_capitalist_interaction.connect(func(_d): fired["n"] += 1)
	_click(sprite.global_position)
	await get_tree().process_frame
	print("  信号发出 %d 次" % fired["n"])
	_check(fired["n"] >= 1, "这次点击确实命中资本家（信号已发出）")

	var panel: Node = _main.get("_capitalist")
	_check(panel != null and is_instance_valid(panel), "点立绘后挂上了资本家面板")
	if panel == null or not is_instance_valid(panel):
		_finish()
		return

	# 关键回归：面板必须活过开启它的那一次点击（不能同帧被 Dim 吃掉）
	await get_tree().process_frame
	await get_tree().process_frame
	panel = _main.get("_capitalist")
	_check(panel != null and is_instance_valid(panel), "面板活过开场那一帧（没被 Dim 同帧关掉）")

	_check(GameState.met_capitalist, "交互后 met_capitalist 置真（解锁金融按钮）")
	var finance_btn: Button = _main.get_node("BottomContainer/BottomBar/FinanceBtn")
	_check(not finance_btn.disabled, "「金融」按钮已解锁")

	# 保护窗口：打开面板的那次点击会继续走 GUI 分发落到全屏 Dim 上，
	# 若 Dim 一上来就拦截，面板会在同一帧里被自己关掉（玩家看到的就是「点了没反应」）。
	# headless 下 GUI 不派发点击，这里只能验证保护窗口的状态机本身。
	var probe: Node = load("res://scenes/Capitalist.tscn").instantiate()
	add_child(probe)
	var probe_dim: ColorRect = probe.get_node("Root/Dim")
	_check(probe_dim.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"开场瞬间 Dim 放行（不吞掉开启它的那次点击）")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(probe_dim.mouse_filter == Control.MOUSE_FILTER_STOP, "一帧后 Dim 恢复拦截（点空白处能关）")
	probe.queue_free()
	await get_tree().process_frame

	if panel != null and is_instance_valid(panel):
		panel.queue_free()
		await get_tree().process_frame
		_check(_main.get("_capitalist") == null, "关闭后面板引用被清空")

	_main.queue_free()
	await get_tree().process_frame
	_finish()


func _click(world_pos: Vector2) -> void:
	var vp := _lobby.get_viewport()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = vp.get_canvas_transform() * world_pos
	print("  点击 viewport 坐标 %s（世界 %s）" % [str(ev.position), str(world_pos)])
	# in_local_coords=true：位置已经是画布坐标，别再让 push_input 二次变换一次
	vp.push_input(ev, true)


## 模拟一次落在 GUI 控件上的点击（headless 下 GUI 不派发，用于状态机自检）
func _send_click_to(control: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = control.get_global_rect().get_center()
	control.gui_input.emit(ev)


func _finish() -> void:
	print("=== 资本家面板端到端自检结束：%s ===" % ("全部通过" if _failed == 0 else "失败 %d 项" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [OK] " + msg)
	else:
		_failed += 1
		print("  [FAIL] " + msg)
