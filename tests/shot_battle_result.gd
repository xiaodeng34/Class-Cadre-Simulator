extends Node

## 临时：截一张战斗结算面板的图，核对深色面板上的文字对比度。（跑完可删）
## 跑法：godot --path . tests/shot_battle_result.tscn

func _ready() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child(battle)
	battle.start({})
	await get_tree().create_timer(0.8).timeout
	battle._show_result("胜利", "对方立场值归零", {"classmate_favor": 12, "grade": -4})
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_battle_result.png")
	print("[shot] saved: ", ProjectSettings.globalize_path("user://shot_battle_result.png"))
	get_tree().quit()
