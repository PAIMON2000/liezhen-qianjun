extends SceneTree

const Duel = preload("res://src/versus.gd")
const Interpolation = preload("res://src/net_interpolation.gd")
const Camera = preload("res://src/campaign_camera.gd")

class FlowStub:
	var seek_tick := 0

class ShotStub:
	var launch := 0
	var arrival := 10
	func progress(at: int) -> float:
		return clampf(float(at - launch) / float(maxi(1, arrival - launch)), 0.0, 1.0)

class SoundStub:
	var cinematic := false
	func play_effect(_key: String) -> void:
		pass

class ShakeProbe:
	var zoom := 1.0
	var touches: Array = []
	var duel := false
	var speed := 1
	var field := Rect2(-500, -500, 1000, 1000)
	var sound = SoundStub.new()
	func project(point: Vector2) -> Vector2:
		return point

class LocalView:
	var game
	var duel := false
	var net_smooth = Interpolation.new()
	var paused := false
	var dialog := ""
	var settings_open := false
	var flow = FlowStub.new()
	var debt := 0.0
var failures = 0
var packets = []
var seat = 0
var inputs = []
var stopping = false

func input(raw: String):
	inputs.append([seat,JSON.parse_string(raw)])

func finishSync():
	check(seat == 0,"host stops frames")
	stopping = true

func play(peers: Array,n: int):
	stopping = false
	inputs.clear()
	for i in 2:
		seat = i
		peers[i].clock.start(self)
	for id in range(1, Duel.Clock.PREP + 2 * peers[0].battle.LIMIT + 10):
		var frame = {"id":id,"inputs":inputs}
		inputs = []
		for i in 2:
			seat = i
			var clock = peers[i].clock
			clock.frame(frame,self)
			clock.frame(frame,self)
			if clock.failed != "":
				check(false,clock.failed)
				return
			if id == 1:
				var unit = clock.game.armies[i][0].id
				clock.submit(self,unit,clock.game.board.get_center() + Vector2(-20, 40),true,-1)
				check(clock.game.cp[i]==5,"no prediction before echo")
			if id == 2:
				check(clock.game.cp==[4,4],"duplicate frame charged once")
				if n!=1: clock.prepare(self)
			if id == 3:
				var other = clock.game.armies[1-i][0].id
				clock._order(i,["order",n+1,2,other,100,100,true,-1])
				check(clock.game.cp==[4,4],"cannot command opposing army")
			if id == 5: check(clock.game.tick==(0 if n==1 else 1),"two network frames per simulation step")
			if id == 451 and n==1: check(clock.prep_left==0,"preparation timeout")
		if stopping:
			for p in peers:
				p.clock.stop()
				check(p.clock.failed=="" and p.battle.phase=="result","both reached final frame")
				check(p.clock.checks==[{},{}],"checkpoints confirmed")
			return
	check(false,"battle timeout")

func check(ok: bool, label: String):
	if not ok:
		push_error(label)
		failures += 1

func send(raw: String):
	check(raw.to_utf8_buffer().size() <= 2048,"Tap message size")
	packets.append(JSON.parse_string(raw))

func _check_long_battle() -> void:
	# Both seats order slow formations to the center from the back of the board.
	var peers = [Duel.new(0, [0, 0], 42, 0), Duel.new(1, [0, 0], 42, 0)]
	for p in peers:
		p.battle.tiers = [3, 3]
		# Same fixture HP on both seats keeps lockstep digests equal and the match past 180s.
		p.battle.unit(6).hp = int(p.battle.unit(6).hp) * 4
		for side in 2:
			check(p.battle.buy(side, 6, p.battle.align_deployment_cell(6, Vector2((p.battle.COLS - 2) * side, 6))) == "", "deploy for long match")
		check(p.battle.start(), "start long match")
		p.clock = Duel.Clock.new(p.battle, p.seat)
	play(peers, 0)
	var game = peers[0].battle
	check(game.phase == "result" and game.tick > 180 * game.HZ, "both seats finish past the old relay cutoff")
	check(peers[0].clock.result_digest == peers[1].clock.result_digest, "long match reports agree")

func _check_four_survivors() -> void:
	var duel = Duel.new(0, [0, 0], 123, 0)
	var units = [[1, 1, 1], [1, 1, 9], [1, 1, 17], [1, 1, 25]]
	check(duel._apply(0, {"sold":-1, "tier":2, "units":units}), "four tier-one companies after upgrade")
	check(duel._apply(1, {"sold":-1, "tier":1, "units":[[1, 1, 1]]}), "single opposing company")
	check(duel.battle.start(), "start survivor fixture")
	# Settle before any casualties to isolate company tier from the player's tech level.
	duel.battle._finish()
	check(duel.battle.damage == 1 and duel.battle.life == [10, 9], "four survivors cost one life")

func _check_multiple_sales() -> void:
	var peer := Duel.new(1, [0, 0], 123, 0)
	var game = peer.battle
	for side in 2:
		check(game._deploy_opening(side, 0), "opening for both seats")
	game.phase = "result"
	check(game.advance(), "advance to the second draft")
	var local = peer.draft()
	for c in local.armies[1].duplicate():
		check(local.sell(1, c.id) == "", "sell another old company")
		check(local.buy(1, c.kind, c.cell) == "", "recruit into the vacated cells")
	check(peer.lock_in(local), "lock replacement army")
	var plan = JSON.parse_string(peer.packet("plan", peer.plan)).data
	for invalid in [[3, 3], [3, 0], [3, 4.5], [3, -1], [3, 4, 5, 6]]:
		check(not peer._apply(1, {"sold":invalid, "tier":1, "units":[]}), "reject invalid sale list")
	check(game.gold == [480, 480] and game.armies[1].size() == 3, "reject malformed sales before refunding")
	check(peer._apply(1, plan), "replay every sale before recruiting")
	check(game.gold[1] == local.gold[1] and game.gold[1] == 384, "same total refunds on both ends")
	check(game.armies[1].size() == 3 and game.armies[1].all(func(c): return c.round == 2), "only replacements remain")

func _check_full_deployment() -> void:
	var peers = [Duel.new(0, [0, 0], 123, 0), Duel.new(1, [0, 0], 123, 0)]
	for p in peers:
		p.battle.gold = [2200, 2200]
		var me: int = p.seat
		var local = p.draft()
		check(local.round_no == 1 and local.choose_opening(0, me), "start with three opening companies")
		var kind: int = me
		var fp: Vector2i = local.footprints[kind]
		var next_free := func(exclude := -1) -> Vector2i:
			for y in local.ROWS - fp.y + 1:
				for x in local.COLS - fp.x + 1:
					var c := Vector2i(x, y)
					if local.placement_error(me, kind, c) == "": return c
			return Vector2i(-1, -1)
		for i in 16:
			check(local.buy(me, kind, next_free.call()) == "", "deploy additional companies")
		var last_cell: Vector2i = next_free.call()
		check(last_cell.x >= 0 and local.buy(me, kind, last_cell) == "", "allow the twentieth company from round one")
		check(local.buy(me, kind, Vector2i(16, 12)) != "", "reject a twenty-first company despite spare gold")
		check(p.lock_in(local), "lock full deployment")
		p.receive({"op":"lock", "round":1})
		p.update(self)
	# A forged peer plan also has enough gold and free space for the extra company.
	var receiver = Duel.new(0, [0, 0], 123, 0)
	receiver.battle.gold = [2200, 2200]
	var plan = packets[1].data.duplicate(true)
	plan.units.append([1, 16, 12])
	check(plan.units.size() == 21 and not receiver._apply(1, plan), "reject a twenty-one-company peer plan")
	for i in 2:
		var p = peers[i]
		p.receive(packets[1 - i])
		check(p.failed == "" and p.battle.phase == "battle", "round one accepts full peer plans")
		check(p.battle.remaining() == [20, 20], "both peers start with twenty companies per side")
	packets.clear()
	if failures:
		return
	# Stop just after exchanging the first lockstep checkpoint at tick 30.
	inputs.clear()
	for p in peers:
		seat = p.seat
		p.clock.start(self)
	for id in range(1, 64):
		var frame = {"id":id, "inputs":inputs}
		inputs = []
		if id == 63:
			check(frame.inputs.size() == 2 and frame.inputs.all(func(item): return item[1][0] == "check"), "both peers send a checkpoint")
		for p in peers:
			seat = p.seat
			p.clock.frame(frame, self)
			if id == 1:
				p.clock.prepare(self)
			if id == 63:
				check(p.battle.tick == 30 and p.clock.failed == "" and p.clock.checks == [{}, {}], "full armies confirm the first checkpoint")
	check(peers[0].clock.fingerprint() == peers[1].clock.fingerprint(), "forty companies stay synchronized")

func _check_interpolation() -> void:
	var duel = Duel.new(0, [0, 0], 123, 0)
	for side in 2:
		check(duel.battle._deploy_opening(side, 0), "opening for interpolation")
	check(duel.battle.start(), "start interpolation fixture")
	var sim = duel.battle.sim
	var smooth = Interpolation.new()
	smooth.reset(sim)
	var old_pos: Vector2 = sim.men[0].pos
	var old_center: Vector2 = sim.army[0].center
	sim.men[0].pos += Vector2(30, 10)
	sim.army[0].center += Vector2(12, -4)
	sim.tick += 1
	var fingerprint = Duel.Clock.new(duel.battle, 0).fingerprint()
	smooth.advance(sim)
	check(smooth.man_pos(0).is_equal_approx(old_pos), "interpolation starts at the displayed soldier")
	check(smooth.company_pos(0).is_equal_approx(old_center), "interpolation starts at the displayed company")
	check(smooth.tick(0.5 / sim.hz), "interpolation requests intermediate redraws")
	check(smooth.man_pos(0).is_equal_approx(old_pos.lerp(sim.men[0].pos, 0.5)), "soldier reaches the halfway position")
	check(smooth.company_pos(0).is_equal_approx(old_center.lerp(sim.army[0].center, 0.5)), "company reaches the halfway position")
	check(Duel.Clock.new(duel.battle, 0).fingerprint() == fingerprint, "render interpolation cannot mutate simulation")
	var displayed: Vector2 = smooth.man_pos(0)
	sim.men[0].pos += Vector2(10, 0)
	sim.tick += 1
	smooth.advance(sim)
	check(smooth.man_pos(0).is_equal_approx(displayed), "a new network step preserves visual continuity")
	smooth.tick(1.0 / sim.hz)
	check(smooth.man_pos(0).is_equal_approx(sim.men[0].pos), "interpolation settles on the authoritative position")
	smooth.clear()
	check(smooth.to_tick < 0, "interpolation clears between rounds")

func _check_local_interpolation() -> void:
	var duel = Duel.new(0, [0, 0], 123, 0)
	for side in 2:
		check(duel.battle._deploy_opening(side, 0), "local interpolation opening")
	check(duel.battle.start(), "local interpolation start")
	var sim = duel.battle.sim
	var view = LocalView.new()
	view.game = duel.battle
	var cam = Camera.new()
	var m = sim.men[0]
	var c = sim.army[0]
	cam.capture_step_start(view)
	sim.tick += 1
	m.pos += Vector2(20, 10)
	c.center += Vector2(8, -4)
	cam.capture_step_end(view)
	view.debt = 0.5
	var fingerprint = Duel.Clock.new(duel.battle, 0).fingerprint()
	var mid_pos: Vector2 = cam.man_pos(view, m)
	check(is_equal_approx(mid_pos.x, m.pos.x - 10.0) and is_equal_approx(mid_pos.y, m.pos.y - 5.0),
		"local camera lerps soldier between ticks with debt remainder")
	check(cam.man_pos(view, m) != m.pos, "mid-tick position differs from raw tick position")
	var mid_center: Vector2 = cam.company_pos(view, {"unit": m.unit, "company": c})
	check(is_equal_approx(mid_center.y, c.center.y + 2.0), "local camera lerps company center")
	var shot := ShotStub.new()
	shot.launch = sim.tick - 3
	shot.arrival = sim.tick + 7
	# At tick-1 + alpha with alpha=0.5, progress is (tick - 0.5 - launch) / span.
	var expected_p := (float(sim.tick - 1) + 0.5 - float(shot.launch)) / float(shot.arrival - shot.launch)
	check(is_equal_approx(cam.missile_progress(view, shot), expected_p), "local missile progress interpolates")
	view.paused = true
	check(cam.man_pos(view, m).is_equal_approx(m.pos), "paused battle snaps to exact simulation position")
	check(is_equal_approx(cam.missile_progress(view, shot), shot.progress(sim.tick)), "paused missile matches sim tick progress")
	view.paused = false
	m.pos += Vector2(50, 0)
	check(cam.man_pos(view, m).is_equal_approx(m.pos), "external position write bypasses stale snapshot")
	m.pos = cam.local_to_men[m.id]
	check(Duel.Clock.new(duel.battle, 0).fingerprint() == fingerprint, "local interpolation never mutates simulation")
	view.debt = 0.0
	check(cam.man_pos(view, m).is_equal_approx(cam.local_from_men[m.id]), "step boundary starts at previous tick position")

	# Shake works without the cinematic camera toggle, stays off during touch drags.
	var fx = preload("res://src/projectile_fx.gd").new()
	var probe := ShakeProbe.new()
	fx.shake = 0.15
	check(fx.offset(probe) != Vector2.ZERO, "explosion shake works when cinematic camera is disabled")
	probe.touches.append(Vector2.ZERO)
	check(fx.offset(probe) == Vector2.ZERO, "touch gesture suppresses shake offset")
	probe.touches.clear()
	fx.shake = 0.05
	check(fx.age(0.02), "active shake keeps requesting redraws")
	var fx_sim = {"tick": 20, "men": [], "army": [], "projectile_fx": [{"kind": "cannon", "pos": Vector2.ZERO, "axis": Vector2.RIGHT, "radius": 0.0, "tick": 20, "source_unit": -1}]}
	fx.shake = 0.0
	fx.consume(probe, fx_sim, false)
	check(fx.shake > 0.0 and probe.sound.cinematic == false, "cannon blast sets shake without cinematic mode")

func _initialize():
	_check_interpolation()
	_check_local_interpolation()
	_check_long_battle()
	_check_four_survivors()
	_check_multiple_sales()
	_check_full_deployment()
	var map_index = 1 if "--forest" in OS.get_cmdline_user_args() else 0
	var peers = [Duel.new(0,[0,1],76543,map_index),Duel.new(1,[0,1],76543,map_index)]
	var expected_life = [10, 10]
	var rounds = int(peers[0].battle.cfg.rounds)
	check(rounds == 12, "twelve-round match")
	for p in peers:
		check(p.battle.life == expected_life, "both players start with ten lives")
	for n in rounds:
		for i in 2:
			var p = peers[i]
			var local = p.draft()
			check((local.features != null) == (map_index == 1),"draft map")
			check(local.round_no == n+1 and local.factions == [0,1] and local.factions[i] == i,"canonical draft perspective")
			if n == 0:
				check(local.choose_opening(2 if i == 0 else i,i),"opening leaves budget for mobilization and a recruit")
				check(local.upgrade(i),"upgrade")
				var kind := 1 if i == 0 else 7
				check(local.buy(i,kind,local.nearest_deployment_cell(i,kind,Vector2i(0,0))) == "","extra recruit")
			if n == 1:
				check(local.sell(i,local.armies[i][0].id) == "","sell one")
				var kind := 1 if i == 0 else 7
				check(local.buy(i,kind,local.nearest_deployment_cell(i,kind,Vector2i(0,8))) == "","recruit again")
			if local.policy_due(i):
				check(not p.lock_in(local), "must choose a policy before locking")
				check(local.choose_policy(i, 2), "choose tactical policy")
			check(p.lock_in(local) and not p.lock_in(local),"lock once")
			p.update(self)
			check(packets.is_empty(),"secret until both lock")
		for p in peers:
			p.receive({"op":"lock","round":n+1})
			p.update(self)
		for i in 2:
			var p = peers[i]
			p.receive(packets[1-i])
			check(p.failed == "" and p.battle.phase == "battle","valid plans")
			check((p.battle.sim.features != null) == (map_index == 1),"battle map")
			if p.battle.phase != "battle":
				quit(1)
				return
			check(p.battle.armies[i].size() == 4,"no bot recruitment")
		play(peers,n)
		if failures:
			quit(1)
			return
		packets.clear()
		for p in peers: p.update(self)
		var battle = peers[0].battle
		var damage = 0
		if battle.outcome >= 0:
			damage = 1
			expected_life[1 - battle.outcome] -= damage
		for i in 2:
			var p = peers[i]
			p.receive(packets[1-i])
			p.update(self)
			check(p.verified and not p.advance(),"wait for other device")
			check(p.battle.damage == damage and p.battle.life == expected_life, "one life per lost round")
			check(p.battle.match_over == (n + 1 == rounds or 0 in expected_life), "round cap or elimination")
		packets.clear()
		print("Verified round ",n+1," ",peers[0].report)
		var gold = battle.gold.duplicate()
		for p in peers:
			p.receive({"op":"next","round":n+1})
			if n + 1 == rounds or 0 in expected_life:
				check(not p.advance() and p.battle.round_no == n + 1 and p.battle.gold == gold, "no extra round or income after the final report")
				continue
			var income = int(battle.cfg.round_income[n])
			if n + 2 == rounds:
				check(income == 600, "each side receives 600 for round twelve")
			check(p.advance(),"advance together")
			check(p.battle.gold == [gold[0] + income, gold[1] + income], "both peers apply the same rising income")
			p.receive({"op":"lock","round":n+1})
			check(not p.other_locked,"ignore stale lock")
		if 0 in expected_life: break
	var edge = Duel.new(0,[0,0],123)
	check(edge.battle.deployment_tile() == Vector2i(4, 4) and edge.draft().deployment_tile() == Vector2i(4, 4), "authoritative and local draft share square tiles")
	check(edge._apply(1,{"sold":-1,"tier":1,"units":[[0,1,1]]}),"accept new front edge")
	check(edge.battle.armies[1][0].cell == Vector2i(1,1) and edge.battle.center(1,0,edge.battle.armies[1][0].cell).x < edge.battle.board.get_center().x + 300,"guest canonical cell stays on right half near front")
	for bad in [null, {}, {"sold":-1,"tier":1,"units":[[4,1,0]]},
			{"sold":-1,"tier":1,"units":[[0,0,0]]},
			{"sold":-1,"tier":1,"units":[[0,1,1],[0,1,1]]},
			{"sold":-1,"tier":1,"units":[[0,Duel.Model.EXPANDED_GRID.x,0]]},
			{"sold":-1,"tier":1,"units":[[0,1,1],[0,5,1],[0,9,1],[0,13,1],[0,17,1],[0,21,1]]}]:
		var p = Duel.new(0,[0,0],123)
		check(not p._apply(1,bad),"reject invalid plan")
	var clock = Duel.Clock.new(peers[0].battle,1)
	clock.start(self)
	clock.frame({"id":8,"inputs":[[0,["go",clock.game.round_no]]]},self)
	clock.frame({"id":10,"inputs":[]},self)
	check("缺少同步帧" in clock.failed,"missing frame stops simulation")
	clock = Duel.Clock.new(peers[0].battle,1)
	clock.epoch = 1
	clock._accept(0,["check",clock.game.round_no,30,1],5)
	clock._accept(1,["check",clock.game.round_no,30,2],5)
	check("不一致" in clock.failed,"detect drift")
	print("Versus failures: ",failures)
	quit(1 if failures else 0)
