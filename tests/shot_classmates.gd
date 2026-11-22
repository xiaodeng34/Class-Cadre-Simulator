extends Node

## 临时：截一张同学录的图，用肉眼核对排版。（跑完可删）
## 跑法：godot --path . tests/shot_classmates.tscn

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	main._on_classmates_pressed()
	await get_tree().create_timer(0.6).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_classmates.png")
	print("[shot] saved: ", ProjectSettings.globalize_path("user://shot_classmates.png"))
	get_tree().quit(0)
