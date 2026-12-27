extends SceneTree

const Realm = preload("res://src/realm.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func capture_stage(r, nation: int, count: int) -> void:
	for site in r.sites.size():
		if r.owner.count(nation) >= count: break
		if r.homes[site] != nation or r.owner[site] == nation: continue
		r.owner[site] = nation
		r.army[site] = []
		r.strength[site] = []
		r.cells[site] = []

func _initialize() -> void:
	var baseline := "baseline" in OS.get_cmdline_user_args()
	for nation in 16:
		var r := Realm.new()
		r.rng.seed = 1221
		r.start_ember(nation, 1)
		var capital: int = r.capitals[nation]
		var before: int = r.money[nation]
		var recruit: int = r.kinds(nation).filter(func(k): return int(r.catalog.unit(k).tier) == 1).reduce(func(a,b): return a if r.catalog.unit(a).cost <= r.catalog.unit(b).cost else b)
		var roster: Array = r.army[capital].duplicate()
		roster.append(recruit)
		var bill: int = r.cost(capital, roster)
		var guard_price: int = r.Opening.price(r)
		var guard_tax: int = r.site_tax(r.guard)
		var starter_wage: int = r.upkeep(nation)
		var starter_tax: int = r.base_tax(nation)
		var start_tax: int = r.income(nation)
		check(r.reason(capital,roster) == "", "standard treasury can purchase reinforcement")
		r.recruit(capital,roster)
		check(r.money[nation] == before - bill and r.army[capital] == roster, "actual field army purchase charged once")
		check(r.reason(capital,roster) != "", "cannot repeat recruitment")
		var no_guard_wage: int = r.upkeep(nation)
		var local_guard_count: int = r.defense.base(r,capital).size()
		check(no_guard_wage == r.wage(roster), "local city defenders are not charged field upkeep")
		var prices := [r.upgrade_cost(nation)]
		r.tech[nation] = 2
		prices.append(r.upgrade_cost(nation))
		r.tech[nation] = 1
		print("REALM ", JSON.stringify({"type":"opening","nation":nation,"capital_tax":starter_tax,"startup_income":start_tax,"starter_wage":starter_wage,"start_cash":before,"recruit_price":bill,"post_recruit_wage":no_guard_wage,"post_recruit_cash":r.money[nation],"local_guard_count":local_guard_count,"guard_negotiation_price":guard_price,"guard_tax":guard_tax,"tech_prices":prices}))
		r.day = 6
		r.supply[nation] = 0
		r.supply_days[nation] = 0
		for count in [1,2,5,15]:
			capture_stage(r, nation, count)
			var revenue: int = r.income(nation)
			var upkeep: int = r.upkeep(nation)
			var cash: int = r.money[nation]
			check(r.owner.count(nation) == count, "controlled site ownership count")
			r._pay_day(nation)
			check(r.money[nation] == cash + revenue - upkeep, "real payroll matches displayed income")
			if not baseline and count >= 2: check(revenue > upkeep, "two sites sustain starting reinforcement")
			print("REALM ", JSON.stringify({"type":"stage","nation":nation,"sites":count,"base_tax":r.base_tax(nation),"income":revenue,"upkeep":upkeep,"net":revenue-upkeep,"cash_before":cash,"cash_after":r.money[nation]}))
	print("Realm economy probe failures ",failures)
	quit(int(failures > 0))
