extends SceneTree

# Headless competitive battles. Only the two recruitment planners see the
# one-sided campaign AI. The actual simulation always runs in versus mode.
const Model = preload("res://src/campaign_model.gd")
const Terrain = preload("res://src/field_features.gd")
const BotBrain = preload("res://src/bot_brain.gd")
const Names = preload("res://src/pixel_units.gd").NAMES

class Planner extends Model:
	var pick: int

	func openings(side: int) -> Array:
		# Keep the production bot's spending decisions after the scheduled pick.
		return [super.openings(side)[pick]]

	func recruit(game, side: int) -> bool:
		round_no = game.round_no
		phase = "deploy"
		life[1] = game.life[side]
		gold[1] = game.gold[side]
		# Never reveal the other side's purchases for this round.
		previous_player = game.armies[1-side].filter(func(c): return c.round < round_no)
		_bot_recruit()
		while game.tiers[side] < tiers[1]:
			if not game.upgrade(side): return false
		for c in armies[1]:
			if c.round != round_no: continue
			var rot := int(c.get("rot", 0))
			var density := int(c.get("density", 0))
			var cell = c.cell
			if side == 0: cell.x = COLS - game.footprint_of(c.kind, rot, density).x - cell.x
			if game.buy(side,c.kind,cell,rot,density) != "": return false
		return not armies[1].is_empty() and game.gold[side] == gold[1]

func metadata() -> Dictionary:
	var g = Model.new(0)
	var factions = []
	for i in g.cfg.factions.size():
		var f = g.cfg.factions[i]
		var label = f.get("name", Names[i] if i < Names.size() else f.id)
		factions.append({"id":f.id, "name":label, "openings":f.openings.map(func(o): return o.name)})
	return {"engine":Engine.get_version_info().string, "factions":factions, "maps":Terrain.MAP_NAMES,
		"hz":g.HZ, "limit":g.LIMIT, "stalemateTicks":Model.Battle.STALEMATE_SECONDS * g.HZ,
		"maxRounds":int(g.cfg.rounds)}

func play(spec: Dictionary, full: bool, commanded: bool = false) -> Dictionary:
	var g = Model.new(int(spec.seed))
	g.factions = [int(spec.left),int(spec.right)]
	g.versus = true
	g.phase = "deploy"
	if spec.map > 0: g.features = Terrain.new(int(spec.map))
	var picks = [int(spec.lo),int(spec.ro)]
	var planners = []
	for side in 2:
		if full:
			# Independent RNGs follow factions when they switch seats.
			var bot = Planner.new(int(spec.seed) + 1009 * (g.factions[side]+1))
			bot.factions[1] = g.factions[side]
			bot.pick = picks[side]
			planners.append(bot)
		elif not g._deploy_opening(side,picks[side]):
			return {}
	var rounds = []
	while true:
		for side in planners.size():
			if not planners[side].recruit(g,side): return {}
		if not g.start(): return {}
		g.ai_difficulty = BotBrain.MAX_LEVEL
		for step_index in g.LIMIT:
			if commanded and g.tick % BotBrain.command_interval(BotBrain.MAX_LEVEL, g.HZ) == 0:
				for side in 2:
					BotBrain.command(g, side)
			g.step()
			if g.phase == "result": break
		if g.phase != "result" or g.tick <= 0: return {}
		var sim = g.sim
		var orders := [0, 0]
		for entry in g.order_log:
			orders[int(entry[1])] += 1
		rounds.append({"winner":g.outcome, "tick":g.tick, "timeout":sim.result == sim.STALEMATE,
			"noAttack":sim.army.all(func(c): return c.first < 0), "battleSeed":sim.seed_value,
			"alive":sim.counts.duplicate(), "life":g.life.duplicate(), "gold":g.gold.duplicate(),
			"tiers":g.tiers.duplicate(), "orders":orders,
			"units":g.armies.map(func(a): return a.map(func(c): return c.kind))})
		if not full or g.match_over: break
		if not g.advance() or g.round_no > g.cfg.rounds: return {}
	var result = spec.duplicate()
	result.winner = g.match_winner if full else g.outcome
	result.rounds = rounds
	return result

func _initialize():
	# Any script error which aborts run() also yields a failing process.
	var ok = run()
	quit(0 if ok else 1)

func run() -> bool:
	var args = OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "meta":
		print("BALANCE ", JSON.stringify(metadata()))
		return true
	if args.size() != 1: return false
	var batch = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not batch is Dictionary or batch.get("mode") not in ["opening","skirmish","match","tactics"]: return false
	for spec in batch.games:
		var result = play(spec,batch.mode in ["match","tactics"],batch.mode in ["skirmish","tactics"])
		if result == null or result.is_empty():
			push_error("Balance simulation failed: " + JSON.stringify(spec))
			return false
		print("BALANCE ", JSON.stringify(result))
	return true
