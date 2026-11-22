extends Node

## 职位系统自检：职级阶梯（组长 < 委员 < 课代表 < 副班长 < 大班长）、
## 点同学时的称呼（「心理委员，有啥事？」）、班费系统到副班长以上才开放。
## 跑法：godot --headless --path . tests/test_jobs.tscn

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _failed := 0


func _ready() -> void:
	print("=== 职位系统自检开始 ===")
	_test_tiers()
	await _test_main_gate()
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


## 职级阶梯：按策划给的顺序逐级加一
func _test_tiers() -> void:
	var expected := {
		"差生": GameState.JOB_TIER_POOR,
		"平民": GameState.JOB_TIER_COMMON,
		"语文组长": GameState.JOB_TIER_LEADER,
		"数学组长": GameState.JOB_TIER_LEADER,
		"纪律委员": GameState.JOB_TIER_COMMITTEE,
		"心理委员": GameState.JOB_TIER_COMMITTEE,
		"语文课代表": GameState.JOB_TIER_REP,
		"数学课代表": GameState.JOB_TIER_REP,
		"副班长": GameState.JOB_TIER_VICE_MONITOR,
		"大班长": GameState.JOB_TIER_MONITOR,
	}
	for job in expected:
		_check(GameState.get_job_tier(job) == expected[job], "职级换算：%s" % job)

	_check(GameState.JOB_TIER_LEADER < GameState.JOB_TIER_COMMITTEE, "组长低于委员")
	_check(GameState.JOB_TIER_COMMITTEE < GameState.JOB_TIER_REP, "委员低于课代表")
	_check(GameState.JOB_TIER_REP < GameState.JOB_TIER_VICE_MONITOR, "课代表低于副班长")
	_check(GameState.JOB_TIER_VICE_MONITOR < GameState.JOB_TIER_MONITOR, "副班长低于大班长")

	# 称呼跟着职位走
	GameState.current_position = "心理委员"
	_check(GameState.get_address_title() == "心理委员", "有官职时用职位称呼")
	GameState.current_position = "语文组长"
	_check(GameState.can_use_finance(), "组长能进金融玩法")
	GameState.current_position = "平民"
	_check(GameState.get_address_title() == "同学", "平民被叫「同学」")
	_check(not GameState.can_use_finance(), "平民不能管班费")
	GameState.current_position = "副班长"
	_check(GameState.can_use_finance(), "副班长能管班费")
	GameState.current_position = "大班长"
	_check(GameState.can_use_finance(), "大班长能管班费")


## 主界面：金融按钮按职位开关；点同学的称呼；职位不够时点资本家不弹面板
func _test_main_gate() -> void:
	var main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame

	var finance_btn: Button = main.get_node("BottomContainer/BottomBar/FinanceBtn")
	GameState.met_capitalist = true

	GameState.current_position = "组长"
	main._refresh_hud()
	_check(not finance_btn.disabled, "组长时「金融」按钮可用")

	GameState.current_position = "副班长"
	main._refresh_hud()
	_check(not finance_btn.disabled, "副班长时「金融」按钮可用")

	# 点同学：称呼用玩家当前职位
	GameState.current_position = "心理委员"
	main._in_event = false
	main._on_npc_interaction({"name": "王小明"})
	_check(main.tips_label.text == "心理委员，有啥事？", "点同学显示「心理委员，有啥事？」")

	GameState.current_position = "平民"
	main._on_npc_interaction({"name": "王小明"})
	_check(main.tips_label.text == "同学，有啥事？", "平民点同学显示「同学，有啥事？」")

	# 职位不够时点资本家：不开面板，只给一句提示
	GameState.current_position = "平民"
	main._on_capitalist_interaction({})
	await get_tree().process_frame
	_check(main._capitalist == null, "平民点资本家不打开面板")
	_check("组长" in main.tips_label.text, "平民点资本家提示需要组长以上")

	main.queue_free()
