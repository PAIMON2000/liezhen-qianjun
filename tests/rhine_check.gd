extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures = 0

func check(ok: bool, label: String):
	if ok: print("PASS ",label)
	else:
		push_error(label)
		failures += 1

# Original [count, files, spacing] kept fixed so combat-mechanics fixtures stay calibrated.
const PAIR_PIN := {
	1: [24, 6, 16], 3: [24, 8, 14], 4: [15, 5, 20], 7: [36, 9, 15],
	8: [28, 7, 16], 10: [28, 7, 17], 11: [18, 6, 19], 12: [15, 5, 23],
	13: [20, 5, 17], 14: [3, 3, 30],
}

func pair(left: int,right: int,reserve: bool = false):
	var g = Model.new(1222)
	g.factions = [1,int(right >= 7)]
	g.gold = [1000, 1000]
	g.phase = "deploy"
	g.tiers = [3,3]
	g.cfg.command_points = 4
	for k in [left, right]:
		if k in PAIR_PIN:
			var p: Array = PAIR_PIN[k]
			g.unit(k).count = p[0]
			g.unit(k).files = p[1]
			g.unit(k).spacing = p[2]
			g.footprints[k] = Vector2i(int(p[0] / p[1]), p[1])
	g.buy(0,left,Vector2i(12,6))
	g.buy(1,right,Vector2i(2,6))
	if reserve:
		for y in range(14, 28):
			if g.placement_error(0, 7, Vector2i(12, y)) == "":
				g.buy(0,7,Vector2i(12,y))
				break
	g.start()
	return g

func openings():
	for i in 3:
		var g = Model.new(1300+i)
		g.factions = [1,1]
		g.enable_policies()
		check(g.choose_opening(i) and g.gold[0] == [260,280,245][i],"Rhine preset %d" % i)
		check(g.buy(0,1,Vector2i.ZERO) != "" and not g.unlocked(1,3),"no cross-faction purchases")
		if i == 0:
			var opening_gold: int = g.gold[0]
			var player_tech: int = g.upgrade_cost(0)
			check(g.upgrade(0) and g.gold[0] == opening_gold - player_tech,"first round mobilization payment")
			var shooter_price: int = g.price(0,12)
			var remaining: int = g.gold[0]
			check(remaining < shooter_price and g.buy(0,12,Vector2i(12,6)) != "" and g.gold[0] == remaining,"mounted shooter waits for sufficient gold")
			g.gold[0] = shooter_price
			check(g.buy(0,12,Vector2i(12,6)) == "" and g.gold[0] == 0,"mounted shooter purchase at full price")
		var tech_cost := g.upgrade_cost(1)
		g.start()
		var spent = tech_cost if g.tiers[1] == 2 else 0
		for c in g.armies[1]: spent += int(g.unit(c.kind).cost)
		check(g.armies[1].all(func(c): return c.kind >= 7 and g.unlocked(1,c.kind)) and g.gold[1]+spent == 550,"Rhine AI uses its own roster and budget")
	var ai = Model.new(42)
	ai.factions = [0,1]
	ai.choose_opening(0)
	ai._bot_recruit()
	for i in range(2,7):
		ai.phase = "result"
		check(ai.advance() and ai.round_no == i, "Rhine AI receives round income")
		ai._bot_recruit()
	check(ai.tiers[1] == 3 and ai.armies[1].any(func(c): return c.kind in [13,14]),"AI saves for a Rhine elite")

func skirmish():
	var g = pair(12,1,true)
	var sim = g.sim
	var c = sim.army[0]
	var enemy = sim.army[sim.split]
	# Sustain pursuit longer than a normal retreat, including the reload cycle.
	for unit in [c,enemy]:
		var pos = Vector2(400 if unit == c else 470,300)
		unit.center = pos
		for m in unit.men:
			m.pos = pos + m.slot * unit.axis.x
			m.last_pos = m.pos
			m.hp = 5000
	enemy.speed = c.speed
	sim.step()
	check(c.evade_ticks == 1 and c.center.x < 400 and not sim.missiles.is_empty(),"first shot survives its launch tick while retreating")
	var shots = 0
	for i in 6*sim.hz:
		sim.step()
		for s in sim.missiles:
			if s.unit == 0 and s.launch == sim.tick and c.evade_ticks > 0 and s.straight: shots += 1
	check(c.evade_ticks > 4*sim.hz and shots > 0 and not c.fallback and c.safe_ticks == 0,"sustained mobile fire beyond four seconds")
	check(enemy.men.any(func(m): return m.hp < 5000) and c.men.all(func(m): return m.melee_cool == 0),"projectiles land, no melee attacks")
	check(g.order(0,g.fighters[0].id,c.center+Vector2(0,180)),"command during auto-evade")
	for m in c.men: m.cool = 0
	sim.step()
	check(c.evade_ticks == 0 and not c.orders.is_empty() and sim.missiles.any(func(s): return s.launch == sim.tick),"shoot during manual movement")
	c.orders.clear()
	sim.step()
	c.morale_recovery = 0.25
	for i in range(3,c.men.size()): c.men[i].hp = 0
	c.alive = 3
	sim.step()
	check(c.routed >= 0 and not c.fallback,"no melee switch on rout")
	for i in roundi(sim.rally_seconds(c)*sim.hz)+2: sim.step()
	check(c.routed < 0 and not c.fallback and c.safe_ticks == 0,"return as a mounted shooter")

func crossbow_lane():
	var g = Model.new(1222)
	g.phase = "deploy"
	g.factions = [1,0]
	g.buy(0,9,Vector2i(8,6))
	g.buy(0,9,Vector2i(12,6))
	g.buy(1,1,Vector2i(2,6))
	g.start()
	var sim = g.sim
	var c = sim.army[0]
	c.ballistic_spread = 0
	var shooter = c.men[0]
	var same = c.men[1]
	var other = sim.army[1].men[0]
	var target = sim.army[2].men[0]
	shooter.pos = Vector2(200,300)
	same.pos = Vector2(230,300)
	other.pos = Vector2(270,300)
	target.pos = Vector2(350,300)
	sim.live.assign([shooter,same,other,target])
	check(c.reach == 300 and c.interval == roundi(g.unit(9).period*sim.hz),"updated burgher stats")
	sim._strike(shooter,target,c,150)
	check(sim.missiles.is_empty(),"another company of the same type still blocks aim")
	other.pos.y += 30
	sim._strike(shooter,target,c,150)
	check(sim.missiles.size() == 1,"aim through the shooter's own company")
	for i in 5:
		sim.tick += 1
		sim._resolve_missiles()
	check(sim.pending[same.id] == 0 and sim.pending[target.id] > 0,"bolt crosses own ranks in flight")
	sim._strike(shooter,target,c,150)
	other.pos.y -= 30
	for i in 5:
		sim.tick += 1
		sim._resolve_missiles()
	check(sim.pending[other.id] > 0 and sim.friendly_hits == 1,"another company can walk into a live bolt")
	var pair_game = pair(7,3)
	var militia = pair_game.sim.army[0]
	check(militia.men[0].hp == pair_game.unit(7).hp and is_equal_approx(militia.arrow_shield*sim.BLOCK_FRONT,0.45) and is_equal_approx(militia.shield*sim.MELEE_FRONT,0.105),"militia block improved without changing melee resistance")
	check(int(g.unit(12).count) == g.formation_offsets(12).size() and int(g.unit(12).count) == 6,"mounted shooter squad count and formation")

func specialty():
	for kind in [8,10]:
		var match_game = pair(kind,4)
		for i in 20*match_game.HZ:
			match_game.sim.step()
			if match_game.sim.counters > 0: break
		check(match_game.sim.counters > 0,"automatic brace %d" % kind)
	var sim = pair(14,7).sim
	sim.army[0].ballistic_spread = 0
	sim.army[1].armor = 0
	var gun = sim.army[0].men[0]
	gun.pos = Vector2(100,300)
	sim.live.append(gun)
	for i in 6:
		var target = sim.army[1].men[i]
		target.pos = Vector2(140+i*13,300)
		sim.live.append(target)
	sim._strike(gun,sim.live[1],sim.army[0],40)
	var damage = sim.missiles[0].power
	for i in 5:
		sim.tick += 1
		sim._resolve_missiles()
	check(is_equal_approx(sim.pending[sim.live[1].id],damage) and sim.live.slice(2,7).all(func(m): return sim.pending[m.id] == 0),"cannon explodes on the first body without piercing")
	sim = pair(11,7).sim
	sim.army[1].armor = 0
	var a = sim.army[0].men[0]
	var b = sim.army[1].men[0]
	var nearby = sim.army[1].men[1]
	sim._index()
	sim._strike(a,b,sim.army[0],14)
	check(sim.pending[b.id] > 0 and is_equal_approx(sim.pending[nearby.id],sim.pending[b.id]*0.5) and sim.pending[a.id] == 0,"greatsword cleave")
	var duel = pair(13,10)
	while duel.phase == "battle": duel.step()
	check(duel.outcome == 0 and duel.sim.counts[0] >= 10,"imperial guard outmatches professional infantry")

func _init():
	openings()
	crossbow_lane()
	skirmish()
	specialty()
	print("FAILURES ",failures)
	quit(1 if failures else 0)
