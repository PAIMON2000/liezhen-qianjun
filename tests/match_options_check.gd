extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Options = preload("res://src/match_options.gd")
const Versus = preload("res://src/versus.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func _initialize() -> void:
	var result = preload("res://src/result_a.gd")
	var final := {"life":[8, 10], "wins":[5, 2], "round_no":7, "outcome":0, "opening_life":[8,13]}
	check(result.verdict(final, 0).contains("剩余生命") and result.round_summary(final, 0).contains("13 → 10"), "last-round win can still be a match loss")
	final.life = [8, 8]
	check(result.verdict(final, 0).contains("胜场多"), "equal life compares wins")
	final.wins = [3,3]
	check(result.verdict(final, 0).contains("均相同"), "true draw")
	final.life = [0, 1]
	check(result.verdict(final, 0).contains("我方生命归零"), "elimination")
	var local = Model.new(7008)
	Options.configure_ai(local, false)
	check(local.cfg.rounds == 15 and local.life == [10,10] and local.gold == [550,550], "AI classic")
	for turn in range(12, 15):
		local.round_no = turn
		check(local.next_income() == 600, "extended classic income")
	local.round_no = 15
	check(local.next_income() == 0 and local.choose_opening(0) and local.start(), "classic final round")
	local._finish()
	check(local.match_over and not local.advance(), "AI classic ends on round 15")
	var lineup = preload("res://src/war_room.gd").SHOWCASE
	for nation in local.cfg.factions.size():
		local.factions = [nation,nation]
		for tier in 3:
			var kind = lineup[nation][tier]
			check(kind in local.recruits(0) and local.unit(kind).tier == tier + 1, "showcase tier")
		for index in local.openings(0).size():
			var fast = Model.new(7008)
			Options.configure_ai(fast, true)
			fast.factions = [nation,nation]
			check(fast.cfg.rounds == 7 and fast.gold == [460,460] and fast.life == [5,5], "AI quick")
			fast.enable_policies()
			var quote: int = fast.ai_opening_cost(index)
			var original_gold: int = fast.gold[0]
			var preview = Options.new()
			check(preview.choose_ai_opening(fast, index) and preview.can_reselect(fast), "AI opening can be reselected")
			check(preview.can_recruit(fast,0), "quick first turn can reinforce every opening %d/%d" % [nation,index])
			if nation == 0 and index == 0:
				check(fast.gold[0] == 140 and preview.draft_tip(fast).contains("招募"), "quick Oak first turn teaches expansion")
			check(fast.gold[0] == original_gold - quote, "actual opening cost %d/%d" % [nation,index])
			check(preview.reselect(fast) and fast.gold[0] == original_gold and fast.next_id == 0 and fast.armies[0].is_empty(), "reselect restores starting gold and IDs")
			fast.enable_policies()
			check(fast.gold[0] == original_gold, "no duplicate faction income")
			check(fast.choose_opening(index) and fast.armies[0].size() == 3, "quick preset %d/%d" % [nation,index])
			check(fast._deploy_opening(1, index) and fast.armies[1].size() == 3, "mirrored quick preset %d/%d" % [nation, index])
			for side in 2:
				var cheapest: int = fast.recruits(side).filter(func(k): return fast.unlocked(side,k)).reduce(func(a,b): return a if fast.price(side,a) <= fast.price(side,b) else b)
				var before: int = fast.gold[side]
				var cost: int = fast.price(side,cheapest)
				var cell: Vector2i = fast.nearest_deployment_cell(side, cheapest, Vector2i.ZERO)
				check(fast.buy(side,cheapest,cell) == "" and fast.gold[side] == before - cost, "affordable, legal first recruit %d/%d side %d" % [nation,index,side])
				check(fast.sell(side,fast.armies[side].back().id) == "" and fast.gold[side] == before, "first recruit undo restores budget %d/%d side %d" % [nation,index,side])
			for side in 2:
				for i in fast.armies[side].size():
					var area: Rect2i = fast.company_rect(fast.armies[side][i])
					for j in range(i + 1, fast.armies[side].size()):
						check(not area.grow(fast.deployment_tile().x).intersects(fast.company_rect(fast.armies[side][j])), "opening gap %d/%d side %d" % [nation, index, side])
			for i in fast.armies[0].size():
				var own: Rect2i = fast.company_rect(fast.armies[0][i])
				var foe: Rect2i = fast.company_rect(fast.armies[1][i])
				check(foe == Rect2i(fast.COLS - own.end.x, own.position.y, own.size.x, own.size.y), "opening gap mirrors %d/%d" % [nation, index])
	var options = Options.new()
	for quick in [false, true]:
		var model = Model.new(7008)
		Options.configure(model, quick)
		var rounds = 7 if quick else 12
		var life = 5 if quick else 10
		check(model.cfg.rounds == rounds and model.life == [life, life], "public match rules")
		for seat in 2:
			var duel = Versus.new(seat, [0, 1], 7008, 1, quick)
			var draft = duel.draft()
			check(draft.cfg.rounds == rounds and draft.cfg.life == life and draft.life == [life, life], "both drafts agree")
			check(duel.battle.cfg.rounds == rounds and duel.battle.life == [life, life], "authoritative round limits")
			var opening_gold := 460 if quick else 550
			check(draft.cfg.initial_gold == opening_gold and draft.gold == [opening_gold,opening_gold] and duel.battle.gold == draft.gold, "network draft uses the selected economy")
		check(model.choose_opening(0), "take preset")
		options.begin_draft(model)
		check(not options.warning(model).is_empty(), "opening alone does not spend the remainder")
		check(model.buy(0, 0, Vector2i(2, model.DEPLOY_ROW_MARGIN)) == "", "extra unit")
		check(options.warning(model).is_empty(), "new unit suppresses prompt")
		check(model.sell(0, model.armies[0].back().id) == "", "undo recruit")
		check(not options.warning(model).is_empty(), "undo restores prompt")
		model.gold[0] = maxi(model.gold[0], model.upgrade_cost(0))
		check(model.upgrade(0) and options.warning(model).is_empty(), "upgrade suppresses prompt")
		model.phase = "result"
		check(model.advance(), "round two")
		options.begin_draft(model)
		check(not options.warning(model).is_empty(), "check each new round")
		model.gold[0] = 0
		check(options.warning(model).is_empty(), "no actionable spending")
		model.round_no = rounds
		model.phase = "deploy"
		check(model.start(), "simulate final round")
		model._finish()
		check(model.match_over and not model.advance(), "cannot advance past format limit")
	print("Match length and unspent budget failures ", failures)
	quit(int(failures > 0))
