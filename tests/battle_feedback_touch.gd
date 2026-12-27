extends "res://tests/campaign_touch.gd"

class StrikeProbe extends "res://src/battle_feedback.gd":
	var show_swords := true
	var actors := {}

	func draw_strike(view, fighter: Dictionary, man, unit_scale: float) -> void:
		if show_swords or fighter.kind != 1:
			super(view, fighter, man, unit_scale)
			if fighter.has("special"):
				actors[fighter.special] = true

# Capture the foreground glint even on the headless renderer.
class ContactProbe:
	const Pixels = preload("res://src/pixel_units.gd")
	const GOLD = Color.GOLD
	const WHITE = Color.WHITE
	var scale := Vector2.ONE
	var field := Rect2(-500, -500, 1000, 1000)
	var game
	var pixels
	var glint := Vector2.ZERO
	var rays := 0
	var arcs := 0
	var draw_center := Vector2.ZERO
	var transformed := false
	var clip := -1
	func draw_set_transform(center, _angle = 0.0, basis = Vector2.ONE):
		draw_center = center
		transformed = basis.x < 0
	func draw_texture_rect_region(_texture, rect, region, _ink):
		glint = draw_center if transformed else rect.get_center()
		clip = int(region.position.y / 64)

	func project(_point: Vector2) -> Vector2:
		return Vector2.ZERO

	func _man_pos(man) -> Vector2:
		return man.pos

	func draw_line(a, b, color, _width):
		if color == WHITE:
			glint = (a + b) * 0.5
		elif a.x != b.x and a.y != b.y:
			rays += 1

	func draw_arc(_center, _radius, _start, _end, _count, _ink, _width):
		arcs += 1

class WakeProbe:
	const GOLD = Color.GOLD
	const WHITE = Color.WHITE
	var scale := Vector2.ONE
	var field := Rect2(-500, -500, 1000, 1000)
	var game := {}
	var rects := 0
	var lines := 0
	var arcs := 0
	var clips: Array[int] = []
	func draw_set_transform(_p, _angle = 0.0, _basis = Vector2.ONE): pass
	func draw_texture_rect_region(_texture, _rect, region, _ink): clips.append(int(region.position.y / 64))
	func _unit_scale(): return 1.0

	func clear() -> void:
		rects = 0
		lines = 0
		arcs = 0
		clips.clear()

	func _my_side() -> int:
		return 0

	func project(point: Vector2) -> Vector2:
		return point

	func _man_pos(man) -> Vector2:
		return man.pos

	func draw_rect(_rect, _ink) -> void:
		rects += 1

	func draw_line(_a, _b, _ink, _width) -> void:
		lines += 1

	func draw_arc(_center, _radius, _start, _end, _count, _ink, _width) -> void:
		arcs += 1

# View-only wake and brace tests. A dictionary sim is enough to exercise the
# drawing helpers without letting presentation touch the real simulation RNG.
func _check_combat_presentation() -> void:
	var fx = preload("res://src/battle_feedback.gd").new()
	var probe = WakeProbe.new()
	var man = {"hp": 1.0, "unit": 0, "run_up": 76.0, "moving": true,
		"velocity": Vector2.RIGHT * 64.0, "face": Vector2.RIGHT, "pos": Vector2(100, 100),
		"walking": 1.7, "id": 7}
	var company = {"kind": "rider", "routed": -1, "concealed": false, "braced": false, "alive": 6, "charging": true, "skirmish": false}
	var sim = {"men": [man], "army": [company], "split": 1, "RUN_UP": 95.0, "tick": 20}
	probe.game = {"fighters": [{"kind": 4, "side": 0}]}
	check(fx._overhead_label({}, false) == "", "no persistent overhead state text without an event pulse")
	check(fx._overhead_label({"text": "首攻", "age": 0.2}, false) == "", "noisy first-attack pulse has no overhead text")
	check(fx._overhead_label({"text": "背冲 ×2", "age": 0.2}, false) == "背冲", "back charge keeps brief overhead callout")
	check(fx._overhead_label({"text": "架枪反击", "age": 0.2}, false) == "架枪反击", "brace counter keeps overhead callout")
	check(fx._overhead_label({"text": "重整归队", "age": 0.2}, false) == "重整", "rally callout uses short label")
	check(fx._overhead_label({"text": "架枪反击", "age": 1.0}, false) == "", "overhead callout expires after brief window")
	fx._track_charging(sim, true)
	fx.draw_ground(probe, sim, 2.5)
	check(not probe.clips.is_empty(), "charging riders leave hoof dust and wake strokes")
	check(man.run_up == 76.0 and sim.tick == 20, "wake drawing never mutates the simulation")
	man.run_up = 0.0
	probe.clear()
	fx.draw_ground(probe, sim, 2.5)
	check(probe.clips.is_empty(), "standing riders leave no charge wake")
	company.charge_through_ticks = 53
	man.moving = false
	fx.draw_ground(probe, sim, 2.5)
	check(not probe.clips.is_empty() and man.run_up == 0.0, "breakthrough contact retains wake without spending a second charge")
	company.erase("charge_through_ticks")
	man.moving = true
	man.run_up = 76.0
	company.charging = false
	fx._track_charging(sim, false)
	probe.clear()
	fx.draw_ground(probe, sim, 2.5)
	check(probe.clips.is_empty(), "ordinary rider marching keeps its original gait and no charge wake")
	company.charging = true
	fx._track_charging(sim, true)
	company.concealed = true
	probe.game = {"fighters": [{"kind": 4, "side": 1}]}
	probe.clear()
	fx.draw_ground(probe, sim, 2.5)
	check(probe.clips.is_empty(), "hidden enemies never leak wake cues")

	fx.reset()
	var pike_man = {"hp": 1.0, "unit": 0, "run_up": 0.0, "moving": false,
		"velocity": Vector2.ZERO, "face": Vector2.RIGHT, "pos": Vector2(100, 100),
		"walking": 0.0, "id": 9}
	var pike_company = {"kind": "spear", "routed": -1, "concealed": false, "braced": true, "alive": 10, "skirmish": false, "charging": false}
	var pike_sim = {"men": [pike_man], "army": [pike_company], "split": 1, "RUN_UP": 95.0, "tick": 20}
	probe.game = {"fighters": [{"kind": 2, "side": 0}]}
	fx._track_braces(pike_sim, false)
	check(fx._brace_at.get(0, -1) == 20, "settling pike wall gets a brace glint start")
	probe.clear()
	fx.draw_ground(probe, pike_sim, 2.5)
	check(probe.clips.has(5), "braced long pikes catch light without reticle shapes")
	fx._track_braces(pike_sim, true)
	check(not fx._brace_at.has(0), "seeking clears the brace flash without changing the wall")
	probe.clear()
	fx.draw_ground(probe, pike_sim, 2.5)
	check(probe.arcs == 0, "a braced wall already present while seeking does not replay its flash")
	fx._track_braces(pike_sim, false)
	check(not fx._brace_at.has(0), "synced brace state does not flash again")
	pike_company.braced = false
	fx._track_braces(pike_sim, false)
	pike_sim.tick = 28
	pike_company.braced = true
	fx._track_braces(pike_sim, false)
	check(fx._brace_at.get(0, -1) == 28, "a new brace after standing down gets a new glint")

	var contact = {"unit": 0, "point": Vector2.ZERO, "axis": Vector2.RIGHT,
		"age": 0.05, "accent": true, "kind": "背冲"}
	probe.clear()
	fx._draw_contact(probe, contact, [])
	check(probe.clips.has(22), "rear charge uses atlas contact")
	contact.kind = "架枪反击"
	probe.clear()
	fx._draw_contact(probe, contact, [])
	check(probe.clips.has(6), "braced counter adds cold spear-aligned slivers")

	# The extra charge presentation ramps over several ticks rather than
	# snapping the whole formation into a wedge on the charging threshold.
	fx.reset()
	var ease_sim = {"army": [{"charging": true, "alive": 1}], "tick": 40}
	fx._track_charging(ease_sim, false)
	check(fx.charge_ease(ease_sim, 0) == 0.0, "charge visual starts at zero on its trigger frame")
	var previous_ease := 0.0
	for tick in range(41, 56):
		ease_sim.tick = tick
		fx._track_charging(ease_sim, false)
		var eased: float = fx.charge_ease(ease_sim, 0)
		check(eased >= previous_ease, "charge visual only grows during its ease window")
		previous_ease = eased
	check(is_equal_approx(previous_ease, 1.0), "charge visual fully blooms after its ease window")
	ease_sim.army[0].charging = false
	fx._track_charging(ease_sim, false)
	check(fx.charge_ease(ease_sim, 0) == 0.0, "charge visual clears when the charge ends")
	ease_sim.tick = 70
	ease_sim.army[0].charging = true
	fx._track_charging(ease_sim, false)
	check(fx.charge_ease(ease_sim, 0) == 0.0, "a new charge ramps from zero instead of snapping again")
	fx._track_charging(ease_sim, true)
	check(is_equal_approx(fx.charge_ease(ease_sim, 0), 1.0), "seeking into an existing charge shows the settled wedge")

func _check_wonders() -> void:
	_check_combat_presentation()
	var model = g.Model.new(123)
	model.versus = true
	model.phase = "deploy"
	model.round_no = 5
	model.factions = [g.Pixels.GAUL, g.Pixels.PEACOCK]
	model.enable_policies()
	for side in 2:
		check(model.choose_policy(side, 0) and model.auto_sites(side), "deploy wonder")
		check(model.buy(side, model.recruits(side)[0], Vector2i(12, 6 + model.DEPLOY_ROW_MARGIN)) == "", "regular troops")
	check(model.start(), "start battle with both special actors")
	g.game = model
	g._layout()
	g._fit(g.FULL_VIEW)
	g.pixels.matchup(model.factions[0], model.factions[1])
	g.effects = StrikeProbe.new()
	g.sound.cinematic = true
	var sim = model.sim
	var recipient = model.fighters[0]
	sim.friendly_hit_ticks[0] = sim.tick
	g.effects.observe(g)
	var warning: Dictionary = g.effects._pulses.back()
	check(warning.unit == recipient.id and g.effects._overhead_label(warning, false) == "别打队友",
		"friendly impact caption speaks from the recipient")
	g.effects.age(0.4)
	g.effects.observe(g)
	check(is_equal_approx(g.effects._pulses.back().age, 0.4), "same impact does not restart the caption")
	g.effects.age(1.0)
	check(g.effects._pulses.is_empty(), "friendly impact caption expires")
	sim.friendly_hit_ticks[sim.split] = sim.tick
	g.effects.observe(g)
	check(g.effects._pulses.is_empty(), "other companies share the friendly caption cooldown")
	g.effects.age(8.0)
	g.effects.observe(g)
	check(g.effects._pulses.is_empty(), "suppressed friendly captions are not queued")
	sim.friendly_hit_ticks[0] = sim.tick + 1
	g.effects.observe(g)
	check(g.effects._pulses.size() == 1, "a fresh impact can show after the shared cooldown")
	g.effects.age(1.2)
	# Inject only the presentation events, as with the normal charge below.
	sim.record_event(0, "渡鸦战旗")
	sim.record_event(sim.split, "浴火金凤")
	g.effects.observe(g)
	var wonder_labels = g.effects._pulses.map(func(p): return p.text)
	check(wonder_labels.has("渡鸦战旗") and wonder_labels.has("浴火金凤"), "both wonder events displayed: " + str(wonder_labels))
	check(g.effects.rate(g, 0.1) == 1.0, "wonder events keep camera steady")
	var probe = ContactProbe.new()
	probe.game = model
	probe.pixels = g.pixels
	for id in [10000, 10010]:
		var f = model.fighter(id)
		var m = f.company.men[0]
		m.swing = sim.tick
		var previous := 0.0
		probe.rays = 0
		probe.arcs = 0
		for level in [1.0, 3.0]:
			probe.glint = Vector2.ZERO
			g.effects.draw_strike(probe, f, m, level)
			var distance = probe.glint.x * m.face.x
			check(distance > previous, f.special + " contact follows facing and scale")
			previous = distance
		check(probe.clip == 28 if f.special == "saint" else probe.clip == 7, f.special + " distinct strike cue")
	await process_frame
	await process_frame
	check(g.effects.actors.has_all(["saint", "elephant"]), "both actors reach the foreground pass")
	sim.policy.tactics[0] = "gaul"
	for pair in [["冲锋", "冲锋 ×2.1"], ["背冲", "背冲 ×2.8"]]:
		sim.record_event(0, pair[0])
		g.effects.observe(g)
		check(g.effects.latest.ends_with(pair[1]), "enhanced " + pair[1])
	sim.record_event(sim.split, "冲锋")
	g.effects.observe(g)
	check(g.effects.latest.ends_with("冲锋 ×1.5"), "opponent keeps normal charge")
	g.effects.age(0.5)
	check(g.effects._contacts.is_empty(), "contact marks expire before captions")
	g._fit(g.FULL_VIEW)
	var seed_before = sim.rng.state
	var tick_before = sim.tick
	sim.record_event(0, "近身接触")
	g.effects.observe(g)
	check(g.effects._contacts.size() == 1 and not g.effects._contacts[0].accent, "ordinary contact has a short visual cue")
	sim.record_event(0, "冲锋")
	g.effects.observe(g)
	check(g.effects._contacts.size() == 1 and g.effects._contacts[0].accent, "charge supersedes ordinary contact for its formation")
	g.effects.observe(g, true)
	check(g.effects._contacts.is_empty() and g.effects._pulses.is_empty(), "seeking clears transient marks")
	check(sim.rng.state == seed_before and sim.tick == tick_before, "contact cues leave simulation state untouched")

func _check_swords() -> void:
	# Compare the same frozen contact with and without the foreground sweep.
	var probe = StrikeProbe.new()
	g.effects = probe
	var swords = g.game.fighters.filter(func(f): return f.side == 0 and f.kind == 1)
	if swords.is_empty():
		check(false, "Gaul opening includes swordsmen")
		return
	var company = swords[0].company
	while g.game.phase == "battle" and company.first < 0:
		g.game.step()
	check(company.first == g.game.tick, "swordsmen reach first contact")
	for zoom in [1.12, g.MAX_ZOOM]:
		g._fit(zoom)
		g._pan(g.field.get_center() - g.project(company.center))
		probe.show_swords = true
		await RenderingServer.frame_post_draw
		var with_strike = root.get_texture().get_image().get_data()
		probe.show_swords = false
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		check(with_strike != root.get_texture().get_image().get_data(), "visible sword sweep at zoom " + str(zoom))

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(7008)
	g.sound.path = "user://test_cinematic.cfg"
	g.sound.muted = true
	root.add_child(g)
	g.set_process(false)
	for i in 4: await process_frame
	if DisplayServer.get_name() == "headless":
		await _check_wonders()
		print("Wonder feedback failures ", failures)
		quit(int(failures > 0))
		return
	await button("mode_ai")
	await button("quick")
	check(g.game.life == [5, 5] and g.game.cfg.rounds == 7, "quick selected")
	await button("classic")
	check(g.game.life == [10, 10] and g.game.cfg.rounds == 15, "return to classic")
	await button("room_continue")
	await button("opening_0")
	await button("start")
	check(g.dialog == "reserve" and g.game.phase == "deploy", "paused before battle")
	await button("commit_draft")
	g.sound.cinematic = true
	g.game.cp[0] = 0
	var zoom = g.zoom
	var pan = g.camera_pan
	# Inject presentation events into a test scene only. Don't wait for a random charge.
	g.game.sim.record_event(0, "背冲")
	g.effects.observe(g)
	g.effects.rate(g, 0.4)
	check(g.effects.latest.contains("背冲") and g.effects.peak_tick == g.game.tick, "event feedback with zero points")
	check(g.zoom > zoom and g.speed == 1, "camera moves without changing the user's playback rate")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	shot("cinematic")
	g.effects.cancel_camera(g)
	check(is_equal_approx(g.zoom, zoom) and g.camera_pan == pan, "input restores view")
	g.effects.age(7)
	g.game.sim.record_event(0, "溃退")
	g.game.sim.record_event(1, "重整归队")
	g.effects.observe(g)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	shot("rally_events")
	check(g.effects.peak_text.contains("背冲") and g.effects.latest.contains("重整归队"), "peak and latest event are independent")
	g.effects.age(2)
	check(g.effects._pulses.is_empty(), "transient effects expire")
	check(g.game.cp[0] == 0 and g.game.tick == 0, "effects never step battle or spend commands")
	g.sound.play_music("")
	await _check_swords()
	await _check_wonders()
	print("Battle feedback failures ", failures)
	quit(int(failures > 0))
