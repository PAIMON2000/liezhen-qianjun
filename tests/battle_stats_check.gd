extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Counters = preload("res://src/unit_counters.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS ", message)
	else:
		push_error(message)
		failures += 1

func build_model(seed_value: int) -> Model:
	var model := Model.new(seed_value)
	model.phase = "deploy"
	model.tiers = [3, 3]
	model.gold = [100000, 100000]
	for side in 2:
		var picks: Array = []
		var arch_seen := {}
		for kind in model.recruits(side):
			var arch := str(model.unit(kind).get("type", model.unit(kind).id))
			if arch in ["guard", "pike", "rider", "archer", "crossbow", "greatsword", "catapult"] and not arch_seen.has(arch):
				arch_seen[arch] = true
				picks.append(kind)
		var placed := 0
		for kind in picks:
			for dx in 6:
				var cell := Vector2i(2 + (placed % 6) * 2 + dx % 2, 5 + model.DEPLOY_ROW_MARGIN + int(placed / 6))
				if model.buy(side, kind, cell):
					placed += 1
					break
		model.gold[side] = 0
	return model

func play(model: Model, probe_stats := false) -> Dictionary:
	check(model.start(), "model battle starts seed %d" % model.arena_seed)
	var guard := 0
	while model.phase == "battle" and guard < model.HZ * 200:
		model.step()
		guard += 1
		if probe_stats and guard % 15 == 0 and model.sim:
			model.sim.company_stats()
	return {"phase": model.phase, "summary": model.sim.summary() if model.sim else {}, "rows": model.sim.company_stats() if model.sim else []}

func sum_rows(rows: Array, side: int, key: String, only_misc := false) -> int:
	var out := 0
	for r in rows:
		if int(r.get("side", 0)) != side:
			continue
		if only_misc != bool(r.get("is_misc", false)):
			continue
		out += int(r.get(key, 0))
	return out

func main() -> void:
	var fixture := build_model(7341)
	fixture.versus = true
	check(fixture.start(), "attribution fixture")
	var sim = fixture.sim
	var defender = sim.army[sim.split]
	defender.armor = 0
	for heavy in 2:
		var victim = defender.men[heavy]
		victim.hp = 10
		sim.queue_damage(heavy, victim, 90, true)
		sim.queue_damage(1 - heavy, victim, 10)
		sim._apply_pending(defender)
		check(sim.stat_kills[heavy] == 1 and sim.stat_kills[1-heavy] == heavy, "largest contribution wins regardless of source index %d" % heavy)
		check(is_equal_approx(sim.review_stats[heavy].brace_damage, 9.0) and is_equal_approx(sim.review_stats[heavy].damage_dealt, sim.stat_dealt[heavy]) and is_equal_approx(sim.review_stats[heavy].overkill, 81.0 + heavy * 9), "review and rows agree on simultaneous damage %d" % heavy)
	var target = defender.men[2]
	target.hp = 150
	sim._index()
	sim.queue_damage(0, target, 10)
	preload("res://src/policy_siege.gd").new()._impact(sim, {"side":0, "source":"crowns", "goal":target.pos})
	sim._apply_pending(defender)
	check(is_equal_approx(sim.stat_misc[0], 50.4) and is_equal_approx(sim.stat_dealt[0], 20.0), "tower and company retain independent credit")
	sim._clear_damage_scratch()
	sim.pending.fill(0)
	target.hp = 12
	sim.queue_damage(0, target, 10)
	sim.queue_siege_damage(target, 50)
	sim._apply_pending(defender)
	check(is_equal_approx(sim.stat_misc[0], 60.4) and sim.stat_misc_kills[0] == 1 and sim.stat_kills[0] == 1, "mixed lethal siege hit splits excess and credits only the leading source")
	check(is_equal_approx(sim.review_stats[0].brace_damage, 9.0) and is_equal_approx(sim.stat_dealt[0], 22.0), "counter credit cannot leak across ticks")
	var tied = defender.men[3]
	tied.hp = 10
	sim.queue_damage(1, tied, 10)
	sim.queue_damage(0, tied, 10)
	sim._apply_pending(defender)
	check(sim.stat_kills[0] == 2 and sim.stat_kills[1] == 1, "equal contributions use stable roster order, independent of queue order")
	var ally = sim.army[0].men[0]
	sim.army[0].armor = 0
	ally.hp = 100
	sim.queue_damage(1, ally, 5)
	sim.queue_damage(sim.split, ally, 10)
	sim.queue_siege_damage(ally, 15)
	sim._apply_pending(sim.army[0])
	check(is_equal_approx(sim.stat_misc[1], 15.0) and is_equal_approx(sim.stat_ff[1], 2.5) and is_equal_approx(sim.stat_dealt[sim.split], 10.0) and is_equal_approx(sim.review_stats[0].damage_taken, 27.5), "right-side tower, enemy fire and half friendly fire stay separate")
	var a := play(build_model(7341), true)
	var b := play(build_model(7341), false)
	check(str(a.phase) == "result", "battle reaches result phase")
	check(JSON.stringify(a.summary) == JSON.stringify(b.summary), "company_stats probes do not change summary()")
	check(JSON.stringify(a.rows) == JSON.stringify(b.rows), "company stats deterministic across identical runs")
	var rows: Array = a.rows
	check(rows.size() >= 10, "company stats cover both armies (%d rows)" % rows.size())
	for side in 2:
		var taken := sum_rows(rows, side, "taken")
		var enemy_dealt := sum_rows(rows, 1 - side, "dealt", false)
		var friendly_ff := sum_rows(rows, side, "ff", false)
		var misc_in := sum_rows(rows, 1 - side, "dealt", true)
		var accounted := enemy_dealt + friendly_ff + misc_in
		check(taken > 100, "side %d received real damage (%d)" % [side, taken])
		check(absi(taken - accounted) <= maxi(8, int(taken * 0.03)), "side %d damage attribution conserves damage (%d taken vs %d accounted)" % [side, taken, accounted])
		var side_total := Counters.side_totals(rows, side)
		check(int(side_total.lost) > 0, "side %d casualty count positive" % side)
	var tips: Array = Counters.advice(rows, 0)
	check(tips.size() >= 2, "post-battle advice generated (%d lines)" % tips.size())
	var enemy_rows := Counters.rows_for_side(rows, 1, 0, 5)
	var enemy_mvp: String = str(enemy_rows.items[0].name)
	var enemy_tips: Array = Counters.advice(rows, 1)
	check(enemy_tips.size() > 0 and str(enemy_tips[0]).contains(enemy_mvp), "advice follows requested side (%s in %s)" % [enemy_mvp, enemy_tips])

	var model: Model = load_model_for_tags()
	check_glyphs_and_tags(model)

	var synthetic: Array = []
	for i in 12:
		synthetic.append({"index": i, "name": "测试%d" % i, "side": 0, "dealt": (12 - i) * 100, "taken": i * 50, "kills": 2, "lost": 3, "left": 10, "ff": 0, "threat": "", "is_misc": false})
	var p0 := Counters.rows_for_side(synthetic, 0, 0, 5)
	var p2 := Counters.rows_for_side(synthetic, 0, 99, 5)
	check(int(p0.pages) == 3 and p0.items.size() == 5, "pagination splits 12 rows into 3 pages")
	check(int(p2.page) == 2 and p2.items.size() == 2, "out-of-range page clamps to last page")
	check(int(p0.items[0].dealt) == 1200, "rows sorted by dealt descending")
	var tank := Counters.rows_for_side(synthetic, 0, 0, 5, "taken")
	check(int(tank.items[0].taken) == 550 and int(tank.items[0].index) == 11, "tank chart sorted by damage taken rather than output")

	print("Battle stats check failures ", failures)
	quit(1 if failures else 0)

func load_model_for_tags() -> Model:
	return Model.new(7)

func check_glyphs_and_tags(model: Model) -> void:
	var glyphs := FileAccess.get_file_as_string("res://tools/web/vendor/glyphs.txt")
	if glyphs == "":
		check(false, "glyphs.txt readable")
		return
	var missing := {}
	var non_empty_badges := 0
	for u in model.cfg.units:
		var info := Counters.profile(u)
		var b: Array = info.badges
		if b.size() >= 1 and b.size() <= 3:
			non_empty_badges += 1
		for tag in b:
			if tag.length() < 1 or tag.length() > 4:
				check(false, "badge length %s for %s" % [tag, u.name])
		if str(info.strong) == "" or str(info.weak) == "":
			check(false, "strong/weak text present for %s" % u.name)
		var sample := str(info.strong) + str(info.weak) + "|".join(b)
		for ch in sample:
			if not glyphs.contains(ch):
				missing[ch] = true
	check(non_empty_badges == model.cfg.units.size(), "all %d units have 1-3 role badges" % model.cfg.units.size())
	check(missing.is_empty(), "all badge/counter strings exist in font subset %s" % str(missing.keys()))

	var by_id := {}
	for u in model.cfg.units:
		if not by_id.has(str(u.id)):
			by_id[str(u.id)] = u
	check(Counters.badges(by_id.get("pike", {})).has("反骑"), "pike carries anti-cavalry badge")
	check(Counters.badges(by_id.get("catapult", {})).has("对群"), "catapult carries crowd badge")
	check(Counters.badges(by_id.get("guard", {})).has("挡箭"), "guard carries arrow-shield badge")

func _init() -> void:
	main()
