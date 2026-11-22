extends Node

## 资本家大厅逻辑自检：刷新位置和同学同一套 X/Y 范围、挂在 NPCContainer 里参与 y_sort、
## 课间才出现、切走时段后隐藏且不打断同学清场。
## 跑法：godot --headless --path . tests/test_lobby_capitalist.tscn

const LOBBY_SCENE := preload("res://scenes/Lobby.tscn")

var _failed := 0


func _ready() -> void:
	print("=== 资本家大厅逻辑自检开始 ===")
	await _test_capitalist()

	if _failed == 0:
		print("=== 全部通过 ===")
	else:
		printerr("=== 失败 %d 项 ===" % _failed)
	get_tree().quit(1 if _failed > 0 else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ✅ ", label)
	else:
		_failed += 1
		printerr("  ❌ ", label)


func _break_index() -> int:
	for i in range(EventManager.get_slots_count()):
		if EventManager.get_slot_id(i) == "break":
			return i
	return -1


func _test_capitalist() -> void:
	var break_idx := _break_index()
	if break_idx < 0:
		_check(false, "data/timeslots.json 里有 break 时段")
		return

	GameState.current_slot = break_idx
	var lobby: Node2D = LOBBY_SCENE.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame

	var capitalist: Node2D = lobby.get_node("NPCContainer/Capitalist")
	var students: Node2D = lobby.get_node("NPCContainer")
	_check(capitalist != null, "资本家节点存在")
	_check(capitalist.get_parent() == students, "资本家挂在 NPCContainer 下（和同学同一套 y_sort）")
	_check(capitalist.visible, "课间资本家可见")
	_check(capitalist.position.x >= lobby.WALK_MIN_X and capitalist.position.x <= lobby.WALK_MAX_X,
		"资本家 X 在同学走动范围内（实际 %.1f）" % capitalist.position.x)
	_check(capitalist.position.y >= lobby.WALK_MIN_Y and capitalist.position.y <= lobby.WALK_MAX_Y,
		"资本家 Y 在同学走动范围内（实际 %.1f）" % capitalist.position.y)
	_check(lobby._capitalist_tween != null and lobby._capitalist_tween.is_valid(), "资本家会像同学一样来回晃")
	_check(lobby.get_node_or_null("NPCContainer/Capitalist/Visual") != null, "资本家小跳作用在 Visual 上，不和漫游抢 position")

	# 换到非课间时段：资本家隐藏，同学清空，但资本家节点不能被 clear_npcs 删掉
	var other_idx := 0 if break_idx != 0 else 1
	GameState.current_slot = other_idx
	lobby.refresh_for_current_slot()
	_check(not capitalist.visible, "非课间资本家隐藏")
	_check(is_instance_valid(capitalist), "clear_npcs 不会误删资本家节点")
	_check(lobby._capitalist_tween == null, "隐藏后停掉漫游 tween")

	# 切回课间：重新随机站位
	GameState.current_slot = break_idx
	lobby.refresh_for_current_slot()
	_check(capitalist.visible, "切回课间资本家重新出现")
	_check(capitalist.position.y >= lobby.WALK_MIN_Y and capitalist.position.y <= lobby.WALK_MAX_Y,
		"重新刷新后 Y 仍在同学范围内（实际 %.1f）" % capitalist.position.y)

	lobby.queue_free()
