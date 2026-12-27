extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Frames = preload("res://src/unit_frames.gd")
const BattleDebug = preload("res://src/battle_debug.gd")
const MAX_FLIPS_15S = 6
const MAX_POSE_FAMILY_15S = 16
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		push_error(label)
		failures += 1

func fixture(attacker := 20, attacker_faction := 2, defender := 15, defender_faction := 2):
	var game = Model.new(123)
	game.versus = true
	game.factions = [attacker_faction, defender_faction]
	game.phase = "deploy"
	game.tiers = [5, 5]
	game.gold = [1000000, 1000000]
	check(game.buy(0, attacker, Vector2i(2, 2)) == "", "deploy cavalry fixture")
	check(game.buy(1, defender, Vector2i(9, 2)) == "", "deploy defender fixture")
	check(game.start(), "start cavalry fixture")
	return game

func facing_and_pose_memory() -> void:
	var man = Model.Battle.Man.new()
	var company = Model.Battle.Company.new()
	man.hp = 100
	man.id = 3
	man.face = Vector2(-0.01, 1).normalized()
	company.kind = "rider"
	check(Frames.facing_left(man, company, 0, true), "near-vertical heading keeps previous left facing")
	check(not Frames.facing_left(man, company, 0, false), "near-vertical heading keeps previous right facing")
	man.face = Vector2(-0.11, 1).normalized()
	check(Frames.facing_left(man, company, 0, false), "clear left heading overrides facing memory")

	man.moving = true
	man.run_up = 1.0
	man.swing = 20
	var memory := {}
	var first: int = Frames.pose_stable(man, company, 30, [], false, memory)
	check(first >= Frames.WIND_UP and first < Frames.WIND_UP + Frames.WALK, "stable pose starts in gallop family")
	man.moving = false
	var held: int = Frames.pose_stable(man, company, 31, [], false, memory)
	check(held >= Frames.WIND_UP and held < Frames.WIND_UP + Frames.WALK, "pose family survives a one-tick movement flicker")
	var released: int = Frames.pose_stable(man, company, 30 + Frames.POSE_HOLD_TICKS, [], false, memory)
	check(released in [Frames.IDLE, Frames.IDLE + 1], "pose family releases after its minimum hold")
	man.swing = 30 + Frames.POSE_HOLD_TICKS
	check(Frames.pose_stable(man, company, man.swing, [], false, memory) == Frames.STRIKE,
		"attack reactions bypass locomotion pose holding")
	man.moving = true
	man.run_up = 1.0
	man.swing = 20
	memory["family"] = 1
	memory["pose"] = Frames.IDLE
	memory["family_tick"] = 100
	var after_seek: int = Frames.pose_stable(man, company, 35, [], false, memory)
	check(after_seek >= Frames.WIND_UP and after_seek < Frames.WIND_UP + Frames.WALK,
		"backward replay seeks do not hold a future pose timestamp")

func mounted_presentation() -> void:
	var fx = preload("res://src/battle_feedback.gd").new()
	var man = Model.Battle.Man.new()
	var company = Model.Battle.Company.new()
	company.kind = "rider"
	company.charging = true
	company.charge_through_ticks = 53
	man.hp = 10
	man.swing = 49
	man.moving = false
	man.run_up = 0
	var pose := Frames.pose(man, company, 49)
	check(pose >= Frames.MOBILE and pose < Frames.MOBILE + Frames.WALK, "contact keeps mobile strike phase")
	check(fx.charge_ratio(company,man,95) == 1 and man.run_up == 0, "display breakthrough without refunding shock")
	company.routed = 49
	check(fx.charge_ratio(company,man,95) == 0, "rout ends wake")
	company.routed = -1
	company.charge_through_ticks = 0
	check(fx.charge_ratio(company,man,95) == 0 and Frames.pose(man,company,49) == Frames.STRIKE, "stopped hit stays stopped")
	company.kind = "reiter"
	company.skirmish = true
	man.moving = true
	man.pushed = Vector2.RIGHT
	man.aim = 0
	var foe = Model.Battle.Man.new()
	foe.pos = man.pos + Vector2.LEFT
	var memory := {}
	var release := Frames.pose_stable(man,company,49,[foe],false,memory)
	foe.pos = man.pos + Vector2.RIGHT
	var follow := Frames.pose_stable(man,company,51,[foe],false,memory)
	check(release >= Frames.BACK and follow == release + Frames.WALK, "rear release stays rear while phases advance")
	man.swing = 70
	check(Frames.pose_stable(man,company,70,[foe],false,memory) < Frames.BACK, "next shot re-evaluates direction")
	man.moving = false
	man.swing = 90
	foe.pos = man.pos + Vector2.LEFT
	Frames.pose_stable(man,company,90,[foe],false,memory)
	for t in range(91,95): Frames.pose_stable(man,company,t,[foe],false,memory)
	man.moving = true
	check(Frames.pose_stable(man,company,95,[foe],false,memory) < Frames.BACK, "restart does not flip a stationary release")
	man.cool = 110
	var first := Frames.pose_stable(man,company,107,[foe],false,memory)
	check(first < Frames.BACK and first == Frames.pose_stable(man,company,107,[foe],false,memory),
		"two renders in one tick cannot confirm a rear wind-up")
	check(Frames.pose_stable(man,company,108,[foe],false,memory) >= Frames.BACK, "sustained rear wind-up")
	man.aim = -1
	check(Frames.pose_stable(man,company,109,[foe],false,memory) >= Frames.BACK, "last aim gap holds draw")

func crossing(kind: int, side: int) -> void:
	var game = Model.new(42)
	game.set_arena_offset(Vector2.ZERO)
	game.versus = true
	game.phase = "deploy"
	game.tiers = [3,3]
	game.gold = [3000,3000]
	for team in 2:
		var unit := kind if side == team else 1
		for faction in game.cfg.factions.size():
			if unit in game.cfg.factions[faction].recruits:
				game.factions[team] = faction
				break
		var x: int = game.COLS - game.footprints[unit].x if team == 0 else 0
		if game.buy(team,unit,Vector2i(x,12)) != "":
			check(false, "crossing deployment")
			return
	if not game.start():
		check(false, "crossing start")
		return
	var c = game.sim.army[side]
	var e = game.sim.army[1-side]
	var goal: Vector2 = e.center + Vector2(80 if side == 0 else -80,0)
	check(game.order(side,game.fighters[side].id,goal), "accept crossing")
	var last := {}
	var changed := {}
	var reversals := 0
	var arrived := false
	var min_gap := INF
	while game.tick < 480 and game.phase == "battle" and c.routed < 0:
		game.step()
		for m in c.men:
			if m.hp <= 0: continue
			var left := Frames.facing_left(m,c,side,last.get(m.id))
			if last.get(m.id,left) != left:
				if changed.get(m.id,-1) == game.tick - 1: reversals += 1
				changed[m.id] = game.tick
			last[m.id] = left
			for n in e.men:
				if n.hp > 0: min_gap = minf(min_gap,m.pos.distance_to(n.pos))
		if c.center.distance_to(goal) <= game.sim.ARRIVAL:
			arrived = true
			break
	check(arrived and min_gap > 16 and reversals == 0,
		"crossing %d side %d reached=%s gap=%.1f reversals=%d" % [kind,side,arrived,min_gap,reversals])

func charge_order_rules() -> void:
	var game = fixture()
	game.sim.features = null
	var c = game.sim.army[0]
	var rider_id: int = game.fighters[0].id
	var enemy_id: int = game.fighters[1].id
	c.advance_dir = Vector2.RIGHT
	c.charging = true
	c.men[0].run_up = game.sim.RUN_UP
	c.men[1].run_up = game.sim.RUN_UP * 0.5
	var ahead: Vector2 = c.center + Vector2(150, 0)
	check(game.order(0, rider_id, ahead), "accept forward waypoint")
	check(c.charging and c.men[0].run_up == game.sim.RUN_UP and c.men[1].run_up == game.sim.RUN_UP * 0.5,
		"straight waypoint preserves each rider's own run-up")
	check(not game.order(0, rider_id, ahead), "duplicate waypoint is rejected")
	check(game.order(0, rider_id, ahead + Vector2(60, 10)), "accept forward adjustment")
	game.sim.army[1].center = ahead + Vector2(100, 0)
	game.sim.army[1].concealed = false
	check(game.order(0, rider_id, c.center - Vector2(60, 0), false, enemy_id),
		"enemy center overrides raw pointer for charge direction")
	check(c.charging and c.men[0].run_up == game.sim.RUN_UP and c.men[1].run_up == game.sim.RUN_UP * 0.5
		and c.men[2].run_up == 0.0, "repeated forward orders neither refill nor drain run-up")
	check(game.order(0, rider_id, c.center + Vector2(0, 120)), "accept lateral turn")
	check(not c.charging and c.men.all(func(m): return m.run_up == 0.0), "lateral turn clears run-up")
	c.men[0].run_up = game.sim.RUN_UP
	check(game.order(0, rider_id, c.center - Vector2(120, 0)), "accept reverse waypoint")
	check(c.men[0].run_up == 0.0, "reverse waypoint clears run-up")

	for through in [true, false]:
		var interrupted = fixture()
		interrupted.sim.features = null
		var riders = interrupted.sim.army[0]
		riders.advance_dir = Vector2.RIGHT
		riders.charging = true
		riders.men[0].run_up = interrupted.sim.RUN_UP
		if through:
			riders.charge_through_ticks = 2
			riders.charge_through_dir = Vector2.RIGHT
		else:
			riders.charge_turn_ticks = 2
			riders.charge_turn_dir = Vector2.RIGHT
		check(interrupted.order(0, interrupted.fighters[0].id, riders.center + Vector2(150, 0)),
			"accept forward order during breakthrough or turn")
		check(not riders.charging and riders.men[0].run_up == 0.0
			and riders.charge_through_ticks == 0 and riders.charge_turn_ticks == 0
			and riders.charge_through_dir == Vector2.ZERO and riders.charge_turn_dir == Vector2.ZERO,
			"forward order cancels forced movement and clears its run-up")

func charge_and_aim_rules() -> void:
	var game = fixture()
	var sim = game.sim
	var c = sim.army[0]
	var defender = sim.army[1]
	var man = c.men[0]
	c.advance_dir = Vector2.RIGHT
	c.axis = Vector2.RIGHT
	man.velocity = Vector2.UP * 30
	man.facing_at_start = Vector2.RIGHT
	check(sim._charge_through_direction(man, c, defender.men[0]).dot(Vector2.RIGHT) > 0.99,
		"breakthrough direction ignores collision-jitter velocity")

	c.charge_through_ticks = 2
	c.charge_through_dir = Vector2.RIGHT
	man.run_up = 0.0
	sim._orders()
	check(c.axis.dot(Vector2.RIGHT) > 0.99 and c.advance_dir.dot(Vector2.RIGHT) > 0.99,
		"company axis stays synchronized during breakthrough")
	check(is_equal_approx(man.run_up, sim.RUN_UP) and c.charging,
		"breakthrough retains run-up for wedge and wake rendering")

	c.charge_through_ticks = 1
	sim._orders()
	check(c.charge_through_ticks == 0 and c.charge_turn_ticks > 0,
		"breakthrough enters an explicit turn recovery")
	check(man.run_up > sim.RUN_UP * 0.9 and man.run_up < sim.RUN_UP,
		"turn recovery drains run-up instead of clearing it")
	defender.center = c.center + Vector2(0, 100)
	sim._orders()
	check(c.advance_dir.x > 0.98 and c.advance_dir.y > 0.0,
		"turn recovery rotates gradually toward the target")
	check(c.axis.is_equal_approx(c.advance_dir), "turn recovery keeps company axis and advance direction aligned")

	c.charge_turn_ticks = 0
	man.run_up = sim.RUN_UP
	man.moving = false
	man.last_pos = man.pos
	man.face = Vector2.RIGHT
	man.shove = Vector2.ZERO
	sim._orders()
	check(man.run_up > 0.0 and man.run_up < sim.RUN_UP,
		"one blocked tick decays run-up without resetting it")

	var pursuit = fixture(1, 0, 15, 2)
	sim = pursuit.sim
	c = sim.army[0]
	defender = sim.army[1]
	man = c.men[0]
	c.organization_base = 100.0
	c.organization = 100.0
	c.center = Vector2(400, 300)
	c.axis = Vector2.RIGHT
	c.advance_dir = Vector2.RIGHT
	c.target = 1
	c.engaged = true
	c.first = 0
	c.slot_center = Vector2.ZERO
	man.slot = Vector2.ZERO
	man.pos = c.center
	defender.center = Vector2(400, 320)
	defender.men[0].pos = defender.center
	for other in defender.men:
		if other != defender.men[0]:
			other.pos = Vector2(1000, 600)
	sim._index()
	sim._move()
	check(man.aim == -1, "unpursuable distant candidate is cleared from personal aim")

	c.focus = 1
	defender.concealed = true
	sim._orders()
	check(c.focus == -1, "concealment clears an omniscient focus lock")
	defender.concealed = false
	defender.routed = sim.tick
	c.focus = 1
	sim._orders()
	check(c.focus == 1 and c.target == 1, "protected router remains an explicit chase target")
	man.aim = defender.men[0].id
	sim._index()
	sim._move()
	check(man.aim == -1, "protected router cannot remain a personal attack target")

func rolling_max(events: Dictionary, hz: int) -> int:
	var best := 0
	for id in events:
		var ticks: Array = events[id]
		var first := 0
		for last in ticks.size():
			while ticks[last] - ticks[first] >= 15 * hz:
				first += 1
			best = maxi(best, last - first + 1)
	return best

func scenario(pair: Array, expect_breakthrough: bool) -> void:
	var game = fixture(pair[0], pair[1], pair[2], pair[3])
	var sim = game.sim
	var c = sim.army[0]
	var previous_left := {}
	var pose_memory := {}
	var previous_family := {}
	var flips := {}
	var family_changes := {}
	var immediate_reversals := 0
	var through_starts := 0
	var through_ends := 0
	var bad_alignment := 0
	for m in c.men:
		previous_left[m.id] = Frames.facing_left(m, c, false)
		pose_memory[m.id] = {}
		previous_family[m.id] = 0
		flips[m.id] = []
		family_changes[m.id] = []
	var previous_through := 0
	for step in 45 * sim.hz:
		if sim.result != "":
			break
		sim.step()
		if c.charge_through_ticks > 0 and previous_through == 0:
			through_starts += 1
			if c.charge_through_dir.dot(c.advance_dir) < 0.99 or c.axis.dot(c.charge_through_dir) < 0.99:
				bad_alignment += 1
		if c.charge_through_ticks == 0 and previous_through > 0:
			through_ends += 1
			for m in c.men:
				if m.hp > 0 and m.face.dot(c.charge_turn_dir) < 0.0:
					immediate_reversals += 1
		previous_through = c.charge_through_ticks
		for m in c.men:
			if m.hp <= 0:
				continue
			var left: bool = Frames.facing_left(m, c, false, previous_left[m.id])
			if left != previous_left[m.id]:
				flips[m.id].append(sim.tick)
			previous_left[m.id] = left
			Frames.pose_stable(m, c, sim.tick, sim.men, false, pose_memory[m.id])
			var family: int = pose_memory[m.id].family
			if family > 0 and previous_family[m.id] > 0 and family != previous_family[m.id]:
				family_changes[m.id].append(sim.tick)
			previous_family[m.id] = family
	var flip_peak := rolling_max(flips, sim.hz)
	var pose_peak := rolling_max(family_changes, sim.hz)
	var label := "%s vs %s" % [c.name, sim.army[1].name]
	check(flip_peak <= MAX_FLIPS_15S, "%s facing peak %d <= %d per 15s" % [label, flip_peak, MAX_FLIPS_15S])
	check(pose_peak <= MAX_POSE_FAMILY_15S, "%s pose-family peak %d <= %d per 15s" % [label, pose_peak, MAX_POSE_FAMILY_15S])
	check(bad_alignment == 0 and immediate_reversals == 0, label + " has aligned breakthroughs and no immediate reversal")
	check(through_starts == through_ends, label + " finishes every breakthrough through turn recovery")
	check((through_starts > 0) == expect_breakthrough, label + " exercises the expected breakthrough branch")

func debug_observer() -> void:
	var game = fixture(20, 2, 57, 7)
	var view = BattleDebug.new()
	view.enabled = true
	var fake_view = {"game": game}
	view.observe(fake_view)
	var clean := true
	for step in 45 * game.sim.hz:
		if game.sim.result != "":
			break
		game.step()
		var c = game.sim.army[0]
		var m = c.men[0]
		var before := [game.sim.tick, c.center, c.target, c.focus, c.charge_through_ticks,
			c.charge_turn_ticks, m.pos, m.aim, m.run_up]
		view.observe(fake_view)
		var after := [game.sim.tick, c.center, c.target, c.focus, c.charge_through_ticks,
			c.charge_turn_ticks, m.pos, m.aim, m.run_up]
		clean = clean and before == after
	check(clean, "decision observer never mutates the simulation")
	var started := false
	var ended := false
	var aim_event := false
	for event in view._events:
		if "贯阵开始" in event[2]:
			started = true
		if "贯阵结束" in event[2]:
			ended = true
		if "个人目标切换" in event[2]:
			aim_event = true
	check(started and ended, "decision observer records breakthrough entry and exit")
	check(aim_event, "decision observer records personal aim changes")
	var recent := view.recent_events(0, game.sim.tick, game.sim.hz)
	var in_window := recent.size() <= 4
	for event in recent:
		in_window = in_window and game.sim.tick - int(event[0]) <= 5 * game.sim.hz
	check(in_window, "decision timeline is capped and limited to the last five seconds")

func _init() -> void:
	facing_and_pose_memory()
	mounted_presentation()
	for kind in [12,59,62,69,86,93,109]:
		for side in 2: crossing(kind,side)
	charge_order_rules()
	charge_and_aim_rules()
	debug_observer()
	scenario([79, 9, 16, 2], false)
	scenario([4, 0, 15, 2], true)
	scenario([20, 2, 57, 7], true)
	print("Cavalry stability failures: ", failures)
	quit(1 if failures else 0)
