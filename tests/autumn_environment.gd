extends SceneTree

var g
var env
var out
var report := {}
var requested: Vector2i
var args := OS.get_cmdline_user_args()

func _init():
	call_deferred("run")

func frame():
	if root.size != requested:
		root.mode = Window.MODE_WINDOWED
		root.size = requested
		await process_frame
		g._resize()
	g.queue_redraw()
	await RenderingServer.frame_post_draw

func shot(label):
	await frame()
	var im = root.get_texture().get_image()
	assert(im.get_size() == requested)
	var err = im.save_png(out + label + ".png")
	assert(err == OK)

func setup(index):
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(337)
	root.add_child(g)
	for i in 4: await process_frame
	g.set_process(false)
	g.home.mode = "ai"
	g.room.active = false
	g.room.map_index = index
	g.room.picker = ""
	g.dialog = ""
	g.settings_open = false
	g.game.phase = "deploy"
	g.game.cfg.rounds = 1
	g.game.tiers = [3,3]
	g.game.gold = [2000,2000]
	g.game.factions = [0,0]
	g.pixels.matchup(0,0)
	g.policies.reset()
	g.game.features = g.Model.Features.new(index)
	var rows = [[31,16,8,0],[0,21,12,0],[1,20,18,0],[3,14,16,0]]
	for side in 2:
		for item in rows:
			var cell := Vector2i(item[1],item[2])
			if side == 1:
				cell.x = g.game.COLS - cell.x - g.game.footprint_of(item[0],item[3],0).x
			var err = g.game.buy(side,item[0],cell,item[3],0)
			assert(err == "",str(err))
		g.game.gold[side] = 0
	g._refresh_map()
	g.camera.layout(g)
	g._fit()
	await frame()
	env = g.landscape.oak_trial.get("autumn")
	var f = g.game.features
	report[str(index)] = {"WOODS":f.WOODS,"WALLS":f.WALLS,"origin_offset":f.origin_offset,"bounds":g.game.BATTLEFIELD,"rows":rows}
	print(index," ",f.origin_offset," ",f.WOODS.slice(0,3)," ",f.WALLS.slice(0,3))

func start():
	g._command("start")
	if g.dialog == "reserve": g._command("commit_draft")
	assert(g.game.phase == "battle")
	assert(g.game.sim.bounds == g.game.BATTLEFIELD)
	g._sync_battle_flags()
	g.notice_time = 0
	g.set_process(false)
	await frame()
	print(g.game.sim.counts," ",g.zoom," ",g.game.features.map_index," ",g.game.sim.bounds)

func step():
	g.game.step()

func series(stage):
	var deploy = stage == "deploy"
	var normal = g.deploy_zoom if deploy else g.zoom
	var pan = g.camera_pan
	var center = g.deploy_center
	for mode in ["default","far","near","expanded"]:
		var level = {"far":g.FULL_VIEW,"near":g.MAX_ZOOM}.get(mode,normal)
		if deploy:
			g.deploy_zoom = level
			g.deploy_center = center if mode != "far" else g.game.BATTLEFIELD.get_center()
			if mode == "expanded": g._command("menu")
		else:
			g._command("tools_unfold" if mode == "expanded" else "tools_fold")
			g._fit(level)
			if level == normal: g.camera_pan = pan
		await frame()
		var label = stage+"-"+mode
		report[label] = [g.game.tick,g.zoom,g.deploy_zoom,g.camera_pan,g.dialog]
		if env: env.enabled = false
		await shot(label+"-before")
		if env:
			env.enabled = true
			await shot(label+"-after")
		if deploy and mode == "expanded": g._command("close")

func bench():
	var samples := {false:[],true:[]}
	for pass_id in 8:
		for on in ([false,true] if pass_id%2 == 0 else [true,false]):
			env.enabled = on
			for i in 5: await frame()
			for i in 15:
				var begin = Time.get_ticks_usec()
				await frame()
				samples[on].append(Time.get_ticks_usec()-begin)
			report["calls_after" if on else "calls_before"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	for on in [false,true]:
		var times = samples[on]
		times.sort()
		report["perf_after" if on else "perf_before"] = [times[59],times[113]]
		print("perf us ",on," ",times[59]," ",times[113])

func layers():
	g._command("tools_fold")
	g._fit(0.77)
	for label in ["static","leaves","clouds","waves","all"]:
		env.wind.clouds = label in ["clouds","all"]
		env.wind.waves = label in ["waves","all"]
		env.wind.leaves = label in ["leaves","all"]
		await shot(label)

func region(index):
	g.queue_free()
	await process_frame
	await setup(index)
	await start()
	g._command("tools_fold")
	var sim = g.game.sim
	if index == 102:
		var patch = g.game.features.WOODS[1]
		var red = g.game.fighters[4]
		var c = red.company
		step()
		var target = patch.get_center()+Vector2(42,0)
		print("moving ",c.center," ",target," ",g.game.order(1,red.id,target))
		g._fit(2.2)
		await frame()
		g._pan(g.field.get_center()-g.project(patch.get_center()))
		var entered = false
		var approach = false
		for i in 260:
			step()
			if i%12 == 0 and c.center.distance_to(target)>40: g.game.order(1,red.id,target)
			if not approach and c.center.x > patch.position.x-18:
				approach = true
				await shot("cherry-approach")
			if not entered and patch.has_point(c.center) and g.game.features.forest(c.center):
				entered = true
				report["cherry"] = [g.game.tick,c.center,patch,c.concealed]
				await shot("cherry-entry")
				g.flow.replaying = true
				g.archive.seat = 1
				await shot("cherry-own")
				for j in 14: step()
				await shot("cherry-pass")
				break
		print("cherry ",entered," ",c.center)
	else:
		while sim.missiles.size() < 4 and g.game.tick < 180: step()
		for i in 4: step()
		print("snow shots ",sim.missiles.size())
		report["snow"] = [g.game.tick,sim.missiles.size()]
		g._fit(1.55)
		await shot("snow-flight")
		g._fit(2.5)
		await shot("snow-near")

func run():
	requested = root.size
	out = "res://.work/arena-preview/%dx%d/" % [root.size.x,root.size.y]
	if "--static" in args: out += "static-review/"
	if not "--watch" in args: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	await setup(10)
	assert(env != null)
	if "--static" in args:
		env.wind.clouds = false
		env.wind.waves = false
		env.wind.leaves = false
	if not "--watch" in args: await series("deploy")
	await start()
	if "--watch" in args:
		while g.game.tick < 42 and g.game.phase == "battle": step()
		if not g.paused: g._command("pause")
		g.set_process(true)
		g.queue_redraw()
		print("Interactive preview ",g.game.tick," paused ",g.paused)
		return
	while g.game.phase == "battle" and g.game.tick < 400 and not g.game.sim.men.any(func(m): return m.hit >= 0): step()
	print("first ",g.game.tick)
	await series("contact")
	for i in 48: step()
	print("melee ",g.game.tick," ",g.game.sim.counts)
	await series("melee")
	if "--static" in args:
		quit()
		return
	await bench()
	await layers()
	await region(102)
	await region(105)
	FileAccess.open(out+"run.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	quit()
