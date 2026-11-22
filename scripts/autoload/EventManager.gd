extends Node

const TIMESLOTS_PATH := "res://data/timeslots.json"

## 模组目录：玩家把 .json 事件文件丢进 MODS_EVENTS_DIR 就能加事件
const MODS_DIR := "user://mods"
const MODS_EVENTS_DIR := "user://mods/events"

const MOD_README := """【Class Cadre Simulator · 模组事件目录】

把 .json 文件放进这个文件夹，下次启动游戏就会自动加载。
文件名随意，扩展名必须是 .json；子文件夹不会被扫描。

文件格式和游戏内置的 data/events.json 一样：
最外层是一个 JSON 对象，key 是事件 id，value 是事件内容。

────────────────────────────────
示例（复制下面这段，改掉 id 和内容即可）：

{
  "e_my_event": {
	"pool": "daily_school",
	"allowed_slots": ["break"],
	"title": "课间借笔记",
	"desc": "{friend_name} 跑过来要抄你的笔记。",
	"options": [
	  { "text": "借给他", "effects": { "classmate_favor": 6.0 } },
	  { "text": "说没写", "effects": { "classmate_favor": -4.0, "grade": 2.0 } }
    ]
  }
}
────────────────────────────────

字段说明：

  pool          随机池名。写 "daily_school" 就进入日常随机池；
				也可以写数组 ["social","activity"] 同时属于多个池。
                可用的池：daily_school / discipline / social / teacher / family / activity
  allowed_slots 允许出现的时段，可选：
                morning 早上 / early_read 早读 / class_am 上午课 /
                break 课间 / class_pm 下午课 / after_school 放学 / evening 晚上
                不写 = 任何时段都能出现；写 [] = 永远不出现。
  title         标题（可省）
  desc          正文，可以用 {friend_name} 表示随机同学的名字
  options       选项，至少一个；text 是按钮文字
  effects       五维数值增减，key 只能是：
                classmate_favor 同学好感 / grade 成绩 /
                chinese_teacher 语文老师 / math_teacher 数学老师 / reputation 声望

  trigger       条件触发（可省）：写了这个就不再靠随机池，改成「数值跌破阈值时」自动播。
                {"stat": "chinese_teacher", "below": 20.0, "cooldown_days": 2}
                stat 是上面五个数值之一；below 是阈值（低于它才触发）；
                cooldown_days 是触发后多少天内不再触发。

  battle        选项里的立场对决（可省）：写在这个选项里，选它就直接开打。
                · enemies:    [{"name": "语文老师", "job": "语文老师"}]
                              直接写对手名单，老师这种不在同学池里的人也能上场
                · enemy_jobs: ["大班长", "纪律委员"]
                              按职位去班里找真同学（找不到就把职位名当人名）
                · enemy_job:  "纪律委员"        旧写法，单个对手
                · enemy_hp:   3.0               群战时敌方每人的初始立场值
                · win_effects / lose_effects    这一场输赢额外改的五维数值
                · choice_time_limit: 10.0       出招限时（秒，0 = 不限时）
                不写 enemies / enemy_jobs / enemy_job 时，默认随机挑一个同学当对手。

注意：
  · 事件 id 不能和内置事件重名，重名会覆盖内置版本（控制台会警告）。
  · 加载失败的文件会被跳过，不会让游戏崩溃，错误信息看控制台。
  · 只加载「事件」，不改排期和作息；想让事件一定在某个时段出现，
    目前的做法是把它放进 daily_school 池，或者等后续版本支持模组排期。
"""

## 某个五维数值发生变化时发出，给 UI 做飘字提示用。
## stat_key 是 stats 的 key（如 classmate_favor），delta 是本次增减量（带正负）。
signal stat_changed(stat_key: String, delta: float)

var all_events = {}
## 内置事件表的原始副本。重载模组时以它为底重新合并，保证「删掉模组文件 = 删掉模组事件」
var core_events = {}
var schedule = {}
## 一天的时段表：[{ "id": "morning", "name": "早上", "hours": 1.0 }, ...]，顺序即推进顺序
var slots: Array = []
## 上一个随机事件的 id，用于避免连续两次抽到同一个事件
var last_random_event_id := ""
## 本次启动从模组目录加载了多少个事件
var mod_event_count := 0

## 兜底事件：某个时段排期满不了 / 池子抽不到东西时，播它。
## 事件表里给某个事件写 "is_fallback": true 就能改兜底目标；都没有则用这个常量。
const FALLBACK_EVENT_ID := "e_normal_day"
## 实际生效的兜底事件 id（由 _refresh_fallback_id() 从事件表里算出来）
var fallback_event_id := FALLBACK_EVENT_ID
## 排期里没写到的「周/日」统一用这份作息表（schedule.json 的 _default_day）。
## 没有它，week_1 从 day_3 起就取不到任何调度字符串，每个时段都兜底成「平静的一天」。
const DEFAULT_DAY_KEY := "_default_day"
## 连锁事件最多等几个时段还等不到合适时段就丢弃（一天 7 格，8 格 ≈ 一整天）
const FORCED_MAX_WAIT_SLOTS := 8
## 正在排队等待播放的连锁事件：[{ "event_id": "...", "waited": 0, "source": "..." }]
var forced_queue: Array = []

func _ready():
	load_data()

func load_data():
	# 1. 加载事件池
	if FileAccess.file_exists("res://data/events.json"):
		var f1 = FileAccess.open("res://data/events.json", FileAccess.READ)
		core_events = JSON.parse_string(f1.get_as_text())
		f1.close()

	if not core_events is Dictionary:
		push_error("[EventManager] 内置 events.json 解析失败，事件库为空")
		core_events = {}

	all_events = core_events.duplicate(true)

	# 2. 加载时间表
	if FileAccess.file_exists("res://data/schedule.json"):
		var f2 = FileAccess.open("res://data/schedule.json", FileAccess.READ)
		schedule = JSON.parse_string(f2.get_as_text())
		f2.close()

	if not schedule is Dictionary:
		push_error("[EventManager] 内置 schedule.json 解析失败，排期为空")
		schedule = {}

	# 3. 加载一天的时段表
	slots = []
	if FileAccess.file_exists(TIMESLOTS_PATH):
		var f3 = FileAccess.open(TIMESLOTS_PATH, FileAccess.READ)
		var parsed = JSON.parse_string(f3.get_as_text())
		f3.close()
		if parsed is Dictionary and parsed.has("slots"):
			slots = parsed["slots"]

	if slots.is_empty():
		push_error("[EventManager] 时段表 %s 读取失败，退化为单个时段" % TIMESLOTS_PATH)
		slots = [{"id": "morning", "name": "早上", "hours": 12.0}]

	print("✅ 事件池、时间表与时段表加载完毕（一天 %d 个时段）" % slots.size())

	_refresh_fallback_id()

	# 4. 自检：有没有「永远不会出现」的事件
	_report_unreachable_events()

	# 5. 加载玩家模组事件
	load_mod_events()
	_refresh_fallback_id()


## 启动自检：逐个事件判断「它的池有没有被它允许的时段引用」，判定为不可达的逐条说明原因。
## 注意不能只看「池有没有被引用过」——同一个池可能只在别的时段被引用，
## 于是事件虽然所属池"有人用"，但在它允许的时段里永远抽不到（早上的事件就是这样漏掉的）。
func _report_unreachable_events() -> void:
	var triggered_ids := _collect_triggered_ids()
	var details := []

	for event_id in all_events.keys():
		var ev = all_events[event_id]
		if not ev is Dictionary:
			continue
		# 兜底事件不参与随机池，属于正常情况
		if str(event_id) == fallback_event_id:
			continue
		# 带 trigger 的事件由「数值跌破阈值」触发，不需要进随机池
		if ev.has("trigger"):
			continue
		# 被某个 Buff 的 trigger_on_expire 点名的连锁事件也算可达
		if str(event_id) in triggered_ids:
			continue
		if _event_can_ever_appear(str(event_id), ev):
			continue
		details.append(_describe_unreachable(str(event_id), ev))

	if details.is_empty():
		print("✅ 事件自检：所有事件在它们允许的时段里都能出现")
	else:
		push_warning("[EventManager] 有 %d 个事件永远不会出现：" % details.size())
		for line in details:
			print("    ⚠️ ", line)


## 收集所有被 Buff 的 trigger_on_expire 点名的事件 id（连锁事件）
func _collect_triggered_ids() -> Array:
	var triggered_ids := []
	for event_id in all_events.keys():
		var ev = all_events[event_id]
		if not ev is Dictionary:
			continue
		for option in (ev.get("options", []) as Array):
			if not option is Dictionary:
				continue
			for buff in (option.get("buffs", []) as Array):
				if buff is Dictionary and buff.has("trigger_on_expire"):
					var target := str(buff["trigger_on_expire"])
					if target != "" and not (target in triggered_ids):
						triggered_ids.append(target)
	return triggered_ids


## 这个事件有没有可能在某一天真被播出来
func _event_can_ever_appear(event_id: String, ev: Dictionary) -> bool:
	# 0. 先看通用作息表 _default_day：所有「排期里没写到的天」实际都在用它
	var default_day = schedule.get(DEFAULT_DAY_KEY, null)
	if default_day is Dictionary:
		for slot_key in default_day.keys():
			if _schedule_entry_can_play(str(slot_key), str(default_day[slot_key]), event_id, ev):
				return true

	for week_key in schedule.keys():
		if str(week_key).begins_with("_"):
			continue
		var week = schedule[week_key]
		if not week is Dictionary:
			continue
		for day_key in week.keys():
			var day = week[day_key]
			if not day is Dictionary:
				continue
			for slot_key in day.keys():
				if _schedule_entry_can_play(str(slot_key), str(day[slot_key]), event_id, ev):
					return true

	return false


## 排期里的一条（时段 + 调度字符串）能不能播出这个事件
func _schedule_entry_can_play(slot_id: String, value: String, event_id: String, ev: Dictionary) -> bool:
	# 固定点名
	if value == event_id:
		return is_event_allowed_at(ev, slot_id)

	# 随机池：这个时段必须引用它的池，且这个时段对它是允许的
	if not value.begins_with("random:"):
		return false
	if not is_event_allowed_at(ev, slot_id):
		return false
	var pools := parse_pool_list(value.substr(7))
	return event_is_in_pools(ev, pools)


## 生成一句人话解释：为什么这个事件出不来
func _describe_unreachable(event_id: String, ev: Dictionary) -> String:
	var pool_desc := "无 pool（只能被固定点名 / 连锁触发）"
	if ev.has("pool"):
		pool_desc = "pool=" + str(ev["pool"])

	var allowed_desc := "任何时段"
	if ev.has("allowed_slots") and ev["allowed_slots"] is Array \
			and not (ev["allowed_slots"] as Array).is_empty():
		allowed_desc = str(ev["allowed_slots"])

	return "%s（%s，allowed_slots=%s）：没有任何一个它允许的时段引用了这个池，请把它加进对应时段的 random: 里" \
			% [event_id, pool_desc, allowed_desc]


#region 模组事件
################################################################################

## 返回模组事件目录的可读绝对路径（用来在 UI / 日志里告诉玩家去哪放文件）
func get_mods_events_path() -> String:
	return ProjectSettings.globalize_path(MODS_EVENTS_DIR)


## 扫描 user://mods/events/ 下所有 .json，把事件合并进事件库。
## 这个函数可以重复调用（相当于热重载）。
func load_mod_events() -> void:
	mod_event_count = 0
	_ensure_mod_dirs()

	# 每次都从内置事件表重新合并，这样删掉模组文件后事件也会跟着消失
	all_events = core_events.duplicate(true)

	var dir := DirAccess.open(MODS_EVENTS_DIR)
	if dir == null:
		push_warning("[模组] 无法打开目录 %s" % MODS_EVENTS_DIR)
		return

	var files: Array[String] = []
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.get_extension().to_lower() == "json":
			files.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()

	files.sort()

	if files.is_empty():
		print("📦 模组：目录里还没有事件文件 → %s" % get_mods_events_path())
		return

	var loaded_files := 0
	for f in files:
		if _load_mod_event_file(MODS_EVENTS_DIR.path_join(f), f):
			loaded_files += 1

	print("📦 模组：%d 个文件，共载入 %d 个事件 → %s"
			% [loaded_files, mod_event_count, get_mods_events_path()])


## 创建模组目录，并写一份说明文件（只写一次）
func _ensure_mod_dirs() -> void:
	if not DirAccess.dir_exists_absolute(MODS_EVENTS_DIR):
		var err := DirAccess.make_dir_recursive_absolute(MODS_EVENTS_DIR)
		if err != OK:
			push_error("[模组] 创建目录 %s 失败（错误码 %d）" % [MODS_EVENTS_DIR, err])
			return

	var readme_path := MODS_EVENTS_DIR.path_join("README.txt")
	if not FileAccess.file_exists(readme_path):
		var f := FileAccess.open(readme_path, FileAccess.WRITE)
		if f != null:
			f.store_string(MOD_README)
			f.close()


## 加载单个模组文件。返回是否至少成功载入 1 个事件。
func _load_mod_event_file(path: String, file_name: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("[模组] 打不开文件 %s" % file_name)
		return false

	var text := f.get_as_text()
	f.close()

	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("[模组] %s 不是合法的 JSON 对象（检查逗号 / 引号），已跳过" % file_name)
		return false

	var loaded := 0
	for event_id in parsed.keys():
		var id_str := str(event_id)
		# 以 _ 开头的 key 当作注释 / 元数据，不当事件
		if id_str.begins_with("_"):
			continue

		var ev = parsed[event_id]
		if not ev is Dictionary:
			push_warning("[模组] %s 里的「%s」不是对象，已跳过" % [file_name, id_str])
			continue
		if not ev.has("options") or not ev["options"] is Array or (ev["options"] as Array).is_empty():
			push_warning("[模组] %s 里的事件「%s」缺少 options（至少要 1 个选项），已跳过" % [file_name, id_str])
			continue

		if core_events.has(id_str):
			push_warning("[模组] 事件 id「%s」与内置事件重名，模组版本会覆盖它" % id_str)

		_validate_mod_event(id_str, ev)
		all_events[id_str] = ev
		loaded += 1
		mod_event_count += 1

	if loaded > 0:
		print("   └ %s → %d 个事件" % [file_name, loaded])
	return loaded > 0


## 对模组事件做一些「是不是永远不可能出现」的提示，只警告不拦截
func _validate_mod_event(event_id: String, ev: Dictionary) -> void:
	# allowed_slots 里有没有拼错的时段 id
	if ev.has("allowed_slots") and ev["allowed_slots"] is Array:
		var valid_ids := []
		for s in slots:
			valid_ids.append(str(s.get("id", "")))
		for slot_id in ev["allowed_slots"]:
			if not (str(slot_id) in valid_ids):
				push_warning("[模组] 事件「%s」的 allowed_slots 里有未知时段「%s」（可用：%s）"
						% [event_id, slot_id, str(valid_ids)])

	# 既不在任何随机池里、也没被内置排期点名、也没有 trigger → 永远不会出现
	if not ev.has("pool") and not ev.has("trigger") and not _is_scheduled_fixed(event_id):
		push_warning("[模组] 事件「%s」没有 pool，排期里也没被点名，它永远不会出现；建议加上 \"pool\": \"daily_school\""
				% event_id)


func _is_scheduled_fixed(event_id: String) -> bool:
	for week_key in schedule.keys():
		var week = schedule[week_key]
		if not week is Dictionary:
			continue
		for day_key in week.keys():
			var day = week[day_key]
			if not day is Dictionary:
				continue
			for slot_key in day.keys():
				if str(day[slot_key]) == event_id:
					return true
	return false


#endregion



#region 时段查询
################################################################################

func get_slots_count() -> int:
	return max(1, slots.size())


func get_slot(index: int) -> Dictionary:
	if slots.is_empty():
		return {}
	return slots[clampi(index, 0, slots.size() - 1)]


func get_slot_id(index: int) -> String:
	return str(get_slot(index).get("id", ""))


func get_slot_name(index: int) -> String:
	return str(get_slot(index).get("name", ""))


func get_slot_hours(index: int) -> float:
	return float(get_slot(index).get("hours", 0.0))


#endregion


#region 事件获取
################################################################################

# 核心逻辑：根据当前时间获取要触发的事件
# 优先级：连锁事件（排队中） > 排期（固定/随机池） > 兜底事件
func get_event_for_current_time() -> Dictionary:
	var slot_id := get_slot_id(GameState.current_slot)
	if slot_id == "":
		return {}

	# 0. 排队中的连锁事件优先
	var forced := _take_forced_event(slot_id)
	if not forced.is_empty():
		return forced

	# 0.5 条件触发事件（比如好感过低被老师找上门）优先于普通排期
	var triggered := _take_triggered_event(slot_id)
	if not triggered.is_empty():
		return triggered

	var week_key = "week_" + str(GameState.current_week)
	var day_key = "day_" + str(GameState.current_day)

	# 1. 取出当前时段的调度字符串
	#    先找当天的排期；当天没写（如 week_1 的 day_3 以后、第二周之后）就用 _default_day 补，
	#    单个时段没写也逐项回退到 _default_day，避免整天整天地兜底成「平静的一天」。
	var schedule_str := _get_schedule_str(week_key, day_key, slot_id)

	# 2. 判断是不是随机池。支持多池：random:池A,池B,池C
	if schedule_str.begins_with("random:"):
		var pool_names := parse_pool_list(schedule_str.substr(7))
		var picked := get_random_event_from_pools(pool_names, slot_id)
		if not picked.is_empty():
			return picked
		return _get_fallback_event(slot_id)

	# 3. 固定事件
	if schedule_str != "" and all_events.has(schedule_str):
		var ev: Dictionary = all_events[schedule_str]
		# 防御：即使排期写错了，也不让「早读课」跑到晚上去
		if is_event_allowed_at(ev, slot_id):
			return ev
		push_warning("[EventManager] 事件 %s 不允许在时段 %s 出现，已跳过（检查 allowed_slots）"
				% [schedule_str, slot_id])

	# 4. 兜底
	return _get_fallback_event(slot_id)


## 取某个「周/日」的排期表；没写就返回 _default_day（再没有就返回空表）。
func _get_day_schedule(week_key: String, day_key: String) -> Dictionary:
	if schedule.has(week_key) and schedule[week_key] is Dictionary:
		var week = schedule[week_key]
		if week.has(day_key) and week[day_key] is Dictionary:
			return week[day_key]
	var default_day = schedule.get(DEFAULT_DAY_KEY, null)
	if default_day is Dictionary:
		return default_day
	return {}


## 取某个时段最终生效的调度字符串：当天有就用当天的，当天没写这个时段就用 _default_day 的。
func _get_schedule_str(week_key: String, day_key: String, slot_id: String) -> String:
	var day_schedule := _get_day_schedule(week_key, day_key)
	var value := str(day_schedule.get(slot_id, ""))
	if value != "":
		return value
	var default_day = schedule.get(DEFAULT_DAY_KEY, null)
	if default_day is Dictionary:
		return str(default_day.get(slot_id, ""))
	return ""


## 兜底事件：没排期 / 池子空了 / 排的事件不合时段，都播这个
func _get_fallback_event(slot_id: String) -> Dictionary:
	if not all_events.has(fallback_event_id):
		return {}
	var ev = all_events[fallback_event_id]
	if not ev is Dictionary:
		return {}
	if not is_event_allowed_at(ev, slot_id):
		return {}
	return ev


## 重新计算兜底事件：优先用事件表里标了 "is_fallback": true 的那个
func _refresh_fallback_id() -> void:
	fallback_event_id = FALLBACK_EVENT_ID
	for event_id in all_events.keys():
		var ev = all_events[event_id]
		if ev is Dictionary and ev.get("is_fallback", false) == true:
			fallback_event_id = str(event_id)
			return


#region 条件触发事件
################################################################################

## 事件表里写 trigger 就能做成「数值跌破阈值才触发」的事件，例如：
##   "e_teacher_chinese_showdown": {
##     "trigger": {"stat": "chinese_teacher", "below": 20.0, "cooldown_days": 2},
##     ...
##   }
## 规则：
##   · stat 必须已经在 GameState.stats 里（classmate_favor / grade / chinese_teacher /
##     math_teacher / reputation）
##   · 当前数值 < below 才算满足；不写 below 视为永远满足（配合 cooldown 做定期事件）
##   · cooldown_days：触发后多少天内不再触发；不写 = 不冷却
##   · 依然受事件自己的 allowed_slots 限制
## 多个事件同时满足时，挑「离阈值最近」的那个（也就是情况最糟的）。
func _take_triggered_event(slot_id: String) -> Dictionary:
	var best_id := ""
	var best_severity := 0.0

	for event_id in all_events.keys():
		var ev = all_events[event_id]
		if not ev is Dictionary:
			continue
		var trigger = ev.get("trigger", null)
		if not trigger is Dictionary:
			continue
		if not is_event_allowed_at(ev, slot_id):
			continue
		if not _trigger_ready(str(event_id), trigger):
			continue
		var severity := _trigger_severity(trigger)
		if best_id == "" or severity > best_severity:
			best_id = str(event_id)
			best_severity = severity

	if best_id == "":
		return {}

	# 记下触发日，进入冷却
	GameState.event_trigger_state[best_id] = GameState.get_day_index()
	print("⚠️ 条件触发事件：%s（%s）" % [best_id, str(all_events[best_id].get("title", ""))])
	return all_events[best_id]


## 判断一个 trigger 现在满不满足（数值跌破 + 不在冷却期）
func _trigger_ready(event_id: String, trigger: Dictionary) -> bool:
	var stat := str(trigger.get("stat", ""))
	if stat == "" or not GameState.stats.has(stat):
		if stat != "":
			push_warning("[EventManager] 触发事件「%s」的 trigger.stat「%s」不存在，跳过"
					% [event_id, stat])
		return false

	if trigger.has("below") and float(GameState.stats[stat]) >= float(trigger["below"]):
		return false

	var cooldown_days := int(trigger.get("cooldown_days", 0))
	if cooldown_days > 0:
		var last_day := int(GameState.event_trigger_state.get(event_id, -100000))
		if GameState.get_day_index() - last_day <= cooldown_days:
			return false
	return true


## 越危险越优先：返回「数值低于阈值多少」的相对值（没写 below 时返回 0）
func _trigger_severity(trigger: Dictionary) -> float:
	if not trigger.has("below"):
		return 0.0
	var stat := str(trigger.get("stat", ""))
	var below := float(trigger["below"])
	var current := float(GameState.stats.get(stat, below))
	if below == 0.0:
		return 1.0
	return (below - current) / absf(below)


#endregion


#region 连锁事件
################################################################################

## 把某个事件挂进「下一时段强制播放」队列。
## 用来实现连锁事件：Buff 到期、选项后置后果等。
func queue_forced_event(event_id: String, source := "") -> void:
	if event_id == "":
		return
	if not all_events.has(event_id):
		push_warning("[EventManager] 连锁事件「%s」不存在，无法触发（来源：%s）" % [event_id, source])
		return
	forced_queue.append({"event_id": event_id, "waited": 0, "source": source})
	print("🔗 连锁事件入队：%s（来源：%s，队列 %d）" % [event_id, source, forced_queue.size()])


## 取出当前时段能播的连锁事件。当前时段不允许就先等着，等太久丢弃。
func _take_forced_event(slot_id: String) -> Dictionary:
	if forced_queue.is_empty():
		return {}

	var item: Dictionary = forced_queue[0]
	var ev = all_events.get(item["event_id"])

	if not ev is Dictionary:
		forced_queue.pop_front()
		return {}

	if is_event_allowed_at(ev, slot_id):
		forced_queue.pop_front()
		print("🔗 连锁事件触发：%s @ %s" % [item["event_id"], slot_id])
		return ev

	item["waited"] = int(item["waited"]) + 1
	if int(item["waited"]) > FORCED_MAX_WAIT_SLOTS:
		push_warning("[EventManager] 连锁事件「%s」等了 %d 个时段都没等到允许的时段，已丢弃"
				% [item["event_id"], FORCED_MAX_WAIT_SLOTS])
		forced_queue.pop_front()
	return {}


## 清空连锁队列（重开一局 / 读档时用）
func clear_forced_queue() -> void:
	forced_queue.clear()


#endregion



# 从单个池子抽事件（兼容旧写法，内部转调多池版本）
func get_random_event_from_pool(pool_name: String, slot_id: String = "") -> Dictionary:
	return get_random_event_from_pools([pool_name], slot_id)


# 从多个池子里合并后随机抽一个；slot_id 用于过滤掉「不该在这个时段出现」的事件
func get_random_event_from_pools(pool_names: Array, slot_id: String = "") -> Dictionary:
	if pool_names.is_empty():
		return {}

	var valid_events := []
	var valid_ids := []

	for event_id in all_events.keys():
		var ev = all_events[event_id]
		if not ev is Dictionary:
			continue
		if not event_is_in_pools(ev, pool_names):
			continue
		if not is_event_allowed_at(ev, slot_id):
			continue
		valid_events.append(ev)
		valid_ids.append(event_id)

	if valid_events.is_empty():
		return {}

	# 尽量不要连着两次抽到同一个事件（池子里有别的可选时）
	if valid_events.size() > 1:
		var filtered := []
		var filtered_ids := []
		for i in valid_events.size():
			if valid_ids[i] != last_random_event_id:
				filtered.append(valid_events[i])
				filtered_ids.append(valid_ids[i])
		if not filtered.is_empty():
			valid_events = filtered
			valid_ids = filtered_ids

	var picked: int = randi() % valid_events.size()
	last_random_event_id = valid_ids[picked]
	return valid_events[picked]


## 事件属于给定池子中的任意一个。
## pool 可以写字符串（"social"）也可以写数组（["social","activity"]）。
func event_is_in_pools(ev: Dictionary, pool_names: Array) -> bool:
	if not ev.has("pool"):
		return false
	var pool = ev["pool"]
	if pool is Array:
		for p in pool:
			if str(p) in pool_names:
				return true
		return false
	if pool is String or pool is StringName:
		return str(pool) in pool_names
	return false


## 把 "池A,池B" 拆成数组（也支持用 + 或空格分隔），去掉空项和重复
func parse_pool_list(raw: String) -> Array:
	var result := []
	var normalized := raw.replace("+", ",").replace(" ", ",")
	for part in normalized.split(",", false):
		var name := part.strip_edges()
		if name != "" and not (name in result):
			result.append(name)
	return result


## 事件是否允许在该时段出现。没写 allowed_slots = 任何时段都可以。
func is_event_allowed_at(ev: Dictionary, slot_id: String) -> bool:
	if not ev.has("allowed_slots"):
		return true
	var allowed = ev["allowed_slots"]
	if not allowed is Array:
		return true
	if allowed.is_empty():
		return false
	return slot_id in allowed


#endregion


# 处理随机名字替换
func parse_text(raw: String) -> String:
	var friend_name = "王小明"
	if GameState.npcs.size() > 0:
		friend_name = GameState.npcs.values()[0]["name"]
	return raw.replace("{friend_name}", friend_name)

# 执行选项效果
func execute_option(option: Dictionary):
	# 1. 结算数值
	if option.has("effects"):
		for stat in option["effects"].keys():
			if not GameState.stats.has(stat):
				push_warning("[EventManager] 选项里有未知的数值 key「%s」，已跳过。可用：%s"
						% [stat, str(GameState.stats.keys())])
				continue
			var delta := float(option["effects"][stat])
			# 走 GameState.modify_stat：「同学好感」会平摊到全班每个同学，再重算平均值
			GameState.modify_stat(str(stat), delta)
			# 通知 UI：这里只报变化量，具体怎么显示由表现在层决定
			stat_changed.emit(str(stat), delta)

	# 2. 结算 Buff
	if option.has("buffs"):
		for b in option["buffs"]:
			BuffManager.add_buff(b)

	# 3. 结算 Flag
	if option.has("add_flags"):
		for f in option["add_flags"]:
			GameState.flags.append(f)
