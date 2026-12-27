extends SceneTree

const Realm = preload("res://src/realm.gd")
const City = preload("res://src/realm_battle.gd")
const Model = preload("res://src/campaign_model.gd")
const Adapter = preload("res://src/campaign_battle_rules.gd")
const Behavior = preload("res://src/unit_behavior.gd")
const Policies = preload("res://src/policy_state.gd")
const Store = preload("res://src/realm_store.gd")
var failures := 0

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func _initialize():
	var city := City.new(42)
	var ids: Array = city.cfg.factions.map(func(f): return f.id)
	check(city.passives_active() and not city.policies_enabled, "city enables only passives")
	city.phase = "deploy"
	city.round_no = 99
	check(not city.policy_due(0) and not city.choose_policy(0, 0), "city never offers a policy choice")
	for spec in [["victoria", "archer", "reach", 1.05], ["gaul", "rider", "hp", 1.08], ["fusang", "melee", "speed", 1.08], ["khanate", "rider", "speed", 1.08], ["jade", "melee", "speed", 1.06]]:
		city.factions[0] = ids.find(spec[0])
		var troop: int = city.recruits(0).filter(func(k): return Behavior.behavior(city.cfg, city.unit(k)) == spec[1])[0]
		var value: Dictionary = Adapter.new(city, [{"side": 0, "kind": troop}]).stats(0)
		check(is_equal_approx(value[spec[2]], city.unit(troop)[spec[2]] * spec[3]), "combat passive " + spec[0])
	city.factions[0] = ids.find("byzantium")
	var shield: int = city.recruits(0).filter(func(k): return city.unit(k).get("shield", 0) > 0)[0]
	check(is_equal_approx(Adapter.new(city, [{"side": 0, "kind": shield}]).stats(0).hp, city.unit(shield).hp * 1.08), "shield passive")
	city.factions[0] = ids.find("peacock")
	var elite: int = city.recruits(0).filter(func(k): return city.unit(k).tier == 3)[0]
	check(city.price(0, elite) == int(city.unit(elite).cost) - floori(city.unit(elite).cost * 0.08), "elite discount")
	city.policy[0] = 2
	check(is_equal_approx(Adapter.new(city, [{"side": 0, "kind": elite}]).stats(0).hp, city.unit(elite).hp), "city ignores stale tactic selection")
	city.policy[0] = -1
	var saint := Model.new(42)
	saint.faction_passives_enabled = true
	saint.factions = [ids.find("holy_see"), ids.find("holy_see")]
	saint.phase = "deploy"
	saint.versus = true
	var troop: int = saint.recruits(0)[0]
	check(saint.buy(0, troop, Vector2i(12, 6)) == "" and saint.buy(1, troop, Vector2i(2, 6)) == "" and saint.start(), "passive-only battle starts")
	if saint.sim != null:
		check(saint.sim.policy == null and saint.sim.passive_rally_sides == [true, true], "holy see passive without policy combat")
	check(Policies.restore(city, {"faction_passives": true}) and city.passives_active() and not city.policies_enabled, "record restores passive-only rules")
	check(Policies.restore(city, {}) and not city.passives_active(), "old record retains original rules")
	var realm := Realm.new()
	var powers: Array = Realm.ROSTER.map(func(n): return ids[n])
	var pharaoh := powers.find("pharaoh")
	var sultanate := powers.find("sultanate")
	check(realm.income(pharaoh) == realm.base_tax(pharaoh) + 15, "daily river income")
	realm.money[sultanate] = 250
	check(realm.income(sultanate) == realm.base_tax(sultanate) + 25, "daily interest")
	var rhine := powers.find("rhine")
	check(realm.upgrade_cost(rhine) == Realm.TECH_COST[1] - 30, "mobilization discount")
	var coast := powers.find("coast")
	var coast_site := 2 * coast
	var old: int = realm.army[coast_site][0]
	var remaining: Array = realm.army[coast_site].slice(1)
	check(realm.cost(coast_site, remaining) == -floori(realm.catalog.unit(old).cost * 0.9), "old troops refund")
	var zhendan := powers.find("zhendan")
	var tsardom := powers.find("tsardom")
	realm.pick(zhendan)
	realm.source = 2 * zhendan
	realm.dest = 2 * tsardom
	var winning_gold: int = realm.money[zhendan]
	var losing_gold: int = realm.money[tsardom]
	realm.resolve(zhendan)
	check(realm.money[zhendan] == winning_gold + 30 and realm.money[tsardom] == losing_gold + 25, "battle win and loss income")
	realm = Realm.new()
	var north := powers.find("north_sea")
	realm.pick(north)
	realm.source = 2 * north
	realm.dest = 2 * coast
	winning_gold = realm.money[north]
	var enemies: int = realm.army[realm.dest].size()
	realm.resolve(north)
	check(realm.money[north] == winning_gold + mini(30, 5 * enemies), "battle kill income")
	var crowns := powers.find("crowns")
	realm.start_ember(crowns, 1)
	var main: int = realm.kinds(crowns).filter(func(k): return realm.catalog.unit(k).tier == 2)[0]
	var site: int = realm.capitals[crowns]
	var roster: Array = realm.army[site].duplicate()
	check(realm.cost(site, roster + [main, main]) == 2 * realm.catalog.unit(main).cost - 15, "once-per-day main troop discount")
	realm.passive_recruit_day[crowns] = realm.day
	check(realm.cost(site, roster + [main]) == realm.catalog.unit(main).cost, "same-day discount already used")
	var store := Store.new("")
	check(store.save(0, realm), "save daily discount usage")
	var restored := Realm.new()
	check(store.restore(0, restored) and restored.passive_recruit_day[crowns] == realm.day, "reload daily discount usage")
	print("Realm passive failures: ", failures)
	quit(int(failures > 0))
