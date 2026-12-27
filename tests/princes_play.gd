extends SceneTree

const Realm = preload("res://src/realm.gd")
const Battle = preload("res://src/realm_battle.gd")
var failures=0

func check(ok,note):
	if not ok:
		push_error(note)
		failures+=1

func _initialize():
	for f in 16:
		var r=Realm.new()
		r.start_ember(f,1)
		r.rng.seed=200+f
		r.money[f]=r.Opening.price(r)+100
		r.target=r.guard
		check(r.enlist_guard(),"enlist")
		r.next_day()
		r.march(r.selected,r.rebel)
		check(r.source>=0 and r.enemy()==17,"rebels")
		r.resolve(f)
		check(r.owner.count(f)==3 and r.owner.count(17)==12,"individual local captures")
		if r.strategy_due: r.choose_strategy(0)
		for turn in 12:
			if r.source>=0: r.resolve(f)
			if r.strategy_due: r.choose_strategy(0)
			if r.day<=5:
				for i in r.owner.size():
					for j in r.paths[i]:
						if r.homes[i]!=r.homes[j]: check(not r.can_enter(i,j),"early foreign")
			r.next_day()
			for n in r.powers():
				if r.owner.has(n):
					check(r.capitals[n]>=0 and r.owner[r.capitals[n]]==n,"capital")
		check(r.day>6,"frontier opens")
	var store=preload("res://src/realm_store.gd").new("")
	var duel=Realm.new()
	duel.start_ember(0,1,true)
	duel.owner[28]=24
	duel.army[28]=duel.starter(24)
	duel.strength[28]=duel.full_strength(duel.army[28])
	duel.day=6
	duel.march(69,28)
	check(duel.enemy()==24,"墨阁")
	check(store.save(0,duel),"save branch encounter")
	var loaded=Realm.new()
	check(store.restore(0,loaded) and loaded.divided and loaded.enemy()==24,"restore branch encounter")
	check(loaded.house_title(24)=="照川墨阁" and loaded.house_title(40)=="照川义军","distinct names")
	var raw=JSON.parse_string(store._memory[0])
	check(raw.version==6,"new version")
	raw.player=24
	store._memory[1]=JSON.stringify(raw)
	check(not store.restore(1,loaded),"reject branch as player")
	raw.player=0
	raw.owner[28]=51
	store._memory[1]=JSON.stringify(raw)
	check(not store.restore(1,loaded),"reject invalid owner")
	duel=loaded
	var b=Battle.new()
	b.prepare(duel)
	check(b.factions[1]==duel.ROSTER[5] and b.start(),"branch troops")
	duel.resolve(0)
	check(duel.owner[28]==0 and duel.owner[duel.guard]==16,"unrelated guard")
	var replay=Realm.new()
	replay.start_ember(0,1)
	replay.rng.seed=91
	for d in 5:
		check(store.save(2,replay) and store.restore(2,loaded),"save and resume local war")
		replay.next_day()
		loaded.next_day()
		check(replay.owner==loaded.owner and replay.capitals==loaded.capitals and replay.money==loaded.money and replay.rng.state==loaded.rng.state,"deterministic continuation")
	# Same slot layout as the version 5 unified campaign.
	var old=Realm.new()
	old.start_ember(0,1)
	old.divided=false
	for list in [old.money,old.reserves,old.capitals,old.tech,old.supply,old.supply_days]:
		list.resize(16)
	for i in old.owner.size():
		if old.owner[i]>=19: old.owner[i]=old.homes[i]
	check(not store.save(1,old),"retired unified campaign cannot save")
	store._write(1, JSON.stringify({"version": 5, "owner": old.owner}))
	check(not store.restore(1,loaded) and store.read_slot(1).status=="retired", "unified saves are retired")
	print("campaign checks ",failures)
	quit(1 if failures else 0)
