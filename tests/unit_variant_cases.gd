extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const Rules = preload("res://src/campaign_battle_rules.gd")
const Combat = preload("res://src/campaign_combat.gd")
const Economy = preload("res://src/policy_economy.gd")
const Book = preload("res://src/unit_book.gd")

static func run(suite) -> void:
	var game = Model.new(8962)
	var book = Book.new()
	book._load_rosters(game)
	suite.check(book.stats(game, 96, 0)[9] == 40 and book.stats(game, 96, 1)[9] == 40, "jade organization independent of comparison slot")
	suite.check(book.stats(game, 97)[9] == 88, "jade brace overrides the faction baseline")
	for k in game.cfg.units.size():
		var donor: Dictionary = game.unit(k)
		var text := " ".join(book.skills(donor))
		suite.check(not text.contains("{") and not text.contains("}"), donor.id + " skill values resolved")
		if donor.get("brace", false):
			suite.check(text.contains(book.number(donor.power * Combat.COUNTER_MULTIPLIER) + " 点"), donor.id + " counter reflects damage")
		if k in [69, 93]:
			suite.check(text.contains(book.number(donor.power)), donor.id + " moving shot power")
	game.enable_policies()
	for nation in game.cfg.factions.size():
		game.factions[0] = nation
		var faction: String = game.faction_id(0)
		if faction == "crowns":
			game.policy[0] = Economy.TACTICS
			for k in game.recruits(0):
				var stats := Rules.new(game, [{"kind":k, "side":0}]).stats(0)
				var scale := 0.8 if k in [107, 109, 111] else 1.0
				suite.check(is_equal_approx(stats.interval, game.unit(k).period * scale), stats.id + " firearm policy excludes crossbows")
		if not Book.SPECIAL_BY_FACTION.has(faction): continue
		game.policy[0] = Economy.WONDER
		var special: String = Book.SPECIAL_BY_FACTION[faction]
		var preview: Dictionary = book.extra_by_key["book_special_" + special].stats
		var entry := {"side":0, "kind":preview.base_kind, "special":special}
		var actual := Rules.new(game, [entry]).stats(0)
		for field in ["name", "count", "hp", "power", "reach", "ammo", "type", "trample", "brace"]:
			suite.check(preview.get(field) == actual.get(field), special + " preview matches battle " + field)
		suite.check(not " ".join(book.skills(preview)).contains("{"), special + " special values resolved")
		if special not in ["mirage", "shadow"]: continue
		for k in game.recruits(0):
			var source: Dictionary = game.unit(k).duplicate(true)
			entry.kind = k
			var copy := Rules.new(game, [entry]).stats(0)
			suite.check(source == game.unit(k), source.id + " donor stays intact")
			if special == "shadow":
				for field in ["type", "iaido", "spin", "fury", "stealth", "cleave", "brace", "never_rout", "ammo", "straight", "cavalry_role"]:
					suite.check(source.get(field) == copy.get(field), source.id + " shadow retains " + field)
			else:
				suite.check(copy.type == "blade" and copy.power == 0 and copy.ammo == 0 and copy.never_rout, source.id + " inert decoy")
				suite.check(not copy.brace and not copy.skirmish and copy.shield == 0 and copy.arrow_shield == 0, source.id + " decoy has no defenses")
				for field in ["cavalry_role", "arrow_area", "splash", "burst", "ranged_evasion"]:
					suite.check(not copy.has(field), source.id + " decoy clears " + field)
	_probe_mirage(suite)

static func _probe_mirage(suite) -> void:
	var game = Model.new(8962)
	game.versus = true
	game.phase = "deploy"
	game.round_no = 5
	game.tiers = [3, 3]
	game.gold = [3000, 3000]
	for nation in game.cfg.factions.size():
		if 67 in game.cfg.factions[nation].recruits: game.factions[0] = nation
		if 3 in game.cfg.factions[nation].recruits: game.factions[1] = nation
	game.enable_policies()
	suite.check(game.choose_policy(0, Economy.WONDER) and game.choose_policy(1, Economy.ECONOMY), "decoy fixture policies")
	for side in 2:
		var kind := 67 if side == 0 else 3
		var x: int = 20 if side == 0 else game.COLS - game.footprints[kind].x - 20
		suite.check(game.buy(side, kind, Vector2i(x, 6 + game.DEPLOY_ROW_MARGIN)) == "", "decoy fixture deployment")
	if not game.start():
		suite.check(false, "decoy fixture starts")
		return
	var sim = game.sim
	var decoy = game.fighter(Rules.SPECIAL_ID).company
	suite.check(sim.army[0].ranged_evasion > 0 and decoy.ranged_evasion == 0, "only real camel riders evade arrows")
	var shot = Combat.Shot.new()
	shot.unit = sim.split
	suite.check(sim._impact(shot, decoy.men[0], 100), "decoy receives a direct impact")
	sim._resolve()
	suite.check(decoy.alive == 0 and sim.army[0].alive > 0, "one impact removes the decoy only")
