extends RefCounted

const Wildlife = preload("res://src/battle_wildlife.gd")

# The first host marker establishes the common epoch even when a client
# receives a different number of empty frames during service startup.
const RATE = 30
const PREP = 15 * RATE
var game
var seat: int
var started = false
var stopped = false
var epoch = -1
var last = -1
var prep_left = PREP
var ready = [false,false]
var confirmed = [false,false]
var done_sent = false
var stopping = false
var pending = {}
var seq = 0
var processed = [0,0]
var checks = [{},{}]
var _checked := [0, 0]
var _expected := {}
var _previous := ""
var result_digest := ""
var failed = ""
var hint = ""
var received_ms = Time.get_ticks_msec()
var live_frames = 0

func _init(model, side: int, previous: String = ""):
	game = model
	seat = side
	_previous = previous

func start(link):
	if started: return
	started = true
	if seat == 0: link.input(JSON.stringify(["go",game.round_no]))

func can_order():
	return epoch >= 0 and game.phase == "battle" and not stopped and failed == "" and (prep_left == 0 or not ready[seat])

func submit(link, id: int, point: Vector2, append: bool, target: int, guard := false):
	if not can_order(): return
	if game.cp[seat] <= pending.size():
		hint = "体力不足" if pending.is_empty() else "正在确认指令"
		return
	var f = game.fighter(id)
	if f.is_empty() or f.side != seat: return
	seq += 1
	pending[seq] = true
	var packet := ["order",game.round_no,seq,id,roundi(point.x*16),roundi(point.y*16),append,target]
	if guard: packet.append(true)
	link.input(JSON.stringify(packet))

func prepare(link):
	if prep_left > 0 and can_order() and pending.is_empty():
		link.input(JSON.stringify(["ready",game.round_no]))

func _int_in(v,lo,hi):
	return (v is float or v is int) and v >= lo and v <= hi and int(v)==v

func _company_id(value) -> bool:
	if _int_in(value, 0, game.next_id - 1): return true
	return _int_in(value, 10000, 10012) and not game.fighter(int(value)).is_empty()

func _target_id(value) -> bool:
	return _company_id(value) or (_int_in(value, Wildlife.TARGET_BASE, Wildlife.TARGET_BASE + Wildlife.COUNT - 1) and not game.wildlife.animal(int(value)).is_empty()) or (_int_in(value, 1000000, 1000063) and game.is_structure_target(int(value)))

func _order(side: int, data: Array):
	if game.phase != "battle" or (prep_left > 0 and ready[side]): return
	if data.size()!=8 and (data.size()!=9 or not data[8] is bool or not data[8]): return
	if not _int_in(data[2],1,1000000) or not _company_id(data[3]): return
	if not _int_in(data[4],-100000,100000) or not _int_in(data[5],-100000,100000): return
	if not data[6] is bool or (data[7] != -1 and not _target_id(data[7])): return
	var number = int(data[2])
	if number <= processed[side]: return
	processed[side] = number
	var point = Vector2(data[4],data[5])/16.0
	var accepted = (data[7] >= 0 or game.BATTLEFIELD.has_point(point)) and game.order(side,int(data[3]),point,data[6],int(data[7]),data.size()==9)
	if side == seat:
		pending.erase(number)
		hint = "指令已执行" if accepted else "指令无效 · 未扣体力"

func fingerprint():
	var state = [game.tick,game.cp,game.cp_regen,game.sim.rng.state]
	if not game.wildlife.animals.is_empty(): state.append(game.wildlife.animals)
	if game.policies_enabled:
		state.append(preload("res://src/policy_state.gd").snapshot(game))
		if game.sim.policy: state.append(game.sim.policy.fingerprint())
	for c in game.sim.army:
		if c.skirmish and not c.orders.is_empty():
			state.append(game.sim.skirmish_route_state(c))
		if c.can_brace and game.sim.guard_target(c) >= 0: state.append(["guard",game.sim.guard_target(c)])
		if c.pursuit_man >= 0: state.append(["pursuit",c.pursuit_man])
		state.append([c.alive,c.routed,c.focus,c.center,c.axis,c.target,
			c.orders.map(func(o): return [o.point,o.target])])
	for m in game.sim.men:
		state.append([m.pos,m.hp,m.cool,m.aim,m.velocity])
	for shot in game.sim.missiles:
		state.append([shot.unit,shot.goal,shot.arrival])
	return state.hash()

# Both seats derive this from the agreed opening, accepted orders and the
# resulting simulation. No balances or winner fields are read from the wire.
func digest() -> String:
	var state = [_previous, game.round_no, game.sim.seed_value, game.tick, game.factions,
		game.armies, game.tiers, game.order_log, game.cp, game.life, game.wins, game.gold,
		game.outcome, game.damage, game.match_over, game.match_winner,
		game.fighters.map(func(f): return f.company.alive), fingerprint(),
		preload("res://src/policy_state.gd").snapshot(game)]
	return JSON.stringify(state, "", true, true).sha256_text()

func _confirmation(side: int) -> String:
	return ("%s/%d" % [result_digest, side]).sha256_text()

func _accept(side: int, data, id: int):
	if not data is Array or data.size()<2 or data[1]!=game.round_no: return
	if epoch < 0:
		if side == 0 and data[0] == "go": epoch = id
		return
	match data[0]:
		"ready": ready[side] = true
		"order": _order(side,data)
		"check":
			if data.size()!=4 or not _int_in(data[2],0,game.tick) or not _int_in(data[3],0,4294967295): return
			var tick = int(data[2])
			if tick % 30 != 0: return
			if tick <= _checked[side]: return
			if tick != _checked[side] + 30 or _expected.get(tick) != int(data[3]):
				failed = "第 %d 步战场状态不一致，已停止" % tick
				return
			_checked[side] = tick
			checks[side][tick] = int(data[3])
			if checks[1-side].has(tick):
				checks[0].erase(tick)
				checks[1].erase(tick)
				_expected.erase(tick)
		"done":
			if not done_sent or data.size() != 4 or data[2] != game.tick or data[3] != _confirmation(side):
				failed = "双方战果不一致，本局已停止"
			elif _checked[side] != game.tick - game.tick % 30:
				failed = "缺少战场校验，本局已停止"
			else:
				confirmed[side] = true

func frame(event: Dictionary, link):
	if not started or stopped or failed != "": return
	var id = int(event.id)
	if id <= last: return
	if epoch >= 0 and last+1 != id:
		failed = "缺少同步帧，已停止本局"
		return
	last = id
	received_ms = Time.get_ticks_msec()
	# Transport supplies the sender's seat. The payload never selects a side.
	for item in event.inputs:
		if item is Array and item.size()==2 and _int_in(item[0],0,1):
			_accept(int(item[0]),item[1],id)
	if failed != "" or epoch < 0: return
	if prep_left > 0:
		prep_left = 0 if ready[0] and ready[1] else prep_left-1
		return
	if game.phase == "battle":
		live_frames += 1
		if live_frames % 2 == 0:
			game.step()
			if game.tick % 30 == 0:
				_expected[game.tick] = fingerprint()
				link.input(JSON.stringify(["check", game.round_no, game.tick, _expected[game.tick]]))
	if game.phase == "result":
		if not done_sent:
			done_sent = true
			result_digest = digest()
			link.input(JSON.stringify(["done", game.round_no, game.tick, _confirmation(seat)]))
		if seat == 0 and confirmed[0] and confirmed[1] and not stopping:
			stopping = true
			link.finishSync()

func stop():
	if not (confirmed[0] and confirmed[1]): failed = "帧同步提前结束"
	stopped = true
