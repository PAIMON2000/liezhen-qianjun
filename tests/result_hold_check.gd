extends SceneTree

const Frames = preload("res://src/unit_frames.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		push_error(label)
		failures += 1

func _init() -> void:
	call_deferred("run")

func capture(name: String) -> void:
	if OS.get_cmdline_user_args().has("--capture"):
		var image := root.get_texture().get_image()
		image.save_png("res://.work/life-loss-" + name + ".png")

func capture_contribution(g) -> void:
	if not OS.get_cmdline_user_args().has("--capture"): return
	var demo = g.Model.new(7341, true)
	demo.phase = "deploy"
	demo.tiers = [3, 3]
	demo.gold = [10000, 10000]
	demo.versus = true
	demo.faction_passives_enabled = true
	for side in 2:
		for kind in [0, 1, 2, 3, 4]:
			var preferred := Vector2i(demo.COLS - 8 if side == 0 else 6, 8 + kind * 8)
			var cell: Vector2i = demo.nearest_deployment_cell(side, kind, preferred)
			if cell.x >= 0: demo.buy(side, kind, cell)
	if not demo.start(): return
	for _i in 200 * demo.HZ:
		if demo.phase != "battle": break
		demo.step()
		if demo.tick % demo.HZ == 0:
			var damage_rows: Array = demo.sim.company_stats().filter(func(row): return row.side == 0 and row.dealt > 0)
			if damage_rows.size() >= 3 and demo.tick >= 10 * demo.HZ: break
	g.game = demo
	g.dialog = ""
	g.battle_stats_open = false
	g.battle_tools_folded = false
	g.room.active = false
	g.camera.begin_battle(g)
	g._layout()
	if demo.phase == "result": g._process(1.1)
	else: g.paused = false
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	g._command("tools_unfold")
	await RenderingServer.frame_post_draw
	if g.buttons.has("battle_stats") and g.buttons.has("policies"): capture("contribution-collapsed")
	g._command("battle_stats")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	if g.battle_stats_open: capture("contribution")
	g._command("battle_stats_close")
	g._command("tools_fold")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	if not g.buttons.has("battle_stats"): capture("contribution-tools-folded")

func run() -> void:
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	var g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	g._init_memory_placeholders()
	g.set_process(false)
	g.sound.muted = true
	if g.get_window().focus_exited.is_connected(g._on_focus_lost):
		g.get_window().focus_exited.disconnect(g._on_focus_lost)
	for i in 3:
		await process_frame

	g.room.active = false
	var model = g.game
	model.phase = "deploy"
	model.tiers = [1, 1]
	g.paused = false
	var first_cell: Vector2i = model.nearest_deployment_cell(0, 0, Vector2i(12, 6))
	var second_cell: Vector2i = model.nearest_deployment_cell(1, 0, Vector2i(2, 6))
	var started: bool = model.buy(0, 0, first_cell) == "" and model.buy(1, 0, second_cell) == "" and model.start()
	check(started, "round starts with valid live deployment cells")
	if not started:
		g.queue_free()
		quit(1)
		return
	g.camera.begin_battle(g)
	g._layout()
	g._command("battle_stats")
	await RenderingServer.frame_post_draw
	check(g.battle_stats_open and g.dialog == "" and not g.paused, "statistics opens as a HUD while combat keeps running")
	check(g.buttons.has("pause") and g.renderer.panel_at(g.renderer.battle_stats_overlay_bounds(g).position + Vector2(20, 20)), "battle controls remain and chart consumes its own input")
	var live_tick: int = model.tick
	g._process(0.25)
	check(model.tick > live_tick, "simulation advances with statistics open")
	var enemy = model.sim.army[model.sim.split]
	enemy.alive = 0
	for m in enemy.men:
		m.hp = 0
	model.step()
	check(model.phase == "result" and model.sim.result != "", "simulation reaches a decided result before presentation")

	var previous_gold: int = model.gold[0]
	var income: int = model.next_income(0)
	g._process(0.016)
	check(g.in_result_hold() and g.life_loss_effect() and g.result_hold_left > 0.9, "presentation enters the one-second life-loss effect hold")
	var positions: Array = model.sim.men.map(func(m): return m.pos)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.buttons.has("next") and not g.buttons.has("review_round") and not g.buttons.has("battle_stats"), "result buttons stay hidden during hold")

	g._process(0.4)
	var all_idle := true
	for c in model.sim.army:
		for m in c.men:
			if m.hp > 0:
				var pose: int = Frames.pose(m, c, g.result_pose_tick(), model.sim.men, g.in_result_hold())
				if pose < Frames.IDLE or pose > Frames.IDLE + 1:
					all_idle = false
	var positions_same: bool = positions == model.sim.men.map(func(m): return m.pos)
	check(g.in_result_hold() and positions_same and all_idle, "units stand idle in place throughout the hold")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	capture("flight")
	g._command("restart_final")
	g._command("next")
	g.flow.finish(g)
	check(g.game == model and g.in_result_hold() and g.archive.size() == 0, "commands and settlement are blocked during hold")

	g._process(0.21)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.life_loss_age() >= g.LifeLossFx.IMPACT_AT, "effect reaches the avatar before life mark slash finishes")
	capture("impact")
	g._process(0.29)
	check(g.in_result_hold(), "still holding before the life-loss effect ends")
	await RenderingServer.frame_post_draw
	capture("slash")
	g._process(0.2)
	check(not g.in_result_hold(), "hold ends after the life-loss effect")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.buttons.has("next") and g.battle_stats_open and g.buttons.has("battle_stats_close") and not g.buttons.has("review_round"), "automatic round transition retains an open statistics chart")
	check(model.phase == "deploy" and model.round_no == 2 and g.buttons.has("start"), "next deployment opens without input")
	check(model.gold[0] == previous_gold + income and g.income_amount == income and g.income_left > 0, "pop-up equals actual income")
	check(g.archive.size() == 1, "round is archived once after the hold")
	check(g.dialog == "" and g.buttons.has("stats_taken"), "previous-round contribution chart is non-modal")
	capture("statistics")
	g._command("stats_taken")
	check(g.battle_stats_metric == "taken", "chart can rank by damage taken")
	g._command("battle_stats_close")
	await RenderingServer.frame_post_draw
	check(not g.battle_stats_open and g.buttons.has("battle_stats") and g.dialog == "" and model.gold[0] == previous_gold + income and model.round_no == 2, "closing chart keeps the next deployment and income")
	g._process(0.2)
	await RenderingServer.frame_post_draw
	check(g.archive.size() == 1, "archive is not duplicated after the hold")

	g._process(1.6)
	check(g.income_left == 0 and model.gold[0] == previous_gold + income, "float expires without a second credit")
	model.life[1] = 1
	check(model.start(), "start elimination round")
	for i in range(model.sim.split, model.sim.army.size()):
		var foe = model.sim.army[i]
		foe.alive = 0
		for man in foe.men: man.hp = 0
	model.step()
	g._process(1.1)
	await RenderingServer.frame_post_draw
	check(model.match_over and model.life[1] == 0 and model.phase == "result", "elimination stays on the final result")
	check(g.buttons.has("battle_stats") and not g.buttons.has("next") and g.income_left == 0, "final report has no income")
	check(g.archive.size() == 2, "both rounds saved")
	await capture_contribution(g)

	g.queue_free()
	await create_timer(0.1).timeout
	print("Result hold failures ", failures)
	quit(1 if failures else 0)
