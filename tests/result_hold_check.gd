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
	check(model.buy(0, 0, Vector2i(12, 6)) == "" and model.buy(1, 0, Vector2i(2, 6)) == "" and model.start(), "round starts")
	var enemy = model.sim.army[model.sim.split]
	enemy.alive = 0
	for m in enemy.men:
		m.hp = 0
	model.step()
	check(model.phase == "result" and model.sim.result != "", "simulation reaches a decided result before presentation")

	var previous_gold: int = model.gold[0]
	var income: int = model.next_income(0)
	g._process(0.016)
	check(g.in_result_hold() and g.result_hold_left > 0.9, "presentation enters a one-second result hold")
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
	g._command("restart_final")
	g._command("next")
	g.flow.finish(g)
	check(g.game == model and g.in_result_hold() and g.archive.size() == 0, "commands and settlement are blocked during hold")

	g._process(0.5)
	check(g.in_result_hold(), "still holding before one full second")
	g._process(0.2)
	check(not g.in_result_hold(), "hold ends after one second")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.buttons.has("next") and not g.buttons.has("battle_stats") and not g.buttons.has("review_round"), "no intermediate report")
	check(model.phase == "deploy" and model.round_no == 2 and g.buttons.has("start"), "next deployment opens without input")
	check(model.gold[0] == previous_gold + income and g.income_amount == income and g.income_left > 0, "pop-up equals actual income")
	check(g.archive.size() == 1, "round is archived once after the hold")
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

	g.queue_free()
	await create_timer(0.1).timeout
	print("Result hold failures ", failures)
	quit(1 if failures else 0)
