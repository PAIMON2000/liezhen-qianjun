extends RefCounted

const OakFX = preload("res://src/oak_fx.gd")

# Short, ground-anchored traces sampled from confirmed movement. All state here
# belongs to the renderer; neither playback nor camera redraws advance the sim.
const LIFE_TICKS := 10
const SAMPLE_TICKS := 2
const MAX_PUFFS := 160

var _sim_id := -1
var _tick := -1
var _puffs: Array[Dictionary] = []

func draw(g) -> void:
	if g.game.phase != "battle": return
	var sim = g.game.sim
	var next_id: int = sim.get_instance_id()
	if next_id != _sim_id or sim.tick < _tick or sim.tick - _tick > LIFE_TICKS:
		_puffs.clear()
		_sim_id = next_id
		_tick = sim.tick - 1
	if sim.tick > _tick:
		_sample(g, sim, mini(sim.tick - _tick, SAMPLE_TICKS))
		_tick = sim.tick
	var display_tick := float(sim.tick)
	if g.duel and g.net_smooth.to_tick >= 0:
		display_tick = lerpf(g.net_smooth.from_tick, g.net_smooth.to_tick, g.net_smooth.alpha)
	var scale: float = g._battle_scale()
	var density: float = g.scale.x
	# Fade smoothly into the map at distances where dust would become screen noise.
	var visibility := smoothstep(0.18, 0.65, scale * density)
	if visibility <= 0.0: return
	for puff in _puffs:
		if _hidden(g, sim, puff.unit): continue
		var age := (display_tick - float(puff.birth)) / LIFE_TICKS
		if age < 0.0 or age >= 1.0: continue
		var center: Vector2 = g.project(puff.pos - puff.direction * (7.0 + 9.0 * age))
		# Soldier art is centred on its model position. The offset puts the trace
		# at foot level and remains proportional to the battlefield when zooming.
		center.y += (6.0 - 2.0 * age) * scale
		var pixel := maxf(1.0, roundf(scale * (2.0 + 1.2 * age) * density)) / density
		var alpha := visibility * (0.70 if puff.mounted else 0.56) * smoothstep(0.0, 0.14, age) * (1.0 - age)
		center = (center * density).round() / density
		var area := Rect2(center - Vector2(pixel * 2.0, 0), Vector2(pixel * 4.0, pixel * 2.0))
		if not g.field.encloses(area.grow(pixel)): continue
		OakFX.draw(g, "dust", center, pixel * 2.5, age, 1 if puff.direction.x > 0 else -1, Color(1,1,1,alpha))

func _hidden(g, sim, unit: int) -> bool:
	return sim.army[unit].concealed and g.game.fighters[unit].side != g._my_side()

func _sample(g, sim, elapsed: int) -> void:
	# Keep one extra tick for the online display interpolation.
	while not _puffs.is_empty() and sim.tick - _puffs[0].birth > LIFE_TICKS + 1:
		_puffs.pop_front()
	if sim.tick == 0: return
	for unit in sim.army.size():
		var company = sim.army[unit]
		if company.alive <= 0 or company.men.is_empty() or _hidden(g, sim, unit): continue
		if g.game.fighters[unit].get("special", "") == "mirage": continue
		if posmod(sim.tick + unit, SAMPLE_TICKS) >= elapsed: continue
		# Rotate through the actual ranks. Prefer a rear sample so the trail
		# emerges from behind the group, even when the sprites overlap densely.
		var index := posmod(floori(float(sim.tick) / SAMPLE_TICKS) * 7 + unit * 13, company.men.size())
		var stride := maxi(1, floori(float(company.men.size()) / 4))
		var rear := INF
		var chosen = null
		for offset in mini(4, company.men.size()):
			var man = company.men[(index + offset * stride) % company.men.size()]
			var delta: Vector2 = man.pos - man.last_pos
			if man.hp <= 0 or not man.moving or delta.length_squared() < 0.09: continue
			var depth: float = (man.pos - company.center).dot(delta.normalized())
			if depth < rear:
				rear = depth
				chosen = man
		if chosen == null: continue
		if _puffs.size() >= MAX_PUFFS:
			_puffs.pop_front()
		_puffs.append({"unit": unit, "birth": sim.tick - 1, "pos": chosen.last_pos,
			"direction": (chosen.pos - chosen.last_pos).normalized(), "mounted": company.kind == "rider"})
