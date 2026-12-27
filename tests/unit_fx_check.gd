extends "res://tests/attack_check.gd"

const FX = preload("res://src/oak_fx.gd")
const Feedback = preload("res://src/battle_feedback.gd")
const ProjectileFX = preload("res://src/projectile_fx.gd")
const Residue = preload("res://src/battle_residue.gd")

class Probe:
	const Pixels = preload("res://src/pixel_units.gd")
	const WHITE = Color.WHITE
	const GOLD = Color.GOLD
	var scale := Vector2.ONE
	var pixels := {"inks":[Color.BLUE,Color.RED]}
	var game
	var marks := 0
	var rows: Array[int] = []
	var valid := true

	func project(p): return p
	func _man_pos(m): return m.pos
	func _unit_scale(): return 1.0
	func draw_set_transform(_pos, _angle = 0.0, _scale = Vector2.ONE): pass
	func draw_texture_rect_region(_texture, box, region, _ink):
		valid = valid and box.has_area() and box.position.is_finite() and region.size == Vector2(64,64)
		marks += 1
		rows.append(int(region.position.y / 64.0))

class SmokeProbe:
	var boxes: Array[Rect2] = []
	var regions: Array[Rect2] = []
	var colors: Array[Color] = []
	var game

	func project(point: Vector2) -> Vector2: return point
	func _my_side() -> int: return 0
	func draw_texture_rect_region(_texture, box, region, ink):
		boxes.append(box)
		regions.append(region)
		colors.append(ink)

func _init():
	var fx = Feedback.new()
	var view = Probe.new()
	var report := []
	for kind in catalog.cfg.units.size():
		var game = battle_for(kind)
		view.game = game
		var f = game.fighters[0]
		var c = f.company
		var m = c.men[0]
		m.swing = 0
		var label: String = game.unit(kind).id
		var expected := _expected_projectile(kind)
		check(FX.projectile_key(f) == expected, label+" projectile family")
		var retains_arrow := Residue.leaves_arrow(game.unit(kind))
		check(retains_arrow == (expected in ["arrow","bolt"]), label+" arrow residue eligibility")
		if not expected.is_empty():
			var release: String = {"arrow":"loose", "bolt":"snap", "bullet":"muzzle",
				"shell":"muzzle", "rocket":"muzzle", "stone":"sling", "axe_fly":"sling", "javelin":"sling"}[expected]
			check(FX.strike_key(f) == release, label+" release family")
		view.rows.clear()
		if not expected.is_empty():
			game.sim._launch(m,game.sim.army[1].men[0],c,c.power,120)
			var shot = game.sim.missiles.back()
			var rng = game.sim.rng.state
			FX.missile(view,f,shot,m.pos,Vector2.RIGHT,0.4,16.0)
			check(view.rows == [FX.CLIPS[expected].x],label+" actual launch atlas row")
			check(game.sim.rng.state == rng,label+" reference render read-only")
		else:
			FX.missile(view,f,null,m.pos,Vector2.RIGHT,0.4,16.0)
			check(view.rows.is_empty(),label+" no projectile fallback")
		report.append({"kind":kind, "id":label, "name":game.unit(kind).name,
			"company":c.kind, "projectile":FX.projectile_key(f), "strike":FX.strike_key(f),
			"arrow_residue":retains_arrow})
		check(FX.strike_key(f,true) == "bash",label+" no projectile on fallback attack")

		if c.kind in ["musket","cannon"]:
			game.sim._launch(m,game.sim.army[1].men[0],c,c.power,120)
			check(game.sim.projectile_fx.any(func(item): return item.kind == c.kind),label+" muzzle")
		for facing in [-1,1]:
			m.face = Vector2(facing,0)
			for zoom in [0.4,2.5]:
				for bash in [false,true]:
					if bash and not c.ranged and c.kind != "thrower": continue
					if not bash and c.kind in ["musket","cannon"]: continue
					m.swing_bash = bash
					view.marks = 0
					for tick in 6:
						game.sim.tick = tick
						fx.begin_strikes()
						fx.draw_strike(view,f,m,zoom)
					check(view.marks > 0,label+" visible")
					var before = view.marks
					game.sim.tick = 10
					fx.draw_strike(view,f,m,zoom)
					check(view.marks == before,label+" expires")
		m.blocked_at = 10
		m.trampled_at = 14
		for tick in [10,14,18]:
			view.marks = 0
			FX.defense(view,m,m.pos,16,1,tick)
			check((view.marks > 0) == (tick < 18),label+" defense window")
		check(view.valid,label+" finite geometry")
	fx.begin_strikes()
	for i in 200: fx._reserve_sweep(Vector2(i*32,0),24,1)
	check(fx._sweeps.size() == 12, "dense melee caps extra detail")
	fx.begin_strikes()
	check(fx._sweeps.is_empty(), "detail resets on redraw")
	_check_special_references(view)
	_check_event_references(view)
	_check_smoke_loop()
	if "--reference-audit" in OS.get_cmdline_user_args():
		var out := FileAccess.open("res://.work/projectile-reference-audit/roles.json", FileAccess.WRITE)
		if out != null:
			out.store_string(JSON.stringify({"units":report,"checks":checks,"failures":failures},"  "))
	print("Unit effects: ",catalog.cfg.units.size()," units, ",checks," checks, ",failures," failures")
	quit(int(failures>0))


# The visual contract is deliberately independent of the resolver's branches.
func _expected_projectile(kind: int) -> String:
	if kind in [3,17,25,34,37,45,50,57,59,62,66,69,74,82,86,90,93,98,101,114,121,125]: return "arrow"
	if kind in [5,9,18,106]: return "bolt"
	if kind in [12,28,51,107,109,117]: return "bullet"
	if kind in [14,55,111,119]: return "shell"
	if kind in [6,39,71]: return "stone"
	if kind == 21: return "rocket"
	if kind == 42: return "axe_fly"
	if kind == 99: return "javelin"
	return ""

func _special_battle(kind: int):
	var game = Model.new(42)
	game.versus = true
	game.phase = "deploy"
	game.round_no = 5
	game.tiers = [3,3]
	game.gold = [3000,3000]
	game.factions = [faction_for(kind), faction_for(1)]
	game.enable_policies()
	check(game.choose_policy(0,0), "wonder")
	check(game.choose_policy(1,1), "rival policy")
	check(game.buy(0,kind,Vector2i(20,6+game.DEPLOY_ROW_MARGIN)) == "", "wonder troop")
	check(game.buy(1,1,Vector2i(2,6+game.DEPLOY_ROW_MARGIN)) == "", "wonder rival")
	if game.site_limit(0): check(game.auto_sites(0),"wonder site")
	if game.site_limit(1): check(game.auto_sites(1),"rival site")
	check(game.start(), "wonder battle")
	return game

func _check_special_references(view: Probe) -> void:
	# Real wonder roster: shadow inherits its archer or firearm donor,
	# mirage converts an archer donor to melee; unique actors use their own strikes.
	for kind in [25,28,66,0,87]:
		var game = _special_battle(kind)
		view.game = game
		var found := false
		for fighter in game.fighters:
			var special: String = fighter.get("special","")
			if special.is_empty() or fighter.side != 0: continue
			found = true
			var expected := _expected_projectile(kind) if special == "shadow" else ""
			check(FX.projectile_key(fighter) == expected, special+" effective projectile "+str(kind))
			if special == "saint": check(FX.strike_key(fighter) == "flag","saint flag")
			if special == "elephant": check(FX.strike_key(fighter) == "trample","elephant trample")
			if special == "mirage": check(FX.strike_key(fighter) == "blade","mirage converted strike")
			if special == "shadow":
				view.rows.clear()
				FX.missile(view,fighter,null,Vector2.ZERO,Vector2.RIGHT,0.5,16.0)
				check(view.rows == [FX.CLIPS[expected].x],"shadow atlas row "+str(kind))
		check(found,"special roster "+str(kind))

func _check_event_references(view: Probe) -> void:
	var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/fx_clips.json"))
	check(clips.size() == FX.CLIPS.size(), "clip manifest covers every row")
	for key: String in clips:
		var clip: Array = clips[key]
		check(FX.CLIPS.get(key) == Vector3i(int(clip[0]),int(clip[1]),int(clip[2])), "clip manifest " + key)
	var atlas := Image.new()
	assert(atlas.load_png_from_buffer(FileAccess.get_file_as_bytes(FX.PATH)) == OK)
	check(atlas.get_size() == Vector2i(768, FX.CLIPS.size()*64), "atlas source dimensions")
	check(FX.texture().get_size() == Vector2(768, FX.CLIPS.size()*64), "runtime texture dimensions")
	var arrow := atlas.get_region(Rect2i(0,FX.CLIPS["arrow"].x*64,64,64)).get_used_rect()
	var bullet := atlas.get_region(Rect2i(0,FX.CLIPS["bullet"].x*64,64,64)).get_used_rect()
	check(bullet.size.x * 1.5 < arrow.size.x and bullet.size.x <= 16, "bullet has no long arrow shaft")
	var policy := {"victoria":["arrow","loose"], "rhine":["bolt","snap"], "crowns":["shell","muzzle"], "coast":["shell","muzzle"]}
	for source in policy:
		check(FX.policy_projectile_key(source) == policy[source][0],source+" siege projectile")
		check(FX.policy_launch_key(source) == policy[source][1],source+" siege release")
	view.rows.clear()
	ProjectileFX.shell(view,Vector2.ZERO,Vector2.RIGHT,1.0,10.0,Color.GOLD)
	check(view.rows == [FX.CLIPS["shell"].x],"policy shell draws the round shell row")
	var events := {"cannon":"muzzle","musket":"muzzle","stone":"earth","burst":"burst",
		"rocket":"burst","pierce":"pierce","spark":"spark","dust":"dust"}
	for event in events:
		check(FX.impact_key(event) == events[event],event+" impact family")
		view.rows.clear()
		FX.impact(view,{"kind":event,"axis":Vector2.RIGHT},Vector2.ZERO,0.25)
		check(view.rows == [FX.CLIPS[events[event]].x],event+" impact row")

func _check_smoke_loop() -> void:
	var smoke := Residue.new()
	var probe := SmokeProbe.new()
	var image := Residue.smoke_image()
	var cell := Residue.SMOKE_CELL
	var frames := Residue.SMOKE_FRAMES
	check(image.get_size() == Vector2i(cell.x * frames, cell.y), "loop atlas dimensions")
	var hashes := {}
	for frame in frames:
		var sprite := image.get_region(Rect2i(frame * cell.x, 0, cell.x, cell.y))
		var bounds := sprite.get_used_rect()
		check(bounds.has_area() and bounds.end.y >= 27 and bounds.position.x >= 0 and bounds.end.x <= cell.x,
			"smoke anchored base frame %d" % frame)
		hashes[hash(sprite.get_data())] = true
	check(hashes.size() == frames, "each smoke loop cell differs")
	var sim := {"hz":15.0}
	var period: float = float(frames) * sim.hz / Residue.SMOKE_FPS
	var phase := 3
	smoke.smoke.append({"pos":Vector2(180,140), "tick":0, "until":120, "phase":phase})
	var field := Rect2(0,0,640,360)
	for age in [5.0, 5.0+period, 5.0, 9.0, 5.0+2.0*period, 119.0]:
		smoke.draw_smoke(probe,sim,field,24,age)
	check(probe.boxes.size() == 6, "loop remains active across multiple cycles")
	for box in probe.boxes:
		check(box == probe.boxes[0],"smoke fixed at one world impact position and size")
	check(probe.regions[0] == probe.regions[1] and probe.regions[0] == probe.regions[2] and probe.regions[0] == probe.regions[4],
		"smoke loops and paused frame repeats")
	check(probe.regions[0] != probe.regions[3], "smoke animates between ticks")
	check(probe.colors[-1].a < probe.colors[0].a, "smoke fades before expiration")
	smoke.draw_smoke(probe,sim,field,24,120.0)
	check(probe.boxes.size() == 6, "expired smoke not drawn")
	smoke.clear()
	probe.game = battle_for(14)
	var actual = probe.game.sim
	var impact := Vector2(180,140)
	actual.cue_projectile("burst",impact,Vector2.RIGHT,0.0,0)
	actual.cue_projectile("burst",impact+Vector2(40,0),Vector2.ZERO,0.0,-1,"crowns")
	actual.cue_projectile("burst",impact+Vector2(80,0),Vector2.ZERO,0.0,-1,"coast")
	actual.cue_projectile("burst",impact+Vector2(120,0))
	actual.cue_projectile("spark",impact+Vector2(160,0),Vector2.ZERO,0.0,-1,"victoria")
	smoke.observe(probe,actual,false)
	check(smoke.smoke.size() == 3,"regular artillery and policy cannon impacts alone generate residual smoke")
	check(smoke.smoke.map(func(cloud): return cloud.pos) == [impact,impact+Vector2(40,0),impact+Vector2(80,0)],
		"smoke stores actual impact positions")
	check(smoke.arrows.is_empty(),"artillery impact never stores arrow residue")
	if "--reference-audit" in OS.get_cmdline_user_args():
		image.save_png("res://.work/projectile-reference-audit/smoke-loop.png")
