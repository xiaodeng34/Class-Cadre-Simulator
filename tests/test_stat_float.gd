extends Node

## 数值飘字自检（跑完可删）：
## 1. EventManager.execute_option 结算 effects 时会发出 stat_changed
## 2. 飘字脚本能生成「同学好感 +15」这样的文本，且增减用不同颜色
## 3. 动画播完后节点自动释放，不会越积越多
## 跑法：godot --headless --path . tests/test_stat_float.tscn

const FLOAT_SCRIPT := preload("res://scripts/ui/stat_float.gd")
const COLOR_GAIN := Color(0.18, 0.85, 0.32)
const COLOR_LOSS := Color(0.95, 0.25, 0.25)

var _fail := 0
var _pass := 0

var _received: Array = []
var _layer: Control


func _ready() -> void:
	await get_tree().process_frame

	_layer = Control.new()
	_layer.size = get_viewport().get_visible_rect().size
	add_child(_layer)

	_test_signal()
	_test_spawn()
	await _test_auto_free()

	print("---- 数值飘字自检：通过 %d / 失败 %d ----" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		printerr("❌ ", what)


func _test_signal() -> void:
	EventManager.stat_changed.connect(func(key: String, delta: float) -> void:
		_received.append([key, delta])
	)
	var before: float = float(GameState.stats["classmate_favor"])
	EventManager.execute_option({"effects": {"classmate_favor": 15.0, "grade": -4.0}})

	_check(_received.size() == 2, "两个数值变化应各发一次 stat_changed，实际 %d" % _received.size())
	_check(_received.size() > 0 and _received[0][0] == "classmate_favor" and is_equal_approx(_received[0][1], 15.0),
			"好感变化应发出 +15，实际 %s" % str(_received))
	_check(_received.size() > 1 and _received[1][0] == "grade" and is_equal_approx(_received[1][1], -4.0),
			"成绩变化应发出 -4，实际 %s" % str(_received))
	_check(is_equal_approx(float(GameState.stats["classmate_favor"]), before + 15.0),
			"好感数值应真的加上 15")

	# 未知数值 key 不能发信号，也不能崩
	var count_before := _received.size()
	EventManager.execute_option({"effects": {"not_a_stat": 3.0}})
	_check(_received.size() == count_before, "未知数值 key 不应发 stat_changed")
	_check(not GameState.stats.has("not_a_stat"), "未知数值 key 不应写入 stats")


func _test_spawn() -> void:
	var gain := FLOAT_SCRIPT.spawn(_layer, "同学好感", 15.0, Vector2(400, 300))
	_check(gain.text == "同学好感 +15", "增加时的飘字文本不对：%s" % gain.text)
	_check(gain.get_theme_color("font_color") == COLOR_GAIN, "增加应为绿色")

	var loss := FLOAT_SCRIPT.spawn(_layer, "成绩", -4.0, Vector2(400, 360))
	_check(loss.text == "成绩 -4", "减少时的飘字文本不对：%s" % loss.text)
	_check(loss.get_theme_color("font_color") == COLOR_LOSS, "减少应为红色")
	_check(loss.mouse_filter == Control.MOUSE_FILTER_IGNORE, "飘字不能挡住鼠标点击")


func _test_auto_free() -> void:
	var label := FLOAT_SCRIPT.spawn(_layer, "声望", 2.0, Vector2(500, 400))
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(label) and Time.get_ticks_msec() - t0 < 4000:
		await get_tree().process_frame
	_check(not is_instance_valid(label), "飘字动画播完后应自动释放")
