extends "res://tests/campaign_touch.gd"

const FX = preload("res://src/oak_fx.gd")

class Probe:
	var scale := Vector2.ONE
	var regions: Array = []
	var transforms: Array = []
	func draw_set_transform(p, angle = 0.0, basis = Vector2.ONE):
		transforms.append([p,angle,basis])
	func draw_texture_rect_region(_texture, box, source, _ink):
		regions.append([box,source])

func check_trails():
	var probe := Probe.new()
	for age in 10:
		var phase := float(age)/10.0
		for direction in [1,-1]:
			FX.draw(probe,"knight",Vector2(32,32),32,phase,direction)
		check(probe.regions[-1][1] == probe.regions[-2][1], "mirror uses the same animation cell")
		check(probe.transforms[-2][2] == Vector2(-1,1), "mirror stays anchored")
		check(probe.regions[-1][1].position.x == age*64, "correct timed strike cell")
	FX.draw(probe,"spark",Vector2.ZERO,3,0.0)
	check(probe.regions[-1][0].size == Vector2(12,12), "distant flash retains minimum size")

func run():
	check_trails()
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(42)
	root.add_child(g)
	g.set_process(false)
	g.sound.muted = true
	for i in 3: await process_frame
	var model = g.Model.new(42)
	model.versus = true
	model.phase = "deploy"
	model.tiers = [3,3]
	model.factions = [0,0]
	for side in 2:
		check(model.buy(side,4,Vector2i(12,6)) == "", "deploy rider")
	check(model.start(), "start")
	g.game = model
	g._layout()
	var sim = model.sim
	model.tick = 10
	sim.tick = 10
	for zoom in [g.MAX_ZOOM, 1.55, 0.45]:
		g._fit(zoom)
		for side in 2:
			var c = sim.army[side]
			for i in c.men.size():
				var m = c.men[i]
				m.face = Vector2.RIGHT if side == 0 else Vector2.LEFT
				m.swing = sim.tick-i
				m.pos = model.BOARD.get_center() + Vector2((i-2.4)*g.w*0.132, (side-0.5)*g.h*0.24)/g._battle_scale()
		g.queue_redraw()
		if DisplayServer.get_name() == "headless":
			await process_frame
		else:
			await RenderingServer.frame_post_draw
			if "--capture" in OS.get_cmdline_user_args():
				root.get_texture().get_image().save_png(OS.get_environment("TEMP")+"/rider_%s.png"%zoom)
			check(g.effects._sweeps.size() == (12 if g._unit_scale()*g.Pixels.FIELD_EXTENT*g.scale.x >= 8 else 0), "both sides, six frames")
	print("Rider feedback failures ",failures)
	g.queue_free()
	await create_timer(0.1).timeout
	quit(int(failures>0))
