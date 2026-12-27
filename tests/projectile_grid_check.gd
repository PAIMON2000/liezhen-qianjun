extends SceneTree

const Model = preload("res://src/campaign_model.gd")
var failures := 0
var checks := 0

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _duel(kind: int):
	var game = Model.new(42)
	game.versus = true
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.buy(0, kind, Vector2i(12, 6))
	game.buy(1, 0, Vector2i(2, 6))
	game.start()
	return game.sim

# Independent reference: scan in live order, without cell bounds or early exits.
func _linear(sim, a: Vector2, b: Vector2, source: int, skip: Array) -> int:
	var unit = sim.men[source].unit
	var radius = sim.diameter * 0.5
	var axis = a.direction_to(b)
	var length = a.distance_to(b)
	var best = INF
	var hit = -1
	for m in sim.live:
		if m.id == source or m.id in skip: continue
		if m.unit == unit and sim.army[unit].pass_company: continue
		var delta = m.pos - a
		var side = absf(delta.cross(axis))
		if side > radius: continue
		var along = delta.dot(axis)
		var half_chord = sqrt(maxf(0, radius * radius - side * side))
		var enter = along - half_chord
		if enter <= length and enter < best and along + half_chord >= 0:
			best = enter
			hit = m.id
	return hit

func _ray(sim, a: Vector2, b: Vector2, skip: Array = []) -> void:
	var expected = _linear(sim, a, b, 0, skip)
	var actual = sim._intercept(a, b, 0, skip)
	_check(actual == expected, "%s -> %s skip %s expected %d got %d" % [a, b, skip, expected, actual])

func _intercepts() -> void:
	var sim = _duel(5)
	var rng = RandomNumberGenerator.new()
	rng.seed = 192
	var corner = sim.bounds.position + Vector2.ONE * sim.CELL * 6
	for m in sim.men:
		m.pos = corner + Vector2(rng.randf_range(-80, 80), rng.randf_range(-80, 80))
	sim._index()
	for i in 100:
		var a = corner + Vector2.from_angle(i * 0.7) * 100
		_ray(sim, a, sim.live[1 + i % (sim.live.size() - 1)].pos)

	var enemy = sim.army[1].men
	for m in sim.men: m.hp = 0
	for m in [sim.men[0], sim.men[1], enemy[0], enemy[1], enemy[2]]: m.hp = 100
	var start = corner - Vector2(90, 0)
	var end = corner + Vector2(90, 0)
	sim.men[0].pos = start
	sim.men[1].pos = corner - Vector2(30, 0)
	# The lower ID lies in the later row. Equal entry times must follow live order.
	enemy[0].pos = corner + Vector2(0, 3)
	enemy[1].pos = corner - Vector2(0, 3)
	enemy[2].pos = corner + Vector2(40, 0)
	sim._index()
	_ray(sim, start, end)
	_ray(sim, start, start)
	_ray(sim, start, end, [1])
	_ray(sim, start, end, [1, enemy[0].id])
	sim.army[0].pass_company = true
	_ray(sim, start, end)
	_ray(sim, end, start, [enemy[2].id])
	_ray(sim, corner + Vector2(0, 70), corner - Vector2(0, 70))
	_ray(sim, corner + Vector2(1, 3), end)
	_ray(sim, corner + Vector2(42, 0), end)
	for offset in [sim.diameter * 0.5 - 0.001, sim.diameter * 0.5 + 0.001]:
		var edge = Vector2(0, 3 + offset)
		_ray(sim, start + edge, end + edge)
		_ray(sim, end, enemy[2].pos + Vector2(offset, 0))
	# Identical positions reverse insertion order in a cell's linked list.
	enemy[1].pos = enemy[0].pos
	sim._index()
	_ray(sim, start, end)
	# A segment can extend beyond the padded grid on either side of the map.
	for edge in [sim.bounds.position, sim.bounds.end]:
		var step = edge.direction_to(sim.bounds.get_center())
		enemy[0].pos = edge + step * 12
		sim._index()
		_ray(sim, edge + step * 40, edge - step * 80)
		_ray(sim, edge - step * 80, edge - step * 40)

func _impact_after_move(kind: int, count: int) -> void:
	var sim = _duel(kind)
	sim.army[1].armor = 0
	var enemy = sim.army[1].men
	var friend = sim.men[1]
	var point = sim.bounds.position + Vector2.ONE * sim.CELL * 10
	for m in sim.men: m.hp = 0
	for m in [sim.men[0], friend, enemy[0], enemy[1], enemy[2]]:
		m.hp = 100
		m.pos = point + Vector2(0, 4 * sim.CELL)
		m.face = Vector2.RIGHT
	sim.men[0].pos = point - Vector2(80, 0)
	sim._index()
	# Simulate crossing cell boundaries between _index and _resolve_missiles.
	enemy[0].pos = point + Vector2(0, 3)
	enemy[1].pos = point - Vector2(0, 3)
	enemy[2].pos = point + Vector2(36, 0)
	friend.pos = point + Vector2(18, 0)
	sim.tick = 1
	var rng = RandomNumberGenerator.new()
	rng.state = sim.rng.state
	var expected = PackedFloat32Array()
	expected.resize(sim.men.size())
	# One shot exercises the scan, a batch exercises the rebuilt impact grid.
	for i in count:
		var shot = Model.Battle.Shot.new()
		shot.origin = sim.men[0].pos
		shot.goal = point
		shot.power = 100
		shot.straight = kind == 5
		shot.arrival = 1
		sim.missiles.append(shot)
		if kind == 6:
			for m in [friend, enemy[0], enemy[1]]:
				var damage: float = shot.power * (1.0 - 0.65 * m.pos.distance_to(point) / 36.0)
				expected[m.id] += damage * (0.5 if m == friend else 1.0)
		elif kind == 3:
			for m in [enemy[0], enemy[1]]:
				rng.randf()
				expected[m.id] += shot.power
		else:
			# A rear hit checks the shield once even though the block chance is zero.
			rng.randf()
			expected[enemy[0].id] += shot.power
	sim._resolve_missiles()
	var label = " kind %d x %d" % [kind, count]
	_check(sim.pending == expected, "moved targets and hit order" + label)
	_check(sim.rng.state == rng.state, "random sequence" + label)
	_check(sim.friendly_hits == count * int(kind == 6) and sim.missiles.is_empty(), "resolution" + label)

func _init() -> void:
	_intercepts()
	for kind in [5, 3, 6]:
		for count in [1, 3]: _impact_after_move(kind, count)
	print("Projectile grid: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
