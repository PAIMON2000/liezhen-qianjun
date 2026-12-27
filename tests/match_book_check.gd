extends "res://tests/campaign_touch.gd"

const Scene = preload("res://skins/golden_plain.tscn")

func tap(at: Vector2):
	if DisplayServer.get_name() != "headless":
		await super(at)
		return
	touch(at, true)
	touch(at, false)
	await process_frame
	await process_frame

func _wonder_pair(nations: Array, expected: Array) -> void:
	var model = g.Model.new(1221)
	model.factions = nations
	model.versus = true
	model.phase = "deploy"
	model.round_no = 5
	model.enable_policies()
	for side in 2:
		check(model.choose_policy(side, 0), "choose wonder")
		check(model.buy(side, model.recruits(side)[0], Vector2i(6, 6)) == "", "deploy base troop")
		if model.site_limit(side):
			check(model.auto_sites(side), "place wonder")
	check(model.start(), "start wonder match")
	g.game = model
	g.pixels.matchup(nations[0], nations[1])
	g.selected_id = 10000
	g.inspected_enemy = -1
	model.fighter(10000).company.focus = model.fighter(10010).unit
	g.queue_redraw()
	await process_frame
	if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("book")
	for side in 2:
		var f = model.fighter(10000 + side * 10)
		var unit = g.book.special_units[side]
		var stats = g.book.stats(model, f.kind, side)
		check(unit.name == expected[side] and unit.count == f.company.total, "special card identity")
		check(stats[0] == f.company.max_hp and stats[1] == f.company.power, "special combat values")
		check(stats[5] == f.company.total * f.company.max_hp, "special total health")
		check(g.book.skills(unit) != g.book.skills(model.unit(f.kind)), "special mechanics")
		check(g.book.rosters[nations[side]].size() == 8 and g.book.page == 0, "unchanged roster")
		if f.special == "mirage":
			check(stats[2] == "无" and stats[3] == "无", "decoys have no attack")
	shot("book_" + model.faction_id(0))
	if DisplayServer.get_name() != "headless":
		var before = root.get_texture().get_image()
		g._process(0.25)
		await RenderingServer.frame_post_draw
		var after = root.get_texture().get_image()
		for side in 2:
			var area = g.buttons["book_side_%d" % side]
			var card = Rect2i(Rect2(g.to_global(area.position), area.size * g.scale))
			check(before.get_region(card).get_data() != after.get_region(card).get_data(), expected[side] + " animates")
		check(model.tick == 0, "preview does not advance the battle")
	await button("book_pick_%d" % g.book.pair[0])
	check(not g.book.special_units.has(0) and g.book.special_units.has(1), "pick original troop independently")
	await button("book_close")
	g.selected_id = -1
	g.inspected_enemy = 10010
	await button("book")
	check(g.book.active == 1 and g.book.special_units[1].name == expected[1], "inspect enemy wonder")
	await button("book_close")
	model.fighter(10010).company.concealed = true
	await button("book")
	check(g.book.special_units.is_empty(), "skip hidden wonder")
	await button("book_close")
	g.inspected_enemy = -1

func run():
	g = Scene.instantiate()
	g.sound.path = ""
	g.sound.muted = true
	root.add_child(g)
	g.set_process(false)
	for i in 4: await process_frame
	await button("mode_ai")
	await button("faction_0")
	await button("country_2")
	await button("faction_1")
	await button("country_3")
	await button("room_continue")
	await button("book")
	check(g.book.pair==[15,23],"opening uses opposing roster")
	await button("book_close")
	await button("opening_0")
	await button("kind_17")
	await button("book")
	check(g.book.pair==[17,25],"match archers across factions")
	await button("book_close")
	if g.buttons.has("undo_buy"): await button("undo_buy")
	await button("start")
	await button("commit_draft")
	var own = g.game.fighters[0]
	var opponent = g.game.fighters[g.game.sim.split]
	g.selected_id = own.id
	own.company.focus = opponent.unit
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("book")
	check(g.book.pair==[own.kind,opponent.kind],"visible focus wins")
	shot("match_book")
	await button("book_close")
	var remaining = g.game.fighters[opponent.unit+2]
	for f in g.game.fighters:
		if f.side==1: f.company.concealed = f.unit!=remaining.unit
	await button("book")
	check(g.book.pair[1]==remaining.kind,"skip hidden target")
	await button("book_close")
	await _wonder_pair([g.Pixels.GAUL, g.Pixels.PEACOCK], ["旗手", "巨型白象"])
	await _wonder_pair([g.Pixels.FUSANG, g.Pixels.SULTANATE], ["幻影卫士", "幻象"])
	for seat in 2:
		g.duel = g.Versus.new(seat,[2,3],123)
		g._set_online_board(g.duel.draft())
		g._command("opening_0")
		g._command("book")
		check(g.book.pair==([15,23] if seat==0 else [23,16]),"local draft order and closest unit type")
		g._command("book_close")
	g.duel = g.Versus.new(1,[3,3],123)
	g._set_online_board(g.duel.draft())
	g._command("opening_0")
	g._command("book")
	check(g.book.pair==[23,23],"mirror match compares identical units")
	print("Match book failures ",failures)
	g.queue_free()
	await process_frame
	quit(int(failures>0))
