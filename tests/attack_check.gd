extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures := 0
var checks := 0
var catalog = Model.new(0)

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func faction_for(kind: int) -> int:
	for index in catalog.cfg.factions.size():
		if kind in catalog.cfg.factions[index].recruits:
			return index
	return -1

func battle_for(kind: int, defender: int = 1):
	var game = Model.new(42)
	game.versus = true
	game.factions = [faction_for(kind), faction_for(defender)]
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.gold = [int(game.unit(kind).cost), int(game.unit(defender).cost)]
	check(game.buy(0, kind, Vector2i(12, 6)) == "", "buy " + game.unit(kind).id)
	check(game.buy(1, defender, Vector2i(2, 6)) == "", "buy defender for " + game.unit(kind).id)
	check(game.start(), "start " + game.unit(kind).id)
	return game

func check_damage(unit_id: String, actual: float, power: float) -> void:
	check(actual >= power * 0.87 and actual <= power * 1.13,
		"%s damage %.4f outside %.4f..%.4f" % [unit_id, actual, power * 0.87, power * 1.13])

func check_unit_attack(kind: int) -> void:
	var game = battle_for(kind)
	var sim = game.sim
	var unit: Dictionary = game.unit(kind)
	var company = sim.army[0]
	var defender = sim.army[1]
	for c in [company, defender]:
		for man in c.men:
			man.hp = 0
		c.alive = 1
	var source = company.men[0]
	var target = defender.men[0]
	source.hp = maxf(1000, company.max_hp)
	target.hp = 1000
	source.pos = Vector2(100, 300)
	target.pos = source.pos + Vector2.RIGHT * minf(100, company.reach)
	source.last_pos = source.pos
	target.last_pos = target.pos
	source.swing = sim.tick
	company.center = source.pos
	defender.center = target.pos
	sim.live.assign([source, target])
	check(company.total == unit.count and company.men.size() == unit.count, unit.id + " configured count")
	check(company.max_hp == unit.hp and company.speed == unit.speed, unit.id + " configured health and speed")
	check(company.power == unit.power, unit.id + " configured power")
	check(company.interval == roundi(unit.period * sim.hz), unit.id + " configured interval")
	check(company.reach == unit.reach, unit.id + " configured reach")
	check(company.kind == unit.get("type", unit.id), unit.id + " configured behavior")
	var behavior: String = sim.behavior_of(company)
	check(behavior == game.UnitBehavior.behavior(game.cfg, unit), unit.id + " runtime behavior")
	check(company.ranged == (behavior in ["archer", "direct", "skirmish", "lob", "musket", "cannon"]), unit.id + " movement mode")
	check(company.skirmish == (behavior == "skirmish"), unit.id + " mounted shooting mode")
	check(company.can_brace == unit.get("brace", false), unit.id + " brace mapping")
	check(company.shield == unit.get("shield", 0.0) and company.arrow_shield == unit.get("arrow_shield", unit.get("shield", 0.0)), unit.id + " shield mapping")
	check(company.pass_company == unit.get("pass_company", false), unit.id + " company passage mapping")
	check(company.cleave == unit.get("cleave", 0.0) and company.spin == unit.get("spin", false), unit.id + " cleave mapping")
	check(company.straight == unit.get("straight", false) and company.pierce == unit.get("pierce", 0), unit.id + " direct shot mapping")
	check(company.skirmish == unit.get("skirmish", false), unit.id + " skirmish mapping")
	check(company.burst == unit.get("burst", 1) and company.volley == unit.get("volley", 1), unit.id + " shot count mapping")
	check(company.trample == unit.get("trample", false) and company.iaido == unit.get("iaido", false), unit.id + " impact mapping")
	check(company.fury == unit.get("fury", false) and company.stealth == unit.get("stealth", false), unit.id + " special state mapping")
	check(company.armor == unit.get("armor", 0.0) and company.cavalry_role == unit.get("cavalry_role", ""), unit.id + " armor and cavalry role mapping")
	check(is_equal_approx(company.weight, float(unit.weight)), unit.id + " weight mapping")
	check(company.ranged_evasion == unit.get("ranged_evasion", 0.0), unit.id + " ranged evasion mapping")
	check(company.arrow_area == unit.get("arrow_area", 0.0) and company.ballistic_spread == unit.get("ballistic_spread", 0.0), unit.id + " snapshot spread mapping")
	var expected_ammo: int = int(unit.get("ammo", 0)) if (company.ranged or company.kind == "thrower") else 0
	check(company.splash == unit.get("splash", 0.0) and company.ammo_max == expected_ammo and source.ammo == (expected_ammo if expected_ammo > 0 else -1), unit.id + " area and ammunition mapping")
	sim._strike(source, target, company, source.pos.distance_to(target.pos))
	if sim.missiles.is_empty():
		check_damage(unit.id + " melee", sim.pending[target.id], company.power)
	else:
		check(sim.missiles.size() == company.volley, unit.id + " projectile count")
		for shot in sim.missiles:
			check_damage(unit.id + " projectile", shot.power, company.power)
	if company.kind == "musket": sim._finish_musket_volleys()
	if company.burst == 1:
		var cooldown: int = source.cool - sim.tick
		check(cooldown >= company.interval - 2 and cooldown <= company.interval + 2,
			unit.id + " actual cooldown")

func check_configuration() -> void:
	var ids := {}
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
	var expected_scale := {
		"melee": 1.2, "rider": 1.375, "skirmish": 1.25,
		"archer": 1.5, "direct": 1.5, "musket": 1.5, "thrower": 1.5,
		"lob": 1.2, "cannon": 1.2
	}
	for kind in catalog.cfg.units.size():
		var unit: Dictionary = catalog.unit(kind)
		var action: String = catalog.UnitBehavior.behavior(catalog.cfg, unit)
		var baseline := maxi(4, ceili(float(source.units[kind].speed) / 4.0) * 4)
		if action == "skirmish":
			baseline = maxi(32, baseline)
		elif action not in ["melee", "rider"]:
			baseline = mini(8, baseline)
		check(unit.speed == roundi(baseline * float(expected_scale[action])), unit.id + " proportional march speed")
		check(not ids.has(unit.id), "duplicate unit id " + unit.id)
		ids[unit.id] = true
		check(faction_for(kind) >= 0, "missing faction for " + unit.id)
		for field in ["cost", "count", "files", "spacing", "hp", "power", "reach", "speed", "period"]:
			check(unit.get(field) is float or unit.get(field) is int, "%s missing %s" % [unit.id, field])
			check(float(unit.get(field, 0)) > 0, "%s invalid %s" % [unit.id, field])
		check(int(unit.files) <= int(unit.count), unit.id + " files exceed count")
		check(int(unit.tier) in [1, 2, 3], unit.id + " invalid tier")
		check(float(unit.get("armor", 0)) >= 0, unit.id + " invalid armor")
		check(unit.get("weight") is float or unit.get("weight") is int, unit.id + " missing weight")
		check(float(unit.get("weight", 0)) > 0, unit.id + " invalid weight")
		var archetype: String = unit.get("type", unit.id)
		if archetype in ["rider", "reiter"]:
			check(unit.get("cavalry_role", "") in ["saber", "shock", "shield", "gun", "bow"], unit.id + " invalid cavalry role")
			check((archetype == "reiter" and unit.get("straight", false)) == (unit.get("cavalry_role") == "gun"), unit.id + " gun cavalry ballistics")
			check((archetype == "reiter" and not unit.get("straight", false)) == (unit.get("cavalry_role") == "bow"), unit.id + " bow cavalry ballistics")
	# Most factions field three recruits per tier (two at tier three). A few
	# factions trade roster depth between tiers as their identity: tsardom
	# stockpiles tier two, byzantium and holy_see hoard tier three, and jade
	# floods tier one.
	var tier_rosters := { "tsardom": [3, 4, 1], "byzantium": [3, 2, 3], "holy_see": [3, 2, 3], "jade": [4, 2, 2] }
	for faction in catalog.cfg.factions:
		check(faction.recruits.size() == 8, faction.id + " roster size")
		var expected: Array = tier_rosters.get(faction.id, [3, 3, 2])
		for tier in [1, 2, 3]:
			check(faction.recruits.filter(func(kind): return int(catalog.unit(kind).tier) == tier).size() == expected[tier - 1],
				"%s tier %d roster" % [faction.id, tier])

func attack_fixture(kind: int, defender: int = 1):
	var game = battle_for(kind, defender)
	var sim = game.sim
	for company in sim.army:
		for man in company.men:
			man.hp = 0
		company.alive = 1
	var source = sim.army[0].men[0]
	source.hp = maxf(1000, sim.army[0].max_hp)
	source.pos = Vector2(100, 300)
	source.last_pos = source.pos
	source.swing = sim.tick
	source.face = Vector2.RIGHT
	source.facing_at_start = Vector2.RIGHT
	sim.army[0].center = source.pos
	var target = sim.army[1].men[0]
	target.hp = 1000
	target.pos = source.pos + Vector2.RIGHT * 13
	target.last_pos = target.pos
	target.face = Vector2.LEFT
	target.facing_at_start = Vector2.LEFT
	sim.army[1].center = target.pos
	sim.live.assign([source, target])
	for company in sim.army:
		company.armor = 0
		company.ballistic_spread = 0
	return sim

func add_defender(sim, index: int, pos: Vector2):
	var target = sim.army[1].men[index]
	target.hp = 1000
	target.pos = pos
	target.last_pos = pos
	target.face = Vector2.LEFT
	target.facing_at_start = Vector2.LEFT
	sim.live.append(target)
	return target

func check_cleave(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 16
	var other = add_defender(sim, 1, source.pos + Vector2.LEFT * 16 if company.spin else target.pos + Vector2.DOWN * 10)
	sim._strike(source, target, company, 16)
	var unit_id: String = catalog.unit(kind).id
	check_damage(unit_id + " cleave main", sim.pending[target.id], company.power)
	check(is_equal_approx(sim.pending[other.id], sim.pending[target.id] * 0.5), unit_id + " cleave secondary")
	check(sim.pending[source.id] == 0, unit_id + " cleave excludes attacker")

func check_iaido(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	source.swing = -100
	sim._strike(source, target, company, 13)
	var unit_id: String = catalog.unit(kind).id
	check_damage(unit_id + " opening", sim.pending[target.id], company.power * 2)
	sim.pending.fill(0)
	sim._strike(source, target, company, 13)
	check_damage(unit_id + " follow-up", sim.pending[target.id], company.power)

func check_fury(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	source.hp = company.max_hp * 0.5
	sim._strike(source, target, company, 13)
	var unit_id: String = catalog.unit(kind).id
	check_damage(unit_id + " fury", sim.pending[target.id], company.power * 1.65)
	source.hp = company.max_hp
	sim.pending.fill(0)
	sim._strike(source, target, company, 13)
	check_damage(unit_id + " healthy", sim.pending[target.id], company.power)

func check_axes(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 120
	var ammunition: int = source.ammo
	for index in ammunition:
		sim._strike(source, target, company, 120)
		check(source.ammo == ammunition - 1 - index and sim.missiles.size() == index + 1, catalog.unit(kind).id + " limited ammunition")
		sim.tick = source.cool
	target.pos = source.pos + Vector2.RIGHT * 12
	sim._strike(source, target, company, 12)
	check(source.ammo == 0 and sim.missiles.size() == ammunition, catalog.unit(kind).id + " melee after ammunition")
	check_damage(catalog.unit(kind).id + " melee", sim.pending[target.id], company.power)

func check_thrower_obstruction() -> void:
	var game = Model.new(42)
	game.versus = true
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.gold = [3000, 3000]
	game.factions = [12, 0]
	check(game.buy(0, 99, Vector2i(8, 10)) == "", "buy atlatl")
	check(game.buy(0, 96, Vector2i(4, 10)) == "", "buy allied screen")
	check(game.buy(1, 1, Vector2i(12, 10)) == "", "buy atlatl opponents")
	check(game.start(), "start atlatl obstruction fixture")
	var sim = game.sim
	var company = sim.army[0]
	var source = company.men[0]
	var ally = sim.army[1].men[0]
	var alternate = sim.army[2].men[0]
	var target = sim.army[2].men[1]
	for man in sim.army[2].men.slice(2):
		man.hp = 0
	source.pos = Vector2(300, 300)
	ally.pos = source.pos + Vector2(7, 4)
	target.pos = source.pos + Vector2(14, 0)
	alternate.pos = source.pos + Vector2(0, -80)
	sim.live.assign([source, ally, alternate, target])
	# The first alternative at tick zero is a clear shot, outside melee reach.
	sim.tick = 0
	for ammo in [0, 3]:
		source.ammo = ammo
		sim.pending.fill(0)
		sim._strike(source, target, company, 14.0)
		check(sim.pending[target.id] > 0 and sim.pending[alternate.id] == 0, "atlatl melee keeps original target, ammo %d" % ammo)
		check(source.swing_bash and source.ammo == 0 and sim.missiles.is_empty(), "atlatl contact discards ammo without shooting")
	sim.pending.fill(0)
	target.pos = source.pos + Vector2(100, 0)
	source.cool = 0
	source.swing = -100
	sim._strike(source, target, company, 100.0)
	check(source.cool == 0 and source.swing < 0 and sim.pending[target.id] == 0, "empty atlatl rejects distant melee")
	source.ammo = 3
	alternate.pos = source.pos + Vector2(0, -12)
	sim._strike(source, target, company, 100.0)
	check(source.ammo == 3 and source.cool == 7 and sim.missiles.is_empty() and sim.pending[alternate.id] == 0, "blocked throw waits instead of switching to melee")
	sim.tick = sim.army[2].men.size()
	alternate.pos = source.pos + Vector2(0, -80)
	company.ballistic_spread = 0
	sim._strike(source, target, company, 100.0)
	check(source.ammo == 2 and sim.missiles.size() == 1 and sim.missiles[0].goal == alternate.pos, "blocked throw takes a clear ranged alternative")

func check_splash(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 100
	sim._strike(source, target, company, 100)
	var shot = sim.missiles[0]
	sim.missiles.assign([shot])
	target.pos = shot.goal
	var other = add_defender(sim, 1, shot.goal + Vector2.RIGHT * company.splash * 0.5)
	var outside = add_defender(sim, 2, shot.goal + Vector2.RIGHT * (company.splash + 1))
	sim.tick = shot.arrival
	sim._resolve_missiles()
	var unit_id: String = catalog.unit(kind).id
	check(is_equal_approx(sim.pending[target.id], shot.power), unit_id + " splash center")
	check(is_equal_approx(sim.pending[other.id], shot.power * 0.675), unit_id + " splash falloff")
	check(sim.pending[outside.id] == 0, unit_id + " splash boundary")

func check_cannon(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	sim.live.assign([source])
	for index in 3:
		add_defender(sim, index, source.pos + Vector2.RIGHT * (40 + index * 13))
	var target = sim.live[1]
	var snapshot: Vector2 = target.pos
	sim._strike(source, target, company, 40)
	check(sim.missiles.size() == 1, catalog.unit(kind).id + " launches one cannon shot")
	var shot = sim.missiles[0]
	check(shot.goal.is_equal_approx(snapshot), catalog.unit(kind).id + " snapshots target point")
	check_damage(catalog.unit(kind).id + " cannon damage", shot.power, company.power)
	check(shot.arrival - shot.launch == ceili(40 * sim.hz / 600.0), catalog.unit(kind).id + " target-distance flight time")
	target.pos.y += 40
	sim.live[2].pos = snapshot
	while sim.tick < shot.arrival:
		sim.tick += 1
		sim._resolve_missiles()
	check(sim.pending[target.id] == 0, catalog.unit(kind).id + " does not track moving target")
	check(is_equal_approx(sim.pending[sim.live[2].id], shot.power), catalog.unit(kind).id + " first obstacle takes hit")
	check(sim.pending[sim.live[3].id] == 0, catalog.unit(kind).id + " no damage behind first obstacle")
	check(sim.projectile_fx.any(func(fx): return fx.kind == "burst"), catalog.unit(kind).id + " impact explosion")

func check_cannon_friendly_lane(kind: int) -> void:
	for side in [0, 1]:
		var game = Model.new(42)
		game.versus = true
		game.factions = [faction_for(kind), faction_for(kind)]
		game.phase = "deploy"
		game.tiers = [3, 3]
		game.gold = [10000, 10000]
		for player in [0, 1]:
			check(game.buy(player, kind, Vector2i(2, 2)) == "", "friendly lane first company")
			check(game.buy(player, kind, Vector2i(12, 6)) == "", "friendly lane second company")
		check(game.start(), "friendly lane starts")
		var sim = game.sim
		var company = sim.army[side * sim.split]
		var other_company = sim.army[side * sim.split + 1]
		var enemy = sim.army[(1 - side) * sim.split]
		for c in sim.army:
			for m in c.men:
				m.hp = 0
			c.armor = 0
		var source = company.men[0]
		var same = company.men[1]
		var ally = other_company.men[0]
		var near_ally = other_company.men[1]
		var first = enemy.men[0]
		var target = enemy.men[1]
		var near_enemy = sim.army[(1 - side) * sim.split + 1].men[0]
		var line = [source, same, ally, first, target]
		var direction = Vector2.RIGHT if side == 0 else Vector2.LEFT
		var origin = Vector2(500, 300)
		for i in line.size():
			line[i].hp = 1000
			line[i].pos = origin + direction * 30 * i
		near_ally.hp = 1000
		near_enemy.hp = 1000
		near_ally.pos = first.pos + Vector2(0, sim.CANNON_IMPACT_RADIUS - 1)
		near_enemy.pos = first.pos - Vector2(0, sim.CANNON_IMPACT_RADIUS - 1)
		other_company.armor = 7
		enemy.armor = 7
		sim.army[near_enemy.unit].armor = 7
		company.ballistic_spread = 0
		sim._index()
		sim._strike(source, target, company, 120)
		var label: String = catalog.unit(kind).id + " side " + str(side)
		check(sim.missiles.size() == 1, label + " fires through friendly lane")
		var shot = sim.missiles[0]
		while sim.tick < shot.arrival:
			sim.tick += 1
			sim._resolve_missiles()
		check(sim.pending[same.id] == 0 and sim.pending[ally.id] == 0, label + " ignores friendly companies along the path")
		check(is_equal_approx(sim.pending[first.id], shot.power - enemy.armor), label + " hits first enemy")
		check(is_equal_approx(sim.pending[near_ally.id], shot.power - other_company.armor) and is_equal_approx(sim.pending[near_enemy.id], shot.power - enemy.armor) and sim.friendly_hits == 1, label + " full friendly and enemy damage at impact after armor")
		check(sim.pending[target.id] == 0 and sim.missiles.is_empty(), label + " stops at first enemy")

		# If the enemy moves away, the cannon still finishes its finite,
		# original flight path even when a friendly soldier occupies its end.
		sim.pending.fill(0.0)
		sim.friendly_hits = 0
		sim.projectile_fx.clear()
		sim._launch(source, target, company, company.power, 120)
		var miss = sim.missiles[0]
		var endpoint: Vector2 = miss.goal
		first.pos.y += 100
		target.pos.y += 100
		near_enemy.pos.y += 100
		ally.pos = endpoint
		near_ally.pos = endpoint + Vector2(0, sim.CANNON_IMPACT_RADIUS + 1)
		while sim.tick < miss.arrival - 1:
			sim.tick += 1
			sim._resolve_missiles()
		check(sim.missiles.size() == 1 and miss.goal == endpoint, label + " retains snapshot until arrival")
		check(sim.pending[ally.id] == 0, label + " no damage before reaching endpoint")
		sim.tick += 1
		sim._resolve_missiles()
		check(sim.missiles.is_empty(), label + " missed shot expires at snapshot")
		check(sim.pending[same.id] == 0 and sim.pending[first.id] == 0 and sim.pending[target.id] == 0 and sim.pending[near_ally.id] == 0, label + " misses all soldiers outside endpoint radius")
		check(is_equal_approx(sim.pending[ally.id], miss.power - other_company.armor) and sim.friendly_hits == 1, label + " full friendly damage at missed endpoint")
		check(sim.projectile_fx.any(func(fx): return fx.kind == "burst" and fx.pos == endpoint), label + " missed impact uses snapshot")

func check_cannon_wall_burst() -> void:
	var sim = attack_fixture(14, 1)
	var features = preload("res://src/field_features.gd").new(1)
	sim.features = features
	var wall: Rect2 = features.WALLS[0]
	var point := Vector2(wall.position.x, wall.get_center().y)
	var source = sim.live[0]
	var target = sim.live[1]
	source.pos = point - Vector2(80, 0)
	target.pos = Vector2(wall.end.x + 45, point.y)
	var friend = sim.army[0].men[1]
	friend.hp = 1000
	friend.pos = point - Vector2(8, 0)
	var enemy = add_defender(sim, 1, point + Vector2(0, 8))
	sim.live.append(friend)
	sim._launch(source, target, sim.army[0], 80.0, source.pos.distance_to(target.pos))
	var shot = sim.missiles[0]
	while sim.tick < shot.arrival and not sim.missiles.is_empty():
		sim.tick += 1
		sim._resolve_missiles()
	check(sim.missiles.is_empty() and sim.pending[target.id] == 0, "cannon wall stops flight and protects distant target")
	check(is_equal_approx(sim.pending[friend.id], 80.0) and is_equal_approx(sim.pending[enemy.id], 80.0), "cannon wall burst damages both nearby sides at full power")
	check(sim.projectile_fx.any(func(fx): return fx.kind == "burst" and fx.pos.is_equal_approx(point)), "cannon wall burst uses wall contact point")
	sim._resolve()
	check(is_equal_approx(sim.stat_ff[0], 80.0) and is_equal_approx(sim.stat_dealt[0], 80.0), "cannon explosion attributes full friendly and enemy damage separately")

func check_trample(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 10
	company.axis = Vector2.RIGHT
	source.last_pos = source.pos - Vector2.RIGHT * company.speed / sim.hz
	source.moving = true
	sim._orders()
	var unit_id: String = catalog.unit(kind).id
	check(is_equal_approx(sim.pending[target.id], company.power * 0.65) and target.trampled_at == sim.tick,
		unit_id + " moving impact")
	sim.pending.fill(0)
	source.last_pos = source.pos - Vector2.RIGHT * company.speed / sim.hz
	sim._orders()
	check(sim.pending[target.id] == 0, unit_id + " impact cooldown")
	sim.tick += sim.hz
	source.last_pos = source.pos - Vector2.RIGHT * company.speed / sim.hz
	sim._orders()
	check(is_equal_approx(sim.pending[target.id], company.power * 0.65), unit_id + " impact repeats after one second")

func check_charge(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	source.run_up = sim.RUN_UP
	var shock: bool = company.cavalry_role == "shock"
	sim._strike(source, target, company, 13)
	check_damage(catalog.unit(kind).id + " frontal charge", sim.pending[target.id], company.power * (2.0 if shock else 1.5))
	check(source.run_up == 0, catalog.unit(kind).id + " charge consumed")
	sim.pending.fill(0)
	sim._strike(source, target, company, 13)
	check_damage(catalog.unit(kind).id + " follow-up melee", sim.pending[target.id], company.power)
	sim.pending.fill(0)
	source.run_up = sim.RUN_UP
	target.facing_at_start = Vector2.RIGHT
	sim._strike(source, target, company, 13)
	check_damage(catalog.unit(kind).id + " rear charge", sim.pending[target.id], company.power * (2.5 if shock else 2.0))

func check_shock_pursuit() -> void:
	var sim = attack_fixture(20)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	source.run_up = sim.RUN_UP
	sim._strike(source,target,company,13)
	var before: Vector2 = source.pos
	sim._orders()
	sim._index()
	sim._move()
	check(source.moving and source.pos.x > before.x, "shock cavalry pursues after its charge")
	check(company.target == target.unit and company.focus == -1, "shock cavalry uses normal pursuit targeting")

func check_armor() -> void:
	var sim = attack_fixture(1,0)
	var target = sim.army[1].men[0]
	sim.army[1].armor = 2
	sim.queue_damage(0,target,10)
	check(sim.pending[target.id] == 8 and sim.review_stats[target.unit].armor_blocked == 2, "flat armor reduces every hit")
	sim.pending.fill(0)
	sim.army[1].armor = 4
	sim.queue_damage(0,target,3)
	check(sim.pending[target.id] == 1, "flat armor cannot reduce a hit below one")

func check_ranged_evasion() -> void:
	for kind in catalog.cfg.units.size():
		var unit: Dictionary = catalog.unit(kind)
		if unit.get("ranged_evasion",0) <= 0: continue
		var sim = attack_fixture(3,kind)
		var target = sim.army[1].men[0]
		target.pos = sim.army[0].men[0].pos + Vector2.RIGHT * 100
		sim._strike(sim.army[0].men[0],target,sim.army[0],100)
		var shot = sim.missiles[0]
		for i in 1000: sim._impact(shot,target,10)
		check(absi(sim.evasions - 250) < 50 and sim.review_stats[target.unit].ranged_evaded == sim.evasions, unit.id + " ranged evasion")

func check_snapshot_areas() -> void:
	var sim = attack_fixture(3)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 100
	sim.army[1].center = target.pos
	target.moving = true
	target.velocity = Vector2.DOWN * 30
	sim._strike(source,target,company,100)
	var shot = sim.missiles[0]
	check(shot.goal.distance_to(target.pos + target.velocity * (shot.arrival-shot.launch)/sim.hz) > 0, "arrow area does not use predictive targeting")
	target.pos = shot.goal
	var other = add_defender(sim,1,shot.goal + Vector2.RIGHT * 10)
	var outside = add_defender(sim,2,shot.goal + Vector2.RIGHT * (company.arrow_area+1))
	sim.tick = shot.arrival
	sim._resolve_missiles()
	check(sim.pending[target.id] > 0 and sim.pending[other.id] > 0 and sim.pending[outside.id] == 0, "arrow snapshot damages its area")

	sim = attack_fixture(5)
	company = sim.army[0]
	source = company.men[0]
	target = sim.army[1].men[0]
	company.ballistic_spread = 6
	target.pos = source.pos + Vector2.RIGHT * 200
	sim._strike(source,target,company,200)
	shot = sim.missiles[0]
	check(shot.straight and shot.goal != target.pos and shot.goal.distance_to(target.pos) <= 6.0*200/company.reach, "direct shot snapshots a scattered line")

func check_brace(kind: int) -> void:
	var sim = attack_fixture(4, kind)
	var rider = sim.army[0]
	var source = rider.men[0]
	var defender = sim.army[1]
	var target = defender.men[0]
	source.run_up = sim.RUN_UP
	defender.braced = true
	defender.axis = Vector2.LEFT
	sim._strike(source, target, rider, 13)
	check_damage(catalog.unit(kind).id + " braced charge", sim.pending[target.id], rider.power)
	check(is_equal_approx(sim.pending[source.id], defender.power * 3), catalog.unit(kind).id + " brace counter")

func check_shield(kind: int) -> void:
	var sim = attack_fixture(1, kind)
	var company = sim.army[0]
	var source = company.men[0]
	var defender = sim.army[1]
	var target = defender.men[0]
	var state: int = sim.rng.state
	target.facing_at_start = Vector2.LEFT
	sim._strike(source, target, company, 13)
	var front: float = sim.pending[target.id]
	sim.pending.fill(0)
	sim.rng.state = state
	target.facing_at_start = Vector2.UP
	sim._strike(source, target, company, 13)
	var side: float = sim.pending[target.id]
	sim.pending.fill(0)
	sim.rng.state = state
	target.facing_at_start = Vector2.RIGHT
	sim._strike(source, target, company, 13)
	var rear: float = sim.pending[target.id]
	check(rear > 0 and is_equal_approx(front / rear, 1.0 - defender.shield * 0.3), catalog.unit(kind).id + " frontal melee shield")
	check(rear > 0 and is_equal_approx(side / rear, 1.0 - defender.shield * 0.1), catalog.unit(kind).id + " side melee shield")

func check_burst(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 200
	for index in company.burst:
		sim._strike(source, target, company, 200)
		var cooldown: int = source.cool - sim.tick
		check(cooldown == 4 if index + 1 < company.burst else cooldown >= company.interval - 2 and cooldown <= company.interval + 2,
			catalog.unit(kind).id + " burst cadence")
		sim.tick = source.cool
	check(sim.missiles.size() == company.burst, catalog.unit(kind).id + " burst projectiles")

func check_stealth(kind: int) -> void:
	var sim = attack_fixture(kind)
	check(sim.army[0].concealed, catalog.unit(kind).id + " opening stealth")
	sim.refresh_stealth()
	check(not sim.army[0].concealed, catalog.unit(kind).id + " close reveal")

func check_skirmish(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 80
	source.cool = 0
	sim._orders()
	sim._index()
	sim._move()
	check(company.evade_ticks > 0 and source.moving and source.pushed.length() > 0, catalog.unit(kind).id + " skirmish movement")
	check(sim.missiles.size() == company.volley, catalog.unit(kind).id + " moving shot")

	# A ground waypoint used to disable all spacing for mounted shooters.
	sim = attack_fixture(kind)
	company = sim.army[0]
	source = company.men[0]
	target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 80
	sim.army[1].center = target.pos
	var goal: Vector2 = target.pos + Vector2.RIGHT * 60
	var label: String = catalog.unit(kind).id
	company.orders.append(preload("res://src/battle.gd").Order.new(goal))
	source.cool = 0
	sim._orders()
	sim._index()
	sim._move()
	check(source.pushed.x < 0 and absf(source.pushed.y) > 0 and not company.charging, label + " skirts an occupied route")
	check(company.orders.size() == 1 and company.orders[0].point == goal and company.evade_ticks == 0, label + " keeps the waypoint")
	check(sim.missiles.size() == company.volley and not company.fallback, label + " fires through detour")
	company.orders[0].point = company.center + Vector2.LEFT * 80
	sim._orders()
	check(company.advance_dir.is_equal_approx(Vector2.LEFT), label + " retreat stays direct")
	company.orders[0].point = goal
	sim.army[1].concealed = true
	sim._orders()
	check(company.advance_dir.is_equal_approx(Vector2.RIGHT), label + " no steering by hidden positions")

func check_pass_company(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 100
	var same = company.men[1]
	same.hp = 1000
	same.pos = source.pos + Vector2.RIGHT * 30
	sim.live.assign([source, same, target])
	sim._strike(source, target, company, 100)
	check(sim.missiles.size() == 1, catalog.unit(kind).id + " shot passes own company")
	var arrival: int = sim.missiles[0].arrival
	while sim.tick < arrival:
		sim.tick += 1
		sim._resolve_missiles()
	check(sim.pending[same.id] == 0 and sim.pending[target.id] > 0, catalog.unit(kind).id + " own company takes no direct hit")

func check_musket(kind: int) -> void:
	var sim = attack_fixture(kind)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 200
	var second = company.men[1]
	second.hp = 1000
	second.pos = source.pos + Vector2.DOWN * 17
	second.last_pos = second.pos
	sim.live.append(second)
	var second_target = add_defender(sim, 1, second.pos + Vector2.RIGHT * 200)
	sim._orders()
	sim._index()
	sim._move()
	var unit_id: String = catalog.unit(kind).id
	check(sim.missiles.size() == 2 and sim._musket_volley[0] == sim.tick, unit_id + " shared volley")
	check(source.swing == sim.tick and second.swing == sim.tick, unit_id + " same-tick attacks")
	check(company.men.all(func(m): return m.cool == sim.tick + company.interval), unit_id + " shared reload")
	sim.tick += 1
	sim.missiles.clear()
	sim._index()
	sim._move()
	check(sim.missiles.is_empty() and source.swing < sim.tick and second.swing < sim.tick, unit_id + " no independent follow-up shot")
	check(company.power == {"teppo": 66.99, "streltsy": 89.31, "arquebus": 109.94, "marine_gun": 62.74}[unit_id], unit_id + " volley power")

	sim = attack_fixture(kind)
	company = sim.army[0]
	source = company.men[0]
	target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 100
	var friend = company.men[1]
	friend.hp = 1000
	friend.pos = source.pos + Vector2.RIGHT * 30
	sim.live.assign([source, friend, target])
	sim._strike(source, target, company, 100)
	check(sim.missiles.size() == 1, unit_id + " volley commits through a friendly lane")
	var arrival: int = sim.missiles[0].arrival
	while sim.tick < arrival:
		sim.tick += 1
		sim._resolve_missiles()
	if company.pass_company:
		check(sim.pending[friend.id] == 0 and sim.pending[target.id] > 0, unit_id + " volley passes friendly body")
	else:
		check(sim.pending[friend.id] > 0 and sim.pending[target.id] == 0 and sim.friendly_hits == 1, unit_id + " first body takes friendly hit")

func check_special_attacks() -> void:
	for kind in catalog.cfg.units.size():
		var unit: Dictionary = catalog.unit(kind)
		if unit.get("type", unit.id) == "rider": check_charge(kind)
		if unit.get("shield", 0) > 0: check_shield(kind)
		if unit.get("brace", false): check_brace(kind)
		if unit.get("burst", 1) > 1: check_burst(kind)
		if unit.get("stealth", false): check_stealth(kind)
		if unit.get("skirmish", false): check_skirmish(kind)
		if unit.get("type", unit.id) == "musket": check_musket(kind)
		if unit.get("pass_company", false): check_pass_company(kind)
		if unit.get("cleave", 0) > 0: check_cleave(kind)
		if unit.get("iaido", false): check_iaido(kind)
		if unit.get("fury", false): check_fury(kind)
		if unit.get("type", unit.id) == "thrower": check_axes(kind)
		if unit.get("splash", 0) > 0: check_splash(kind)
		if unit.get("type", unit.id) == "cannon":
			check_cannon(kind)
			check_cannon_friendly_lane(kind)
		if unit.get("trample", false): check_trample(kind)

func check_ranged_ammo_budgets() -> void:
	for kind in catalog.cfg.units.size():
		var unit: Dictionary = catalog.unit(kind)
		var ammo: int = int(unit.get("ammo", 0))
		var archetype: String = unit.get("type", unit.id)
		if ammo <= 0:
			check(archetype not in ["archer", "crossbow", "burgher", "musket", "reiter", "catapult", "cannon", "thrower"] and float(unit.reach) <= 26,
				unit.id + " melee archetype has no ammo cap")
			continue
		# Full-ammo window from first to last shot should approach one minute, not two.
		var salvos: float = float(ammo) / float(unit.get("burst", 1))
		var span: float = maxf(0.0, salvos - 1.0) * float(unit.period)
		if archetype != "thrower":
			check(span >= 30.0 and span <= 58.0, "%s full ammo span near 1 minute (%.1fs)" % [unit.id, span])

	var sim = attack_fixture(3)
	var company = sim.army[0]
	var source = company.men[0]
	var target = sim.army[1].men[0]
	target.pos = source.pos + Vector2.RIGHT * 120
	sim.army[1].center = target.pos
	sim.army[0].center = source.pos
	var total: int = company.ammo_max
	for i in total:
		sim._strike(source, target, company, 120)
		sim.tick = source.cool
	check(source.ammo == 0 and company.out_of_ammo and not company.fallback and company.ranged, "archer company enters degraded shooting instead of melee when ammo runs out")
	sim.missiles.clear()
	sim._strike(source, target, company, 120)
	var cooldown: int = source.cool - sim.tick
	check(sim.missiles.size() == 1 and source.ammo == 0, "out-of-ammo archer still launches arrows without negative ammo")
	check_damage("low ammo arrow", sim.missiles[0].power, company.power * 0.5)
	check(cooldown >= company.interval * 2 - 4 and cooldown <= company.interval * 2 + 4, "low ammo shot doubles reload interval (got %d)" % cooldown)

	# Depleted companies still escape melee and recover ranged shooting after safe time.
	company.fallback = true
	company.safe_ticks = sim.RANGED_RECOVERY_SECONDS * sim.hz - 1
	sim._threat(0, company)
	check(not company.fallback and company.out_of_ammo, "depleted company recovers from melee fallback back to ranged shooting")

func check_tsar_cannon() -> void:
	var game = battle_for(55)
	var sim = game.sim
	var company = sim.army[0]
	company.ballistic_spread = 0
	check(game.faction_id(0) == "tsardom" and game.unit(55).id == "tsar_gun", "Tsar cannon fixture")
	check(company.men.size() == 4 and company.power == catalog.unit(55).power and company.reach == 510 and company.pierce == 0,
		"Tsar cannon configured stats")
	var gun = company.men[0]
	gun.pos = Vector2(100, 300)
	gun.swing = sim.tick
	sim.live.assign([gun])
	for i in 7:
		var target = sim.army[1].men[i]
		target.pos = Vector2(140 + i * 13, 300)
		sim.live.append(target)
	sim._strike(gun, sim.live[1], company, 40)
	check(sim.missiles.size() == 1, "Tsar cannon launches one shot")
	var shot = sim.missiles[0]
	check_damage("Tsar cannon shot", shot.power, company.power)
	check(shot.goal == Vector2(140, 300), "Tsar cannon snapshots target point")
	check(shot.arrival - shot.launch == ceili(40 * sim.hz / 600.0), "Tsar cannon flight time to target")
	while sim.tick < shot.arrival:
		sim.tick += 1
		sim._resolve_missiles()
	check(is_equal_approx(sim.pending[sim.live[1].id], shot.power), "Tsar cannon damages first soldier")
	check(sim.live.slice(2, 8).all(func(m): return sim.pending[m.id] == 0), "Tsar cannon stops at first soldier")
	print("Tsar cannon shot power: ", shot.power, ", hits: 1/7")

func _init() -> void:
	check(catalog.cfg.units.size() == 128, "full unit roster")
	check_configuration()
	preload("res://tests/unit_behavior_cases.gd").run(self)
	preload("res://tests/unit_skill_cases.gd").run(self)
	preload("res://tests/unit_variant_cases.gd").run(self)
	for kind in catalog.cfg.units.size():
		check_unit_attack(kind)
	check_armor()
	check_ranged_evasion()
	check_snapshot_areas()
	check_shock_pursuit()
	check_special_attacks()
	check_thrower_obstruction()
	check_ranged_ammo_budgets()
	check_tsar_cannon()
	check_cannon_wall_burst()
	print("Attack checks: ", checks, ", failures: ", failures)
	quit(1 if failures else 0)
