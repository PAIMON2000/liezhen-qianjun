extends SceneTree

const Realm = preload("res://src/realm.gd")
const View = preload("res://src/realm_view.gd")
const Store = preload("res://src/realm_store.gd")
const Battle = preload("res://src/realm_battle.gd")
var failures := 0

class Stub:
	var w := 640.0
	var h := 360.0
	func _leave_world() -> void:
		pass
	func _encounter() -> void:
		pass

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _bearer() -> void:
	var r := Realm.new()
	r.pick(0)
	var pool: Array = r.kinds(0)
	# Two militias outvote one longbow by value share, then price breaks the tie.
	r.army[0] = [pool[0], pool[0], pool[2]]
	_check(r.standard_bearer(0) == pool[0], "largest purchase share carries the banner")
	r.army[0] = [pool[2], pool[1]]
	_check(r.standard_bearer(0) == pool[2], "single most valuable company carries the banner")
	# Force an exact 3:2 price tie independently of live recruitment prices.
	r.catalog.unit(pool[0]).cost = 100
	r.catalog.unit(pool[1]).cost = 150
	r.army[0] = [pool[0], pool[0], pool[0], pool[1], pool[1]]
	_check(r.standard_bearer(0) == pool[1], "a share tie goes to the higher unit price")
	var other := Realm.new()
	other.pick(1)
	var base: Array = other.kinds(1)
	other.army[2] = [base[0], base[2]]
	_check(other.standard_bearer(2) == base[0], "first company wins a full tie")
	r.army[1] = []
	_check(r.standard_bearer(1) == -1, "empty cities have no bearer")

func _understrength_battle() -> void:
	var r := Realm.new()
	r.pick(0)
	r.strength[0] = [3, 10, 10, 10]
	r.march(0, 2)
	var battle := Battle.new()
	battle.prepare(r)
	_check(int(battle.armies[0][0].get("strength", 0)) == 3, "deployment keeps the wounded muster")
	_check(battle.start(), "battle starts with understrength companies")
	_check(battle.sim.army[0].total == 3 and battle.sim.army[0].men.size() == 3, "simulation fields only surviving soldiers")
	_check(battle.sim.army[1].total == 10, "full companies are unaffected")
	var states: Array = battle.realm_result()
	_check(states[0].alive[0] == 3, "survivor report carries the muster")
	# A 30:1 advantage starts a 30-second countdown that only a recovery cancels.
	var sim = battle.sim
	_check(sim.overrun_seconds_left() == -1, "no countdown at even strength")
	sim.counts = [3000, 10]
	sim._overrun_check()
	_check(sim.overrun_seconds_left() == 30, "30:1 starts the countdown")
	sim.counts = [100, 10]
	sim._overrun_check()
	_check(sim.overrun_seconds_left() == -1, "recovering below the ratio cancels the countdown")
	sim.counts = [10, 3000]
	sim._overrun_check()
	sim.tick += 30 * sim.hz
	sim._overrun_check()
	_check(sim.winner == 1 and sim.result == "兵力悬殊 · 敌方胜", "countdown awards the stronger side")
	_check(battle.stalemate_draw([100.0, 90.0]), "realm standoff within fifteen percent is a truce")
	_check(not battle.stalemate_draw([100.0, 50.0]), "a clearly stronger side still wins a standoff")

func _tech() -> void:
	var r := Realm.new()
	r.pick(0)
	var pool: Array = r.kinds(0)
	_check(r.reason(0, [pool[3]]) == "需升本 · 主力", "map recruitment honours the tech tier")
	r.money[0] = 2200
	var edit := Battle.new()
	edit.prepare(r, 0)
	_check(edit.tiers[0] == 1 and edit.upgrade_cost(0) == 1800, "realm mobilization is far pricier than the arena")
	var cell: Vector2i = edit.align_deployment_cell(pool[3], Vector2.ZERO)
	_check(edit.buy(0, pool[3], cell).begins_with("需动员"), "tier two stays locked before mobilization")
	_check(edit.can_upgrade(0) and edit.upgrade(0), "mobilize once for the whole faction")
	_check(edit.tiers[0] == 2 and r.tech[0] == 2 and r.money[0] == 400, "mobilization pays immediately")
	_check(edit.buy(0, pool[3], edit.nearest_deployment_cell(0, pool[3], cell)) == "", "tier two unlocks after mobilization")
	edit.rollback()
	_check(r.tech[0] == 1 and r.money[0] == 2200, "cancelling an edit rolls back mobilization")
	r.tech[0] = 2
	r.money[0] = 4600
	_check(r.upgrade_tech(0) and r.tech[0] == 3 and r.money[0] == 400, "elite mobilization costs 4200")
	_check(not r.upgrade_tech(0), "no fourth tier")
	var scheduled := Realm.new()
	scheduled.pick(0)
	scheduled.day = Realm.AI_TECH_DAYS[1][1] - 1
	scheduled.next_day()
	_check(scheduled.tech[1] == 2 and scheduled.tech[0] == 1, "AI factions mobilize on schedule")

func _replenish() -> void:
	for accept in [true, false]:
		var store := Store.new("")
		var stub := Stub.new()
		var view := View.new(store)
		view.command(stub, "realm_pick_0")
		view.command(stub, "realm_begin")
		var r = view.r
		var cap: int = r.selected
		var dest: int = r.rebel
		var wounded := [3, 10, 10, 10]
		r.strength[cap] = wounded
		r.money[0] = 10
		r.march(cap, dest)
		var battle := Battle.new()
		battle.prepare(r)
		var cost: int = r.replenish_quote(r.army[cap], r.strength[cap])
		_check(cost > 10, "wounded starters need paid reinforcement")
		view.settle(0, false, battle)
		_check(not view.replenish.is_empty() and view.replenish.cost == cost, "victory offers paid reinforcement")
		_check(r.source < 0 and r.owner[dest] == 0, "the map settles before the offer")
		view.command(stub, "realm_replenish_yes" if accept else "realm_replenish_no")
		if accept:
			_check(r.money[0] == 10 - cost and r.money[0] < 0, "reinforcement may overdraw the treasury")
			_check(r.strength[dest] == r.full_strength(r.army[dest]), "paid survivors muster full")
			_check(store.read_slot(0).status == "ready" and store.read_slot(0).money[0] == r.money[0], "an overdrawn treasury still saves")
		else:
			_check(r.money[0] == 10 and r.strength[dest] == wounded, "declining keeps the wounds and the gold")
		_check(view.replenish.is_empty() and view.can_navigate(), "the offer never blocks the map afterwards")

func _initialize() -> void:
	_bearer()
	_understrength_battle()
	_tech()
	_replenish()
	print("Realm muster failures ", failures)
	quit(failures)
