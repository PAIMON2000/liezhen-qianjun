extends SceneTree

const Realm = preload("res://src/realm.gd")
const Store = preload("res://src/realm_store.gd")
const Battle = preload("res://src/realm_battle.gd")
var failures := 0

func check(value, note):
	if not value:
		push_error(note)
		failures += 1

func _initialize():
	run.call_deferred()

# Resolve each remaining home settlement individually, holding the date fixed to
# isolate territory ownership from AI turns and daily recovery.
func clear_home(r):
	while r.owner.has(17):
		if r.strategy_due: r.choose_strategy(0)
		var a: int = r.selected
		var route := []
		for i in r.owner.size():
			if r.owner[i] != 17: continue
			route = r.route(a, i)
			if route.size() > 1: break
		if route.size() < 2:
			check(false, "remaining rebel reachable")
			return
		r.action_points[a] = 3
		r.spent[a] = false
		var before: int = r.owner.count(r.player)
		var target: int = route[1]
		var hostile: bool = r.owner[target] == 17
		r.march(a, target)
		if r.source >= 0: r.resolve(r.player)
		check(r.selected == target and r.owner.count(r.player) == before + int(hostile), "one city per conquest")
		if r.selected != target: return

func run():
	var store = Store.new("")
	var old = Realm.new()
	old.pick(0)
	check(not store.save(1,old),"classic save rejected")
	store._write(1, JSON.stringify({"version": 4, "owner": old.owner}))
	var sampled_guards := {}
	for seed in range(12):
		var sample = Realm.new()
		sample.rng.seed = seed
		sample.start_ember(0,1)
		sampled_guards[sample.guard] = true
		var repeat = Realm.new()
		repeat.rng.seed = seed
		repeat.start_ember(0,1)
		check(sample.owner==repeat.owner and sample.army==repeat.army,"seeded rebel placement")
		check(store.save(0,sample) and store.restore(0,repeat) and sample.owner==repeat.owner and sample.army==repeat.army,"rebel placement survives save")
	check(sampled_guards.size()>1,"random territorial assignment")
	for f in 16:
		for negotiate in [true,false]:
			var r = Realm.new()
			r.start_ember(f,f%3)
			var cap = r.selected
			check(r.base_tax(f)==54 and r.site_tax(cap)==54,"original capital tax")
			check(r.base_tax(f)>r.upkeep(f),"capital supports the starting field army")
			check(r.owner.size()==240 and r.owner.count(f)==1 and r.forces(f)==1,"one capital")
			for n in 16:
				if n!=f:
					for house in [n,n+19,n+35]:
						check(r.owner.count(house)==5 and r.base_tax(house)==174,"three houses per AI region")
			check(r.valid(cap,r.guard) and r.valid(cap,r.rebel),"adjacent objectives")
			check(r.owner.count(16)==1 and r.owner.count(17)==13 and not r.owner.has(18), "all home cities occupied")
			var rebel_armies := 0
			for i in r.owner.size():
				if r.owner[i]!=17: continue
				if r.army[i]:
					rebel_armies += 1
					if i == r.rebel:
						check(r.army[i].size()==r.Opening.FIRST_REBEL_COMPANIES and r.wage_at(i)<r.wage_at(cap), "first rebel weaker than starter")
					else:
						check(r.army[i].size()==r.Opening.REBEL_COMPANIES and r.wage_at(i)>r.wage_at(cap), "second rebel stronger than starter")
						check(i not in r.paths[cap], "stronger rebel away from the capital")
					check(r.move_cost(i,cap)==2, "guarded territory costs battle")
				else:
					check(not r.guarded(i) and r.move_cost(i,cap)==1, "empty rebel territory costs a move")
				for j in r.paths[i]: check(not r.can_enter(i,j), "stationary rebels")
			check(rebel_armies==2,"only two rebel armies")
			var quote: int = r.Opening.price(r)
			var expected: int = 0
			for k in r.army[r.guard]: expected += 2 * int(r.catalog.unit(k).cost)
			check(quote == expected, "double purchase value")
			if negotiate:
				r.money[f] = quote - 1
				r.target = r.guard
				check(not r.enlist_guard() and r.remaining(cap)==3 and r.owner[r.guard]==16, "cannot afford")
				r.money[f] = quote + 100
			var gold = r.money[f]
			if negotiate:
				r.target = r.guard
				check(r.enlist_guard() and r.money[f]==gold-quote,"pay once")
				check(not r.enlist_guard(),"no repeat")
			else:
				r.march(cap,r.guard)
				check(r.source==cap and r.enemy()==16,"guard battle")
				check(store.save(0,r),"save guard")
				var copy = Realm.new()
				check(store.restore(0,copy) and copy.ember and copy.dest==r.guard,"guard restore")
				check(not store.restore(1,copy) and store.read_slot(1).status=="retired","retire legacy")
				r.resolve(f)
				check(r.money[f]>=gold+40,"reward")
			check(r.owner.count(f)==2,"single capture")
			r.next_day()
			if not negotiate:
				r.march(r.guard,cap)
				r.next_day()
				check(r.army[r.rebel].size()==r.Opening.FIRST_REBEL_COMPANIES+1,"reinforcement")
			r.march(cap,r.rebel)
			check(r.source==cap and r.enemy()==17,"rebel battle")
			check(store.save(0,r),"save rebel")
			var loaded = Realm.new()
			check(store.restore(0,loaded) and loaded.dest==r.rebel,"load rebel")
			var battle = Battle.new()
			battle.prepare(loaded)
			check(battle.start(),"deploy")
			loaded.resolve(f)
			check(loaded.owner.count(f)==3 and loaded.owner.count(17)==12,"no automatic allegiance")
			clear_home(loaded)
			check(loaded.owner.count(f)==15 and not loaded.Opening.pending(loaded),"unified")
			check(not loaded.arms_race,"local battle should not start arms race")
			if loaded.strategy_due: loaded.choose_strategy(0)
			var major_count := 0
			for i in loaded.owner.size():
				if loaded.owner[i] != f: continue
				if loaded.settlements[i] == Realm.Settlement.CITY:
					major_count += 1
					check(loaded.site_tax(i)==54,"major revenue")
				else:
					check(loaded.site_tax(i)==30,"minor revenue")
			check(major_count==3 and loaded.base_tax(f)==522,"three cities yield 162 of 522 tax")
			check(loaded.income(f)>=15*Realm.TAX,"unified towns pay tax during truce")
			var expected_gold = loaded.money[f]+loaded.income(f)-loaded.upkeep(f)
			loaded.next_day()
			check(loaded.money[f]==expected_gold,"truce includes tax and wages")
			while loaded.day<5 and loaded.source<0 and not loaded.strategy_due and not loaded.end:
				loaded.next_day()
			check(loaded.day==5 and loaded.source<0 and loaded.owner.count(f)==15,"truce")
			var border = []
			for i in loaded.sites.size():
				if loaded.owner[i]!=f: continue
				for j in loaded.paths[i]:
					if loaded.owner[j]!=f:
						border.append([i,j])
						check(not loaded.can_enter(j,i) and not loaded.can_enter(i,j),"both borders closed")
			check(store.save(0,loaded) and store.restore(0,r) and r.owner==loaded.owner,"unified restore")
			expected_gold = r.money[f]+r.income(f)-r.upkeep(f)
			r.next_day()
			check(r.money[f]==expected_gold,"day five settles normally")
			check(r.day==6 and not border.is_empty() and r.can_enter(border[0][1],border[0][0]),"open frontier")
	var legacy_waiting = Realm.new()
	legacy_waiting.start_ember(0,1)
	var former: int = legacy_waiting.owner.find(17)
	if former == legacy_waiting.rebel: former = legacy_waiting.owner.find(17, former+1)
	legacy_waiting.owner[former] = 18
	legacy_waiting.army[former] = []
	legacy_waiting.strength[former] = []
	check(store.save(0,legacy_waiting) and store.restore(0,old), "old waiting save loads")
	check(old.owner[former]==17 and not old.guarded(former) and not old.owner.has(18), "old waiting city becomes rebel territory without an extra army")
	var guard_unit = old.catalog.unit(old.army[old.guard][0])
	old.strength[old.guard][0] = 1
	var wounded_value: int = ceili(2.0 * guard_unit.cost / guard_unit.count + 2.0 * old.catalog.unit(old.army[old.guard][1]).cost)
	check(old.Opening.price(old)==wounded_value, "wounded price")
	var taxes = Realm.new()
	taxes.start_ember(0,0)
	check(taxes.settlements.count(Realm.Settlement.CITY)==48,"48 named cities")
	check(taxes.settlements.count(Realm.Settlement.FERRY)==16,"16 ferry endpoints")
	var chart = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/chart.json"))
	var land_count := 0
	var ferry_count := 0
	for edge in chart.roads:
		var a := int(edge[0])
		var b := int(edge[1])
		check(taxes.paths[a].count(b)==1 and taxes.paths[b].count(a)==1,"unique reciprocal link")
		if not edge[2]:
			land_count += 1
		if edge[2]:
			ferry_count += 1
			for endpoint in [edge[0], edge[1]]:
				check(taxes.settlements[int(endpoint)]==Realm.Settlement.FERRY,"ferry endpoint")
	check(land_count==572 and ferry_count==8,"shared borders plus existing ferry crossings")
	var border_game = Realm.new()
	border_game.start_ember(0,1)
	border_game.owner = border_game.homes.duplicate()
	border_game.owner[28] = 1
	border_game.army[28] = []
	border_game.strength[28] = []
	check(not border_game.valid(69,28),"protection still applies to new borders")
	border_game.day = 6
	check(border_game.valid(69,28) and border_game.route(69,28)==[69,28],"attack through a newly shared border")
	check(not border_game.valid(69,83) and 83 in border_game.paths[27],"no cross-water shortcut")
	border_game.defense.captured(border_game,28) # freshly conquered, no local companies yet
	border_game.march(69,28)
	check(border_game.owner[28]==0 and border_game.remaining(28)==2,"adjacent occupation costs a move")
	taxes.owner = taxes.homes.duplicate()
	for i in taxes.owner.size():
		if taxes.owner[i]!=0: continue
		taxes.owner[i] = 1
		check(taxes.base_tax(0)==522-taxes.site_tax(i) and taxes.base_tax(1)==522+taxes.site_tax(i),"captured tax")
		taxes.owner[i] = 0
	var stalled = Realm.new()
	stalled.start_ember(0,0)
	# A deliberately over-budget field army still receives opening payroll aid.
	var capital: int = stalled.selected
	while stalled.upkeep(0) <= Realm.MAJOR_TAX:
		stalled.army[capital].append(stalled.starter(0)[0])
	stalled.strength[capital] = stalled.full_strength(stalled.army[capital])
	stalled.next_day()
	stalled.next_day()
	check(stalled.upkeep(0)>Realm.MAJOR_TAX and stalled.income(0)==stalled.upkeep(0),"day three covers wages")
	stalled.next_day()
	check(stalled.day==4 and stalled.income(0)==Realm.MAJOR_TAX,"day four ends opening aid")
	var transition = Realm.new()
	transition.start_ember(0,1)
	transition.day = 5
	transition.next_day()
	check(transition.day == 6 and transition.news.contains("外战开放"),"day six announces foreign wars")
	# Use a fresh, undefended ferry. The day-six AI may already have moved here.
	# Three consecutive adjacent orders, including a mid-turn checkpoint.
	var run_ap = Realm.new()
	run_ap.start_ember(0,1)
	run_ap.day = 6
	for i in [29,135,165]:
		run_ap.owner[i] = 0
		run_ap.army[i] = []
		run_ap.strength[i] = []
	run_ap.march(69,29)
	check(run_ap.remaining(29)==2 and run_ap.remaining(69)==0,"points travel with army")
	var ap_store = Store.new("")
	var resume = Realm.new()
	check(ap_store.save(0,run_ap) and ap_store.restore(0,resume) and resume.remaining(29)==2,"resume two points")
	var legacy = JSON.parse_string(ap_store._read(0))
	legacy.erase("action_points")
	legacy.erase("reserve_ap")
	legacy.spent[29]=true
	ap_store._write(0,JSON.stringify(legacy))
	check(ap_store.restore(0,resume) and resume.remaining(29)==0,"old spent army stays spent")
	legacy.spent[29]=false
	ap_store._write(0,JSON.stringify(legacy))
	check(ap_store.restore(0,resume) and resume.remaining(29)==3,"old ready army receives three points")
	run_ap.march(29,135)
	check(run_ap.remaining(135)==1 and run_ap.valid(135,165),"one point left")
	run_ap.march(135,165)
	check(run_ap.remaining(165)==0 and not run_ap.valid(165,135),"no fourth move")
	run_ap.next_day()
	check(run_ap.remaining(165)==3,"refresh points")
	var swap = Realm.new()
	swap.start_ember(0,1)
	swap._spend(69,1)
	swap.reserves[0].append({"troops":swap.starter(0),"cells":[],"spent":true})
	swap.rotate(0)
	check(swap.remaining(69)==0 and ap_store.save(0,swap) and ap_store.restore(0,resume),"save relief army")
	resume.rotate(0)
	check(resume.remaining(69)==2,"rotating a reserve cannot refill spent points")
	var duel = Realm.new()
	duel.start_ember(0,1)
	var base = duel.selected
	duel.march(base,duel.rebel)
	check(duel.remaining(base)==1 and duel.remaining(duel.rebel)==3,"only attacker pays two")
	duel.resolve(-1)
	check(not duel.valid(base,duel.rebel) and not duel.valid(base,duel.guard),"one point cannot fight")
	duel.next_day()
	duel.march(base,duel.rebel)
	duel.resolve(0)
	check(duel.remaining(duel.rebel)==1,"battle winner carries final point")
	var breach = Realm.new()
	breach.start_ember(0,1)
	breach.day = 6
	breach.army[27] = []
	breach.strength[27] = []
	breach.owner[27] = 0
	breach.owner[83] = 24
	breach.army[83] = breach.starter(24)
	breach.strength[83] = breach.full_strength(breach.army[83])
	breach.march(83,27)
	check(breach.source==83 and breach.dest==27,"ferry guards intercept raiders")
	breach.resolve(24)
	check(breach.owner[27] == 24 and breach.news.contains("渡口失守") and breach.news.contains(breach.house_title(24)) and breach.report_site(27).length()>3,"lost ferry location and conqueror")
	var loss = Realm.new()
	loss.start_ember(13,2)
	loss.march(loss.selected,loss.rebel)
	loss.resolve(17)
	check(loss.relief_used and loss.forces(13)==1 and loss.owner[loss.rebel]==17,"defeat and rescue")
	check(store.save(2,loss) and store.restore(2,old) and old.relief_used,"rescue persists")
	old.next_day()
	old.march(old.capitals[13],old.rebel)
	old.resolve(-1)
	check(old.owner.count(13)==1 and old.forces(13)==1,"draw keeps both garrisons")
	old.next_day()
	old.march(old.capitals[13],old.rebel)
	old.resolve(17)
	check(old.forces(13)==0,"no second rescue")
	var g = load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path = "user://ember_check_%d.cfg" % OS.get_process_id()
	g.sound.muted = true
	root.add_child(g)
	g._init_memory_placeholders()
	g.commands._realm_lesson_pending = false
	await process_frame
	await process_frame
	g._command("mode_pve")
	check(g.world.r.ember, "main menu only opens Ember")
	g.world.store._write(1, JSON.stringify({"version": 4, "owner": [0]}))
	g.world.save_slots[1] = g.world.store.read_slot(1)
	g._command("realm_slots")
	await shot(g,"retired_slot")
	check(g.world.save_slots[1].status == "retired" and g.buttons.has("realm_new_1") and not g.buttons.has("realm_resume_1"), "retired slot only offers a new campaign")
	g._command("realm_new_1")
	g._command("realm_pick_0")
	await shot(g,"pick")
	check(not g.buttons.has("realm_map"), "classic map switch is absent")
	g._command("realm_begin")
	var v = g.world
	var model = v.r
	check(model.ember and model.divided and model.owner.size()==240 and model.selected==69,"map launch defaults to latest divided campaign")
	await shot(g,"map")
	var atlas = v._atlas()
	check(atlas.mast_ports.size()==6 and atlas.ports.size()==16,"White Mast ferry markers")
	check(atlas.props.size()==9 and atlas.ridge.size()==9 and atlas.coast.get_size()==atlas.MAST_RECT.size/2,"island layers")
	atlas._paint(model.owner)
	check(atlas.mast_masks.size()==15,"one tint mask per White Mast province")
	var original = atlas.relief.duplicate(true)
	check(atlas.regions.size()==48 and atlas.mainland.get_size()==Vector2(atlas.PAINT_SIZE),"regional sheets")
	var kinds := {}
	for item in original:
		kinds[int(item[0])] = true
	for f in range(15):
		check(kinds.has(f) and kinds.has(16+f) and kinds.has(32+f),"regional terrain coverage")
	for z in [1.55,2.4,4.8,8.0]:
		v.zoom = z
		for i in model.owner.size():
			if model.settlements[i] != model.Settlement.CITY: continue
			var rect = atlas.building_rect(model.homes[i],v.pos(g,i),maxf(6,atlas.width(i,model)*v.factor(g)))
			var caption = v._city_caption(g,i,12,model.sites[i][0].length())
			check(caption.get_center().x==rect.get_center().x and caption.position.y==rect.end.y+2,"fixed city caption")
	for z in [1.0,1.55,2.4,3.5,4.8,8.0]:
		v.zoom = z
		v.focus(g,69)
		g.queue_redraw()
		await process_frame
		await process_frame
		check(v.banners.has(69),"player capital flag")
		for i in model.owner.size():
			if v.area(g).has_point(v.pos(g,i)):
				check(v.banners.has(i) == (not model.army[i].is_empty()),"only garrisons show flags")
		for i in v.banners:
			var flag: Rect2 = v.banners[i]
			check(flag.size.is_equal_approx(Vector2(30.0*44/54,30)),"one fixed flag size at every zoom")
			if not v.area(g).encloses(flag): continue
			check(is_equal_approx(flag.get_center().x,v.occupied[i].get_center().x),"flag centered on roof")
			check(v._city_at(g,flag.get_center())==i,"flag selects its own city")
			check(v._city_at(g,v.pos(g,i))==i,"city below flag remains selectable")
		if z == 2.4: check(v._city_at(g,v.pos(g,204))==204,"village under neighboring caption")
		if z < atlas.DETAIL: check(v.labels.is_empty(),"no faction labels on overview")
		for label in v.labels.values():
			for flag in v.banners.values():
				check(not flag.intersects(label),"name stays clear of flags")
	# Clear home garrisons to test the caption without any overlapping rebel flags.
	var original_armies: Array = model.army.duplicate()
	for i in model.owner.size():
		if model.homes[i] == model.player: model.army[i] = []
	g.queue_redraw()
	await process_frame
	await process_frame
	check(not v.banners.has(69),"empty capital loses its flag")
	check(v.labels.has(69),"unobstructed city name visible in detail")
	model.army = original_armies
	var changed = model.owner.duplicate()
	changed[69] = 1
	atlas._paint(changed)
	check(atlas.relief==original and atlas._last_owners[69]==1,"ownership changes keep the same relief")
	atlas._paint(model.owner)
	v.zoom = 1.0
	v.focus(g,model.selected)
	await shot(g,"world")
	check(atlas.overview_site(model,model.rebel) and atlas.overview_site(model,model.guard),"rebel flags visible on overview")
	model.target = model.guard
	await shot(g,"empty_overview")
	var hidden := -1
	for i in model.owner.size():
		if not atlas.overview_site(model,i) and v.area(g).has_point(v.pos(g,i)) and v._city_at(g,v.pos(g,i))==i:
			hidden = i
			break
	check(hidden>=0,"hidden village available")
	if hidden>=0:
		v.tap(g,v.pos(g,hidden))
		check(v.zoom==2.4 and model.selected==69 and model.target==model.guard,"hidden village only zooms")
	model.target = -1
	await shot(g,"region")
	v.zoom = 4.8
	v.focus(g, model.selected)
	await process_frame
	await process_frame
	v.tap(g,v.pos(g,model.guard))
	await shot(g,"guard")
	check(model.target==model.guard,"guard selected")
	model.money[0] = model.Opening.price(model) + 100
	g._command("realm_enlist")
	check(model.owner.count(0)==2,"White Mast first capture")
	g._command("realm_day")
	v.tap(g,v.pos(g,model.rebel))
	g._command("realm_move")
	check(model.source==69 and model.dest==29,"to battle")
	await shot(g,"deploy")
	g.queue_free()
	await process_frame
	print("Ember failures ",failures)
	quit(1 if failures else 0)

func shot(g,tag):
	g.queue_redraw()
	await process_frame
	if "--shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/ember_"+tag+".png")
