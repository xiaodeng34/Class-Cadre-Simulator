extends RefCounted

## 立场对决（战斗）的纯规则层：不碰 UI、不碰 Dialogic，只算数值。
## 规则与数值全部来自 res://data/battle.json，改数据就能调平衡。
## UI 在 scripts/system/Battle.gd，只有它需要知道长什么样。
##
## 回合流程（单挑 / 群战通用）：
##   玩家出一招（讲道理 / 施压 / 拉拢）-> 每个还站着的对手各出一招
##   -> 逐个比较克制关系 -> 玩家压住的人掉立场值；压住玩家的人一起还手
##   -> 技能附加效果 -> 玩家归零或敌方全灭立刻结束；否则打满 max_rounds 比剩余比例。
##
## 群战（enemies.size() > 1）额外规则：
##   · 每个对手有独立的立场值，被打倒（归零）后不再出招
##   · 玩家的一招会同时结算到所有对手身上
##   · 被多人同时压住时，第一个人的伤害按 normal 算，之后每个人只补
##     cfg.extra_enemy_damage（默认 1 点），整回合合计不超过
##     cfg.max_incoming_per_round（默认 4 点），免得被七八个人一秒打穿
##   · 打满回合时按「玩家剩余比例 vs 敌方合计剩余比例」判胜负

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
## 玩家每回合的出招，用于 AI 读取玩家的习惯
var player_choices: Array = []

var player: Dictionary = {}
## 所有对手（单挑时只有 1 个）。多对一时每个对手各有一条独立立场值。
var enemies: Array = []
## 兼容单对手写法：永远和 enemies[0] 是同一份字典（数组/dict 在 GDScript 里按引用共享）
var enemy: Dictionary = {}
## 兼容单对手写法：等于 enemies[0] 的出招记录
var enemy_choices: Array = []

var round_index := 1
var max_rounds := 3
var finished := false
## 胜者："player" / "enemy" / "draw"；未结束为空串
var winner := ""
var end_reason := ""
var last_round: Dictionary = {}
## 战斗过程文本，UI 直接拿去显示
var log_lines: Array = []
## 本场单独的结算效果（事件里可以写 win_effects / lose_effects / draw_effects 覆盖全局配置）
var result_effects_override := {}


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
		"initial_hp": 10.0,
		"max_rounds": 10,
		"choice_time_limit": 10.0,
		"timeout_strategy": "",
		"base_damage": 1.0,
		"counter_bonus": 1.0,
		"discipline_bonus": 1.0,
		"leader_heal": 1.0,
		"monitor_bonus": 2.0,
		"extra_enemy_damage": 1.0,
		"max_incoming_per_round": 4.0,
		"strategies": [
			{"id": "reason", "name": "讲道理", "beats": "pressure", "desc": "克制「施压」"},
			{"id": "pressure", "name": "施压", "beats": "lure", "desc": "克制「拉拢」"},
			{"id": "lure", "name": "拉拢", "beats": "reason", "desc": "克制「讲道理」"},
		],
		"job_skills": {
			"纪律委员": "discipline", "学习委员": "study",
			"语文组长": "leader", "数学组长": "leader", "大班长": "monitor",
			"语文老师": "authority", "数学老师": "authority",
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
##   enemies: [{name, job, skill, hp, max_hp}, ...]  多对手时用这个
##   initial_hp, enemy_hp, max_rounds, choice_time_limit
##   win_effects / lose_effects / draw_effects       本场单独的结算效果
func setup(config: Dictionary = {}) -> void:
	_reload_config()
	player_choices.clear()
	log_lines.clear()
	finished = false
	winner = ""
	end_reason = ""
	round_index = 1
	last_round = {}
	result_effects_override.clear()

	max_rounds = int(config.get("max_rounds", cfg.get("max_rounds", 3)))
	var base_hp := float(config.get("initial_hp", cfg.get("initial_hp", 5.0)))

	player = _make_side(_as_dict(config.get("player")), base_hp, "你")

	# 敌方初始立场值可以单独配：群战时每人通常要低一点，不然一群人根本打不动
	var enemy_base_hp := float(config.get("enemy_hp", base_hp))

	enemies = []
	var raw_enemies = config.get("enemies", null)
	if raw_enemies is Array and not (raw_enemies as Array).is_empty():
		for item in raw_enemies:
			enemies.append(_make_side(_as_dict(item), enemy_base_hp, "对手"))
	elif config.get("enemy") is Dictionary:
		enemies.append(_make_side(config["enemy"], enemy_base_hp, "对手"))
	if enemies.is_empty():
		enemies.append(_make_side({}, enemy_base_hp, "对手"))

	enemy = enemies[0]
	enemy_choices = enemy.get("choices", [])

	for key in ["win_effects", "lose_effects", "draw_effects"]:
		if config.get(key) is Dictionary:
			result_effects_override[key] = (config[key] as Dictionary).duplicate(true)


static func _as_dict(value) -> Dictionary:
	return value if value is Dictionary else {}


func _make_side(data: Dictionary, base_hp: float, fallback_name: String) -> Dictionary:
	var job := str(data.get("job", ""))
	var skill := str(data.get("skill", ""))
	# 没显式给技能就按职位查表
	if skill == "":
		skill = str(cfg.get("job_skills", {}).get(job, ""))

	var max_hp := float(data.get("max_hp", base_hp))
	var hp := float(data.get("hp", max_hp))

	# 大班长 / 老师：开局立场值 +2（上限同步 +2）
	if skill == "monitor" or skill == "authority":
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
		"choices": [],
	}


## 技能 id -> 显示名（没有技能返回空串）
func _skill_name(skill: String) -> String:
	if skill == "":
		return ""
	return str(cfg.get("skills", {}).get(skill, {}).get("name", skill))


#endregion


#region 查询
################################################################################

## 是不是一对多的群战
func is_multi() -> bool:
	return enemies.size() > 1


func enemy_total_hp() -> float:
	var total := 0.0
	for en in enemies:
		total += float(en.get("hp", 0.0))
	return total


func enemy_total_max_hp() -> float:
	var total := 0.0
	for en in enemies:
		total += float(en.get("max_hp", 0.0))
	return total


func living_enemies() -> Array:
	var result := []
	for en in enemies:
		if float(en.get("hp", 0.0)) > 0.0:
			result.append(en)
	return result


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

## 结算一回合。
## p_id 是玩家出的招；e_ids 可以是：
##   字符串 -> 所有对手都用这一招（单挑 / 测试用）
##   数组   -> 按 enemies 的下标逐个对应
## 返回这一回合的完整信息（给 UI 显示用）。
func resolve_round(p_id: String, e_ids) -> Dictionary:
	if finished or strategy_index(p_id) < 0:
		return {}

	var e_list := _normalize_enemy_ids(e_ids)
	if e_list.is_empty():
		return {}

	var base_dmg := float(cfg.get("base_damage", 1.0))
	var counter_bonus := float(cfg.get("counter_bonus", 1.0))
	var discipline_bonus := float(cfg.get("discipline_bonus", 1.0))
	var leader_heal := float(cfg.get("leader_heal", 0.5))
	var extra_enemy_damage := float(cfg.get("extra_enemy_damage", 1.0))
	var max_incoming := float(cfg.get("max_incoming_per_round", 4.0))

	var round_no := round_index
	var player_skill := str(player["skill"])

	var player_loss := 0.0
	var enemy_loss := 0.0
	var player_healed := 0.0
	var enemy_healed := 0.0
	## 玩家技能额外造成的固定伤害（纪律委员的「咄咄逼人」）
	var player_disc_extra := 0.0
	## 每个对手打中玩家的基础伤害（0 = 没打中），后面要按人数缩放
	var incoming_hits: Array = []
	## 对手技能额外造成的固定伤害（纪律委员 / 老师的「咄咄逼人」）
	var incoming_extras := 0.0
	var notes: Array = []
	var details: Array = []
	var first_p_beats := false
	var first_e_beats := false

	for i in enemies.size():
		var en: Dictionary = enemies[i]
		var e_id := str(e_list[i]) if i < e_list.size() else ""
		var detail := {
			"name": str(en.get("name", "对手")),
			"job": str(en.get("job", "")),
			"strategy": e_id,
			"strategy_name": strategy_name(e_id) if e_id != "" else "—",
			"beaten": false,
			"beats_player": false,
			"loss": 0.0,
			"heal": 0.0,
			"hp": float(en.get("hp", 0.0)),
			"max_hp": float(en.get("max_hp", 0.0)),
		}
		details.append(detail)

		# 已经被打倒的对手不再出招，也不再挨打
		if float(en.get("hp", 0.0)) <= 0.0:
			detail["strategy_name"] = "—"
			continue
		if e_id == "" or strategy_index(e_id) < 0:
			return {}

		var p_beats := beats(p_id, e_id)
		var e_beats := beats(e_id, p_id)

		# 学习委员：出「讲道理」时不会被任何策略克制（最多打平）
		if player_skill == "study" and p_id == "reason":
			e_beats = false
		if str(en.get("skill", "")) == "study" and e_id == "reason":
			p_beats = false

		if i == 0:
			first_p_beats = p_beats
			first_e_beats = e_beats

		var is_draw_this := not p_beats and not e_beats
		detail["beaten"] = p_beats
		detail["beats_player"] = e_beats

		# 玩家这一招对这个对手造成的伤害
		var dmg_out := 0.0
		if p_beats:
			dmg_out += base_dmg + counter_bonus

		# 纪律委员 / 老师：出施压且没输，额外扣对方 1 点
		if (player_skill == "discipline" or player_skill == "authority") \
				and p_id == "pressure" and (p_beats or is_draw_this):
			dmg_out += discipline_bonus
			player_disc_extra += discipline_bonus

		# 对手的纪律委员 / 老师技能：额外压玩家 1 点
		var enemy_skill := str(en.get("skill", ""))
		if (enemy_skill == "discipline" or enemy_skill == "authority") \
				and e_id == "pressure" and (e_beats or is_draw_this):
			incoming_extras += discipline_bonus
			if is_multi():
				notes.append("「%s」的「咄咄逼人」额外压了你 %s 点"
						% [str(en.get("name", "对手")), _fmt(discipline_bonus)])

		# 扣这个对手的立场值
		enemy_loss += dmg_out
		detail["loss"] = dmg_out
		en["hp"] = maxf(0.0, float(en.get("hp", 0.0)) - dmg_out)

		# 记下这个对手打中玩家的基础伤害（多打一时后面再缩放）
		if e_beats:
			incoming_hits.append(base_dmg + counter_bonus)
		else:
			incoming_hits.append(0.0)

		# 组长 / 拉拢：回复自身立场值（回复发生在扣血之后，且不超过上限）
		if enemy_skill == "leader" and e_id == "lure":
			var before := float(en["hp"])
			en["hp"] = minf(float(en["max_hp"]), before + leader_heal)
			var healed := float(en["hp"]) - before
			enemy_healed += healed
			detail["heal"] = healed

		detail["hp"] = float(en["hp"])
		en["choices"].append(e_id)

	if not is_multi():
		# 单挑：和以前完全一致（第一个（也是唯一一个）对手的固定附加伤害直接累加）
		player_loss = 0.0
		for v in incoming_hits:
			player_loss += float(v)
		player_loss += incoming_extras
		if max_incoming > 0.0:
			player_loss = minf(player_loss, max_incoming)
	else:
		# 群战：第一个压住你的人按正常伤害算，之后每多一个人只补一点
		var hit_count := 0
		for v in incoming_hits:
			if float(v) <= 0.0:
				continue
			if hit_count == 0:
				player_loss += float(v)
			else:
				player_loss += extra_enemy_damage
			hit_count += 1
		player_loss += incoming_extras
		var uncapped := player_loss
		if max_incoming > 0.0:
			player_loss = minf(player_loss, max_incoming)
		if uncapped > player_loss + 0.001:
			notes.append("围上来的人太多，你这一回合最多只能被压 %s 点" % _fmt(player_loss))

	# 先结算玩家受到的伤害
	var player_hp_before := float(player["hp"])
	player["hp"] = maxf(0.0, player_hp_before - player_loss)

	# 玩家组长 / 拉拢：回复自身立场值（回复发生在扣血之后，和以前一致）
	if player_skill == "leader" and p_id == "lure":
		var before_p := float(player["hp"])
		player["hp"] = minf(float(player["max_hp"]), before_p + leader_heal)
		player_healed = float(player["hp"]) - before_p
		if player_healed > 0.0:
			notes.append("你的「笼络人心」回复了 %s 点立场" % _fmt(player_healed))

	if enemy_healed > 0.0 and not is_multi():
		notes.append("对方的「笼络人心」回复了 %s 点立场" % _fmt(enemy_healed))
	if player_disc_extra > 0.0:
		if is_multi():
			notes.append("你的「咄咄逼人」额外多压了对方共 %s 点" % _fmt(player_disc_extra))
		else:
			notes.append("你的「咄咄逼人」额外压了对方 %s 点" % _fmt(player_disc_extra))
	if not is_multi() and incoming_extras > 0.0:
		notes.append("对方的「咄咄逼人」额外压了你 %s 点" % _fmt(incoming_extras))

	player_choices.append(p_id)

	# 结果判定：单挑沿用「谁克制谁」，群战按这一回合双方的净损失
	var player_outcome := DRAW
	if not is_multi():
		if first_p_beats:
			player_outcome = WIN
		elif first_e_beats:
			player_outcome = LOSE
	else:
		if player_loss < enemy_loss:
			player_outcome = WIN
		elif player_loss > enemy_loss:
			player_outcome = LOSE

	# 结束判定：玩家归零 / 对手全灭 立刻停止
	var p_dead: bool = float(player["hp"]) <= 0.0
	var all_enemy_dead := true
	for en in enemies:
		if float(en.get("hp", 0.0)) > 0.0:
			all_enemy_dead = false
			break

	if p_dead and all_enemy_dead:
		finished = true
		winner = DRAW
		end_reason = "同归于尽"
	elif p_dead:
		finished = true
		winner = "enemy"
		end_reason = "你的立场值归零"
	elif all_enemy_dead:
		finished = true
		winner = "player"
		end_reason = "对方全员的立场值归零" if is_multi() else "对方的立场值归零"
	else:
		round_index += 1
		# 打满回合数就比剩余比例（单挑时双方上限相同，等价于比血量）
		if round_index > max_rounds:
			finished = true
			end_reason = "打满 %d 回合" % max_rounds
			var p_ratio := float(player["hp"]) / maxf(1.0, float(player["max_hp"]))
			var e_ratio := enemy_total_hp() / maxf(1.0, enemy_total_max_hp())
			if p_ratio > e_ratio:
				winner = "player"
			elif e_ratio > p_ratio:
				winner = "enemy"
			else:
				winner = DRAW

	last_round = {
		"round": round_no,
		"player_strategy": p_id,
		"enemy_strategy": e_list[0],
		"player_strategy_name": strategy_name(p_id),
		"enemy_strategy_name": strategy_name(e_list[0]),
		"enemy_strategies": e_list,
		"outcome": player_outcome,
		"draw": not first_p_beats and not first_e_beats,
		"player_loss": player_loss,
		"enemy_loss": enemy_loss,
		"player_heal": player_healed,
		"enemy_heal": enemy_healed,
		"player_hp": float(player["hp"]),
		"enemy_hp": float(enemy.get("hp", 0.0)),
		"player_max_hp": float(player["max_hp"]),
		"enemy_max_hp": float(enemy.get("max_hp", 0.0)),
		"enemy_total_hp": enemy_total_hp(),
		"enemy_total_max_hp": enemy_total_max_hp(),
		"enemies": details,
		"notes": notes,
		"finished": finished,
		"winner": winner,
		"end_reason": end_reason,
	}
	return last_round


## 把 e_ids 统一成「每个对手一项」的字符串数组
func _normalize_enemy_ids(e_ids) -> Array:
	var result := []
	if e_ids is String or e_ids is StringName:
		for _i in enemies.size():
			result.append(str(e_ids))
	elif e_ids is Array:
		for i in enemies.size():
			if i < (e_ids as Array).size():
				result.append(str(e_ids[i]))
			elif not (e_ids as Array).is_empty():
				result.append(str(e_ids[(e_ids as Array).size() - 1]))
			else:
				result.append("")
	return result


## 对手 AI（第 index 个对手）：按职位的出招倾向加权随机，再略微针对玩家最常用的招
func pick_enemy_strategy(index := 0) -> String:
	if index < 0 or index >= enemies.size():
		index = 0
	var en: Dictionary = enemies[index]
	# 已经倒下的人不出招
	if float(en.get("hp", 0.0)) <= 0.0:
		return ""

	var weights := {}
	var default_weights: Dictionary = cfg.get("ai_default_weights", {})
	var own_weights: Dictionary = cfg.get("ai_weights", {}).get(str(en.get("job", "")), default_weights)
	for s in strategies:
		var id := str(s.get("id", ""))
		weights[id] = float(own_weights.get(id, 1.0))

	# 玩家最近几回合最常用的招，对手有概率去克制它
	var favorite := most_used_player_strategy()
	if favorite != "" and player_choices.size() >= 2:
		for s in strategies:
			var id := str(s.get("id", ""))
			if str(s.get("beats", "")) == favorite:
				weights[id] = float(weights[id]) * 2.0

	# 自己立场值见底时稍微保守一点（提高克制招的权重）
	if float(en.get("hp", 0.0)) <= 1.0 and favorite != "":
		for s in strategies:
			var id := str(s.get("id", ""))
			if str(s.get("beats", "")) == favorite:
				weights[id] = float(weights[id]) * 1.5

	return _weighted_pick(weights)


## 所有还站着的对手这一回合各出什么招（按 enemies 下标对齐，倒下的给空串）
func pick_enemy_strategies() -> Array:
	var result := []
	for i in enemies.size():
		result.append(pick_enemy_strategy(i))
	return result


func _weighted_pick(weights: Dictionary) -> String:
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
	return _most_used(player_choices)


static func _most_used(choices: Array) -> String:
	if choices.is_empty():
		return ""
	var counts := {}
	for id in choices:
		counts[id] = int(counts.get(id, 0)) + 1
	var best := ""
	var best_count := -1
	for id in counts:
		if int(counts[id]) > best_count:
			best_count = int(counts[id])
			best = str(id)
	return best


## 战斗结果对游戏数值的影响（写进 GameState.stats），返回实际改动的字典。
## 事件里给这场对决写了 win_effects / lose_effects / draw_effects 时优先用事件里的。
func apply_result_effects() -> Dictionary:
	if not finished:
		return {}
	var key := "draw_effects"
	if winner == "player":
		key = "win_effects"
	elif winner == "enemy":
		key = "lose_effects"
	var effects: Dictionary = result_effects_override.get(key, cfg.get(key, {}))
	var applied := {}
	for stat in effects.keys():
		if not GameState.stats.has(stat):
			push_warning("[BattleCore] 结果效果里有未知数值 key「%s」，已跳过" % str(stat))
			continue
		GameState.modify_stat(str(stat), float(effects[stat]))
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

	if not is_multi():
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

	# 群战：逐个对手报一遍，再报总账
	lines.append("第 %d 回合：你出「%s」，%d 个对手各自出招"
			% [int(info["round"]), info["player_strategy_name"], enemies.size()])
	for detail in info["enemies"]:
		var tag := ""
		if bool(detail["beaten"]):
			tag = " → 被你压住，-%s" % _fmt(float(detail["loss"]))
		elif bool(detail["beats_player"]):
			tag = " → 压住了你"
		elif float(detail["hp"]) <= 0.0:
			tag = "（已出局）"
		lines.append("  · %s 出「%s」%s（对方立场 %s / %s）"
				% [str(detail["name"]), str(detail["strategy_name"]), tag,
				_fmt(float(detail["hp"])), _fmt(float(detail["max_hp"]))])
	if float(info["player_loss"]) > 0.0:
		lines.append("  你被围住，你的立场值 -%s" % _fmt(float(info["player_loss"])))
	if float(info["enemy_loss"]) > 0.0:
		lines.append("  你逐个顶回去，敌方立场值合计 -%s" % _fmt(float(info["enemy_loss"])))
	for note in info["notes"]:
		lines.append("  · " + str(note))
	lines.append("  当前立场值：你 %s / %s ｜ 敌方合计 %s / %s"
			% [_fmt(float(info["player_hp"])), _fmt(float(info["player_max_hp"])),
			_fmt(float(info["enemy_total_hp"])), _fmt(float(info["enemy_total_max_hp"]))])
	return lines


## 去掉没意义的小数尾巴：5.0 -> "5"，5.5 -> "5.5"
static func _fmt(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return str(value)


#endregion
