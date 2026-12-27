extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Options = preload("res://src/match_options.gd")
const Brain = preload("res://src/bot_brain.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func cheapest(model, tier: int) -> int:
	var found := -1
	for kind in model.recruits(0):
		if int(model.unit(kind).tier) != tier: continue
		if found < 0 or model.price(0, kind) < model.price(0, found): found = kind
	return found

func recruit_one(model, target_tier: int) -> int:
	var candidates: Array = model.recruits(0).filter(func(k): return model.unlocked(0, k) and int(model.unit(k).tier) == target_tier and model.price(0, k) <= model.gold[0])
	# Alternate affordable roles of the same tier, preferring fewer duplicates, then price.
	candidates.sort_custom(func(a,b):
		var a_count: int = model.armies[0].filter(func(c): return c.kind == a).size()
		var b_count: int = model.armies[0].filter(func(c): return c.kind == b).size()
		return a_count < b_count if a_count != b_count else model.price(0,a) < model.price(0,b))
	for kind in candidates:
		var cell: Vector2i = model.nearest_deployment_cell(0, kind, Vector2i(model.COLS - 12, model.ROWS / 2))
		if cell.x < 0: continue
		var quoted: int = model.price(0, kind)
		var before: int = model.gold[0]
		if model.buy(0, kind, cell) == "":
			check(model.gold[0] == before - quoted, "recruit quote matches actual charge")
			return kind
	return -1

func army_tiers(model, side: int) -> Array:
	var counts := [0,0,0]
	for company in model.armies[side]: counts[int(model.unit(company.kind).tier) - 1] += 1
	return counts

func play(quick: bool, controlled: bool, default_opponent: bool, seed_value: int) -> Dictionary:
	var mode := ("quick_default" if default_opponent else "quick") if quick else "classic"
	var model := Model.new(seed_value, true)
	Options.configure_ai(model, quick, 3)
	var opponent: int = model.cfg.factions.find_custom(func(f): return f.id == "khanate") if default_opponent else 0
	model.factions = [0,opponent] if quick else [0,1]
	model.enable_policies()
	var expected_rounds: int = model.cfg.rounds
	if controlled: model.life = [expected_rounds + 1,expected_rounds + 1]
	var opening_before: int = model.gold[0]
	var quote: int = model.ai_opening_cost(0)
	check(Options.new().choose_ai_opening(model, 0), "actual opening succeeds")
	check(model.gold[0] == opening_before - quote and model.armies[0].size() == 3, "opening charge and roster match quote")
	var opening_min: int = model.price(0, cheapest(model, 1))
	print("ECON ", JSON.stringify({"type":"opening", "mode":mode, "controlled":controlled, "seed":seed_value, "gold_before":opening_before, "cost":quote, "gold_after":model.gold[0], "minimum":opening_min, "rounds":expected_rounds, "life":model.life}))
	var rounds := 0
	var total_steps := 0
	var unsettled_steps := 0
	var first_recruit := false
	var first_tier2 := 0
	var first_elite := 0
	var first_tier3 := 0
	var policy_round := 0
	var simulation_start := Time.get_ticks_msec()
	while rounds < expected_rounds:
		check(model.round_no == rounds + 1 and model.phase == "deploy", "numbered deployment")
		var turn: int = model.round_no
		var policy_grant := 0
		var turn_start: int = model.gold[0]
		if model.policy_due(0):
			check(model.choose_policy(0, 1), "choose national economy policy")
			policy_grant = model.gold[0] - turn_start
			check(model.policy[0] == 1 and not model.policy_due(0) and not model.choose_policy(0, 2), "national policy locked and cannot reselect")
			policy_round = turn
		if not model.placement_complete(0): check(model.auto_sites(0), "legal policy sites")
		var pre_spend: int = model.gold[0]
		var upgrade_spend := 0
		var added: Array = []
		var recruitment_spend := 0
		# Expand on turn one. Thereafter study unlocking and immediately buying a unit.
		# Save for a high-tier purchase only after establishing a six-company force.
		var target_tier: int = model.tiers[0] + 1
		var desire_upgrade: bool = turn >= 2 and target_tier == 2 and model.armies[0].size() >= 3
		desire_upgrade = desire_upgrade or (turn >= 4 and target_tier == 3 and model.armies[0].size() >= 6)
		var saving := false
		if desire_upgrade:
			var target_kind := cheapest(model, target_tier)
			if target_kind >= 0 and model.can_upgrade(0) and model.gold[0] >= model.upgrade_cost(0) + model.price(0, target_kind):
				upgrade_spend = model.upgrade_cost(0)
				check(model.upgrade(0) and model.gold[0] == pre_spend - upgrade_spend, "upgrade and charge")
				if model.tiers[0] == 2: first_tier2 = turn
				if model.tiers[0] == 3: first_tier3 = turn
			else:
				saving = turn < expected_rounds
		var attempts := 0
		while not saving and model.armies[0].size() < model.company_limit(0) and attempts < model.company_limit(0):
			attempts += 1
			var before: int = model.gold[0]
			var kind := recruit_one(model, int(model.tiers[0]))
			# Only the final purchase window can use leftover funds at lower tiers.
			if kind < 0 and turn == expected_rounds:
				for tier in range(int(model.tiers[0]) - 1, 0, -1):
					kind = recruit_one(model, tier)
					if kind >= 0: break
			if kind < 0: break
			var paid: int = before - model.gold[0]
			recruitment_spend += paid
			added.append({"kind":kind,"tier":model.unit(kind).tier,"paid":paid})
			if turn == 1: first_recruit = true
			if int(model.unit(kind).tier) == 3 and first_elite == 0: first_elite = turn
		check(model.gold[0] == pre_spend - upgrade_spend - recruitment_spend and model.gold[0] >= 0, "deployment ledger balances")
		var life_before: Array = model.life.duplicate()
		var player_gold: int = model.gold[0]
		if not model.start():
			check(false, "real battle starts")
			break
		var steps := 0
		while model.phase == "battle" and steps < model.LIMIT:
			if steps % (8 * model.HZ) == 0: Brain.command(model, 0)
			model.step()
			steps += 1
		if model.phase != "result":
			unsettled_steps = steps
			print("ECON_UNSETTLED ", JSON.stringify({"mode":mode,"seed":seed_value,"controlled":controlled,"round":turn,"steps":steps,"seconds":float(steps)/model.HZ,"phase":model.phase}))
			check(false, "real battle settles within sanity bound")
			break
		rounds += 1
		total_steps += steps
		check(model.gold[0] == player_gold and model.gold[1] >= 0, "settlement does not spend funds")
		if model.outcome >= 0:
			check(model.life[model.outcome] == life_before[model.outcome] and model.life[1-model.outcome] == life_before[1-model.outcome]-1, "winner deducts exactly one opposing life")
		else: check(model.life == life_before, "draw preserves life")
		var payouts := [model.next_income(0),model.next_income(1)]
		print("ECON ", JSON.stringify({"type":"round", "mode":mode, "controlled":controlled, "round":turn,"turn_gold":turn_start,"policy_grant":policy_grant,"policy":model.policy.duplicate(),"upgrades":upgrade_spend,"saving":saving,"added":added,"recruit_spend":recruitment_spend,"gold":model.gold.duplicate(),"tiers":model.tiers.duplicate(),"army_tiers":[army_tiers(model,0),army_tiers(model,1)],"life_before":life_before,"life_after":model.life.duplicate(),"winner":model.outcome,"next_income":payouts,"seconds":float(steps)/model.HZ,"wins":model.wins.duplicate()}))
		if model.match_over:
			check(not model.advance() and payouts == [0,0], "final round gives no income")
			break
		var prior: Array = model.gold.duplicate()
		check(model.advance() and model.gold == [prior[0]+payouts[0],prior[1]+payouts[1]], "advance matches preview income")
	var summary := {"type":"summary","mode":mode,"controlled":controlled,"rounds":rounds,"expected_rounds":expected_rounds,"new_first_round":first_recruit,"first_tier2":first_tier2,"first_tier3":first_tier3,"first_elite":first_elite,"policy_round":policy_round,"finished":model.match_over,"life":model.life,"wins":model.wins,"gold":model.gold,"army_tiers":[army_tiers(model,0),army_tiers(model,1)],"sim_seconds":float(total_steps)/model.HZ,"unsettled_seconds":float(unsettled_steps)/model.HZ,"wall_ms":Time.get_ticks_msec()-simulation_start}
	print("ECON ", JSON.stringify(summary))
	check(model.match_over and rounds > 0, "natural or controlled match finished")
	if controlled: check(rounds == expected_rounds, "full controlled sample without skipped rounds")
	return summary

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var quick := "quick" in args
	var baseline := "baseline" in args
	var default_opponent := "default-opponent" in args
	var seed_value := 1221 if quick else 2884
	for arg in args:
		if arg.begins_with("seed="): seed_value = int(arg.trim_prefix("seed="))
	var natural := play(quick, false, default_opponent, seed_value)
	var full := natural
	if natural.finished and int(natural.rounds) < int(natural.expected_rounds): full = play(quick, true, default_opponent, seed_value)
	check(full.rounds == full.expected_rounds, "full mode round coverage")
	if not baseline:
		check(full.new_first_round, "first round actual recruit")
		check(full.first_tier2 > 0 and full.first_elite > 0, "both upgrade and elite purchase covered")
		check(full.policy_round == (3 if quick else 5), "policy selected at actual unlock round")
	print("Economy playthrough failures ",failures)
	quit(int(failures > 0))
