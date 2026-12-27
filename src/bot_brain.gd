extends RefCounted

const Behavior = preload("res://src/unit_behavior.gd")

const DEFAULT_LEVEL := 3
const MAX_LEVEL := 7
const LEVEL_NAMES := ["", "新兵", "学徒", "正规", "老手", "名将", "宗师", "统帅"]
const LEVEL_DETAILS := [
	"",
	"随意应招 · 观察有限 · 指挥迟缓",
	"初步针对 · 科技较慢 · 偶尔突击",
	"完整侦察 · 均衡招募 · 基础应变",
	"针对强化 · 阵型优化 · 主动集火",
	"精算国策 · 快速指挥 · 双重集火",
	"稳定谋划 · 精确针对 · 高频应变",
	"极低误判 · 最优针对 · 三重集火",
]

# Decision quality only: every level uses the same treasury, prices and unit stats.
const PROFILES := [
	{},
	{"observation": 0.25, "noise": 1.8, "counter": 0.35, "placement": 1.8, "seconds": 16, "orders": 1},
	{"observation": 0.55, "noise": 0.95, "counter": 0.7, "placement": 1.1, "seconds": 12, "orders": 1},
	{"observation": 1.0, "noise": 0.45, "counter": 1.0, "placement": 0.65, "seconds": 8, "orders": 1},
	{"observation": 1.0, "noise": 0.22, "counter": 1.35, "placement": 0.35, "seconds": 6, "orders": 1},
	{"observation": 1.0, "noise": 0.1, "counter": 1.7, "placement": 0.16, "seconds": 4, "orders": 2},
	{"observation": 1.0, "noise": 0.04, "counter": 2.0, "placement": 0.06, "seconds": 3, "orders": 2},
	{"observation": 1.0, "noise": 0.0, "counter": 2.3, "placement": 0.0, "seconds": 2, "orders": 3},
]

static func valid_level(value: Variant) -> bool:
	return (value is int or value is float) and value == int(value) and int(value) in range(1, MAX_LEVEL + 1)

static func profile(level: int) -> Dictionary:
	return PROFILES[clampi(level, 1, MAX_LEVEL)]

static func title(level: int) -> String:
	var id := clampi(level, 1, MAX_LEVEL)
	return "第%d阶 · %s" % [id, LEVEL_NAMES[id]]

static func command_interval(level: int, hz: int) -> int:
	return int(profile(level).seconds) * hz

static func choose_policy(game) -> int:
	var level: int = game.ai_difficulty
	if level < 4:
		return game.rng.randi_range(0, 2)
	var faction: String = game.faction_id(1)
	var remaining: int = maxi(0, int(game.cfg.rounds) - game.round_no)
	var scores := [1.0, 0.8 + remaining * 0.12, 1.0]
	if faction in ["victoria", "gaul", "north_sea", "jade", "crowns"]:
		scores[0] += 0.65
	if faction in ["rhine", "sultanate", "byzantium", "peacock", "pharaoh", "coast"]:
		scores[1] += 0.75
	if faction in ["zhendan", "fusang", "khanate"]:
		scores[2] += 0.8
	if game.life[1] * 2 < game.life[0]:
		scores[2] += 0.5
	if level == 4:
		scores[game.rng.randi_range(0, 2)] += 0.35
	var best := 0
	for slot in range(1, 3):
		if scores[slot] > scores[best]:
			best = slot
	return best

static func recruit(game) -> void:
	var level: int = game.ai_difficulty
	var p := profile(level)
	if game.round_no == 1:
		if not game.armies[1].is_empty():
			return
		var opening := _opening_index(game, level)
		if not game._deploy_opening(1, opening):
			return
	var enemy := _observed_enemy(game, float(p.observation))
	var tech_round: int = game.bot_tech_round
	if level == 1:
		tech_round += 2
	elif level == 2:
		tech_round += 1
	if game.tiers[1] == 1 and game.round_no >= tech_round:
		game.upgrade(1)
	elif game.tiers[1] == 2:
		var elite_round := 3 if level >= 3 else (4 if level == 2 else 5)
		var elite_size := 6 if level >= 3 else 8
		var healthy := ceili(int(game.cfg.life) * 0.8)
		if game.round_no >= elite_round and game.armies[1].size() >= elite_size and game.life[1] >= healthy:
			game.bot_saving = game.upgrade(1)
	if game.bot_saving and not game.recruits(1).any(
		func(k): return game.unit(k).tier == 3 and game.price(1, k) <= game.gold[1]):
		return
	while game.armies[1].size() < game.MAX_COMPANIES:
		var best_kind := -1
		var best_score := -INF
		for kind in game.recruits(1):
			if not game.unlocked(1, kind) or game.price(1, kind) > game.gold[1]:
				continue
			var score: float = game.rng.randf_range(0, float(p.noise)) - float(game.price(1, kind)) / 650.0
			score += _recruit_score(game, kind, enemy, float(p.counter), level)
			if score > best_score:
				best_score = score
				best_kind = kind
		if best_kind < 0:
			break
		if not _place(game, best_kind, float(p.placement), level):
			break
		game.bot_saving = false

static func _opening_index(game, level: int) -> int:
	var count: int = game.openings(1).size()
	if level < 5:
		return game.rng.randi_range(0, count - 1)
	var best := 0
	var best_score := -INF
	for index in count:
		var score := 0.0
		var roles := {}
		for entry in game.openings(1)[index].units:
			var unit: Dictionary = game.unit(int(entry[0]))
			var role: String = Behavior.behavior(game.cfg, unit)
			roles[role] = true
			if unit.get("brace", false):
				score += 0.35
			if unit.reach > 100:
				score += 0.3
			if unit.get("shield", 0) > 0:
				score += 0.2
		score += mini(roles.size(), 3) * 0.15
		score += game.rng.randf_range(0.0, 0.12 if level == 5 else 0.03)
		if score > best_score:
			best_score = score
			best = index
	return best

static func _observed_enemy(game, observation: float) -> Dictionary:
	var enemy := {}
	for company in game.previous_player:
		if observation < 1.0 and game.rng.randf() > observation:
			continue
		var seen: Dictionary = game.unit(company.kind)
		var role: String = Behavior.behavior(game.cfg, seen)
		enemy[role] = int(enemy.get(role, 0)) + 1
		if seen.get("shield", 0) > 0:
			enemy["shield"] = int(enemy.get("shield", 0)) + 1
		if seen.reach > 26:
			enemy["ranged"] = int(enemy.get("ranged", 0)) + 1
	return enemy

static func _recruit_score(game, kind: int, enemy: Dictionary, weight: float, level: int) -> float:
	var unit: Dictionary = game.unit(kind)
	var role: String = Behavior.behavior(game.cfg, unit)
	var score := 0.0
	if unit.get("brace", false) and enemy.has("rider"):
		score += 0.32 * weight * mini(2, int(enemy.rider))
	if role == "rider" and enemy.has("ranged"):
		score += 0.32 * weight * mini(2, int(enemy.ranged))
	if unit.get("shield", 0) > 0 and enemy.has("archer"):
		score += 0.22 * weight * mini(2, int(enemy.archer))
	if role in ["direct", "musket"] and enemy.has("shield"):
		score += 0.25 * weight * mini(2, int(enemy.shield))
	if role == "skirmish" and not enemy.has("ranged"):
		score += 0.25 * weight
	if role == "archer":
		score += 0.24
	if unit.tier == 3 and game.bot_saving:
		score += 2.0
	if level >= 4:
		score += int(unit.tier) * 0.045
		if unit.get("never_rout", false):
			score += 0.08 * weight
		if unit.get("splash", 0) > 0 and game.previous_player.size() >= 6:
			score += 0.15 * weight
	var repeat := 0
	for company in game.armies[1]:
		if company.kind == kind:
			repeat += 1
	score -= repeat * (0.33 if level < 5 else 0.25)
	return score

static func _place(game, kind: int, noise: float, level: int) -> bool:
	var best_cell := Vector2i(-1, -1)
	var best_score := -INF
	var unit: Dictionary = game.unit(kind)
	var role: String = Behavior.behavior(game.cfg, unit)
	var faction: String = game.faction_id(1)
	var rot := 1 if faction == "tsardom" and role == "musket" and level >= 4 else 0
	var footprint: Vector2i = game.footprint_of(kind, rot)
	var core: Rect2i = Rect2i(game.legacy_cell_offset(1), game.ORIGINAL_GRID)
	var desired_x: int = core.end.x - footprint.x - 2 if unit.reach > 100 else 2
	var desired_y := float(game.ROWS - footprint.y) * 0.5
	if faction == "gaul" and level >= 4:
		if unit.get("shield", 0) > 0:
			desired_x = 2
		elif role == "rider":
			desired_x = 4
			var riders: int = game.armies[1].filter(func(c): return Behavior.behavior(game.cfg, game.unit(c.kind)) == "rider").size()
			desired_y = float(core.position.y + 1) if riders % 2 == 0 else float(core.end.y - footprint.y - 1)
		elif unit.reach > 100:
			desired_x = core.end.x - footprint.x - 3
	if level >= 4 and not game.previous_player.is_empty() and not (faction == "gaul" and role == "rider"):
		desired_y = 0.0
		for company in game.previous_player:
			desired_y += company.cell.y + game.company_size(company).y * 0.5
		desired_y /= game.previous_player.size()
		desired_y -= footprint.y * 0.5
	var best_in_core := false
	for cell in game.deployment_cells(kind, rot):
		if game.placement_error(1, kind, cell, -1, rot) != "":
			continue
		var in_core := core.encloses(game.deployment_rect(kind, cell, rot))
		var score: float = -absf(cell.x - desired_x) * 0.12 + game.rng.randf() * noise
		if level >= 4:
			score -= absf(cell.y - desired_y) * 0.035
			var nearest := 1000.0
			for company in game.armies[1]:
				var other := Vector2(company.cell) + Vector2(game.company_size(company)) * 0.5
				nearest = minf(nearest, other.distance_to(Vector2(cell)))
			score += minf(nearest, 8.0) * 0.018
		if (in_core and not best_in_core) or (in_core == best_in_core and score > best_score):
			best_score = score
			best_in_core = in_core
			best_cell = cell
	return best_cell.x >= 0 and game.buy(1, kind, best_cell, rot) == ""

static func command(game, side: int = 1) -> void:
	if side not in [0, 1]:
		return
	var p := profile(game.ai_difficulty)
	var attempted := {}
	var remaining := int(p.orders)
	while remaining > 0 and game.cp[side] > 0:
		var before := attempted.size()
		if _command_one(game, game.ai_difficulty, side, attempted):
			remaining -= 1
		elif attempted.size() == before:
			break

static func _command_one(game, level: int, side: int, attempted: Dictionary) -> bool:
	var candidate: Dictionary = {}
	var victim: Dictionary = {}
	var best := 0.0
	for f in game.fighters:
		if f.side != side or f.company.routed >= 0 or not f.company.orders.is_empty() or f.company.charge_through_ticks > 0:
			continue
		if attempted.has(f.unit) or f.get("special", "") == "mirage" or (f.company.evade_ticks > 0 and not f.company.skirmish):
			continue
		var nearest: Dictionary = game._closest(f)
		if nearest.is_empty() or f.company.center.distance_to(nearest.company.center) <= f.company.reach + 40:
			continue
		var preferred: Dictionary = {}
		var priority := 0.0
		for other in game.fighters:
			if other.side == side or other.company.concealed or other.company.routed >= 0 or other.company.alive <= 0:
				continue
			if level < 4:
				if Behavior.behavior(game.cfg, game.unit(f.kind)) != "rider" or not other.company.ranged:
					continue
				if nearest.company.ranged:
					continue
			var score: float = 1.0 - f.company.center.distance_to(other.company.center) / 2000.0
			if level >= 4:
				score = _target_score(game, f, other, level, side)
			if score > priority:
				priority = score
				preferred = other
		# Keep a good existing lock instead of spending stamina on a worse target.
		if priority > best and f.company.focus != preferred.unit:
			best = priority
			candidate = f
			victim = preferred
	if candidate.is_empty():
		return false
	attempted[candidate.unit] = true
	var unit: Dictionary = game.unit(candidate.kind)
	if level >= 4 and game.faction_id(side) == "gaul" and Behavior.behavior(game.cfg, unit) == "rider" \
		and unit.get("cavalry_role", "") == "shock" and victim.company.ranged:
		var direction := 1.0 if side == 0 else -1.0
		var behind: Vector2 = victim.company.center + Vector2(direction * 120.0, 0)
		var crossed: bool = (candidate.company.center.x - victim.company.center.x) * direction > 40.0
		if not crossed and candidate.company.center.distance_to(behind) > 72.0:
			return game.order(side, candidate.id, behind)
	return game.order(side, candidate.id, victim.company.center, false, victim.id)

static func _target_score(game, f: Dictionary, other: Dictionary, level: int, side: int = 1) -> float:
	var unit: Dictionary = game.unit(f.kind)
	var role: String = Behavior.behavior(game.cfg, unit)
	# A mirage is a visible formation, not a purchase of its donor. Use the
	# deployed role and shield for counters. Distance, density and focus
	# still matter, without consulting the illusion's lifetime or damage.
	var target = other.company
	var target_role: String = Behavior.behavior_for_kind(game.cfg, target.kind)
	var score: float = 0.45 - f.company.center.distance_to(other.company.center) / 2200.0
	if other.get("special", "") != "mirage":
		score += float(game.unit(other.kind).cost) / 1400.0
	if role == "rider" and target.ranged:
		score += 1.2
	if unit.get("brace", false) and target_role == "rider":
		score += 0.85
	if role in ["direct", "musket"] and target.shield > 0:
		score += 0.65
	if role == "archer" and target.shield <= 0:
		score += 0.25
	if unit.get("splash", 0) > 0 and other.company.alive >= 6:
		score += 0.4
	if role == "lob" and target_role in ["lob", "cannon"]:
		score += 1.0
	if level >= 5:
		score += 0.45 * (1.0 - float(other.company.alive) / maxf(1.0, float(other.company.total)))
		var focus := 0
		for ally in game.fighters:
			if ally.side == side and ally.company.focus == other.unit:
				focus += 1
		score += mini(focus, 2) * 0.08
	return score
