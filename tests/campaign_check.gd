extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures = 0

func check(condition: bool, message: String):
	if condition: print("PASS ", message)
	else:
		push_error(message)
		failures += 1

func cavalry_pair():
	var model = Model.new(1221)
	model.phase = "deploy"
	model.tiers = [2,2]
	for side in 2:
		model.buy(side,4,Vector2i(4 if side == 0 else 10,6+model.DEPLOY_ROW_MARGIN))
		model.gold[side] = 0
	model.start()
	return model

func check_routes():
	var model = cavalry_pair()
	check(model.sim.bounds.size == Vector2(4800,2480) and model.sim.bounds.get_center() == model.BATTLEFIELD.get_center(), "expanded battlefield bounds unchanged")
	check(model.board.get_center().distance_to(model.BOARD.get_center()) >= model.ARENA_MIN_SHIFT and model.BATTLEFIELD.encloses(model.board), "deployment shifts away from exact center and stays inland")
	# Remove the leading rank on both sides to reproduce backward drift.
	for c in model.sim.army:
		for m in c.men:
			if m.slot.x > 0: model.sim.pending[m.id] = 1000
	model.sim._resolve()
	for side in 2:
		var c = model.sim.army[side]
		var point = c.center + c.axis * 250
		check(model.order(side,side,point), "order depleted formation")
		check(not model.order(side,side,point,true), "no duplicate waypoint")
		check(model.order(side,side,point + Vector2(0,-480 if side == 0 else 480),true), "queue outside deployment")
	model.step()
	for side in 2:
		var c = model.sim.army[side]
		check(c.orders.size() == 2 and model.cp[side] == 3, "scripted waypoints preserved")
	var forward = true
	for i in 450:
		var before = [model.sim.army[0].center,model.sim.army[1].center]
		model.step()
		for side in 2:
			var c = model.sim.army[side]
			if not c.orders.is_empty() and c.center.distance_to(c.orders[0].point) > before[side].distance_to(c.orders[0].point):
				forward = false
		if model.sim.army[0].orders.is_empty() and model.sim.army[1].orders.is_empty(): break
	check(forward,"both depleted formations advance through a turn")
	for side in 2:
		var c = model.sim.army[side]
		check(c.orders.is_empty() and not model.board.has_point(c.center), "unlock on arrival outside deployment")
		check(model.order(side,side,model.BATTLEFIELD.position if side == 0 else model.BATTLEFIELD.end), "new order after arrival")
	# This winding march must finish under the same rules as a real round.
	for i in 120 * model.HZ - model.tick:
		model.step()
		if model.sim.army[0].orders.is_empty() and model.sim.army[1].orders.is_empty(): break
	for side in 2:
		var c = model.sim.army[side]
		check(c.orders.is_empty() and c.men.all(func(m): return model.sim.bounds.has_point(m.pos)), "corner is reachable without wall drift")
	# Faster marching reaches the corners before ninety seconds. Keep the
	# armies apart and issue a fresh order after the former time boundary.
	while model.tick <= 90 * model.HZ and model.phase == "battle": model.step()
	check(model.tick > 90 * model.HZ and model.phase == "battle", "battle remains active past ninety seconds")
	var late = model.sim.army[0]
	var late_start: Vector2 = late.center
	check(model.order(0, 0, late_start.lerp(model.BATTLEFIELD.get_center(), 0.1)), "new order accepted past ninety seconds")
	for i in 30: model.step()
	check(late.center.distance_to(late_start) > 1.0, "late order advances the formation")
	model = cavalry_pair()
	for side in 2:
		model.order(side,side,model.sim.army[1-side].center)
	while model.sim.contact < 0 and model.phase == "battle": model.step()
	check(model.sim.contact >= 0 and model.sim.army.all(func(c): return c.orders.size() == 1), "contact preserves both cavalry routes")

func attack_scenario(kind:int, rear_x: float = 630):
	var g = Model.new(42)
	g.phase = "deploy"
	g.tiers = [3,3]
	g.buy(0,kind,Vector2i(12,6))
	g.buy(1,1,Vector2i(2,6))
	g.buy(1,1,Vector2i(6,6))
	g.gold[1] = 0
	g.start()
	# Keep only one stationary soldier in each rank so a passing hit is unambiguous.
	for i in 3:
		var c = g.sim.army[i]
		for m in c.men: m.hp = 0
		c.center = Vector2([400,540,rear_x][i],300)
		c.alive = 1
		c.morale_base = 1
		c.extent = 0
		var man = c.men[0]
		man.hp = 500
		man.pos = c.center
		man.last_pos = c.center
		man.slot = Vector2.ZERO
		if i > 0:
			c.speed = 0
			man.cool = g.LIMIT
	return g

func check_attack_orders():
	for kind in [0,1,2,4]:
		# The faster cavalry stays in its no-attack breakthrough state across a
		# tight gap. Leave room for recovery before the second passing hit.
		var g = attack_scenario(kind, 720 if kind == 4 else 630)
		var c = g.sim.army[0]
		var end: Vector2 = g.sim.army[2].center + Vector2(100,0)
		var label = " " + c.kind
		check(g.sim.path_targets(0,c.center,end) == [1,2] and g.sim.path_targets(0,c.center,Vector2(600,130)).is_empty(),"path detects both ranks and excludes misses"+label)
		g.order(0,0,end)
		for i in 400:
			g.sim.step()
			if c.orders.is_empty(): break
		check(g.sim.army[1].men[0].hp < 500 and g.sim.army[2].men[0].hp < 500,"hits both ranks in passing"+label)
		check(c.center.distance_to(end) <= g.sim.ARRIVAL and g.cp[0] == 4,"reaches original destination for one point"+label)
		if kind == 4: check(g.sim.charges > 0,"charge still deals impact damage")
		g = attack_scenario(kind)
		c = g.sim.army[0]
		var rear = g.sim.army[2]
		check(g.order(0,0,rear.center,true,2) and not g.order(0,0,rear.center,true,2),"single attack order"+label)
		g.sim.step()
		rear.center += Vector2(0,35)
		rear.men[0].pos = rear.center
		for i in 350:
			g.sim.step()
			if c.focus >= 0: break
		check(c.focus == 2 and rear.men[0].hp < 500 and g.cp[0] == 4,"tracks moving rear rank and retains focus"+label)
		rear.men[0].hp = 0
		rear.alive = 0
		g.sim.step()
		g.sim.step()
		check(c.focus < 0 and c.target == 1,"release dead target"+label)
	for kind in [3,5,6]:
		var g = attack_scenario(kind)
		var c = g.sim.army[0]
		var pos = c.center
		g.order(0,0,pos+Vector2(0,80))
		g.order(0,0,g.sim.army[2].center,true,2)
		g.sim.step()
		check(c.focus == 2 and c.orders.is_empty() and g.sim.men[c.men[0].aim].unit == 2 and c.first == 1,"shoots designated rear rank "+c.kind)
		check(g.cp[0] == 3 and c.center == pos,"fire order replaces movement and spends one point "+c.kind)
		check(not g.order(0,0,pos,false,0) and g.cp[0] == 3,"reject friendly lock without spending "+c.kind)
		var rear = g.sim.army[2]
		rear.center = pos + Vector2(c.reach + 80,0)
		rear.men[0].pos = rear.center
		g.sim.step()
		check(c.center.x > pos.x and c.target == 2 and c.focus == 2,"advance when locked target leaves range "+c.kind)
		rear.morale_base = 5
		g.sim.step()
		check(rear.routed >= 0 and c.focus == 2 and not g.order(0,0,rear.center,false,2) and g.cp[0] == 3,"rout keeps focus and rejects new locks during protection "+c.kind)

	var route = attack_scenario(4)
	var rider = route.sim.army[0]
	var rear = route.sim.army[2]
	route.order(0,0,Vector2(400,240))
	route.order(0,0,rear.center,true,2)
	route.order(0,0,Vector2(720,300),true)
	route.sim.step()
	rear.morale_base = 5
	route.sim.step()
	check(rider.orders.size() == 3 and rider.orders[1].target == 2 and rider.orders.back().point == Vector2(720,300) and route.cp[0] == 2,"keep routed target order with remaining waypoints")

func check_settlement():
	var game = Model.new(1221)
	check(game.life == [10, 10] and game.cfg.rounds == 12, "twelve rounds with 10 life each")
	game.tiers = [3, 3]
	# Count survivors by tier separately from the single life lost.
	for kind in [0, 1, 3, 6]:
		var company = {"alive": 0 if kind == 6 else 1, "total": int(game.unit(kind).count)}
		game.fighters.append({"side": 0, "kind": kind, "company": company})
	game._finish()
	check(game.outcome == 0 and game.damage == 1 and game.life == [10, 9], "three tier-one survivors, eliminated tier three ignored")
	game.fighters.clear()
	for i in 5:
		game.fighters.append({"side": 1, "kind": 6, "company": {"alive": 4, "total": 4}})
	game._finish()
	check(game.outcome == 1 and game.damage == 1 and game.life == [9, 9], "five tier-three survivors cost one life")
	# Both sides can survive a timeout. Use remaining value for victory and deduct one life.
	game.fighters = [
		{"side": 0, "kind": 0, "company": {"alive": 32, "total": 32}},
		{"side": 0, "kind": 4, "company": {"alive": 15, "total": 15}},
		{"side": 0, "kind": 6, "company": {"alive": 4, "total": 4}},
		{"side": 1, "kind": 6, "company": {"alive": 1, "total": 4}}
	]
	game._finish()
	check(game.outcome == 0 and game.damage == 1 and game.life == [9, 8], "mixed tiers still cost one life")
	check(game.survivors_by_tier == {1: 1, 2: 1, 3: 1}, "result only lists this round's winning companies")
	game.fighters = [game.fighters[3], game.fighters[0]]
	game.fighters[0].kind = 31
	game.fighters[0].company = {"alive": 1, "total": 6}
	game._finish()
	check(game.outcome == 0 and game.damage == 1, "full guard beats a more expensive depleted company")
	game.fighters[0].kind = 0
	game.fighters[0].company = {"alive": 32, "total": 32}
	game._finish()
	check(game.outcome == -1 and game.damage == 0 and game.life == [9, 7], "draw resets damage and preserves both lives")
	check(game.survivors_by_tier.is_empty(), "draw clears last round's breakdown")
	game.life[0] = 1
	game.fighters[0].kind = 6
	game.fighters[0].company = {"alive": 4, "total": 4}
	game._finish()
	check(game.life[0] == 0 and game.match_over and game.match_winner == 1, "lethal damage stops the match at zero")
	check(game.next_income() == 0 and not game.advance(), "no payout after early elimination")

func check_round_income():
	var game = Model.new(1221)
	check(game.cfg.round_income.size() == game.cfg.rounds - 1, "one payout per transition")
	for income in [250, 270, 290, 320, 350, 390, 430, 470, 510, 550, 600]:
		game._finish() # Empty armies draw, so both sides reach the last round.
		var before = game.gold.duplicate()
		check(game.next_income() == income and game.advance(), "preview income before round %d" % game.round_no)
		check(game.gold == [before[0] + income, before[1] + income] and not game.advance(), "both sides paid exactly once")
	game._finish()
	check(game.round_no == 12 and game.gold == [4980, 4980] and game.match_over and game.match_winner == -1, "twelve rounds and full budget")
	check(game.next_income() == 0 and not game.advance() and game.gold == [4980, 4980], "no payout after the final round")
	var quick = Model.new(1221)
	preload("res://src/match_options.gd").configure(quick, true)
	for income in [300, 300, 300, 320, 340, 360]:
		quick._finish()
		var before: Array = quick.gold.duplicate()
		check(quick.next_income() == income and quick.advance() and quick.gold == [before[0] + income,before[1] + income], "quick payout matches preview")
	quick._finish()
	check(quick.round_no == 7 and quick.gold == [2380,2380] and not quick.advance() and quick.next_income() == 0, "seven rounds and no terminal payout")

func check_final_recruits():
	var game = Model.new(1221)
	game.phase = "deploy"
	game.gold = [2200, 2200]
	check(game.round_no == 1 and game.MAX_COMPANIES == 20, "twenty slots from the first round")
	var free_cell := func(side: int, kind: int) -> Vector2i:
		for y in game.ROWS - game.footprints[kind].y + 1:
			for x in game.COLS - game.footprints[kind].x + 1:
				var candidate := Vector2i(x, y)
				if game.placement_error(side, kind, candidate) == "":
					return candidate
		return Vector2i(-1, -1)
	for side in 2:
		for i in 18:
			check(game.buy(side, 0, free_cell.call(side, 0)) == "", "deploy starting army with two free slots")
	game.round_no = 11
	game.phase = "result"
	game.tiers = [3, 3]
	game.gold = [0, 0]
	check(game.next_income() == 600 and game.advance() and game.gold == [600, 600], "both sides receive 600 without savings")
	for side in 2:
		check(game.buy(side, 6, free_cell.call(side, 6)) == "", "last payout buys a catapult")
		var last_slot = free_cell.call(side, 4)
		check(game.buy(side, 31, last_slot) == "金币不足", "one payout cannot buy both elites")
		check(game.buy(side, 4, free_cell.call(side, 4)) == "" and game.gold[side] == 20, "add cavalry with 20 gold left")
		game.gold[side] += 100
		check(game.armies[side].size() == 20 and game.buy(side, 0, Vector2i(16, 0)) != "", "twenty slots through the final round")

func check_sales() -> void:
	var game := Model.new(1221)
	game.enable_policies()
	check(game.choose_opening(0), "deploy three companies")
	game.phase = "result"
	check(game.sell(0, 0) != "" and game.advance(), "sales require deployment")
	for id in 3:
		var balance: int = game.gold[0] + [70, 70, 84][id]
		check(game.sell(0, id) == "" and game.gold[0] == balance, "sell each old company in one turn")
		check(game.sell(0, id) != "" and game.gold[0] == balance, "no second refund for the same company")
	check(game.armies[0].is_empty() and not game.start(), "must redeploy before starting")
	check(game.buy(0, 1, Vector2i.ZERO) == "", "recruit after clearing the board")
	game.round_no += 1
	game.gold[0] = 0
	check(game.sell(0, game.armies[0][0].id) != "" and game.gold[0] == 0, "keep last company if unable to replace it")

func check_opening_upgrades() -> void:
	var factions: Array = Model.new(1221).cfg.factions
	for faction_index in factions.size():
		for index in factions[faction_index].openings.size():
			var game := Model.new(1221)
			game.factions[0] = faction_index
			game.enable_policies()
			var label := "%s opening %d" % [game.faction_id(0), index]
			check(game.choose_opening(index) and game.upgrade(0), label + " can reach tier two")
			check(not game.upgrade(0) and game.tiers[0] == 2, label + " cannot rush tier three with the full opening army")
			game.phase = "result"
			check(game.advance(), label + " reaches turn two")
			if not game.can_upgrade(0):
				game.phase = "result"
				check(game.advance(), label + " saves for another round")
			check(game.upgrade(0) and game.round_no <= 3, label + " can save for tier three by turn three")

func check_stamina():
	var g = Model.new(77)
	g.phase = "deploy"
	check(g.buy(0, 0, Vector2i(4, 6)) == "" and g.buy(1, 0, Vector2i(16, 6)) == "", "stamina fixture recruit")
	g.gold[1] = 0
	check(g.start(), "stamina fixture start")
	for c in g.sim.army:
		c.speed = 0
		for m in c.men:
			m.cool = g.LIMIT
	var id = g.armies[0][0].id
	check(g.cp == [5, 5] and g.cp_regen == [0, 0], "stamina opens full")
	for i in 5:
		check(g.order(0, id, Vector2(420 + i * 30, 120 + i * 30)), "stamina order %d" % i)
	check(g.cp[0] == 0 and not g.order(0, id, Vector2(900, 500)) and g.cp[0] == 0, "empty stamina rejects orders without spending")
	for i in Model.CP_REGEN_TICKS - 1:
		g.step()
	check(g.cp[0] == 0 and g.cp_regen[0] == Model.CP_REGEN_TICKS - 1, "no stamina before five seconds")
	g.step()
	check(g.cp[0] == 1 and g.cp_regen[0] == 0, "one stamina restored at five seconds")
	for i in Model.CP_REGEN_TICKS * 5 + 10:
		g.step()
	check(g.cp[0] == 5 and g.cp_regen[0] == 0, "stamina caps at limit without overflow progress")
	var legacy = Model.new(78)
	legacy.stamina_enabled = false
	legacy.phase = "deploy"
	legacy.cfg.command_points = 4
	legacy.gold[1] = 0
	legacy.buy(0, 0, Vector2i(4, 6))
	legacy.start()
	legacy.order(0, legacy.armies[0][0].id, Vector2(420, 150))
	for i in Model.CP_REGEN_TICKS * 2:
		legacy.step()
	check(legacy.cp[0] == 3 and legacy.cp_regen[0] == 0, "fixed-budget mode never regenerates")
	legacy.cfg.command_points = 0
	check(legacy.command_limit(0) == 0, "zero command budget disables stamina cap")

func check_fallback_drag():
	var g = Model.new(79)
	g.phase = "deploy"
	var bow_kind := -1
	for kind in g.recruits(0):
		if g.unit(kind).reach > 26 and not g.unit(kind).get("skirmish", false):
			bow_kind = kind
			break
	check(bow_kind >= 0, "fallback drag finds a non-skirmish ranged unit")
	check(g.buy(0, bow_kind, Vector2i(12, 6)) == "" and g.buy(1, 0, Vector2i(2, 6)) == "", "fallback drag fixture recruits")
	g.gold[1] = 0
	g.start()
	g.cp[1] = 0
	g.sim.features = null
	var c = g.sim.army[0]
	var other = g.sim.army[1]
	for unit in [c, other]:
		for i in range(1, unit.men.size()):
			unit.men[i].hp = 0
		unit.alive = 1
		unit.morale_base = 1
		unit.extent = 0
		var man = unit.men[0]
		man.hp = 5000
		man.slot = Vector2.ZERO
		man.cool = g.LIMIT
	c.center = Vector2(400, 300)
	c.men[0].pos = c.center
	c.men[0].last_pos = c.center
	other.center = Vector2(409, 300)
	other.men[0].pos = other.center
	other.men[0].last_pos = other.center
	other.speed = 0
	c.fallback = true
	c.evade_ticks = 0
	c.can_evade = false
	var id = g.armies[0][0].id
	var dest = Vector2(250, 300)
	var cp_before = g.cp[0]
	check(g.order(0, id, dest), "fallback ranged accepts drag-away order")
	check(g.cp[0] == cp_before - 1, "fallback drag-away spends one stamina")
	for i in 450:
		g.step()
	check(c.center.distance_to(dest) <= g.sim.ARRIVAL + 1 and c.orders.is_empty(), "fallback drag-away reaches destination instead of re-engaging")
	check(c.men[0].pos.distance_to(other.center) > 80, "dragged ranged unit separates from pursuer before recovery")
	var parked = c.center
	for i in 60:
		g.step()
	check(c.center.distance_to(parked) < 1, "fallback drag-away holds drop point after arrival")
	g.cp[0] = 0
	check(not g.order(0, id, c.center + Vector2(-120, 0)) and g.cp[0] == 0, "zero stamina blocks dragging melee fallback away")

func check_arena_placement():
	const Terrain = preload("res://src/field_features.gd")
	var positions := {}
	for map_index in [1, 2, 5, 8, 9, 10]:
		for seed in [1, 42, 1221]:
			var model := Model.new(seed)
			model.features = Terrain.new(map_index)
			var twin := Model.new(seed)
			twin.features = Terrain.new(map_index)
			check(model.board == twin.board and model.arena_seed == twin.arena_seed, "arena placement deterministic %d/%d" % [map_index, seed])
			positions[str(model.arena_offset)] = true
			if Terrain.is_competitive(map_index):
				check(model.arena_offset == Vector2.ZERO, "competitive arena stays on the fixed center %d" % seed)
			else:
				check(model._arena_layout_valid(model.arena_offset, model.features.WALLS, model.features.WOODS), "arena shift bounded and fair %d/%d" % [map_index, seed])
			var terrain_stats: Dictionary = model.arena_terrain_stats()
			if Terrain.is_fixed_arena(map_index):
				check(terrain_stats.buildings >= 1 and terrain_stats.buildings <= 6 \
					and terrain_stats.cover.all(func(rate): return rate <= 0.35), "fixed arena keeps bounded cover %d/%d" % [map_index, seed])
			else:
				check(terrain_stats.buildings >= model.ARENA_MIN_BUILDINGS and terrain_stats.buildings <= model.ARENA_MAX_BUILDINGS \
					and terrain_stats.cover.all(func(rate): return rate <= model.ARENA_MAX_FOREST), "arena has one or two buildings and at most 30 percent cover %d/%d" % [map_index, seed])
			check(model.BATTLEFIELD.encloses(model.board.grow(model.ARENA_BOUNDARY_MARGIN)), "arena keeps wide boundary margin %d/%d" % [map_index, seed])
			var local_wall: Rect2 = model.features.WALLS[0]
			check(model.features.origin_offset == Vector2.ZERO
				and model.features.blocked(local_wall.get_center()), "terrain stays fixed on map %d" % map_index)
	check(positions.size() >= 8, "arena placement varies across seeds and maps")
	var competitive := Model.new(42)
	competitive.features = Terrain.new(10)
	var mirror_clone_count := 0
	for rect: Rect2 in competitive.features.WALLS:
		var mirrored := Rect2(1200.0 - rect.end.x, rect.position.y, rect.size.x, rect.size.y)
		if competitive.features.WALLS.has(mirrored):
			mirror_clone_count += 1
	check(mirror_clone_count < competitive.features.WALLS.size(), "competitive terrain uses asymmetric non-clone components")
	var left_zone := competitive.zone(0)
	var right_zone := competitive.zone(1)
	check(is_equal_approx(left_zone.position.x + right_zone.end.x, 1200.0) \
		and left_zone.position.y == right_zone.position.y and left_zone.size == right_zone.size, "competitive deployment zones mirror exactly")
	var legacy := Model.new(7)
	legacy.set_arena_offset(Vector2.ZERO)
	legacy.features = Terrain.new(1)
	check(legacy.board == legacy.BOARD and legacy.deploy_bounds == legacy.DEPLOY_BOUNDS
		and legacy.features.origin_offset == Vector2.ZERO, "legacy zero offset supported")

func check_opening_presets():
	for index in 3:
		var opening = Model.new(1221)
		check(opening.gold == [550, 550] and opening.round_no == 1, "unchanged starting budget")
		check(not opening.start() and not opening.upgrade(0),"opening required")
		check(opening.choose_opening(index) and not opening.choose_opening(index),"exactly one preset %d" % index)
		check(opening.GRID == Vector2i(24,32),"expanded deployment grid %d" % index)
		var preset = opening.cfg.factions[0].openings[index].units[0]
		var preset_kind = int(preset[0])
		var preset_cell = Vector2i(int(preset[1])+opening.REAR_COLS,int(preset[2])+opening.DEPLOY_ROW_MARGIN)
		var expected_center = opening.zone(0).position + (Vector2(preset_cell) + Vector2(opening.footprints[preset_kind]) / 2) * opening.PITCH
		check(opening.armies[0][0].cell == preset_cell and opening.center(0,preset_kind,opening.armies[0][0].cell) == expected_center,"opening cell and world center %d" % index)
		var expected = [[0,1,3],[1,1,3],[0,0,1]][index]
		check(opening.armies[0].map(func(u): return u.kind)==expected and opening.gold[0]==[230,230,250][index],"opening roster and budget %d" % index)
		check(opening.upgrade(0) and opening.gold[0] == [80, 80, 100][index], "pay for tier two")
		check(opening.buy(0, 4, Vector2i(5, 6)) == "金币不足", "no opening cavalry without a refund")
		var pike_result = opening.buy(0, 2, Vector2i(5, 6))
		check(pike_result == "金币不足" and opening.gold[0] == [80, 80, 100][index] and opening.armies[0].size() == 3, "pikes require a refund after upgrading")
		check(opening.reposition(0,0,opening.armies[0][1].cell)!="","no overlap when moving")
		var dest = opening.armies[0][0].cell + Vector2i.RIGHT
		check(opening.reposition(0,0,dest)=="" and opening.armies[0][0].cell==dest,"move including previous footprint")
		check(opening.sell(0, 0) == "" and opening.gold[0] == [180, 180, 200][index], "refund current unit")
		check(opening.buy(0, 2, Vector2i(5, 6)) == "" and opening.gold[0] == [0, 0, 20][index], "replace one starting company with pikes")
		opening.bot_tech_round = 1 if index == 0 else 2
		var tech_cost := opening.upgrade_cost(1)
		check(opening.start() and opening.armies[1].size() >= 3,"AI deploys starting army and can spend remaining budget")
		check(opening.tiers[1] == (2 if index == 0 else 1),"AI can upgrade or recruit at tier one")
		var spent = tech_cost if opening.tiers[1] == 2 else 0
		for company in opening.armies[1]: spent += int(opening.unit(company.kind).cost)
		check(opening.gold[1] >= 0 and opening.gold[1]+spent==550,"AI shares the starting budget")

func check_roster_and_placement():
	var model = Model.new(1221)
	model.phase = "deploy"
	model.gold[0] = 460 # Enough for both upgrades, but not for a recruit afterwards.
	for side in 2:
		for kind in model.cfg.units.size():
			check(model.unlocked(side,kind) == (kind in [0,1,3]),"tier one roster %d/%d" % [side,kind])
		for kind in [2,4,5,6]:
			var requirement = "需动员精锐" if kind == 6 else "需动员主力"
			check(model.buy(side, kind, Vector2i.ZERO) == requirement, "locked recruits name their required mobilization")
		check(model.buy(side,3,Vector2i.ZERO)=="" and model.sell(side,model.armies[side][0].id)=="","archers recruitable at tier one")
		check(model.upgrade(side),"upgrade to tier two")
		for kind in model.cfg.units.size():
			check(model.unlocked(side,kind) == (kind < 6),"tier two roster %d/%d" % [side,kind])
	check(model.gold[0]==310,"second tier price")
	check(not model.upgrade(0) and model.gold[0]==310,"avoid empty army without recruitment money")
	model.gold[0] += model.next_income()
	check(model.buy(0, 6, Vector2i.ZERO) != "" and model.upgrade(0) and model.gold[0] == 260, "third tier")
	check(not model.upgrade(0) and model.unlocked(0,6),"tech limit")
	model = Model.new(1221)
	model.phase = "deploy"
	model.tiers[0] = 3
	model.gold[0] = 400
	for kind in model.recruits(0):
		var u = model.unit(kind)
		check(int(u.count) % int(u.files) == 0 and is_equal_approx(float(u.spacing), model.PITCH.x) and is_equal_approx(model.PITCH.x, model.PITCH.y), "unit spacing matches square cell %d" % kind)
		check(model.footprints[kind] == Vector2i(int(u.count / u.files), int(u.files)), "footprint is exact ranks and files %d" % kind)
		var corner = model.GRID - model.footprints[kind]
		var center = model.center(0,kind,corner)
		check(model.snap_cell(0,kind,center) == corner,"snap at edge %d" % kind)
		check(model.placement_error(0,kind,corner) == "" and model.placement_error(0,kind,corner+Vector2i.ONE) != "","whole footprint must fit %d" % kind)
	# Every soldier sits exactly at one grid cell center, including after rotation.
	for kind in [0, 1, 4]:
		for rot in 2:
			var size: Vector2i = model.footprint_of(kind, rot)
			var center_pos: Vector2 = Vector2(5, 5) * model.PITCH + Vector2(size) * model.PITCH * 0.5
			var offsets = model.formation_offsets(kind, rot)
			var found = {}
			var inside := true
			for off in offsets:
				var cell_local = ((center_pos + off) / model.PITCH - Vector2(0.5, 0.5)).round()
				found[cell_local] = true
				if Vector2i(cell_local).x < 5 or Vector2i(cell_local).y < 5 or Vector2i(cell_local).x >= 5 + size.x or Vector2i(cell_local).y >= 5 + size.y:
					inside = false
			check(found.size() == int(model.unit(kind).count) and inside, "one cell per soldier inside footprint kind %d rot %d" % [kind, rot])
	check(not model.start(), "cannot start with an empty army")
	model.gold[0] = 340
	var gaul = Model.new(1221)
	gaul.phase = "deploy"
	gaul.gold[0] = 400
	gaul.tiers[0] = 2
	check(gaul.buy(0,31,Vector2i.ZERO)!="","paladin requires tier three")
	gaul.tiers[0] = 3
	check(gaul.buy(0,31,Vector2i.ZERO)=="" and gaul.armies[0].back().kind==31,"recruit paladin")
	check(model.buy(0, 0, Vector2i(12, 6)) == "", "buy first company")
	check(model.buy(0, 1, Vector2i(13, 9)) != "" and model.gold[0] == 240, "reject single-cell overlap")
	check(model.placement_error(0,1,Vector2i(15,6)) == "", "adjacent footprints allowed")
	check(model.buy(0, 1, Vector2i(-1, 2)) != "", "reject invalid cell")
	check(model.buy(0, 3, Vector2i(6, 6)) == "", "buy ranged company")
	var initial = model.armies[0][0].duplicate(true)
	var sold = model.armies[0][1].id
	check(model.sell(0, sold) == "" and model.gold[0] == 240, "undo refunds 100 percent")
	check(model.find_company(0, sold).is_empty(), "revoking a fresh recruit removes it")
	check(model.buy(0, 4, Vector2i(12, 1)) == "", "buy cavalry")
	check(model.start(), "start round")
	check(model.armies[1].size() > 0 and model.cp == [5, 5], "AI recruits and stamina budgets")
	check(model.fighter(initial.id).company.men.size() == int(model.unit(initial.kind).count), "individual soldier health and formation")
	check(model.formation_offsets(initial.kind).size() == int(model.unit(initial.kind).count), "formation matches troop count")
	for i in 5:
		check(model.order(0, initial.id, Vector2(500 + i * 20, 120), true), "queue command %d" % (i + 1))
	check(not model.order(0, initial.id, Vector2(620, 100)), "reject order when stamina empty")
	check(model.fighter(initial.id).company.orders.size() == 5, "five queued waypoints")
	return [model, initial]

func check_campaign_rounds(model, initial):
	var deformation = false
	for i in 300:
		if model.phase!="battle": break
		model.step()
		if model.sim.contact<0: continue
		for c in model.sim.army:
			if c.touch<0 or c.routed>=0: continue
			for m in c.men:
				if m.hp<=0: continue
				var nominal=c.center+c.axis*m.slot.x-c.axis.orthogonal()*m.slot.y
				if m.pos.distance_to(nominal)>12: deformation=true
		if deformation: break
	check(model.sim.contact>=0 and deformation,"individual soldiers contact and break formation during combat")
	while model.phase == "battle": model.step()
	check(model.phase == "result" and model.tick <= model.LIMIT, "round terminates")
	while not model.match_over:
		var gold = model.gold[0]
		var income = model.next_income()
		check(model.advance(), "advance campaign")
		check(model.gold[0] == gold + income, "next round income")
		check(model.find_company(0, initial.id).cell == initial.cell, "deployment persists")
		check(model.reposition(0,initial.id,Vector2i(3,2))!="","old units cannot be moved")
		if model.round_no == 2:
			var old_gold = model.gold[0]
			check(model.sell(0,model.armies[0][1].id)=="" and model.gold[0]==old_gold+126,"old unit refunds 70 percent")
		var bought = false
		for x in model.COLS:
			for y in model.ROWS:
				if model.buy(0, model.round_no % model.recruits(0).size(), Vector2i(x, y)) == "": bought = true
				if bought: break
			if bought: break
		check(model.start(), "next battle starts")
		check(model.gold[1]>=0 and model.armies[1].all(func(a): return model.unlocked(1,a.kind)), "AI follows economy and tech")
		check(model.cp[0] == 5 and model.fighter(initial.id).company.men[0].hp == model.unit(initial.kind).hp, "health and stamina budget reset")
		while model.phase == "battle": model.step()
		print("Round ", model.round_no, " result ", model.outcome, " life ", model.life, " survivors ", model.remaining())
	check(model.round_no <= model.cfg.rounds and not model.advance(), "campaign terminates")

func finish():
	print("FAILURES ", failures)
	quit(1 if failures else 0)

func _init():
	check_arena_placement()
	check_stamina()
	check_fallback_drag()
	check_settlement()
	check_round_income()
	check_final_recruits()
	check_sales()
	check_opening_upgrades()
	check_opening_presets()
	var fixture = check_roster_and_placement()
	check_attack_orders()
	check_routes()
	check_campaign_rounds(fixture[0], fixture[1])
	finish()
