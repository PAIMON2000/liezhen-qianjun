extends "res://tests/campaign_touch.gd"

const OakFX = preload("res://src/oak_fx.gd")

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(42)
	g.sound.muted = true
	root.add_child(g)
	g.set_process(false)
	for i in 3: await process_frame
	var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/fx_clips.json"))
	check(clips.size()==OakFX.CLIPS.size(),"clip count")
	for key: String in clips:
		var clip: Array = clips[key]
		check(OakFX.CLIPS.get(key)==Vector3i(int(clip[0]),int(clip[1]),int(clip[2])),key)
	check(OakFX.texture().get_size()==Vector2(768,64*clips.size()),"atlas size")
	for kind in [1,31,4,0,2,3,5,6]:
		var model = g.Model.new(42)
		model.factions = [0,0]
		model.versus = true
		model.phase = "deploy"
		model.tiers = [3,3]
		model.enable_policies()
		check(model.buy(0,kind,Vector2i(20,6))=="","home")
		check(model.buy(1,0,Vector2i(2,6))=="","away")
		if not model.start():
			check(false,"start")
			break
		g.game = model
		g.pixels.matchup(0,0)
		g._fit(g.MAX_ZOOM)
		g._layout()
		var sim = model.sim
		var c = sim.army[0]
		var first = -1
		var captured = false
		var impact = false
		var landed_at := -1
		while model.phase == "battle" and sim.tick<1200:
			model.step()
			if first<0 and c.first>=0: first=c.first
			var at = c.center
			var incoming = sim.projectile_fx.filter(func(item):return item.get("source_unit",-1)==0)
			if not incoming.is_empty(): at=incoming[0].pos
			if landed_at>=0 and not g.effects.projectiles.active.is_empty():
				at=g.effects.projectiles.active[0].pos
			g._pan(g.field.get_center()-g.project(at))
			g.effects.age(1.0/sim.hz)
			g.effects.observe(g)
			var active = g.effects.projectiles.active.filter(func(item):return item.get("source_unit",-1)==0)
			var landed = not active.is_empty() and not impact
			if landed:
				impact=true
				landed_at=sim.tick
			if first<0: continue
			var age = sim.tick-first
			if age in [0,1,2,3,4,5] or landed or (landed_at>=0 and sim.tick-landed_at==3):
				var before = sim.rng.state
				g.queue_redraw()
				await RenderingServer.frame_post_draw
				check(before==sim.rng.state,"render is read-only")
				if "--capture" in OS.get_cmdline_user_args():
					root.get_texture().get_image().save_png("res://.work/oak-live-%02d-%02d.png"%[kind,age])
				captured = true
			if age>=5 and (kind not in [3,5,6] or (landed_at>=0 and sim.tick-landed_at>=3)):break
		check(captured,"first contact %d"%kind)
		if kind in [3,5,6]:check(impact,"projectile %d"%kind)
		print("Oak ",kind," first ",first," tick ",sim.tick)
	print("Oak feedback failures ",failures)
	g.queue_free()
	await process_frame
	quit(int(failures>0))
