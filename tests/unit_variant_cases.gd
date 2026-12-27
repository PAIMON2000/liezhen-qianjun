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
	var friendly_rule: Array = []
	for row in book.rule_rows(game):
		if row[0] == "友方伤害": friendly_rule = row
	suite.check(is_equal_approx(Combat.FRIENDLY_DAMAGE_SCALE, 0.5) and " ".join(friendly_rule).contains("结算伤害减半（50%）"), "codex shared rule describes half friendly damage")
	suite.check(" ".join(friendly_rule).contains("火炮穿过友军无伤，爆点半径 %s 内友伤全额" % book.number(Combat.CANNON_IMPACT_RADIUS)), "codex shared rule describes cannon exception")
	for k in game.cfg.units.size():
		var donor: Dictionary = game.unit(k)
		var lines: Array = book.skills(donor)
		var text := " ".join(lines)
		var archetype: String = donor.get("type", donor.id)
		if archetype == "cannon":
			suite.check(lines[0].contains("落点全额友伤") and lines[1].contains("穿过友军无伤") and lines[3].contains("爆点半径 %s 内敌我全额伤害" % book.number(Combat.CANNON_IMPACT_RADIUS)), donor.id + " visible cannon friendly fire rule")
		elif archetype in ["archer", "crossbow", "burgher", "musket", "reiter", "catapult", "thrower"]:
			suite.check(lines[0].contains("友伤减半"), donor.id + " visible half friendly damage rule")
		else:
			suite.check(not lines[0].contains("友伤"), donor.id + " melee has no projectile friendly fire label")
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
			var codex_copy := source.duplicate(true)
			codex_copy.special = special
			Rules.apply_special(game.cfg, codex_copy, special)
			var description := " ".join(book.skills(codex_copy))
			var profile: Dictionary = game.cfg.special_units[special].get("source_overrides", {}).get(source.id, {})
			suite.check(description.contains(book.pct(copy.hp / source.hp)), source.id + " codex shows actual inherited health")
			if special == "shadow":
				suite.check(description.contains(book.pct(copy.power / source.power)), source.id + " codex shows actual inherited attack")
				for field in ["type", "iaido", "spin", "fury", "stealth", "cleave", "brace", "never_rout", "ammo", "straight", "cavalry_role"]:
					suite.check(source.get(field) == copy.get(field), source.id + " shadow retains " + field)
			else:
				suite.check(description.contains(str(int(profile.get("duration_seconds", game.cfg.special_units.mirage.duration_seconds))) + " 秒"), source.id + " codex shows actual mirage duration")
				suite.check(description.contains(book.pct(profile.get("cover", 0.0))), source.id + " codex shows actual damage sharing")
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
		suite.check(game.buy(side, kind, Vector2i(x, 6 + game.DEPLOY_ROW_MARGIN), 0, 1 if side == 0 else 0) == "", "decoy fixture deployment")
	if not game.start():
		suite.check(false, "decoy fixture starts")
		return
	var sim = game.sim
	var decoy = game.fighter(Rules.SPECIAL_ID).company
	suite.check(sim.army[0].ranged_evasion > 0 and decoy.ranged_evasion == 0, "only real camel riders evade arrows")
	var multiplier: float = game.cfg.special_units.mirage.source_overrides[game.unit(67).id].scale.hp
	suite.check(is_equal_approx(decoy.max_hp, game.unit(67).hp * 0.8 * multiplier) and is_equal_approx(decoy.max_hp, multiplier * sim.army[0].max_hp), "mirage source multiplier applies after loose formation health")
	var shot = Combat.Shot.new()
	shot.unit = sim.split
	suite.check(sim._impact(shot, decoy.men[0], 100), "decoy receives a direct impact")
	sim._resolve()
	suite.check(decoy.alive == decoy.total and decoy.men[0].hp < decoy.max_hp and sim.army[0].men[0].hp == sim.army[0].max_hp, "impact damages only the targeted decoy")
