extends Node

## 临时诊断：完整打满 10 回合（靠超时自动出招），看对手每回合有没有出招。
## 跑法：godot --headless --path . tests/test_battle_full.tscn

const BATTLE_SCENE := preload("res://scenes/Battle.tscn")

var _battle = null


func _ready() -> void:
	await get_tree().process_frame
	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	_battle.start({
		"title": "完整对决诊断",
		"player": {"name": "你", "job": "大班长"},
		"enemy": {"name": "小明", "job": "纪律委员"},
		"choice_time_limit": 0.5,
		"max_rounds": 10,
	})

	var core = _battle.get_core()
	var waited := 0.0
	while waited < 60.0:
		if core.finished:
			break
		await get_tree().create_timer(0.2).timeout
		waited += 0.2

	print("")
	print("=== 诊断结果 ===")
	print("finished = ", core.finished)
	print("回合数 = ", core.round_index)
	print("玩家出招 = ", core.player_choices)
	print("对手出招 = ", core.enemy_choices)
	print("玩家立场 = ", core.player["hp"], " / ", core.player["max_hp"])
	print("对手立场 = ", core.enemy["hp"], " / ", core.enemy["max_hp"])
	print("结果 = ", core.winner, " / ", core.end_reason)

	_battle.queue_free()
	GameState.battle_active = false
	await get_tree().process_frame
	get_tree().quit(0)
