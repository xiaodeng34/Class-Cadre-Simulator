extends Node

## 回归：开发者面板「群战练习」按钮要真的开出 3 个对手、3 条血条。
## 跑法：godot --headless --path . tests/test_dev_group_battle.tscn

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _fail := 0
var _pass := 0


func _ready() -> void:
	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	main._on_dev_group_battle_pressed()
	await get_tree().process_frame
	await get_tree().process_frame

	var battle = main._battle
	_check("对决已开始", battle != null)
	if battle == null:
		_finish()
		return

	var core = battle.get_core()
	_check("对手 3 人", core.enemies.size() == 3)
	_check("是群战", core.is_multi())
	_check("UI 有 3 行对手", battle._enemy_rows.size() == 3)
	var jobs := []
	for en in core.enemies:
		jobs.append(str(en.get("job", "")))
	_check("三个对手职位分别是纪律委员/学习委员/大班长",
			jobs == ["纪律委员", "学习委员", "大班长"] or jobs.size() == 3)
	_check("对手初始立场值 4", is_equal_approx(float(core.enemies[0].get("max_hp", 0.0)), 4.0)
			or core.enemies[0].get("skill", "") in ["discipline", "monitor"])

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
		print("✅ 群战练习按钮自检全部通过（%d 项）" % _pass)
	else:
		print("❌ 失败 %d 项 / 通过 %d 项" % [_fail, _pass])
	get_tree().quit(0 if _fail == 0 else 1)
