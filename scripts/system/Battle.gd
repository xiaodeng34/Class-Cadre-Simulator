extends Control

## 立场对决（战斗）的表现层。
## 规则全部在 BattleCore（scripts/system/battle_core.gd）里，这里只负责：
##   1. 把双方立场值 / 回合数 / 战斗日志画出来
##   2. 用 Dialogic 弹出三个出招选项，并给选择加倒计时
##   3. 打完之后结算惩罚 / 奖励并关掉自己
##
## 用法（外部只需要这一个入口）：
##   var battle = BATTLE_SCENE.instantiate()
##   add_child(battle)
##   battle.start({ "player": {"name": "你", "job": "大班长"}, "enemy": {...} })

signal battle_finished(result: Dictionary)

const BATTLE_SCENE_PATH := "res://scenes/Battle.tscn"
## 规则层脚本（不用 class_name，避免全局类缓存没刷新时加载失败）
const BattleCoreScript := preload("res://scripts/system/battle_core.gd")

## 规则层
var core = null
## 出招倒计时（Dialogic 自己没有限时，这里补上）
var _timer: Timer = null
## 这一回合是否还在等玩家出招（防止重复结算 / 结算后又收到旧信号）
var _choice_pending := false
## 是否已经开过一场（防止重复 start）
var _started := false

#region UI 节点
var _title_lbl: Label = null
var _round_lbl: Label = null
var _timer_lbl: Label = null
var _player_name_lbl: Label = null
var _player_hp_bar: ProgressBar = null
var _player_hp_lbl: Label = null
## 对手区：群战时一行一个对手（name_lbl / bar / hp_lbl）
var _top: ColorRect = null
var _enemy_rows_root: Control = null
var _enemy_rows: Array = []
var _log_box: RichTextLabel = null
var _result_panel: PanelContainer = null
var _result_lbl: Label = null
var _close_btn: Button = null
#endregion


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_build_timer()
	Dialogic.Choices.choice_selected.connect(_on_dialogic_choice_selected)
	Dialogic.Choices.question_shown.connect(_on_question_shown)


func _exit_tree() -> void:
	if Dialogic.Choices.choice_selected.is_connected(_on_dialogic_choice_selected):
		Dialogic.Choices.choice_selected.disconnect(_on_dialogic_choice_selected)
	if Dialogic.Choices.question_shown.is_connected(_on_question_shown):
		Dialogic.Choices.question_shown.disconnect(_on_question_shown)
	GameState.battle_active = false


func _process(_delta: float) -> void:
	if _choice_pending and _timer != null and not _timer.is_stopped():
		_timer_lbl.text = "⏳ 出招倒计时 %0.1f 秒" % maxf(0.0, _timer.time_left)


#region 对外入口
################################################################################

## 开始一场对决。config 字段：
##   title            标题（可省）
##   player / enemy   {name, job, skill, hp, max_hp}
##   initial_hp       初始立场值（默认读 data/battle.json）
##   max_rounds       最多几回合
##   choice_time_limit 本场出招限时（秒，0 = 不限时）
func start(config: Dictionary = {}) -> void:
	if _started:
		push_warning("[Battle] 这场对决已经开始了，重复 start 被忽略")
		return
	_started = true

	core = BattleCoreScript.new()
	core.setup(config)
	GameState.battle_active = true

	if config.has("choice_time_limit"):
		core.cfg["choice_time_limit"] = float(config["choice_time_limit"])

	_title_lbl.text = str(config.get("title", "立场对决"))
	_rebuild_enemy_rows()
	_refresh_bars()
	_refresh_round_label()
	_log_line("[color=#ffd479]%s[/color]" % str(config.get("flavor", "你们四目相对，谁也不肯先退。")))
	_log_line("规则：讲道理 克 施压，施压 克 拉拢，拉拢 克 讲道理；打满 %d 回合或一方立场值归零结束"
			% core.max_rounds)

	for side in [core.player]:
		if str(side.get("skill_name", "")) != "":
			_log_line("  · %s（%s）：%s" % [str(side["name"]), str(side["skill_name"]), str(side["skill_desc"])])
	for side in core.enemies:
		if str(side.get("skill_name", "")) != "":
			_log_line("  · %s（%s）：%s" % [str(side["name"]), str(side["skill_name"]), str(side["skill_desc"])])
	if core.is_multi():
		_log_line("  · 你一个人对 %d 个人：每回合他们各自出招，你的一招会同时算到所有人身上" % core.enemies.size())

	_begin_round()


## 给测试 / 外部查询用
func get_core():
	return core


#endregion


#region 回合流程
################################################################################

func _begin_round() -> void:
	if core == null:
		return
	if core.finished:
		_finish()
		return
	_choice_pending = true
	_timer_lbl.text = ""
	_refresh_round_label()
	Dialogic.start(_build_choice_timeline())


## 生成本回合的三选一时间线：只放选项（文字走战斗日志，玩家不用点对话）
func _build_choice_timeline() -> DialogicTimeline:
	var lines := PackedStringArray()
	for s in core.strategies:
		var label := "%s（%s）" % [str(s.get("name", "")), str(s.get("desc", ""))]
		lines.append("- " + _escape_choice(label))
	lines.append("[end_timeline]")

	var timeline := DialogicTimeline.new()
	timeline.from_text("\n".join(lines))
	return timeline


func _escape_choice(raw: String) -> String:
	return raw.replace("\n", " ").replace("|", "\\|").strip_edges()


## Dialogic 把选项摆出来了：开始计时
func _on_question_shown(_info: Dictionary) -> void:
	if not _choice_pending:
		return
	var limit: float = core.get_choice_time_limit()
	if limit <= 0.0:
		return
	# 等 Dialogic 的防误触冷却（默认 0.2 秒）过去再开始计时，避免超时自动出招被吞掉
	await get_tree().create_timer(0.35).timeout
	if not _choice_pending:
		return
	_timer.start(limit)


## 玩家点了一个选项
func _on_dialogic_choice_selected(info: Dictionary) -> void:
	if not _choice_pending or core == null:
		return
	var index := int(info.get("button_index", 0)) - 1
	if index < 0 or index >= core.strategies.size():
		# 不是本战场的选项（可能来自主场景残留的对话），交给主场景处理
		return
	_choice_pending = false
	_timer.stop()
	_timer_lbl.text = ""
	_resolve_round(core.strategy_id(index))


## 倒计时结束：按配置自动出招（没配置就随机）
func _on_timeout() -> void:
	if not _choice_pending or core == null:
		return
	var strategy_id: String = core.pick_timeout_strategy()
	var index: int = core.strategy_index(strategy_id)
	if index < 0:
		return
	_log_line("[color=#ff9a6b]⌛ 限时结束，你来不及出招，被迫「%s」[/color]" % core.strategy_name(strategy_id))
	# 走 Dialogic 自己的选择流程，保证状态机一致
	Dialogic.Choices.select_choice(index + 1)


func _resolve_round(player_strategy: String) -> void:
	var enemy_strategies: Array = core.pick_enemy_strategies()
	var round_info: Dictionary = core.resolve_round(player_strategy, enemy_strategies)
	for line in core.format_round(round_info):
		_log_line(line)
	_refresh_bars()
	_refresh_round_label()

	if core.finished:
		await get_tree().create_timer(0.9).timeout
		_finish()
	else:
		await get_tree().create_timer(0.6).timeout
		_begin_round()


func _finish() -> void:
	if core == null or not core.finished:
		return
	_choice_pending = false
	_timer.stop()
	_timer_lbl.text = ""

	var applied: Dictionary = core.apply_result_effects()
	_log_line("[color=#ffd479]— 对决结束 · %s —[/color]" % core.result_title())
	_log_line("结束原因：%s" % core.end_reason)

	if applied.is_empty():
		_log_line("没有产生数值变化")
	else:
		var parts := []
		for key in applied:
			parts.append("%s %+d" % [_stat_name(str(key)), int(round(applied[key]))])
		_log_line("后果：" + "，".join(parts))

	_show_result(core.result_title(), core.end_reason, applied)
	battle_finished.emit({
		"winner": core.winner,
		"end_reason": core.end_reason,
		"player_hp": float(core.player.get("hp", 0.0)),
		"enemy_hp": float(core.enemy.get("hp", 0.0)),
		"effects": applied,
	})


#endregion


#region UI
################################################################################

func _build_ui() -> void:
	# 背景压暗（不挡鼠标，Dialogic 的选项按钮画在这一层之上）
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	# 顶部信息条（高度按对手人数在 _rebuild_enemy_rows() 里重算）
	_top = ColorRect.new()
	_top.color = Color(0.06, 0.07, 0.10, 0.92)
	_top.anchor_left = 0.0
	_top.anchor_right = 1.0
	_top.anchor_top = 0.0
	_top.anchor_bottom = 0.0
	_top.offset_left = 0.0
	_top.offset_right = 0.0
	_top.offset_top = 0.0
	_top.offset_bottom = 276.0
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top)

	_title_lbl = _make_label(_top, Rect2(40, 12, 1500, 40), 34, Color(1.0, 0.85, 0.47))
	_round_lbl = _make_label(_top, Rect2(40, 58, 520, 34), 26, Color(0.85, 0.88, 0.95))
	_timer_lbl = _make_label(_top, Rect2(560, 58, 900, 34), 26, Color(1.0, 0.62, 0.42))

	_player_name_lbl = _make_label(_top, Rect2(40, 106, 900, 34), 28, Color(0.85, 0.95, 1.0))
	_player_hp_bar = _make_bar(_top, Rect2(40, 146, 700, 26))
	_player_hp_lbl = _make_label(_top, Rect2(760, 140, 240, 34), 28, Color(0.85, 0.95, 1.0))

	# 对手区：每个对手一行，内容在 _rebuild_enemy_rows() 里按人数生成
	_enemy_rows_root = Control.new()
	_enemy_rows_root.name = "EnemyRows"
	_enemy_rows_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_enemy_rows_root.position = Vector2(0, 184)
	_top.add_child(_enemy_rows_root)

	# 底部战斗日志
	var log_bg := ColorRect.new()
	log_bg.color = Color(0.06, 0.07, 0.10, 0.92)
	log_bg.anchor_left = 0.0
	log_bg.anchor_right = 1.0
	log_bg.anchor_top = 1.0
	log_bg.anchor_bottom = 1.0
	log_bg.offset_left = 40.0
	log_bg.offset_right = -40.0
	log_bg.offset_top = -300.0
	log_bg.offset_bottom = -24.0
	log_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(log_bg)

	_log_box = RichTextLabel.new()
	_log_box.bbcode_enabled = true
	_log_box.scroll_following = true
	_log_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_log_box.offset_left = 18.0
	_log_box.offset_top = 12.0
	_log_box.offset_right = -18.0
	_log_box.offset_bottom = -12.0
	_log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_box.add_theme_font_size_override("normal_font_size", 24)
	_log_box.add_theme_color_override("default_color", Color(0.88, 0.9, 0.95))
	log_bg.add_child(_log_box)

	# 结算面板（默认隐藏，打完才出现）
	_result_panel = PanelContainer.new()
	_result_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_panel.visible = false
	_result_panel.anchor_left = 0.5
	_result_panel.anchor_right = 0.5
	_result_panel.anchor_top = 0.5
	_result_panel.anchor_bottom = 0.5
	_result_panel.offset_left = -460.0
	_result_panel.offset_right = 460.0
	_result_panel.offset_top = -200.0
	_result_panel.offset_bottom = 200.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.11, 0.15, 0.98)
	style.border_color = Color(1.0, 0.85, 0.47)
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(28)
	_result_panel.add_theme_stylebox_override("panel", style)
	add_child(_result_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	_result_panel.add_child(box)

	_result_lbl = Label.new()
	_result_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_lbl.add_theme_font_size_override("font_size", 32)
	# 结算面板是深色底，主题里 Label 默认是深灰字，这里必须改成浅色，否则看不清
	_result_lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	_result_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.6))
	_result_lbl.add_theme_constant_override("outline_size", 2)
	_result_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_result_lbl)

	_close_btn = Button.new()
	_close_btn.text = "收场"
	_close_btn.theme_type_variation = &"PrimaryButton"
	_close_btn.add_theme_font_size_override("font_size", 30)
	_close_btn.custom_minimum_size = Vector2(0, 64)
	_close_btn.pressed.connect(_on_close_pressed)
	box.add_child(_close_btn)


func _make_label(parent: Control, rect: Rect2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = rect.position
	label.size = rect.size
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _make_bar(parent: Control, rect: Rect2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.position = rect.position
	bar.size = rect.size
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 6.0
	bar.value = 5.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar


## 按对手人数重建顶部对手行（单挑 1 行，群战 N 行）
func _rebuild_enemy_rows() -> void:
	if _enemy_rows_root == null or core == null:
		return
	for child in _enemy_rows_root.get_children():
		child.queue_free()
	_enemy_rows.clear()

	var count: int = maxi(1, core.enemies.size())
	for i in count:
		var row := Control.new()
		row.name = "EnemyRow%d" % i
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.position = Vector2(0, i * 40)
		_enemy_rows_root.add_child(row)

		var name_lbl := _make_label(row, Rect2(40, 0, 560, 32), 24, Color(1.0, 0.85, 0.85))
		var bar := _make_bar(row, Rect2(620, 4, 700, 22))
		var hp_lbl := _make_label(row, Rect2(1340, 0, 460, 32), 24, Color(1.0, 0.85, 0.85))
		_enemy_rows.append({"name": name_lbl, "bar": bar, "hp": hp_lbl})

	# 顶部信息条按行数变高
	_top.offset_bottom = 184.0 + count * 40.0 + 12.0


func _refresh_bars() -> void:
	if core == null:
		return
	_player_name_lbl.text = "%s · %s%s" % [
		str(core.player.get("name", "你")),
		str(core.player.get("job", "无职位")),
		_skill_suffix(core.player),
	]
	_apply_bar(_player_hp_bar, _player_hp_lbl, core.player)

	# 对手：把每一行对上 enemies 里对应的人
	for i in core.enemies.size():
		if i >= _enemy_rows.size():
			break
		var en: Dictionary = core.enemies[i]
		var row: Dictionary = _enemy_rows[i]
		var name_lbl: Label = row["name"]
		var bar: ProgressBar = row["bar"]
		var hp_lbl: Label = row["hp"]
		var suffix := _skill_suffix(en)
		if float(en.get("hp", 0.0)) <= 0.0:
			suffix += "（已出局）"
		name_lbl.text = "%s · %s%s" % [
			str(en.get("name", "对手")),
			str(en.get("job", "无职位")),
			suffix,
		]
		_apply_bar(bar, hp_lbl, en)
		if float(en.get("hp", 0.0)) <= 0.0:
			name_lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.6))
		else:
			name_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.85))


func _skill_suffix(side: Dictionary) -> String:
	var skill_name := str(side.get("skill_name", ""))
	if skill_name == "":
		return ""
	return "【%s】" % skill_name


func _apply_bar(bar: ProgressBar, lbl: Label, side: Dictionary) -> void:
	var hp := float(side.get("hp", 0.0))
	var max_hp := maxf(1.0, float(side.get("max_hp", 5.0)))
	bar.max_value = max_hp
	bar.value = hp
	lbl.text = "立场 %s / %s" % [_fmt_value(hp), _fmt_value(max_hp)]


## 去掉没意义的小数尾巴：5.0 -> "5"，5.5 -> "5.5"
func _fmt_value(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return str(value)


func _refresh_round_label() -> void:
	if core == null:
		return
	var shown_round: int = mini(core.round_index, core.max_rounds)
	_round_lbl.text = "第 %d / %d 回合" % [shown_round, core.max_rounds]


func _log_line(text: String) -> void:
	if _log_box == null:
		return
	_log_box.append_text(text + "\n")
	print("[Battle] " + text)


func _show_result(title: String, reason: String, applied: Dictionary) -> void:
	var lines := PackedStringArray()
	lines.append(title)
	lines.append("")
	lines.append("结束原因：%s" % reason)
	if applied.is_empty():
		lines.append("没有数值变化")
	else:
		var parts := []
		for key in applied:
			parts.append("%s %+d" % [_stat_name(str(key)), int(round(applied[key]))])
		lines.append("后果：" + "，".join(parts))
	_result_lbl.text = "\n".join(lines)
	_result_panel.show()
	_close_btn.grab_focus()


func _on_close_pressed() -> void:
	GameState.battle_active = false
	# 如果还有 Dialogic 时间线没结束，收掉它，免得关掉战斗后选项还挂在那儿
	if Dialogic.has_method("end_timeline"):
		Dialogic.end_timeline()
	Dialogic.Choices.hide_all_choices()
	queue_free()


## 数值 key 的中文名（和 HUD 一致）
func _stat_name(key: String) -> String:
	var names := {
		"classmate_favor": "好感",
		"grade": "成绩",
		"chinese_teacher": "语文老师",
		"math_teacher": "数学老师",
		"reputation": "声望",
	}
	return str(names.get(key, key))


#endregion


func _build_timer() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)
