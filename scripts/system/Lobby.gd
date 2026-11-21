extends Node2D

## 大厅（教室）：负责把 GameState.npcs 里的同学摆到教室里、让他们晃来晃去，
## 并在玩家点到某个人时把「点了谁」抛给外部（主场景 Main.gd）。
## 这里只管表现，不碰游戏数据结算。

signal request_npc_interaction(npc_data: Dictionary)

## 场上最多同时出现几个人
const MAX_NPCS = 3
## 出生/晃悠的横向范围（屏幕坐标，1920 宽）
const WALK_MIN_X := 100.0
const WALK_MAX_X := 1800.0
## 脚底站的位置范围（Y 越大越靠前）
const WALK_MIN_Y := 750.0
const WALK_MAX_Y := 800.0
## 走到屏幕外就算离场
const OFFSCREEN_X := 300.0
## 设计分辨率宽度（project.godot 里是 1920x1080 + canvas_items 拉伸）
const SCREEN_WIDTH := 1920.0

## 各时段用哪张背景图（key 是 data/timeslots.json 里的时段 id）。
## 上午到课间用白天教室；下午课到放学换成另一张教室（classroom2）；晚上是卧室。
const BACKGROUNDS := {
	"morning": "res://assets/room/classroom.png",
	"early_read": "res://assets/room/classroom.png",
	"class_am": "res://assets/room/classroom.png",
	"break": "res://assets/room/classroom.png",
	"class_pm": "res://assets/room/classroom2.png",
	"after_school": "res://assets/room/classroom2.png",
	"evening": "res://assets/room/bedroom.png",
}

## 只有这个时段（课间）才让同学待在教室里；上课/早读/放学/晚上都清空
const STUDENTS_SLOT_ID := "break"

@onready var npc_container: Node2D = $NPCContainer
@onready var background: Sprite2D = $Background

## 已加载过的背景贴图缓存（路径 -> Texture2D），避免每次切时段都重新读盘
var _bg_cache := {}

var active_npcs: Array = []    # 场上的人
var waiting_ids: Array = []    # 还没出场的人
## 当前时段允不允许教室里有人（只有课间为 true）。false 时 wander 回调也不再补人
var _students_enabled := false
## 事件对话进行中把它置 false：这时候的点击归对话框（推进剧情）用，不算「点了同学」
var interaction_enabled := true


func _ready() -> void:
	# 兜底：正常情况名单由 CharacterManager 载入人物池时生成好（早于主场景 _ready）；
	# 这里只在单独跑大厅场景、名单还空着时补一份
	if GameState.npcs.is_empty():
		CharacterManager.generate_class_npcs(CharacterManager.NPC_COUNT)
	refresh_background()
	refresh_for_current_slot()


## 按当前时段的 id 换背景图。主场景在开局、读档、推进时段后都要调它。
## 找不到对应图片（时段 id 没配、文件不存在）时保持原图不动，不报错。
func refresh_background() -> void:
	var slot_id := EventManager.get_slot_id(GameState.current_slot)
	var path: String = BACKGROUNDS.get(slot_id, "")
	if path.is_empty():
		return
	var tex: Texture2D = _load_bg_texture(path)
	if tex != null and background.texture != tex:
		background.texture = tex


## 优先走正常资源加载；还没被编辑器 import 过（没有 .import）时直接读 png 兜底，
## 免得新加的图必须先打开一次编辑器才能在游戏里显示。
func _load_bg_texture(path: String) -> Texture2D:
	if _bg_cache.has(path):
		return _bg_cache[path]

	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	if tex != null:
		_bg_cache[path] = tex
	return tex


## 按当前时段决定教室里有没有人：只有课间才生成同学，其他时段全部清空。
## 主场景在开局、读档、推进时段后都要调它（和 refresh_background 一起）。
func refresh_for_current_slot() -> void:
	var slot_id := EventManager.get_slot_id(GameState.current_slot)
	if slot_id == STUDENTS_SLOT_ID:
		if not _students_enabled:
			_students_enabled = true
			repopulate()
	else:
		clear_npcs()
		_students_enabled = false


## 清空教室里所有同学（上课/早读/放学/晚上用）
func clear_npcs() -> void:
	for child in npc_container.get_children():
		npc_container.remove_child(child)
		child.queue_free()
	active_npcs.clear()
	waiting_ids.clear()


## 按当前 GameState.npcs 重建场上的人。
## 读档后要调它：存档里的同学名单可能和开局随机出来的那批不一样。
func repopulate() -> void:
	clear_npcs()
	_students_enabled = true
	waiting_ids = GameState.npcs.keys()
	waiting_ids.shuffle()

	for i in range(min(MAX_NPCS, waiting_ids.size())):
		spawn_npc(true)


func spawn_npc(is_init: bool) -> void:
	# 不是课间就不往教室里放人（wander 回调可能在切时段后还会触发一次）
	if not _students_enabled:
		return
	if waiting_ids.is_empty():
		return

	var npc_id: String = waiting_ids.pop_back()
	var npc_data: Dictionary = GameState.npcs[npc_id]

	# 容器：节点的位置就是「脚底」，方便 y_sort 和点击判定
	var npc_node := Node2D.new()
	npc_node.name = "NPC_" + str(npc_data["name"])
	npc_container.add_child(npc_node)

	var visual_node := Node2D.new()
	npc_node.add_child(visual_node)

	# 立绘
	var sprite := Sprite2D.new()
	if ResourceLoader.exists(npc_data["portrait"]):
		sprite.texture = load(npc_data["portrait"])
	sprite.scale = Vector2(0.2, 0.2)
	visual_node.add_child(sprite)

	# 名字
	var name_label := Label.new()
	name_label.text = npc_data["name"]
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.position = Vector2(-40, 180)
	name_label.size = Vector2(80, 20)
	name_label.add_theme_color_override("font_color", Color.BLACK)
	name_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 1))
	name_label.add_theme_constant_override("outline_size", 4)
	visual_node.add_child(name_label)

	# 职位（名单里带 job / job_tier / job_level，见 data/positions.json）
	var job_text := str(npc_data.get("job", ""))
	if job_text != "":
		var job_label := Label.new()
		job_label.text = job_text
		job_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		job_label.position = Vector2(-60, 200)
		job_label.size = Vector2(120, 18)
		job_label.add_theme_font_size_override("font_size", 14)
		job_label.add_theme_color_override("font_color", Color(0.35, 0.35, 0.35))
		job_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 1))
		job_label.add_theme_constant_override("outline_size", 4)
		visual_node.add_child(job_label)

	npc_node.set_meta("npc_data", npc_data)
	npc_node.set_meta("sprite", sprite)
	active_npcs.append(npc_node)

	var target_y := randf_range(WALK_MIN_Y, WALK_MAX_Y)
	if is_init:
		npc_node.position = Vector2(randf_range(WALK_MIN_X, WALK_MAX_X), target_y)
	else:
		# 从屏幕外走入
		var start_x := -OFFSCREEN_X if randf() > 0.5 else SCREEN_WIDTH + OFFSCREEN_X
		npc_node.position = Vector2(start_x, target_y)

	start_jumping(visual_node)
	start_npc_wander(npc_node)


## 原地小跳，纯表现
func start_jumping(visual_node: Node2D) -> void:
	# tween 建在 visual_node 上：节点被释放时 tween 跟着一起销毁，不会去动野指针
	var tween := visual_node.create_tween().set_loops()
	tween.tween_property(visual_node, "position:y", -15.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(visual_node, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_interval(randf_range(0.2, 0.5))


## 纯 Tween 版本的漫步（安全且绝对不会报错）
func start_npc_wander(npc_node: Node2D) -> void:
	if not is_instance_valid(npc_node):
		return

	var tween := npc_node.create_tween()

	# 停顿
	tween.tween_interval(randf_range(2.0, 4.0))

	# 决定去向
	var is_leaving := randf() < 0.25  # 25% 概率离场
	var target_pos: Vector2
	if is_leaving:
		var leave_x := -OFFSCREEN_X if randf() > 0.5 else SCREEN_WIDTH + OFFSCREEN_X
		target_pos = Vector2(leave_x, randf_range(WALK_MIN_Y, WALK_MAX_Y))
	else:
		target_pos = Vector2(randf_range(WALK_MIN_X, WALK_MAX_X), randf_range(WALK_MIN_Y, WALK_MAX_Y))

	var duration := npc_node.position.distance_to(target_pos) / 100.0
	if duration < 0.5:
		duration = 0.5

	# 移动动画
	tween.tween_property(npc_node, "position", target_pos, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# 移动结束后的回调
	tween.tween_callback(func():
		if not is_instance_valid(npc_node):
			return
		if is_leaving:
			active_npcs.erase(npc_node)
			npc_node.queue_free()
			spawn_npc(false)  # 叫人进来
		else:
			start_npc_wander(npc_node)  # 继续逛
	)


## 鼠标点击判定。
## 这里用 _input 而不是 _unhandled_input：Dialogic 的「全屏点击推进对话」接收器
## 挂在更高的 CanvasLayer 上，空闲时也会先把点击吃掉，_unhandled_input 根本收不到。
## 代价是事件对话进行中也会收到点击 —— 所以用 interaction_enabled 挡住。
func _input(event: InputEvent) -> void:
	if not interaction_enabled:
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return

	# 从后往前找：人叠在一起时点最靠前的那个
	# 用事件自己的坐标换算世界坐标（比 get_global_mouse_position() 更准：
	# 合成/重放出来的点击事件也能正确命中）
	var mouse_pos: Vector2 = get_canvas_transform().affine_inverse() * event.position
	for i in range(active_npcs.size() - 1, -1, -1):
		var npc_node: Node2D = active_npcs[i]
		if not is_instance_valid(npc_node):
			continue
		var sprite: Sprite2D = npc_node.get_meta("sprite", null)
		if sprite == null or sprite.texture == null:
			continue
		# 贴图是有缩放的，所以要在 sprite 自己的局部坐标里判断
		if sprite.get_rect().has_point(sprite.to_local(mouse_pos)):
			var npc_data: Dictionary = npc_node.get_meta("npc_data")
			print("Lobby: 点击了 ", npc_data["name"])
			request_npc_interaction.emit(npc_data)
			return
