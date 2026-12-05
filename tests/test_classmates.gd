extends Node

## 自检：同学录场景 + 「同学好感 = 全班个人好感平均值（四舍五入）」。
## 跑法：godot --headless --path . tests/test_classmates.tscn

const CLASSMATES_SCENE := preload("res://scenes/Classmates.tscn")
const MAIN_SCENE := preload("res://scenes/main.tscn")

var _fails := 0


func _ready() -> void:
	_check_npc_favor_data()
	await _check_scene_is_static()
	_check_average_math()
	await _check_main_entry()
	print("[classmates] 完成，失败 %d 项" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)


## 每个同学都要有自己的好感，开局平均值正好是 60（等于旧版全局初值）
func _check_npc_favor_data() -> void:
	if GameState.npcs.size() != CharacterManager.NPC_COUNT:
		_fail("同学人数不是 %d：%d" % [CharacterManager.NPC_COUNT, GameState.npcs.size()])
		return
	var worst := 0.0
	for npc_id in GameState.npcs:
		var npc: Dictionary = GameState.npcs[npc_id]
		if not npc.has("favor"):
			_fail("同学 %s 没有 favor 字段" % npc_id)
			return
		var favor := float(npc["favor"])
		if favor < 0.0 or favor > 100.0:
			_fail("同学 %s 的好感越界：%.1f" % [npc_id, favor])
			return
		worst = maxf(worst, absf(favor - 60.0))
	print("[classmates] %d 个同学都有个人好感，离 60 最远的差 %.1f"
			% [GameState.npcs.size(), worst])
	if not is_equal_approx(float(GameState.stats["classmate_favor"]), 60.0):
		_fail("开局平均值不是 60，而是 %.2f" % float(GameState.stats["classmate_favor"]))
	else:
		print("[classmates] 开局平均好感 = %d" % int(GameState.stats["classmate_favor"]))


## 场景里节点是手摆的：刷新数据前后节点总数必须一样（= 代码没造节点）
func _check_scene_is_static() -> void:
	var scene := CLASSMATES_SCENE.instantiate()
	var before := _count_nodes(scene)
	add_child(scene)
	await get_tree().process_frame
	var after := _count_nodes(scene)

	var cards := scene.get_node_or_null("Root/Card/Scroll/Grid")
	if cards == null:
		_fail("场景里没有 Root/Card/Scroll/Grid 网格")
		return
	if cards.get_child_count() != CharacterManager.NPC_COUNT:
		_fail("网格里的卡片数 %d，期望 %d" % [cards.get_child_count(), CharacterManager.NPC_COUNT])
	if before != after:
		_fail("刷新时节点数从 %d 变成 %d，说明代码在生成节点" % [before, after])
	else:
		print("[classmates] 场景节点数稳定在 %d（刷新不增删节点）" % after)

	var first_card: Control = cards.get_child(0)
	var name_label: Label = first_card.get_node("Body/Info/Name")
	var job_label: Label = first_card.get_node("Body/Info/Job")
	var favor_label: Label = first_card.get_node("Body/Info/Favor")
	print("[classmates] 第一张卡：%s ｜ %s ｜ %s"
			% [name_label.text, job_label.text, favor_label.text])
	if name_label.text == "同学" or favor_label.text == "好感 60":
		_fail("卡片没有被数据填上（还是场景里的占位文字）")

	var summary: Label = scene.get_node("Root/Card/SummaryLabel")
	print("[classmates] 标题栏：", summary.text)
	if not summary.text.begins_with("全班 %d 人" % CharacterManager.NPC_COUNT):
		_fail("标题栏没有显示全班人数：%s" % summary.text)
	scene.queue_free()


## 事件里的「同学好感 ±X」要平摊到全班，平均值跟着变，且四舍五入
func _check_average_math() -> void:
	var before := float(GameState.stats["classmate_favor"])
	GameState.modify_stat("classmate_favor", 15.0)
	var after := float(GameState.stats["classmate_favor"])
	if not is_equal_approx(after, before + 15.0):
		_fail("好感 +15 后平均值是 %.1f，期望 %.1f" % [after, before + 15.0])
	else:
		print("[classmates] 好感 +15：平均值 %.0f -> %.0f" % [before, after])

	# 平均值的四舍五入：把两个同学拉成极端值，期望值按四舍五入算
	GameState.modify_stat("classmate_favor", -15.0)
	var ids: Array = GameState.npcs.keys()
	GameState.npcs[ids[0]]["favor"] = 0.0
	GameState.npcs[ids[1]]["favor"] = 100.0
	GameState.sync_classmate_favor()
	var expect := roundi(GameState.get_class_favor_average())
	if int(GameState.stats["classmate_favor"]) != expect:
		_fail("平均值没有四舍五入：存 %d，算 %.3f"
				% [int(GameState.stats["classmate_favor"]), GameState.get_class_favor_average()])
	else:
		print("[classmates] 平均值四舍五入正常：%d" % expect)


## 主界面「同学录」按钮能挂出覆盖层
func _check_main_entry() -> void:
	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame

	var btn: Button = main.get_node_or_null("BottomContainer/BottomBar/ClassmatesBtn")
	if btn == null:
		_fail("主界面里找不到「同学录」按钮 ClassmatesBtn")
		return
	print("[classmates] 入口按钮存在：", btn.text)

	# 单击就要打开（0.5.2 起「同学录」「金融」都是单击打开）
	btn.pressed.emit()
	await get_tree().process_frame
	var overlay = _find_overlay(main)
	if overlay == null:
		_fail("单击「同学录」没打开覆盖层")
	else:
		print("[classmates] 覆盖层打开成功：", overlay.get_node("Root/Card/SummaryLabel").text)
		# 用面板自己的关闭按钮关掉：必须把整个 CanvasLayer 一起删，否则主场景的
		# _classmates 永远是「还开着」，之后按钮就点不动了
		var close_btn: Button = overlay.get_node("Root/Card/CloseBtn")
		close_btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		if main.get("_classmates") != null:
			_fail("关闭「同学录」后主场景仍以为它开着（残留空 CanvasLayer）")
		else:
			print("[classmates] 关闭后覆盖层引用已清空")


## 主界面挂着的同学录覆盖层（没开时返回 null）
func _find_overlay(main: Node) -> Node:
	for child in main.get_children():
		if child.scene_file_path == "res://scenes/Classmates.tscn":
			return child
	return null


func _count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


func _fail(msg: String) -> void:
	_fails += 1
	push_error("[classmates] ✗ " + msg)
