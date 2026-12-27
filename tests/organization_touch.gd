extends "res://tests/campaign_touch.gd"

func next_frame() -> void:
	await process_frame
	await RenderingServer.frame_post_draw

func prepare(model, faction: int, attacker: int, defender: int) -> void:
	g.game = model
	model.factions = [faction, faction]
	model.phase = "deploy"
	model.versus = true
	model.tiers = [3, 3]
	model.gold = [5000, 5000]
	g.pixels.matchup(faction, faction)
	model.buy(0, attacker, Vector2i(12, 6))
	model.buy(1, defender, Vector2i(2, 6))
	g._resize()
	g._layout()
	await next_frame()

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	for i in 4:
		await process_frame
	g.home.privacy_seen = true
	g.room.active = false
	var model = g.Model.new(11)
	var jade := 0
	for i in model.cfg.factions.size():
		if model.cfg.factions[i].id == "jade":
			jade = i
	await prepare(model, jade, 96, 96)
	g.deploy_overview = true
	g.deploy_zoom = 1.0
	g.deploy_center = model.deploy_bounds.get_center()
	g._resize()
	g._layout()
	await next_frame()
	shot("organization_deploy")
	g._command("start")
	check(model.phase == "battle", "start organization presentation battle")
	g.paused = true
	g._fit()
	g._layout()
	var id: int = model.armies[0][0].id
	g.selected_id = id
	var c = model.fighter(id).company
	g._pan(g.field.get_center() - g.project(g._company_pos(model.fighter(id))))
	check(model.order(0, id, c.center + Vector2(0, 80)), "organization fixture issues a ground order")
	check(c.regrouping and model.cp[0] == 4, "ground order starts movement regroup")
	g.queue_redraw()
	await next_frame()
	shot("organization_order")
	var steps := 0
	while c.regrouping and model.phase == "battle" and steps < 300:
		model.step()
		steps += 1
	g.queue_redraw()
	await next_frame()
	shot("organization_regrouped")
	check(not c.regrouping, "presentation fixture completes regroup")

	model = g.Model.new(42)
	await prepare(model, 0, 31, 1)
	g._command("start")
	check(model.phase == "battle", "start shock presentation battle")
	g.paused = true
	g._fit()
	var shock = model.sim.army[0]
	steps = 0
	while model.sim.charges == 0 and model.phase == "battle" and steps < 600:
		model.step()
		steps += 1
	check(model.sim.charges > 0 and shock.charge_through_ticks > 0 and not shock.regrouping, "shock presentation reaches impact into a breakthrough")
	g._fit(g.MAX_ZOOM)
	g._pan(g.field.get_center() - g.project(shock.center))
	g._layout()
	await next_frame()
	shot("organization_shock_impact")
	var impact_tick: int = model.sim.tick
	var guard = model.sim.army[1]
	var passed := false
	var turned_back := false
	for i in 8 * model.sim.hz:
		if model.phase != "battle":
			break
		model.step()
		if shock.center.x > guard.center.x:
			passed = true
		if passed and shock.charge_through_ticks == 0 and shock.men.any(func(m): return m.swing > impact_tick):
			turned_back = true
			break
	check(shock.target >= 0 and not shock.regrouping, "shock presentation keeps its pursuit target")
	check(passed and turned_back, "shock presentation rides through, turns and strikes again")
	g._pan(g.field.get_center() - g.project(shock.center))
	g._layout()
	await next_frame()
	shot("organization_shock_pursuit")
	print("Organization touch failures: ", failures)
	g.queue_free()
	for i in 3:
		await process_frame
	quit(1 if failures else 0)
