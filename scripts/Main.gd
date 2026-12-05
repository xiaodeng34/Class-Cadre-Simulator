extends Control

## 主场景控制器。
## 职责：从 EventManager（JSON 数据）取出当前时段事件 -> 生成一份临时 Dialogic 时间线（仅作表现层）
## -> 玩家选完选项后，把结果交回 EventManager 结算 -> 推进时间 -> 进入下一个时段。
## 设计红线（见 VibeKnow 卷 01）：业务逻辑只在 JSON + EventManager 里，Dialogic 只负责把文字显示出来。

const TIP_NO_EVENT := "今天没有安排"
const TIP_SLOT_DONE := "本时段结束"
const HINT_NEXT_SLOT := "点击下方「跳过空余时间」进入下一时段"
## 启动时读哪个存档由主界面决定（多存档）。这里只负责把主界面选好的档读进来。
const BATTLE_SCENE := preload("res://scenes/Battle.tscn")
## 数值飘字：「同学好感 +15」这种上飘提示
const STAT_FLOAT_SCRIPT := preload("res://scripts/ui/stat_float.gd")
## 个人主页（覆盖层，节点全在 scenes/Profile.tscn 里）
const PROFILE_SCENE := preload("res://scenes/Profile.tscn")
## 同学录（覆盖层，节点全在 scenes/Classmates.tscn 里）
const CLASSMATES_SCENE := preload("res://scenes/Classmates.tscn")
## 资本家面板：点大厅里的资本家弹出，交互一次解锁「金融」按钮
const CAPITALIST_SCENE := preload("res://scenes/Capitalist.tscn")
## 金融面板：班费 / 零食余额 + 近三天流水
const FINANCE_SCENE := preload("res://scenes/Finance.tscn")
## 暂停菜单（ESC 打开，打开时整局暂停）
const PAUSE_SCENE := preload("res://scenes/PauseMenu.tscn")
## 数值 key -> 飘字里显示的中文名
const STAT_DISPLAY_NAMES := {
	"classmate_favor": "同学好感",
	"grade": "成绩",
	"chinese_teacher": "语文老师",
	"math_teacher": "数学老师",
	"reputation": "声望",
	"level": "等级",
}

@onready var time_label: Label = $HUDContainer/HUD/TimeLabel
@onready var stats_label: Label = $HUDContainer/HUD/StatsLabel
@onready var day_progress: ProgressBar = $HUDContainer/HUD/DayProgress
@onready var tips_label: Label = $Tips
@onready var slot_tip_label: Label = $Tips/SlotTip
@onready var next_btn: Button = $BottomContainer/BottomBar/NextBtn
## 「跳过空余时间」旁边的「个人主页」按钮
@onready var profile_btn: Button = $BottomContainer/BottomBar/ProfileBtn
## 「个人主页」旁边的「同学录」按钮
@onready var classmates_btn: Button = $BottomContainer/BottomBar/ClassmatesBtn
## 「同学录」旁边的「金融」按钮：和资本家交互过一次才解锁
@onready var finance_btn: Button = $BottomContainer/BottomBar/FinanceBtn
## 「金融」旁边的「对决」按钮：点开往上的小菜单（练习对决 / 群战练习）
@onready var battle_btn: Button = $BottomContainer/BottomBar/BattleBtn
## 对决按钮上方展开的菜单（默认收起）
@onready var battle_menu: PanelContainer = $BattleMenu
@onready var practice_battle_btn: Button = $BattleMenu/List/PracticeBtn
@onready var group_battle_btn: Button = $BattleMenu/List/GroupBtn
## 大厅（教室）场景实例，负责把同学摆到教室里
@onready var lobby: Node2D = $Lobby
## HUD 左上角的「菜单」按钮：点它也能打开暂停菜单
@onready var menu_btn: Button = $HUDContainer/HUD/Button

## 当前事件的选项数组（来自 events.json 的 options）
var _options: Array = []
## 玩家选中的选项下标；-1 表示尚未选择
var _chosen_index: int = -1
## 是否正在事件对话中（防止重复结算 / 重复推进时间）
var _in_event := false
## 当前的战斗覆盖层（null = 没在战斗）
var _battle: Control = null
## 这场对决是不是「时段开始时 Buff 排队」的：打完后还要继续播本时段的事件
var _battle_after_event := false
## 飘字用的全屏层（代码创建，铺满屏幕，不挡点击）
var _float_layer: Control = null
## 当前打开的个人主页（null = 没开）
var _profile: Control = null
## 当前打开的同学录（null = 没开）。场景根是 CanvasLayer，所以类型写成 Node
var _classmates: Node = null
## 当前打开的资本家面板 / 金融面板（scene 根都是 CanvasLayer）
var _capitalist: Node = null
var _finance: Node = null
## 当前打开的暂停菜单（null = 没暂停）
var _pause_menu: Node = null


func _ready() -> void:
	next_btn.pressed.connect(_on_next_pressed)
	profile_btn.pressed.connect(_on_profile_pressed)
	classmates_btn.pressed.connect(_on_classmates_pressed)
	finance_btn.pressed.connect(_on_finance_pressed)
	battle_btn.pressed.connect(_on_battle_menu_pressed)
	menu_btn.pressed.connect(open_pause_menu)
	practice_battle_btn.pressed.connect(_on_practice_battle_pressed)
	group_battle_btn.pressed.connect(_on_group_battle_pressed)
	# 对决菜单默认收起
	battle_menu.hide()
	_create_stat_float_layer()
	# 选项结算后数值有变化 -> 屏幕上飘出「同学好感 +15」
	EventManager.stat_changed.connect(_on_stat_changed)
	# Dialogic 的选择子系统：玩家点下选项时告诉我们点的是第几个按钮
	Dialogic.Choices.choice_selected.connect(_on_choice_selected)
	# 时间线结束（含 [end_timeline]）时推进游戏时间
	Dialogic.timeline_ended.connect(_on_timeline_ended)
	# 大厅里点了某个同学
	lobby.request_npc_interaction.connect(_on_npc_interaction)
	# 大厅里点了资本家：打开金融玩法面板，并解锁「金融」按钮
	lobby.request_capitalist_interaction.connect(_on_capitalist_interaction)

	# 读档：主界面点「选择此存档」时把档名交给了 SaveManager，这里取走并真正读档。
	# 直接跑 main.tscn（调试/自检）时没有 pending，就沿用当前存档，没有当前存档则到后面自动新建。
	var pending_save := SaveManager.consume_pending_load()
	if pending_save != "":
		if SaveManager.load_game(pending_save):
			print("[Main] 已读取存档「%s」" % pending_save)
			# 存档里的同学名单可能和开局随机的那批不同，要让大厅按读到的名单重摆
			lobby.repopulate()
		else:
			push_warning("[Main] 存档「%s」读取失败，从开局重来" % pending_save)

	# 老存档里的同学没有单人好感：按存档当时的数值补齐，再把平均值同步到 HUD
	GameState.ensure_npc_favors()
	# 金融玩法：老存档没有班费 / 零食流水，这里补一份开局记录
	GameState.ensure_finance()

	_refresh_hud()
	# 按当前时段换大厅背景（早上/下午教室、晚上卧室）
	lobby.refresh_background()
	# 只有课间教室里才有同学，其他时段清空
	lobby.refresh_for_current_slot()
	# 先存一份，保证「开始时」也有档可读
	SaveManager.save_game()
	_play_current_event()


#region 主流程
################################################################################

## 取出当前时段的事件并交给 Dialogic 播放；没有排期就显示提示
func _play_current_event() -> void:
	var event_data: Dictionary = EventManager.get_event_for_current_time()

	if event_data.is_empty():
		_in_event = false
		_options = []
		GameState.current_event_data = {}
		_sync_lobby_interaction()
		_show_idle_tip(TIP_NO_EVENT)
		print("[Main] 当前时段没有排期事件")
		return

	GameState.current_event_data = event_data
	_options = event_data.get("options", [])
	_chosen_index = -1
	_in_event = true
	# 对话进行中：点屏幕是推进剧情，不要同时当成点了同学
	_sync_lobby_interaction()
	tips_label.hide()

	Dialogic.start(_build_timeline(event_data))
	print("[Main] 开始事件：%s" % event_data.get("title", "(无标题)"))

## 把一条 JSON 事件翻译成 Dialogic 时间线文本
func _build_timeline(event_data: Dictionary) -> DialogicTimeline:
	var lines := PackedStringArray()

	# "_ : 文本" 表示「没有说话人」。加这个前缀可以避免正文里的冒号被 Dialogic 误认成角色名。
	var title: String = str(event_data.get("title", ""))
	if not title.is_empty():
		lines.append("_ : " + _escape_text(EventManager.parse_text(title)))

	var desc: String = str(event_data.get("desc", ""))
	if not desc.is_empty():
		# parse_text 负责把 {friend_name} 之类替换成真实 NPC 名字
		lines.append("_ : " + _escape_text(EventManager.parse_text(desc)))

	for option in _options:
		var option_text: String = EventManager.parse_text(str(option.get("text", "（未命名选项）")))
		lines.append("- " + _escape_choice(option_text))

	# 结尾的 [end_timeline] 有两个作用：
	# 1) 让解析器为最后一个选项补上分支结束标记（否则只会显示第一个选项）
	# 2) 结束时间线，触发 timeline_ended
	lines.append("[end_timeline]")

	var timeline := DialogicTimeline.new()
	timeline.from_text("\n".join(lines))
	return timeline


## 正文转义：换行用 [br] 表示（同一个文本框内换行）
func _escape_text(raw: String) -> String:
	return raw.replace("\n", "[br]").strip_edges()


## 选项转义：不能换行；竖线是 Dialogic 的选项语法分隔符
func _escape_choice(raw: String) -> String:
	return raw.replace("\n", " ").replace("|", "\\|").strip_edges()


#endregion


#region Dialogic 回调
################################################################################

## 玩家点了某个选项。Dialogic 的 button_index 从 1 开始，正好对应 options 的下标 + 1
func _on_choice_selected(info: Dictionary) -> void:
	# 战斗里也用 Dialogic 选招，那些选择归 Battle 管，主场景不要抢
	if GameState.battle_active:
		return
	var index: int = int(info.get("button_index", 0)) - 1
	if index < 0 or index >= _options.size():
		push_warning("[Main] 选项下标越界，忽略：%s" % str(info))
		return
	_chosen_index = index
	print("[Main] 选择选项 %d：%s" % [index, _options[index].get("text", "")])


## 对话结束：结算选项，然后回到空闲状态等玩家点「跳过空余时间」。
## 注意：这里【不再】自动播放下一个事件。之前自动连播会让同一天没排期的时候
## 也一直往下滚，看起来像事件死循环。
func _on_timeline_ended() -> void:
	if not _in_event:
		return
	# 战斗里 Dialogic 的每回合时间线也会结束，那不是事件结束
	if GameState.battle_active:
		return

	var chosen: Dictionary = {}
	if _chosen_index >= 0 and _chosen_index < _options.size():
		chosen = _options[_chosen_index]
		EventManager.execute_option(chosen)
		# 处理完一件事 -> 涨一点等级
		_gain_level(GameState.LEVEL_GAIN_EVENT_OPTION)
	else:
		push_warning("[Main] 事件结束但没有拿到玩家选择，本时段不作结算")

	_chosen_index = -1
	_options = []
	_in_event = false
	GameState.current_event_data = {}
	# 回到空闲态：教室里又可以点同学了
	_sync_lobby_interaction()

	_refresh_hud()
	# 选项里带 "battle" 就进入立场对决（对决结束后玩家再点「跳过空余时间」）
	if not chosen.is_empty() and chosen.has("battle"):
		_battle_after_event = false
		start_battle(_build_battle_config(chosen["battle"]))
		return

	# Buff 到期等来源排队的对决：事件结束后接着打
	if _try_start_pending_battle(false):
		return

	_show_idle_tip(TIP_SLOT_DONE)
	print("[Main] 本时段结束，等待玩家进入下一时段")


## 空闲提示：大字标题放在 Tips 上，操作小字放在 Tips/SlotTip 上
func _show_idle_tip(headline: String) -> void:
	tips_label.text = headline
	slot_tip_label.text = HINT_NEXT_SLOT
	tips_label.show()


#endregion


#region 数值飘字
################################################################################

## 全屏飘字层：铺满根 Control、鼠标穿透、层级压在 HUD 之上。
## 用代码创建，场景里不用手动加节点。
func _create_stat_float_layer() -> void:
	_float_layer = Control.new()
	_float_layer.name = "StatFloatLayer"
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_float_layer.z_index = 20
	add_child(_float_layer)
	_float_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## 事件选项结算后数值有变化：屏幕上飘出「同学好感 +15 / 成绩 -4」
func _on_stat_changed(stat_key: String, delta: float) -> void:
	if is_zero_approx(delta) or _float_layer == null:
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	# 贴右上角：飘字右边缘离屏幕右边 28 像素，竖向下沿从 84 像素开始；
	# 同一瞬间多条时由 stat_float 按出现顺序往下错开，不会叠在一起
	var anchor_right_top := Vector2(viewport_size.x - 28.0, 84.0)
	var display_name: String = str(STAT_DISPLAY_NAMES.get(stat_key, stat_key))
	STAT_FLOAT_SCRIPT.spawn(_float_layer, display_name, delta, anchor_right_top)


## 做成一件事就涨等级：事件结算少一点，战斗胜利多一点（数值见 GameState）
func _gain_level(amount: float) -> void:
	GameState.add_level(amount)
	# 弹一条「等级 +0.5」，让玩家看得见
	EventManager.stat_changed.emit("level", amount)

#endregion


#region 暂停菜单
################################################################################

## ESC 打开暂停菜单。用 _process 轮询而不是 _input：Dialogic 的点击/按键接收器
## 会先把事件吃掉，_input 有时收不到。
func _process(_delta: float) -> void:
	if _pause_menu == null and Input.is_action_just_pressed("ui_cancel"):
		open_pause_menu()


func open_pause_menu() -> void:
	if _pause_menu != null and is_instance_valid(_pause_menu):
		return
	_pause_menu = PAUSE_SCENE.instantiate()
	add_child(_pause_menu)
	_pause_menu.tree_exited.connect(_on_pause_menu_closed)
	# 暂停整局：暂停菜单自己设了 process_mode = ALWAYS，暂停时照样能点
	get_tree().paused = true


func _on_pause_menu_closed() -> void:
	_pause_menu = null
	# 面板自己会解除暂停；这里再兜一层，防止场景残留把游戏卡在暂停态
	if is_inside_tree():
		get_tree().paused = false

#endregion


#region 个人主页
################################################################################

## 「跳过空余时间」旁边的「个人主页」按钮：打开/收起覆盖层
func _on_profile_pressed() -> void:
	if _profile != null and is_instance_valid(_profile):
		_profile.queue_free()
		_profile = null
		return
	_profile = PROFILE_SCENE.instantiate()
	add_child(_profile)
	_profile.tree_exited.connect(_on_profile_closed)
	_sync_lobby_interaction()


func _on_profile_closed() -> void:
	_profile = null
	_sync_lobby_interaction()


## 大厅能不能点同学：事件对话中、立场对决中、或者有覆盖层开着时都不行。
## 覆盖层（个人主页 / 同学录 / 金融 / 资本家）开着的时候，玩家的点击是在点面板，
## 不能顺手把大厅里的资本家也点了（面板底下悄悄开一个，玩家看起来就是「点了没反应」）。
func _sync_lobby_interaction() -> void:
	# 场景正在拆掉（比如重新开始 / 退出）时别再碰已经释放的大厅
	if not is_instance_valid(lobby):
		return
	lobby.interaction_enabled = not (_in_event or GameState.battle_active or _has_overlay())


func _has_overlay() -> bool:
	return (_profile != null and is_instance_valid(_profile)) \
			or (_classmates != null and is_instance_valid(_classmates)) \
			or (_finance != null and is_instance_valid(_finance)) \
			or (_capitalist != null and is_instance_valid(_capitalist))

#endregion


#region 同学录
################################################################################

## 「同学录」按钮：打开/收起全班名单覆盖层（场景里已经摆好 40 张卡）
func _on_classmates_pressed() -> void:
	if _classmates != null and is_instance_valid(_classmates):
		_classmates.queue_free()
		_classmates = null
		return
	_classmates = CLASSMATES_SCENE.instantiate()
	add_child(_classmates)
	_classmates.tree_exited.connect(_on_classmates_closed)
	_sync_lobby_interaction()


func _on_classmates_closed() -> void:
	_classmates = null
	_sync_lobby_interaction()

#endregion


#region 金融
################################################################################

## 大厅里点了资本家：打开金融玩法面板。
## 打开即算「交互过一次」，Capitalist 面板会把它写进 GameState 并解锁「金融」按钮。
func _on_capitalist_interaction(_data: Dictionary) -> void:
	if _in_event or GameState.battle_active:
		return
	# 金融玩法从组长以上才开：职位不够的时候资本家不跟你谈正事
	if not GameState.can_use_finance():
		_show_idle_tip(GameState.get_finance_lock_tip())
		return
	if _capitalist != null and is_instance_valid(_capitalist):
		return
	_capitalist = CAPITALIST_SCENE.instantiate()
	add_child(_capitalist)
	_capitalist.tree_exited.connect(_on_capitalist_closed)
	_refresh_finance_btn()
	_sync_lobby_interaction()


func _on_capitalist_closed() -> void:
	_capitalist = null
	_refresh_finance_btn()
	_sync_lobby_interaction()


## 底部「金融」按钮：没和资本家交互过时是禁用的（这里再兜一层，防代码直接调）
func _on_finance_pressed() -> void:
	# 金融玩法组长以上才有入口；班费内容（余额 / 流水 / 兑换）在面板里再锁一层
	if not GameState.can_use_finance():
		_show_idle_tip(GameState.get_finance_lock_tip())
		return
	if not GameState.met_capitalist:
		_show_idle_tip("先在课间找资本家聊聊，才能打开金融")
		return
	if _finance != null and is_instance_valid(_finance):
		_finance.queue_free()
		_finance = null
		return
	GameState.ensure_finance()
	_finance = FINANCE_SCENE.instantiate()
	add_child(_finance)
	_finance.tree_exited.connect(_on_finance_closed)
	_sync_lobby_interaction()


func _on_finance_closed() -> void:
	_finance = null
	_sync_lobby_interaction()


## 「金融」按钮的可用状态：既要职位到组长以上，又要和资本家交互过
func _refresh_finance_btn() -> void:
	if finance_btn != null:
		finance_btn.disabled = not (GameState.can_use_finance() and GameState.met_capitalist)

#endregion


#region 大厅交互
################################################################################

## 玩家在教室里点了某个同学。
## 现在只给一句可见反馈；等 NPC 闲聊的 JSON 事件做好了，把这里换成
## EventManager.queue_forced_event(...) + _play_current_event() 就行。
func _on_npc_interaction(npc_data: Dictionary) -> void:
	if _in_event or GameState.battle_active:
		return
	# 称呼跟着玩家当前职位走：「心理委员，有啥事？」；没官职才叫「同学」
	tips_label.text = "%s，有啥事？" % GameState.get_address_title()
	slot_tip_label.text = HINT_NEXT_SLOT
	tips_label.show()

#endregion


#region 立场对决（战斗）
################################################################################

## 开始一场立场对决。config 见 Battle.gd 的 start() 注释；
## 只传 {"enemy": {"name": "...", "job": "纪律委员"}} 也能打。
func start_battle(config: Dictionary = {}) -> void:
	if _battle != null or GameState.battle_active:
		push_warning("[Main] 已经有一场对决在进行，忽略新的开始请求")
		return
	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	_battle.battle_finished.connect(_on_battle_finished)
	# 玩家点「收场」、战斗节点被释放后再继续主流程（放事件 / 排下一场）
	_battle.tree_exited.connect(_on_battle_tree_exited)
	# 对决期间不让点同学、不让推进时段
	_sync_lobby_interaction()
	next_btn.disabled = true
	tips_label.hide()
	_battle.start(config)
	print("[Main] 开始立场对决：%s" % str(config.get("title", "立场对决")))


## 把事件里写的 "battle" 字段补全成一场对决的参数
func _build_battle_config(battle_data) -> Dictionary:
	var data: Dictionary = battle_data if battle_data is Dictionary else {}
	var config := data.duplicate(true)
	config.erase("battle")

	# 玩家这一侧：职位取 GameState.current_position（开局是「组长」）
	if not config.get("player") is Dictionary:
		config["player"] = {
			"name": "你",
			"job": GameState.current_position,
		}

	# 对手这一侧，三种写法都支持：
	#   enemies:    [{name, job, skill, hp}]  直接给名单（老师之类不在同学池里的人这样写）
	#   enemy_jobs: ["大班长", "纪律委员", ...] 按职位去班里找真人（找不到就用职位名当人名）
	#   enemy / enemy_job: 单个对手（旧写法）
	if not config.get("enemies") is Array:
		var list := []
		if config.get("enemy_jobs") is Array:
			for job in config["enemy_jobs"]:
				list.append(_pick_enemy(str(job)))
		elif config.get("enemy") is Dictionary:
			list.append(config["enemy"])
		else:
			list.append(_pick_enemy(str(data.get("enemy_job", ""))))
		config["enemies"] = list
	else:
		# 写了 enemies 但只给了 job 的，把名字补上
		for i in config["enemies"].size():
			var item = config["enemies"][i]
			if not item is Dictionary:
				config["enemies"][i] = {"name": "对手", "job": ""}
				continue
			if str(item.get("name", "")) == "":
				var picked: Dictionary = _pick_enemy(str(item.get("job", "")))
				item["name"] = picked.get("name", "对手")

	config.erase("enemy")
	config.erase("enemy_job")
	config.erase("enemy_jobs")

	if not config.has("title"):
		config["title"] = "立场对决"
	return config


## 从班里挑一个对手：优先职位匹配；没有这个职位的人时（比如语文老师）就用职位名当人名
func _pick_enemy(job: String) -> Dictionary:
	var candidates := []
	for npc_id in GameState.npcs:
		var npc: Dictionary = GameState.npcs[npc_id]
		if job == "" or str(npc.get("job", "")) == job:
			candidates.append(npc)

	if candidates.is_empty():
		# 老师这类不在同学名单里的职位：直接用职位名，别随便拉一个同学冒充
		if job != "":
			return {"name": job, "job": job}
		candidates = GameState.npcs.values()

	if candidates.is_empty():
		return {"name": "隔壁班的同学", "job": job if job != "" else "平民"}

	var npc: Dictionary = candidates.pick_random()
	return {
		"name": str(npc.get("name", "对手")),
		"job": str(npc.get("job", job)),
	}


func _on_battle_finished(result: Dictionary) -> void:
	print("[Main] 对决结束：%s（%s）" % [str(result.get("winner", "")), str(result.get("end_reason", ""))])
	GameState.battle_active = false
	# 打赢得等级（平局/失败不涨）
	if str(result.get("winner", "")) == "player":
		_gain_level(GameState.LEVEL_GAIN_BATTLE_WIN)
	_show_idle_tip("对决结束：%s" % str(result.get("end_reason", "")))
	# 结算后的数值要立刻落盘
	SaveManager.save_game()


## 战斗节点已经释放（玩家点了「收场」）：恢复主界面，继续本时段的流程
func _on_battle_tree_exited() -> void:
	if not is_inside_tree():
		return
	_battle = null
	GameState.battle_active = false
	_sync_lobby_interaction()
	next_btn.disabled = false
	_refresh_hud()

	# 还有排队中的对决就先接着打（followup 状态一起带过去）
	if _try_start_pending_battle(_battle_after_event):
		return
	# Buff 排队的那场打完了：继续播本时段本来该播的事件
	if _battle_after_event:
		_battle_after_event = false
		_play_current_event()


## 从待处理队列里取一场对决开打。
## followup_event = true 表示这是「时段开始时排队」的，打完后还要继续播本时段事件。
func _try_start_pending_battle(followup_event: bool) -> bool:
	if GameState.pending_battles.is_empty():
		return false
	if _battle != null or GameState.battle_active:
		return false
	var data: Dictionary = GameState.pending_battles.pop_front()
	_battle_after_event = followup_event
	print("[Main] 开始排队中的对决：%s（剩 %d 场）"
			% [str(data.get("title", "立场对决")), GameState.pending_battles.size()])
	start_battle(_build_battle_config(data))
	return true


## 「对决」按钮：在它上方展开 / 收起练习菜单
func _on_battle_menu_pressed() -> void:
	if battle_menu.visible:
		battle_menu.hide()
		return
	battle_menu.show()
	# 先把菜单摆到按钮右边对齐、按钮上沿之上（菜单是往上的）
	battle_menu.size = battle_menu.get_combined_minimum_size()
	var menu_pos := Vector2(
		battle_btn.global_position.x + battle_btn.size.x - battle_menu.size.x,
		battle_btn.global_position.y - battle_menu.size.y - 8.0)
	battle_menu.global_position = menu_pos


## 菜单里的「练习对决」：随机拉一个职位的对手打一场
func _on_practice_battle_pressed() -> void:
	battle_menu.hide()
	var jobs := ["纪律委员", "学习委员", "语文组长", "大班长", "平民"]
	var job: String = jobs.pick_random()
	start_battle(_build_battle_config({
		"title": "练习对决",
		"enemy_job": job,
		"flavor": "你拦住了 %s，气氛一下紧张起来。" % job,
	}))


## 菜单里的「群战练习」：三打一，用来试多人同时战斗
func _on_group_battle_pressed() -> void:
	battle_menu.hide()
	start_battle(_build_battle_config({
		"title": "群战练习",
		"enemy_jobs": ["纪律委员", "学习委员", "大班长"],
		"enemy_hp": 4.0,
		"flavor": "三个人堵在门口，摆明了今天不让你走。",
	}))

#endregion


#region HUD
################################################################################

func _on_next_pressed() -> void:
	# 正在事件里时，按钮不干活：推进对话请直接点屏幕（Dialogic 默认就是点击/空格继续）
	if _in_event or GameState.battle_active:
		return
	GameState.advance_time()
	lobby.refresh_background()
	lobby.refresh_for_current_slot()
	_refresh_hud()
	# 存档要在「时段已推进、事件还没播」这个时刻写，读档后才会从头播这一格的事件
	SaveManager.save_game()
	# 刚过去的时段里有 Buff 到期、排了一场对决：先打完再播本时段的事件
	if _try_start_pending_battle(true):
		return
	_play_current_event()


func _refresh_hud() -> void:
	time_label.text = "第 %d 周 · 第 %d 天 · %s · %s" % [
		GameState.current_week,
		GameState.current_day,
		EventManager.get_slot_name(GameState.current_slot),
		GameState.current_position,
	]

	_refresh_day_progress()

	var s: Dictionary = GameState.stats
	stats_label.text = "好感 %d ｜ 成绩 %d ｜ 语文 %d ｜ 数学 %d ｜ 声望 %d" % [
		roundi(s.get("classmate_favor", 0.0)),
		roundi(s.get("grade", 0.0)),
		roundi(s.get("chinese_teacher", 0.0)),
		roundi(s.get("math_teacher", 0.0)),
		roundi(s.get("reputation", 0.0)),
	]
	# 这一行比较长，场景里默认 64 号字会溢出，这里缩到 32
	stats_label.add_theme_font_size_override("font_size", 32)
	_refresh_finance_btn()


## 进度条：显示这一天还剩多少（一天第一个时段 100% → 最后一个时段最低）
func _refresh_day_progress() -> void:
	var total := EventManager.get_slots_count()
	var consumed := float(GameState.current_slot) / float(total)
	day_progress.value = (1.0 - consumed) * 100.0

#endregion
