extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const GUARD := 0
const BOW := 3
const PIKE := 2
const ENEMY_RIDER := 4
const FORMATION := {
	"shield": {"kind": GUARD, "cell": Vector2i(33, 21), "next": "archer"},
	"archer": {"kind": BOW, "cell": Vector2i(29, 21), "next": "counter"},
	"counter": {"kind": PIKE, "cell": Vector2i(33, 29), "next": "ready"},
}
# IDs below belong to the second exercise only.
const FRONT := 0
const RIDER := 1
const TARGET := 2
const RIDER_KIND := 31
const BUY_CELL := Vector2i(32, 12)
const TIME_LIMITS := {
	"shield": 3.5, "archer": 3.5, "counter": 4.0, "ready": 3.0, "observe": 6.0, "review": 4.0,
	"upgrade": 3.5, "buy": 3.5,
}
const DRILL_TICKS := 10 * Model.HZ
const ANVIL_TICKS := 30 * Model.HZ
const ANVIL_ROUTES := ["直攻前排", "短绕切弓", "大绕切弓", "中绕切弓"]
var route := -1
var comparisons := {}


var game := Model.new(42, true)
var map_features = null
var stage := "shield"
var elapsed := 0.0
var rear_hit := false
var assisted := false
var demo := false
var pending_company_id := -1
const FLANK_TOLERANCE := 55.0

var flank_point := Vector2.ZERO
var behind_point := Vector2.ZERO
var coach_step := ""
var coach_orders := 0
var coach_since := 0

func _init() -> void:
	game.set_arena_offset(Vector2.ZERO)
	game.versus = true
	game.phase = "deploy"
	game.tiers = [2, 2]
	game.buy(1, BOW, Vector2i(1, 21))
	game.buy(1, ENEMY_RIDER, Vector2i(1, 32))

func use_map(features) -> void:
	map_features = features
	game.features = features

func basics() -> bool:
	return FORMATION.has(stage) or stage in ["ready", "observe", "review"]

func deployment_target() -> Dictionary:
	if stage == "buy": return {"kind": RIDER_KIND, "cell": BUY_CELL}
	return FORMATION.get(stage, {})

func recruit(kind: int) -> bool:
	var target := deployment_target()
	if target.is_empty() or kind != target.kind or pending_company_id >= 0:
		return false
	# Use a nearby valid cell distinct from the guided destination so the player
	# can practise moving the company after paying for it.
	var preferred: Vector2i = target.cell + Vector2i(0, 8 if target.cell.y < 25 else -8)
	var cell := game.nearest_deployment_cell(0, kind, preferred)
	if cell == target.cell or game.buy(0, kind, cell) != "":
		return false
	pending_company_id = game.armies[0].back().id
	return true

func _deploy_recruit(kind: int, cell: Vector2i) -> bool:
	if pending_company_id < 0:
		return game.buy(0, kind, cell) == ""
	return game.reposition(0, pending_company_id, cell) == ""

func place(kind: int, cell: Vector2i) -> bool:
	if not FORMATION.has(stage):
		return false
	var target: Dictionary = FORMATION[stage]
	if kind != target.kind or cell != target.cell or not _deploy_recruit(kind, cell):
		return false
	_enter(target.next)
	return true

func start_drill() -> bool:
	if stage != "ready" or not game.start():
		return false
	_enter("observe")
	return true

func start_flank() -> bool:
	if stage != "review":
		return false
	_prepare_flank()
	return true

func _prepare_flank() -> void:
	# Keep the first drill's army, budget and RNG out of this battle.
	game = Model.new(42, true)
	game.set_arena_offset(Vector2.ZERO)
	game.features = map_features
	game.set_meta("tutorial_rout_target", TARGET)
	rear_hit = false
	coach_step = ""
	# Both sides already have a plan, so no economy AI is needed. Soldiers
	# still seek and attack opponents normally, even without explicit orders.
	game.versus = true
	game.phase = "deploy"
	game.factions = [0, 1]
	game.tutorial_tier_settlement = true
	game.life = [1, 3]
	game.tiers[0] = 2
	# Keep the scripted flank stable across balance updates.
	game.unit(0).count = 32
	game.unit(0).files = 8
	game.footprints[0] = Vector2i(4, 8)
	game.unit(0).hp = 200
	game.unit(0).power = 16
	game.unit(7).power = 16
	game.unit(7).count = 36
	game.unit(7).files = 9
	game.unit(7).spacing = 15
	game.footprints[7] = Vector2i(4, 9)
	game.unit(31).count = 15
	game.unit(31).hp = 548
	game.unit(31).power = 102.86
	game.unit(31).files = 5
	game.unit(31).spacing = 20
	game.footprints[31] = Vector2i(4, 7)
	game.buy(0, 0, Vector2i(32, 24))
	# The drill leaves 10 gold after both required purchases, even if prices change.
	game.gold[0] = game.upgrade_cost(0) + game.price(0, RIDER_KIND) + 10
	_enter("upgrade")

func restart_charge() -> bool:
	if stage not in ["charge", "won", "lost"]:
		return false
	_prepare_flank()
	demo = false
	assisted = false
	return upgrade() and buy(BUY_CELL)

func seconds_left() -> float:
	return maxf(0.0, TIME_LIMITS.get(stage, 0.0) - elapsed)

func toggle_demo() -> void:
	demo = not demo
	if demo and stage != "observe":
		elapsed = 0.0

func _enter(next_stage: String) -> void:
	stage = next_stage
	elapsed = 0.0
	pending_company_id = -1

func upgrade() -> bool:
	if stage != "upgrade" or not game.upgrade(0):
		return false
	_enter("buy")
	return true

func buy(cell: Vector2i) -> bool:
	if stage != "buy" or cell != BUY_CELL or not _deploy_recruit(RIDER_KIND, cell):
		return false
	game.buy(1, 7, Vector2i(0, 25))
	game.start()
	flank_point = _waypoint(Vector2(game.fighter(TARGET).company.center.x + 160, game.fighter(RIDER).company.center.y))
	coach_step = "stamina"
	coach_orders = game.order_log.size()
	_enter("charge")
	return true

func _waypoint(point: Vector2) -> Vector2:
	var result: Vector2 = game.waypoint(RIDER_KIND, point)
	return game.features.constrain(result) if game.features else result

func settle() -> bool:
	if stage != "charge" or game.phase != "result":
		return false
	rear_hit = game.sim.events.any(func(event): return event[1] == RIDER and event[2] == "背冲")
	coach_step = ""
	_enter("won" if game.outcome == 0 else "lost")
	return true

func coach_target() -> Vector2:
	return behind_point if coach_step == "behind" else flank_point

func coach_order(action: String) -> bool:
	if stage != "charge":
		return false
	if coach_step == "flank" and action == "flank":
		return game.order(0, RIDER, flank_point)
	if coach_step == "behind" and action == "behind":
		return game.order(0, RIDER, behind_point)
	if coach_step == "lock" and action == "lock":
		var target = game.fighter(TARGET)
		if not target.is_empty():
			return game.order(0, RIDER, target.company.center, false, TARGET)
	return false

# Fixed-target guidance: non-empty return rejects the drop before spending stamina.
func coach_drop_error(unit_id: int, point: Vector2, enemy_id: int) -> String:
	if stage != "charge" or coach_step == "":
		return ""
	if unit_id != RIDER:
		return "这一步只需要操作金泉骑士"
	match coach_step:
		"flank", "behind":
			if enemy_id >= 0 or point.distance_to(coach_target()) > FLANK_TOLERANCE:
				return "把骑士拖到金色旗帜附近再松手"
		"lock":
			if enemy_id != TARGET:
				return "把骑士拖到敌军身上，出现准星锁定目标"
		"ride", "ride2", "strike":
			return "先让骑兵按指定指令行动，下一步再下令"
	return ""

# Advances coach_step from recorded orders and simulation positions. Returns true
# when the caller should pause the live loop for the next instruction.
func coach_observe(paused: bool) -> bool:
	if stage != "charge" or coach_step == "":
		return false
	coach_orders = mini(coach_orders, game.order_log.size())
	var flank_ok := false
	var behind_ok := false
	var lock_ok := false
	for i in range(coach_orders, game.order_log.size()):
		var entry: Array = game.order_log[i]
		if int(entry[1]) != 0 or int(entry[2]) != RIDER:
			continue
		if int(entry[6]) == TARGET:
			lock_ok = true
		elif int(entry[6]) < 0:
			var dest := Vector2(float(entry[3]), float(entry[4]))
			if dest.distance_to(flank_point) <= FLANK_TOLERANCE + 1.0:
				flank_ok = true
			if behind_point != Vector2.ZERO and dest.distance_to(behind_point) <= FLANK_TOLERANCE + 1.0:
				behind_ok = true
	if coach_step == "flank" and flank_ok:
		coach_orders = game.order_log.size()
		coach_step = "ride"
		coach_since = game.tick
		return false
	if coach_step == "ride" and not paused:
		var rider = game.fighter(RIDER).company
		var enemy = game.fighter(TARGET).company
		var rode: int = game.tick - coach_since
		if rider.center.distance_to(flank_point) < 70.0 or rode >= 14 * game.HZ or game.phase != "battle":
			var rear = -enemy.axis.normalized() if enemy.axis.length_squared() > 0.01 else Vector2.RIGHT
			behind_point = _waypoint(enemy.center + rear * 170.0)
			# The two golden rings must stay clear of each other and outside arrival rejection.
			for offset_angle in [0.35, -0.35, 0.7, -0.7]:
				if rider.center.distance_to(behind_point) > 45.0 and flank_point.distance_to(behind_point) > FLANK_TOLERANCE + 5.0:
					break
				behind_point = _waypoint(enemy.center + rear.rotated(offset_angle) * 170.0)
			coach_step = "behind"
			coach_orders = game.order_log.size()
			return true
	if coach_step == "behind" and behind_ok:
		coach_orders = game.order_log.size()
		coach_step = "ride2"
		coach_since = game.tick
		return false
	if coach_step == "ride2" and not paused:
		var rider = game.fighter(RIDER).company
		var rode: int = game.tick - coach_since
		if rider.center.distance_to(behind_point) < 50.0 or rode >= 10 * game.HZ or game.phase != "battle":
			coach_step = "lock"
			coach_orders = game.order_log.size()
			return true
	if coach_step == "lock" and lock_ok:
		coach_orders = game.order_log.size()
		coach_step = "strike"
	elif coach_step == "strike" and not paused:
		coach_step = ""
	return false

# Each observation starts with fresh ordinary companies. Never copy the coached
# rider stats, mission-only rout rule, the player's map or their saved armies.
func start_route(index: int) -> bool:
	if stage not in ["shield", "won", "compare"] or index < 0 or index >= ANVIL_ROUTES.size():
		return false
	# A fixed teaching example where a wider flank can meet the line. Outcomes
	# still come from the simulation, including any future balance changes.
	var trial := Model.new(1221)
	trial.phase = "deploy"
	trial.versus = true
	trial.tiers = [3, 3]
	trial.gold = [0, 0]
	for side in 2:
		var kinds := [GUARD if side == 0 else PIKE, BOW, ENEMY_RIDER]
		for kind in kinds:
			trial.gold[side] += trial.price(side, kind)
		for slot in kinds.size():
			var kind: int = kinds[slot]
			var cell: Vector2i = [Vector2i(21, 14), Vector2i(13, 14), Vector2i(16, 7)][slot]
			if side == 1:
				cell.x = trial.COLS - trial.footprints[kind].x - cell.x
			if trial.buy(side, kind, cell) != "":
				return false
	if not trial.start():
		return false
	var rider = trial.fighters[2]
	var front = trial.fighters[3]
	var bow = trial.fighters[4]
	if index in [1, 3]:
		var offset := Vector2(-80, -95) if index == 1 else Vector2(-55, -145)
		if not trial.order(0, rider.id, front.company.center + offset):
			return false
	if index == 2:
		# Keep the wide example late enough to demonstrate the expired front
		# line at the current march speeds, using the ordinary route system.
		if not trial.order(0, rider.id, front.company.center + Vector2(-100, -190)):
			return false
		if not trial.order(0, rider.id, bow.company.center + Vector2(100, -140), true):
			return false
	var goal = front if index == 0 else bow
	if not trial.order(0, rider.id, goal.company.center, true, goal.id):
		return false
	game = trial
	route = index
	_enter("anvil")
	return true

func _observe_route(delta: float) -> void:
	elapsed += delta
	var target := mini(ANVIL_TICKS, floori(elapsed * 2.0 * Model.HZ))
	while game.tick < target and game.phase == "battle":
		game.step()
	if game.tick < ANVIL_TICKS and game.phase == "battle":
		return
	var units = game.sim.timeline.units
	var active := -1
	for cut in game.sim.timeline.cuts:
		if cut.rider == 2 and cut.bow == 4:
			active = cut.active
	comparisons[route] = [units[5].front_hit, units[0].broken, units[2].cut, units[2].rear, active]
	_enter("compare")

func _timeout() -> void:
	match stage:
		"shield", "archer", "counter": place(FORMATION[stage].kind, FORMATION[stage].cell)
		"ready": start_drill()
		"observe": _enter("review")
		"review": start_flank()
		"upgrade": upgrade()
		"buy": buy(BUY_CELL)

func update(delta: float) -> void:
	if stage == "anvil":
		_observe_route(delta)
		return
	# The regular campaign loop owns the live charge, including input and speed.
	while delta > 0.0 and TIME_LIMITS.has(stage):
		var observing := stage == "observe"
		if not observing and not demo:
			elapsed += delta
			return
		var step := minf(delta, seconds_left())
		elapsed += step
		delta -= step
		if observing:
			var tick := floori(DRILL_TICKS * elapsed / TIME_LIMITS.observe)
			while game.tick < tick and game.phase == "battle":
				game.step()
		if seconds_left() > 0.0:
			return
		var before := stage
		_timeout()
		if stage == before:
			return
		if not observing:
			assisted = true
