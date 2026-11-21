extends Node

## 临时：套主题后截一张主界面图，用来肉眼核对配色/圆角/按钮。（跑完可删）
## 跑法：godot --path . tests/shot_theme.tscn

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	# 等 Dialogic 把事件框摆出来
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_theme.png")
	print("[shot] saved: ", ProjectSettings.globalize_path("user://shot_theme.png"))
	get_tree().quit(0)
