extends RefCounted

## 立场对决（战斗）的纯规则层：不碰 UI、不碰 Dialogic，只算数值。
## 规则与数值全部来自 res://data/battle.json，改数据就能调平衡。
## UI 在 scripts/system/Battle.gd，只有它需要知道长什么样。
##
## 回合流程：
##   双方各出一招（讲道理 / 施压 / 拉拢）-> 比较克制关系 -> 胜方扣败方立场值
##   -> 技能附加效果 -> 任何一方立场值归零立刻结束；否则打满 max_rounds 后比立场值。

const CONFIG_PATH := "res://data/battle.json"

## 结果常量（玩家视角）
const WIN := "win"
const LOSE := "lose"
const DRAW := "draw"

## 全局配置缓存，避免每场战斗都读一次盘
static var _config_cache := {}

var cfg: Dictionary = {}
## [{id, name, beats, desc}]，顺序就是三个出招按钮的顺序
var strategies: Array = []
## 每回合双方的出招，用于 AI 读取玩家的习惯
var player_choices: Array = []
var enemy_choices: Array = []

var player: Dictionary = {}
var enemy: Dictionary = {}
var round_index := 1
var max_rounds := 3
var finished := false
## 胜者："player" / "enemy" / "draw"；未结束为空串
var winner := ""
var end_reason := ""
var last_round: Dictionary = {}
## 战斗过程文本，UI 直接拿去显示
var log_lines: Array = []


#region 配置
################################################################################

## 读取（并缓存）data/battle.json；文件缺失时用一份内置兜底配置，保证战斗不会因此崩掉
static func get_config() -> Dictionary:
	if _config_cache.is_empty():
		var data = null
		if FileAccess.file_exists(CONFIG_PATH):
			var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
			if f != null:
				data = JSON.parse_string(f.get_as_text())
				f.close()
		if data is Dictionary:
			_config_cache = data
		else:
			push_error("[BattleCore] 读取 %s 失败，使用内置兜底配置" % CONFIG_PATH)
			_config_cache = _fallback_config()
	return _config_cache


static func _fallback_config() -> Dictionary:
	return {
		"initial_hp": 5.0,
		"max_rounds": 3,
		"choice_time_limit": 10.0,
		"timeout_strategy": "",
		"base_damage": 1.0,
		"counter_bonus": 1.0,
		"discipline_bonus": 1.0,
		"leader_heal": 0.5,
		"monitor_bonus": 1.0,
		"strategies": [
			{"id": "reason", "name": "讲道理", "beats": "pressure", "desc": "克制「施压」"},
			{"id": "pressure", "name": "施压", "beats": "lure", "desc": "克制「拉拢」"},
			{"id": "lure", "name": "拉拢", "beats": "reason", "desc": "克制「讲道理」"},
		],
		"job_skills": {
			"纪律委员": "discipline", "学习委员": "study",
			"语文组长": "leader", "数学组长": "leader", "大班长": "monitor",
		},
		"skills": {},
		"ai_weights": {},
		"ai_default_weights": {"reason": 0.34, "pressure": 0.33, "lure": 0.33},
		"win_effects": {"reputation": 3.0, "classmate_favor": 2.0},
		"lose_effects": {"reputation": -5.0, "classmate_favor": -3.0},
		"draw_effects": {},
		"result_text": {"player": "你赢了", "enemy": "你输了", "draw": "不分胜负"},
	}


func _reload_config() -> void:
	cfg = get_config()
	strategies = []
	for s in cfg.get("strategies", []):
		if s is Dictionary and str(s.get("id", "")) != "":
			strategies.append(s)
	if strategies.is_empty():
		strategies = _fallback_config()["strategies"]


#endregion


#region 初始化
################################################################################

## config 里可以传的字段（都可省略）：
##   player / enemy: {name, job, skill, hp, max_hp}
##   initial_hp, max_rounds, choice_time_limit
func setup(config: Dictionary = {}) -> void:
	_reload_config()
	player_choices.clear()
	enemy_choices.clear()
	log_lines.clear()
	finished = false
	winner = ""
	end_reason = ""
	round_index = 1
	last_round = {}

	max_rounds = int(config.get("max_rounds", cfg.get("max_rounds", 3)))
	var base_hp := float(config.get("initial_hp", cfg.get("initial_hp", 5.0)))

	player = _make_side(config.get("player", {}), base_hp, "你")
	enemy = _make_side(config.get("enemy", {}), base_hp, "对手")


func _make_side(data: Dictionary, base_hp: float, fallback_name: String) -> Dictionary:
	var job := str(data.get("job", ""))
	var skill := str(data.get("skill", ""))
	# 没显式给技能就按职位查表
	if skill == "":
		skill = str(cfg.get("job_skills", {}).get(job, ""))

	var max_hp := float(data.get("max_hp", base_hp))
	var hp := float(data.get("hp", max_hp))

	# 大班长：开局立场值 +1（上限同步 +1）
	if skill == "monitor":
		var bonus := float(cfg.get("monitor_bonus", 1.0))
		max_hp += bonus
		hp += bonus

	return {
		"name": str(data.get("name", fallback_name)),
		"job": job,
		"skill": skill,
		"skill_name": _skill_name(skill),
		"skill_desc": str(cfg.get("skills", {}).get(skill, {}).get("desc", "")),
		"hp": clampf(hp, 0.0, max_hp),
		"max_hp": max_hp,
	}


## 技能 id -> 显示名（没有技能返回空串）
func _skill_name(skill: String) -> String:
	if skill == "":
		return ""
	return str(cfg.get("skills", {}).get(skill, {}).get("name", skill))


#endregion


#region 查询
################################################################################

func strategy_id(index: int) -> String:
	if index < 0 or index >= strategies.size():
		return ""
	return str(strategies[index].get("id", ""))


func strategy_index(id: String) -> int:
	for i in strategies.size():
		if str(strategies[i].get("id", "")) == id:
			return i
	return -1


func strategy_name(id: String) -> String:
	var i := strategy_index(id)
	if i < 0:
		return id
	return str(strategies[i].get("name", id))


func strategy_desc(id: String) -> String:
	var i := strategy_index(id)
	if i < 0:
		return ""
	return str(strategies[i].get("desc", ""))


## 玩家这一回合的倒计时秒数（<=0 表示不限时）
func get_choice_time_limit() -> float:
	return float(cfg.get("choice_time_limit", 0.0))


## 超时自动出招。配置了 timeout_strategy 就用它，否则随机；返回策略 id
func pick_timeout_strategy() -> String:
	var configured := str(cfg.get("timeout_strategy", ""))
	if strategy_index(configured) >= 0:
		return configured
	return strategy_id(randi() % strategies.size())


## 某个策略是否克制另一个
func beats(a_id: String, b_id: String) -> bool:
	var i := strategy_index(a_id)
	if i < 0:
		return false
	return str(strategies[i].get("beats", "")) == b_id


#endregion


#region 战斗结算
################################################################################

## 结算一回合。p_id / e_id 是双方出的招。返回这一回合的完整信息（给 UI 显示用）。
func resolve_round(p_id: String, e_id: String) -> Dictionary:
	if finished or strategy_index(p_id) < 0 or strategy_index(e_id) < 0:
		return {}

	var round_no := round_index

	var p_beats := beats(p_id, e_id)
	var e_beats := beats(e_id, p_id)

	# 学习委员：出「讲道理」时不会被任何策略克制（最多打平）
	if str(player["skill"]) == "study" and p_id == "reason":
		e_beats = false
	if str(enemy["skill"]) == "study" and e_id == "reason":
		p_beats = false

	var is_draw := not p_beats and not e_beats
	var player_outcome := DRAW
	if p_beats:
		player_outcome = WIN
	elif e_beats:
		player_outcome = LOSE

	var base_dmg := float(cfg.get("base_damage", 1.0))
	var counter_bonus := float(cfg.get("counter_bonus", 1.0))
	var discipline_bonus := float(cfg.get("discipline_bonus", 1.0))
	var leader_heal := float(cfg.get("leader_heal", 0.5))

	# 基础伤害：胜方扣败方，克制再加 1
	var player_loss := 0.0
	var enemy_loss := 0.0
	if p_beats:
		enemy_loss += base_dmg + (counter_bonus if beats(p_id, e_id) else 0.0)
	if e_beats:
		player_loss += base_dmg + (counter_bonus if beats(e_id, p_id) else 0.0)

	var notes: Array = []

	# 纪律委员：出施压且获胜或平局，额外扣对方 1 点
	if str(player["skill"]) == "discipline" and p_id == "pressure" and (p_beats or is_draw):
		enemy_loss += discipline_bonus
		notes.append("你的「咄咄逼人」额外压了对方 %s 点" % _fmt(discipline_bonus))
	if str(enemy["skill"]) == "discipline" and e_id == "pressure" and (e_beats or is_draw):
		player_loss += discipline_bonus
		notes.append("对方的「咄咄逼人」额外压了你 %s 点" % _fmt(discipline_bonus))

	# 扣立场值
	var player_hp_before := float(player["hp"])
	var enemy_hp_before := float(enemy["hp"])
	player["hp"] = maxf(0.0, player_hp_before - player_loss)
	enemy["hp"] = maxf(0.0, enemy_hp_before - enemy_loss)

	# 组长：出拉拢后自身恢复 0.5 点（回复发生在扣血之后，且不超过上限）
	var player_healed := 0.0
	var enemy_healed := 0.0
	if str(player["skill"]) == "leader" and p_id == "lure":
		var before := float(player["hp"])
		player["hp"] = minf(float(player["max_hp"]), before + leader_heal)
		player_healed = float(player["hp"]) - before
	if str(enemy["skill"]) == "leader" and e_id == "lure":
		var before_e := float(enemy["hp"])
		enemy["hp"] = minf(float(enemy["max_hp"]), before_e + leader_heal)
		enemy_healed = float(enemy["hp"]) - before_e
	if player_healed > 0.0:
		notes.append("你的「笼络人心」回复了 %s 点立场" % _fmt(player_healed))
	if enemy_healed > 0.0:
		notes.append("对方的「笼络人心」回复了 %s 点立场" % _fmt(enemy_healed))

	player_choices.append(p_id)
	enemy_choices.append(e_id)

	# 结束判定：任何一方归零立刻停止
	var p_dead: bool = float(player["hp"]) <= 0.0
	var e_dead: bool = float(enemy["hp"]) <= 0.0
	if p_dead and e_dead:
		finished = true
		winner = DRAW
		end_reason = "同归于尽"
	elif p_dead:
		finished = true
		winner = "enemy"
		end_reason = "你的立场值归零"
	elif e_dead:
		finished = true
		winner = "player"
		end_reason = "对方的立场值归零"
	else:
		round_index += 1
		# 打满回合数就比立场值
		if round_index > max_rounds:
			finished = true
			end_reason = "打满 %d 回合" % max_rounds
			if float(player["hp"]) > float(enemy["hp"]):
				winner = "player"
			elif float(enemy["hp"]) > float(player["hp"]):
				winner = "enemy"
			else:
				winner = DRAW

	last_round = {
		"round": round_no,
		"player_strategy": p_id,
		"enemy_strategy": e_id,
		"player_strategy_name": strategy_name(p_id),
		"enemy_strategy_name": strategy_name(e_id),
		"outcome": player_outcome,
		"draw": is_draw,
		"player_loss": player_loss,
		"enemy_loss": enemy_loss,
		"player_heal": player_healed,
		"enemy_heal": enemy_healed,
		"player_hp": float(player["hp"]),
		"enemy_hp": float(enemy["hp"]),
		"player_max_hp": float(player["max_hp"]),
		"enemy_max_hp": float(enemy["max_hp"]),
		"notes": notes,
		"finished": finished,
		"winner": winner,
		"end_reason": end_reason,
	}
	return last_round


## 对手 AI：按职位的出招倾向加权随机，再略微针对玩家最常用的招
func pick_enemy_strategy() -> String:
	var weights := {}
	var default_weights: Dictionary = cfg.get("ai_default_weights", {})
	var own_weights: Dictionary = cfg.get("ai_weights", {}).get(str(enemy.get("job", "")), default_weights)
	for s in strategies:
		var id := str(s.get("id", ""))
		weights[id] = float(own_weights.get(id, 1.0))

	# 玩家最近三回合最常用的招，对手有概率去克制它
	var favorite := most_used_player_strategy()
	if favorite != "" and player_choices.size() >= 2:
		for s in strategies:
			var id := str(s.get("id", ""))
			if str(s.get("beats", "")) == favorite:
				weights[id] = float(weights[id]) * 1.6

	# 自己立场值见底时稍微保守一点（提高克制招的权重）
	if float(enemy.get("hp", 0.0)) <= 1.0 and favorite != "":
		for s in strategies:
			var id := str(s.get("id", ""))
			if str(s.get("beats", "")) == favorite:
				weights[id] = float(weights[id]) * 1.2

	var total := 0.0
	for id in weights:
		total += maxf(0.0, float(weights[id]))
	if total <= 0.0:
		return strategy_id(randi() % strategies.size())

	var roll := randf() * total
	for id in weights:
		roll -= maxf(0.0, float(weights[id]))
		if roll <= 0.0:
			return str(id)
	return strategy_id(strategies.size() - 1)


func most_used_player_strategy() -> String:
	if player_choices.is_empty():
		return ""
	var counts := {}
	for id in player_choices:
		counts[id] = int(counts.get(id, 0)) + 1
	var best := ""
	var best_count := -1
	for id in counts:
		if int(counts[id]) > best_count:
			best_count = int(counts[id])
			best = str(id)
	return best


## 战斗结果对游戏数值的影响（写进 GameState.stats），返回实际改动的字典
func apply_result_effects() -> Dictionary:
	if not finished:
		return {}
	var key := "draw_effects"
	if winner == "player":
		key = "win_effects"
	elif winner == "enemy":
		key = "lose_effects"
	var effects: Dictionary = cfg.get(key, {})
	var applied := {}
	for stat in effects.keys():
		if not GameState.stats.has(stat):
			push_warning("[BattleCore] 结果效果里有未知数值 key「%s」，已跳过" % str(stat))
			continue
		GameState.stats[stat] += float(effects[stat])
		applied[str(stat)] = float(effects[stat])
	return applied


## 结果标题（用于结算面板）
func result_title() -> String:
	var texts: Dictionary = cfg.get("result_text", {})
	if winner == "player":
		return str(texts.get("player", "你赢了"))
	if winner == "enemy":
		return str(texts.get("enemy", "你输了"))
	if winner == DRAW:
		return str(texts.get("draw", "不分胜负"))
	return ""


## 给 UI 用的单回合文本（不依赖 UI 的排版细节）
func format_round(info: Dictionary) -> Array:
	var lines: Array = []
	if info.is_empty():
		return lines
	lines.append("第 %d 回合：你出「%s」，%s 出「%s」"
			% [int(info["round"]), info["player_strategy_name"],
			str(enemy.get("name", "对手")), info["enemy_strategy_name"]])
	if info["draw"]:
		lines.append("  双方打平，立场值不变")
	else:
		if float(info["enemy_loss"]) > 0.0:
			lines.append("  你压制了对方，对方立场值 -%s" % _fmt(float(info["enemy_loss"])))
		if float(info["player_loss"]) > 0.0:
			lines.append("  你被压制，你的立场值 -%s" % _fmt(float(info["player_loss"])))
	for note in info["notes"]:
		lines.append("  · " + str(note))
	lines.append("  当前立场值：你 %s / 对方 %s"
			% [_fmt(float(info["player_hp"])), _fmt(float(info["enemy_hp"]))])
	return lines


## 去掉没意义的小数尾巴：5.0 -> "5"，5.5 -> "5.5"
static func _fmt(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return str(value)


#endregion
