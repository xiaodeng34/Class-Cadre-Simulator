extends Node

## 战斗场景冒烟测试：真的把 Battle.tscn 挂上来，验证
##   1. 三个出招选项能通过 Dialogic 弹出来
##   2. 超时会自动出招（不会卡死等玩家）
##   3. 手动点选项也能正常结算到下一回合
## 跑法：godot --headless --path . tests/test_battle_ui.tscn

const BATTLE_SCENE := preload("res://scenes/Battle.tscn")

var _fail := 0
var _pass := 0
var _battle = null


func _ready() -> void:
	await get_tree().process_frame

	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	_battle.start({
		"title": "冒烟测试",
		"player": {"name": "你", "job": "大班长"},
		"enemy": {"name": "小明", "job": "纪律委员"},
		"choice_time_limit": 1.2,
		"max_rounds": 3,
	})

	# 1. 选项应该弹出来（3 个）
	var shown := await _wait_choices(4.0)
	_check("Dialogic 弹出了 3 个出招选项", shown)
	var core = _battle.get_core()
	if core != null:
		_check("大班长开局 12 点立场", is_equal_approx(float(core.player["hp"]), 12.0))
		_check("战斗期间 battle_active = true", GameState.battle_active)

	# 2. 超时自动出招
	var waited := await _wait_until(func(): return not core.player_choices.is_empty(), 4.0)
	_check("超过限时后自动出了招", waited)

	# 3. 下一回合手动点第一个选项（讲道理）。
	#    先把限时关掉，免得等待期间又被超时自动出招
	core.cfg["choice_time_limit"] = 0.0
	await get_tree().create_timer(1.4).timeout
	Dialogic.Choices.select_choice(1)
	var picked := await _wait_until(func(): return core.player_choices.size() >= 2, 3.0)
	_check("手动选招也能结算", picked)
	_check("记录的出招是「讲道理」", core.player_choices.size() >= 2
			and core.strategy_name(str(core.player_choices[1])) == "讲道理")

	print("")
	if _fail == 0:
		print("✅ 战斗场景冒烟测试通过（%d 项）" % _pass)
	else:
		print("❌ 战斗场景冒烟测试失败 %d 项 / 通过 %d 项" % [_fail, _pass])

	_battle.queue_free()
	GameState.battle_active = false
	await get_tree().process_frame
	get_tree().quit(0 if _fail == 0 else 1)


## 等到 Dialogic 把选项摆出来（有 3 个选项）
func _wait_choices(timeout: float) -> bool:
	return await _wait_until(func():
		return int(Dialogic.Choices.last_question_info.get("choices", []).size()) >= 3, timeout)


func _wait_until(predicate: Callable, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if bool(predicate.call()):
			return true
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	return bool(predicate.call())


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  ✅ ", label)
	else:
		_fail += 1
		print("  ❌ ", label)
