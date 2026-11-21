extends Node

## 群战（多人同时战斗）+ 条件触发事件 自检。
## 跑法：godot --headless --path . tests/test_multi_battle.tscn
## 覆盖：
##   1. 语文 / 数学老师的技能与「多人同时战斗」的规则
##   2. 事件里 battle 的三种写法（enemies / enemy_jobs / enemy_job）能补全成对决参数
##   3. 好感过低会触发对应事件，且冷却期内不会重复触发

const CoreScript := preload("res://scripts/system/battle_core.gd")
const BATTLE_SCENE := preload("res://scenes/Battle.tscn")
const MAIN_SCENE := preload("res://scenes/main.tscn")

var _fail := 0
var _pass := 0
var _main = null


func _ready() -> void:
	await get_tree().process_frame

	_test_teacher_side()
	_test_multi_setup()
	_test_multi_round()
	_test_multi_incoming_cap()
	_test_multi_dead_enemy_skipped()
	_test_multi_all_down()
	_test_multi_result_override()
	_test_battle_config_resolution()
	_test_trigger_events()
	await _test_battle_ui_rows()

	print("")
	if _fail == 0:
		print("✅ 群战 / 触发事件自检全部通过（%d 项）" % _pass)
	else:
		print("❌ 群战 / 触发事件自检失败 %d 项 / 通过 %d 项" % [_fail, _pass])

	if _main != null and is_instance_valid(_main):
		_main.free()
	get_tree().quit(0 if _fail == 0 else 1)


#region 用例
################################################################################

func _test_teacher_side() -> void:
	var core = _new_core({})
	# 语文老师不在同学名单里，直接用名字当对手
	var t = _new_core({
		"player": {"name": "你", "job": "平民"},
		"enemies": [{"name": "语文老师", "job": "语文老师"}],
	})
	_check("语文老师按职位拿到技能「师道威严」", str(t.enemies[0]["skill"]) == "authority")
	_check("语文老师开局 12 点（10 + 2）", is_equal_approx(float(t.enemies[0]["hp"]), 12.0))
	_check("语文老师是单挑（不是群战）", not t.is_multi())

	var m = _new_core({
		"player": {"name": "你", "job": "平民"},
		"enemies": [{"name": "数学老师", "job": "数学老师"}],
	})
	_check("数学老师也拿到「师道威严」", str(m.enemies[0]["skill_name"]) == "师道威严")


func _test_multi_setup() -> void:
	var core = _new_multi_core()
	_check("三个对手 = 群战", core.is_multi())
	_check("群战敌我各 3 人（enemies.size）", core.enemies.size() == 3)
	_check("enemy 仍指向第一个对手", str(core.enemy["name"]) == "甲")
	_check("敌方合计上限 9 点（每人 3 点）", is_equal_approx(core.enemy_total_max_hp(), 9.0))


func _test_multi_round() -> void:
	var core = _new_multi_core()
	# 甲出施压（被讲道理克） / 乙出讲道理（打平） / 丙出拉拢（克拉拢）
	var info = core.resolve_round("reason", ["pressure", "reason", "lure"])
	_check("群战结算返回回合信息", not info.is_empty())
	_check("这一回合总共压掉敌方 2 点", is_equal_approx(float(info["enemy_loss"]), 2.0))
	_check("只有一个人压住了玩家 -> 玩家掉 2 点", is_equal_approx(float(info["player_loss"]), 2.0))
	_check("被压住的对手立场 3 -> 1", is_equal_approx(float(core.enemies[0]["hp"]), 1.0))
	_check("打平的对手不掉血", is_equal_approx(float(core.enemies[1]["hp"]), 3.0))
	_check("逐人明细有 3 条", (info["enemies"] as Array).size() == 3)
	_check("明细里记下了每个人出的招",
			str(info["enemies"][2]["strategy_name"]) == "拉拢")

	# 三个对手都克制玩家：第一个 2 点，后面每人 1 点，总计 4 点
	var core2 = _new_multi_core()
	var info2 = core2.resolve_round("reason", ["lure", "lure", "lure"])
	_check("三人同时压制 = 4 点（2 + 1 + 1）", is_equal_approx(float(info2["player_loss"]), 4.0))


func _test_multi_incoming_cap() -> void:
	# 把每回合受伤上限调到 2，确认人数再多也只扣 2 点
	var core = _new_multi_core()
	core.cfg["max_incoming_per_round"] = 2.0
	var info = core.resolve_round("reason", ["lure", "lure", "lure", "lure"])
	_check("受伤按 max_incoming_per_round 封顶", is_equal_approx(float(info["player_loss"]), 2.0))


func _test_multi_dead_enemy_skipped() -> void:
	var core = _new_multi_core()
	core.enemies[0]["hp"] = 0.0
	var info = core.resolve_round("reason", ["", "pressure", "pressure"])
	_check("倒下的对手不出招也不挨打", is_equal_approx(float(core.enemies[0]["hp"]), 0.0))
	_check("剩下两人都被压住 -> 合计 -4 点", is_equal_approx(float(info["enemy_loss"]), 4.0))
	_check("倒下的对手明细标记出局", str(info["enemies"][0]["strategy_name"]) == "—")


func _test_multi_all_down() -> void:
	var core = _new_core({
		"player": {"name": "你", "job": "平民"},
		"enemies": [
			{"name": "甲", "job": "平民", "hp": 2.0, "max_hp": 3.0},
			{"name": "乙", "job": "平民", "hp": 2.0, "max_hp": 3.0},
		],
	})
	var info = core.resolve_round("reason", ["pressure", "pressure"])
	_check("敌方全员归零 = 玩家赢", core.finished and core.winner == "player")
	_check("结束原因是全员归零", str(info["end_reason"]).contains("全员"))


func _test_multi_result_override() -> void:
	GameState.stats["reputation"] = 30.0
	var core = _new_core({
		"player": {"name": "你", "job": "平民"},
		"enemies": [{"name": "语文老师", "job": "语文老师", "hp": 2.0, "max_hp": 12.0}],
		"max_rounds": 1,
		"win_effects": {"reputation": 7.0, "chinese_teacher": 5.0},
	})
	core.resolve_round("reason", ["pressure"])
	var applied = core.apply_result_effects()
	_check("事件可以为这一场单独写 win_effects", is_equal_approx(float(GameState.stats["reputation"]), 37.0))
	_check("单独效果写进了返回值", applied.has("chinese_teacher"))
	GameState.stats["reputation"] = 30.0


func _test_battle_config_resolution() -> void:
	# 直接拿真实事件表里的 battle 块，交给主场景的配置补全逻辑
	_main = MAIN_SCENE.instantiate()
	var events = JSON.parse_string(FileAccess.get_file_as_string("res://data/events.json"))

	var teacher: Dictionary = events["e_teacher_chinese_showdown"]["options"][0]["battle"]
	var cfg1: Dictionary = _main._build_battle_config(teacher)
	_check("语文老师战斗：1 个对手", (cfg1["enemies"] as Array).size() == 1)
	_check("语文老师战斗：对手叫「语文老师」",
			str(cfg1["enemies"][0]["name"]) == "语文老师")

	var cadres: Dictionary = events["e_class_cadres_showdown"]["options"][0]["battle"]
	var cfg2: Dictionary = _main._build_battle_config(cadres)
	_check("班干部群战：5 个对手", (cfg2["enemies"] as Array).size() == 5)
	_check("班干部群战：每个对手都有名字", _all_have_name(cfg2["enemies"]))
	_check("班干部群战：敌方每人 3 点（enemy_hp 生效）",
			is_equal_approx(float(cfg2.get("enemy_hp", 0.0)), 3.0))

	var single: Dictionary = events["e_showdown"]["options"][0]["battle"]
	var cfg3: Dictionary = _main._build_battle_config(single)
	_check("旧的 enemy_job 写法仍然只出 1 个对手", (cfg3["enemies"] as Array).size() == 1)
	_check("旧的 enemy_job 写法补出了真同学名字",
			str(cfg3["enemies"][0].get("name", "")) != ""
			and str(cfg3["enemies"][0].get("name", "")) != "对手")

	_main.free()
	_main = null


func _test_trigger_events() -> void:
	GameState.stats["chinese_teacher"] = 10.0
	GameState.stats["math_teacher"] = 60.0
	GameState.stats["classmate_favor"] = 60.0
	GameState.event_trigger_state.clear()

	var slot := _find_slot("class_am")
	_check("存在 class_am 时段", slot >= 0)
	GameState.current_slot = maxi(slot, 0)
	GameState.current_week = 1
	GameState.current_day = 1

	var ev: Dictionary = EventManager.get_event_for_current_time()
	_check("语文好感过低 -> 触发语文老师事件",
			str(ev.get("title", "")) == "语文老师的最后通牒")
	_check("触发后记下了冷却", GameState.event_trigger_state.has("e_teacher_chinese_showdown"))

	var ev2: Dictionary = EventManager.get_event_for_current_time()
	_check("同一天冷却期内不再重复触发",
			str(ev2.get("title", "")) != "语文老师的最后通牒")

	# 过几天后应该能再触发
	GameState.current_day = 5
	var ev3: Dictionary = EventManager.get_event_for_current_time()
	_check("冷却结束后会再次触发",
			str(ev3.get("title", "")) == "语文老师的最后通牒")

	# 数值恢复后不再触发
	GameState.stats["chinese_teacher"] = 60.0
	GameState.current_day = 10
	var ev4: Dictionary = EventManager.get_event_for_current_time()
	_check("数值恢复后不再触发",
			str(ev4.get("title", "")) != "语文老师的最后通牒")

	# 同学好感过低 -> 全班班干部
	GameState.stats["classmate_favor"] = 5.0
	GameState.event_trigger_state.clear()
	GameState.current_slot = maxi(_find_slot("break"), 0)
	var ev5: Dictionary = EventManager.get_event_for_current_time()
	_check("同学好感过低 -> 触发全班班干部事件",
			str(ev5.get("title", "")) == "全班班干部的围堵")

	GameState.stats["classmate_favor"] = 60.0
	GameState.stats["chinese_teacher"] = 50.0
	GameState.event_trigger_state.clear()


func _test_battle_ui_rows() -> void:
	var battle = BATTLE_SCENE.instantiate()
	add_child(battle)
	battle.start({
		"title": "群战 UI 自检",
		"player": {"name": "你", "job": "大班长"},
		"enemies": [
			{"name": "甲", "job": "平民"},
			{"name": "乙", "job": "平民"},
			{"name": "丙", "job": "平民"},
		],
		"enemy_hp": 3.0,
		"choice_time_limit": 0.0,
		"max_rounds": 3,
	})
	await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout

	var rows: Array = battle.get("_enemy_rows")
	_check("群战 UI 里有 3 行对手", rows.size() == 3)
	var core = battle.get_core()
	_check("每个对手 3 点立场", is_equal_approx(float(core.enemies[0]["hp"]), 3.0))
	var info = core.resolve_round("reason", ["pressure", "lure", "reason"])
	var lines: Array = core.format_round(info)
	_check("群战回合文本能生成", not lines.is_empty())
	_check("群战文本里逐人报出招", _any_line_contains(lines, "甲 出"))

	battle.queue_free()
	GameState.battle_active = false
	await get_tree().process_frame

#endregion


#region 工具
################################################################################

func _new_core(overrides: Dictionary) -> RefCounted:
	var core = CoreScript.new()
	core.setup(overrides)
	return core


func _new_multi_core() -> RefCounted:
	return _new_core({
		"player": {"name": "你", "job": "平民"},
		"enemies": [
			{"name": "甲", "job": "平民"},
			{"name": "乙", "job": "平民"},
			{"name": "丙", "job": "平民"},
		],
		"enemy_hp": 3.0,
	})


func _all_have_name(list: Array) -> bool:
	for item in list:
		if not item is Dictionary or str(item.get("name", "")) == "":
			return false
	return true


func _any_line_contains(lines: Array, needle: String) -> bool:
	for line in lines:
		if str(line).contains(needle):
			return true
	return false


func _find_slot(slot_id: String) -> int:
	for i in EventManager.get_slots_count():
		if EventManager.get_slot_id(i) == slot_id:
			return i
	return -1


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  ✅ ", label)
	else:
		_fail += 1
		print("  ❌ ", label)

#endregion
