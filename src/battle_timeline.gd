extends RefCounted

# Observe the resolved step only. No simulation references survive a call.
# All times are ticks. A missing event stays -1, including at battle end.
var units: Array[Dictionary] = []
var cuts: Array[Dictionary] = []
var rears: Array[Dictionary] = []
var _seen := {}
var _pending: Array[Dictionary] = []
var _windows: Array[Dictionary] = []
var _guard_contact := PackedInt32Array()
var _history := PackedVector4Array()
var _bows: Array[int] = []

func _init(sim):
	_guard_contact.resize(sim.men.size())
	_guard_contact.fill(-100000)
	_history.resize(2 * sim.hz)
	for k in sim.team_count:
		if sim.army[k].kind == "archer": _bows.append(k)
		units.append({"first_hit":-1, "half_hp":-1, "half_men":-1, "broken":-1,
			"rally":-1, "rider_contact":-1, "front_hit":-1, "cut":-1,
			"rear":-1, "rear_target":-1, "return_hit":-1, "last_arrow":-1})

func guard_contact(man: int, tick: int) -> void:
	_guard_contact[man] = tick

func rear(tick: int, rider: int, target: int) -> void:
	var row := units[rider]
	if row.rear < 0:
		row.rear = tick
		row.rear_target = target
	rears.append({"tick":tick, "rider":rider, "target":target})

func rider_damage(sim, source: int, victim: int) -> void:
	var u := units[source]
	var target = sim.army[victim]
	if target.kind == "rider":
		if u.rider_contact < 0: u.rider_contact = sim.tick
	elif target.kind == "archer":
		var key: int = source * sim.team_count + victim
		if _seen.has(key): return
		_seen[key] = true
		if u.cut < 0: u.cut = sim.tick
		_pending.append({"tick":sim.tick, "rider":source, "bow":victim})
	elif not target.ranged:
		if u.front_hit < 0: u.front_hit = sim.tick
		if u.cut >= 0 and u.cut < sim.tick and u.return_hit < 0:
			u.return_hit = sim.tick

func _snapshot(sim, event: Dictionary, delta: Vector4) -> void:
	var left: bool = event.rider < sim.split
	var active := 0
	var engaged := 0
	for k in sim.team_count:
		var c = sim.army[k]
		if c.routed >= 0 or c.alive == 0: continue
		if (k < sim.split) == left:
			if c.kind != "guard": continue
			for m in c.men:
				if m.hp > 0 and m.swing >= sim.tick - 2 * sim.hz: active += 1
		else:
			for m in c.men:
				if m.hp > 0 and _guard_contact[m.id] >= sim.tick - 2 * sim.hz: engaged += 1
	event.merge({"active":active, "engaged":engaged, "dealt":delta.x if left else delta.z,
		"ff":delta.y if left else delta.w, "resume":-1, "silent":0, "observed":0,
		"bow_start":sim.stat_dealt[event.bow], "bow_damage":0.0})
	cuts.append(event)
	_windows.append(event)

func finish_step(sim) -> void:
	var t: int = sim.tick
	for k in sim.team_count:
		var c = sim.army[k]
		var u := units[k]
		if u.first_hit < 0 and sim.stat_taken[k] > 0: u.first_hit = t
		if u.half_hp < 0 and sim.stat_taken[k] >= 0.5 * c.total * c.max_hp: u.half_hp = t
		if u.half_men < 0 and c.alive * 2 <= c.total: u.half_men = t
		if u.broken < 0 and (c.routed >= 0 or c.alive == 0): u.broken = t
		if u.broken >= 0 and u.rally < 0 and c.routed < 0 and c.alive > 0: u.rally = t
	if _bows.is_empty(): return
	var totals := Vector4.ZERO
	for k in _bows:
		if k < sim.split:
			totals.x += sim.stat_dealt[k]
			totals.y += sim.stat_ff[k]
		else:
			totals.z += sim.stat_dealt[k]
			totals.w += sim.stat_ff[k]
	var slot := t % _history.size()
	for event in _pending: _snapshot(sim, event, totals - _history[slot])
	_pending.clear()
	_history[slot] = totals
	# After contact count time to the next actual arrow, censored at 5s or end.
	for i in range(_windows.size() - 1, -1, -1):
		var e := _windows[i]
		e.observed = t - e.tick
		e.bow_damage = sim.stat_dealt[e.bow] - e.bow_start
		if e.resume < 0:
			if t > e.tick and units[e.bow].last_arrow == t: e.resume = t
			e.silent = e.observed
		if e.observed >= 5 * sim.hz: _windows.remove_at(i)
