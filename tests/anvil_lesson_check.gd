extends SceneTree

const Lesson = preload("res://src/first_battle.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var lesson := Lesson.new()
	var ordinary := Lesson.Model.new(42)
	check(not lesson.start_route(-1) and not lesson.start_route(4), "reject missing routes")
	lesson._prepare_flank()
	check(lesson.game.has_meta("tutorial_rout_target") and not lesson.start_route(0), "protect active coaching")
	lesson._enter("won")
	var deployment := []
	for index in Lesson.ANVIL_ROUTES.size():
		check(lesson.start_route(index), "start route %d" % index)
		var game := lesson.game
		check(not game.has_meta("tutorial_rout_target") and game.sim.scripted_rout_target == -1, "no scripted rout")
		check(game.unit(0) == ordinary.unit(0) and game.unit(4) == ordinary.unit(4), "ordinary shield and rider")
		check(game.fighters.size() == 6 and game.gold == [0, 0], "equal budget")
		var centers: Array = game.fighters.map(func(f): return f.company.center)
		if index == 0: deployment = centers
		check(deployment == centers, "identical starting positions")
		var cost: int = [1, 2, 3, 2][index]
		check(game.order_log.size() == cost and game.cp == [5 - cost, 5], "paid normal stamina")
		check(game.order_log.back()[6] == (3 if index == 0 else 4), "correct final lock")
		check(not lesson.start_route(1), "cannot overwrite active run")
		lesson.update(15.0)
		check(lesson.stage == "compare" and (game.tick == Lesson.ANVIL_TICKS or (game.phase == "result" and game.tick < Lesson.ANVIL_TICKS)), "only observe thirty seconds")
		var row: Array = lesson.comparisons[index]
		# The short route can prevent the enemy rider from contacting the shield
		# during the observation window. Preserve the actual unobserved sentinel.
		check(row[0] == game.sim.timeline.units[5].front_hit and (row[0] >= 0 or (index == 1 and row[0] == -1)), "record enemy rider contact or short-route prevention")
		check(row[3] == game.sim.timeline.units[2].rear, "rear timing comes from an actual charge")
		if index != 0:
			check(row[2] > 0 and row[4] >= 0, "observe the archer cut and active shield count")
		if index == 3:
			check(game.sim.timeline.rears.any(func(hit): return hit.rider == 2 and hit.target == 4 and hit.tick == row[3]), "middle example records a rear charge against the bow")
	check(lesson.comparisons[1][2] < lesson.comparisons[2][2], "short route reaches archers sooner")
	var middle: Array = lesson.comparisons[3]
	# The first ordinary hit can precede the actual rear charge by a step.
	check(middle[4] >= 3 and middle[3] >= middle[2] and middle[3] - middle[2] <= 2
		and (middle[1] < 0 or middle[1] > middle[3]), "middle example catches the bow from behind while shields fight")
	check(lesson.comparisons[2][4] == 0, "wide example misses the front")
	var first: Dictionary = lesson.comparisons.duplicate(true)
	check(lesson.start_route(1), "repeat a completed route")
	for second in 15: lesson.update(1.0)
	check(first == lesson.comparisons, "frame rate and replays do not change results")
	print("Anvil lesson tick comparison ", first, " failures ", failures)
	quit(int(failures > 0))
