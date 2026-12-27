extends SceneTree

const Realm = preload("res://src/realm.gd")
const Chart = preload("res://skins/realm_chart.gd")
var failures = 0
var g

func _init():
	call_deferred("run")

func check(ok,label):
	if not ok:
		push_error(label)
		failures += 1

func _check_legacy_formation_grid() -> void:
	var realm := Realm.new()
	realm.pick(0)
	var kind: int = realm.kinds(0)[0]
	var old_cells: Array = []
	var kinds: Array = []
	var strength: Array = []
	for i in 20:
		old_cells.append(Vector2i((i % 10) * 2, (i / 10) * 5))
		kinds.append(kind)
		strength.append(5 if i == 0 else int(realm.catalog.unit(kind).count))
	realm.army[0] = kinds.duplicate()
	realm.cells[0] = old_cells.duplicate()
	realm.strength[0] = strength.duplicate()
	var balance: int = realm.money[0]
	var model = preload("res://src/realm_battle.gd").new()
	model.prepare(realm, 0)
	check(model.deployment_tile() == Vector2i(4, 4), "realm uses shared square tiles")
	check(model.roster() == kinds and model.gold[0] == balance and realm.cells[0] == old_cells, "restore all twenty legacy companies without charging or changing stored data")
	var areas: Array[Rect2i] = []
	for company in model.armies[0]:
		var area: Rect2i = model.company_rect(company)
		check(area.size == Vector2i(4, 8) and area.position % Vector2i(4, 4) == Vector2i.ZERO and not areas.any(func(other): return other.intersects(area)), "legacy unit relocated to two free whole squares")
		areas.append(area)
	check(model.save_formation() and realm.strength[0] == strength and realm.money[0] == balance, "save aligned roster with original strengths and treasury")
	var aligned: Array = realm.cells[0].duplicate()
	var restored = preload("res://src/realm_battle.gd").new()
	restored.prepare(realm, 0)
	check(restored.armies[0].map(func(c): return c.cell - restored.legacy_cell_offset(0)) == aligned, "aligned realm formation does not drift on reopening")

func _check_recovery() -> void:
	# Defeat pays no recovery gold. Survivors retreat with their wounds, heal
	# daily, and can replace losses at the city while the treasury allows.
	var r := Realm.new()
	r.pick(1)
	r.tech[1] = 3 # Legacy fixture: the crossbow purchase predates realm tech.
	r.rng.seed = 12
	var crossbow: int = r.kinds(1)[5]
	var price := int(r.catalog.unit(crossbow).cost)
	r.money[1] = 2 * price
	r.march(2, 0)
	var battle := preload("res://src/realm_battle.gd").new()
	battle.prepare(r)
	check(battle.price(0, crossbow) == price, "realm uses the current card price")
	check(battle.buy(0, crossbow, battle.nearest_deployment_cell(0, crossbow, Vector2i(0, 0))) == "", "first reinforcement")
	check(battle.buy(0, crossbow, battle.nearest_deployment_cell(0, crossbow, Vector2i(0, 8))) == "", "second reinforcement")
	check(battle.start() and r.money[1] == 0, "spend both reinforcement payments at battle start")
	var roster: Array = r.army[2].duplicate()
	var cells: Array = r.cells[2].duplicate()
	r.resolve(0,false,[
		{"troops":roster.slice(0,3),"cells":cells.slice(0,3),"alive":[5,10,10]},
		{"troops":r.army[0].duplicate(),"cells":r.cells[0].duplicate()}
	])
	check(r.money[1] == 0, "defeat pays no recovery gold")
	check(r.army[2].size() == 3 and r.strength[2] == [5,10,10], "survivors retreat with their wounds")
	check(r.wage_at(2) < r.wage(r.army[2]), "understrength companies pay less upkeep")
	var quote: int = r.replenish_quote(r.army[2], r.strength[2])
	check(quote > 0 and quote <= Realm.REPLENISH_DAYS * r.wage(r.army[2]), "reinforcement prices missing muster from wages")
	r.next_day()
	check(r.strength[2][0] == 6 and r.strength[2][1] == 10 and r.strength[2][2] == 10, "daily recovery toward full muster")
	r.money[1] = 1000
	var edit := preload("res://src/realm_battle.gd").new()
	edit.prepare(r, 2)
	for i in roster.size():
		if cells[i] not in r.cells[2]:
			check(edit.buy(0, roster[i], cells[i] + edit.legacy_cell_offset(0)) == "", "replace a lost company")
	check(edit.save_formation(), "save replacements")
	check(r.army[2] == roster and r.strength[2][0] == 6, "replacements keep veterans understrength")
	check(r.strength[2][3] == int(r.catalog.unit(roster[3]).count), "new companies muster full")
	for level in 3:
		var sample := Realm.new()
		sample.pick(1, level)
		sample.money[1] = 0
		sample.march(2, 0)
		sample.resolve(0)
		check(sample.money[1] == 0, "no recovery gold at any difficulty")

func _check_campaign_rules() -> void:
	var r := Realm.new()
	r.pick(0)
	r.money[0] = 0
	r.army[1] = [] # Remove the second starting legion for the wipe fixture.
	r.strength[1] = []
	r.march(0,2)
	r.resolve(1,false,[
		{"troops":[],"cells":[],"alive":[]},
		{"troops":r.army[2].duplicate(),"cells":r.cells[2].duplicate()}
	])
	check(r.forces(0) == 0 and r.money[0] == 0 and r.end == "军团覆灭 · 国库枯竭","wiped army without recovery gold ends the campaign")
	r = Realm.new()
	r.pick(0)
	check(r.route(0,84) == [0,35,84],"multi-city route")
	check(r.march_toward(0,84) and r.owner[35] == 0 and r.journeys[35] == 84,"first continuous march step")
	r.next_day()
	check(r.owner[84] == 0 and r.journeys[84] == -1,"continuous march resumes next day")
	r = Realm.new()
	r.pick(0)
	r.money[0] = 10000
	r.recruit(0,r.starter(0)+[r.starter(0)[0]])
	for city in [32,33]: r.recruit(city,r.starter(0))
	check(r.forces(0) == 4 and [0,32,33].all(func(city): return r.spent[city]),"recruited armies act on one day")
	r.recruit(34,r.starter(0))
	check(r.forces(0) == 5 and r.spent[34],"fifth legion allowed")
	r.recruit(35,r.starter(0))
	check(r.forces(0) == 5 and not r.army[35] and not r.spent[35],"five legions max")
	r = Realm.new()
	r.pick(0)
	r.owner.fill(1)
	for i in 12: r.owner[i] = 0
	r._victory()
	check(r.strategy_due == 12,"first strategy at twelve cities")
	r.choose_strategy(0)
	check(r.strategy_due == 0,"strategy waits for next city threshold")
	for i in range(12,24): r.owner[i] = 0
	r._victory()
	check(r.strategy_due == 24,"second strategy at twenty-four cities")
	r.choose_strategy(1)
	check(r.income(0) == 897 and r.strategy_due == 0,"tax strategy and threshold pause")
	for i in range(24,48): r.owner[i] = 0
	r._victory()
	check(r.strategy_due == 48 and r.milestone == 50 and r.arms_race,"third strategy and halfway victory")
	r.choose_strategy(2)
	var wounded_kind: int = r.kinds(0)[0]
	var expected: int = (r.pay[wounded_kind]-r.company_pay(wounded_kind,1))*Realm.REPLENISH_DAYS*85/100
	check(r.replenish_quote([wounded_kind],[1]) == expected and r.strategy_due == 0,"replenish discount strategy")

func run():
	_check_legacy_formation_grid()
	var initial = Realm.new()
	check(initial.money.all(func(gold): return gold == 200), "AI starting treasury")
	_check_recovery()
	_check_campaign_rules()
	for city in Realm.CITIES.size():
		check(Realm.origin(city) == initial.owner[city] and Realm.origin(city) in range(16),"city region %d" % city)
		var original_map: int = Chart.battlefield(city)
		initial.owner[city] = (initial.owner[city] + 1) % 16
		check(original_map in range(1, 10) and Chart.battlefield(city) == original_map, "battlefield follows original city region %d" % city)
	for n in 16:
		var r = Realm.new()
		r.pick(n)
		var a = r.selected
		var base = r.starter(n)
		check(r.money[n] == 300 and r.owner.count(n) * r.TAX == 204, "standard opening budget")
		for kind in r.kinds(n):
			if r.catalog.unit(kind).tier == 3:
				check(r.wage(base + [kind]) < 6 * r.TAX, "six cities can support a starter army plus one elite")
		r.money[n] = 1200
		var site = 32 + 4 * n # An own outer city starts empty; the second city already musters.
		var price = r.cost(site,base)
		r.recruit(site,base)
		check(r.money[n] == 1200-price and r.spent[site],"build")
		var passive_income := 15 if r.passive_faction(n) == "pharaoh" else 0
		if r.passive_faction(n) == "sultanate":
			passive_income = clampi(5 * floori(r.money[n] / 50.0), 0, 25)
		r.next_day()
		check(r.money[n] == 1200 - price + 204 + passive_income - 3 * r.wage(base) and not r.spent[site], "income")
		r = Realm.new()
		r.pick(n)
		var b = r.paths[a].filter(func(j): return r.owner[j] == n and not r.army[j])[0]
		r.march(a,b)
		check(not r.army[a] and r.spent[b] and not r.valid(b,a),"one move")
	var r = Realm.new()
	var seen = [0]
	var cursor = 0
	while cursor < seen.size():
		for j in r.paths[seen[cursor]]:
			if j not in seen: seen.append(j)
		cursor += 1
	check(seen.size()==96,"roads")
	var names = []
	for city in r.CITIES:
		check(city[0] not in names,"unique names")
		names.append(city[0])
	for t in range(1,4):
		var wages = []
		for k in r.pay.size():
			if r.catalog.unit(k).tier == t: wages.append(r.pay[k])
		var avg = 4.0*wages.reduce(func(a,b): return a+b)/wages.size()
		print("Tier ",t," mean upkeep ",avg)
		check(absf(avg-4*r.BASE[t])<3,"calibration")
	for n in 16:
		check(r.owner.count(n) == 6 and r.forces(n) == 2,"starting territory")
		var other = (n+1)%16
		var model = preload("res://src/realm_battle.gd").new()
		var sample = Realm.new()
		sample.pick(n)
		sample.source = 2*n
		sample.dest = 2*other
		for id in [n,other]:
			var all = sample.kinds(id)
			sample.army[2*id] = [all[0],all[3],all[6],all[7]]
			sample.strength[2*id] = sample.full_strength(sample.army[2*id])
		model.prepare(sample)
		check(model.city == sample.source and model.battlefield_city == sample.dest, "realm model separates army city from battlefield city")
		check(model.phase=="deploy" and model.armies[0].size()==4 and model.armies[1].is_empty(),"hidden deployment")
		check(model.gold[0]==sample.money[n],"treasury")
		check(model.start() and model.armies[1].size()==4,"enemy revealed at start")
	r.money[0] = 3000
	r.tech[0] = 3 # The mixed-roster fixture predates realm tech tiers.
	var pool = r.kinds(0)
	var mixed = [pool[0],pool[3],pool[1]]
	r.recruit(0,mixed)
	check(r.army[0] == mixed and r.upkeep(0) == r.pay[pool[0]]+r.pay[pool[3]]+r.pay[pool[1]]+r.wage_at(1),"mixed")
	for i in [32,33,34]: r.recruit(i,[pool[0]])
	check(r.forces(0) == 5,"five legions")
	r.recruit(35,[pool[0]])
	check(r.forces(0) == 5 and not r.army[35],"five legions max")
	r = Realm.new()
	r.pick(1)
	r.money[1] = 4500
	var first = preload("res://src/realm_battle.gd").new()
	first.prepare(r,2)
	var leader = first.armies[0][0]
	var edge_cell: Vector2i = first.align_deployment_cell(leader.kind, Vector2.ZERO)
	check(first.reposition(0,leader.id,edge_cell) == "","reposition existing")
	first.save_formation()
	var second = preload("res://src/realm_battle.gd").new()
	second.prepare(r,3)
	var recruit_kind = r.kinds(1)[0]
	for i in 20 - second.armies[0].size():
		var placed_cell := Vector2i(-1, -1)
		for y in second.ROWS - second.footprints[recruit_kind].y + 1:
			for x in second.COLS - second.footprints[recruit_kind].x + 1:
				if second.placement_error(0, recruit_kind, Vector2i(x, y)) == "":
					placed_cell = Vector2i(x, y)
					break
			if placed_cell.x >= 0: break
		check(second.buy(0, recruit_kind, placed_cell) == "", "fill 20 slots")
	check(r.reason(3, second.roster()) == "", "allow a twenty-company roster")
	check(r.reason(3, second.roster() + [recruit_kind]) == "编制无效", "reject an oversized city roster")
	check(second.buy(0, recruit_kind, second.align_deployment_cell(recruit_kind, Vector2(20, 0))) == "军团数量已达上限", "reject company 21 on a free cell")
	check(second.save_formation() and r.army[3].size() == 20, "save second army")
	var treasury = r.money[1]
	var restored = preload("res://src/realm_battle.gd").new()
	restored.prepare(r, 3)
	check(restored.armies[0].map(func(c): return c.cell - restored.legacy_cell_offset(0)) == r.cells[3] and restored.gold[0] == treasury, "restore all 20 positions without charging again")
	r.march(0,2)
	var defence = preload("res://src/realm_battle.gd").new()
	defence.prepare(r)
	check(defence.city==2 and defence.armies[0][0].cell==edge_cell and defence.armies[1].is_empty(),"defender formation")
	check(defence.gold[0] == treasury and r.cells[3].size() == 20, "independent armies share treasury")
	# Keep the last-city capture fixture unguarded.
	r.army[3] = []
	r.strength[3] = []
	r.cells[3] = []
	check(r.enemy() == 0 and r.dest == 2,"defence")
	r.resolve(0,false,[
		{"troops":r.army[0].duplicate(),"cells":r.cells[0].duplicate()},
		{"troops":r.army[2].slice(0,2),"cells":r.cells[2].slice(0,2)}
	])
	check(r.owner[2] == 0 and r.selected == 3 and r.capitals[1]==3 and r.army[3].size()==2,"lost city")
	check(r.money[1] == treasury, "lost city pays no recovery gold")
	r.march(2,3)
	check(r.owner[3] == 1,"no second move")
	for i in range(36,40): r.owner[i] = 0
	r.spent[2] = false
	r.march(2,3)
	var last_gold = r.money[1]
	r.resolve(0)
	check(r.end != "" and r.capitals[1] < 0 and r.money[1] == last_gold, "elimination without a grant")
	r = Realm.new()
	r.pick(0)
	r.army[1] = r.starter(0).slice(0,3)
	r.strength[1] = r.full_strength(r.army[1])
	r.cells[1] = [Vector2i.ZERO,Vector2i(4,4),Vector2i(8,8)]
	r.army[37] = r.starter(1)
	r.strength[37] = r.full_strength(r.army[37])
	var bill = r.upkeep(0)
	r.march(1,37)
	r.resolve(1,false,[
		{"troops":r.army[1].slice(0,2),"cells":r.cells[1].slice(0,2)},
		{"troops":r.army[37].duplicate(),"cells":r.cells[37].duplicate()}
	])
	check(r.reserves[0].size()==1 and r.forces(0)==2 and r.upkeep(0)<bill,"retreat to occupied capital")
	r.rotate(0)
	check(r.army[0].size()==2 and r.cells[0].size()==2 and r.spent[0],"preserve survivors & cells")
	r.rotate(0)
	r.march(0,1)
	check(r.army[0].size()==2 and r.army[1].size()==4 and not r.reserves[0],"reserve deploys")
	r.army[2] = [r.kinds(1)[0]]
	r.march(2,0)
	r.resolve(0)
	check(r.army[2].is_empty() and r.spent[2],"attacking company destroyed")
	r = Realm.new()
	r.pick(0)
	r.money[1]=0
	r.reinforce(1,2)
	check(r.army[2].size()==4,"no money, no soldiers")
	r.money[1] = 8000
	r.rng.seed = 12
	# The AI needs enough daily tax revenue as well as recruitment funds.
	for i in r.owner.size():
		if not r.army[i]: r.owner[i] = 1
	r.reinforce(1, 2)
	check(r.army[2].size() == 20 and r.money[1] < 8000 and r.upkeep(1) <= r.owner.count(1) * Realm.TAX, "funded AI fills 20 slots within upkeep budget")
	r = Realm.new()
	r.pick(0)
	r.rng.seed=12
	for d in 100:
		r.next_day()
		if r.source>=0: r.resolve(r.player)
		r.milestone=0
		if r.end!="": break
		for n in 16:
			check(r.money[n]>=0 and r.forces(n)<=Realm.LIMIT,"simulation economy")
		for i in 96:
			check(r.army[i].size() <= Realm.SLOTS and (not r.cells[i] or r.cells[i].size() == r.army[i].size()), "simulation army")
	g = load("res://skins/golden_plain.tscn").instantiate()
	# Keep this simulation independent of local playback settings and pending audio streams.
	g.sound.path = "user://realm_check_%d.cfg" % OS.get_process_id()
	g.sound.muted = true
	root.add_child(g)
	# _ready() loads disk-backed career data; replace it with fresh memory stores afterwards.
	g._init_memory_placeholders()
	await process_frame
	await process_frame
	for i in 16:
		check(g.Pixels.NAMES[r.ROSTER[i]] == g.room.CIVILIZATIONS[i],"roster")
	g._command("mode_pve")
	var view = g.world
	var chart_bounds = view.area(g)
	var overview = view.map_rect(g)
	check(view.r.ember and chart_bounds.grow(0.1).encloses(overview), "whole Ember world visible at minimum zoom")
	view.magnify(g, 2.0, chart_bounds.get_center())
	check(view.zoom == 1.0, "picker blocks map gestures")
	await shot("picker")
	g._command("realm_pick_0")
	await shot("picked")
	g._command("realm_begin")
	await shot("map")
	r = view.r
	var cap: int = r.selected
	var rebel: int = r.rebel
	var home = view.pos(g, cap)
	var marker = view.pos(g, rebel)
	var before_zoom = view.zoom
	var a = marker - Vector2(18, 0)
	var b = marker + Vector2(18, 0)
	g._press(0, a)
	g._press(1, b)
	g._motion(1, b + Vector2(12, 0))
	check(view.zoom > before_zoom, "two fingers magnify the world")
	g._motion(1, b)
	g._release(1, b)
	g._release(0, a)
	check(r.target == -1 and r.selected == cap, "pinch never selects a city")
	check(is_equal_approx(view.zoom, before_zoom), "reverse pinch restores scale")
	view.magnify(g, 1.1, marker)
	check(view.pos(g, rebel).is_equal_approx(marker), "zoom anchored under fingers")
	view.magnify(g, 1.0 / 1.1, marker)
	check(home.is_equal_approx(view.pos(g, cap)), "zoom round trip")
	for slot in view.action_slots(g):
		check(slot.size.x >= 44 and slot.size.y >= 44, "large realm action")
	view.tap(g, view.pos(g, rebel))
	check(r.target == rebel and view.intel, "adjacent rebel opens intelligence")
	await shot("march")
	g._command("realm_cancel")
	g._command("realm_exit")
	await shot("exit")
	view.tap(g, view.pos(g, rebel))
	view.pan(g, Vector2(-40, 0))
	check(r.target == -1 and home.is_equal_approx(view.pos(g, cap)), "exit dialog blocks map gestures")
	g._command("realm_stay")
	g._command("realm_minus")
	g._command("realm_minus")
	g._command("realm_minus")
	await shot("overview")
	view.zoom = 4.8
	view.focus(g, cap)
	r.money[0] = 1200
	g._command("realm_build")
	check(g.game.editing and g.game.phase=="deploy", "direct city deployment")
	var kind = r.kinds(0)[0]
	var price = int(r.catalog.unit(kind).cost)
	var cell = g.game.nearest_deployment_cell(0, kind, Vector2i(1,1) + g.game.legacy_cell_offset(0))
	var stored_cell: Vector2i = cell - g.game.legacy_cell_offset(0)
	check(g.game.buy(0,kind,cell)=="", "fifth company")
	await shot("muster")
	g._command("edit_cancel")
	check(r.money[0]==1200 and r.army[cap].size()==4, "cancel edits")
	g._command("realm_build")
	check(g.game.buy(0,kind,cell)=="", "buy")
	g._command("start")
	check(r.cells[cap].back()==stored_cell and r.money[0]==1200-price and r.army[cap].size()==5, "save and pay once")
	var stored = r.cells[cap].duplicate()
	g._command("realm_build")
	check(g.game.armies[0].map(func(c): return c.cell - g.game.legacy_cell_offset(0))==stored, "restore")
	g._command("start")
	check(r.money[0]==1200-price, "no repeat charge")
	r.spent[cap] = false
	r.action_points[cap] = 3
	view.tap(g, view.pos(g, rebel))
	g._command("realm_move")
	check(g.game.phase == "deploy" and r.source == cap and g.game.armies[1].is_empty(), "encounter")
	check(g.game.battlefield_city == rebel and g.game.features.map_index == Chart.BATTLEFIELDS[r.homes[rebel]], "attack uses destination battlefield")
	check(g.game.gold[0]==1200-price and g.game.armies[0].back().cell==cell, "field treasury and formation")
	check(g.game.buy(0,kind,g.game.nearest_deployment_cell(0, kind, Vector2i(5,1)))=="", "permanent reinforcement")
	await shot("deployment")
	g._command("start")
	check(g.game.phase == "battle" and g.game.armies[1].size()==r.Opening.FIRST_REBEL_COMPANIES, "battle")
	check(r.money[0]==1200-2*price and r.army[cap].size()==6, "deduct at start")
	for i in g.game.LIMIT:
		if g.game.phase == "result": break
		g.game.step()
	check(g.game.phase == "result", "battle result")
	await shot("recap")
	while g.in_result_hold(): await process_frame
	var outcome = g.game.outcome
	var states: Array = g.game.realm_result()
	g._command("settle")
	if not g.world.replenish.is_empty():
		await shot("replenish")
		g._command("realm_replenish_no")
	if outcome==0: check(r.army[rebel]==states[0].troops and r.cells[rebel]==states[0].cells, "occupation retains actual survivors")
	check(g._on_map() and r.money[0] == 1200 - 2 * price and (r.owner[rebel] == 0) == (outcome == 0), "return to map without recovery gold")
	g._command("realm_exit")
	g._command("realm_confirm")
	g._command("mode_pve")
	g._command("realm_pick_0")
	g._command("realm_begin")
	r = g.world.r
	cap = r.selected
	for i in r.owner.size():
		r.owner[i] = 0 if i < 120 else 1
		r.army[i] = []
		r.cells[i] = []
		r.strength[i] = []
	r.capitals.fill(-1)
	r.capitals[0] = cap
	r.capitals[1] = 120
	r._victory()
	check(r.milestone==50 and not r.end, "120-city half victory")
	check(g.career.total_events() == 1, "halfway victory records a campaign clear")
	await shot("half")
	g._command("realm_continue")
	await shot("strategy")
	for doctrine in 3:
		check(r.strategy_due == Realm.STRATEGY_CITIES[doctrine], "strategy threshold")
		g._command("realm_strategy_%d" % doctrine)
	check(r.strategies == [0,1,2] and r.strategy_due == 0, "all strategies selected")
	r.owner.fill(0)
	r.capitals[1] = -1
	r._victory()
	check(r.milestone==100 and not r.end, "240-city victory")
	await shot("full")
	g._command("realm_continue")
	r._victory()
	check(not r.milestone, "no repeated victory")
	check(g.career.row(Realm.ROSTER[0]).clears == 1 and g.career.total_events() == 1, "one clear for the selected faction")
	g._command("realm_exit")
	g._command("realm_confirm")
	check(not g.world and g.room.active and g.game.phase == "opening", "exit")
	_stop_audio(g)
	g.queue_free()
	await process_frame
	var defence_view = load("res://skins/golden_plain.tscn").instantiate()
	defence_view.game = defence_view.Model.new(1221)
	root.add_child(defence_view)
	for i in 4: await process_frame
	defence_view._command("mode_pve")
	defence_view._command("realm_pick_0")
	defence_view._command("realm_begin")
	var defended_realm = defence_view.world.r
	var capital: int = defended_realm.selected
	var attacker: int = defended_realm.guard
	defended_realm.owner[attacker] = 1
	defended_realm.army[attacker] = defended_realm.starter(1)
	defended_realm.strength[attacker] = defended_realm.full_strength(defended_realm.army[attacker])
	defended_realm.source = attacker
	defended_realm.dest = capital
	defence_view._encounter()
	check(defence_view.game.battlefield_city == capital and defence_view.game.features.map_index == Chart.BATTLEFIELDS[defended_realm.homes[capital]], "defence uses the defended city battlefield")
	_stop_audio(defence_view)
	defence_view.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("Realm failures ",failures)
	quit(failures)

func _stop_audio(view) -> void:
	if view.sound == null:
		return
	view.sound.muted = true
	for voice in view.sound._voices:
		voice.stop()
	for player in view.sound._music:
		player.stop()

func shot(label):
	if "--shots" in OS.get_cmdline_user_args():
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/realm_"+label+".png")
