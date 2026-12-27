extends SceneTree

const Duel = preload("res://src/versus.gd")
var failures := 0
var requests := 0
var settled := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func verify(round_no: int, digest: String) -> void:
	requests += 1
	check(round_no == 1 and digest == "fixture".sha256_text(), "relay receives current digest")

func _finished() -> Duel:
	var p := Duel.new(0, [0, 1], 22, 0, true)
	p.battle.phase = "result"
	p.battle.match_over = true
	p.battle.match_winner = 0
	p.report = "fixture".sha256_text()
	p.relay_required = true
	p.match_verified.connect(func(_f, _s, _w): settled += 1)
	return p

func _reports() -> void:
	var p := _finished()
	p.receive({"op": "report", "round": 0, "data": p.report})
	p.receive({"op": "next", "round": 1})
	check(not p.next_ready and p.other_report.is_empty(), "reject early next or stale result")
	p.receive({"op": "report", "round": 1, "data": p.report})
	p.update(self)
	p.update(self)
	check(not p.verified and settled == 0 and requests == 1, "one relay request, no premature award")
	p.confirm_relay(2, p.report, "")
	p.update(self)
	check(not p.verified, "ignore wrong round response")
	p.confirm_relay(1, p.report, "")
	p.update(self)
	p.update(self)
	check(p.verified and settled == 1, "award exactly once")
	p = _finished()
	p.receive({"op": "report", "round": 1, "data": p.report})
	p.receive({"op": "report", "round": 1, "data": "mismatch".sha256_text()})
	p.update(self)
	check(p.failed != "" and not p.verified and settled == 1, "conflicting digest cannot overwrite the original")
	p = _finished()
	p.receive({"op": "report", "round": 1, "data": p.report})
	p.update(self)
	p.confirm_relay(1, "other".sha256_text(), "")
	p.update(self)
	check(p.failed != "" and not p.verified and settled == 1, "reject an unrelated relay acknowledgement")
	p = _finished()
	p._report_ms = Time.get_ticks_msec() - 30000
	p.update(self)
	check(p.failed != "" and not p.verified, "missing peer report times out without settlement")

func _connection() -> void:
	var p := Duel.new(0, [0, 1], 22)
	p.clock = Duel.Clock.new(p.battle, 0)
	p.clock.received_ms = Time.get_ticks_msec() - 30000
	p.connection_status("等待对方重连")
	p.update(self)
	check(p.failed.is_empty(), "suspend frame timeout while recovering")
	p.connection_status("")
	p.update(self)
	check(p.failed.is_empty() and p.reconnecting.is_empty(), "reset frame timer on recovery")
	p.connection_status("等待对方重连")
	p._reconnect_ms -= 51000
	p.update(self)
	check(p.failed != "" and not p.verified, "bounded reconnection wait")

func _checkpoint() -> void:
	var p := Duel.new(0, [0, 1], 22, 0)
	var clock = Duel.Clock.new(p.battle, 0)
	clock.epoch = 1
	clock.game.tick = 30
	clock._expected[30] = 77
	clock._accept(1, ["check", 1, 30, 78], 5)
	check(clock.failed != "", "each checkpoint must match the local simulation")
	clock = Duel.Clock.new(p.battle, 0)
	clock.epoch = 1
	clock.done_sent = true
	clock.result_digest = "real".sha256_text()
	clock._accept(1, ["done", 1, 30, clock._confirmation(1)], 6)
	check(clock.failed != "", "cannot finish without the expected checkpoint")
	clock = Duel.Clock.new(p.battle, 0)
	clock.epoch = 1
	clock.done_sent = true
	clock.result_digest = "real".sha256_text()
	clock._accept(1, ["done", 1, 30, clock._confirmation(0)], 6)
	check("战果不一致" in clock.failed, "cannot reflect the other seat's acknowledgement")

func _initialize():
	_reports()
	_connection()
	_checkpoint()
	print("Online integrity failures ", failures)
	quit(int(failures > 0))
