extends RefCounted

# Runs from attack_check.gd, with its one-soldier fixtures and shared tally.
static func run(suite) -> void:
	for kind in [22, 87, 95]:
		for side in 2:
			_trample_protection(suite, kind, side)
	_trample_parameters(suite)
	_melee_parameters(suite)
	_stealth_parameters(suite)
	for side in 2:
		_understrength_lane(suite, side)

static func _understrength_lane(suite, side: int) -> void:
	var game = preload("res://src/campaign_model.gd").new(42)
	game.versus = true
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.factions = [0, 0]
	for team in 2:
		suite.check(game.buy(team, 5 if team == side else 1, Vector2i(4, 6)) == "", "deploy crossbow lane fixture")
	game.armies[1 - side][0].strength = 7
	suite.check(game.start(), "start seven-person target fixture")
	var sim = game.sim
	var company = sim.army[side]
	var line = sim.army[1 - side].men
	var source = company.men[0]
	var blocker = company.men[1]
	var direction := Vector2.RIGHT if side == 0 else Vector2.LEFT
	source.pos = Vector2(400, 300)
	blocker.pos = source.pos + direction * 40
	for i in range(2, company.men.size()): company.men[i].hp = 0
	for i in line.size():
		line[i].pos = source.pos + direction * (80 + i * 12)
	suite.check(line.size() == 7, "campaign preserves seven survivors")
	sim.tick = 7
	sim._index()
	var ammo: int = source.ammo
	sim._strike(source, line[0], company, 80)
	suite.check(sim.missiles.is_empty() and source.ammo == ammo and source.cool == 14 and company.first < 0, "all lanes blocked costs no shot")
	# Leave just one unobstructed soldier outside the first three candidates.
	line[6].pos = source.pos + direction * 130 + Vector2.DOWN * 60
	sim._index()
	suite.check(sim._intercept(source.pos, line[6].pos, source.id) == line[6].id, "last survivor has a clear lane")
	for attempt in 7:
		sim.tick = source.cool
		sim._strike(source, line[0], company, 80)
		if not sim.missiles.is_empty(): break
	suite.check(sim.missiles.size() == 1 and source.ammo == ammo - 1 and company.first == sim.tick, "seven-step retries rotate through all seven survivors")

static func _trample_protection(suite, kind: int, side: int) -> void:
	var sim = suite.attack_fixture(kind, 1) if side == 0 else suite.attack_fixture(1, kind)
	var company = sim.army[side]
	var enemy = sim.army[1 - side]
	var source = company.men[0]
	var victim = enemy.men[0]
	var label := "trample %d side %d " % [kind, side]
	enemy.armor = 1
	enemy.routed = 0
	var expiry := roundi(sim.hz * sim.protect_seconds(enemy))
	# Reproduce step()'s order. The first scan inherits a stale live entry,
	# the second an empty enemy list from inside the protection window.
	for phase in [1, expiry]:
		sim.tick = phase
		source.moving = true
		source.last_pos = source.pos - source.face * company.speed / sim.hz
		sim.pending.fill(0)
		sim._orders()
		var blocked: float = sim.review_stats[1 - side].armor_blocked
		if phase == 1:
			suite.check(sim.pending[victim.id] == 0 and victim.trampled_at < 0 and blocked == 0,
				label + "first protected tick has no impact, cooldown or armor credit")
		else:
			suite.check(is_equal_approx(sim.pending[victim.id], company.power * 0.65 - 1)
				and victim.trampled_at == phase and blocked == 1,
				label + "first vulnerable tick checks the current roster")
		sim._index()

static func _trample_parameters(suite) -> void:
	var sim = suite.attack_fixture(22)
	var company = sim.army[0]
	var source = company.men[0]
	var victim = sim.army[1].men[0]
	sim._skill_rules = sim._skill_rules.duplicate(true)
	sim._skill_rules.trample = {"speed_fraction":0.75, "radius":13, "fraction":0.4, "cooldown_seconds":2}
	source.velocity = Vector2.RIGHT * company.speed * 0.75
	sim._try_trample(source, company)
	suite.check(victim.trampled_at < 0, "trample speed threshold is strict")
	source.velocity = Vector2.RIGHT * company.speed
	var outside = suite.add_defender(sim, 1, source.pos + Vector2.DOWN * 13.1)
	sim._try_trample(source, company)
	suite.check(is_equal_approx(sim.pending[victim.id], company.power * 0.4) and sim.pending[outside.id] == 0,
		"trample reads configured radius inclusive and power fraction")
	sim.pending.fill(0)
	var next = company.men[1]
	next.hp = company.max_hp
	next.pos = source.pos
	next.velocity = source.velocity
	sim.tick += 2 * sim.hz - 1
	sim._try_trample(next, company)
	suite.check(sim.pending[victim.id] == 0, "impact cooldown belongs to victim across attackers")
	sim.tick += 1
	sim._try_trample(next, company)
	suite.check(sim.pending[victim.id] > 0, "configured impact cooldown ends on exact tick")

static func _melee_parameters(suite) -> void:
	var sim = suite.attack_fixture(29)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	sim._skill_rules = sim._skill_rules.duplicate(true)
	sim._skill_rules.iaido.multiplier = 3.0
	sim._skill_rules.fury = {"health_fraction":0.25, "multiplier":1.5}
	sim._skill_rules.cleave.fraction = 0.25
	company.iaido = true
	source.hp = company.max_hp * 0.25
	source.swing = -100
	var edge = suite.add_defender(sim, 1, target.pos + Vector2.DOWN * company.cleave)
	var outside = suite.add_defender(sim, 2, target.pos + Vector2.UP * (company.cleave + 0.1))
	sim._strike(source, target, company, 13)
	suite.check_damage("configured opening hit stacks with fury at threshold", sim.pending[target.id], company.power * 4.5)
	suite.check(is_equal_approx(sim.pending[edge.id], sim.pending[target.id] * 0.25) and sim.pending[outside.id] == 0,
		"cleave uses configured fraction, inclusive edge and primary center")
	source.hp += 1
	sim.pending.fill(0)
	sim._strike(source, target, company, 13)
	suite.check_damage("opening hit spent and fury above threshold", sim.pending[target.id], company.power)

static func _stealth_parameters(suite) -> void:
	for kind in [30, 93]:
		var sim = suite.attack_fixture(kind)
		var company = sim.army[0]
		var enemy = sim.army[1]
		sim._skill_rules = sim._skill_rules.duplicate(true)
		sim._skill_rules.stealth = {"seconds":2, "detection_margin":10}
		# One survivor per side. Keep the exact boundary representable in Vector2.
		company.extent = 0
		enemy.extent = 0
		enemy.center = company.center + Vector2.RIGHT * 10
		sim.tick = 2 * sim.hz - 1
		sim.refresh_stealth()
		suite.check(company.stealth and company.concealed, "opening concealment survives exact detection margin %d" % kind)
		sim.tick += 1
		sim.refresh_stealth()
		suite.check(not company.stealth and not company.concealed, "configured concealment timeout %d" % kind)
