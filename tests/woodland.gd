extends SceneTree
var g
var failures = 0

func _init():
	call_deferred("run")

func check(ok, label):
	if not ok:
		failures += 1
		push_error(label)

func shot(label):
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work"))
	root.get_texture().get_image().save_png("res://.work/fort_%s_%d.png" % [label,root.size.x])

func place(c,p):
	var delta = p-c.center
	for m in c.men:
		m.pos += delta
		m.last_pos = m.pos
	c.center = p

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	for i in 4: await process_frame
	if g.buttons.has("mode_ai"): g._command("mode_ai")
	g._command("map")
	await shot("map")
	g._command("map_pick_0")
	check(g.game.features == null,"empty map")
	g._command("map")
	g._command("map_pick_1")
	g._command("room_continue")
	g._command("opening_0")
	await shot("deploy")
	g._command("start")
	g._command("commit_draft")
	g._command("toggle_flags")
	await shot("start")
	var initial = g.zoom
	g._fit(2.25)
	g._pan(g.field.get_center()-g.project(Vector2(605,166)))
	check(not g.chart_open, "minimap starts folded")
	if g.battle_tools_folded: g._command("tools_unfold")
	g._command("mini_map")
	check(g._chart_visible(), "minimap opens from expanded tools")
	await shot("tower")
	g._fit(initial)
	var game = g.game
	var sim = game.sim
	var terrain = sim.features
	check(terrain.WALLS.size() == terrain.houses.size(), "one sprite per lot")
	for i in range(10, terrain.WALLS.size() - 1):
		var lot: Rect2 = terrain.WALLS[i]
		check(game.BATTLEFIELD.encloses(lot) and not game.DEPLOY_BOUNDS.intersects(lot), "outlying lot %d" % i)
		check(terrain.blocked(lot.get_center() + terrain.origin_offset) and not terrain.forest(lot.get_center() + terrain.origin_offset), "solid lot %d" % i)
		var street_y := 484.0 if lot.position.x < 0 else 64.0
		check(absf(lot.get_center().y - street_y) >= lot.size.y * 0.5 + 80, "formation clearance %d" % i)
		for j in i:
			check(not lot.grow(30).intersects(terrain.WALLS[j]), "alley clearance %d / %d" % [i, j])
	var central: Rect2 = terrain.WALLS.back()
	check(central.get_center() == Vector2(600,310) and terrain.blocked(central.get_center()), "central building anchors every simulated arena")
	for road in [Rect2(-1620, 450, 900, 68), Rect2(2100, 30, 700, 68)]:
		for lot: Rect2 in terrain.WALLS:
			check(not lot.grow(5).intersects(road), "clear town road")
	var cp = game.cp[0]
	g._press(0,g._chart().get_center())
	g._motion(0,g._chart().position+g._chart().size*0.25)
	g._release(0,g._chart().get_center())
	check(g.unproject(g.field.get_center()).distance_to(game.BATTLEFIELD.position+game.BATTLEFIELD.size*0.25)<1,"minimap pan")
	check(game.cp[0]==cp,"free camera")
	g._command("zoom_fit")
	await shot("full")
	g._fit(1.25)
	g._pan(g.field.get_center()-g.project(Vector2(1980,292)))
	await shot("mill")
	g._fit(1)
	var ally = game.fighters[0]
	var enemy = game.fighters.back()
	check(not game.order(0,ally.id,terrain.WALLS[0].get_center() + terrain.origin_offset) and game.cp[0]==cp,"blocked order")
	place(enemy.company,terrain.WOODS[3].get_center() + terrain.origin_offset)
	terrain.refresh(sim)
	check(enemy.company.concealed,"forest concealment")
	check(not game.order(0,ally.id,Vector2.ZERO,false,enemy.id),"hidden targeting")
	await shot("hidden")
	check(not g.flags.has(enemy.id) and not g.locators.has(enemy.id),"hidden markers")
	place(ally.company,enemy.company.center+Vector2(75,0))
	terrain.refresh(sim)
	check(not enemy.company.concealed,"nearby reveal")
	place(ally.company,Vector2(280,146) + terrain.origin_offset)
	enemy.company.reveal_until = sim.tick+3*sim.hz
	terrain.refresh(sim)
	check(not enemy.company.concealed,"attack reveal")
	for f in game.fighters:
		if f.side==1: place(f.company,f.company.center+Vector2(1250,0))
	var keep: Rect2 = terrain.WALLS[0]
	var start: Vector2 = Vector2(keep.position.x - 80,keep.get_center().y) + terrain.origin_offset
	var goal: Vector2 = Vector2(keep.end.x + 80,keep.get_center().y) + terrain.origin_offset
	place(ally.company,start)
	check(game.order(0,ally.id,goal),"order across keep")
	g.selected_id = ally.id
	await shot("route")
	var crossed = false
	for i in 1050:
		sim.step()
		for m in ally.company.men:
			if Rect2(terrain.WALLS[0].position + terrain.origin_offset, terrain.WALLS[0].size).has_point(m.pos): crossed = true
		if ally.company.orders.is_empty(): break
	check(not crossed and ally.company.center.x > goal.x - 16 and ally.company.orders.is_empty(),"detour %s" % ally.company.center)
	place(ally.company,terrain.WOODS[0].get_center() + terrain.origin_offset)
	ally.company.reveal_until = 0
	terrain.refresh(sim)
	check(ally.company.concealed,"friendly concealment")
	await shot("cover")
	print("woodland ",root.size," failures ",failures)
	quit(int(failures>0))
