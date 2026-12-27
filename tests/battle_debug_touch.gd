extends "res://tests/campaign_touch.gd"

func next_frame() -> void:
	await process_frame
	await RenderingServer.frame_post_draw

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	for i in 4:
		await process_frame
	g.home.privacy_seen = true
	g.room.active = false
	var model = g.Model.new(123)
	g.game = model
	model.factions = [2, 7]
	model.phase = "deploy"
	model.versus = true
	model.tiers = [5, 5]
	model.gold = [5000, 5000]
	g.pixels.matchup(2, 7)
	check(model.buy(0, 20, Vector2i(12, 6)) == "", "deploy shock cavalry for decision view")
	check(model.buy(1, 57, Vector2i(2, 6)) == "", "deploy archers for decision view")
	g._command("start")
	g.paused = true
	g._fit()
	g.selected_id = model.armies[0][0].id
	var event := InputEventKey.new()
	event.keycode = KEY_F9
	event.pressed = true
	g._unhandled_input(event)
	check(g.renderer.debug_view.enabled, "F9 enables the decision inspector in a debug build")
	var steps := 0
	while model.sim.army[0].charge_through_ticks <= 0 and model.phase == "battle" and steps < 600:
		model.step()
		g.renderer.debug_view.observe(g)
		steps += 1
	check(model.sim.army[0].charge_through_ticks > 0, "decision view fixture reaches a breakthrough")
	g.queue_redraw()
	await next_frame()
	var events: Array = g.renderer.debug_view.recent_events(0, model.sim.tick, model.sim.hz, 20)
	check(events.any(func(entry): return "贯阵开始" in entry[2]), "rendered decision view has its breakthrough timeline")
	check(g.renderer.debug_view._branch(model.sim, model.sim.army[0], model.sim.army[0].men[0]).contains("贯阵"),
		"decision view explains the active breakthrough branch")
	shot("battle_debug_f9")
	event = InputEventKey.new()
	event.keycode = KEY_F9
	event.pressed = true
	g._unhandled_input(event)
	check(not g.renderer.debug_view.enabled, "F9 closes the decision inspector")
	print("Battle decision view failures: ", failures)
	g.queue_free()
	for i in 3:
		await process_frame
	quit(1 if failures else 0)
