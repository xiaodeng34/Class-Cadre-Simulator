extends Node

## 多存档自检：SaveManager 的按名存档 / 列表 / 删除，以及加载页场景结构。
## 跑法：godot --headless --path . tests/test_multi_save.tscn
## 只用「自检存档A/B」两个临时档，不碰玩家自己的存档。

const SAVE_A := "自检存档A"
const SAVE_B := "自检存档B"

var errors: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame

	SaveManager.delete_save(SAVE_A)
	SaveManager.delete_save(SAVE_B)

	# ---------- 按名存档 + 摘要 ----------
	GameState.current_week = 2
	GameState.current_day = 5
	GameState.current_position = "副班长"
	GameState.snacks = 42.0
	_check(SaveManager.save_game(SAVE_A), "按名存档失败")
	_check(SaveManager.has_save(SAVE_A), "存档文件不存在")
	_check(SaveManager.current_save_name == SAVE_A, "current_save_name 没跟着变")

	var summary := SaveManager.peek_save(SAVE_A)
	_check(int(summary.get("day", 0)) == 5, "摘要里的天数不对：%s" % str(summary.get("day")))
	_check(roundi(float(summary.get("snacks", 0.0))) == 42, "摘要里的零食不对：%s" % str(summary.get("snacks")))
	_check(str(summary.get("position", "")) == "副班长", "摘要里的职位不对：%s" % str(summary.get("position")))
	_check(str(summary.get("name", "")) == SAVE_A, "摘要里没有存档名")

	# ---------- 列表 ----------
	SaveManager.save_game(SAVE_B)
	var names: Array[String] = []
	for item in SaveManager.list_saves():
		names.append(str(item.get("name", "")))
	_check(SAVE_A in names, "列表里找不到 %s" % SAVE_A)
	_check(SAVE_B in names, "列表里找不到 %s" % SAVE_B)

	# ---------- 读档：pending 传参 + 状态还原 ----------
	GameState.current_day = 1
	GameState.current_position = "组长"
	GameState.snacks = 0.0
	SaveManager.begin_load(SAVE_A)
	_check(SaveManager.consume_pending_load() == SAVE_A, "consume_pending_load 没返回待读档名")
	_check(SaveManager.consume_pending_load() == "", "待读档名取走后没清空")

	_check(SaveManager.load_game(SAVE_A), "读档失败")
	_check(GameState.current_day == 5, "读档后天数不对：%s" % str(GameState.current_day))
	_check(GameState.current_position == "副班长", "读档后职位不对：%s" % str(GameState.current_position))
	_check(roundi(GameState.snacks) == 42, "读档后零食不对：%s" % str(GameState.snacks))

	# ---------- 加载页场景 ----------
	var page = load("res://scenes/LoadGame.tscn").instantiate()
	add_child(page)
	await get_tree().process_frame

	var slot_list := page.get_node_or_null("SafeLayout/Card/Body/ListScroll/SlotList") as VBoxContainer
	_check(slot_list != null, "加载页缺少 SlotList")
	if slot_list != null:
		_check(slot_list.get_child_count() == SaveManager.list_saves().size(),
				"列表行数与存档数不一致：%d != %d" % [
					slot_list.get_child_count(), SaveManager.list_saves().size()])
		var row = _find_row(slot_list, SAVE_B)
		_check(row != null, "列表里没有 %s 这一行" % SAVE_B)
		if row != null:
			var name_label := row.get_node("Row/NameLabel") as Label
			var info_label := row.get_node("Row/InfoLabel") as Label
			_check(name_label.text == SAVE_B, "行里的存档名不对：%s" % name_label.text)
			_check(info_label.text.contains("第 2 周") and info_label.text.contains("副班长"),
					"行里的小字缺天数/职位：%s" % info_label.text)

			# 点行里的「删除」应弹出确认层
			var delete_btn := row.get_node("Row/DeleteBtn") as Button
			delete_btn.pressed.emit()
			_check(page.confirm_layer.visible, "点删除没有弹出确认层")
			_check(page.confirm_text.text.contains(SAVE_B), "确认文案里没有存档名")
			page._on_confirm_delete()
			await get_tree().process_frame
			_check(not FileAccess.file_exists(SaveManager.get_save_path(SAVE_B)),
					"确认删除后文件还在")
			_check(_find_row(slot_list, SAVE_B) == null, "删除后列表里还有这一行")

	# 选中 + 选择按钮：第一行默认选中
	var select_btn := page.get_node_or_null("SafeLayout/Card/Body/SelectBtn") as Button
	_check(select_btn != null, "加载页缺少选择按钮")
	if select_btn != null:
		_check(select_btn.text == "选择此存档", "选择按钮文字不对：%s" % select_btn.text)
		_check(select_btn.disabled == (slot_list.get_child_count() == 0), "选择按钮可用状态与列表不符")

	# ---------- 清理 ----------
	SaveManager.delete_save(SAVE_A)
	page.queue_free()

	if errors.is_empty():
		print("=== 多存档自检通过：按名存档 / 摘要 / 列表 / 读档 / 删除确认 / 加载页结构")
		get_tree().quit(0)
	else:
		for e in errors:
			print("=== 失败：%s" % e)
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)


func _find_row(slot_list: VBoxContainer, save_name: String):
	for row in slot_list.get_children():
		if str(row.get("save_name")) == save_name:
			return row
	return null
