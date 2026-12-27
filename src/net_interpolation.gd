extends RefCounted

var from_men = PackedVector2Array()
var to_men = PackedVector2Array()
var from_companies = PackedVector2Array()
var to_companies = PackedVector2Array()
var from_tick := -1
var to_tick := -1
var interval := 1.0 / 15.0
var alpha := 1.0

func clear() -> void:
	from_men.clear()
	to_men.clear()
	from_companies.clear()
	to_companies.clear()
	from_tick = -1
	to_tick = -1
	alpha = 1.0

func reset(sim) -> void:
	if sim == null:
		clear()
		return
	interval = 1.0 / sim.hz
	from_tick = sim.tick
	to_tick = sim.tick
	alpha = 1.0
	_capture(sim)

func _capture(sim) -> void:
	to_men.resize(sim.men.size())
	for i in sim.men.size():
		to_men[i] = sim.men[i].pos
	from_men = to_men.duplicate()
	to_companies.resize(sim.army.size())
	for i in sim.army.size():
		to_companies[i] = sim.army[i].center
	from_companies = to_companies.duplicate()

func advance(sim) -> void:
	if to_tick < 0 or sim.tick == to_tick:
		return
	if to_men.size() != sim.men.size() or to_companies.size() != sim.army.size():
		reset(sim)
		return
	for i in to_men.size():
		from_men[i] = man_pos(i)
		to_men[i] = sim.men[i].pos
	for i in to_companies.size():
		from_companies[i] = company_pos(i)
		to_companies[i] = sim.army[i].center
	from_tick = to_tick
	to_tick = sim.tick
	alpha = 0.0

func tick(delta: float) -> bool:
	if to_tick <= from_tick or alpha >= 1.0:
		return false
	alpha = minf(1.0, alpha + delta / interval)
	return true

func man_pos(index: int) -> Vector2:
	return from_men[index].lerp(to_men[index], alpha)

func company_pos(index: int) -> Vector2:
	return from_companies[index].lerp(to_companies[index], alpha)

func missile_progress(shot) -> float:
	return lerpf(shot.progress(from_tick), shot.progress(to_tick), alpha)
