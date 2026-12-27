extends RefCounted

const GUARD := 16
const REBEL := 17
const WAITING := 18
const REWARD := 40
const FIRST_REBEL_COMPANIES := 3
const REBEL_COMPANIES := 5
const OBJECTIVES := [
	[32, 29], [43, 49], [2, 4], [5, 7],
	[62, 82], [8, 10], [37, 63], [181, 205],
	[26, 99], [12, 14], [17, 19], [20, 22],
	[24, 229], [47, 213], [64, 166], [50, 109]
]
static func objectives(r) -> Array:
	return OBJECTIVES[r.player].duplicate()

static func begin(r, fixed_goals: bool = false) -> void:
	var goals := objectives(r)
	r.guard = goals[0]
	r.rebel = goals[1]
	var capital: int = r.capitals[r.player]
	if not fixed_goals:
		var candidates: Array = r.paths[capital].filter(func(i): return r.homes[i] == r.player and i != r.rebel)
		r.guard = candidates[r.rng.randi_range(0, candidates.size() - 1)]
	var starters: Array = r.starter(r.player)
	var seats := []
	var fallback := []
	for site in r.owner.size():
		if r.homes[site] != r.player or site in [capital, r.guard, r.rebel]:
			continue
		r.owner[site] = REBEL
		if site in r.paths[capital]:
			continue
		fallback.append(site)
		if r.settlements[site] == r.Settlement.CITY:
			seats.append(site)
	r.owner[r.guard] = GUARD
	r.owner[r.rebel] = REBEL
	_set_army(r, r.guard, starters.slice(0, 2))
	_set_army(r, r.rebel, starters.slice(0, FIRST_REBEL_COMPANIES))
	# Rebel ownership covers several towns, but its field strength is concentrated.
	# Keep the stronger army outside the capital's immediate neighbors.
	if seats.is_empty(): seats = fallback
	var second: int = seats[r.rng.randi_range(0, seats.size() - 1)]
	var troops := starters.duplicate()
	while troops.size() < REBEL_COMPANIES:
		troops.append(starters[r.rng.randi_range(0, starters.size() - 1)])
	_set_army(r, second, troops)
	r.supply[r.player] = maxi(0, r.upkeep(r.player) - r.base_tax(r.player))
	r.supply_days[r.player] = 3
	r.news = "一城起兵 · 逐城平定叛军，欠饷守军可招抚"

static func _clear(r, site: int) -> void:
	r.army[site] = []
	r.strength[site] = []
	r.cells[site] = []
	r.journeys[site] = -1

static func _set_army(r, site: int, troops: Array) -> void:
	r.army[site] = troops
	r.strength[site] = r.full_strength(troops)
	r.cells[site] = []

static func pending(r) -> bool:
	return r.ember and (r.owner.has(GUARD) or r.owner.has(REBEL) or r.owner.has(WAITING))

static func price(r) -> int:
	if r.guard < 0 or r.owner[r.guard] != GUARD:
		return 0
	var value := 0.0
	for i in r.army[r.guard].size():
		var unit = r.catalog.unit(r.army[r.guard][i])
		var alive: int = r.strength[r.guard][i] if i < r.strength[r.guard].size() else int(unit.count)
		value += float(unit.cost) * alive / float(unit.count)
	return ceili(2.0 * value)

static func _finish(r) -> void:
	r.supply[r.player] = 0
	r.supply_days[r.player] = 0
	for site in r.owner.size():
		if r.homes[site] == r.player and r.owner[site] != r.player:
			return
	r.news += " · 家乡统一"

# A battle's winning army is already at site, with its surviving muster.
# A negotiated handover clears the old garrison and charges exactly once.
static func claim(r, site: int, paid: bool) -> bool:
	if not r.ember:
		return false
	if paid:
		if site != r.guard or r.owner[site] != GUARD or r.money[r.player] < price(r):
			return false
		if not r.paths[site].any(func(n): return r.owner[n] == r.player):
			return false
		r.money[r.player] -= price(r)
		r.owner[site] = r.player
		_clear(r, site)
		r.defense.captured(r, site)
		r.news = "%s · 招抚成功" % r.sites[site][0]
	elif r.owner[site] != r.player:
		return false
	elif site == r.guard:
		r.money[r.player] += REWARD
		r.news += " · 获军饷 %d 金" % REWARD
	if not pending(r):
		_finish(r)
	return true

static func advance(r) -> void:
	if not pending(r):
		return
	if r.day == 3 and r.owner[r.rebel] == REBEL and r.army[r.rebel].size() < FIRST_REBEL_COMPANIES + 1:
		var roster: Array = r.army[r.rebel]
		var reinforcements: Array = r.starter(r.player)
		roster.append(reinforcements.back())
		r.strength[r.rebel].append(r.full_strength([reinforcements.back()])[0])
		r.cells[r.rebel] = []
		r.news = "%s · 叛军增援已至" % r.sites[r.rebel][0]
	if r.supply_days[r.player] > 0:
		r.supply[r.player] = maxi(0, r.upkeep(r.player) - r.base_tax(r.player))

static func rescue(r) -> bool:
	if not pending(r) or r.relief_used or r.owner.count(r.player) != 1 or r.forces(r.player) != 0:
		return false
	var capital: int = r.capitals[r.player]
	if capital < 0 or r.owner[capital] != r.player:
		return false
	var starters: Array = r.starter(r.player)
	_set_army(r, capital, [starters[0]])
	r.spent[capital] = true
	r.relief_used = true
	r.news += " · 首都征召一队救济兵"
	return true
