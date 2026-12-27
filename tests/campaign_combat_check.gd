extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures = 0

func check(ok:bool,label:String):
	if ok: print("PASS ",label)
	else:
		push_error(label)
		failures += 1

# Set up one soldier on each side and one optional bystander. No extra
# recruits, orders, or GUI are involved in the contact / projectile tests.
func duel(attacker:int,defender:int,faction:int=0,right_faction:int=-1):
	var g = Model.new(42)
	g.factions[0] = faction
	if right_faction >= 0:
		g.factions[1] = right_faction
	g.phase = "deploy"
	g.tiers = [3,3]
	g.gold = [int(g.unit(attacker).cost), int(g.unit(defender).cost)]
	g.buy(0,attacker,Vector2i(12,6))
	g.buy(1,defender,Vector2i(2,6))
	g.start()
	var sim = g.sim
	sim.tick = 10
	for k in 2:
		var c = sim.army[k]
		c.center = Vector2(450+k*13,300)
		c.armor = 0
		c.ballistic_spread = 0
		for m in c.men:
			m.hp = 0
		var m = c.men[0]
		m.hp = 200
		m.pos = c.center
		m.last_pos = m.pos
		m.facing_at_start = c.axis
		c.alive = 1
		sim.live.append(m)
	return sim

func damage(kind:int,facing:Vector2,charged:bool=false,braced:bool=false) -> Array:
	var sim = duel(4,kind)
	var m = sim.live[0]
	var n = sim.live[1]
	n.facing_at_start = facing
	sim.army[1].braced = braced
	m.run_up = sim.RUN_UP if charged else 0
	sim._strike(m,n,sim.army[0],13)
	return [sim.pending[n.id],sim.pending[m.id],m.run_up]

class BendAt:
	var blocked: Vector2

	func bend(a:Vector2, b:Vector2, _margin:float) -> Vector2:
		return a + Vector2.UP * 50 if b.is_equal_approx(blocked) else b

func charge_axis_tests():
	for reason in ["direct","brace","hidden","short","oblique","unready","passing","turning"]:
		var sim = duel(4,1)
		var c = sim.army[0]
		var enemy = sim.army[1]
		enemy.center = c.center + Vector2(40, 5)
		enemy.men[0].pos = enemy.center
		enemy.can_brace = reason == "brace"
		enemy.concealed = reason == "hidden"
		var point: Vector2 = c.center + Vector2(160,0)
		if reason == "short": point = c.center + Vector2(35,0)
		if reason == "oblique":
			enemy.center = c.center + Vector2(20,10)
			enemy.men[0].pos = enemy.center
		c.orders.append(Model.Battle.Order.new(point))
		c.men[0].run_up = 0.0 if reason == "unready" else sim.RUN_UP
		c.men[0].moving = true
		c.men[0].face = Vector2.RIGHT
		c.men[0].last_pos = c.center - Vector2.RIGHT * c.speed / sim.hz
		if reason == "passing":
			c.charge_through_ticks = 2
			c.charge_through_dir = Vector2.RIGHT
		if reason == "turning":
			c.charge_turn_ticks = 1
			c.charge_turn_dir = Vector2.RIGHT
		sim._orders()
		var expected := Vector2.RIGHT.rotated(Model.Battle.AXIS_TURN) if reason == "direct" else Vector2.RIGHT
		check(c.axis.is_equal_approx(expected) and c.advance_dir == Vector2.RIGHT and c.orders[0].point == point,
			"ground charge turns once and preserves route " + reason)
	for reason in ["centered","small_angle","off_center","short_pass","bend","blocked_exit"]:
		var sim = duel(4,1)
		var c = sim.army[0]
		var enemy = sim.army[1]
		c.trample = true
		var offset := Vector2(40,5)
		if reason == "small_angle": offset.y = 1
		if reason == "off_center": offset.y = 12
		enemy.center = c.center + offset
		var point: Vector2 = c.center + Vector2(60 if reason == "short_pass" else 250,0)
		c.orders.append(Model.Battle.Order.new(point))
		c.orders.append(Model.Battle.Order.new(point + Vector2.UP * 100))
		c.advance_dir = Vector2.RIGHT
		c.axis = Vector2.RIGHT
		if reason in ["bend","blocked_exit"]:
			sim.features = BendAt.new()
			sim.features.blocked = enemy.center if reason == "bend" else c.center + offset.normalized() * (offset.length() + c.speed * sim.CHARGE_THROUGH_SECONDS)
		sim._align_ground_charge(c,enemy,offset.normalized())
		var expected := offset.normalized() if reason == "centered" else Vector2.RIGHT
		check(c.advance_dir.is_equal_approx(expected) and c.orders.size() == 2 and c.orders[0].point == point,
			"trample keeps waypoints and respects corridor " + reason)
		if reason == "bend": check(c.axis == Vector2.RIGHT,"no assisted turn around a wall")

# Keep the target alive through all three simultaneous elephant impacts so
# the route test observes the waypoint before the battle ends.
func trample_route_tests():
	for kind in [22,87]:
		for side in 2:
			for row in ([12,13] if kind == 87 else [12]):
				var game = Model.new(137)
				game.set_arena_offset(Vector2.ZERO)
				game.versus = true
				game.phase = "deploy"
				game.tiers = [3,3]
				game.gold = [3000,3000]
				if kind == 87:
					game.unit(1).hp *= 2.0
				for team in 2:
					var unit: int = kind if side == team else 1
					for f in game.cfg.factions.size():
						if unit in game.cfg.factions[f].recruits:
							game.factions[team] = f
							break
					var x: int = game.COLS - game.footprints[unit].x if team == 0 else 0
					if unit == 87: x += -3 if team == 0 else 3
					check(game.buy(team, unit, Vector2i(x,row if side == team else 12)) == "", "route deployment")
				check(game.start(),"route battle starts")
				var c = game.sim.army[side]
				var enemy = game.sim.army[1-side]
				while game.phase == "battle" and game.tick < 300 and not (c.charging and c.center.distance_to(enemy.center) < 85):
					game.step()
				var point: Vector2 = c.center + Vector2(160 if side == 0 else -160,0)
				check(game.sim.charges == 0 and game.order(side,game.fighters[side].id,point,false,-1),"paid ground order before contact")
				var reached := false
				for step in 180:
					if game.phase != "battle": break
					game.step()
					if c.center.distance_to(point) <= game.sim.ARRIVAL: reached = true
					if step == 59:
						check(game.sim.charges == int(game.unit(kind).files), "full front rank hits %s/%s/%s" % [kind,side,row])
				check(reached,"original waypoint reached %s/%s/%s" % [kind,side,row])

func contact_tests():
	var base = damage(1,Vector2.LEFT)[0]
	check(is_equal_approx(damage(0,Vector2.LEFT)[0]/base,0.7) and is_equal_approx(damage(0,Vector2.UP)[0]/base,0.9) and is_equal_approx(damage(0,Vector2.RIGHT)[0],base),"shield orientation")
	var rear = damage(1,Vector2.RIGHT,true)
	check(is_equal_approx(damage(1,Vector2.LEFT,true)[0]/base,1.5) and is_equal_approx(rear[0]/base,2.0) and rear[2]==0,"front and rear charges consumed once")
	var brace = damage(2,Vector2.LEFT,true,true)
	var counter = Model.new(0).unit(2).power*3
	check(is_equal_approx(brace[0],base) and is_equal_approx(brace[1],counter),"brace cancels frontal charge and reacts")
	var interrupted = duel(60,2,7)
	interrupted.live[0].run_up = interrupted.RUN_UP
	interrupted.army[1].braced = true
	interrupted._strike(interrupted.live[0],interrupted.live[1],interrupted.army[0],13)
	check(interrupted.army[0].charge_through_ticks == 0 and interrupted.charge_breaks == 0 and not interrupted.army[0].regrouping and interrupted.army[0].focus == -1,"braced shock cavalry is stopped and stays in melee")
	var free_charge = duel(60,1,7)
	free_charge.live[0].run_up = free_charge.RUN_UP
	free_charge._strike(free_charge.live[0],free_charge.live[1],free_charge.army[0],13)
	check(free_charge.army[0].charge_through_ticks > 0 and free_charge.charge_breaks == 1 and free_charge.army[0].charge_through_dir.dot(Vector2.RIGHT) > 0.9 and not free_charge.army[0].regrouping and free_charge.army[0].focus == -1,"unblocked shock cavalry breaks through and keeps its target")
	var sim = duel(2,4)
	sim.army[0].axis = Vector2.UP
	sim._orders()
	check(not sim.army[0].braced,"no instant turn")
	for i in 28: sim._orders()
	check(sim.army[0].braced,"automatically face and brace")
	sim.army[1].center.x += 180
	sim._orders()
	check(not sim.army[0].braced,"lower pikes when riders leave")

func weight_tests():
	var light = duel(4, 13, 0, 1)
	var light_c = light.army[0]
	var heavy_c = light.army[1]
	check(light_c.weight < heavy_c.weight, "light horse is lighter than a top heavy guard")
	light_c.men[0].moving = true
	light_c.charging = true
	check(is_equal_approx(light._push_mass(light_c.men[0]), light_c.weight * light.CHARGE_WEIGHT_BONUS),
		"charging applies its mass bonus on top of unit weight")
	heavy_c.men[0].moving = true
	check(is_equal_approx(light._push_mass(heavy_c.men[0]), heavy_c.weight),
		"ordinary moving collisions use unit weight directly")

	# Normal melee: the heavier unit gives ground while the lighter one yields.
	var shove = duel(4, 13, 0, 1)
	var a = shove.army[0].men[0]
	var b = shove.army[1].men[0]
	a.pos = Vector2(470, 300)
	b.pos = Vector2(474, 300)
	a.moving = true
	b.moving = true
	shove._index()
	shove._separate()
	var light_gave: float = 470.0 - a.pos.x
	var heavy_gave: float = b.pos.x - 474.0
	check(heavy_gave > 0.0 and light_gave > heavy_gave, "normal collision makes the lighter body yield farther")

	# A light rider cannot break top heavy infantry; a heavy shock rider can.
	var light_block = duel(4, 13, 0, 1)
	var light_m = light_block.army[0].men[0]
	var heavy_n = light_block.army[1].men[0]
	light_m.run_up = light_block.RUN_UP
	light_m.facing_at_start = Vector2.RIGHT
	heavy_n.facing_at_start = Vector2.LEFT
	light_block._strike(light_m, heavy_n, light_block.army[0], 13)
	check(light_block.charge_breaks == 0 and light_block.army[0].charge_through_ticks == 0,
		"light cavalry does not break a top heavy guard")
	check(light_block._pending_shoves.is_empty(), "failed weight check causes no scatter")

	var heavy_break = duel(20, 13, 2, 1)
	var heavy_m = heavy_break.army[0].men[0]
	var guard = heavy_break.army[1].men[0]
	var neighbour = heavy_break.army[1].men[1]
	neighbour.hp = 100.0
	neighbour.pos = guard.pos + Vector2(0, 16)
	heavy_m.run_up = heavy_break.RUN_UP
	heavy_m.facing_at_start = Vector2.RIGHT
	guard.facing_at_start = Vector2.LEFT
	heavy_break._strike(heavy_m, guard, heavy_break.army[0], 13)
	check(heavy_break.charge_breaks == 1 and heavy_break.army[0].charge_through_ticks > 0,
		"heavy shock cavalry breaks the same top heavy guard")
	check(heavy_break.army[0].charge_through_dir.dot(Vector2.RIGHT) > 0.9,
		"breakthrough keeps the charge heading")
	var pushes: Dictionary = heavy_break._pending_shoves
	check(pushes.has(guard.id) and pushes[guard.id].x > 0.0, "successful break pushes the struck guard forward")
	check(pushes.has(neighbour.id) and pushes[neighbour.id].y > pushes[guard.id].y,
		"neighbouring defenders fan outward instead of moving as one block")
	var guard_start: Vector2 = guard.pos
	var neighbour_start: Vector2 = neighbour.pos
	var guard_push: Vector2 = pushes[guard.id]
	heavy_break.live.append(neighbour)
	heavy_break._apply_charge_shoves()
	check(guard.pos.is_equal_approx(guard_start) and heavy_break._pending_shoves.is_empty(),
		"turning the shove into velocity does not teleport anyone")
	check(guard.shove.x > 0.0 and neighbour.shove.y > guard.shove.y,
		"both pushed defenders start moving, with the outer one fanned sideways")
	heavy_break._advance_shoves()
	check(guard.pos.x > guard_start.x and guard.pos.x < guard_start.x + guard_push.x,
		"first recoil tick is a small fraction of the total shove")
	for i in 140:
		heavy_break._advance_shoves()
		if guard.shove.is_zero_approx() and neighbour.shove.is_zero_approx():
			break
	check(guard.pos.x > guard_start.x and neighbour.pos != neighbour_start,
		"damped recoil changes real positions without a single-frame jump")
	check(guard.shove.is_zero_approx() and neighbour.shove.is_zero_approx(),
		"shove velocity decays to rest for natural formation recovery")

func projectile_tests():
	var sim = duel(3,0)
	var m = sim.live[0]
	var target = sim.live[1]
	target.pos.x += 160
	sim._strike(m,target,sim.army[0],173)
	var shot = sim.missiles[0]
	for face in [Vector2.LEFT,Vector2.UP,Vector2.RIGHT]:
		target.face = face
		sim.blocks = 0
		for i in 1000: sim._impact(shot,target,10)
		var expected = 900 if face==Vector2.LEFT else (300 if face==Vector2.UP else 0)
		check(absi(sim.blocks-expected) < 50,"block chance " + str(face))
	sim.pending.fill(0)
	target.pos.y += 35
	sim.tick = shot.arrival
	sim._resolve_missiles()
	check(sim.pending[target.id]==0 and sim.missiles.is_empty(),"moving target can dodge a released arrow")
	for kind in [3,5,6]:
		sim = duel(kind,1)
		m = sim.live[0]
		target = sim.live[1]
		target.pos.x += 160
		var friend = sim.army[0].men[1]
		friend.hp = 100
		friend.pos = m.pos+Vector2(80,0)
		sim.live.append(friend)
		sim._strike(m,target,sim.army[0],173)
		if kind==5:
			check(sim.missiles.is_empty(),"allied body blocks a straight shot")
			friend.pos.y += 50
			sim._strike(m,target,sim.army[0],173)
		check(sim.missiles.size()==1,"unblocked attack " + str(kind))
		shot = sim.missiles[0]
		if kind==5: friend.pos.y -= 50
		else: friend.pos = shot.goal
		if kind==6: target.pos = shot.goal+Vector2(12,0)
		while sim.tick <= shot.arrival:
			sim._resolve_missiles()
			sim.tick += 1
		check(sim.friendly_hits == 1 and is_equal_approx(sim.pending[friend.id], shot.power * 0.5), "half friendly fire " + str(kind))
		check(sim.friendly_hit_ticks.keys() == [friend.unit], "friendly impact marks only recipient " + str(kind))
		var first_warning: int = sim.friendly_hit_ticks[friend.unit]
		sim._impact(shot, friend, shot.power)
		check(sim.friendly_hit_ticks[friend.unit] == first_warning, "volley shares one warning " + str(kind))
		sim.tick = first_warning + 3 * sim.hz - 1
		sim._impact(shot, friend, shot.power)
		check(sim.friendly_hit_ticks[friend.unit] == first_warning, "warning cooldown lasts three seconds " + str(kind))
		sim.tick += 1
		sim._impact(shot, friend, shot.power)
		check(sim.friendly_hit_ticks[friend.unit] == sim.tick, "later friendly impact renews warning " + str(kind))
		if kind==6: check(sim.pending[target.id]>0,"splash hits both sides")
		elif kind==5: check(sim.pending[target.id]==0,"no damage through first body")

func friendly_damage_tests():
	for side in 2:
		var sim = duel(3, 1)
		var ally = sim.army[side].men[0]
		var enemy = sim.army[1 - side].men[0]
		for company in sim.army:
			company.armor = 20.0
		sim.queue_damage(side, ally, 60.0)
		sim.queue_damage(side, enemy, 60.0)
		check(is_equal_approx(sim.pending[ally.id], 20.0), "friendly damage halves post-armor hit side " + str(side))
		check(is_equal_approx(sim.pending[enemy.id], 40.0), "enemy damage remains full side " + str(side))
		sim.pending.fill(0.0)
		sim.queue_damage(side, ally, 10.0)
		sim.queue_damage(side, enemy, 10.0)
		check(is_equal_approx(sim.pending[ally.id], 0.5), "friendly minimum halves side " + str(side))
		check(is_equal_approx(sim.pending[enemy.id], 1.0), "enemy minimum remains one side " + str(side))

func stone_tests():
	for distance in [105.0,300.0,500.0]:
		var sim = duel(6,0)
		var source = sim.live[0]
		var guard = sim.live[1]
		var point = source.pos + Vector2.RIGHT*distance
		guard.pos = point
		guard.moving = true
		guard.velocity = Vector2.LEFT*sim.army[1].speed
		sim._strike(source,guard,sim.army[0],distance)
		var shot = sim.missiles[0]
		var duration = shot.arrival - shot.launch
		check(shot.goal == point and duration == ceili((2.5+distance/250.0)*sim.hz),"stone snapshots moving target at %s" % distance)
		var rear = sim.army[1].men[1]
		rear.hp = 147
		rear.pos = point + Vector2.RIGHT*50
		sim.live.append(rear)
		for i in duration-1:
			sim.tick += 1
			guard.pos += guard.velocity/sim.hz
			sim._resolve_missiles()
		check(sim.missiles.size() == 1 and sim.pending[guard.id] == 0,"no impact during flight")
		rear.pos = point
		sim.tick += 1
		sim._resolve_missiles()
		check(sim.pending[guard.id] == 0 and sim.pending[rear.id] > 0 and sim.missiles.is_empty(),"walking guard clears blast, following soldier is hit")

func escape_speed_tests():
	var g = Model.new(42)
	var slowest_melee = INF
	var fastest_foot_melee = 0.0
	for u in g.cfg.units:
		if u.reach <= 26:
			slowest_melee = minf(slowest_melee,u.speed)
			if u.get("type", u.id) not in ["rider", "reiter"]:
				fastest_foot_melee = maxf(fastest_foot_melee,u.speed)
	for faction in g.cfg.factions.size():
		for kind in g.cfg.factions[faction].recruits:
			var u = g.unit(kind)
			if u.reach <= 26: continue
			if u.get("skirmish", false):
				check(u.speed > fastest_foot_melee,"skirmish outruns foot melee " + u.id)
			else:
				check(u.speed < slowest_melee,"melee can catch " + u.id)
			var sim = duel(kind,0,faction)
			var c = sim.army[0]
			sim._orders()
			if not c.ranged:
				check(c.evade_ticks == 0,"no automatic escape for " + u.id)
				continue
			sim._index()
			sim._move()
			var speed = c.men[0].pushed.length()*sim.hz
			check(c.evade_ticks > 0 and is_equal_approx(speed,u.speed),"escape at base speed for " + u.id)

func threat_order_tests() -> void:
	var g = Model.new(42)
	g.versus = true
	g.policies_enabled = false
	g.phase = "deploy"
	g.tiers = [3, 3]
	g.buy(0, 3, Vector2i(12, 6))
	g.buy(1, 4, Vector2i(2, 6))
	g.start()
	var sim = g.sim
	sim.features = null
	var c = sim.army[0]
	var enemy = sim.army[1]
	var id: int = g.fighters[0].id
	c.center = Vector2(450, 300)
	enemy.center = c.center + Vector2(110, 0)
	for m in enemy.men:
		m.pos = enemy.center
	var nearest = enemy.men[0]
	nearest.pos = c.center + Vector2(100, 0)
	var point := Vector2(300, 300)
	var cp: int = g.cp[0]
	var seed_state: int = sim.rng.state
	check(sim.will_drop_move(0) and not sim.will_drop_move(1), "danger includes enemy soldier at 100, not melee company's orders")
	check(not g.order(0, id, point) and not g.order(0, id, point, true), "refuse lost move and append before escape starts")
	check(g.cp[0] == cp and g.order_log.is_empty() and c.orders.is_empty() and c.evade_ticks == 0 and c.can_evade and sim.rng.state == seed_state, "refusal leaves stamina, replay, escape and RNG untouched")
	enemy.concealed = true
	check(not sim.will_drop_move(0), "hidden enemies do not deny movement")
	enemy.concealed = false
	enemy.routed = sim.tick
	check(not sim.will_drop_move(0), "routing enemies do not deny movement")
	enemy.routed = -1
	nearest.pos.x += 0.1
	check(g.order(0, id, point), "pursuit zone outside 100 still allows moving")
	nearest.pos.x = c.center.x + 100
	check(g.order(0, id, enemy.center, false, g.fighters[1].id), "focus is still legal before escape")
	check(not g.order(0, id, point) and c.focus == 1 and g.cp[0] == cp - 2 and g.order_log.size() == 2, "rejected move preserves previous focus")
	sim._threat(0, c)
	nearest.pos = enemy.center
	check(c.evade_ticks == 1 and sim.will_drop_move(0) and not g.order(0, id, point), "escape already underway blocks movement even after separation")
	nearest.pos.x = c.center.x + 100
	c.evade_ticks = 0
	check(not c.can_evade and sim.will_drop_move(0), "immediate switch to melee would also clear the move")
	sim._threat(0, c)
	check(c.fallback and not sim.will_drop_move(0) and g.order(0, id, point) and c.retreat_hold, "melee fallback accepts a paid retreat")
	c.fallback = false
	c.skirmish = true
	c.evade_ticks = 1
	check(not sim.will_drop_move(0) and g.order(0, id, point + Vector2(0, 80)), "skirmish movement overrides auto-evade")

func threat_tests():
	for kind in [3,5,6]:
		var sim = duel(kind,4)
		var c = sim.army[0]
		var other = sim.army[1]
		var m = c.men[0]
		var n = other.men[0]
		var duration = 5*sim.hz
		var tag = " " + c.kind
		c.orders.append(Model.Battle.Order.new(c.center+Vector2(150,0)))
		sim._orders()
		check(c.evade_ticks==1 and not c.fallback and c.orders.is_empty() and c.escape_dir.x<0,"one rider triggers escape first"+tag)
		sim._index()
		sim._move()
		check(m.pos.x < c.center.x and sim.missiles.is_empty(),"move away without firing"+tag)
		m.pos = c.center
		for i in 4*sim.hz-1: sim._orders()
		check(c.evade_ticks==4*sim.hz and not c.fallback,"four seconds of flight"+tag)
		sim._orders()
		check(c.fallback and c.evade_ticks==0 and c.routed<0,"pursuit forces melee"+tag)
		m.cool = sim.tick+150
		sim._index()
		sim._move()
		check(sim.missiles.is_empty() and sim.pending[n.id]>0 and sim.pending[n.id]<12 and m.cool==sim.tick+150,"weak melee independent of reload"+tag)
		other.center = c.center+Vector2(200,0)
		n.pos = other.center
		for i in duration-1: sim._orders()
		check(c.fallback and is_equal_approx(sim.ranged_recovery_progress(c),float(duration-1)/duration),"progress before fifth second"+tag)
		# Check an individual at the edge, even with the enemy center outside.
		other.center.x = c.center.x+120
		other.extent = 20
		n.pos = c.center+Vector2(100,0)
		sim._orders()
		check(c.fallback and sim.ranged_recovery_progress(c)==0,"enemy at radius 100 resets recovery"+tag)
		n.pos.x += 1
		for i in duration-1: sim._orders()
		check(c.fallback,"require five uninterrupted seconds"+tag)
		sim._orders()
		check(not c.fallback and c.evade_ticks==0 and c.safe_ticks==0,"restore ranged mode"+tag)
		sim.tick = m.cool
		sim._index()
		sim._move()
		check(sim.missiles.size()==1,"shoot again after recovery"+tag)

		sim = duel(kind,5)
		c = sim.army[0]
		other = sim.army[1]
		sim._orders()
		check(c.evade_ticks==1 and other.evade_ticks==1 and other.escape_dir.x>0,"both sides escape nearby ranged enemies"+tag)
		other.center = c.center+Vector2(200,0)
		other.men[0].pos = other.center
		for i in duration-1: sim._orders()
		sim._index()
		sim._move()
		check(not c.fallback and c.evade_ticks==0 and c.safe_ticks==duration-1 and sim.missiles.is_empty(),"successful escape waits without entering melee"+tag)
		sim._orders()
		sim._index()
		sim._move()
		check(c.safe_ticks==0 and c.can_evade and c.first==sim.tick,"safe time starts during escape"+tag)

	var sim = duel(6,4)
	var c = sim.army[0]
	sim._orders()
	sim.army[1].routed = sim.tick
	for i in 5*sim.hz: sim._orders()
	check(not c.fallback and c.safe_ticks==0 and c.can_evade,"routed enemies do not block recovery")

func fallback_pursuit_tests():
	# Pursuer outside the 3x3 neighbor grid: fallback must close and strike.
	var sim = duel(3,4)
	var c = sim.army[0]
	var other = sim.army[1]
	var m = c.men[0]
	var n = other.men[0]
	c.morale_base = 1
	other.morale_base = 1
	c.fallback = true
	c.evade_ticks = 0
	other.speed = 0
	m.pos = Vector2(400,300)
	c.center = m.pos
	n.pos = Vector2(480,300)
	other.center = n.pos
	for i in 10: sim.step()
	check(m.pos.x > 405 and m.aim == n.id,"fallback closes on pursuer outside neighbor cells")
	for i in 120: sim.step()
	check(n.hp < 200 and sim.missiles.is_empty() and c.fallback,"fallback melee hits pursuer without shooting")

	# Enemy 115 from center builds safe_ticks, but fallback must not freeze.
	sim = duel(3,4)
	c = sim.army[0]
	other = sim.army[1]
	m = c.men[0]
	n = other.men[0]
	c.morale_base = 1
	other.morale_base = 1
	c.fallback = true
	c.evade_ticks = 0
	other.speed = 0
	m.pos = Vector2(400,300)
	c.center = m.pos
	n.pos = Vector2(515,300)
	other.center = n.pos
	for i in 10: sim.step()
	check(c.safe_ticks > 0 and m.pos.x > 405,"fallback keeps pursuing during ranged recovery countdown")
	for i in 240: sim.step()
	check(n.hp < 200 and sim.missiles.is_empty() and c.fallback,"fallback strikes pursuer beyond danger radius")

	# Explicit move orders still override the chase.
	sim = duel(3,4)
	c = sim.army[0]
	other = sim.army[1]
	m = c.men[0]
	n = other.men[0]
	c.morale_base = 1
	other.morale_base = 1
	c.fallback = true
	other.speed = 0
	m.pos = Vector2(400,300)
	c.center = m.pos
	n.pos = Vector2(480,300)
	other.center = n.pos
	c.orders.append(Model.Battle.Order.new(Vector2(280,300)))
	for i in 10: sim.step()
	check(m.pos.x < 395,"fallback still obeys move orders")

	# Point-blank melee contact must not clear a fallback move order on its first tick.
	sim = duel(3,4)
	c = sim.army[0]
	other = sim.army[1]
	m = c.men[0]
	n = other.men[0]
	c.morale_base = 1
	other.morale_base = 1
	c.fallback = true
	other.speed = 0
	m.pos = Vector2(400,300)
	c.center = m.pos
	n.pos = Vector2(409,300)
	other.center = n.pos
	c.orders.append(Model.Battle.Order.new(Vector2(300,300)))
	for i in 20: sim.step()
	check(c.orders.size() == 1 and m.pos.x < 395,"fallback move order survives touching contact")

func crowding_and_stall_tests():
	var sim = duel(1, 1)
	var c = sim.army[0]
	var other = sim.army[1]
	var m = c.men[0]
	var n = other.men[0]
	c.morale_base = 1
	other.morale_base = 1
	c.kind = "blade"
	c.ranged = false
	c.reach = 14.0
	c.speed = 18.0
	c.can_brace = false
	c.fallback = false
	c.orders.clear()
	c.focus = -1
	c.first = -1
	c.touch = -1
	m.slot = Vector2(-16, 0)
	c.slot_center = Vector2.ZERO
	m.pos = Vector2(600, 300)
	m.last_pos = m.pos
	m.face = Vector2.LEFT
	m.facing_at_start = Vector2.LEFT
	m.hp = 5000
	c.center = m.pos
	c.axis = Vector2.LEFT
	c.advance_dir = Vector2.LEFT
	n.hp = 5000
	n.pos = Vector2(561, 300)
	n.last_pos = n.pos
	other.center = n.pos
	other.axis = Vector2.RIGHT
	other.speed = 0
	other.ranged = false
	other.reach = 14.0
	# Enemy sits in the former crowding band while the slot is behind the soldier.
	var away_steps := 0
	var engaged_tick := -1
	for i in 60:
		var before: Vector2 = m.pos
		sim.step()
		n.pos = Vector2(561, 300)
		if m.pos.x > before.x + 0.01:
			away_steps += 1
		if m.swing >= 0 and engaged_tick < 0:
			engaged_tick = sim.tick
	check(away_steps == 0, "crowding band never steps back toward a rear slot")
	check(engaged_tick > 0 and engaged_tick <= 45, "crowding band soldier closes and strikes instead of idling")

	# Deterministic stall entry, planted hold, strike while held, and manual order override.
	m.pos = Vector2(400, 300)
	m.last_pos = m.pos
	n.pos = Vector2(480, 300)
	n.last_pos = n.pos
	other.center = n.pos
	c.center = m.pos
	c.advance_dir = Vector2.RIGHT
	c.axis = Vector2.RIGHT
	m.face = Vector2.RIGHT
	m.move_from = m.pos
	for i in 4:
		m.pushed = Vector2(1.2, 0)
		m.pos = m.move_from + Vector2(0.05, 0)
		sim._index()
	check(m.hold_ticks > 0, "repeatedly blocked advance enters stall hold")
	sim._move()
	check(not m.moving and m.pushed.is_zero_approx(), "stall hold stops walking and intended push")

	m.hold_ticks = 0
	sim._index()
	sim._move()
	check(m.moving, "unstalled soldier resumes advancing")

	m.hold_ticks = 6
	m.cool = sim.tick
	n.pos = m.pos + Vector2(10, 0)
	sim._index()
	sim._move()
	check(not m.moving and sim.pending[n.id] > 0, "held soldier still strikes enemies in reach")

	c.orders.append(Model.Battle.Order.new(Vector2(520, 300)))
	m.hold_ticks = 6
	sim._index()
	sim._move()
	check(m.moving, "stall hold does not block manual move orders")
	c.orders.clear()

	var w0: float = m.walking
	var p_start: Vector2 = m.pos
	sim.step()
	var expected_walk: float = m.pos.distance_to(p_start) * 0.16
	check(absf((m.walking - w0) - expected_walk) < 0.01, "campaign walk gait uses actual post-separation distance")

func move_company_center(c, point: Vector2) -> void:
	var delta: Vector2 = point - c.center
	for m in c.men:
		if m.hp > 0:
			m.pos += delta
			m.last_pos = m.pos
	c.center = point

func isolate_duo(attacker: int, defender: int):
	var g = Model.new(77)
	g.versus = true
	g.policies_enabled = false
	g.phase = "deploy"
	g.tiers = [3,3]
	g.buy(0, attacker, Vector2i(12,6))
	g.buy(1, defender, Vector2i(2,6))
	g.start()
	var sim = g.sim
	sim.features = null
	var ka := -1
	var kb := -1
	for k in sim.team_count:
		if k < sim.split and ka < 0 and sim.army[k].alive > 0: ka = k
		elif k >= sim.split and kb < 0 and sim.army[k].alive > 0: kb = k
	for k in sim.team_count:
		if k != ka and k != kb:
			for m in sim.army[k].men: m.hp = 0
			sim.army[k].alive = 0
	return [sim, ka, kb]

func stealth_search_tests() -> void:
	var fog := Model.new(7341)
	fog.phase = "deploy"
	fog.versus = true
	for side in 2:
		for row in [1, 9]:
			check(fog.buy(side, 0, Vector2i(2, row + fog.DEPLOY_ROW_MARGIN)) == "", "search fixture placement")
	check(fog.start(), "two hidden contacts")
	var scout = fog.sim.army[0]
	var point_a: Vector2 = scout.center
	var point_b := point_a + Vector2(100, 0)
	for j in [2,3]:
		fog.sim.army[j].concealed = true
		scout.last_known[j] = point_a if j == 2 else point_b
	fog.sim._orders()
	check(scout.searching and scout.search_goal == point_b, "search chooses unvisited sighting")
	scout.center = point_b
	fog.sim._orders()
	check(not scout.searching, "search does not bounce between checked sightings")
	fog.sim.army[2].concealed = false
	fog.sim._orders()
	fog.sim.army[2].concealed = true
	fog.sim._orders()
	check(scout.searching and scout.search_goal == scout.last_known[2], "fresh sighting reopens search")
	var duo = isolate_duo(1, 1)
	var sim = duo[0]
	var a = sim.army[duo[1]]
	var b = sim.army[duo[2]]
	move_company_center(a, Vector2(200, 300))
	move_company_center(b, Vector2(520, 300))
	b.concealed = false
	b.stealth = false
	a.orders.clear()
	a.focus = -1
	a.target = -1
	b.orders.clear()
	b.target = -1
	sim._orders()
	check(a.target == duo[2] and a.last_known[duo[2]].distance_to(Vector2(520, 300)) < 0.01, "visible enemy position recorded in last_known")

	# Enemy slips away unseen after becoming concealed.
	b.concealed = true
	b.speed = 0
	move_company_center(b, Vector2(520, 460))
	sim._orders()
	check(a.target == -1 and a.searching and a.search_goal.distance_to(Vector2(520, 300)) < 0.01, "concealed enemy triggers search to last seen point, not live position")
	for i in 800:
		sim.step()
	check(a.center.distance_to(Vector2(520, 300)) < 25.0 and a.center.distance_to(Vector2(520, 460)) > 80.0, "search arrives at last seen position instead of tracking hidden move (%s)" % a.center)
	check(not a.searching, "search stops once last seen point is checked")

	# Standing beside an unseen enemy does not trigger melee contact strikes.
	a.orders.clear()
	a.target = duo[2]
	a.searching = false
	move_company_center(b, a.center + Vector2(10, 0))
	for m in a.men:
		if m.hp > 0: m.cool = 0
	b.concealed = true
	sim.pending.fill(0)
	sim._index()
	sim._move()
	check(sim.pending[b.men[0].id] == 0.0, "concealed enemy in melee range is not auto-struck from spatial scan")
	b.concealed = false
	move_company_center(b, a.men[0].pos + Vector2(10, 0))
	for m in a.men:
		if m.hp > 0: m.cool = 0
	sim._index()
	sim._move()
	check(sim.pending[b.men[0].id] > 0.0, "revealed enemy in melee range is struck again")

	b.concealed = false
	move_company_center(b, Vector2(360, 520))
	sim._orders()
	b.concealed = true
	move_company_center(b, Vector2(500, 520))
	a.orders.clear()
	sim._orders()
	check(a.searching and a.search_goal.distance_to(Vector2(360, 520)) < 0.01, "fresh concealment searches newly recorded last position")
	a.orders.append(Model.Battle.Order.new(Vector2(180, 480)))
	sim._orders()
	check(not a.searching, "manual move order overrides last-known search")
	a.orders.clear()

	b.concealed = false
	move_company_center(b, a.center + Vector2(140, 0))
	sim._orders()
	check(not a.searching and a.target == duo[2] and a.last_known[duo[2]].distance_to(b.center) < 0.01, "visible enemy resumes normal targeting and refreshes last_known")

func thrower_focus_tests() -> void:
	for kind in [42, 99]:
		var game = Model.new(42)
		game.versus = true
		game.factions = [_faction_for(game, kind), 0]
		game.phase = "deploy"
		game.tiers = [3, 3]
		game.buy(0, kind, Vector2i(12, 6))
		game.buy(1, 1, Vector2i(2, 6))
		check(game.start(), "start thrower order fixture")
		var sim = game.sim
		var c = sim.army[0]
		var enemy = sim.army[1]
		move_company_center(c, Vector2(200, 300))
		move_company_center(enemy, Vector2(300, 300))
		check(game.order(0, game.fighters[0].id, enemy.center, false, game.fighters[1].id), "accept thrower target")
		c.men[0].ammo = 0
		c.men[1].cool = 9
		sim.step()
		check(c.focus == 1 and c.orders.is_empty() and not c.ranged, c.name + " locks the named company beyond the melee grid")
		check(not sim.missiles.is_empty() and c.men[0].swing < 0 and c.men[1].swing < 0, c.name + " throws immediately except depleted and reloading soldiers")
		for reason in ["march", "empty", "distant", "hidden", "protected"]:
			var other = _duel_kinds(kind, 1)
			var troop = other.army[0]
			var victim = other.army[1]
			move_company_center(troop, Vector2(200, 300))
			move_company_center(victim, Vector2(500 if reason == "distant" else 300, 300))
			troop.orders.append(Model.Battle.Order.new(victim.center, -1 if reason == "march" else 1))
			if reason == "empty":
				for man in troop.men:
					man.ammo = 0
			if reason == "hidden":
				victim.concealed = true
			if reason == "protected":
				victim.routed = other.tick
			other._focus_in_throwing_range(troop)
			check(troop.focus == -1 and troop.orders.size() == 1, troop.name + " keeps route: " + reason)

func ammo_degraded_sim_tests() -> void:
	var probe := Model.new(7341)
	for kind in probe.cfg.units.size():
		if probe.unit(kind).get("type") != "thrower": continue
		var battle = _duel_kinds(kind, 0)
		var company = battle.army[0]
		var man = company.men[0]
		var victim = battle.army[1].men[0]
		victim.pos = man.pos + Vector2(80, 0)
		man.ammo = 1
		battle._index()
		battle._strike(man, victim, company, 80)
		check(man.ammo == 0 and battle.missiles.size() == 1 and battle.review_stats[0].shots == 1 and battle.review_stats[0].precontact_shots == 1, company.name + " last throw counted once")
		victim.pos = man.pos + Vector2(10, 0)
		battle._index()
		battle.tick = man.cool
		battle._strike(man, victim, company, 10)
		check(battle.pending[victim.id] > 0 and absi(man.cool - battle.tick - company.interval) <= 2 and battle.review_stats[0].shots == 2, company.name + " melee keeps normal interval after last throw")
	var duo = isolate_duo(3, 1)
	var sim = duo[0]
	var archers = sim.army[duo[1]]
	var blades = sim.army[duo[2]]
	move_company_center(archers, Vector2(200, 300))
	move_company_center(blades, Vector2(430, 300))
	blades.speed = 0
	blades.never_rout = true
	blades.max_hp = 100000.0
	for m in blades.men:
		if m.hp > 0: m.hp = 100000.0
	archers.orders.clear()
	archers.target = -1
	var elapsed := 0
	var first_shot_tick := -1
	while elapsed < 90 * sim.hz and not archers.out_of_ammo:
		sim.step()
		elapsed += 1
		if first_shot_tick < 0 and not sim.missiles.is_empty(): first_shot_tick = sim.tick
	var span_s: float = float(sim.tick - first_shot_tick) / sim.hz if first_shot_tick >= 0 else -1.0
	check(archers.out_of_ammo and not archers.fallback and span_s > 35.0 and span_s < 62.0, "archers spend full ammo over a near-minute window without switching to melee (span %.1fs)" % span_s)
	sim.missiles.clear()
	var shots0: int = sim.review_stats[duo[1]].shots
	for i in 15 * sim.hz:
		sim.step()
	var degraded_shots: int = int(sim.review_stats[duo[1]].shots) - shots0
	check(archers.out_of_ammo and not archers.fallback and degraded_shots >= 10 and archers.men.all(func(m): return m.ammo == 0), "depleted archers keep firing at low rate with non-negative ammo (%d shots)" % degraded_shots)

func _faction_for(model, kind: int) -> int:
	for i in model.cfg.factions.size():
		if kind in model.cfg.factions[i].recruits:
			return i
	return 0

func _duel_kinds(a_kind: int, b_kind: int):
	var probe = Model.new(42)
	var sim = duel(a_kind, b_kind, _faction_for(probe, a_kind), _faction_for(probe, b_kind))
	check(sim != null and sim.army[0].alive > 0 and sim.army[1].alive > 0, "mechanic fixture deploys both companies")
	return sim

func impact_and_wall_tests():
	var probe_model = Model.new(42)
	var greatsword_kind: int = probe_model.cfg.units.find_custom(func(u): return u.get("type", u.id) == "greatsword")
	var blade_kind: int = probe_model.cfg.units.find_custom(func(u): return u.get("type", u.id) == "blade")
	var catapult_kind: int = probe_model.cfg.units.find_custom(func(u): return u.get("type", u.id) == "catapult" and u.get("splash", 0) > 0)
	var musket_kind: int = probe_model.cfg.units.find_custom(func(u): return u.get("type", u.id) == "musket")

	# Heavy melee stagger goes through _pending_shoves without teleporting on hit.
	var sim = _duel_kinds(greatsword_kind, blade_kind)
	var hm = sim.live[0]
	var hn = sim.live[1]
	hm.pos = Vector2(480, 300)
	hn.pos = Vector2(492, 300)
	hn.facing_at_start = Vector2.LEFT
	sim._strike(hm, hn, sim.army[0], 12)
	var free_push: float = sim._pending_shoves.get(hn.id, Vector2.ZERO).x
	check(free_push > 0.0 and hn.pos.is_equal_approx(Vector2(492, 300)), "greatsword strike queues forward stagger without teleport")
	sim.pending.fill(0)
	sim._pending_shoves.clear()
	sim.army[1].braced = true
	sim._strike(hm, hn, sim.army[0], 12)
	var braced_push: float = sim._pending_shoves.get(hn.id, Vector2.ZERO).x
	check(braced_push > 0.0 and braced_push < free_push, "braced defender resists melee stagger")

	# Ordinary blade frontal hit does not stagger; heavy over-threshold hit does.
	sim = _duel_kinds(blade_kind, blade_kind)
	hm = sim.live[0]
	hn = sim.live[1]
	hn.facing_at_start = Vector2.LEFT
	sim.army[0].power = 10.0
	sim._strike(hm, hn, sim.army[0], 12)
	check(sim._pending_shoves.is_empty(), "light frontal blade hit leaves _pending_shoves empty")
	sim.army[0].power = 2000.0
	sim._pending_shoves.clear()
	sim._strike(hm, hn, sim.army[0], 12)
	check(sim._pending_shoves.has(hn.id) and sim._pending_shoves[hn.id].x > 0.0, "very heavy single hit staggers ordinary melee target")

	# Flank and rear melee hits drain organization, 100 organization stays immune.
	sim = _duel_kinds(blade_kind, blade_kind)
	hm = sim.live[0]
	hn = sim.live[1]
	hm.pos = Vector2(480, 300)
	hn.pos = Vector2(492, 300)
	var defender_c = sim.army[1]
	var base_org: float = defender_c.organization_base
	hn.facing_at_start = Vector2.RIGHT
	sim._strike(hm, hn, sim.army[0], 12)
	check(is_equal_approx(defender_c.organization, base_org - sim.REAR_MELEE_ORGANIZATION_DAMAGE), "rear melee hit drains rear organization amount")
	defender_c.organization = base_org
	hn.facing_at_start = Vector2.UP
	sim._strike(hm, hn, sim.army[0], 12)
	check(is_equal_approx(defender_c.organization, base_org - sim.SIDE_ORGANIZATION_DAMAGE), "side melee hit drains side organization amount")
	defender_c.organization_base = 100.0
	defender_c.organization = 100.0
	hn.facing_at_start = Vector2.RIGHT
	sim._strike(hm, hn, sim.army[0], 12)
	check(defender_c.organization == 100.0, "100 base organization ignores flank melee drain")

	# Splash blast shove applies outward velocity at impact without position jump.
	sim = _duel_kinds(catapult_kind, blade_kind)
	var src = sim.live[0]
	var tgt = sim.live[1]
	src.pos = Vector2(500, 300)
	tgt.pos = Vector2(700, 300)
	tgt.hp = 5000.0
	sim._strike(src, tgt, sim.army[0], 200.0)
	var shot = sim.missiles[0]
	var blast_goal: Vector2 = shot.goal
	tgt.pos = blast_goal + Vector2(10, 0)
	sim.tick = shot.arrival
	sim._resolve_missiles()
	check(sim.missiles.is_empty() and tgt.shove.x > 0.0 and tgt.pos.is_equal_approx(blast_goal + Vector2(10, 0)),
		"blast shove sets outward radial velocity and never teleports")
	# Compare heavy vs light on identical geometry.
	var heavy_sim2 = _duel_kinds(catapult_kind, blade_kind)
	var light_blast_sim = _duel_kinds(catapult_kind, blade_kind)
	heavy_sim2.army[1].weight = 5.0
	var blast_targets := []
	for s in [heavy_sim2, light_blast_sim]:
		var ms = s.live[0]
		var mt = s.live[1]
		mt.hp = 5000.0
		s._strike(ms, mt, s.army[0], mt.pos.distance_to(ms.pos))
		var sh = s.missiles[0]
		mt.pos = sh.goal + Vector2(10, 0)
		s.tick = sh.arrival
		s._resolve_missiles()
		blast_targets.append(mt)
	check(blast_targets[1].shove.length() > blast_targets[0].shove.length(), "lighter target receives larger blast shove than heavy target")

	# Natural houses and walls block direct fire but not targets in front of the wall.
	var ff = preload("res://src/field_features.gd").new(1)
	var w: Rect2 = ff.WALLS[0]
	var wy: float = w.get_center().y
	var outside_a := Vector2(w.position.x - 45, wy)
	var outside_b := Vector2(w.end.x + 45, wy)
	var direct_wall: Dictionary = ff.wall_hit(outside_a, outside_b)
	check(direct_wall.hit and absf(direct_wall.point.x - w.position.x) < 0.01, "wall_hit finds exact wall entry point")
	var shoot_sim = _duel_kinds(musket_kind, blade_kind)
	shoot_sim.features = ff
	src = shoot_sim.live[0]
	tgt = shoot_sim.live[1]
	src.pos = outside_a
	tgt.pos = outside_b
	shoot_sim._strike(src, tgt, shoot_sim.army[0], src.pos.distance_to(tgt.pos))
	var guard_ticks := 0
	while not shoot_sim.missiles.is_empty() and guard_ticks < 200:
		shoot_sim.tick += 1
		shoot_sim._resolve_missiles()
		guard_ticks += 1
	check(shoot_sim.pending[tgt.id] == 0.0 and shoot_sim.missiles.is_empty(), "house wall absorbs musket shot without damaging target behind")

	sim = _duel_kinds(musket_kind, blade_kind)
	sim.features = ff
	src = sim.live[0]
	tgt = sim.live[1]
	src.pos = outside_a
	# Target sits between shooter and wall, clear of the wall itself.
	tgt.pos = outside_a + Vector2(25, 0)
	sim._strike(src, tgt, sim.army[0], src.pos.distance_to(tgt.pos))
	guard_ticks = 0
	while not sim.missiles.is_empty() and guard_ticks < 200:
		sim.tick += 1
		sim._resolve_missiles()
		guard_ticks += 1
	check(sim.pending[tgt.id] > 0.0, "target in front of wall still takes direct-fire damage")

	# Same seed and inputs remain deterministic with all three mechanics active.
	var runs := []
	for r in 2:
		var m = Model.new(77)
		m.versus = true
		m.phase = "deploy"
		m._deploy_opening(0, 0)
		m._deploy_opening(1, 0)
		m.start()
		for i in 360:
			if m.phase != "battle":
				break
			m.step()
		var pos_arr := []
		for man in m.sim.men:
			pos_arr.append(man.pos)
		runs.append([m.sim.rng.state, pos_arr.hash(), m.sim.counts, m.phase])
	check(runs[0] == runs[1], "heavy stagger, flank organization and wall blocking are deterministic")

func _init():
	charge_axis_tests()
	trample_route_tests()
	stealth_search_tests()
	thrower_focus_tests()
	ammo_degraded_sim_tests()
	contact_tests()
	weight_tests()
	projectile_tests()
	friendly_damage_tests()
	stone_tests()
	escape_speed_tests()
	threat_order_tests()
	threat_tests()
	fallback_pursuit_tests()
	crowding_and_stall_tests()
	impact_and_wall_tests()
	print("FAILURES ",failures)
	quit(1 if failures else 0)
