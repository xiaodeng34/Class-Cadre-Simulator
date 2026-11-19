extends Node

## 立场对决规则自检：直接跑 BattleCore，不依赖 UI / Dialogic。
## 跑法：godot --headless --path . --script tests/test_battle.gd

const CoreScript := preload("res://scripts/system/battle_core.gd")

var _fail := 0
var _pass := 0


func _ready() -> void:
	_test_config()
	_test_initial_hp()
	_test_rps_damage()
	_test_draw()
	_test_discipline_skill()
	_test_study_skill()
	_test_leader_skill()
	_test_death_stops()
	_test_round_cap()
	_test_effects()
	_test_positions()

	print("")
	if _fail == 0:
		print("✅ 立场对决自检全部通过（%d 项）" % _pass)
	else:
		print("❌ 立场对决自检失败 %d 项 / 通过 %d 项" % [_fail, _pass])
	get_tree().quit(0 if _fail == 0 else 1)


#region 测试用例
################################################################################

func _test_config() -> void:
	var core = _new_core()
	_check("配置里读到 3 个策略", core.strategies.size() == 3)
	_check("讲道理克施压", core.beats("reason", "pressure"))
	_check("施压克拉拢", core.beats("pressure", "lure"))
	_check("拉拢克讲道理", core.beats("lure", "reason"))


func _test_initial_hp() -> void:
	var core = _new_core({"player": {"job": "平民"}, "enemy": {"job": "平民"}})
	_check("普通同学初始 5 点", is_equal_approx(float(core.player["hp"]), 5.0))

	var monitor = _new_core({"player": {"job": "大班长"}})
	_check("大班长初始 6 点", is_equal_approx(float(monitor.player["hp"]), 6.0))
	_check("大班长上限 6 点", is_equal_approx(float(monitor.player["max_hp"]), 6.0))


func _test_rps_damage() -> void:
	var core = _new_core()
	var info = core.resolve_round("reason", "pressure")
	_check("讲道理赢施压", str(info["outcome"]) == "win")
	_check("克制胜利扣对方 2 点", is_equal_approx(float(info["enemy_loss"]), 2.0))
	_check("胜方不掉血", is_equal_approx(float(info["player_loss"]), 0.0))
	_check("对方剩 3 点", is_equal_approx(float(info["enemy_hp"]), 3.0))


func _test_draw() -> void:
	var core = _new_core()
	var info = core.resolve_round("pressure", "pressure")
	_check("同招打平", bool(info["draw"]))
	_check("平局双方不掉血", is_equal_approx(float(info["player_loss"]), 0.0)
			and is_equal_approx(float(info["enemy_loss"]), 0.0))


func _test_discipline_skill() -> void:
	# 纪律委员出施压并获胜：2 点基础 + 1 点技能
	var core = _new_core({"player": {"job": "纪律委员"}})
	var info = core.resolve_round("pressure", "lure")
	_check("纪律委员施压获胜扣 3 点", is_equal_approx(float(info["enemy_loss"]), 3.0))

	# 纪律委员出施压打平：额外扣对方 1 点
	var core2 = _new_core({"player": {"job": "纪律委员"}, "enemy": {"job": "平民"}})
	var info2 = core2.resolve_round("pressure", "pressure")
	_check("纪律委员施压平局也扣对方 1 点", is_equal_approx(float(info2["enemy_loss"]), 1.0))
	_check("该次平局自己不掉血", is_equal_approx(float(info2["player_loss"]), 0.0))


func _test_study_skill() -> void:
	# 拉拢本来克讲道理；学习委员出讲道理时最多打平
	var core = _new_core({"player": {"job": "学习委员"}})
	var info = core.resolve_round("reason", "lure")
	_check("学习委员讲道理不被拉拢克制", bool(info["draw"]))
	_check("该次不打掉学习委员的血", is_equal_approx(float(info["player_loss"]), 0.0))

	# 普通同学照常被拉拢克制
	var normal = _new_core({"player": {"job": "平民"}})
	var info2 = normal.resolve_round("reason", "lure")
	_check("普通同学讲道理会被拉拢克制", str(info2["outcome"]) == "lose")


func _test_leader_skill() -> void:
	# 组长出拉拢被施压克制：先扣 2 点（5→3），再回复 0.5（3→3.5）
	var core = _new_core({"player": {"job": "组长"}})
	var info = core.resolve_round("lure", "pressure")
	_check("组长拉拢被压制后回血 0.5", is_equal_approx(float(info["player_hp"]), 3.5))

	# 满血时回血不超过上限
	var core2 = _new_core({"player": {"job": "组长"}})
	var info2 = core2.resolve_round("lure", "reason")
	_check("组长满血回血不超上限", is_equal_approx(float(info2["player_hp"]), 5.0))


func _test_death_stops() -> void:
	var core = _new_core({"enemy": {"hp": 2.0, "max_hp": 5.0}})
	core.resolve_round("reason", "pressure")
	_check("对方归零立刻结束", core.finished)
	_check("归零后胜者是玩家", core.winner == "player")
	_check("归零后不再接招", core.resolve_round("reason", "reason").is_empty())

	# 自己归零同理
	var core2 = _new_core({"player": {"hp": 1.0}})
	core2.resolve_round("lure", "pressure")
	_check("自己归零立刻结束", core2.finished)
	_check("自己归零胜者是对手", core2.winner == "enemy")


func _test_round_cap() -> void:
	var core = _new_core()
	core.resolve_round("pressure", "pressure")
	core.resolve_round("pressure", "pressure")
	_check("两回合后还没结束", not core.finished)
	core.resolve_round("pressure", "pressure")
	_check("打满 3 回合结束", core.finished)
	_check("打满回合比血量 -> 平局", core.winner == "draw")
	_check("最多 3 回合", core.max_rounds == 3)


func _test_effects() -> void:
	GameState.stats["reputation"] = 30.0
	GameState.stats["classmate_favor"] = 60.0
	var core = _new_core({"enemy": {"hp": 2.0, "max_hp": 5.0}})
	core.resolve_round("reason", "pressure")
	var applied = core.apply_result_effects()
	_check("胜利后声望 +3", is_equal_approx(float(GameState.stats["reputation"]), 33.0))
	_check("胜利后好感 +2", is_equal_approx(float(GameState.stats["classmate_favor"]), 62.0))
	_check("返回了实际改动", applied.has("reputation"))
	# 还原，别影响后面
	GameState.stats["reputation"] = 30.0
	GameState.stats["classmate_favor"] = 60.0


func _test_positions() -> void:
	var text := FileAccess.get_file_as_string("res://data/positions.json")
	var data = JSON.parse_string(text)
	var total := 0
	var has_study := false
	for job in data["positions"]:
		total += int(job.get("count", 0))
		if str(job.get("name", "")) == "学习委员":
			has_study = true
			_check("学习委员名额 1 人", int(job.get("count", 0)) == 1)
			_check("学习委员等级 3", int(job.get("level", -1)) == 3)
	_check("职位表里有学习委员", has_study)
	_check("职位名额总和 = 40", total == 40)

#endregion


#region 工具
################################################################################

func _new_core(overrides: Dictionary = {}) -> RefCounted:
	var core = CoreScript.new()
	var config := {
		"player": {"name": "你", "job": "平民"},
		"enemy": {"name": "对手", "job": "平民"},
	}
	config.merge(overrides, true)
	if overrides.has("player"):
		config["player"] = overrides["player"]
	if overrides.has("enemy"):
		config["enemy"] = overrides["enemy"]
	core.setup(config)
	return core


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  ✅ ", label)
	else:
		_fail += 1
		print("  ❌ ", label)

#endregion
