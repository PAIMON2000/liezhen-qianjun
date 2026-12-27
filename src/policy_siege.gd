extends RefCounted

# Independent of the regular missile array. A tower has neither a soldier ID
# nor a team slot, so its shots must never index the battle's roster.
const Field = preload("res://src/field_features.gd")
const BATTERIES = {
	"victoria": {"reach":400, "period":1, "count":4, "power":32.0},
	"rhine": {"reach":300, "period":1, "count":2, "power":36.4},
	"crowns": {"reach":485, "period":4, "count":1, "power":50.4},
	"coast": {"reach":INF, "period":4, "count":3, "power":90.0},
}

var shots: Array[Dictionary] = []
var _batteries: Array[Dictionary] = []
var _barriers := [null, null]
var _site_barriers := {}
var has_barriers := false

func add(side: int, faction: String, zones: Array, site_ids: Array = [], origin_offset := Vector2.ZERO) -> void:
	if not BATTERIES.has(faction):
		return
	if faction == "coast":
		_batteries.append({"side":side, "source":faction, "pos":Vector2(600, -700) + origin_offset})
		return
	if faction == "rhine":
		_barriers[1 - side] = Field.new(0)
		has_barriers = true
	for i in zones.size():
		var rect: Rect2 = zones[i]
		var site_id: int = int(site_ids[i]) if i < site_ids.size() else -1
		_batteries.append({"side":side, "source":faction, "pos":rect.get_center(), "site":site_id})
		if faction == "rhine":
			_barriers[1 - side].WALLS.append(rect)
			_site_barriers[site_id] = {"field": _barriers[1 - side], "rect": rect}

func remove_site(site_id: int) -> void:
	for i in range(_batteries.size() - 1, -1, -1):
		if int(_batteries[i].get("site", -1)) == site_id:
			_batteries.remove_at(i)
	if _site_barriers.has(site_id):
		var entry: Dictionary = _site_barriers[site_id]
		entry.field.WALLS.erase(entry.rect)
		_site_barriers.erase(site_id)
		for side in 2:
			if _barriers[side] != null and _barriers[side].WALLS.is_empty():
				_barriers[side] = null
		has_barriers = _barriers[0] != null or _barriers[1] != null

# An enemy-only copy of the map's obstacle rules lets owners pass through
# their own wagons. No additions to the shared map survive between battles.
func steer(sim) -> void:
	for k in sim.team_count:
		var field = _barriers[int(k >= sim.split)]
		var c = sim.army[k]
		if not field or c.routed >= 0 or c.braced:
			continue
		var goal: Vector2
		if not c.orders.is_empty():
			goal = c.orders[0].destination(sim.army)
		elif c.target >= 0:
			goal = sim.army[c.target].center
		else:
			continue
		var corner: Vector2 = field.bend(c.center, goal, 17)
		if corner != goal:
			c.advance_dir = c.center.direction_to(corner)

func constrain(sim) -> void:
	for m in sim.live:
		var field = _barriers[int(m.unit >= sim.split)]
		if not field:
			continue
		var point: Vector2 = field.constrain(m.pos)
		if point != m.pos:
			# Close combat seeks the nearest soldier directly. Slide along the
			# obstruction to the nearer corner even after contact.
			var c = sim.army[m.unit]
			var goal: Vector2 = sim.army[c.target].center if c.target >= 0 else point
			for rect: Rect2 in field.WALLS:
				if not rect.grow(5).has_point(point):
					continue
				var delta := point - rect.get_center()
				if absf(delta.x / rect.size.x) > absf(delta.y / rect.size.y):
					point.y += (1 if goal.y > rect.get_center().y else -1) * c.speed / sim.hz
				else:
					point.x += (1 if goal.x > rect.get_center().x else -1) * c.speed / sim.hz
				break
			m.pos = field.constrain(point)

func _fire(sim, battery: Dictionary) -> void:
	var spec: Dictionary = BATTERIES[battery.source]
	var fleet: bool = battery.source == "coast"
	if fleet:
		if sim.tick not in [2 * sim.hz, 6 * sim.hz, 10 * sim.hz]:
			return
	elif (sim.tick - 1) % (sim.hz * spec.period) != 0:
		return
	var targets: Array = []
	for m in sim.live:
		if int(m.unit >= sim.split) == battery.side or sim.army[m.unit].concealed:
			continue
		if battery.pos.distance_squared_to(m.pos) <= spec.reach * spec.reach:
			targets.append(m)
	if targets.is_empty():
		return
	for i in spec.count:
		# Snapshot a visible target at launch. Fixed tie-breaking and a
		# deterministic spread across enemy ranks avoid rendering-time RNG.
		var index: int = (i * targets.size() / int(spec.count) + sim.tick) % targets.size()
		var target = targets[index]
		var origin: Vector2 = battery.pos
		if fleet:
			origin.x = target.pos.x + (i - 1) * 120
		var speed := 430.0 if battery.source == "victoria" else 600.0
		var flight: int = sim.hz if fleet else maxi(1, ceili(origin.distance_to(target.pos) * sim.hz / speed))
		var lead: Vector2 = target.velocity.limit_length(32) * flight / sim.hz if target.moving else Vector2.ZERO
		shots.append({"side":battery.side, "source":battery.source, "origin":origin,
			"goal":target.pos + lead, "launch":sim.tick, "arrival":sim.tick + flight})

func _impact(sim, shot: Dictionary) -> void:
	var closest = null
	var distance := 7.0 * 7.0
	for m in sim.live:
		if int(m.unit >= sim.split) == shot.side:
			continue
		var d: float = m.pos.distance_squared_to(shot.goal)
		if d < distance:
			distance = d
			closest = m
	if not closest:
		return
	var guard: float = sim.army[closest.unit].arrow_shield
	if guard > 0 and shot.source in ["victoria", "rhine"]:
		var facing: float = closest.face.dot(closest.pos.direction_to(shot.origin))
		var chance: float = sim.BLOCK_FRONT if facing >= sim.DEFENSE_ARC else (
			sim.BLOCK_SIDE if facing > -sim.DEFENSE_ARC else 0.0)
		if shot.source == "rhine":
			chance *= sim.DIRECT_BLOCK
		if sim.rng.randf() < chance * guard:
			closest.blocked_at = sim.tick
			sim.blocks += 1
			return
	sim.queue_siege_damage(closest, BATTERIES[shot.source].power)

func resolve(sim) -> void:
	for battery in _batteries:
		_fire(sim, battery)
	for i in range(shots.size() - 1, -1, -1):
		if shots[i].arrival <= sim.tick:
			_impact(sim, shots[i])
			var shot := shots[i]
			sim.cue_projectile("burst" if shot.source in ["crowns", "coast"] else "spark", shot.goal,
				Vector2.ZERO, 0.0, -1, shot.source)
			shots.remove_at(i)
