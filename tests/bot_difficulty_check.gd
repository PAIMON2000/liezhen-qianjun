extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Brain = preload("res://src/bot_brain.gd")
const Options = preload("res://src/match_options.gd")
const Storage = preload("res://src/local_record.gd")

var failures := 0

class Host:
	var game

func check(ok: bool, label: String) -> void:
	if ok:
		return
	push_error(label)
	failures += 1

func _initialize() -> void:
	check(Brain.DEFAULT_LEVEL == 3 and Brain.MAX_LEVEL == 7, "seven levels default to three")
	for level in range(1, 8):
		check(Brain.valid_level(level) and not Brain.valid_level(level + 7), "level bounds %d" % level)
		check(Brain.LEVEL_NAMES.size() == 8 and not Brain.LEVEL_DETAILS[level].is_empty(), "level copy %d" % level)
		if level == 1:
			continue
		var previous := Brain.profile(level - 1)
		var current := Brain.profile(level)
		check(current.observation >= previous.observation, "observation improves at %d" % level)
		check(current.noise <= previous.noise and current.counter >= previous.counter, "recruitment improves at %d" % level)
		check(current.seconds < previous.seconds and current.orders >= previous.orders, "command response improves at %d" % level)
		var game := Model.new(7000)
		Options.configure_ai(game, false, level)
		check(game.ai_difficulty == level and game.gold == [550, 550] and game.life == [10, 10], "fair classic setup %d" % level)
		game.factions = [0, 0]
		var stats := JSON.stringify(game.cfg.units)
		check(game.choose_opening(0) and game.start(), "battle starts at level %d" % level)
		check(game.gold[1] >= 0 and game.life == [10, 10], "no resource or life bonus at %d" % level)
		check(JSON.stringify(game.cfg.units) == stats, "unit stats unchanged at %d" % level)
		check(game.armies[1].all(func(c): return c.kind in game.recruits(1)), "legal recruitment at %d" % level)
		Options.configure_ai(game, true, level)
		check(game.ai_difficulty == level and game.gold == [460, 460] and game.life == [5, 5], "difficulty survives quick setup %d" % level)
	var swift := Model.new(99, true)
	Options.configure_ai(swift, true)
	swift.phase = "deploy"
	swift.tiers[1] = 2
	swift.round_no = 3
	swift.gold[1] = 1500
	for _i in 6:
		var cell := swift.nearest_deployment_cell(1, 0, Vector2i.ZERO)
		check(swift.buy(1, 0, cell) == "", "quick bot mobilization fixture")
	Brain.recruit(swift)
	check(swift.tiers[1] == 3, "healthy quick bot may mobilize elites with five maximum life")

	var observed := Model.new(18)
	for i in 20:
		observed.previous_player.append({"kind": 4})
	var low: Dictionary = Brain._observed_enemy(observed, Brain.profile(1).observation)
	var full: Dictionary = Brain._observed_enemy(observed, Brain.profile(3).observation)
	check(low.get("rider", 0) < full.get("rider", 0) and full.rider == 20, "low levels can miss revealed intelligence")

	var low_command = command_fixture(3)
	low_command._bot_command()
	check(low_command.order_log.is_empty(), "baseline infantry waits for automatic engagement")
	var high_command = command_fixture(4)
	high_command._bot_command()
	check(high_command.order_log.size() == 1 and high_command.order_log[0][1] == 1, "higher levels actively direct infantry")

	var path := "user://test_bot_difficulty_%d.json" % OS.get_process_id()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var options := Options.new()
	options.setup(true, path)
	check(options.difficulty == 3, "missing preference defaults to level three")
	var host := Host.new()
	host.game = Model.new(4)
	options.choose_difficulty(host, 7)
	check(options.difficulty == 7 and host.game.ai_difficulty == 7, "selection applies to the current game")
	var restored := Options.new()
	restored.setup(true, path)
	check(restored.difficulty == 7, "difficulty preference persists")
	Storage.new(path).write_data({"difficulty": 99})
	var fallback := Options.new()
	fallback.setup(true, path)
	check(fallback.difficulty == 3, "invalid preference safely returns to default")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var tsardom: int = observed.cfg.factions.find_custom(func(f): return f.id == "tsardom")
	var musket_game := Model.new(91)
	musket_game.factions = [0, tsardom]
	musket_game.phase = "deploy"
	musket_game.tiers = [3, 3]
	musket_game.gold[1] = 1000
	var musket: int = musket_game.recruits(1).filter(func(k): return musket_game.unit(k).id == "streltsy")[0]
	check(Brain._place(musket_game, musket, 0.0, 7), "place line infantry")
	var line: Dictionary = musket_game.armies[1].back()
	check(int(line.get("rot", 0)) == 1 and musket_game.company_size(line) == Vector2i(5, 2), "streltsy deploy as horizontal firing lines")

	var gaul: int = observed.cfg.factions.find_custom(func(f): return f.id == "gaul")
	var flank_game := Model.new(92)
	flank_game.factions = [gaul, gaul]
	flank_game.ai_difficulty = 7
	flank_game.phase = "deploy"
	flank_game.tiers = [3, 3]
	flank_game.versus = true
	flank_game.gold = [1000, 1000]
	var shock: int = flank_game.recruits(0).filter(func(k): return flank_game.unit(k).id == "paladin")[0]
	check(flank_game.buy(0, shock, Vector2i(20, 14)) == "", "place shock cavalry")
	check(flank_game.buy(1, 3, Vector2i(2, 14)) == "", "place enemy back line")
	check(flank_game.start(), "start flanking fixture")
	Brain.command(flank_game, 0)
	check(flank_game.order_log.size() == 1 and flank_game.order_log[0][6] == -1 \
		and flank_game.order_log[0][3] > flank_game.fighters.back().company.center.x, "shock cavalry first moves behind the ranged target: %s" % [flank_game.order_log])
	var volley := Model.new(7341)
	volley.phase = "deploy"
	volley.versus = true
	volley.ai_difficulty = 7
	volley.tiers = [3, 3]
	volley.gold = [5000, 5000]
	for side in 2:
		for row in [1, 7, 13]:
			check(volley.buy(side, 5, Vector2i(1, row + volley.DEPLOY_ROW_MARGIN)) == "", "deploy crossbow for multi-order AI")
	check(volley.start(), "multi-order AI fixture")
	Brain.command(volley, 1)
	check(volley.cp[1] == 2 and volley.sim.army.slice(3).all(func(c): return c.focus >= 0), "three distinct crossbows receive orders in one decision")
	for step in 2 * volley.HZ: volley.step()
	Brain.command(volley, 1)
	check(volley.cp[1] == 2, "unchanged focus does not drain stamina")
	mirage_targets()
	print("Bot difficulty failures ", failures)
	quit(int(failures > 0))

func command_fixture(level: int):
	var game := Model.new(1221)
	game.factions = [0, 0]
	game.ai_difficulty = level
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.versus = true
	check(game.buy(0, 3, Vector2i(20, 14)) == "", "place player archer")
	check(game.buy(1, 0, Vector2i(2, 14)) == "", "place bot infantry")
	check(game.start(), "start command fixture")
	game.versus = false
	return game

const Economy = preload("res://src/policy_economy.gd")

func mirage_targets() -> void:
	# Three different donors. The mirages have the same visible role and,
	# for this comparison, the same position and no losses or existing locks.
	for side in 2:
		for actor in [2, 3, 4, 5, 6]:
			var game := Model.new(8962)
			game.versus = true
			game.phase = "deploy"
			game.round_no = 5
			game.tiers = [3, 3]
			game.gold = [3000, 3000]
			game.factions[side] = game.cfg.factions.find_custom(func(f): return f.id == "gaul")
			game.factions[1 - side] = game.cfg.factions.find_custom(func(f): return f.id == "sultanate")
			game.enable_policies()
			check(game.choose_policy(side, Economy.ECONOMY) and game.choose_policy(1 - side, Economy.WONDER), "mirage policy")
			check(game.buy(side, actor, Vector2i(4, 12)) == "", "mirage attacker")
			var row := 3
			for kind in [64, 67, 71]:
				check(game.buy(1 - side, kind, Vector2i(4, row)) == "", "mirage donor")
				row += 8
			if not game.start():
				check(false, "mirage battle starts")
				return
			var attacker: Dictionary = game.fighters.filter(func(f): return f.side == side)[0]
			var lures := game.fighters.filter(func(f): return f.get("special", "") == "mirage")
			check(lures.size() == 3, "three lures")
			for i in lures.size():
				var lure = lures[i]
				var source: Dictionary = game.unit(lure.kind)
				var profile: Dictionary = game.cfg.special_units.mirage.get("source_overrides", {}).get(source.id,{})
				var expected_hp: float = source.hp * profile.get("scale", {}).get("hp",game.cfg.special_units.mirage.scale.hp)
				check(lure.kind == [64, 67, 71][i] and is_equal_approx(lure.company.max_hp, expected_hp) and lure.company.power == 0, "each lure scales donor health without attack")
			var direction := Vector2.RIGHT if side == 0 else Vector2.LEFT
			var distance := 650.0
			var base := 0.45 - distance / 2200.0
			var scores := []
			for target in game.fighters:
				if target.side == side: continue
				target.company.center = attacker.company.center + direction * distance
				var score := Brain._target_score(game, attacker, target, 7, side)
				if target.get("special", "") == "mirage":
					var expected := base + (0.25 if actor == 3 else 0.0)
					if actor == 6 and target.company.alive >= 6: expected += 0.4
					scores.append(score)
					check(is_equal_approx(score, expected), "decoy uses visible threat %d %d" % [actor, target.kind])
				else:
					var expected: float = base + game.unit(target.kind).cost / 1400.0
					if actor == 2 and target.kind == 67: expected += 0.85
					if actor == 3 and target.kind != 64: expected += 0.25
					if actor == 4 and target.kind == 71: expected += 1.2
					if actor == 5 and target.kind == 64: expected += 0.65
					if actor == 6 and target.company.alive >= 6: expected += 0.4
					if actor == 6 and target.kind == 71: expected += 1.0
					check(is_equal_approx(score, expected), "ordinary target unchanged %d %d" % [actor, target.kind])
					target.company.concealed = true
			print("mirage ", side, " attacker ", actor, " scores ", scores)
			var cp: int = game.cp[side]
			check(Brain._command_one(game, 7, side, {}), "visible decoy attracts a command")
			check(game.cp[side] == cp - 1 and game.order_log.back()[6] == lures[0].id, "decoy tie uses first visible target")
			for lure in lures: lure.company.concealed = true
			attacker.company.orders.clear()
			attacker.company.focus = -1
			check(not Brain._command_one(game, 7, side, {}) and game.cp[side] == cp - 1, "no command through concealment")
