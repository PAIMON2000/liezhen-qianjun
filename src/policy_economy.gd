extends RefCounted

# Rules shared by the local shop and the host-first replay of both drafts.
# All money is integral. Combat and the score always use the unmodified price.
const QUICK_ROUNDS = preload("res://src/match_options.gd").QUICK_ROUNDS
const WONDER = 0
const ECONOMY = 1
const TACTICS = 2

# Each footprint is a second layer above the army grid, not another company.
const SITES = {
	"victoria": [1, Vector2i(2, 2)],
	"gaul": [1, Vector2i(2, 2)],
	"rhine": [2, Vector2i(2, 3)],
	"north_sea": [1, Vector2i(2, 2)],
	"zhendan": [5, Vector2i(2, 3)],
	"fusang": [1, Vector2i.ONE],
	"khanate": [1, Vector2i.ONE],
	"peacock": [1, Vector2i(2, 2)],
	"pharaoh": [1, Vector2i(2, 2)],
	"jade": [1, Vector2i(4, 6)],
	"crowns": [2, Vector2i(2, 2)],
	"holy_see": [1, Vector2i(2, 2)]
}

static func quick(game) -> bool:
	return int(game.cfg.rounds) == QUICK_ROUNDS

static func mounted(cfg: Dictionary, unit: Dictionary) -> bool:
	return preload("res://src/unit_behavior.gd").behavior(cfg, unit) in ["rider", "skirmish"]

static func passive_income(game, side: int) -> int:
	match game.faction_id(side):
		"pharaoh":
			return 15
		"zhendan":
			return 30 if game.outcome == side else 0
		"tsardom":
			return 25 if game.outcome == 1 - side else 0
		"sultanate":
			return mini(25, 5 * floori(game.gold[side] / 50.0))
		"north_sea":
			var reward := 0
			for f in game.fighters:
				if f.side != side and f.company.alive == 0 and f.get("special", "") == "":
					reward += 5
			if game.policies_enabled and game.policy[side] == ECONOMY and game.outcome == side:
				return mini(30, reward) + 70
			return mini(30, reward)
	return 0

# Payouts use the roster and treasury entering this draft, before any sales,
# upgrades or purchases. This also handles the initial policy choice once.
static func policy_income(game, side: int, target_round: int) -> int:
	if game.policy[side] != ECONOMY:
		return 0
	var age: int = target_round - game.policy_round()
	if age < 0:
		return 0
	var fast := quick(game)
	var count := 0
	match game.faction_id(side):
		"victoria":
			for c in game.armies[side]:
				if game.unit(c.kind).tier == 1:
					count += 1
			return mini(30 if fast else 42, 6 * count)
		"zhendan":
			return 20 if fast else 35
		"fusang":
			for c in game.armies[side]:
				if not mounted(game.cfg, game.unit(c.kind)):
					count += 1
			return mini(40, 5 * count)
		"sultanate":
			return (100 if fast else 160) if age == 0 else 0
		"byzantium":
			return 45 if game.tiers[side] == 3 else 30
		"peacock":
			for c in game.armies[side]:
				if game.unit(c.kind).tier == 3:
					count += 1
			return mini(50, 25 + 5 * count)
		"pharaoh":
			return (75 if fast else 100) if age % 3 == 0 else 0
		"jade":
			if age == 0:
				return 70 if fast else 100
			return 15 if fast else 20
		"crowns":
			return 25 if fast else 35
		"coast":
			return 25 if fast else 40
		"holy_see":
			return 50 if 2 * game.life[side] < int(game.cfg.life) else 25
	return 0

# These offers are flat amounts off the first eligible recruit. Reconstructing
# their owner from roster order makes a draft with undo replayable without an
# extra peer-supplied "discount used" flag.
static func first_discount(game, side: int, kind: int, preview_slot := -1) -> int:
	var unit: Dictionary = game.unit(kind)
	var faction: String = game.faction_id(side)
	if faction == "crowns" and unit.tier == 2:
		var realm = game.get("realm")
		if realm != null and side == 0 and realm.passive_recruit_day[realm.player] == realm.day:
			return 0
		return 15
	if not game.policies_enabled and game.faction_passives_enabled:
		return 0
	var selected: int = game.policy[side] if preview_slot < 0 else preview_slot
	if selected != ECONOMY:
		return 0
	match faction:
		"gaul":
			return 60 if mounted(game.cfg, unit) else 0
		"rhine":
			return 45 if unit.tier == 2 else 0
		"tsardom":
			var age: int = game.round_no - game.policy_round()
			if unit.id == "winter_watch" and age >= 0 and age % 2 == 0:
				return int(unit.cost)
	return 0

static func first_eligible(game, side: int, excluded_id: int = -1, preview_slot := -1) -> Dictionary:
	for c in game.armies[side]:
		if c.round == game.round_no and c.id != excluded_id and not c.get("permanent", false) and first_discount(game, side, c.kind, preview_slot) > 0:
			return c
	return {}

static func price(game, side: int, kind: int, preview_slot := -1) -> int:
	var unit: Dictionary = game.unit(kind)
	var cost := int(unit.cost)
	var faction: String = game.faction_id(side)
	if faction == "peacock" and unit.tier == 3:
		return cost - floori(cost * 0.08)
	var selected: int = game.policy[side] if preview_slot < 0 else preview_slot
	if faction == "khanate" and game.policies_enabled and selected == ECONOMY and mounted(game.cfg, unit):
		return roundi(cost * 0.8)
	var discount := first_discount(game, side, kind, preview_slot)
	if discount > 0 and first_eligible(game, side, -1, preview_slot).is_empty():
		return maxi(0, cost - discount)
	return cost

# A returned discounted purchase transfers its discount to the next qualifying
# company, just as replaying the remaining purchases from scratch would.
static func undo_value(game, side: int, company: Dictionary, apply: bool) -> int:
	var listed := int(game.unit(company.kind).cost)
	var paid := int(company.get("paid", listed))
	if paid < listed and first_discount(game, side, company.kind) > 0:
		var replacement := first_eligible(game, side, company.id)
		if not replacement.is_empty():
			if apply:
				replacement.paid = int(game.unit(replacement.kind).cost) - first_discount(game, side, replacement.kind)
			return listed
	return paid

static func auto_militia(game, side: int) -> bool:
	if game.faction_id(side) != "tsardom" or game.policy[side] != ECONOMY:
		return false
	for kind in game.recruits(side):
		if game.unit(kind).id != "winter_watch" or game.price(side, kind) != 0:
			continue
		if game.armies[side].size() >= game.MAX_COMPANIES:
			return false
		var size: Vector2i = game.footprint_of(kind)
		for slot in game.deployment_cells(kind):
			var cell: Vector2i = slot
			if side == 0:
				cell = game.align_deployment_cell(kind, Vector2(game.COLS - size.x - slot.x, slot.y))
			if game.buy(side, kind, cell) == "":
				return true
	return false

static func valid_site(game, side: int, cell: Vector2i, limit: int) -> bool:
	var size: Vector2i = game.site_size(side)
	# Validate the origin before adding the footprint to avoid integer overflow.
	if cell.x < 0 or cell.y < 0 or cell.x > game.COLS - size.x or cell.y > game.ROWS - size.y:
		return false
	var area := Rect2i(cell, size)
	for index in limit:
		if area.intersects(Rect2i(game.sites[side][index], size)):
			return false
	return true

static func _anchor(game, side: int, size: Vector2i) -> Vector2i:
	var faction: String = game.faction_id(side)
	var front: int = game.COLS - size.x - 2 if side == 0 else 2
	var anchor := Vector2i(front, floori((game.ROWS - size.y) * 0.5))
	if faction in ["fusang", "khanate"]:
		var best := -1
		for c in game.armies[side]:
			var unit: Dictionary = game.unit(c.kind)
			if faction == "khanate" and not mounted(game.cfg, unit):
				continue
			if unit.cost > best:
				best = int(unit.cost)
				anchor = c.cell + game.company_size(c) / 2
	elif faction == "zhendan":
		# Align consecutive wall segments with the largest occupied column.
		var best := -1
		for x in game.COLS - size.x + 1:
			var stripe := Rect2i(x, 0, size.x, game.ROWS)
			var score := -absi(x - front)
			for c in game.armies[side]:
				var box: Rect2i = game.company_rect(c)
				score += stripe.intersection(box).get_area() * 8
			if score > best:
				best = score
				anchor.x = x
	return anchor

static func auto_sites(game, side: int) -> bool:
	var limit: int = game.site_limit(side)
	var size: Vector2i = game.site_size(side)
	var anchor := _anchor(game, side, size)
	var faction: String = game.faction_id(side)
	while game.sites[side].size() < limit:
		var index: int = game.sites[side].size()
		if faction == "zhendan":
			anchor.y = game.DEPLOY_ROW_MARGIN + index * size.y
		elif limit == 2:
			anchor.y = game.DEPLOY_ROW_MARGIN + 3 if index == 0 else game.ROWS - size.y - game.DEPLOY_ROW_MARGIN - 3
		var best := Vector2i(-1, -1)
		var closest := 2147483647
		for x in game.COLS - size.x + 1:
			for y in game.ROWS - size.y + 1:
				var cell := Vector2i(x, y)
				var distance := cell.distance_squared_to(anchor)
				if distance < closest and game.can_place_site(side, cell):
					closest = distance
					best = cell
		if not game.place_site(side, best):
			return false
	return game.placement_complete(side)
