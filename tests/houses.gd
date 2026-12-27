extends SceneTree

const Realm = preload("res://src/realm.gd")
func _initialize():
	run.call_deferred()

# A defeated house loses the captured capital but keeps its other towns.
func capture_check() -> bool:
	var r = Realm.new()
	r.rng.seed = 91
	r.start_ember(0,1)
	for loser in r.powers():
		if loser == r.player or not r.owner.has(loser): continue
		var capital: int = r.capitals[loser]
		for neighbor in r.paths[capital]:
			var attacker: int = r.owner[neighbor]
			if attacker == loser or r.local_actor(attacker) or r.homeland(attacker) != r.homeland(loser): continue
			var other_capital: int = r.capitals[attacker]
			if neighbor != other_capital:
				r.army[neighbor] = r.army[other_capital]
				r.strength[neighbor] = r.strength[other_capital]
				r.army[other_capital] = []
				r.strength[other_capital] = []
			r.source = neighbor
			r.dest = capital
			r.resolve(attacker)
			return r.owner[capital] == attacker and r.owner.count(attacker) == 6 and r.owner.count(loser) == 4 and r.owner[r.capitals[loser]] == loser
	return false

func run():
	var failures := 0 if capture_check() else 1
	var joined_total := 0
	for level in 3:
		var counts := [0,0,0,0]
		var territory := [0,0,0]
		var attacks := 0
		var takes := 0
		for f in 16:
			var r = Realm.new()
			r.rng.seed = 81221 + 100 * level + f
			r.start_ember(f,level)
			# Even perfect wins and immediate surrender of the black-banner town
			# require more orders than one starting army earns in five days.
			var minimum_ap := 0
			for site in r.owner.size():
				if r.homes[site] != f or r.owner[site] == f: continue
				minimum_ap += 1 if site == r.guard else r.move_cost(site, r.selected)
			if r.forces(f) != 1 or minimum_ap <= 5 * r.DAILY_AP: failures += 1
			for n in r.powers():
				if r.homeland(n)==f: continue
				if r.owner.count(n)!=5 or r.base_tax(n)!=174 or r.army[r.capitals[n]].size()!=4: failures+=1
				var reached=[r.capitals[n]]
				var cursor=0
				while cursor<reached.size():
					for site in r.paths[reached[cursor]]:
						if r.owner[site]==n and site not in reached: reached.append(site)
					cursor+=1
				if reached.size()!=5: failures+=1
			for d in 5:
				r.next_day()
				attacks += r.civil_attacks
				takes += r.civil_takes
				if r.civil_attacks < 1 or r.civil_takes > r.civil_attacks: failures+=1
				if r.day<=5:
					for j in 240:
						if r.homes[j]!=f and r.homeland(r.owner[j])!=r.homes[j]: failures+=1
			if r.day!=6: failures+=1
			for home in 16:
				if home == f: continue
				var holdings: Array = [home,home+19,home+35].map(func(n): return r.owner.count(n))
				var active := holdings.filter(func(n): return n>0).size()
				counts[active] += 1
				var largest: int = holdings.max()
				territory[0 if largest<8 else (1 if largest<12 else 2)] += 1
		joined_total += counts[1]
		print("difficulty ",level," regions by surviving houses ",counts," largest holdings <8 / 8-11 / 12+ ",territory," attacks ",attacks," takes ",takes)
	# A regional unification is possible by conquest, but it should be uncommon in the five-day sample.
	if joined_total > 2: failures += 1
	print("unified regions ",joined_total," / 720; failures ",failures)
	quit(1 if failures else 0)
