extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const UnitBook = preload("res://src/unit_book.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		push_error(label)
		failures += 1

func faction_index(model, id: String) -> int:
	for i in model.cfg.factions.size():
		if model.cfg.factions[i].id == id:
			return i
	return -1

func pair(attacker: int, defender: int, faction := 0):
	var game = Model.new(42)
	game.factions = [faction, faction]
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.gold = [5000, 5000]
	game.buy(0, attacker, Vector2i(12, 6))
	game.buy(1, defender, Vector2i(2, 6))
	game.start()
	return game

func organization_defaults() -> void:
	var game = Model.new(7)
	var jade: int = faction_index(game, "jade")
	var crowns: int = faction_index(game, "crowns")
	game.factions[0] = jade
	check(game.organization(0, 96) == 40, "jade infantry starts with low base organization")
	check(game.organization(0, 97) == 88, "brace overrides the faction organization default")
	var book := UnitBook.new()
	check(book.stats(game, 96, 0)[book.LABELS.find("基础组织")] == 40, "unit book shows effective faction organization")
	game.factions[0] = crowns
	check(UnitBook.new().stats(game, 96, 0)[book.LABELS.find("基础组织")] == 40, "unopened book uses the recruit's faction")
	check(game.organization(0, 108) == 100, "elite pike formation has maximum organization")
	game.factions[0] = 0
	check(game.organization(0, 1) == 65, "ordinary melee uses the standard organization default")

func deployment_scatter() -> void:
	var game = Model.new(11)
	var jade: int = faction_index(game, "jade")
	game.factions = [jade, jade]
	var offsets: PackedVector2Array = game.formation_offsets(96, 0, 0, 0)
	var repeat: PackedVector2Array = game.formation_offsets(96, 0, 0, 0)
	var regular = Model.new(11)
	var ordered: PackedVector2Array = regular.formation_offsets(96)
	var changed := false
	for i in offsets.size():
		if not offsets[i].is_equal_approx(ordered[i]):
			changed = true
		check(offsets[i].distance_to(ordered[i]) < 4.0, "deployment jitter stays inside its cell %d" % i)
	check(changed and offsets == repeat, "low organization deployment is scattered and deterministic")
	game.phase = "deploy"
	game.versus = true
	game.buy(0, 96, Vector2i(12, 6))
	game.buy(1, 96, Vector2i(2, 6))
	check(game.start(), "start scattered deployment fixture")
	for side in 2:
		var company: Dictionary = game.armies[side][0]
		var fighter: Dictionary = game.fighter(company.id)
		var center: Vector2 = game.center(side, company.kind, company.cell)
		var expected: PackedVector2Array = game.formation_offsets(company.kind, 0, 0, side)
		var matches := true
		for i in expected.size():
			var point: Vector2 = center + expected[i] * fighter.company.axis.x
			if fighter.company.men[i].pos.distance_to(point) > 0.01:
				matches = false
		check(matches, "simulation uses preview scatter for side %d" % side)

func pursuit_probe(organization: float, current := -1.0) -> Vector2:
	var game = Model.new(5)
	var jade: int = faction_index(game, "jade")
	game.factions = [jade, jade]
	game.phase = "deploy"
	game.versus = true
	game.buy(0, 96, Vector2i(12, 6))
	game.buy(1, 96, Vector2i(2, 6))
	game.start()
	var sim = game.sim
	var c = sim.army[0]
	var other = sim.army[1]
	for company in [c, other]:
		for man in company.men:
			man.hp = 0
		company.alive = 1
		company.slot_center = Vector2.ZERO
		company.men[0].slot = Vector2.ZERO
		company.men[0].hp = 1000
	c.center = Vector2(400, 300)
	c.axis = Vector2.RIGHT
	c.advance_dir = Vector2.RIGHT
	c.target = 1
	c.first = 0
	c.engaged = true
	c.braced = false
	c.organization_base = organization
	c.organization = organization if current < 0.0 else current
	c.men[0].pos = c.center
	other.center = Vector2(400, 330)
	other.men[0].pos = other.center
	sim._index()
	sim._move()
	return c.men[0].pushed

func local_detachment() -> void:
	var loose := pursuit_probe(40, 14)
	var full_low_base := pursuit_probe(40)
	var steadfast := pursuit_probe(100)
	check(loose.y > 0.0, "nearby enemy pulls a depleted organization soldier off its slot")
	check(is_zero_approx(full_low_base.y) and full_low_base.x > 0.0, "full low-base organization still advances without detaching")
	check(is_zero_approx(steadfast.y) and steadfast.x > 0.0, "maximum organization advances without individual pursuit")
	var game = pair(4, 1)
	var sim = game.sim
	var defender = sim.army[1]
	var before: float = defender.organization
	sim.damage_organization(defender, sim.CHARGE_ORGANIZATION_DAMAGE)
	check(defender.organization == before - sim.CHARGE_ORGANIZATION_DAMAGE, "shock impact damages defender organization")
	defender.organization_base = 100.0
	defender.organization = 100.0
	sim.damage_organization(defender, sim.REAR_CHARGE_ORGANIZATION_DAMAGE)
	check(defender.organization == 100.0, "maximum organization never starts detaching")

func manual_regroup() -> void:
	var game = pair(1, 1)
	var c = game.sim.army[0]
	var enemy = game.sim.army[1]
	for m in enemy.men:
		m.pos += Vector2(1000, 0)
	enemy.center += Vector2(1000, 0)
	enemy.speed = 0
	c.organization = 30.0
	var id: int = game.armies[0][0].id
	check(game.order(0, id, c.center + Vector2(80, 0)), "issue engaged formation a ground movement order")
	check(c.regrouping, "ground movement starts regrouping")
	var steps := 0
	while c.regrouping and game.phase == "battle" and steps < 300:
		game.step()
		steps += 1
	check(not c.regrouping and c.orders.is_empty(), "movement finishes through the regroup state")
	check(c.organization > 30.0, "regrouping restores current organization")
	check(game.sim.events.any(func(event): return event[2] == "整队完毕"), "completed regroup emits presentation event")
	var assembled := 0
	for m in c.men:
		var slot: Vector2 = m.slot - c.slot_center
		var station: Vector2 = c.regroup_point + c.axis * slot.x - c.axis.orthogonal() * slot.y
		if m.pos.distance_to(station) <= game.sim.REGROUP_SLOT_TOLERANCE:
			assembled += 1
	check(assembled >= ceili(c.alive * 0.8), "at least eighty percent reach their formation slots")

func shock_pursuit() -> void:
	var game = pair(31, 1)
	var sim = game.sim
	var c = sim.army[0]
	var defender = sim.army[1]
	c.power = 0
	defender.power = 0
	defender.speed = 0
	for company in [c, defender]:
		for m in company.men:
			m.hp = 100000
	for i in c.men.size():
		c.men[i].pos = Vector2(390 - floori(float(i) / 3) * 12, 294 + i % 3 * 12)
	for i in defender.men.size():
		defender.men[i].pos = Vector2(420 + floori(float(i) / 5) * 12, 272 + i % 5 * 12)
	c.center = Vector2(384, 306)
	defender.center = Vector2(426, 300)
	sim._index()
	var rider = c.men[2]
	var target = defender.men[4]
	rider.pos = target.pos - Vector2(12, 0)
	rider.face = Vector2.RIGHT
	rider.facing_at_start = Vector2.RIGHT
	target.facing_at_start = Vector2.LEFT
	rider.run_up = sim.RUN_UP
	var before: float = defender.organization
	sim._strike(rider, target, c, 12)
	check(c.charge_through_ticks > 0 and sim.charge_breaks > 0 and not c.regrouping and c.focus == -1, "shock hit starts a breakthrough and keeps its target")
	check(defender.organization < before, "shock hit disrupts the target formation")
	var impact_tick: int = sim.tick
	var passed := false
	var turned_back := false
	for i in 7 * sim.hz:
		game.step()
		if c.center.x > defender.center.x:
			passed = true
		if passed and c.charge_through_ticks == 0 and c.men.any(func(m): return m.swing > impact_tick):
			turned_back = true
			break
	check(passed, "shock cavalry rides fully past the defender centre")
	check(c.charge_through_ticks == 0 and not c.regrouping, "breakthrough ends without automatic regrouping")
	check(turned_back, "riders turn back and strike again after passing through")
	var id: int = game.armies[0][0].id
	check(game.order(0, id, c.center + Vector2(-80, 0)), "manual order remains available during pursuit")
	check(c.regrouping, "manual movement still uses normal regrouping")

# Mirror the same contact without manually priming run-up or calling _strike.
# A fixed defender and high HP isolate movement from casualties and pursuit.
func mirrored_contact(kind: int, side: int) -> Vector2i:
	var game = pair(kind, 1) if side == 0 else pair(1, kind)
	var sim = game.sim
	var c = sim.army[side]
	var defender = sim.army[1 - side]
	var forward := Vector2.RIGHT if side == 0 else Vector2.LEFT
	for team in 2:
		var company = sim.army[team]
		var center := Vector2(400 + 175 * team, 300)
		for man in company.men:
			man.pos += center - company.center
			man.last_pos = man.pos
			man.hp = 50000
		company.center = center
	defender.speed = 0
	var front = c.men.filter(func(m): return m.slot.x > 0)
	var rear = c.men.filter(func(m): return m.slot.x < 0)
	var label := " kind %d side %d" % [kind, side]
	var first := -1
	var event := -1
	var closest := INF
	for i in 200:
		game.step()
		for man in c.men:
			if man.hp <= 0: continue
			for enemy in defender.men:
				closest = minf(closest, man.pos.distance_to(enemy.pos))
		if c.first < 0: continue
		if first < 0:
			first = game.tick
			check(front.all(func(m): return m.swing == first) and rear.all(func(m): return m.swing < 0), "front rank contacts first" + label)
		if kind == 31:
			if c.charge_through_ticks > 0 and (c.center - defender.center).dot(forward) > 0:
				event = game.tick
				break
		elif game.tick == first + 3:
			front[2].hp = 0
			front[2].died = game.tick
			c.alive -= 1
		elif rear[2].swing > first + 3:
			event = game.tick
			break
	check(first >= 0 and event > first and event - first <= 3 * sim.hz, ("breakthrough crosses center" if kind == 31 else "rear soldier fills vacancy and attacks") + label)
	check(closest >= sim.diameter * 0.9, "contact maintains separation" + label)
	return Vector2i(first, event)

func corpse_aim_cleared() -> void:
	var game = pair(1, 1)
	var sim = game.sim
	var c = sim.army[0]
	var d = sim.army[1]
	for i in c.men.size():
		c.men[i].pos = Vector2(500, 300) + Vector2(i % 5 * 16, floori(float(i) / 5) * 16)
		c.men[i].last_pos = c.men[i].pos
	for i in d.men.size():
		d.men[i].pos = Vector2(530, 300) + Vector2(i % 5 * 16, floori(float(i) / 5) * 16)
		d.men[i].last_pos = d.men[i].pos
	for i in 40:
		sim.step()
	var probe = null
	for m in c.men:
		if m.hp > 0 and m.aim >= 0 and m.pos.distance_to(sim.men[m.aim].pos) <= c.reach:
			probe = m
			break
	check(probe != null, "corpse aim fixture establishes a live melee target")
	if probe == null:
		return
	var victim = sim.men[probe.aim]
	victim.hp = 0
	victim.died = sim.tick
	sim.army[victim.unit].alive -= 1
	for enemy in sim.army:
		if (enemy.men[0].unit < sim.split) == (c.men[0].unit < sim.split):
			continue
		for n in enemy.men:
			if n != victim and n.hp > 0:
				n.pos += Vector2(0, 260)
				n.last_pos = n.pos
		enemy.center += Vector2(0, 260)
	var last_swing: int = probe.swing
	for i in 40:
		sim.step()
	check(probe.aim == -1 or sim.men[probe.aim].hp > 0, "soldier drops aim after its target dies and no replacement is in range")
	check(probe.swing == last_swing, "soldier does not swing at a corpse on empty ground")

func melee_drain_and_radius() -> void:
	var game = pair(1, 1)
	var c = game.sim.army[0]
	c.organization_base = 65.0
	c.organization = 65.0
	c.regrouping = false
	var start_org: float = c.organization
	var start_radius: float = game.sim.detachment_radius(c)
	for i in roundi(game.sim.hz):
		c.last_fighting = game.sim.tick
		game.sim._update_organization(c)
	check(absf(c.organization - (start_org - game.sim.MELEE_ORGANIZATION_DRAIN)) < 0.01, "sustained melee drains organization by configured rate")
	var end_radius: float = game.sim.detachment_radius(c)
	check(is_zero_approx(start_radius), "full organization has exactly zero detachment radius")
	check(end_radius > start_radius, "losing organization widens local detachment radius")

func _init() -> void:
	melee_drain_and_radius()
	organization_defaults()
	deployment_scatter()
	local_detachment()
	manual_regroup()
	shock_pursuit()
	for kind in [0, 1, 2, 31]:
		check(mirrored_contact(kind, 0) == mirrored_contact(kind, 1), "mirrored contact and follow-up timing %d" % kind)
	corpse_aim_cleared()
	print("Organization failures: ", failures)
	quit(1 if failures else 0)
