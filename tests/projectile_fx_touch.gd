extends "res://tests/campaign_touch.gd"

class DamageMarkProbe extends RefCounted:
	var damage_marks_visible := false
	var field := Rect2(-100, -100, 200, 200)
	var scale := Vector2.ONE
	var rings: Array = []
	func project(point: Vector2) -> Vector2: return point * 2 + Vector2(3, 5)
	func _battle_scale() -> float: return 2.0
	func draw_texture_rect_region(_texture: Texture2D, destination: Rect2, source: Rect2, _modulate: Color) -> void:
		var art_radius := (source.size.x - 5.0) * 0.5
		rings.append([destination.get_center(), destination.size.x / source.size.x * art_radius])

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(42)
	root.add_child(g)
	g.set_process(false)
	g.sound.muted = true
	for i in 3: await process_frame
	check(not g.damage_marks_visible, "damage marks off by default")
	var ribbon = g.renderer.ribbon
	var peers := ["battle_stats", "policies", "book", "toggle_flags", "mini_map", "toggle_marks"]
	for width in [640.0, 844.0]:
		var safe: Rect2 = g.UI.content_bounds(width, 360)
		var grid: Dictionary = ribbon.tool_grid(peers, safe.end.x - 1, 292, 46)
		for row in 3:
			var info: Rect2 = grid[peers[row]]
			var display: Rect2 = grid[peers[row + 3]]
			check(info.size == display.size and info.position.y == display.position.y and display.end.x + ribbon.COLUMN_GAP == info.position.x, "aligned peer row " + str(row))
		for key in grid:
			check(safe.encloses(grid[key]) and grid[key].size.y >= 44, "peer target in content safe area " + key)
		var draft: Dictionary = ribbon.tool_grid(["policies", "book", "toggle_flags", "mini_map"], safe.end.x - 1, 292, 46)
		for key in draft: check(draft[key] == grid[key], "draft retains anchor " + key)
		var no_policy: Dictionary = ribbon.tool_grid(["battle_stats", "book", "toggle_flags", "mini_map", "toggle_marks"], safe.end.x - 1, 292, 46)
		check(no_policy.battle_stats.end.y + ribbon.ROW_GAP == no_policy.book.position.y and no_policy.book == grid.book, "absent policy leaves no internal information gap")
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
		if key == "cannon":
			g.battle_tools_folded = false
			var tools: Dictionary = g.renderer.battle_ribbon_layout(g)
			check(tools.has("toggle_marks") and tools.toggle_marks.size == tools.toggle_flags.size, "mark is a peer battle tool")
			for tool in tools:
				if tool != "toggle_marks": check(not tools.toggle_marks.intersects(tools[tool]), "mark tool clear of " + tool)
			var fallback = preload("res://src/campaign_renderer.gd").new()
			var fallback_tools: Dictionary = fallback.battle_ribbon_layout(g)
			check(fallback_tools.has("toggle_marks") and fallback_tools.toggle_marks.size == fallback_tools.toggle_flags.size, "mark tool on alternate skin ribbon")
			for tool in fallback_tools:
				if tool != "toggle_marks": check(not fallback_tools.toggle_marks.intersects(fallback_tools[tool]), "alternate ribbon mark clear of " + tool)
			g.battle_tools_folded = true
			check(not g.renderer.battle_ribbon_layout(g).has("toggle_marks") and not fallback.battle_ribbon_layout(g).has("toggle_marks"), "folding hides mark control")
			g._command("toggle_marks")
			check(not g.damage_marks_visible, "folded toolbar cannot toggle marks")
			g.battle_tools_folded = false
			g._command("toggle_marks")
			check(g.damage_marks_visible, "mark command enables circles")
			g._command("toggle_marks")
			check(not g.damage_marks_visible, "mark command disables circles")
			g._command("toggle_marks")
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
		var seen_radius := false
		var compared := false
		for step in 4+sim.missiles[-1].arrival:
			if step:
				sim.tick += 1
				model.tick = sim.tick
				sim._resolve_missiles()
				g.effects.age(1.0/sim.hz)
				g.effects.observe(g)
			for item in fx.active: seen[item.kind] = true
			for mark in fx.damage_ranges:
				var radius: float = sim.CANNON_IMPACT_RADIUS if key == "cannon" else maxf(c.splash, c.arrow_area)
				if is_equal_approx(mark.radius, radius): seen_radius = true
			if key == "cannon" and not compared and not fx.damage_ranges.is_empty() and "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
				compared = true
				g.battle_tools_folded = false
				g.queue_redraw()
				await RenderingServer.frame_post_draw
				check(g.buttons.has("toggle_marks"), "visible mark button during cannon impact")
				for tool in g.buttons:
					if tool != "toggle_marks": check(not g.buttons.toggle_marks.intersects(g.buttons[tool]), "visible mark button clear of " + tool)
				root.get_texture().get_image().save_png(OS.get_environment("TEMP") + "/legion_damage_marks_on.png")
				await button("toggle_marks")
				check(not g.damage_marks_visible, "touch disables damage marks")
				root.get_texture().get_image().save_png(OS.get_environment("TEMP") + "/legion_damage_marks_off.png")
				await button("toggle_marks")
				check(g.damage_marks_visible, "touch restores damage marks")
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
		check(seen_radius == (key in ["cannon", "hive", "catapult", "archer"]), key + " actual area radius recorded only for area attacks")
		g.effects.age(1.2)
		check(fx.active.is_empty() and fx.damage_ranges.is_empty(), "expired effects and markers")
		if key == "cannon":
			var probe := DamageMarkProbe.new()
			sim.cue_projectile("burst", center, Vector2.ZERO, sim.CANNON_IMPACT_RADIUS, 0)
			g.effects.observe(g)
			# Use a known visible point and doubled camera scale to verify exact geometry.
			fx.damage_ranges[0].pos = Vector2(8, 9)
			fx.draw_damage_ranges(probe)
			check(probe.rings.is_empty() and not fx.active.is_empty(), "checkbox off draws no circle but preserves effect")
			probe.damage_marks_visible = true
			fx.draw_damage_ranges(probe)
			check(probe.rings.size() == 1 and probe.rings[0][0].is_equal_approx(Vector2(19, 23)) and is_equal_approx(probe.rings[0][1], sim.CANNON_IMPACT_RADIUS * 2), "checkbox on draws original art centered on exact projected blast radius")
			fx.age(0.95)
			check(fx.active.is_empty() and fx.damage_ranges.size() == 1, "circle remains briefly after blast art expires")
			fx.age(0.25)
			check(fx.damage_ranges.is_empty(), "circle fades and expires")
		for i in 220: sim.cue_projectile("burst",center)
		check(sim.projectile_fx.size() == 192, "bounded pending effects")
		g.effects.observe(g)
		check(fx.active.size() == 96, "bounded active effects")
		sim.cue_projectile("burst",center)
		g.effects.observe(g,true)
		check(fx.active.is_empty() and fx.damage_ranges.is_empty() and sim.projectile_fx.is_empty(), "seek clears")
	print("Projectile feedback failures ",failures)
	g.queue_free()
	await create_timer(0.1).timeout
	quit(int(failures>0))
