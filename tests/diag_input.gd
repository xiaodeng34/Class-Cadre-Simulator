extends Node

## 诊断：headless 下输入事件的投递路径。
## 目的：确认 push_input / Input.parse_input_event 能不能真的到达 Node._input，
## 以及 GUI（Control.gui_input）在同一事件里会不会被触发。

var _node_hits := 0
var _gui_hits := 0


func _ready() -> void:
	var probe := Probe.new()
	probe.owner_test = self
	add_child(probe)

	var gui := ColorRect.new()
	gui.color = Color(1, 0, 0, 0.2)
	gui.size = Vector2(400, 400)
	gui.gui_input.connect(func(_e): _gui_hits += 1)
	add_child(gui)

	await get_tree().process_frame
	var vp := get_viewport()
	print("viewport size=%s canvas_transform=%s" % [str(vp.get_visible_rect().size), str(vp.get_canvas_transform())])

	print("--- push_input ---")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(100, 100)
	ev.global_position = Vector2(100, 100)
	vp.push_input(ev)
	await get_tree().process_frame
	print("push_input: _input=%d gui_input=%d" % [_node_hits, _gui_hits])

	print("--- Input.parse_input_event ---")
	_node_hits = 0
	_gui_hits = 0
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = true
	ev2.position = Vector2(100, 100)
	ev2.global_position = Vector2(100, 100)
	Input.parse_input_event(ev2)
	await get_tree().process_frame
	await get_tree().process_frame
	print("parse_input_event: _input=%d gui_input=%d" % [_node_hits, _gui_hits])

	get_tree().quit(0)


class Probe extends Node:
	var owner_test: Node = null

	func _input(event: InputEvent) -> void:
		if owner_test != null:
			owner_test._node_hits += 1
		print("  probe 收到 _input: %s" % event.get_class())
