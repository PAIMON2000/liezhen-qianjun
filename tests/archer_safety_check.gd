extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const SEEDS = [42, 1221, 505, 344, 719, 930, 1304, 8001, 964, 477, 343, 221]
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func match_for(seed_id: int) -> Model:
	var game := Model.new(seed_id)
	game.phase = "deploy"
	game.versus = true
	game.tiers = [3, 3]
	game.gold = [360, 360]
	for side in 2:
		var shield := 21 if side == 0 else game.COLS - 2 - 21
		var bow := 16 if side == 0 else game.COLS - 2 - 13
		check(game.buy(side, 0, Vector2i(shield, 14)) == "", "shield")
		check(game.buy(side, 3, Vector2i(bow, 14)) == "", "bow")
	check(game.start(), "start")
	return game

func check_selection() -> void:
	var game := match_for(42)
	var sim = game.sim
	check(not sim.archer_friendly_risk(1, 2), "no allies at initial impact")
	check(not sim.archer_friendly_risk(-1, 2), "invalid selection")
	while game.tick < 150:
		game.step()
	check(sim.archer_friendly_risk(1, 2), "left bow risks hitting friendly shields")
	check(sim.archer_friendly_risk(3, 0), "right bow risks hitting friendly shields")
	check(not sim.archer_friendly_risk(0, 2), "no bow warning on melee")
	var c = sim.army[1]
	var enemy = sim.army[2]
	var spread := maxf(12.0, enemy.extent * 0.65)
	var state: int = sim.rng.state
	var improved := false
	for man in c.men:
		var selected: Vector2 = sim._safe_arrow_center(man, c, enemy, spread)
		if selected == enemy.center:
			continue
		improved = true
		var base: Vector2 = sim._arrow_estimate(man, c, enemy.center, spread, c.power)
		var safe: Vector2 = sim._arrow_estimate(man, c, selected, spread, c.power)
		check(safe.y < base.y and safe.x >= base.x * 0.8, "avoid allies without wasting arrows")
		check(man.pos.distance_to(selected) <= c.reach, "alternate aim in range")
		c.focus = 2
		check(sim._safe_arrow_center(man, c, enemy, spread) == enemy.center, "honor focus")
		c.focus = -1
		c.kind = "reiter"
		check(sim._safe_arrow_center(man, c, enemy, spread) == enemy.center, "mounted bows unchanged")
		c.kind = "archer"
	check(improved, "at least one improved aim in melee")
	enemy.concealed = true
	check(not sim.archer_friendly_risk(1, 2), "do not preview concealed enemies")
	check(sim._arrow_estimate(c.men[0], c, enemy.center, spread, c.power).x == 0.0, "ignore concealed defenders")
	check(sim.rng.state == state, "queries and scoring use no random draws")

func check_volley() -> void:
	# 盾弓布局回归基线，前 20 秒旧版 12 种子的均值。两个阵营均使用正式规则。
	var friendly := 0.0
	var dealt := 0.0
	for seed_id in SEEDS:
		var game := match_for(seed_id)
		var sim = game.sim
		var shots := 0
		var last := 0
		while game.phase == "battle" and game.tick < 20 * sim.hz:
			game.step()
			if sim.review_stats[1].shots > shots:
				if shots == 0:
					check(game.tick <= 10 + 0.5 * sim.hz, "first shot, seed %s" % seed_id)
				shots = sim.review_stats[1].shots
				last = game.tick
			if game.tick - last > 3 * sim.hz:
				check(false, "stopped firing, seed %s" % seed_id)
				break
		check(game.tick == 20 * sim.hz, "full window")
		friendly += sim._pairs[sim.team_count]
		dealt += sim.stat_dealt[1]
	friendly /= SEEDS.size()
	dealt /= SEEDS.size()
	print("20s average damage to allies ", friendly, ", to enemies ", dealt)
	check(friendly <= 847.57 * 0.7, "reduce friendly damage by 30%")
	check(dealt >= 232.82 * 0.9, "retain 90% of damage to enemies")

func _init() -> void:
	check_selection()
	check_volley()
	print("Archer safety failures ", failures)
	quit(1 if failures else 0)
