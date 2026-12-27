extends RefCounted

const TARGET_BASE := 900000
const COUNT := 3
const SPEED := 13.0

var animals: Array[Dictionary] = []

# These map indices are the authored Linbao landscape and its competitive layout.
static func supports_map(index: int) -> bool:
	return index in [1, 10]

func _open_ground(model, point: Vector2) -> bool:
	if not model.board.grow(-20.0).has_point(point):
		return false
	for offset in [Vector2.ZERO, Vector2(20, 0), Vector2(-20, 0), Vector2(0, 20), Vector2(0, -20)]:
		if model.features.blocked(point + offset) or model.features.forest(point + offset):
			return false
	return true

func _clear_spawn(model, point: Vector2) -> bool:
	if not _open_ground(model, point):
		return false
	for f in model.fighters:
		if f.company.center.distance_to(point) < f.company.extent + 28.0:
			return false
	for other in animals:
		if other.home.distance_to(point) < 110.0:
			return false
	return true

func setup(model) -> void:
	animals.clear()
	if model.features == null or not supports_map(int(model.features.map_index)):
		return
	# Scatter them on the inner flanks of the arena. The top/bottom bands remain
	# visible in the opening camera while staying clear of the central engagement.
	# Pure board-relative candidates: never consume the battle RNG or camera state.
	var preferred := [Vector2(0.34, 0.25), Vector2(0.72, 0.27), Vector2(0.40, 0.76)]
	var board: Rect2 = model.board
	for i in COUNT:
		var anchor: Vector2 = board.position + preferred[i] * board.size
		var home := Vector2.INF
		var best := INF
		for row in [0.25, 0.31, 0.69, 0.75, 0.79]:
			for column in range(3, 10):
				var candidate := board.position + Vector2(column / 12.0, row) * board.size
				var score := candidate.distance_squared_to(anchor)
				if score < best and _clear_spawn(model, candidate):
					best = score
					home = candidate
		if home == Vector2.INF:
			continue
		animals.append({"id": TARGET_BASE + i, "home": home, "pos": home, "last": home,
			"left": i % 2 == 0, "state": "idle", "dead": -1, "hit": -1})

func animal(id: int) -> Dictionary:
	for sheep in animals:
		if sheep.id == id:
			return sheep
	return {}

func locked_target(model, company_id: int) -> Dictionary:
	if animals.is_empty(): return {}
	for i in range(model.order_log.size() - 1, -1, -1):
		var entry: Array = model.order_log[i]
		if entry[2] == company_id:
			var sheep := animal(int(entry[6]))
			if not sheep.is_empty() and sheep.dead < 0:
				return sheep
			return {}
	return {}

func step(model) -> void:
	for sheep in animals:
		sheep.last = sheep.pos
		if sheep.dead >= 0:
			continue
		var seconds: float = float(model.tick) / model.HZ + (sheep.id - TARGET_BASE) * 2.7
		var cycle := fposmod(seconds, 11.0)
		var heading := Vector2.from_angle(floorf(seconds / 11.0) * 2.39996 + sheep.id * 1.1)
		sheep.state = "idle" if cycle < 1.8 else ("grass" if cycle < 5.0 else "move")
		if sheep.state == "move":
			var goal: Vector2 = sheep.home + heading * 38.0
			var next: Vector2 = sheep.pos.move_toward(goal, SPEED / model.HZ)
			if next.is_equal_approx(sheep.pos) or not _open_ground(model, next):
				sheep.state = "idle"
			else:
				sheep.left = next.x < sheep.pos.x
				sheep.pos = next
	var latest := {}
	for entry in model.order_log:
		latest[entry[2]] = int(entry[6])
	for f in model.fighters:
		var sheep := animal(latest.get(f.id, -1))
		if sheep.is_empty() or sheep.dead >= 0 or f.company.routed >= 0 or f.company.alive <= 0:
			continue
		var c = f.company
		var distance := INF
		for m in c.men:
			if m.hp > 0:
				distance = minf(distance, m.pos.distance_to(sheep.pos))
		if distance <= maxf(12.0, c.reach):
			if sheep.hit < 0:
				sheep.hit = model.tick
			else:
				var away: Vector2 = c.center.direction_to(sheep.pos)
				if away.is_zero_approx(): away = Vector2.RIGHT
				var retreat: Vector2 = sheep.pos + away * SPEED * 2.0 / model.HZ
				if _open_ground(model, retreat):
					sheep.left = away.x < 0.0
					sheep.pos = retreat
					sheep.state = "move"
			if model.tick - sheep.hit >= model.HZ:
				sheep.dead = model.tick
				c.orders.clear()
		elif c.focus < 0:
			var point: Vector2 = model.waypoint(f.kind, sheep.pos)
			if not model.features or not model.features.blocked(point):
				if c.orders.is_empty():
					c.orders.append(model.Battle.Order.new(point))
				elif c.orders[0].target < 0:
					c.orders[0].point = point
