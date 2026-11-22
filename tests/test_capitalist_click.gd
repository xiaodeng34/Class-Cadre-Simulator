extends Node

## 资本家点击自检：
## 1) 课间资本家可见、立绘纹理加载成功
## 2) 点击「立绘中心」和「名字标签」都能发出 request_capitalist_interaction
## 3) 点击立绘范围外不会误发（不该把点击算到资本家头上）

var _failed := 0


func _ready() -> void:
	print("=== 资本家点击自检开始 ===")
	var break_idx := -1
	for i in range(EventManager.get_slots_count()):
		if EventManager.get_slot_id(i) == "break":
			break_idx = i
			break
	_check(break_idx >= 0, "找到课间时段")
	if break_idx >= 0:
		GameState.current_slot = break_idx

	var lobby = load("res://scenes/Lobby.tscn").instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame

	var capitalist: Node2D = lobby.get_node("NPCContainer/Capitalist")
	var sprite: Sprite2D = capitalist.get_node("Visual/Sprite")
	var name_label: Label = capitalist.get_node("Visual/Name")

	_check(capitalist.visible, "课间资本家可见")
	_check(sprite.texture != null, "资本家立绘纹理已加载")
	print("  贴图尺寸=%s rect=%s 世界位置=%s 全局缩放=%s" % [
		str(sprite.texture.get_size()) if sprite.texture != null else "null",
		str(sprite.get_rect()), str(sprite.global_position), str(sprite.global_scale),
	])

	var hits := {"n": 0}
	lobby.request_capitalist_interaction.connect(func(_d): hits["n"] += 1)

	# 1) 点立绘中心
	_click(lobby, sprite.global_position)
	_check(hits["n"] == 1, "点立绘中心命中资本家（实际 %d 次）" % hits["n"])

	# 2) 点名字标签（视觉上在立绘下方，玩家很可能点这里）
	hits["n"] = 0
	_click(lobby, name_label.global_position + Vector2(name_label.size.x * 0.5, name_label.size.y * 0.5))
	_check(hits["n"] == 1, "点名字标签命中资本家（实际 %d 次）" % hits["n"])

	# 2b) 点「点击查看金融玩法」提示
	var hint_label: Label = capitalist.get_node("Visual/Hint")
	hits["n"] = 0
	_click(lobby, hint_label.global_position + Vector2(hint_label.size.x * 0.5, hint_label.size.y * 0.5))
	_check(hits["n"] == 1, "点金融提示文字命中资本家（实际 %d 次）" % hits["n"])

	# 2c) 场上不能出现第二个「资本家」同学（会抢走点击，只弹「组长，有啥事」）
	var dup := 0
	for npc_node in lobby.active_npcs:
		if bool(npc_node.get_meta("npc_data").get("is_capitalist", false)):
			dup += 1
	_check(dup == 0, "场上没有随机出来的资本家同学（实际 %d 个）" % dup)
	# 连抽几轮也都不能抽到资本家
	var leaked := 0
	for round_i in range(20):
		lobby.repopulate()
		for npc_node in lobby.active_npcs:
			if bool(npc_node.get_meta("npc_data").get("is_capitalist", false)):
				leaked += 1
	_check(leaked == 0, "连续 20 次重摆都不会抽到资本家同学（实际 %d 次）" % leaked)

	# 3) 点空白处不该命中
	hits["n"] = 0
	_click(lobby, sprite.global_position + Vector2(0, -600))
	_check(hits["n"] == 0, "点空白处不会误开面板（实际 %d 次）" % hits["n"])

	print("=== 资本家点击自检结束：%s ===" % ("全部通过" if _failed == 0 else "失败 %d 项" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)


func _click(lobby: Node, world_pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = lobby.get_canvas_transform() * world_pos
	lobby._input(ev)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [OK] " + msg)
	else:
		_failed += 1
		print("  [FAIL] " + msg)
