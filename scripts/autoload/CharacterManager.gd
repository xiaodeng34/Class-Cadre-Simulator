extends Node

## 每次开班固定生成 40 人（职位名额见 data/positions.json，总和必须等于这个数）
const NPC_COUNT := 40

## 每个同学各自的好感度：开局在这个区间里随机，但会把全班平均调回 60
## （等于旧版「同学好感」的初始值，玩家看不出开局数值变了）。
const INITIAL_FAVOR_MIN := 35.0
const INITIAL_FAVOR_MAX := 85.0
const INITIAL_FAVOR_AVERAGE := 60.0

## 资本家：班上的一个固定职位（见 data/positions.json），同样算同学：
## 有名字、有独立好感、会出现在同学录里，但大厅和界面上统一只显示「资本家」。
## 立绘路径见 GameState.CAPITALIST_PORTRAIT。

var pool_data = {}
var position_data = {}

func _ready():
	load_pool()

func load_pool():
	var path = "res://data/character_pool.json"
	if not FileAccess.file_exists(path):
		print("❌ 找不到配置文件: ", path)
		return
	pool_data = _read_json(path)
	if pool_data.is_empty():
		return
	position_data = _read_json("res://data/positions.json")
	print("✅ 人物池加载成功")
	# 名单在这里生成：此时人物池已经读好，而且早于主场景 _ready，
	# 所以大厅一进场就有名单，读档也能稳稳盖在上面（之前晚一帧再生成会把读到的名单冲掉）。
	if GameState.npcs.is_empty():
		generate_class_npcs(NPC_COUNT)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("❌ 找不到配置文件: %s" % path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		file.close()
		push_error("❌ JSON 解析失败：%s（第 %d 行：%s）" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	file.close()
	var data = json.data
	return data if data is Dictionary else {}

## 把职位表按 count 展开成一串职位，再打乱。长度 = count 个同学。
func build_position_roster(count: int) -> Array:
	var roster := []
	for job in position_data.get("positions", []):
		var job_count := int(job.get("count", 0))
		for i in range(job_count):
			roster.append({
				"job": str(job.get("name", "平民")),
				"job_tier": str(job.get("tier", "")),
				"job_level": int(job.get("level", 0)),
			})
	# 职位名额和人数对不上时补平民 / 截断，保证每个同学都有职位，不至于开局就崩
	if roster.size() < count:
		push_warning("⚠️ 职位名额 %d 少于人数 %d，差额补平民" % [roster.size(), count])
		while roster.size() < count:
			roster.append({"job": "平民", "job_tier": "中等", "job_level": 1})
	elif roster.size() > count:
		push_warning("⚠️ 职位名额 %d 多于人数 %d，多余职位丢弃" % [roster.size(), count])
		roster = roster.slice(0, count)
	roster.shuffle()
	return roster

func generate_class_npcs(count: int = NPC_COUNT):
	GameState.npcs.clear()
	var roster := build_position_roster(count)
	var used_names := {}
	for i in range(count):
		var is_boy = randi() % 2 == 0
		var full_name := _random_name(is_boy, used_names)
		var job: Dictionary = roster[i]
		var job_name := str(job["job"])
		# 资本家也用一套专属立绘，不走男女同学池
		var is_capitalist := job_name == GameState.CAPITALIST_JOB
		var portrait = GameState.CAPITALIST_PORTRAIT if is_capitalist else (
				pool_data["boy_portraits"].pick_random() if is_boy
				else pool_data["girl_portraits"].pick_random())

		var npc_id = "npc_" + str(i)
		GameState.npcs[npc_id] = {
			"name": full_name,
			"is_capitalist": is_capitalist,
			"portrait": portrait,
			"gender": "boy" if is_boy else "girl",
			"job": job["job"],
			"job_tier": job["job_tier"],
			"job_level": job["job_level"],
			# 每个同学单独的好感度，同学录和个人主页的平均值都从这里来
			"favor": randf_range(INITIAL_FAVOR_MIN, INITIAL_FAVOR_MAX),
		}
	_normalize_initial_favor(count)
	print("🎲 生成了 ", count, " 个随机同学（含职位）")

## 把开局随机出来的个人好感整体平移，让全班平均值正好等于 60。
## 用「整体平移」而不是重新随机，是为了保住个体之间的高低差（同学录里看着才有区别）。
func _normalize_initial_favor(count: int) -> void:
	if count <= 0 or GameState.npcs.is_empty():
		return
	var total := 0.0
	for npc in GameState.npcs.values():
		total += float(npc.get("favor", INITIAL_FAVOR_AVERAGE))
	var shift := (INITIAL_FAVOR_AVERAGE * count - total) / float(count)
	for npc in GameState.npcs.values():
		npc["favor"] = clampf(float(npc.get("favor", INITIAL_FAVOR_AVERAGE)) + shift, 0.0, 100.0)
	GameState.sync_classmate_favor()

## 重名时换一组姓/名，重试上限到了就直接加序号兜底
func _random_name(is_boy: bool, used_names: Dictionary) -> String:
	var first_pool: Array = pool_data["boy_first_names"] if is_boy else pool_data["girl_first_names"]
	for attempt in range(30):
		var full_name: String = str(pool_data["surnames"].pick_random()) + str(first_pool.pick_random())
		if not used_names.has(full_name):
			used_names[full_name] = true
			return full_name
	var base: String = str(pool_data["surnames"].pick_random()) + str(first_pool.pick_random())
	var suffix := 2
	while used_names.has(base + str(suffix)):
		suffix += 1
	var fallback := base + str(suffix)
	used_names[fallback] = true
	return fallback
