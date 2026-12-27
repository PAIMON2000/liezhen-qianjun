extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Lockstep = preload("res://src/lockstep.gd")
const Field = preload("res://src/field_features.gd")
const PolicyField = preload("res://src/policy_field.gd")
const Frames = preload("res://src/unit_frames.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func setup(kind: int, card: int, rival := 1, other := 1, reserve := -1, terrain := 0):
	var game = Model.new(8962)
	game.versus = true
	game.phase = "deploy"
	game.round_no = 5
	game.tiers = [3, 3]
	game.gold = [3000, 3000]
	if terrain > 0:
		game.features = Field.new(terrain)
	for side in 2:
		var troop := kind if side == 0 else rival
		for i in game.cfg.factions.size():
			if troop in game.cfg.factions[i].recruits:
				game.factions[side] = i
				break
	if card >= 0:
		game.enable_policies()
	for side in 2:
		var troop := kind if side == 0 else rival
		if card >= 0:
			check(game.choose_policy(side, card if side == 0 else other), "choose policy")
		var cell_x: int = 20 if side == 0 else game.COLS - game.footprints[troop].x - 20
		check(game.buy(side, troop, Vector2i(cell_x, 6+game.DEPLOY_ROW_MARGIN)) == "", "test deployment")
		if side == 0 and reserve != -1:
			check(game.buy(0, reserve, Vector2i(16, 6+game.DEPLOY_ROW_MARGIN)) == "", "second company")
		if game.site_limit(side):
			check(game.auto_sites(side), "place sites")
	check(game.start(), "start match")
	return game

func attack(kind: int, card: int, second := false, charged := false, weak := false, concealed := false) -> float:
	var sim = setup(kind, card).sim
	var c = sim.army[0]
	c.concealed = concealed
	var a = c.men[0]
	var b = sim.army[sim.split].men[0]
	sim.tick = 20
	a.swing = 1 if second else -100
	a.facing_at_start = Vector2.RIGHT
	b.facing_at_start = Vector2.LEFT
	b.pos = a.pos + Vector2(13, 0)
	if charged:
		a.run_up = sim.RUN_UP
	if weak:
		c.alive = 1
	sim._strike(a, b, c, 13)
	return sim.pending[b.id]

func stats() -> void:
	var old = setup(34, -1)
	check(old.sim.policy == null and old.sim.army[0].reach == 365, "policies disabled")
	var game = setup(34, 2)
	var c = game.sim.army[0]
	check(is_equal_approx(c.reach, 383.25) and c.interval == roundi(game.unit(34).period * 1.6 * game.HZ) and c.burst == 2, "Victoria range and double shot")
	check(game.unit(34).reach == 365, "original stats retained")
	check(is_equal_approx(setup(4, 2).sim.army[0].max_hp, game.unit(4).hp * 1.08), "Gaul cavalry passive")
	check(is_equal_approx(attack(4, 2, false, true) / attack(4, 1, false, true), 1.4), "charge damage")
	check(is_equal_approx(attack(4, 2), attack(4, 1)), "normal attacks unchanged")
	check(is_equal_approx(attack(10, 2) / attack(10, 1), 1.18), "Rhine infantry damage")
	check(is_equal_approx(setup(50, 2).sim.army[0].max_hp, game.unit(50).hp * 1.2), "Tsardom infantry")
	check(setup(53, 2).sim.army[0].max_hp == game.unit(53).hp, "Tsardom cavalry excluded")
	check(is_equal_approx(attack(41, 2, false, false, true) / attack(41, 1, false, false, true), 1.4), "North Sea low strength")
	check(setup(15, 2).cp == [7, 5], "Zhendan stamina cap")
	check(is_equal_approx(setup(23, 1).sim.army[0].speed, game.unit(23).speed * 1.08), "Fusang infantry speed")
	check(is_equal_approx(attack(24, 2) / attack(24, 1), 1.5) and is_equal_approx(attack(24, 2, true), attack(24, 1, true)), "Fusang first hit only")
	var khanate = setup(59, 2).sim
	c = khanate.army[0]
	check(is_equal_approx(c.speed, game.unit(59).speed * 1.08) and c.interval == roundi(game.unit(59).period * game.HZ * 0.75), "Khanate riding and archery")
	c.evade_ticks = 1
	khanate.policy.before_move(khanate)
	check(is_equal_approx(c.speed, game.unit(59).speed * 1.08 * 1.15), "Khanate evade speed")
	khanate.policy.after_move(khanate)
	check(is_equal_approx(c.speed, game.unit(59).speed * 1.08), "Khanate speed restored")
	c = setup(68, 2).sim.army[0]
	check(is_equal_approx(c.max_hp, game.unit(68).hp * 1.12) and is_equal_approx(c.power, game.unit(68).power * 1.12), "Sultanate tier two")
	var sim = setup(73, 2).sim
	sim.pending[0] = 50
	sim._resolve()
	check(is_equal_approx(sim.men[0].hp, game.unit(73).hp * 1.08 - 40), "Byzantine shield health and mitigation")
	c = setup(87, 2).sim.army[0]
	check(is_equal_approx(c.max_hp, game.unit(87).hp * 1.15) and is_equal_approx(c.power, game.unit(87).power * 1.15), "Peacock tier three")
	check(is_equal_approx(c.cleave, 18.0), "Peacock elephant sweep")
	check(is_equal_approx(setup(90, 2).sim.army[0].max_hp, game.unit(90).hp * 1.12), "Pharaoh army health")
	check(is_equal_approx(setup(96, 2).sim.army[0].speed, game.unit(96).speed * 1.06), "Jade speed")
	check(is_equal_approx(attack(96, 2) / attack(96, 1), 1.15), "Jade opening damage")
	check(is_equal_approx(attack(96, 2, false, false, false, true) / attack(96, 1), 1.75), "Jade concealed opening damage")
	for k in [107, 109, 111]:
		check(setup(k, 2).sim.army[0].interval == roundi(game.unit(k).period * game.HZ * 0.8), "Crowns firearms")
	check(is_equal_approx(attack(115, 2) / attack(115, 1), 1.2), "Coast tier two damage")
	sim = setup(120, 2).sim
	c = sim.army[0]
	sim.tick = 1
	sim._break_ranks(0, c)
	sim.policy.after_step(sim)
	sim.tick += roundi(sim.rally_seconds(c) * sim.hz) - 1
	sim._regroup(0, c)
	check(c.routed >= 0, "rally in progress")
	sim.tick += 1
	sim._regroup(0, c)
	check(c.routed < 0 and is_equal_approx(sim.rally_seconds(c), 5.0), "Holy See doubled recovery rallies in 5 seconds at 15 Hz")
	sim.policy.after_step(sim)
	check(sim.policy.oath_active(0, sim.tick), "Holy See oath after rally")
	var speed: float = c.speed
	sim.policy.before_move(sim)
	check(is_equal_approx(c.speed, speed * 1.2), "Holy See oath speed")
	sim.policy.after_move(sim)
	sim.pending[0] = 50
	sim.policy.resolve(sim)
	check(is_equal_approx(sim.pending[0], 40), "Holy See oath mitigation")
	sim.tick += 5 * sim.hz
	check(not sim.policy.oath_active(0, sim.tick), "Holy See oath expires")

func structures() -> void:
	for entry in [[34, 4], [7, 4], [104, 2]]:
		var sim = setup(entry[0], 0).sim
		# Enter range of both flank wagons on the opening tick.
		var enemy_line = sim.army[sim.split]
		enemy_line.center.x -= 100
		for m in enemy_line.men:
			m.pos.x -= 100
			m.last_pos = m.pos
		sim.step()
		check(sim.policy.shots.size() == entry[1], "tower volley count " + str(entry))
		for shot in sim.policy.shots:
			check(shot.origin.distance_to(shot.goal) < 500, "tower range")
		for i in 90:
			sim.step()
		check(sim.army[sim.split].men.any(func(m): return m.hit >= 0), "projectiles land " + str(entry))
	var sim = setup(7, 0).sim
	sim._index()
	var pos: Vector2 = sim.policy.zones[0][0].get_center()
	var enemy = sim.army[sim.split].men[0]
	enemy.pos = pos
	sim.men[0].pos = pos
	sim.policy.siege.constrain(sim)
	check(enemy.pos != pos and sim.men[0].pos == pos, "war wagons block enemies only")
	sim = setup(112, 0).sim
	sim._index()
	var fired := 0
	for i in 11 * sim.hz:
		sim.tick = i + 1
		sim.policy.resolve(sim)
		for shot in sim.policy.shots:
			if shot.launch == sim.tick:
				fired += 1
	check(fired == 9, "fleet three salvos of three")
	var game = setup(15, 0, 1, 1, 17)
	sim = game.sim
	check(sim.policy.zones[0].size() == 5, "five wall segments")
	sim.policy.before_move(sim)
	var c = sim.army[0]
	check(sim.policy.wall_active(0, sim.tick) and not sim.policy.wall_active(sim.split, sim.tick), "wall buffs only its owner")
	check(is_equal_approx(c.speed, game.unit(15).speed * 1.2), "wall speed")
	sim.policy.after_move(sim)
	sim.pending[0] = 100
	sim.pending[1] = 100
	sim.policy.resolve(sim)
	check(sim.pending[0] == 75 and sim.pending[1] == 75, "wall company mitigation")
	for m in c.men:
		m.pos += Vector2(500, 0)
	sim.policy.before_move(sim)
	check(sim.policy.wall_active(0, sim.tick), "wall persists outside")
	check(is_equal_approx(c.speed, game.unit(15).speed * 1.2), "wall speed persists outside")
	sim.policy.after_move(sim)
	check(game.order(0, 0, c.center + Vector2(100, 120)), "manual command")
	sim.tick += 6 * sim.hz
	check(not sim.policy.wall_active(0, sim.tick), "wall expires after six seconds")
	sim.pending.fill(0)
	sim.pending[0] = 100
	sim.policy.resolve(sim)
	check(sim.pending[0] == 100, "wall mitigation expires")
	sim = setup(96, 0).sim
	check(sim.army[0].concealed, "jade woods conceal")
	sim.army[0].reveal_until = sim.tick + 45
	sim.refresh_stealth()
	check(not sim.army[0].concealed, "jade woods reveal")

func wonders() -> void:
	var sim = setup(1, 0).sim
	check(sim.army[1].total == 1 and sim.policy.wonders[0] == "gaul", "saint")
	check(sim.army[1].max_hp == 7000 and sim.army[1].men[0].hp == 7000 and sim.army[1].power == 380, "saint health and attack")
	check(is_equal_approx(sim.army[1].speed, 18.0), "saint proportional march speed")
	sim.pending[0] = 100
	sim.policy.resolve(sim)
	check(sim.pending[0] == 85, "saint mitigation")
	var blizzard_game = setup(48, 0)
	sim = blizzard_game.sim
	var foot_speed: float = blizzard_game.unit(1).speed
	check(is_equal_approx(sim.army[1].speed, foot_speed * 0.7), "opening blizzard")
	sim.tick = 15 * sim.hz
	sim.policy.after_step(sim)
	check(is_equal_approx(sim.army[1].speed, foot_speed), "blizzard wears off")
	sim = setup(40, 0).sim
	sim._break_ranks(0, sim.army[0])
	check(sim.army[0].routed < 0, "raven flag blocks rout")
	sim.army[0].center += Vector2(250, 0)
	sim._break_ranks(0, sim.army[0])
	check(sim.army[0].routed >= 0, "raven flag has limited range")
	var game = setup(24, 0, 64, 0)
	sim = game.sim
	check(sim.split == 2 and sim.team_count == 6 and game.armies[0].size() == 1, "temporary companies")
	var shadow = game.fighter(10000).company
	check(is_equal_approx(shadow.max_hp, 4.0 * sim.army[0].max_hp) and is_equal_approx(shadow.power, 1.5 * sim.army[0].power), "first-tier shadow inherits calibrated health and attack")
	check(not game.order(1, 10010, Vector2(100, 120)), "decoys cannot take orders")
	var lure = game.fighter(10010).company
	var decoy = lure.men[0]
	var donor = sim.army[sim.split]
	check(is_equal_approx(lure.max_hp, 2.4 * donor.max_hp) and is_equal_approx(decoy.hp, lure.max_hp) and lure.power == 0, "first-tier decoy has calibrated donor health, no attack")
	sim.pending[decoy.id] = decoy.hp - 1
	sim._resolve()
	check(absf(decoy.hp - 1.0) < 0.001, "decoy survives nonlethal damage")
	sim.pending[decoy.id] = decoy.hp + 0.01
	sim._resolve()
	check(lure.alive == lure.total - 1 and lure.men[1].hp == lure.max_hp, "only the depleted decoy vanishes")
	sim.tick = 45 * sim.hz - 1
	sim._resolve()
	check(lure.alive == lure.total - 1 and game.fighter(10012).company.alive > 0, "remaining first-tier decoys persist until 45 seconds")
	sim.tick += 1
	sim._resolve()
	for i in 3:
		check(game.fighter(10010 + i).company.alive == 0, "all remaining first-tier decoys expire at 45 seconds")
	check(donor.alive == donor.total, "expiry leaves donor intact")
	game = setup(24, 0, 64, 0)
	sim = game.sim
	donor = sim.army[sim.split]
	lure = game.fighter(10010).company
	lure.center = donor.center
	var friend = donor.men[0]
	var before_friend: float = friend.hp
	var before_lure: float = lure.men[0].hp
	sim.queue_damage(0, friend, 100.0 + donor.armor)
	sim._resolve()
	check(is_equal_approx(before_friend - friend.hp, 85.0) and is_equal_approx(before_lure - lure.men[0].hp, 15.0), "decoy spends its own health to protect the nearby donor")
	check(is_equal_approx(sim.stat_dealt[0], 100.0), "redirected damage preserves attacker attribution")
	game = setup(66, 0, 1, 1, 71)
	sim = game.sim
	var first_lure = game.fighter(10000).company
	var third_lure = game.fighter(10001).company
	check(is_equal_approx(third_lure.max_hp, 3.5 * game.unit(71).hp), "third-tier artillery decoy has calibrated health multiplier")
	sim.tick = 45 * sim.hz
	sim._resolve()
	check(third_lure.alive == 0 and first_lure.alive == first_lure.total and game.fighter(10002).company.alive > 0, "mixed donor decoys expire at individual times")
	sim.tick = 50 * sim.hz
	sim._resolve()
	check(first_lure.alive == 0 and game.fighter(10002).company.alive == 0, "lower-tier decoys expire separately")
	game = setup(59, 0)
	check(game.sim.army[0].center.x > game.zone(0).end.x and not game.armies[0][0].has("pos"), "one horse archer flanks without moving saved draft")
	sim = setup(73, 0, 73, 0).sim
	for m in sim.men:
		sim.pending[m.id] = 10000
	sim._resolve()
	check(sim.policy.phoenix_fx.size() == 2 and sim.result == "", "phoenix resolves before final elimination")
	for c in sim.army:
		check(c.alive == ceili(c.total * 0.5), "half-strength phoenix")
	sim._resolve()
	check(sim.counts == [0, 0], "one phoenix per side")
	# Pursuit after protection expires must use the same elimination path.
	sim = setup(73, 0, 1, 1, 73).sim
	var fleeing = sim.army[0]
	for i in range(1, fleeing.total):
		sim.pending[fleeing.men[i].id] = 10000
	sim._resolve()
	check(fleeing.routed >= 0 and fleeing.alive == 1 and sim.result == "", "phoenix fixture routes with reserve")
	for soldier in fleeing.men: sim.pending[soldier.id] = 10000
	sim.tick = roundi(sim.protect_seconds(fleeing) * sim.hz) - 1
	sim._resolve()
	check(fleeing.alive == 1 and sim.policy.phoenix_fx.is_empty(), "protected rout preserves phoenix")
	sim.tick += 1
	sim._resolve()
	check(fleeing.alive == ceili(fleeing.total * 0.5) and fleeing.routed < 0 and sim.counts[0] == fleeing.alive + sim.army[1].alive and sim.policy.phoenix_fx.size() == 1, "pursuit triggers phoenix once and counts revived soldiers once")
	sim._resolve()
	check(fleeing.alive == 0 and sim.policy.phoenix_fx.size() == 1, "revived company can die without a second phoenix")
	game = setup(80, 0)
	sim = game.sim
	var elephant = game.fighter(10000).company
	check(elephant.total == 1 and elephant.trample and is_equal_approx(elephant.max_hp, game.unit(87).hp * 10.5) and is_equal_approx(elephant.power, game.unit(87).power * 1.5), "one white elephant")
	sim.army[sim.split].alive = 0
	game._finish()
	check(game.damage == 1, "special fighters have no settlement damage")
	sim = setup(88, 0).sim
	var hp: float = sim.men[0].hp
	sim.men[0].hp *= 0.5
	sim.men[1].hp = 0
	for i in 5:
		sim.tick = (i + 1) * 8 * sim.hz
		sim.policy.resolve(sim)
	check(is_equal_approx(sim.men[0].hp, hp * 0.62) and sim.men[1].hp == 0, "obelisk four heals, no resurrection")
	sim = setup(120, 0).sim
	var shield_target = sim.men[0]
	sim.queue_damage(sim.split, shield_target, 10 + sim.army[0].armor, true)
	sim._resolve()
	check(sim.review_stats[sim.split].brace_damage == 0 and sim.review_stats[0].damage_taken == 0 and sim.review_stats[sim.split].overkill == 0, "absorbed counter is neither damage nor overkill")
	sim = setup(120, 0).sim
	var shield: float = sim.policy.shields[0]
	sim.queue_damage(sim.split, sim.men[0], shield + 10 + sim.army[0].armor, true)
	sim._resolve()
	check(is_equal_approx(sim.review_stats[sim.split].brace_damage, 10.0) and is_equal_approx(sim.stat_dealt[sim.split], 10.0), "partial shield only credits actual counter damage")
	check(shield > 0 and sim.policy.shields[0] == 0 and is_equal_approx(sim.men[0].hp, sim.army[0].max_hp - 10), "sanctuary shield spent once")

# Capture the texture actually selected by the battlefield, including mirroring.
class SpriteProbe:
	var game
	var pixels := {"actor_poses": {}}
	var scale := Vector2.ONE
	var sprite: Texture2D
	var box: Rect2

	func draw_texture_rect(texture, rect, _tile, _tint):
		sprite = texture
		box = rect

func wonder_motion() -> void:
	var probe = SpriteProbe.new()
	var field = PolicyField.new()
	for kind in [1, 80]:
		probe.game = setup(kind, 0, kind, 0)
		var sim = probe.game.sim
		var state = sim.rng.state
		var fingerprint = sim.policy.fingerprint()
		for small in [false, true]:
			var seen = {}
			var edge := 32 if small else Frames.TILE
			for id in [10000, 10010]:
				var f = probe.game.fighter(id)
				var man = f.company.men[0]
				var left = Frames.facing_left(man, f.company, f.side)
				var count := Frames.BACK if f.special == "elephant" else Frames.FRAMES
				var at := Vector2(39.4, 34.65)
				for pose in count:
					field.paint(probe, f, man, at, Color.WHITE, 10 if small else 20, left, pose)
					var image = probe.sprite.get_image()
					var used = image.get_used_rect()
					var label = "%s side=%d small=%s pose=%d" % [f.special, f.side, small, pose]
					check(image.get_width() == edge and used.has_area(), label + " visible at zoom")
					check(Rect2i(1, 1, edge - 2, edge - 2).encloses(used), label + " not clipped")
					check((probe.box.size.x < 0) == left and probe.box.position == probe.box.position.round(), label + " facing and alignment")
					# Ignore whole-cell offsets. Each phase needs its own silhouette or detail.
					var key := hash(image.get_region(used).get_data())
					check(not seen.has(key), label + " distinct from " + str(seen.get(key)))
					seen[key] = label
		check(state == sim.rng.state and fingerprint == sim.policy.fingerprint(), "rendering cannot advance the simulation")

class WeatherProbe:
	var game
	var position := Vector2.ZERO
	var scale := Vector2.ONE
	var camera_pan := Vector2.ZERO
	var field := Rect2(0, 0, 640, 292)
	var rects: Array = []
	var lines: Array = []

	func draw_rect(rect, color) -> void:
		rects.append({"rect": rect, "color": color})

	func draw_line(from, to, color, width) -> void:
		lines.append([from, to, color, width])

	func project(point: Vector2) -> Vector2:
		return point

	func get_viewport_rect() -> Rect2:
		return Rect2(0, 0, 640, 360)

func blizzard_weather() -> void:
	var field_node = PolicyField.new()
	var game = setup(48, 0, 1, 1)
	var sim = game.sim
	check("tsardom" in sim.policy.wonders, "blizzard fixture selects tsardom")
	var probe = WeatherProbe.new()
	probe.game = game
	sim.tick = sim.hz * 2
	var rng_state = sim.rng.state
	var fingerprint = sim.policy.fingerprint()
	field_node.weather(probe)
	check(probe.rects.size() == 1 and probe.rects[0].rect == Rect2(0, 0, 640, 360), "blizzard tint covers the full viewport beyond g.field")
	check(probe.lines.size() == 235, "blizzard draws two snow layers")
	var first_points: Array = []
	for entry in probe.lines:
		first_points.append(entry[0])
		check(Rect2(-70, -70, 780, 500).has_point(entry[0]) and Rect2(-70, -70, 780, 500).has_point(entry[1]), "snow stays around the screen")
	probe.camera_pan = Vector2(210, -130)
	probe.field = Rect2(0, 44, 480, 210)
	probe.lines.clear()
	field_node.weather(probe)
	var panned: Array = probe.lines.map(func(entry): return entry[0])
	check(first_points == panned, "blizzard flakes ignore camera pan and field bounds")

	probe.rects.clear()
	probe.lines.clear()
	sim.tick = 1
	field_node.weather(probe)
	var early_alpha: float = probe.rects[0].color.a
	probe.rects.clear()
	probe.lines.clear()
	sim.tick = 15 * sim.hz - int(sim.hz * 0.3)
	field_node.weather(probe)
	var late_alpha: float = probe.rects[0].color.a
	check(early_alpha < 0.05 and late_alpha < 0.05, "blizzard fades in and out smoothly")

	probe.rects.clear()
	probe.lines.clear()
	sim.tick = 15 * sim.hz
	field_node.weather(probe)
	check(probe.rects.is_empty() and probe.lines.is_empty(), "blizzard stops after duration")

	sim.tick = sim.hz * 2
	probe.lines.clear()
	field_node.events(probe)
	check(probe.rects.is_empty() and probe.lines.is_empty(), "world events do not draw screen blizzard twice")
	check(sim.rng.state == rng_state and sim.policy.fingerprint() == fingerprint, "blizzard weather rendering is read-only")

	var other = setup(1, 0, 1, 1)
	probe.game = other
	field_node.weather(probe)
	check(probe.rects.is_empty() and probe.lines.is_empty(), "other factions do not draw blizzard weather")

func site_motion() -> void:
	for key in ["north_sea", "victoria", "rhine", "crowns", "pharaoh", "holy_see"]:
		var seen := {}
		for away in [false, true]:
			for tick in range(0, 16, 2):
				var sprite = PolicyField.Sites._texture(key, away, tick)
				seen[hash(sprite.get_image().get_data())] = true
		check(seen.size() == (2 if key in ["pharaoh", "holy_see"] else 16), key + " flags and team colours")
	var wings := {}
	for step in 3:
		wings[hash(PolicyField.Art.picture("byzantium", 0, false, step).get_data())] = true
	check(wings.size() == 3, "phoenix unfurls its wings")

func paired() -> void:
	for kind in range(23, 31):
		var model = setup(kind, 0, kind, 0)
		var left = model.fighter(10000).company.center
		var right = model.fighter(10010).company.center
		check(is_equal_approx(left.x + right.x, model.board.position.x + model.board.end.x) and is_equal_approx(left.y, right.y), "mirrored shadow " + str(kind))
	for kind in [15,96]:
		var model = setup(kind, 0, kind, 0)
		for side in 2:
			var size = Vector2(model.site_size(side)) * model.PITCH
			var pos = model.zone(side).position + Vector2(model.sites[side][0]) * model.PITCH
			check(model.sim.policy.inside(side, pos) and model.sim.policy.inside(side, pos + size), "both edges included " + str(kind))
	for pair in [[15, 7], [64, 24], [34, 112], [1, 80], [96, 59]]:
		var a = setup(pair[0], 0, pair[1], 0, -1, 1)
		var b = setup(pair[0], 0, pair[1], 0, -1, 1)
		var left = Lockstep.new(a, 0)
		var right = Lockstep.new(b, 1)
		for i in 65:
			a.step()
			b.step()
		check(left.fingerprint() == right.fingerprint() and a.sim.policy.fingerprint() == b.sim.policy.fingerprint(), "paired simulation " + str(pair))

func _move_company(c, center: Vector2) -> void:
	var shift: Vector2 = center - c.center
	c.center = center
	for m in c.men:
		m.pos += shift
		m.last_pos = m.pos
		m.cool = 0

func _first_site(policy, side: int, key: String) -> Dictionary:
	for s in policy.structures:
		if s.side == side and s.key == key:
			return s
	return {}

func siege_structures() -> void:
	# Catapult manual lock, lockstep command path and real splash demolition.
	var game = setup(6, 0, 34, 0, 1)
	var sim = game.sim
	var policy = sim.policy
	var tower: Dictionary = _first_site(policy, 1, "victoria")
	check(not tower.is_empty() and tower.alive and tower.hp > 0, "enemy arrow tower has health")
	var cat: Dictionary = {}
	var foot: Dictionary = {}
	for f in game.fighters:
		if f.side != 0: continue
		if f.company.kind == "catapult": cat = f
		elif foot.is_empty(): foot = f
	check(not cat.is_empty() and not foot.is_empty(), "catapult and foot companies present")
	_move_company(sim.army[foot.unit], tower.pos + Vector2(-900, -300))
	for k in range(sim.split, sim.team_count):
		_move_company(sim.army[k], sim.army[k].center + Vector2(1200, 0))
	_move_company(cat.company, tower.pos + Vector2(-410, 0))
	var tid: int = policy.target_for_structure(int(tower.id))
	var cp_before: int = game.cp[0]
	check(game.order(0, foot.id, tower.pos, false, tid) == false and game.cp[0] == cp_before, "foot cannot lock structure")
	check(game.make_order(cat, tower.pos, tid) != null, "catapult order preview accepts structure")
	check(game.order(0, cat.id, tower.pos, false, tid) and policy.locked_structure(cat.unit) == int(tower.id), "catapult locks structure")
	check(game.order(0, cat.id, tower.pos, false, tid) == false, "duplicate structure lock rejected")
	check(game.order(0, cat.id, cat.company.center + Vector2(120, 0)) and policy.locked_structure(cat.unit) == -1, "ground order clears structure lock")
	check(game.order(0, cat.id, tower.pos, false, tid) and policy.locked_structure(cat.unit) == int(tower.id), "structure can be relocked")
	var clock = Lockstep.new(setup(6, 0, 34, 0), 0)
	var packet_game = clock.game
	var packet_policy = packet_game.sim.policy
	var packet_tower: Dictionary = _first_site(packet_policy, 1, "victoria")
	var packet_cat: Dictionary = packet_game.fighters.filter(func(f): return f.side == 0 and f.company.kind == "catapult")[0]
	clock._order(0, ["order", packet_game.round_no, 1, packet_cat.id, roundi(packet_tower.pos.x * 16), roundi(packet_tower.pos.y * 16), false, packet_policy.target_for_structure(int(packet_tower.id))])
	check(packet_policy.locked_structure(packet_cat.unit) == int(packet_tower.id), "lockstep accepts structure target")

	for i in 22 * sim.hz:
		sim.step()
		if not tower.alive: break
	check(not tower.alive and tower.hp == 0, "catapult bombardment destroys arrow tower")
	check(policy.siege._batteries.filter(func(b): return int(b.get("site", -1)) == int(tower.id)).is_empty(), "destroyed tower stops firing")
	check(policy.locked_structure(cat.unit) == -1, "structure lock clears after demolition")

	# Cannon straight shot damages structures along its trajectory.
	game = setup(14, 0, 34, 0)
	sim = game.sim
	policy = sim.policy
	tower = _first_site(policy, 1, "victoria")
	var cannon: Dictionary = {}
	for f in game.fighters:
		if f.side == 0 and f.company.kind == "cannon": cannon = f
	for k in range(sim.split, sim.team_count):
		_move_company(sim.army[k], sim.army[k].center + Vector2(1200, 0))
	_move_company(cannon.company, tower.pos + Vector2(-410, 0))
	game.order(0, cannon.id, tower.pos, false, policy.target_for_structure(int(tower.id)))
	tower.hp = 300.0
	var hp_start: float = tower.hp
	for i in 26 * sim.hz:
		sim.step()
		if not tower.alive: break
	check(tower.hp < hp_start and not tower.alive, "cannon fire destroys arrow tower")

	# A cannon impact on a structure still produces the same local blast.
	game = setup(14, 0, 34, 0)
	sim = game.sim
	policy = sim.policy
	tower = _first_site(policy, 1, "victoria")
	var gun_company = sim.army[0]
	var gun = gun_company.men[0]
	var ally = gun_company.men[1]
	var rival = sim.army[sim.split].men[0]
	gun.pos = tower.pos - Vector2(20, 0)
	ally.pos = tower.pos + Vector2(0, 5)
	rival.pos = tower.pos
	gun_company.ballistic_spread = 0
	gun_company.armor = 0
	sim.army[sim.split].armor = 0
	sim.live.assign([gun, ally, rival])
	hp_start = tower.hp
	sim._launch(gun, rival, gun_company, 80.0, 20.0)
	sim.tick = sim.missiles[0].arrival
	sim._resolve_missiles()
	check(is_equal_approx(tower.hp, hp_start - 80.0) and sim.missiles.is_empty(), "cannon impact damages structure and ends flight")
	check(is_equal_approx(sim.pending[ally.id], 80.0) and is_equal_approx(sim.pending[rival.id], 80.0), "cannon structure blast damages both nearby sides at full power")

	# Incidental catapult splash also hurts enemy sites.
	game = setup(6, 0, 34, 0)
	sim = game.sim
	policy = sim.policy
	tower = _first_site(policy, 1, "victoria")
	hp_start = tower.hp
	policy.splash_structures(tower.pos, 36.0, 100.0, 0, sim)
	check(tower.hp < hp_start and tower.alive, "siege splash chips structure")
	policy.damage_structure(int(tower.id), 9999.0, 0, sim)
	check(not tower.alive and policy.structure_fx.size() == 1, "destroyed structure records one effect")

	# Rhine wagon barriers disappear per destroyed wagon.
	game = setup(6, 0, 7, 0)
	policy = game.sim.policy
	var wagons: Array = policy.structures.filter(func(s): return s.side == 1 and s.key == "rhine")
	check(wagons.size() == 2, "two rhine wagons tracked")
	if wagons.size() == 2:
		var other_rect: Rect2 = wagons[1].rect
		policy.damage_structure(int(wagons[0].id), 9999.0, 0, game.sim)
		check(not policy.siege._barriers[0].WALLS.has(wagons[0].rect) and policy.siege._barriers[0].WALLS.has(other_rect) and policy.siege.has_barriers, "one wagon removed from barriers")
		policy.damage_structure(int(wagons[1].id), 9999.0, 0, game.sim)
		check(not policy.siege.has_barriers, "last wagon barrier removed")

	# Wall segment, raven aura and sanctuary shields stop with their site.
	game = setup(15, 0)
	policy = game.sim.policy
	var wall_center: Vector2 = policy.structure(policy.site_structure_id(0, 0)).pos
	var next_center: Vector2 = policy.structure(policy.site_structure_id(0, 1)).pos
	policy.damage_structure(policy.site_structure_id(0, 0), 9999.0, 1, game.sim)
	check(not policy.inside(0, wall_center) and policy.inside(0, next_center), "destroyed wall segment loses zone buff")

	game = setup(40, 0, 1, 0)
	policy = game.sim.policy
	var banner: Dictionary = _first_site(policy, 0, "north_sea")
	var holder = game.sim.army[0]
	_move_company(holder, banner.pos)
	check(policy.prevent_rout(game.sim, 0, holder), "banner prevents rout before destruction")
	policy.set_manual_lock(0, int(banner.id))
	policy.damage_structure(int(banner.id), 9999.0, 1, game.sim)
	check(not policy.prevent_rout(game.sim, 0, holder) and policy.locked_structure(0) == -1, "destroyed banner stops aura and lock")

	game = setup(120, 0)
	policy = game.sim.policy
	var shield_sum := 0.0
	for v in policy.shields: shield_sum += v
	var temple: Dictionary = _first_site(policy, 0, "holy_see")
	policy.damage_structure(int(temple.id), 9999.0, 1, game.sim)
	shield_sum = 0.0
	for v in policy.shields: shield_sum += v
	check(shield_sum == 0.0, "destroyed sanctuary temple clears remaining shields")

	# Paired simulations stay identical while demolishing and locking sites.
	var a = setup(6, 0, 34, 0)
	var b = setup(6, 0, 34, 0)
	for model in [a, b]:
		var m_sim = model.sim
		var m_tower: Dictionary = _first_site(m_sim.policy, 1, "victoria")
		var m_cat: Dictionary = model.fighters.filter(func(f): return f.side == 0 and f.company.kind == "catapult")[0]
		_move_company(m_cat.company, m_tower.pos + Vector2(-410, 0))
		model.order(0, m_cat.id, m_tower.pos, false, m_sim.policy.target_for_structure(int(m_tower.id)))
	for i in 300:
		a.sim.step()
		b.sim.step()
	check(a.sim.policy.fingerprint() == b.sim.policy.fingerprint() and a.sim.policy.structures == b.sim.policy.structures, "structure combat deterministic")

func _initialize():
	stats()
	structures()
	siege_structures()
	wonders()
	wonder_motion()
	blizzard_weather()
	site_motion()
	paired()
	print("POLICY COMBAT FAILURES ", failures)
	quit(1 if failures else 0)
