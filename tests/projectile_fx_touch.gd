extends "res://tests/campaign_touch.gd"

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(42)
	root.add_child(g)
	g.set_process(false)
	g.sound.muted = true
	for i in 3: await process_frame
	for key in ["cannon", "teppo", "hive", "catapult", "crossbow", "archer"]:
		var model = g.Model.new(42)
		var kind = model.cfg.units.find_custom(func(u): return u.id == key)
		check(kind >= 0, key)
		if kind < 0: continue
		model.versus = true
		model.phase = "deploy"
		model.tiers = [3, 3]
		model.factions = [model.cfg.factions.find_custom(func(f): return kind in f.recruits),
			model.cfg.factions.find_custom(func(f): return 1 in f.recruits)]
		check(model.buy(0,kind,Vector2i(12,6)) == "", key + " buy")
		check(model.buy(1,1,Vector2i(2,6)) == "", "defender")
		check(model.start(), "start")
		g.game = model
		g._fit(1.55)
		g._layout()
		var sim = model.sim
		var center = model.BOARD.get_center()
		var c = sim.army[0]
		for m in sim.men:
			m.pos = center + Vector2(-180 if m.unit == 0 else 100, (m.id%5-2)*28)
		for i in sim.army[1].men.size():
			sim.army[1].men[i].pos = center + Vector2(48+floori(i/4.0)*22, (i%4-1.5)*28)
		for i in mini(4,c.men.size()):
			var m = c.men[i]
			m.pos = center + Vector2(-185,(i-1.5)*28)
			m.swing = sim.tick
			for j in c.volley:
				sim._launch(m,sim.army[1].men[i],c,100,233,j)
		sim._index()
		var fx = g.effects.projectiles
		g.effects.observe(g)
		if key == "cannon": check(fx.active.size()==4, "muzzles")
		var seen := {}
		for step in 4+sim.missiles[-1].arrival:
			if step:
				sim.tick += 1
				model.tick = sim.tick
				sim._resolve_missiles()
				g.effects.age(1.0/sim.hz)
				g.effects.observe(g)
			for item in fx.active: seen[item.kind] = true
			if step in [0,3,7,9,12] or sim.missiles.is_empty():
				g.queue_redraw()
				if DisplayServer.get_name() == "headless": await process_frame
				else: await RenderingServer.frame_post_draw
				if "--capture" in OS.get_cmdline_user_args() and key == "cannon":
					root.get_texture().get_image().save_png(OS.get_environment("TEMP")+"/legion_fx_%d.png"%step)
		print(key, " ",seen)
		if key == "cannon": check(seen.has("burst") and not seen.has("pierce"), "cannon bursts at first impact without piercing")
		if key == "teppo": check(seen.has("musket") and seen.has("spark"), "gunfire")
		if key in ["crossbow","archer"]: check(seen.has("spark"), "arrow impact")
		if key == "hive": check(seen.has("rocket"), "rockets")
		if key == "catapult": check(seen.has("stone"), "rocks")
		g.effects.age(1.2)
		check(fx.active.is_empty(), "expired")
		for i in 220: sim.cue_projectile("burst",center)
		check(sim.projectile_fx.size() == 192, "bounded pending effects")
		g.effects.observe(g)
		check(fx.active.size() == 96, "bounded active effects")
		sim.cue_projectile("burst",center)
		g.effects.observe(g,true)
		check(fx.active.is_empty() and sim.projectile_fx.is_empty(), "seek clears")
	print("Projectile feedback failures ",failures)
	g.queue_free()
	await create_timer(0.1).timeout
	quit(int(failures>0))
