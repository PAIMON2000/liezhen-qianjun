extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Review = preload("res://src/battle_review.gd")
const Versus = preload("res://src/versus.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		push_error(label)
		failures += 1

func speed_roles() -> void:
	var game = Model.new(7)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
	var slowest_melee := INF
	var fastest_foot := 0.0
	for i in game.cfg.units.size():
		var u: Dictionary = game.cfg.units[i]
		var source: Dictionary = raw.units[i]
		var action: String = raw.behavior_profiles[source.get("type", source.id)].behavior
		var base := maxi(4, ceili(float(source.speed) / 4.0) * 4)
		if action == "skirmish":
			base = maxi(base, int(raw.skirmish_movement.min_speed))
		elif action in ["archer", "direct", "musket", "thrower", "lob", "cannon"]:
			base = mini(base, 8)
		var expected := roundi(base * float(raw.movement_speed_scale[action]))
		check(int(u.speed) == expected, "speed uses scaled quarter-grid base " + u.id)
		if u.reach <= 26:
			slowest_melee = minf(slowest_melee, u.speed)
			if u.get("type", u.id) not in ["rider", "reiter"]:
				fastest_foot = maxf(fastest_foot, u.speed)
	for u in game.cfg.units:
		if u.reach <= 26:
			continue
		if u.get("skirmish", false):
			check(u.speed > fastest_foot, "skirmish remains faster than foot melee " + u.id)
		else:
			check(u.speed < slowest_melee, "ordinary ranged remains catchable " + u.id)

func density_model() -> void:
	var game = Model.new(42)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.gold = [5000, 5000]
	check(game.buy(0, 0, Vector2i(12, 8)) == "", "buy dense guard")
	var company: Dictionary = game.armies[0][0]
	var dense_center: Vector2 = game.center(0, 0, company.cell)
	var dense_size: Vector2i = game.company_size(company)
	check(dense_size == Vector2i(2, 5), "dense footprint unchanged")
	check(game.toggle_density(0, company.id) == "", "toggle deployed guard to sparse")
	check(game.company_size(company) == Vector2i(3, 9), "sparse footprint expands by occupied intervals")
	var sparse_center: Vector2 = game.center(0, 0, company.cell, 0, 1)
	check(absf(sparse_center.x - dense_center.x) <= game.PITCH.x * 0.5 + 0.01 and absf(sparse_center.y - dense_center.y) <= game.PITCH.y * 0.5 + 0.01, "density keeps formation centre within half a cell")
	var dense := game.formation_offsets(0, 0, 0)
	var sparse := game.formation_offsets(0, 0, 1)
	check(sparse.size() == dense.size(), "density preserves model count")
	check(dense[0].distance_to(dense[1]) * 2.0 == sparse[0].distance_to(sparse[1]), "sparse spacing doubles")
	check(game.rotate_company(0, company.id) == "", "rotate sparse company")
	check(game.company_size(company) == Vector2i(9, 3), "rotation swaps sparse footprint")
	check(game.buy(1, 4, Vector2i(2, 8), 0, 1) == "", "buy sparse opposing cavalry")
	check(game.start(), "start sparse battle")
	var own = game.fighter(company.id)
	check(own.company.max_hp == game.unit(0).hp * 0.8, "sparse health penalty reaches simulation")
	check(own.company.men[0].hp == own.company.max_hp, "sparse soldiers start with adjusted health")
	var opponent: Dictionary = game.armies[1][0]
	check(game.fighter(opponent.id).company.max_hp == game.unit(4).hp * 0.8, "opposing sparse health matches")
	var expected := game.formation_offsets(0, 1, 1)
	var matches := true
	for i in expected.size():
		if own.company.men[i].pos.distance_to(own.company.center + expected[i]) > 0.01:
			matches = false
	check(matches, "sparse rotated simulation offsets match deployment")
	var target = game.fighter(opponent.id).company.men[0]
	game.fighter(opponent.id).company.armor = 0
	var damage: float = target.hp * 2.0
	game.sim.queue_damage(own.unit, target, damage)
	var before_hp: float = target.hp
	game.sim._apply_pending(game.fighter(opponent.id).company)
	var stats: Dictionary = game.sim.review_stats[own.unit]
	check(is_equal_approx(stats.damage_dealt, before_hp) and is_equal_approx(stats.overkill, before_hp), "resolved damage separates effective damage and overkill")

func splash_fixture(density: int) -> int:
	var game = Model.new(19)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.buy(0, 6, Vector2i(12, 4))
	game.buy(1, 0, Vector2i(2, 4), 0, density)
	game.start()
	var sim = game.sim
	for c in sim.army:
		c.speed = 0
	var source = sim.army[0].men[0]
	var target = sim.army[1].men[0]
	for m in sim.army[1].men:
		if m.pos.distance_squared_to(sim.army[1].center) < target.pos.distance_squared_to(sim.army[1].center):
			target = m
	source.pos = target.pos - Vector2(200, 0)
	sim._index()
	sim._strike(source, target, sim.army[0], 200)
	while not sim.missiles.is_empty():
		sim.tick += 1
		sim._resolve_missiles()
	return int(sim.review_stats[0].splash_hits)

func arrow_fixture(density: int) -> int:
	var game = Model.new(19)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.buy(0, 3, Vector2i(12, 4))
	game.buy(1, 1, Vector2i(2, 4), 0, density)
	game.start()
	var sim = game.sim
	for c in sim.army:
		c.speed = 0
	var source = sim.army[0].men[0]
	var target_company = sim.army[1]
	source.pos = target_company.center - Vector2(200, 0)
	var target = target_company.men[0]
	for m in target_company.men:
		if m.pos.distance_squared_to(target_company.center) < target.pos.distance_squared_to(target_company.center):
			target = m
	sim._index()
	sim._strike(source, target, sim.army[0], 200)
	while not sim.missiles.is_empty():
		sim.tick += 1
		sim._resolve_missiles()
	return target_company.men.filter(func(m): return sim.pending[m.id] > 0).size()

func review_read_only() -> void:
	var game = Model.new(11)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.buy(0, 3, Vector2i(8, 4))
	game.buy(1, 4, Vector2i(2, 4))
	check(Review.lines(game).is_empty(), "no report before combat")
	check(game.start(), "start review fixture")
	check(Review.lines(game)[0].contains("我方 1 队，敌方 1 队"), "no unsupported tactical advice")
	var enemy = game.fighters[1].company
	var alive = enemy.alive
	enemy.alive = 0
	check(Review.lines(game)[0].contains("我方 1 队，敌方 0 队"), "survivors for home")
	check(Review.lines(game, 1)[0].contains("我方 0 队，敌方 1 队"), "survivors for away")
	enemy.alive = alive
	game.sim.contact = 30
	game.sim.review_stats[0].precontact_shots = 48
	var before := JSON.stringify(game.sim.review_stats)
	var lines := Review.lines(game, 0)
	check(lines.size() == 1 and lines[0].contains("4.8 轮"), "review converts models into opening attack rounds")
	check(JSON.stringify(game.sim.review_stats) == before and lines == Review.lines(game, 0), "review is deterministic and read only")

func wire_density() -> void:
	var peer = Versus.new(0, [0, 0], 321, 0, false)
	var local = peer.draft()
	local.phase = "deploy"
	check(local.buy(0, 0, Vector2i(8, 5), 0, 1) == "", "local sparse draft")
	check(peer.lock_in(local), "lock sparse draft")
	check(peer.plan.units[0].size() == 5 and peer.plan.units[0][4] == 1, "wire plan carries density")
	check(peer._apply(0, peer.plan), "apply sparse local plan")
	check(int(peer.battle.armies[0][0].get("density", 0)) == 1, "applied company remains sparse")
	check(peer._apply(1, {"sold":-1, "tier":1, "units":[[0, 5, 4, 1, 1]]}), "apply canonical sparse peer plan")
	var applied: Dictionary = peer.battle.armies[1][0]
	check(applied.cell == Vector2i(5, 4), "wire uses canonical cell coordinates")
	check(not peer._apply(1, {"sold":-1, "tier":1, "units":[[0, 4, 4, 0, 2]]}), "reject invalid density value")
	check(peer.battle.start(), "start synchronized sparse battle")
	for side in 2:
		var c = peer.battle.sim.army[side]
		check(c.max_hp == peer.battle.unit(0).hp * 0.8 and c.men[0].hp == c.max_hp, "synchronized sparse health side %d" % side)

func faction_formations() -> void:
	var game = Model.new(42, true)
	var styles := {}
	var checked := 0
	for nation in game.cfg.factions.size():
		game.factions = [nation, nation]
		for kind in game.recruits(0):
			var unit: Dictionary = game.unit(kind)
			var style: String = unit.get("formation", "ranks")
			styles[style] = true
			for density in 2:
				for side in 2:
					var base: PackedVector2Array = game.formation_offsets(kind, 0, density, side)
					var turned: PackedVector2Array = game.formation_offsets(kind, 1, density, side)
					var span: Vector2 = Vector2(game.deployment_tiles(kind, 0, density)) * Vector2(game.deployment_tile()) * game.PITCH
					var area := Rect2(-span * 0.5, span).grow(-game.BattleRules.RADIUS)
					var total := Vector2.ZERO
					var valid := base.size() == int(unit.count) and turned.size() == base.size()
					for i in base.size():
						total += base[i]
						valid = valid and area.has_point(base[i]) and turned[i].is_equal_approx(Vector2(-base[i].y, base[i].x))
						for j in i:
							valid = valid and base[i].distance_to(base[j]) >= game.BattleRules.RADIUS * 2.0
					if not valid or total.length() > 0.001 or base != game.formation_offsets(kind, 0, density, side):
						check(false, "invalid slots %s side %d density %d" % [unit.id, side, density])
					checked += 1
	check(checked == 512 and styles.size() == 9, "all 128 rosters fit in both densities and orientations on both sides")
	var knights: PackedVector2Array = game.formation_offsets(31)
	check(knights.size() == 4 and knights[0].x > knights[1].x and knights[1].x == knights[2].x and knights[3].x < knights[2].x, "four horse diamond")
	var elephants: PackedVector2Array = game.formation_offsets(87)
	check(elephants.size() == 3 and elephants[0].x == elephants[1].x and elephants[1].x == elephants[2].x, "three elephant front")

func _init() -> void:
	faction_formations()
	speed_roles()
	density_model()
	var dense_hits := splash_fixture(0)
	var sparse_hits := splash_fixture(1)
	check(sparse_hits < dense_hits, "sparse formation reduces splash models at the same impact point (%d -> %d)" % [dense_hits, sparse_hits])
	var dense_arrow_hits := arrow_fixture(0)
	var sparse_arrow_hits := arrow_fixture(1)
	check(sparse_arrow_hits < dense_arrow_hits, "sparse formation reduces arrow area hits (%d -> %d)" % [dense_arrow_hits, sparse_arrow_hits])
	review_read_only()
	wire_density()
	print("Formation experiment failures: ", failures)
	quit(1 if failures else 0)
