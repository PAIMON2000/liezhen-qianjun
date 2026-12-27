extends RefCounted

# Waves use the calendar day, so a save or a change of control cannot reset a timer.
const INTERVAL = [6, 4, 3]
const FRONTS = [1, 2, 3]
const GARRISON = 4
const PAY_DAYS = 3
const RALLY_INTERVAL = [8, 6, 5]
const RALLY_FRONTS = [1, 2, 3]
const RALLY_STRENGTH = [65, 75, 85]
# Pressure escalates through four stages and only relents well below the city
# count that opened it, so parking one city under a threshold is never optimal.
const STAGE_ENTER = [0, 12, 24, 48, 72]
const STAGE_EXIT = [0, 8, 18, 40, 64]
const STAGE_NAMES = ["城邦", "边境袭扰", "列国联防", "包围网", "全面围剿"]

static func update_stage(r) -> void:
	if r.player < 0: return
	var cities: int = r.owner.count(r.player)
	var stage: int = r.coalition_stage
	while stage < STAGE_ENTER.size() - 1 and cities >= STAGE_ENTER[stage + 1]: stage += 1
	while stage > 0 and cities < STAGE_EXIT[stage]: stage -= 1
	r.coalition_stage = stage

static func active(r) -> bool:
	var cities: int = r.owner.count(r.player)
	return r.player >= 0 and r.coalition_stage >= 3 and cities < r.owner.size()

static func _ready(r) -> bool:
	return active(r) and r.day > r.PROTECTED_DAYS[r.difficulty] \
			and r.source < 0 and not r.milestone and r.end == ""

static func _interval(r) -> int:
	var base: int = INTERVAL[r.difficulty]
	if r.coalition_stage >= 4: return maxi(2, base - 1)
	if r.coalition_stage == 2: return base * 2
	return base * 3 if r.coalition_stage == 1 else base

static func _fronts(r) -> int:
	var base: int = FRONTS[r.difficulty]
	if r.coalition_stage >= 4: return base + 1
	return maxi(1, base - 1) if r.coalition_stage <= 2 else base

static func _garrison(r) -> int:
	if r.coalition_stage >= 4: return GARRISON + 2
	return GARRISON - 2 if r.coalition_stage == 1 else GARRISON

# Early stages only reinforce the border next to the player. Coordinated
# marches begin with the stage-three coalition itself.
static func harass(r) -> void:
	if r.coalition_stage not in [1, 2] or r.source >= 0 or r.milestone or r.strategy_due or r.end != "": return
	if r.day <= r.PROTECTED_DAYS[r.difficulty]: return
	var interval := _interval(r)
	if r.day % interval == 0:
		_aid(r, interval)

# Dictionary keys are faction IDs, values are sites on the proposed routes.
# Rotate the first front, then take the one farthest from all selected fronts.
static func _spread(r, sites: Dictionary, limit: int, turn: int) -> Array:
	var chosen := []
	if sites.is_empty():
		return chosen
	var factions := sites.keys()
	chosen.append(factions[turn % factions.size()])
	while chosen.size() < mini(limit, factions.size()):
		var best := -1
		var widest := -1
		for n in factions:
			if n in chosen:
				continue
			var a = r.sites[sites[n]]
			var nearest := 2147483647
			for other in chosen:
				var b = r.sites[sites[other]]
				var dx: int = a[1] - b[1]
				var dy: int = a[2] - b[2]
				nearest = mini(nearest, dx * dx + dy * dy)
			if nearest > widest:
				best = n
				widest = nearest
		chosen.append(best)
	return chosen

static func rally(r) -> Array:
	if not r.arms_race or r.source >= 0 or r.milestone or r.strategy_due or r.end != "": return []
	var interval: int = RALLY_INTERVAL[r.difficulty]
	if r.day % interval != 0: return []
	var target := int(r.strongest_wage(r.player) * RALLY_STRENGTH[r.difficulty] / 100.0)
	var sites := {}
	for i in r.owner.size():
		var n: int = r.owner[i]
		if r.local_actor(n) or n == r.player or r.spent[i] or not r.paths[i].any(func(j): return r.owner[j] == r.player): continue
		if r.wage(r.army[i]) >= target or (not r.army[i] and r.forces(n) >= r.LIMIT): continue
		if not sites.has(n) or r.wage(r.army[i]) < r.wage(r.army[sites[n]]): sites[n] = i
	var supported := _spread(r,sites,RALLY_FRONTS[r.difficulty],r.day/interval)
	for n in supported:
		var i: int = sites[n]
		var extra := maxi(0,target-r.wage(r.army[i]))
		var deficit := maxi(0,r.upkeep(n)+extra-r.base_tax(n))
		r.supply[n] = maxi(r.supply[n],deficit)
		r.supply_days[n] = PAY_DAYS
		r.money[n] += 64 + extra * 6
		r.reinforce(n,i,target)
	if supported:
		r.news = "群雄整军 · %s等势力扩军" % r.sites[sites[supported[0]]][0]
	return supported

static func _aid(r, interval: int) -> void:
	var garrison := _garrison(r)
	var sites := {}
	for i in r.owner.size():
		var n: int = r.owner[i]
		if r.local_actor(n) or n == r.player or r.army[i].size() >= garrison:
			continue
		if not r.paths[i].any(func(j): return r.owner[j] == r.player):
			continue
		# Prefer topping up one small garrison to raising a second army.
		if not r.army[i]:
			if r.forces(n) >= r.LIMIT or sites.has(n):
				continue
			if r.paths[i].any(func(j): return r.owner[j] == n and r.valid(j, i)):
				continue
		elif sites.has(n) and r.army[sites[n]] and r.army[sites[n]].size() <= r.army[i].size():
			continue
		sites[n] = i
	var supported := _spread(r, sites, _fronts(r), r.day / interval)
	for n in supported:
		var i: int = sites[n]
		var troops: Array = r.starter(n).slice(0, garrison - r.army[i].size())
		var extra: int = r.wage(troops)
		var deficit: int = r.upkeep(n) + extra - r.base_tax(n)
		# Cover at most the new payroll. Banked gold counts toward the three days.
		r.money[n] += clampi(PAY_DAYS * deficit - r.money[n], 0, PAY_DAYS * extra)
		r.army[i].append_array(troops)
		r.strength[i].append_array(r.full_strength(troops))
		r.cells[i] = []
		r.spent[i] = true
	if supported and r.news == "":
		var first: int = sites[supported[0]]
		r.news = "%s · 敌军增援%s" % [STAGE_NAMES[r.coalition_stage], r.sites[first][0]]
		if supported.size() > 1:
			r.news += "等%d城" % supported.size()

# Call once after normal recruitment. A contested destination opens a battle and
# pauses the map, so let the other chosen fronts advance before the encounter.
static func mobilize(r) -> Array:
	if not _ready(r):
		return []
	var interval := _interval(r)
	if r.day % interval == 0:
		_aid(r, interval)
	var sites := {}
	for n in r.powers():
		if r.local_actor(n) or n == r.player or not r.owner.has(n):
			continue
		var move := order(r, n)
		if move:
			sites[n] = move[1]
	var advances := []
	var battles := []
	for n in _spread(r, sites, r.MARCH_BUDGET[r.difficulty], r.day):
		if r.army[sites[n]]:
			battles.append(n)
		else:
			advances.append(n)
	return advances + battles

# Search backwards from empty border cities along friendly roads. Stop at the
# nearest ready army. A blocked or isolated country never attacks another AI.
static func order(r, n: int) -> Array:
	if not _ready(r) or n == r.player or n not in r.powers():
		return []
	var attack := []
	var best := -2147483648
	var queue := []
	var seen := {}
	for i in r.owner.size():
		if r.owner[i] != n:
			continue
		for j in r.paths[i]:
			if r.owner[j] != r.player:
				continue
			if not r.army[i]:
				queue.append(i)
				seen[i] = true
				break
			if not r.valid(i, j):
				continue
			if not r.guarded(j):
				return [i, j]
			# A lone survivor should regroup instead of repeating a hopeless siege.
			var strength: int = r.wage(r.army[i])
			var guard: int = r.defense.power(r,j) if r.ember else r.wage(r.army[j])
			if strength * 2 >= guard and strength - guard > best:
				attack = [i, j]
				best = strength - guard
	if attack:
		return attack
	var cursor := 0
	while cursor < queue.size():
		var target: int = queue[cursor]
		cursor += 1
		for i in r.paths[target]:
			if r.owner[i] != n or seen.has(i):
				continue
			if r.valid(i, target):
				return [i, target]
			seen[i] = true
			if not r.army[i]:
				queue.append(i)
	return []
