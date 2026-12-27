extends SceneTree

const FirstBattle = preload("res://src/first_battle.gd")
const Model = preload("res://src/campaign_model.gd")
const STAGES := [
	"shield", "archer", "counter", "ready", "observe", "review",
	"upgrade", "buy",
]
var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _check_drill(lesson: FirstBattle) -> void:
	var game := lesson.game
	_check(lesson.stage == "review" and lesson.basics(), "pause to review the drill")
	_check(game.tick == FirstBattle.DRILL_TICKS and game.order_log.is_empty(),
		"the formation fights on its own")
	_check(game.sim.blocks > 0, "the guard blocks incoming arrows")
	var bow = game.fighter(game.armies[0][1].id)
	_check(bow.kind == FirstBattle.BOW and bow.company.first >= 0 and not bow.company.fallback,
		"our archers fire from behind the guard")
	_check(game.sim.counters > 0 and game.sim.events.any(func(e):
		return e[2] == "架枪反击" and game.fighters[e[1]].kind == FirstBattle.PIKE),
		"the pikes counter the cavalry charge")

func _check_basics(lesson: FirstBattle) -> void:
	var game := lesson.game
	_check(lesson.basics() and not lesson.demo and game.phase == "deploy" and game.armies[0].is_empty(),
		"start with an empty field and wait for the player's first placement")
	_check(game.armies[1].size() == 2 and game.armies[1][0].kind == FirstBattle.BOW
		and game.armies[1][1].kind == FirstBattle.ENEMY_RIDER,
		"the incoming archers and cavalry are already visible")
	_check(not lesson.upgrade() and not lesson.start_flank() and not lesson.restart_charge(),
		"deployment precedes the advanced exercise")
	for stage in ["shield", "archer", "counter"]:
		var target: Dictionary = FirstBattle.FORMATION[stage]
		var budget: int = game.gold[0]
		var count: int = game.armies[0].size()
		var wrong := FirstBattle.BOW if stage == "shield" else FirstBattle.GUARD
		lesson.update(120.0)
		_check(lesson.stage == stage and not lesson.start_drill(), stage + " waits for placement")
		_check(not lesson.place(wrong, target.cell) and not lesson.place(target.kind, Vector2i.ZERO),
			stage + " rejects the wrong troop or a different empty cell")
		_check(lesson.stage == stage and game.gold[0] == budget and game.armies[0].size() == count,
			stage + " mistakes cost nothing")
		if stage == "shield":
			_check(not lesson.recruit(wrong) and lesson.recruit(target.kind), "tap recruits the shield before placing it")
			var purchased: Dictionary = game.find_company(0, lesson.pending_company_id)
			_check(purchased.cell != target.cell and game.gold[0] == budget - game.price(0, target.kind), "tap buys a unit at a different cell")
			_check(not lesson.recruit(target.kind) and not lesson.place(target.kind, Vector2i.ZERO), "duplicate tap and wrong relocation cannot charge again")
			_check(game.armies[0].size() == count + 1 and game.gold[0] == budget - game.price(0, target.kind), "pending unit is conserved")
		_check(lesson.place(target.kind, target.cell) and game.gold[0] == budget - game.price(0, target.kind),
			stage + " deploys at the normal price only once")
	var guard: Dictionary = game.armies[0][0]
	var bow: Dictionary = game.armies[0][1]
	var pike: Dictionary = game.armies[0][2]
	_check(guard.kind == FirstBattle.GUARD and bow.kind == FirstBattle.BOW and pike.kind == FirstBattle.PIKE,
		"the drill teaches shields, bows and pikes in order")
	_check(guard.cell.x > bow.cell.x and abs(guard.cell.y - bow.cell.y) <= 1
		and absf(game.center(0, pike.kind, pike.cell).y - game.center(1, game.armies[1][1].kind, game.armies[1][1].cell).y) <= 2 * game.PITCH.y, "shield ahead of the bow and pikes opposite the riders")
	lesson.update(120.0)
	_check(lesson.stage == "ready" and game.phase == "deploy" and lesson.start_drill(), "the player starts combat")
	_check(lesson.stage == "observe" and not lesson.start_drill() and not lesson.start_flank(),
		"the automatic demonstration cannot be restarted or bypassed")
	lesson.update(FirstBattle.TIME_LIMITS.observe)
	_check_drill(lesson)
	var tick: int = game.tick
	lesson.update(120.0)
	_check(game.tick == tick and not lesson.assisted and lesson.start_flank(), "wait for the player after observing")
	_check(not lesson.basics() and lesson.stage == "upgrade" and lesson.game != game,
		"the flank exercise uses a separate scenario")
	_check(lesson.game.tick == 0 and lesson.game.armies[0].size() == 1 and lesson.game.armies[1].is_empty()
		and lesson.game.next_id == 1 and game.armies[0].size() == 3 and game.unit(0).count == Model.new(42).unit(0).count,
		"no units, IDs or unit overrides leak between exercises")

func _check_start(lesson: FirstBattle) -> void:
	var game := lesson.game
	_check(lesson.stage == "charge" and game.phase == "battle" and game.tick == 0 and lesson.coach_step == "stamina",
		"purchase opens the paused battle at the stamina lesson")
	_check(not lesson.rear_hit and not lesson.settle(), "a live battle cannot settle")
	lesson.update(120.0)
	_check(game.tick == 0 and game.order_log.is_empty() and game.cp[0] == game.command_limit(0),
		"coach stages never advance combat on their own")
	_check(lesson.coach_observe(true) == false and lesson.coach_step == "stamina" and not lesson.coach_order("flank"),
		"stamina explanation waits for the player and blocks premature orders")

func _finish(lesson: FirstBattle, label: String, orders: int, win: bool = true) -> void:
	var game := lesson.game
	for tick in Model.LIMIT:
		if game.phase != "battle":
			break
		game.step()
	_check(game.phase == "result" and lesson.stage == "charge" and lesson.settle(),
		label + " settles from the actual battle result")
	var rear_hit: bool = game.sim.events.any(func(e): return e[1] == FirstBattle.RIDER and e[2] == "背冲")
	_check(lesson.rear_hit == rear_hit, label + " reports only real rear strikes")
	_check(game.order_log.size() == orders and game.cp[0] >= 0 and game.cp[0] <= game.command_limit(0),
		label + " keeps stamina within cap after player commands")
	if win:
		_check(lesson.stage == "won" and game.outcome == 0 and game.match_winner == 0 and game.life == [1, 0],
			label + " overturns the opening deficit")
	else:
		_check(lesson.stage == "lost" and game.outcome == 1, label + " keeps the loss available for a retry")
	_check(not lesson.settle(), label + " settles only once")

func _restart(lesson: FirstBattle) -> void:
	var previous := lesson.game
	_check(lesson.restart_charge() and not lesson.demo and not lesson.assisted, "retry gives control to the player")
	_check(previous != lesson.game and lesson.game.life == [1, 3] and lesson.game.gold[0] == 10,
		"retry starts a fresh battle with the same purchased army")
	_check_start(lesson)

func _check_input() -> void:
	var lesson := FirstBattle.new()
	_check_basics(lesson)
	var game := lesson.game
	var kind := FirstBattle.RIDER_KIND
	var cell := FirstBattle.BUY_CELL
	_check(game.phase == "deploy" and game.tiers[0] == 2 and game.armies[0].size() == 1, "existing guard")
	_check(not game.unlocked(0, kind) and not lesson.buy(cell), "elite cavalry still locked")
	var cost := game.upgrade_cost(0)
	var starting_gold: int = game.gold[0]
	_check(starting_gold == cost + game.price(0, kind) + 10, "flank drill funds mobilization and the rider")
	_check(lesson.upgrade() and game.tiers[0] == 3 and game.gold[0] == starting_gold - cost, "pay for elite tier")
	_check(game.unlocked(0, kind) and not lesson.upgrade(), "unlock once")
	var budget: int = game.gold[0]
	var price := game.price(0, kind)
	_check(not lesson.buy(Vector2i.ZERO) and game.gold[0] == budget and game.armies[0].size() == 1,
		"missing the highlighted deployment cell costs nothing")
	_check(lesson.buy(cell) and not lesson.buy(cell) and game.gold[0] == budget - price,
		"buy an actual company at the normal price only once")
	var rider := game.fighter(FirstBattle.RIDER)
	_check(rider.kind == kind and game.armies[0][1].cell == cell, "the purchased unit fights")
	_check(game.life == [1, 3] and game.armies[0].size() == 2 and game.armies[1].size() == 1,
		"life deficit with guard and rider facing the enemy militia")
	_check_start(lesson)
	_finish(lesson, "automatic targeting", 0)
	_check(not lesson.assisted, "natural targeting does not count as a demo")

	_restart(lesson)
	game = lesson.game
	# Walk the three fixed drags (flank -> rear ground -> target lock) from normal positions.
	lesson.coach_step = "flank"
	_check(lesson.coach_drop_error(FirstBattle.RIDER, Vector2(462, 30), -1) != ""
		and lesson.coach_drop_error(FirstBattle.RIDER, lesson.flank_point, FirstBattle.TARGET) != ""
		and lesson.coach_drop_error(FirstBattle.FRONT, lesson.flank_point, -1) != ""
		and lesson.coach_drop_error(FirstBattle.RIDER, lesson.flank_point, -1) == "",
		"flank step accepts only a ground drop on the golden ring")
	var cp_before: int = game.cp[0]
	_check(lesson.coach_order("flank") and not lesson.coach_order("flank"),
		"only the first flank order spends stamina")
	lesson.coach_observe(true)
	_check(lesson.coach_step == "ride" and game.cp[0] == cp_before - 1 and game.order_log.size() == 1,
		"ground order advances coach to riding without unpausing")
	var paused_for_behind := false
	for tick in 20 * Model.HZ:
		if lesson.coach_observe(false):
			paused_for_behind = true
			break
		game.step()
	_check(paused_for_behind and lesson.coach_step == "behind" and lesson.behind_point != Vector2.ZERO,
		"coach pauses at the side waypoint to aim for the enemy rear")
	_check(lesson.coach_drop_error(FirstBattle.RIDER, lesson.flank_point, -1) != ""
		and lesson.coach_drop_error(FirstBattle.RIDER, lesson.behind_point, -1) == "",
		"rear-ground step accepts only the second golden ring")
	_check(lesson.coach_order("behind"), "player issues the fixed rear-ground move")
	lesson.coach_observe(true)
	_check(lesson.coach_step == "ride2" and game.order_log.size() == 2, "second ground order advances to ride2")
	var paused_for_lock := false
	for tick in 20 * Model.HZ:
		if lesson.coach_observe(false):
			paused_for_lock = true
			break
		game.step()
	_check(paused_for_lock and lesson.coach_step == "lock", "coach pauses for target lock once rider reaches the rear")
	_check(lesson.coach_drop_error(FirstBattle.RIDER, lesson.behind_point, -1) != ""
		and lesson.coach_drop_error(FirstBattle.RIDER, game.fighter(FirstBattle.TARGET).company.center, FirstBattle.TARGET) == "",
		"lock step accepts only target locking")
	_check(lesson.coach_order("lock") and lesson.coach_observe(true) == false and lesson.coach_step == "strike",
		"locking the enemy advances to the strike prompt")
	lesson.coach_observe(false)
	_check(lesson.coach_step == "" and game.cp[0] <= game.command_limit(0),
		"resuming after lock returns free control")
	_finish(lesson, "guided three-step flank", 3)
	_check(lesson.rear_hit and game.sim.charges > 0 and game.outcome == 0, "the three-step flank produces a real rear strike and win")
	var routed: int = game.fighter(FirstBattle.TARGET).company.routed
	_check(routed >= 0 and game.sim.events.any(func(e):
		return e[1] == FirstBattle.RIDER and e[2] == "背冲" and int(e[0]) == routed),
		"the scripted enemy routs on the exact rear-charge tick")

	_restart(lesson)
	game = lesson.game
	var target: Vector2 = game.fighter(FirstBattle.TARGET).company.center
	_check(game.order(0, FirstBattle.RIDER, target, false, FirstBattle.TARGET),
		"players can lock the enemy immediately")
	_check(not game.order(0, FirstBattle.RIDER, target, false, FirstBattle.TARGET),
		"duplicate commands cost nothing")
	for tick in Model.LIMIT:
		if game.phase != "battle":
			break
		game.step()
	_check(game.phase == "result" and lesson.settle() and game.order_log.size() == 1,
		"direct attack settles cleanly from a real result")

	_restart(lesson)
	_check(lesson.game.order(0, FirstBattle.FRONT, Vector2(420, 300)), "the front line is also controllable")
	_restart(lesson)
	# Simulate a depleted army to exercise the losing result without fabricating a winner.
	for id in [FirstBattle.FRONT, FirstBattle.RIDER]:
		for soldier in lesson.game.fighter(id).company.men:
			soldier.hp = 1
	_finish(lesson, "depleted army", 0, false)
	_restart(lesson)
	_finish(lesson, "retry after loss", 0)

func _check_demo() -> void:
	var lesson := FirstBattle.new()
	lesson.toggle_demo()
	for stage in STAGES:
		_check(lesson.stage == stage, "demo reaches " + stage)
		if stage == "review":
			_check_drill(lesson)
		lesson.update(FirstBattle.TIME_LIMITS[stage])
	_check_start(lesson)
	_finish(lesson, "demo", 0)
	_check(lesson.assisted, "automatic placements count as assistance")
	var late := FirstBattle.new()
	late.toggle_demo()
	late.update(85.0)
	_check_start(late)
	_finish(late, "long-frame demo", 0)
	_check(late.assisted, "assistance persists across multiple transitions in one frame")
	_check(lesson.game.sim.summary() == late.game.sim.summary(), "frame-rate independent")
	_restart(late)

func _reach(stage: String) -> FirstBattle:
	var lesson := FirstBattle.new()
	for step in STAGES:
		if step == stage:
			break
		match step:
			"shield", "archer", "counter":
				var target: Dictionary = FirstBattle.FORMATION[step]
				lesson.place(target.kind, target.cell)
			"ready": lesson.start_drill()
			"review": lesson.start_flank()
			"upgrade": lesson.upgrade()
			"buy": lesson.buy(FirstBattle.BUY_CELL)
			"observe": lesson.update(FirstBattle.TIME_LIMITS.observe)
	_check(lesson.stage == stage and not lesson.assisted, "manually reach " + stage)
	return lesson

func _check_partial_assistance() -> void:
	for step in STAGES:
		if step == "observe":
			continue
		var lesson := _reach(step)
		lesson.toggle_demo()
		lesson.update(FirstBattle.TIME_LIMITS[step] * 0.5)
		lesson.toggle_demo()
		lesson.update(120.0)
		var tick: int = lesson.game.tick
		lesson.update(120.0)
		_check(lesson.stage == step and not lesson.assisted and lesson.game.tick == tick,
			step + " waits indefinitely after stopping the demo")
		lesson.toggle_demo()
		lesson.update(FirstBattle.TIME_LIMITS[step])
		_check(lesson.assisted and lesson.stage != step, "assistance is recognized for " + step)

func _initialize() -> void:
	_check_input()
	_check_demo()
	_check_partial_assistance()
	var configured_count := int(JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json")).units[0].count)
	_check(Model.new(42).unit(0).count == configured_count, "the lesson never changes ordinary matches")
	if failures == 0:
		print("PASS first battle: formation, counters, demo, live targeting, rear charge and retries")
	quit(1 if failures else 0)
