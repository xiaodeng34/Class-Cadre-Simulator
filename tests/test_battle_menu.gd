extends Node

## 底部「对决」按钮自检：
## 1) 开发者模式面板 / 重新开始按钮已移除，HUD 左上角「菜单」按钮变空壳（点了没反应）
## 2) 「对决」按钮在「金融」旁边，点开向上的菜单（默认收起），菜单在按钮上方
## 3) 菜单里的「练习对决」「群战练习」都能真的开打，并收起菜单

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _fail := 0
var _pass := 0


func _ready() -> void:
	print("=== 对决菜单自检开始 ===")
	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	# 1) 旧开发者面板已删干净
	_check("开发者模式面板已移除", main.get_node_or_null("DevContral") == null)
	_check("「重新开始」按钮已移除", main.find_child("RestartBtn", true, false) == null)
	var menu_btn: Button = main.get_node_or_null("HUDContainer/HUD/Button")
	_check("HUD「菜单」按钮还在", menu_btn != null)
	if menu_btn != null:
		# 「菜单」现在打开暂停菜单，不再是开发者面板
		menu_btn.pressed.emit()
		await get_tree().process_frame
		_check("点「菜单」打开暂停菜单", main.get("_pause_menu") != null)
		await get_tree().process_frame
		if main.get("_pause_menu") != null:
			main.get("_pause_menu").queue_free()
			await get_tree().process_frame
			await get_tree().process_frame
		get_tree().paused = false

	# 2) 对决按钮位置与菜单
	var finance_btn: Button = main.get_node("BottomContainer/BottomBar/FinanceBtn")
	var battle_btn: Button = main.get_node_or_null("BottomContainer/BottomBar/BattleBtn")
	_check("底部有「对决」按钮", battle_btn != null)
	if battle_btn == null or finance_btn == null:
		_finish()
		return
	var bar: HBoxContainer = finance_btn.get_parent()
	_check("「对决」紧挨在「金融」右边",
			bar.get_children().find(battle_btn) == bar.get_children().find(finance_btn) + 1)
	_check("按钮文案是「对决」", battle_btn.text == "对决")

	var battle_menu: PanelContainer = main.get_node_or_null("BattleMenu")
	_check("场景里有对决菜单", battle_menu != null)
	if battle_menu == null:
		_finish()
		return
	_check("菜单默认收起", not battle_menu.visible)
	_check("菜单里有「练习对决」",
			battle_menu.get_node_or_null("List/PracticeBtn") != null
			and battle_menu.get_node("List/PracticeBtn").text == "练习对决")
	_check("菜单里有「群战练习」",
			battle_menu.get_node_or_null("List/GroupBtn") != null
			and battle_menu.get_node("List/GroupBtn").text == "群战练习")

	battle_btn.pressed.emit()
	await get_tree().process_frame
	_check("点「对决」展开菜单", battle_menu.visible)
	_check("菜单在按钮上方（往上的菜单）",
			battle_menu.global_position.y + battle_menu.size.y <= battle_btn.global_position.y + 1.0)
	_check("菜单右缘和按钮对齐",
			absf(battle_menu.global_position.x + battle_menu.size.x
					- (battle_btn.global_position.x + battle_btn.size.x)) <= 1.0)

	battle_btn.pressed.emit()
	await get_tree().process_frame
	_check("再点「对决」收起菜单", not battle_menu.visible)

	# 3) 练习对决
	battle_btn.pressed.emit()
	await get_tree().process_frame
	main.get_node("BattleMenu/List/PracticeBtn").pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("「练习对决」开出对决", main.get("_battle") != null)
	_check("开打后菜单收起", not battle_menu.visible)

	# 收掉这场，再试群战
	var battle = main.get("_battle")
	if battle != null:
		battle.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	GameState.battle_active = false

	var group_btn: Button = main.get_node("BattleMenu/List/GroupBtn")
	group_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var group_battle = main.get("_battle")
	_check("「群战练习」开出对决", group_battle != null)
	if group_battle != null:
		_check("群战是 3 个对手", group_battle.get_core().enemies.size() == 3)

	_finish()


func _check(name: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  ✅ %s" % name)
	else:
		_fail += 1
		print("  ❌ %s" % name)


func _finish() -> void:
	print("----------------------------------------")
	if _fail == 0:
		print("✅ 对决菜单自检全部通过（%d 项）" % _pass)
	else:
		print("❌ 失败 %d 项 / 通过 %d 项" % [_fail, _pass])
	get_tree().quit(0 if _fail == 0 else 1)
