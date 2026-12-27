extends "res://tools/anvil_study.gd"

var failures := 0

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func _init():
	for side in 2:
		var short := play(42,side,2,"short",1,0)
		var deep := play(42,side,2,"deep",1,0)
		check(short.orders == 2 and deep.orders == 3, "Each waypoint costs a command")
		check(not short.cut.is_empty() and short.cut.active >= 3 and short.cut.engaged > 0,
			"Short route reaches bow while shield still fights")
		check(short.rider.rider_contact > 0 and (short.pressure < 0 or short.rider.rider_contact < short.pressure),
			"Cavalry screen comes before enemy pressure")
		check(deep.pressure > 0 and (short.pressure < 0 or deep.pressure < short.pressure), "Deep bypass leaves wing open")
		check(deep.guard.first_hit > 0 and deep.guard.half_hp >= deep.guard.first_hit,
			"Guard damage milestones are monotone")
		check(deep.guard.broken > 0 and deep.guard.broken < deep.cut.tick and deep.cut.active == 0 and deep.rear_bow == deep.cut.tick,
			"The pikes break the pin before the deep rear charge")
		var shield_line := play(42,side,0,"deep",1,0)
		check(shield_line.cut.active >= 3 and shield_line.cut.engaged > 0 and shield_line.rear_bow == shield_line.cut.tick,
			"Deep route can combine a real rear charge and engaged guards")
		check(short.cut.observed == mini(75,short.ticks-short.rider.cut), "Censor at result or 5 seconds")
		check(short.cut.silent <= short.cut.observed, "Silence cannot exceed observation")
	# A second seed exercises the expired-anvil case.
	var expired := play(344,1,2,"deep",1,0)
	check(expired.guard.broken > 0 and expired.guard.broken < expired.rider.cut and expired.cut.active == 0,
		"An expired anvil cannot count as a pin")
	# The middle route lands an ordinary hit before the rear charge.
	var delayed := play(1221,0,2,"middle",1,0)
	check(not delayed.cut.is_empty() and delayed.cut.active >= 3 and delayed.cut.engaged > 0
		and delayed.rear_bow >= delayed.cut.tick and delayed.rear_bow < delayed.cut.tick + delayed.cut.observed,
		"Middle route can follow initial contact with a real rear charge")
	# This encounter cuts the bow line without landing a rear charge.
	var game = deploy(51008,0,2,"short",1)
	var sim = game.sim
	var trace = sim.timeline
	var dealt := [0.0]
	var ff := [0.0]
	var cut := -1
	var at_hit := 0.0
	while game.phase == "battle" and game.tick < 1800:
		game.step()
		dealt.append(sim.stat_dealt[1])
		ff.append(sim.stat_ff[1])
		if cut < 0 and sim._pairs[2*6+4] > 0:
			cut = game.tick
			at_hit = sim.stat_dealt[4]
			check(trace.units[2].cut == cut, "First HP loss and contact agree")
			var events = trace.cuts.filter(func(e): return e.rider == 2)
			check(events.size() == 1, "One event per attacking and defending pair")
			if not events.is_empty():
				check(is_equal_approx(events[0].dealt, dealt[cut]-dealt[cut-30]), "Rolling damage")
				check(is_equal_approx(events[0].ff, ff[cut]-ff[cut-30]), "Rolling friendly fire")
		if game.tick == cut + 75 and cut > 0:
			var event = trace.cuts.filter(func(e): return e.rider == 2)[0]
			check(is_equal_approx(event.bow_damage, sim.stat_dealt[4]-at_hit), "Post-cut damage")
	check(cut > 0 and trace.units[2].rear < 0, "Touching archers is not a rear charge")
	var review = preload("res://src/battle_review.gd").lines(game,0)
	check(review[0].contains("切到敌弓") and not review[0].contains("背冲"), "Report actual type of contact")
	var mock = sim.Timeline.new(sim)
	mock.rear(5,2,3)
	mock.rear(8,2,4)
	check(mock.rears.size() == 2 and mock.units[2].rear_target == 3, "Keep actual targets on repeated charges")
	sim.army[0].routed = sim.tick
	mock.finish_step(sim)
	sim.army[0].routed = -1
	sim.tick += 1
	mock.finish_step(sim)
	check(mock.units[0].rally == sim.tick, "Track return to active line")
	print("Anvil timeline failures ", failures)
	quit(int(failures > 0))
