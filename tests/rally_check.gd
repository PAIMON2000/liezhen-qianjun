extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures = 0

func check(ok:bool, label:String):
	if ok: print("PASS ",label)
	else:
		push_error(label)
		failures += 1

const PINNED := {1: [24, 6, 16], 3: [24, 8, 14], 4: [15, 5, 20], 6: [4, 2, 30]}

func pair(kind:int, reserve:bool = false, enemy_reserve:bool = false):
	var g = Model.new(42)
	g.phase = "deploy"
	g.tiers = [3,3]
	# Pin squad geometry to the headcounts asserted by the rout/rally fixtures.
	if kind in PINNED:
		var p: Array = PINNED[kind]
		g.unit(kind).count = p[0]
		g.unit(kind).files = p[1]
		g.unit(kind).spacing = p[2]
		g.footprints[kind] = Vector2i(int(p[0] / p[1]), p[1])
	for side in 2:
		g.buy(side,kind,Vector2i(12 if side == 0 else 2,6))
	if reserve:
		g.buy(0,0,Vector2i(12,16))
	if enemy_reserve:
		g.buy(1,0,Vector2i(2,16))
	g.gold = [0,0]
	g.start()
	return g

func leave(c, count:int):
	for i in range(count,c.men.size()): c.men[i].hp = 0
	c.alive = count

func check_scattered_pursuit() -> void:
	for mode in ["protected focus", "protected order", "vulnerable focus", "vulnerable order", "vulnerable auto"]:
		var g = pair(4, false, true)
		var s = g.sim
		if s.army.size() != 3:
			check(false, "pursuit fixture needs standing enemy reserve")
			return
		s.features = null
		s.tick = 160
		var c = s.army[0]
		var enemy = s.army[1]
		var reserve = s.army[2]
		var center := Vector2(450, 300)
		for k in 3:
			var team = s.army[k]
			leave(team, 2 if k == 1 else 1)
			team.never_rout = true
			team.center = center if k < 2 else center + Vector2(200, 0)
			team.slot_center = Vector2.ZERO
			for i in team.alive:
				var m = team.men[i]
				m.hp = 10000
				m.pos = team.center + (Vector2(0, 85 if i == 0 else -85) if k == 1 else Vector2.ZERO)
				m.last_pos = m.pos
				m.move_from = m.pos
				m.slot = Vector2.ZERO
		c.speed = 44.0
		enemy.speed = 24.0
		reserve.speed = 0.0
		enemy.extent = 85.0
		var protected: bool = mode.begins_with("protected")
		enemy.routed = s.tick if protected else s.tick - roundi(s.protect_seconds(enemy) * s.hz)
		enemy.first_rout = enemy.routed
		if mode.ends_with("focus"): c.focus = 1
		elif mode.ends_with("order"): c.orders.append(Model.Battle.Order.new(enemy.center, 1))
		c.men[0].pos += Vector2(0.4, 0)
		c.center = c.men[0].pos
		var start_gap: float = c.center.distance_to(enemy.men[0].pos)
		var previous_dir := Vector2.ZERO
		var reversals := 0
		var locked := -1
		var stable := true
		for i in 24:
			s.step()
			if i == 0: locked = c.pursuit_man
			stable = stable and c.pursuit_man == locked
			if previous_dir.dot(c.advance_dir) < -0.5: reversals += 1
			previous_dir = c.advance_dir
		var gap: float = c.center.distance_to(enemy.men[0].pos)
		print("pursuit ", mode, ": reversals=", reversals, " gap=", snappedf(start_gap, 0.1), " -> ", snappedf(gap, 0.1))
		check(locked == enemy.men[0].id and stable and reversals == 0 and gap < start_gap - 15.0, "scattered pursuit closes on a stable runner: " + mode)
		if protected:
			# Once caught, a protected runner must not cause the pursuer to walk
			# through its position and turn back every simulation step.
			enemy.speed = 0.0
			enemy.men[0].pos = c.center + Vector2(0, 2)
			var caught_position: Vector2 = c.center
			var caught_face: Vector2 = c.men[0].face
			for i in 12: s.step()
			check(c.center.distance_to(caught_position) < 0.01 and c.men[0].face.is_equal_approx(caught_face) and enemy.men[0].hp == 10000, "caught protected runner causes no oscillation or damage: " + mode)
			enemy.men[0].pos = c.center + Vector2(0, 50)
		# The other runner becoming closer must not change the chosen runner.
		enemy.men[1].pos = c.center + Vector2(0, 2)
		s._orders()
		check(c.pursuit_man == locked, "nearer runner does not steal the pursuit: " + mode)
		# The lock follows a living target and is released on death and rally.
		enemy.men[0].hp = 0
		enemy.alive = 1
		s._orders()
		check(c.pursuit_man == enemy.men[1].id, "dead runner is replaced: " + mode)
		enemy.routed = -1
		s._orders()
		check(c.pursuit_man == -1, "rallied company restores ordinary targeting: " + mode)
		# Ground orders continue to use their own destinations even near routers.
		enemy.routed = s.tick
		c.focus = -1
		c.orders.clear()
		var waypoint: Vector2 = c.center + Vector2(100, 0)
		c.orders.append(Model.Battle.Order.new(waypoint))
		s._orders()
		check(c.pursuit_man == -1 and s.movement_goal(c) == waypoint, "ground order overrides scattered pursuit: " + mode)

func check_standoffs() -> void:
	var g = pair(4)
	var s = g.sim
	s.features = preload("res://src/field_features.gd").new(0)
	s.features.WOODS = [s.bounds]
	s.features.refresh(s)
	check(s.army.all(func(c): return c.concealed), "both sides start hidden")
	for i in s.SEEK_SECONDS * s.hz:
		if g.phase != "battle": break
		g.step()
	check(s.contact >= 0 and s.contact < 90 * s.hz, "hidden armies search last known positions and meet before forced reveal")
	for i in 60 * s.hz:
		if g.phase != "battle": break
		g.step()
	check(g.phase == "result" and s.result != s.STALEMATE, "hidden armies fight to a decisive result")

	g = pair(6)
	s = g.sim
	# Keep both out of range and unable to make any progress.
	for c in s.army:
		c.speed = 0
		c.reach = 10
	var warned := false
	for i in s.STALEMATE_SECONDS * s.hz:
		if g.phase != "battle": break
		if s.stalemate_seconds_left() == 15: warned = true
		g.step()
	check(warned and g.phase == "result" and s.result == s.STALEMATE and g.remaining() == [1, 1], "warn before resolving a true deadlock")

func _init():
	check_scattered_pursuit()
	check_standoffs()
	var g = pair(4,true)
	var s = g.sim
	var c = s.army[0]
	var n = s.army[s.split]
	n.speed = 0
	var id = g.fighters[0].id
	leave(c,4)
	g.step()
	check(c.routed < 0 and c.morale <= s.shake,"four of fifteen riders are shaken")
	g.order(0,id,c.center+Vector2(200,0))
	leave(c,3)
	c.men[0].hp = 17
	c.men[0].cool = 100
	g.step()
	var start = s.tick
	var x = c.center.x
	var cp0 = g.cp[0]
	var enemy_id := -1
	for f in g.fighters:
		if f.company == n: enemy_id = f.id
	check(c.routed == start and c.orders.is_empty() and g.phase == "battle","breaking clears locked routes while a friendly company stands")
	check(not g.order(0,id,Vector2.ZERO) and g.cp[0] == cp0,"no commands or charges while routing")
	var ecp = g.cp[1]
	check(enemy_id >= 0 and not g.order(1,enemy_id,c.center,false,id) and g.cp[1] == ecp,"cannot lock protected routing target")
	for i in 2*s.hz: g.step()
	check(c.center.x < x-40 and s.is_fleeing(c) and not s.targetable(c),"two seconds of protected retreat at march pace")
	check(s.live.all(func(m): return m.unit != 0),"protected rout is absent from collision and targeting grid")
	for i in 3*s.hz-1: g.step()
	check(s.tick == start+5*s.hz-1 and s.is_fleeing(c) and c.routed == start,"still protected just before five seconds")
	g.step()
	check(not s.is_fleeing(c) and s.targetable(c) and c.routed == start,"vulnerable after five seconds without recovering yet")
	g.step()
	check(s.live.any(func(m): return m.unit == 0),"vulnerable routers re-enter live grid")
	while s.tick < start + roundi(s.rally_seconds(c)*s.hz):
		g.step()
	check(c.routed < 0 and c.morale == 1 and c.alive == 3 and c.men[0].hp == 17 and c.men[0].cool == 100,"rally when morale recovers without healing")
	check(c.men.all(func(m): return m.swing < start) and c.men[0].run_up == 0 and s.summary().teams[0].rout == start,"no strike back, free charge or repeat first rout")
	var cp_before = g.cp[0]
	check(g.order(0,id,n.center) and g.cp[0] == cp_before-1,"commands resume after rally")
	leave(c,1)
	g.step()
	check(c.routed < 0 and c.target >= 0 and s.live.any(func(m): return m.unit == 0),"rallied company reacquires without another rout")

	# 锁定目标所在一方仍有未溃退友军时，追兵继续追杀溃兵。
	g = pair(4, false, true)
	s = g.sim
	var stand = s.army[s.split + 1]
	stand.never_rout = true
	stand.speed = 0
	var far := Vector2(s.bounds.end.x - 80, s.bounds.end.y - 80)
	stand.center = far
	for m in stand.men:
		m.pos = far + m.slot * 2
		m.last_pos = m.pos
	var a = s.army[0]
	var r = s.army[s.split]
	r.morale_recovery = 0.05
	var a_fid := -1
	var r_fid := -1
	for f in g.fighters:
		if f.company == a: a_fid = f.id
		elif f.company == r: r_fid = f.id
	var rp = Vector2(600,300)
	r.center = rp
	var ri = 0
	for m in r.men:
		m.pos = rp + Vector2(ri%3*12, ri/3*12)
		m.last_pos = m.pos
		ri += 1
	var ap = Vector2(568,300)
	a.center = ap
	var ai = 0
	for m in a.men:
		m.pos = ap + Vector2(ai%3*12, ai/3*12)
		m.last_pos = m.pos
		ai += 1
	check(g.order(0,a_fid,r.center,false,r_fid),"initial lock order on enemy")
	leave(r,3)
	g.step()
	var r_hp := 0.0
	for m in r.men: r_hp += maxf(0,m.hp)
	check(r.routed >= 0 and (a.focus == r_fid or a.orders.any(func(o): return o.target == r_fid)),"pursuer keeps target lock or order on routing enemy")
	for i in 5*s.hz-1: g.step()
	var hp_mid := 0.0
	for m in r.men: hp_mid += maxf(0,m.hp)
	check(r.alive == 3 and is_equal_approx(hp_mid,r_hp),"protected router takes no damage during first five seconds")
	for i in 15*s.hz: g.step()
	check(r.alive < 3 or r_hp - r.men.reduce(func(acc,m): return acc+maxf(0,m.hp),0.0) > 0,"pursuer runs down vulnerable router and deals damage")
	var r_swings := 0
	for m in r.men:
		if m.swing >= 0 and m.swing > s.tick - 15*s.hz: r_swings += 1
	check(r_swings == 0,"vulnerable router never fights back while chased")

	# 一方所有存活部队均处于溃退且未完成重整时立即判负，幸存溃兵保留在结算中。
	g = pair(4)
	s = g.sim
	leave(s.army[0],3)
	leave(s.army[1],1)
	s.army[1].first_rout = 0
	g.step()
	check(g.phase == "result" and s.army[0].routed >= 0 and s.army[0].alive == 3 and s.counts == [3,1],"full rout with living men ends the battle without wiping them out")
	check(g.outcome == 1 and s.winner == 1 and g.life[0] == 9,"fully routed side loses even while its routers survive")

	# 恢复完成当 tick 归队且不会立即二次溃退，也不会触发全溃判负。
	g = pair(4,true)
	s = g.sim
	leave(s.army[0],3)
	s.army[1].morale_recovery = 0.1
	s.army[1].routed = s.tick - roundi(s.rally_seconds(s.army[1])*s.hz)
	s.army[1].first_rout = s.army[1].routed
	g.step()
	check(s.army[0].routed >= 0 and s.army[1].routed < 0 and s.army[1].morale == 1.0 and g.phase == "battle","same-tick rally restores full morale and prevents full-rout defeat")

	# 双方同时全部溃退时平局，不扣生命。
	g = pair(1)
	s = g.sim
	for k in 2:
		c = s.army[k]
		leave(c,6)
		c.center = Vector2(s.bounds.position.x+60 if k == 0 else s.bounds.end.x-60, c.center.y)
		for m in c.men:
			m.pos.x = s.bounds.position.x+6 if k == 0 else s.bounds.end.x-6
	g.step()
	check(g.phase == "result" and s.army[0].routed >= 0 and s.army[1].routed >= 0 and s.counts == [6,6] and s.winner == -1 and g.outcome == -1 and g.life == [10,10],"simultaneous full rout draws immediately without life loss")
	check(s.live.all(func(m): return s.bounds.has_point(m.pos)),"survivors remain within bounds")

	# 永不溃退兵种低于阈值也不溃退，士气不掉。
	g = pair(4)
	s = g.sim
	c = s.army[0]
	c.never_rout = true
	leave(c,2)
	g.step()
	check(c.routed < 0 and is_equal_approx(c.morale,1.0) and g.phase == "battle","never-rout unit fights on at full morale below threshold")

	g = pair(3,true)
	s = g.sim
	c = s.army[0]
	c.morale_recovery = 0.25
	leave(c,6)
	c.evade_ticks = 1
	c.safe_ticks = s.hz
	g.step()
	for i in roundi(s.rally_seconds(c)*s.hz): g.step()
	check(c.routed < 0 and c.fallback and c.safe_ticks == 0,"rally does not skip ranged recovery")
	g = pair(4)
	leave(g.sim.army[0],0)
	leave(g.sim.army[1],0)
	g.step()
	check(g.phase == "result" and g.outcome == -1 and g.life == [10,10], "simultaneous total wipeout draws without life loss")
	g = pair(6)
	leave(g.sim.army[0],0)
	g.step()
	check(g.phase == "result" and g.sim.rout < 0 and g.outcome == 1,"no rally after a total wipeout")
	# Routers fan out individually instead of reversing as one rigid block, deterministically.
	var rout_runs := []
	for run in 2:
		var rg = Model.new(42)
		rg.phase = "deploy"
		rg.tiers = [3,3]
		rg.buy(0, 4, Vector2i(12, 6))
		rg.buy(0, 0, Vector2i(12, 16))
		rg.buy(1, 0, Vector2i(2, 6))
		rg.start()
		var rs = rg.sim
		var rc = rs.army[0]
		var foe = rs.army[rs.split]
		foe.speed = 0
		for m in foe.men:
			m.pos += Vector2(260, 0)
		foe.center += Vector2(260, 0)
		rc.morale_base = float(rc.alive) / (rs.threshold * 0.85)
		var start_positions := {}
		for pm in rc.men:
			if pm.hp > 0: start_positions[pm.id] = pm.pos
		for i in 30:
			rs.step()
		var mean_disp := Vector2.ZERO
		var displacements := []
		var all_in_bounds := true
		for rm in rc.men:
			if rm.hp <= 0 or not start_positions.has(rm.id): continue
			if not rs.bounds.grow(0.1).has_point(rm.pos): all_in_bounds = false
			var disp: Vector2 = rm.pos - start_positions[rm.id]
			displacements.append(disp)
			mean_disp += disp
		check(rs.result == "", "battle stays live while reserve company stands")
		var avg_disp: Vector2 = mean_disp / maxi(1, displacements.size())
		var variance := 0.0
		for d in displacements:
			variance += (d - avg_disp).length_squared()
		var dispersion := sqrt(variance / maxf(1.0, float(displacements.size())))
		var positions := []
		for rm2 in rc.men:
			if rm2.hp > 0: positions.append(rm2.pos)
		rout_runs.append([positions.hash(), rc.routed, rc.alive])
		if run == 0:
			print("rout displacement dispersion px ", snappedf(dispersion, 0.1))
			check(all_in_bounds, "all fleeing men stay inside bounds")
			check(rc.routed >= 0 and dispersion > 6.0, "routers diverge individually instead of uniform retreat")
	check(rout_runs[0] == rout_runs[1], "scattered rout is deterministic across identical runs")

	print("FAILURES ",failures)
	quit(1 if failures else 0)
