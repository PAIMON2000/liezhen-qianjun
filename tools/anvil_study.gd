extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const ORIGINAL = [42, 1221, 505, 344, 719, 930]
const ROUTES = ["direct", "short", "middle", "deep", "block"]

func deploy(seed_id: int, side: int, front: int, route: String, wing: int, cover := 0):
	var game = Model.new(seed_id)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.gold = [0, 0]
	for team in 2:
		var types := [0 if team == side else front, 3, 4]
		var cells := [Vector2i(21,14), Vector2i(13,14), Vector2i(16,7)]
		if cover:
			types.append(2)
			cells.append(Vector2i(21,7) if team == side and cover == 2 else Vector2i(18,14))
		for i in types.size():
			var k: int = types[i]
			game.gold[team] += game.price(team, k)
			var p: Vector2i = cells[i]
			if team == 1: p.x = game.COLS - game.footprints[k].x - p.x
			if wing < 0: p.y = game.ROWS - game.footprints[k].y - p.y
			var err: String = game.buy(team,k,p)
			assert(err == "", err)
	var started: bool = game.start()
	assert(started)
	var rider = game.fighters[side * game.sim.split + 2]
	var foe = game.fighters.slice((1-side) * game.sim.split)
	var x := 1 - 2 * side
	var points := []
	match route:
		"short": points = [foe[0].company.center + Vector2(-80*x, -95*wing)]
		"middle": points = [foe[0].company.center + Vector2(-55*x, -145*wing)]
		"deep": points = [foe[0].company.center + Vector2(-100*x, -170*wing),
			foe[1].company.center + Vector2(100*x, -120*wing)]
	var target = foe[0 if route == "direct" else (2 if route == "block" else 1)]
	for point in points:
		var ok: bool = game.order(side,rider.id,point,true)
		assert(ok)
	var issued: bool = game.order(side,rider.id,target.company.center,true,target.id)
	assert(issued)
	return game

func play(seed_id: int, side: int, front: int, route: String, wing: int, cover: int) -> Dictionary:
	var game = deploy(seed_id, side, front, route, wing, cover)
	var sim = game.sim
	var trace = sim.timeline
	var own: int = side * sim.split
	var foe: int = (1-side) * sim.split
	var pressure := -1
	var bow_curve := []
	var ff14 := -1.0
	while game.phase == "battle" and game.tick < 9000:
		game.step()
		if pressure < 0 and sim._pairs[(foe+2)*sim.team_count+own] > 0: pressure = game.tick
		if game.tick == 210: ff14 = sim._pairs[(own+1)*sim.team_count+own]
		if game.tick <= 600: bow_curve.append(roundi(sim.stat_dealt[foe+1]))
	var cut := {}
	for event in trace.cuts:
		if event.rider == own+2 and event.bow == foe+1: cut = event
	var rear := -1
	for event in trace.rears:
		if event.rider == own+2 and event.target == foe+1:
			rear = event.tick
			break
	return {"seed":seed_id, "side":side, "front":front, "route":route, "wing":wing,
		"cover":cover, "ticks":game.tick, "winner":game.outcome if game.phase == "result" else -2,
		"guard":trace.units[own], "rider":trace.units[own+2], "cut":cut, "rear_bow":rear,
		"pressure":pressure, "ff14":ff14, "bow_curve":bow_curve if route == "direct" else [],
		"left":sim.counts[side], "orders":game.order_log.size(), "enemy_broken":trace.units[foe+1].broken}

# Optional -- <shard> <count> distributes paired seeds without splitting a pair.
func _init():
	var args := OS.get_cmdline_user_args()
	var shard := int(args[0]) if args.size() else 0
	var count := int(args[1]) if args.size() > 1 else 1
	assert(count > 0 and shard >= 0 and shard < count)
	var file := FileAccess.open("res://.work/anvil-p0-%d.jsonl" % shard, FileAccess.WRITE)
	for i in range(shard, 30, count):
		var seed_id: int = ORIGINAL[i] if i < 6 else 51000 + i - 6
		for side in 2:
			for front in [2,0]:
				for wing in ([1] if i < 6 else [1,-1]):
					for route in ROUTES:
						file.store_line(JSON.stringify(play(seed_id,side,front,route,wing,0)))
					if i >= 6 and i < 12:
						for cover in [1,2]:
							file.store_line(JSON.stringify(play(seed_id,side,front,"middle",wing,cover)))
					file.flush()
	print("Anvil complete ", shard)
	quit()
