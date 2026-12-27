extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures := 0
var g

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		push_error(label)
		failures += 1

func _init() -> void:
	call_deferred("run")

func next_frame() -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

func tap(at: Vector2) -> void:
	g.input.press(g, 0, at, false)
	g.input.release(g, 0, at, false)
	await next_frame()

func screenshot(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/" + name + ".png")

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = Model.new(1221)
	root.add_child(g)
	for i in 4:
		await process_frame
	g.home.privacy_seen = true
	g.room.active = false
	g.game.phase = "deploy"
	g.game.versus = true
	g.game.tiers = [3, 3]
	g.game.gold = [5000, 5000]
	g.selected_kind = 3
	g.deploy_overview = true
	g.deploy_zoom = 1.0
	g.deploy_center = g.game.deploy_bounds.get_center()
	g._resize()
	g._layout()
	await next_frame()
	await tap(g.project(g.game.center(0, 3, Vector2i(12, 4))))
	check(g.preview != g.NO_CELL, "touch creates formation preview")
	check(not g.buttons.has("density") and not g.buttons.has("rotate"), "formation buttons removed during preview")
	var sparse := InputEventKey.new()
	sparse.keycode = KEY_D
	sparse.pressed = true
	g._unhandled_input(sparse)
	await next_frame()
	check(g.placement_density == 1, "density shortcut still selects sparse formation")
	await tap(g.project(g.game.center(0, 3, g.preview, 0, 1)))
	check(g.placement_rot == 1, "sparse preview still rotates")
	var turn := InputEventKey.new()
	turn.keycode = KEY_R
	turn.pressed = true
	for expected in [0, 1]:
		g._unhandled_input(turn)
		await next_frame()
		check(g.placement_rot == expected, "rotation shortcut remains available")
	check(not g.buttons.has("density") and not g.buttons.has("rotate"), "rotation keeps preview uncluttered")
	check(not g.buttons.has("zoom_in") and not g.buttons.has("zoom_out"), "zoom buttons are hidden")
	await screenshot("formation_controls")
	g._command("buy")
	check(g.game.armies[0].size() == 1 and int(g.game.armies[0][0].get("density", 0)) == 1, "touch flow buys sparse rotated company")
	check(g.game.buy(1, 4, Vector2i(2, 6)) == "", "deploy opposing cavalry")
	g._layout()
	await screenshot("formation_deploy")
	g._command("start")
	check(g.game.phase == "battle", "start prototype battle through game command")
	var safety := 0
	while g.game.phase == "battle" and safety < 50000:
		g.game.step()
		safety += 1
	check(g.game.phase == "result", "prototype battle reaches settlement")
	var review = preload("res://src/battle_review.gd").lines(g.game, 0)
	check(review.any(func(line): return line.contains("首次近战前")), "settlement reports measured opening fire window")
	g._process(1.1)
	g._layout()
	await next_frame()
	check(g.game.phase == "deploy" and g.game.round_no == 2 and not g.buttons.has("next"), "return to deployment automatically")
	await screenshot("formation_result")
	print("Formation touch failures: ", failures)
	g.queue_free()
	await create_timer(0.3).timeout
	quit(1 if failures else 0)
