extends "res://tests/campaign_touch.gd"

var report := {}
var graphics := DisplayServer.get_name() != "headless"
var residue

func setup(on: bool, oversized := false) -> void:
	g.game = g.Model.new(8137)
	g.game.versus = true
	g.game.phase = "deploy"
	g.game.factions = [1, 1]
	g.game.tiers = [3, 3]
	g.game.gold = [100000, 100000]
	g.game.features = null
	# Maximum normal company count, with melee, crossbows and cannon on both sides.
	for side in 2:
		for row in 5:
			for col in 4:
				var kind: int = [14, 9, 9, 8][col] if side == 0 else [8, 9, 9, 14][col]
				var cell := Vector2i(10 + col * 3, 1 + row * 6)
				check(g.game.buy(side, kind, cell) == "", "large battle buy %d %d %s" % [side, kind, cell])
	if oversized:
		# Only the synthetic cap test doubles soldier counts. No simulation steps.
		for kind in [8, 9, 14]:
			g.game.cfg.units[kind].count *= 2
	check(g.game.start(), "large battle start")
	g.effects.reset()
	residue = g.effects.projectiles.residue
	residue.enabled = on
	g._fit(0.95)
	g._layout()
	g.effects.observe(g)

func statistics(samples: Array) -> Dictionary:
	samples.sort()
	var total := 0.0
	for sample in samples:
		total += sample
	return {"mean_ms": total / samples.size() / 1000.0,
		"p50_ms": samples[samples.size() / 2] / 1000.0,
		"p95_ms": samples[ceili(samples.size() * 0.95) - 1] / 1000.0,
		"samples": samples.size()}

func counts() -> Array:
	return [residue.arrows.size(), residue.smoke.size(), residue.corpses.size()]

func state() -> int:
	var sim = g.game.sim
	var soldiers := []
	for m in sim.men:
		soldiers.append([m.pos, m.hp, m.died, m.ammo])
	return hash([sim.summary(), soldiers, sim.rng.state])

func advance() -> int:
	g.game.step()
	g.effects.age(1.0 / g.game.HZ)
	var start := Time.get_ticks_usec()
	g.effects.observe(g)
	return Time.get_ticks_usec() - start

func live_run(on: bool, capture: bool) -> Dictionary:
	setup(on)
	var samples := []
	var observe_samples := []
	var peak := [0, 0, 0]
	var sim = g.game.sim
	var initial: int = sim.men.size()
	var painted := false
	var dense_painted := false
	var snapshots := []
	for i in 1800:
		if g.game.phase != "battle": break
		var start := Time.get_ticks_usec()
		observe_samples.append(advance())
		samples.append(Time.get_ticks_usec() - start)
		var n := counts()
		for j in 3: peak[j] = maxi(peak[j], n[j])
		var early: bool = not painted and n[0] >= 25 and n[1] >= 3 and n[2] >= 15
		var dense: bool = not dense_painted and n[0] >= 180 and n[1] >= 3 and n[2] >= 40
		if capture and (early or dense):
			painted = true
			dense_painted = dense_painted or dense
			var snapshot := {"tick": sim.tick, "counts": n, "alive": sim.men.filter(func(m): return m.hp > 0).size()}
			if graphics:
				frame_battle()
				snapshot["render"] = await render_pair("dense" if dense else "live")
			snapshots.append(snapshot)
		if i % 90 == 0: await process_frame
	return {"initial_soldiers": initial, "companies": sim.army.size(), "ticks": sim.tick,
		"state": state(), "peak": peak, "cpu_step": statistics(samples),
		"cpu_observe": statistics(observe_samples), "snapshots": snapshots}

func frame_battle() -> void:
	# Center the actual formation bounds (arena origins vary by seed).
	var bounds: Rect2 = g.camera.formation_bounds(g)
	for arrow in residue.arrows: bounds = bounds.expand(arrow.pos)
	for cloud in residue.smoke: bounds = bounds.expand(cloud.pos)
	for record in residue.corpses.values(): bounds = bounds.expand(record.pos)
	bounds = bounds.grow(45)
	g.zoom = 1.0
	var base: float = g._battle_scale()
	g.zoom = minf(1.15, minf((g.w - 50) / bounds.size.x, (g.h - 160) / bounds.size.y) / base)
	g.camera_pan = (g.game.BATTLEFIELD.get_center() - bounds.get_center()) * g._battle_scale()
	g.flags_visible = false

func frame() -> void:
	if root.mode != Window.MODE_WINDOWED or root.size != Vector2i(1280, 720):
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		await process_frame
		g._resize()
		frame_battle()
	g.queue_redraw()
	await RenderingServer.frame_post_draw

func render_pair(label: String) -> Dictionary:
	var samples := {false: [], true: []}
	var metrics := {}
	for pass_id in 6:
		for on in ([false, true] if pass_id % 2 == 0 else [true, false]):
			residue.enabled = on
			for i in 5: await frame()
			for i in 20:
				# Exercise an instance rebuild every other frame, conservatively
				# covering new impacts at the 15 Hz simulation cadence.
				if on and i % 2 == 0: residue._arrow_dirty = true
				var start := Time.get_ticks_usec()
				await frame()
				samples[on].append(Time.get_ticks_usec() - start)
			if pass_id == 5:
				var suffix := "on" if on else "off"
				metrics[suffix] = {"resolution": str(root.size), "draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
					"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
					"static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
					"texture_memory_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)}
				var screenshot := root.get_texture().get_image()
				check(screenshot.get_size() == Vector2i(1280, 720), "benchmark screenshot resolution")
				screenshot.save_png("res://.work/residue-%s-%s.png" % [label, suffix])
	for on in [false, true]:
		metrics["on" if on else "off"]["frame"] = statistics(samples[on])
	residue.enabled = true
	return metrics

func weapon_check() -> void:
	var cfg: Dictionary = g.Model.new(8137).cfg
	var fx_script = preload("res://src/battle_residue.gd")
	var expected_arrows := ["archer", "crossbow", "burgher", "yulin", "repeater", "yumi", "longbow",
		"royalbow", "hunter", "taiga", "steppe_bow", "horsebow", "mangudai", "desert_bow",
		"desert_horsebow", "toxotai", "deccan", "royal_horsebow", "nubian", "dune_archer", "canopy",
		"eagle_bow", "aragon", "lagoon", "abbey", "basilica"]
	var tested := []
	for kind in cfg.units.size():
		var unit: Dictionary = cfg.units[kind]
		var expected: bool = unit.id in expected_arrows
		check(fx_script.leaves_arrow(unit) == expected, "arrow allowlist " + unit.id)
		var type: String = unit.get("type", unit.id)
		if not expected and type not in ["musket", "cannon", "reiter", "catapult", "thrower"]:
			continue
		var model = g.Model.new(8137)
		model.versus = true
		model.phase = "deploy"
		model.tiers = [3, 3]
		model.gold = [100000, 100000]
		model.factions = [model.cfg.factions.find_custom(func(f): return kind in f.recruits), 0]
		check(model.buy(0, kind, Vector2i(12, 6)) == "", "weapon source buy " + unit.id)
		check(model.buy(1, 0, Vector2i(2, 6)) == "", "weapon target buy")
		check(model.start(), "weapon source start " + unit.id)
		g.game = model
		g.effects.reset()
		residue = g.effects.projectiles.residue
		residue.enabled = true
		var sim = model.sim
		var center: Vector2 = model.board.get_center()
		# Feed the real presentation inbox with both hit and miss events. A
		# firearm emitting a generic spark/dust must never turn into an arrow.
		for i in 64:
			var p := center + Vector2(i, i % 7)
			var direction := Vector2.RIGHT if i % 2 == 0 else Vector2.LEFT
			sim.cue_projectile("spark", p, direction, 0, 0)
			sim.cue_projectile("dust", p, direction, 0, 0)
			sim.cue_projectile("burst", p, direction, 0, 0)
		residue.observe(g, sim, false)
		check((not residue.arrows.is_empty()) == expected, "residual arrow source " + unit.id)
		check((not residue.smoke.is_empty()) == (type == "cannon"), "residual smoke source " + unit.id)
		for arrow in residue.arrows:
			check(Vector2.from_angle(arrow.angle).y > 0.0, "exposed arrow shaft rises toward tail")
		tested.append(unit.id)
	# Read the atlas at native scale and verify the cropped cell contains the
	# rear shaft and fletching while the original bright tip remains outside.
	var image := Image.new()
	assert(image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://src/battle_fx.png")) == OK)
	var region := Rect2i(fx_script.ARROW_REGION)
	var crop := image.get_region(region)
	var full := image.get_region(Rect2i(0, 9 * 64, 64, 64))
	check(crop.get_used_rect().has_area() and region.end.x <= 31, "cropped shaft width and visible pixels")
	var head := Color8(255, 240, 206)
	var has_head := false
	for y in crop.get_height():
		for x in crop.get_width():
			var pixel := crop.get_pixel(x, y)
			if pixel.a > 0 and pixel.is_equal_approx(head): has_head = true
	check(not has_head and full.get_pixel(38, 32).is_equal_approx(head), "arrowhead excluded from residual crop")
	var quad: Array = fx_script.ARROW_QUAD
	check(quad[0].x == -1 and quad[1].x == 0 and quad[2].x == 0 and quad[3].x == -1,
		"right cut edge anchored at impact x=0")
	check(is_zero_approx((quad[1].y + quad[2].y) * 0.5), "cut edge centered on ground contact")
	print("Residual weapon sources checked: ", tested.size(), " / roster ", cfg.units.size())

func bounds_check() -> void:
	setup(true, true)
	var sim = g.game.sim
	var arrow_source: int = sim.army.find_custom(func(c): return c.kind == "burgher")
	var cannon_source: int = sim.army.find_custom(func(c): return c.kind == "cannon")
	var center: Vector2 = g.game.BOARD.get_center()
	for batch in 24:
		sim.tick += 1
		for i in 90:
			var p := center + Vector2((i % 15 - 7) * 19, (i / 15 - 3) * 24) + Vector2(batch, batch % 3)
			sim.cue_projectile("dust", p, Vector2.RIGHT, 0, arrow_source)
			sim.cue_projectile("burst", p, Vector2.RIGHT, 0, cannon_source)
		g.effects.observe(g)
	check(residue.arrows.size() == residue.ARROW_LIMIT, "arrow cap")
	check(residue.smoke.size() == residue.SMOKE_LIMIT, "smoke cap")
	# Simulate regular deaths solely for the pool/lifetime test. Live benchmark above
	# produces real deaths, and this deliberately exercises the maximum load.
	for m in sim.men:
		m.hp = 0
		m.died = sim.tick + 1
	sim.tick += 1
	g.effects.observe(g)
	check(residue.corpses.size() == residue.CORPSE_LIMIT, "corpse sample and cap")
	# Isolate heap storage of the fully populated dictionaries by making one
	# deep copy while the simulation is paused; shared textures are excluded.
	var before := OS.get_static_memory_usage()
	var copied := [residue.arrows.duplicate(true), residue.smoke.duplicate(true), residue.corpses.duplicate(true)]
	var copied_bytes := OS.get_static_memory_usage() - before
	print("Maximum residue pool deep-copy heap bytes: ", copied_bytes, " for ", copied[0].size(), "/", copied[1].size(), "/", copied[2].size())
	copied.clear()
	var m = sim.men[residue.corpses.keys()[0]]
	m.hp = 1
	sim.tick += 1
	g.effects.observe(g)
	check(not residue.corpses.has(m.id), "revived soldier loses corpse")
	m.hp = 0
	m.died = sim.tick + 1
	sim.tick += 1
	g.effects.observe(g)
	check(residue.retained(m), "later death can leave corpse again")
	sim.tick += g.game.HZ * 9
	g.effects.observe(g)
	check(residue.smoke.is_empty() and not residue.arrows.is_empty(), "smoke expires first")
	sim.tick += g.game.HZ * 60
	g.effects.observe(g)
	check(residue.arrows.is_empty(), "arrows expire")
	sim.tick += g.game.HZ * 120
	g.effects.observe(g)
	check(counts() == [0, 0, 0], "all debris expires")
	sim.cue_projectile("burst", center, Vector2.ZERO, 0, cannon_source)
	g.effects.observe(g)
	check(residue.smoke.size() == 1, "new smoke")
	g.game.phase = "result"
	g.effects.observe(g)
	check(residue.smoke.size() == 1, "result hold retains residue")
	g.effects.observe(g, true)
	check(counts() == [0, 0, 0], "seek clears all residue")

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(8137)
	root.add_child(g)
	g.set_process(false)
	g.sound.muted = true
	g.sound.cinematic = false
	g.home.mode = "ai"
	g.room.active = false
	g.dialog = ""
	g.settings_open = false
	for i in 4: await process_frame
	if graphics:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		await process_frame
		g._resize()
	weapon_check()
	bounds_check()
	if "--checks-only" in OS.get_cmdline_user_args():
		print("Battle residue pool failures ", failures)
		g.queue_free()
		await process_frame
		quit(int(failures > 0))
		return
	# Alternate the run order to avoid attributing first-run warmup to the feature.
	var off: Dictionary = await live_run(false, false)
	var on: Dictionary = await live_run(true, true)
	var off_again: Dictionary = await live_run(false, false)
	check(off.state == on.state and off.state == off_again.state, "identical final simulation state")
	check(on.peak[0] > 0 and on.peak[1] > 0 and on.peak[2] > 0, "all three real battle effects observed")
	check(off.peak == [0, 0, 0] and off_again.peak == [0, 0, 0], "disabled effects remain empty")
	check(not on.snapshots.is_empty(), "real battle contains simultaneous residue")
	report = {"renderer": DisplayServer.get_name(), "off": off, "on": on, "off_again": off_again, "failures": failures}
	var file := FileAccess.open("res://.work/residue-%s.json" % ("render" if graphics else "headless"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	print(JSON.stringify(report))
	g.queue_free()
	await process_frame
	quit(int(failures > 0))
