extends Node

## 临时：直接摆一场群战并截一张图，用来肉眼核对「多人同时战斗」的界面排版。（跑完可删）
## 跑法：godot --path . tests/shot_battle.tscn

const BATTLE_SCENE := preload("res://scenes/Battle.tscn")


func _ready() -> void:
	var battle = BATTLE_SCENE.instantiate()
	add_child(battle)
	battle.start({
		"title": "全班班干部的围堵",
		"player": {"name": "你", "job": "大班长"},
		"enemies": [
			{"name": "徐小暖", "job": "大班长"},
			{"name": "刘子涵", "job": "副班长"},
			{"name": "吴子轩", "job": "学习委员"},
			{"name": "杨浩然", "job": "纪律委员"},
			{"name": "周欣怡", "job": "体育委员"},
		],
		"enemy_hp": 3.0,
		"flavor": "五个人围成一圈，谁也不打算先让开。你只有一张嘴，得同时说赢所有人。",
		"choice_time_limit": 0.0,
		"max_rounds": 10,
	})

	await get_tree().create_timer(0.8).timeout

	# 手动打一回合，让日志区出现「多人出招」的逐人结算文本
	var core = battle.get_core()
	var info = core.resolve_round("reason", ["pressure", "lure", "reason", "pressure", "lure"])
	for line in core.format_round(info):
		battle._log_line(line)
	battle._refresh_bars()

	await get_tree().create_timer(0.6).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_battle.png")
	print("[shot] saved: ", ProjectSettings.globalize_path("user://shot_battle.png"))
	get_tree().quit(0)
