extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Options = preload("res://src/match_options.gd")
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func draft(faction: String, fast := false, enemy := "gaul") -> Model:
	var game := Model.new(1221)
	var ids: Array = game.cfg.factions.map(func(f): return f.id)
	game.factions = [ids.find(faction), ids.find(enemy)]
	Options.configure(game, fast)
	game.enable_policies()
	game.phase = "deploy"
	return game

func next(game: Model, winner := -1) -> void:
	game.phase = "result"
	game.outcome = winner
	var before: Array = game.gold.duplicate()
	var payments := [game.next_income(0), game.next_income(1)]
	check(game.advance(), "advance")
	for side in 2:
		check(game.gold[side] == before[side] + payments[side], "income matches preview")

func grant(faction: String, fast := false, slot := 1) -> Model:
	var game := draft(faction, fast)
	game.round_no = game.policy_round()
	check(game.choose_policy(0, slot), faction + " grants once")
	check(not game.choose_policy(0, slot), faction + " cannot be reselected")
	return game

func income_checks() -> void:
	var plain := Model.new(17)
	plain.factions[0] = draft("pharaoh").factions[0]
	plain.round_no = 5
	plain.phase = "deploy"
	check(not plain.policy_due(0) and not plain.choose_policy(0, 1), "no opt-in")
	check(plain.gold[0] == 550 and plain.next_income() == 350, "no passive outside economy")
	for fast in [false, true]:
		var nil := draft("pharaoh", fast)
		nil.enable_policies()
		var initial := 460 if fast else 550
		var schedule: Array = nil.cfg.quick_round_income if fast else nil.cfg.round_income
		check(nil.gold == [initial + 15, initial], "Nile opening income applied once")
		check(nil.next_income() == int(schedule[0]) + 15, "Nile second income")
		var due := 3 if fast else 5
		check(nil.policy_round() == due and not nil.choose_policy(0, 0), "choice round")
		nil.round_no = due
		check(not nil.choose_policy(0, -1) and not nil.choose_policy(0, 3), "bad slot")
		check(not nil.can_upgrade(0) and nil.buy(0, 88, Vector2i.ZERO) != "", "choose before drafting")
		for item in [
			["zhendan", 20 if fast else 35, 20 if fast else 35],
			["sultanate", 100 if fast else 160, 0],
			["pharaoh", 75 if fast else 100, 0],
			["jade", 70 if fast else 100, 15 if fast else 20],
			["crowns", 25 if fast else 35, 25 if fast else 35],
			["coast", 25 if fast else 40, 25 if fast else 40],
			["holy_see", 25, 25], ["byzantium", 30, 30], ["peacock", 25, 25]
		]:
			var game := grant(item[0], fast)
			var passive := 15 if item[0] == "pharaoh" else 0
			check(game.gold[0] == initial + passive + item[1], item[0] + " initial reward")
			game.gold[0] = 0
			var base := int(schedule[due - 1])
			check(game.next_income() == base + passive + item[2], item[0] + " later reward")
			if item[0] == "pharaoh":
				game.round_no += 2
				check(game.next_income() == schedule[due + 1] + 15 + item[1], "Nile schedule")
			if item[0] == "holy_see":
				game.life[0] = ceili(game.cfg.life / 2.0)
				check(game.next_income() == base + 25, "at least half, including three of five")
				game.life[0] -= 1
				check(game.next_income() == base + 50, "below half")
			if item[0] == "byzantium":
				game.tiers[0] = 3
				check(game.next_income() == base + 45, "mint upgrades")
		for item in [["victoria", 32, 30 if fast else 42], ["fusang", 23, 40], ["peacock", 86, 50]]:
			var game := draft(item[0], fast)
			game.tiers[0] = 3
			game.gold[0] = 4000
			for i in 9:
				check(game.buy(0, item[1], Vector2i(i % 5 * 4, floori(i / 5.0) * 7)) == "", "recruit before policy")
			game.round_no = due
			var before: int = game.gold[0]
			check(game.choose_policy(0, 1) and game.gold[0] == before + item[2], item[0] + " capped tax")
	var pair := draft("zhendan", false, "tsardom")
	next(pair, 0)
	check(pair.gold == [830, 825], "win and loss passive")
	next(pair)
	check(pair.gold == [1100, 1095], "draw gives neither")
	var merchant := draft("sultanate")
	for bank in [49, 50, 99, 150, 251, 900]:
		merchant.gold[0] = bank
		check(merchant.next_income() == 250 + mini(25, (bank / 50) * 5), "interest step")
	var norse := grant("north_sea")
	norse.outcome = 0
	norse.fighters = [{"side":1, "company":{"alive":0}, "special":"shadow"}]
	check(norse.next_income() == 420, "special excluded from loot")
	for i in 7:
		norse.fighters.append({"side":1, "company":{"alive":0}})
	check(norse.next_income() == 450, "loot cap plus victory")
	norse.match_over = true
	check(norse.next_income() == 0 and not norse.advance(), "no postgame rewards")

func shop_checks() -> void:
	for faction in ["gaul", "rhine", "khanate"]:
		var preview := draft(faction)
		preview.round_no = preview.policy_round()
		preview.tiers[0] = 3
		var budget: int = preview.gold[0]
		var roster: Array = preview.armies.duplicate(true)
		var next_id: int = preview.next_id
		var predicted := {}
		for kind in preview.recruits(0):
			predicted[kind] = preview.Economy.price(preview, 0, kind, preview.Economy.ECONOMY)
		check(preview.policy[0] == -1 and preview.gold[0] == budget and preview.armies == roster and preview.next_id == next_id, faction + " card preview is read-only")
		check(preview.choose_policy(0, preview.Economy.ECONOMY), faction + " policy selected")
		for kind in predicted:
			check(preview.price(0, kind) == predicted[kind], faction + " selected price matches card preview")
	var rhine := draft("rhine")
	check(rhine.upgrade_cost(0) == 120 and rhine.upgrade(0) and rhine.upgrade_cost(0) == 270, "two upgrade discounts")
	var peacock := draft("peacock")
	check(peacock.price(0, 86) == 336 and peacock.price(0, 87) == 414, "tier three rounding")
	var horses := grant("khanate")
	check(horses.price(0, 58) == 72 and horses.price(0, 59) == 116 and horses.price(0, 61) == 135, "mounted discount")
	for item in [["gaul", 4, 31, 60], ["rhine", 10, 11, 45], ["crowns", 108, 109, 15]]:
		var game := grant(item[0], false, 2 if item[0] == "crowns" else 1)
		game.tiers[0] = 3
		var bank: int = game.gold[0]
		var first := int(game.unit(item[1]).cost)
		var second := int(game.unit(item[2]).cost)
		check(game.price(0, item[1]) == first - item[3], "discount preview")
		check(game.buy(0, item[1], Vector2i.ZERO) == "", "first discounted")
		check(game.price(0, item[2]) == second, "no second discount")
		if item[0] != "crowns":
			check(game.Economy.price(game, 0, item[2], game.Economy.ECONOMY) == second, "preview respects occupied first discount")
		check(game.buy(0, item[2], Vector2i(6, 0)) == "", "second purchase")
		check(game.sell_value(0, game.armies[0][0]) == first, "transfer preview")
		check(game.sell(0, 0) == "" and game.gold[0] == bank - second + item[3], "discount follows retained recruit")
		check(game.armies[0][0].paid == second - item[3], "updated actual price")
		check(game.sell(0, 1) == "" and game.gold[0] == bank, "undo conserves money")
		if item[0] != "crowns":
			check(game.Economy.price(game, 0, item[1], game.Economy.ECONOMY) == first - item[3], "preview respects restored discount after refund")
		check(game.buy(0, item[1], Vector2i.ZERO) == "", "reclaim only one offer")
		next(game)
		check(game.price(0, item[1]) == first - item[3], "reset discount")
		check(game.sell_value(0, game.armies[0][0]) == floori((first - item[3]) * 0.7), "old sale based on paid price")
	var coast := draft("coast")
	check(coast.buy(0, 112, Vector2i.ZERO) == "", "coast recruit")
	next(coast)
	check(coast.sell_value(0, coast.armies[0][0]) == 76 and coast.refund(112) == 76, "90% sale")
	var tsar := grant("tsardom")
	check(tsar.armies[0].size() == 1 and tsar.armies[0][0].paid == 0, "free militia")
	check(not tsar.auto_militia(0) and tsar.price(0, 48) == 85, "no duplicate")
	check(tsar.sell(0, 0) == "" and tsar.gold[0] == 550 and tsar.price(0, 48) == 0, "free unit undo")
	check(tsar.auto_militia(0), "replace free unit")
	next(tsar)
	check(tsar.armies[0].size() == 1 and tsar.sell_value(0, tsar.armies[0][0]) == 0, "not a cash source")
	next(tsar)
	check(tsar.armies[0].size() == 2, "alternate round award")

func site_checks() -> void:
	for faction in Model.new(5).cfg.factions:
		var game := grant(faction.id, false, 0)
		if game.site_limit(0):
			check(not game.placement_complete(0), "manual placement pending")
			check(not game.place_site(0, Vector2i(-1,0)) and not game.place_site(0, game.GRID), "reject bounds")
			check(game.auto_sites(0), faction.id + " auto sites")
			check(not game.place_site(0, Vector2i.ZERO), "no extra placement")
			check(game.remove_site(0, 0) and game.auto_sites(0), "refill one slot")
		check(game.placement_complete(0), faction.id + " placement done")
	var wall := draft("zhendan", false, "zhendan")
	wall.versus = true
	for side in 2:
		check(wall.buy(side, 15, Vector2i(8,3)) == "", "soldier under wall")
	wall.round_no = 5
	check(wall.choose_policy(0, 0) and wall.choose_policy(1, 2), "wall and tactics")
	check(wall.site_size(0) == Vector2i(2,3) and wall.site_limit(0) == 5, "five long wall segments")
	check(wall.place_site(0, Vector2i(8,3)) and not wall.place_site(0, Vector2i(9,4)), "overlay friendly, no overlap")
	check(not wall.start() and wall.auto_sites(0) and wall.start(), "all five required")
	check(wall.cp == [5,7] and not wall.remove_site(0, 0), "independent stamina cap and locked sites")
	var bot := draft("zhendan", true, "zhendan")
	check(bot.buy(0, 15, Vector2i.ZERO) == "" and bot.buy(1, 15, Vector2i.ZERO) == "", "bot fixture")
	bot.round_no = 3
	check(not bot.start() and bot.policy[1] == -1, "do not reveal AI before user choice")
	check(bot.choose_policy(0, 2) and bot.start() and bot.policy[1] != -1, "AI chooses on lock")
	check(bot.placement_complete(1) and bot.cp[0] == 7, "AI sites and player tactics")

func run() -> bool:
	income_checks()
	shop_checks()
	site_checks()
	print("Policy economy: ", checks, " checks, ", failures, " failures")
	return failures == 0

func _initialize() -> void:
	quit(0 if run() else 1)
