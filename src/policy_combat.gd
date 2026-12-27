extends RefCounted

const Siege = preload("res://src/policy_siege.gd")
const Field = preload("res://src/field_features.gd")
const Economy = preload("res://src/policy_economy.gd")
const AURA = 180.0
const AURA_SQUARED = AURA * AURA
const BLIZZARD_SECONDS = 15
const MIRAGE_SECONDS = 10
const WALL_SECONDS = 6
const WALL_DAMAGE_SCALE = 0.75
const WALL_SPEED_SCALE = 1.2
const KHANATE_EVADE_SPEED_SCALE = 1.15
const OATH_SECONDS = 5
const OATH_DAMAGE_SCALE = 0.8
const OATH_SPEED_SCALE = 1.2
const STRUCTURE_TARGET_BASE = 1000000
const STRUCTURE_HP = {
	"victoria": 420.0, "rhine": 360.0, "north_sea": 300.0, "zhendan": 260.0,
	"pharaoh": 480.0, "jade": 520.0, "crowns": 380.0, "holy_see": 420.0
}
const STRUCTURE_NAMES = {
	"victoria": "白桅箭塔", "rhine": "战争车堡", "north_sea": "渡鸦战旗", "zhendan": "铁壁城墙",
	"pharaoh": "太阳方尖碑", "jade": "翡翠密林", "crowns": "小型炮塔", "holy_see": "曦光神殿"
}

# These belong to one simulation. There are no references back to the model,
# mutable map data, or rendering objects.
var factions := ["", ""]
var wonders := ["", ""]
var tactics := ["", ""]
var zones := [[], []]
var structures: Array[Dictionary] = []
var structure_fx: Array[Dictionary] = []
var site_ids := [[], []]
var phoenix_fx: Array[Dictionary] = []
var shields := PackedFloat32Array()
var siege := Siege.new()
var shots: Array[Dictionary]:
	get: return siege.shots

var _saints := [-1, -1]
var _mirages: Array[int] = []
var _mirage_expiry: Dictionary = {}
var _mirage_cover: Dictionary = {}
var _mirage_seconds: int
var _fallback_scale := PackedFloat32Array()
var _phoenix := [false, false]
var _origin := PackedVector2Array()
var _formation: Dictionary = {}
var _speeds: Dictionary = {}
var _slow: Dictionary = {}
var _protected: Array[int] = []
var _raven: Dictionary = {}
var _restored: Array[int] = []
var _wall_until := PackedInt32Array()
var _wall_inside := PackedByteArray()
var _oath_until := PackedInt32Array()
var _rout_state := PackedInt32Array()
var _manual := {}

func _init(sim, adapter) -> void:
	var game = adapter.campaign
	_mirage_seconds = int(game.cfg.special_units.mirage.get("duration_seconds", MIRAGE_SECONDS))
	shields.resize(sim.men.size())
	_wall_until.resize(sim.team_count)
	_wall_until.fill(-1)
	_wall_inside.resize(sim.team_count)
	_oath_until.resize(sim.team_count)
	_oath_until.fill(-1)
	_rout_state.resize(sim.team_count)
	_rout_state.fill(-1)
	for side in 2:
		factions[side] = game.faction_id(side)
		if game.policy[side] == Economy.TACTICS:
			tactics[side] = factions[side]
		if game.policy[side] != Economy.WONDER:
			continue
		wonders[side] = factions[side]
		for cell in game.sites[side]:
			zones[side].append(Rect2(game.zone(side).position + Vector2(cell) * game.PITCH,
				Vector2(game.site_size(side)) * game.PITCH))
			site_ids[side].append(-1)
		if STRUCTURE_HP.has(wonders[side]):
			for i in zones[side].size():
				var rect: Rect2 = zones[side][i]
				var max_hp: float = STRUCTURE_HP[wonders[side]]
				site_ids[side][i] = structures.size()
				structures.append({"id": structures.size(), "side": side, "index": i,
					"key": wonders[side], "name": STRUCTURE_NAMES[wonders[side]],
					"rect": rect, "pos": rect.get_center(), "hp": max_hp, "max_hp": max_hp, "alive": true})
		siege.add(side, wonders[side], zones[side], site_ids[side], game.arena_offset)
	for k in sim.team_count:
		var c = sim.army[k]
		var side := int(k >= sim.split)
		_origin.append(c.center)
		# Fallback normally uses a fixed base instead of c.power. Carry
		# through the same multiplier as the company's standard attack.
		var standard: Dictionary = game.unit(adapter.companies[k].kind)
		var factor: float = c.power / maxf(1.0, standard.power)
		if tactics[side] == "rhine" and c.kind == "burgher":
			factor = 1.18
		_fallback_scale.append(factor)
		match adapter.companies[k].get("special", ""):
			"mirage":
				_mirages.append(k)
				var profile: Dictionary = game.cfg.special_units.mirage.get("source_overrides", {}).get(standard.id, {})
				_mirage_expiry[k] = int(profile.get("duration_seconds", _mirage_seconds)) * sim.hz
				if float(profile.get("cover", 0.0)) > 0.0:
					_mirage_cover[k] = {"fraction":float(profile.cover), "radius_squared":float(profile.get("cover_radius", AURA)) ** 2}
			"saint":
				_saints[side] = k
		if wonders[1 - side] == "tsardom":
			_slow[k] = c.speed
			c.speed *= 0.7
		if tactics[side] == "byzantium" and c.shield > 0:
			_protected.append(k)
		match wonders[side]:
			"gaul":
				_protected.append(k)
			"holy_see":
				_protected.append(k)
				for m in c.men:
					if _near_site(side, m.pos):
						shields[m.id] = c.max_hp * 0.15
			"byzantium":
				_formation[k] = game.formation_offsets(adapter.companies[k].kind, int(adapter.companies[k].get("rot", 0)), int(adapter.companies[k].get("density", 0)), adapter.companies[k].side)

static func is_siege_engine(c) -> bool:
	return c.kind in ["catapult", "cannon"]

func is_structure_target(target: int) -> bool:
	return target >= STRUCTURE_TARGET_BASE

func target_for_structure(sid: int) -> int:
	return STRUCTURE_TARGET_BASE + sid

func structure(sid: int) -> Dictionary:
	return structures[sid] if sid >= 0 and sid < structures.size() else {}

func from_target(target: int) -> Dictionary:
	return structure(target - STRUCTURE_TARGET_BASE) if is_structure_target(target) else {}

func site_structure_id(side: int, index: int) -> int:
	if side not in [0, 1] or index < 0 or index >= site_ids[side].size():
		return -1
	return int(site_ids[side][index])

func locked_structure(k: int) -> int:
	if not _manual.has(k):
		return -1
	var s := structure(int(_manual[k]))
	return int(s.id) if not s.is_empty() and s.alive else -1

func set_manual_lock(k: int, sid: int) -> void:
	if sid >= 0 and not structure(sid).is_empty():
		_manual[k] = sid
	else:
		_manual.erase(k)

func clear_structure_lock(k: int) -> void:
	_manual.erase(k)

func damage_structure(sid: int, amount: float, attacker_side: int, sim) -> void:
	var s := structure(sid)
	if s.is_empty() or not s.alive or s.side == attacker_side or amount <= 0.0:
		return
	s.hp = maxf(0.0, float(s.hp) - amount)
	sim._last_progress = sim.tick
	if float(s.hp) > 0.0:
		return
	s.alive = false
	siege.remove_site(sid)
	structure_fx.append({"pos": s.pos, "tick": sim.tick})
	for k in _manual.keys():
		if int(_manual[k]) == sid:
			_manual.erase(k)
	match s.key:
		"holy_see":
			for m in sim.men:
				if int(m.unit >= sim.split) == int(s.side):
					shields[m.id] = 0.0
		"jade":
			for k in sim.team_count:
				if int(k >= sim.split) == int(s.side):
					sim.army[k].concealed = false

func splash_structures(goal: Vector2, radius: float, power: float, attacker_side: int, sim) -> void:
	if radius <= 0.0:
		return
	for s in structures:
		if not s.alive or s.side == attacker_side:
			continue
		var near: Vector2 = goal.clamp(s.rect.position, s.rect.end)
		var d_squared := goal.distance_squared_to(near)
		if d_squared < radius * radius:
			damage_structure(int(s.id), power * (1.0 - 0.65 * sqrt(d_squared) / radius), attacker_side, sim)

func segment_structure(side: int, a: Vector2, b: Vector2, skip: Array[int]) -> int:
	var found := -1
	var best := INF
	for s in structures:
		if not s.alive or s.side == side or int(s.id) in skip:
			continue
		if _segment_rect(a, b, s.rect.grow(3.0)):
			var d: float = a.distance_squared_to(s.pos)
			if d < best:
				best = d
				found = int(s.id)
	return found

static func _segment_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var start := a.x if axis == 0 else a.y
		var step := d.x if axis == 0 else d.y
		var lo := rect.position.x if axis == 0 else rect.position.y
		var hi := rect.end.x if axis == 0 else rect.end.y
		if absf(step) < 0.00001:
			if start < lo or start > hi:
				return false
		else:
			var ta := (lo - start) / step
			var tb := (hi - start) / step
			t0 = maxf(t0, minf(ta, tb))
			t1 = minf(t1, maxf(ta, tb))
			if t0 > t1:
				return false
	return true

func inside(side: int, pos: Vector2) -> bool:
	for s in structures:
		if s.side != side or not s.alive:
			continue
		# Include both edges so a center on the border behaves identically after mirroring.
		if (s.rect as Rect2).grow(0.001).has_point(pos):
			return true
	return false

func _near_site(side: int, pos: Vector2) -> bool:
	for s in structures:
		if s.side == side and s.alive and pos.distance_squared_to(s.pos) <= AURA_SQUARED:
			return true
	return false

func wall_active(k: int, tick: int) -> bool:
	return k < _wall_until.size() and tick < _wall_until[k]

func oath_active(k: int, tick: int) -> bool:
	return k < _oath_until.size() and tick < _oath_until[k]

func _refresh_wall(sim, k: int, side: int) -> void:
	var c = sim.army[k]
	var touching := false
	if wonders[side] == "zhendan" and c.alive > 0:
		for m in c.men:
			if m.hp > 0 and inside(side, m.pos):
				touching = true
				break
	if not touching:
		_wall_inside[k] = 0
		return
	if _wall_inside[k] == 0:
		sim.record_event(k, "铁壁行军")
	_wall_inside[k] = 1
	_wall_until[k] = sim.tick + WALL_SECONDS * sim.hz

func before_move(sim) -> void:
	if siege.has_barriers:
		siege.steer(sim)
	for k in sim.team_count:
		var c = sim.army[k]
		var side := int(k >= sim.split)
		_refresh_wall(sim, k, side)
		var scale := 1.0
		if wall_active(k, sim.tick):
			scale *= WALL_SPEED_SCALE
		if tactics[side] == "khanate" and c.skirmish and c.evade_ticks > 0:
			scale *= KHANATE_EVADE_SPEED_SCALE
		if oath_active(k, sim.tick):
			scale *= OATH_SPEED_SCALE
		if scale == 1.0:
			continue
		_speeds[k] = c.speed
		c.speed *= scale
	_bombard(sim)

# Siege engines share their ordinary reload timer with structure attacks. An
# explicit building lock wins; idle siege engines otherwise shell nearby sites.
func _bombard(sim) -> void:
	for k in sim.team_count:
		var c = sim.army[k]
		if not is_siege_engine(c) or c.alive <= 0 or c.routed >= 0 or c.fallback or c.evade_ticks > 0 or c.safe_ticks > 0:
			continue
		var side := int(k >= sim.split)
		var manual: int = locked_structure(k)
		var auto: bool = manual < 0 and c.focus < 0 and c.orders.is_empty()
		if manual < 0 and not auto:
			continue
		for m in c.men:
			if m.hp <= 0 or sim.tick < m.cool:
				continue
			var target: Dictionary = {}
			if manual >= 0:
				var s := structure(manual)
				if not s.is_empty() and s.side != side and m.pos.distance_to(s.pos) <= c.reach:
					target = s
			else:
				var best := INF
				for s in structures:
					if not s.alive or s.side == side:
						continue
					var d: float = m.pos.distance_to(s.pos)
					if d <= c.reach and d < best:
						best = d
						target = s
			if not target.is_empty():
				sim.strike_structure(m, target, c, m.pos.distance_to(target.pos))

func after_move(sim) -> void:
	for k in _speeds:
		sim.army[k].speed = _speeds[k]
	_speeds.clear()

func after_step(sim) -> void:
	for k in _restored:
		sim.army[k].morale = 1.0
	_restored.clear()
	for k in sim.team_count:
		var c = sim.army[k]
		var side := int(k >= sim.split)
		if tactics[side] == "holy_see" and _rout_state[k] >= 0 and c.routed < 0 and c.alive > 0:
			_oath_until[k] = sim.tick + OATH_SECONDS * sim.hz
			sim.record_event(k, "守卫誓言")
		_rout_state[k] = c.routed
	if not _slow.is_empty() and sim.tick >= BLIZZARD_SECONDS * sim.hz:
		for k in _slow:
			sim.army[k].speed = _slow[k]
		_slow.clear()

func decoy(k: int) -> bool:
	return k in _mirages

func attack_scale(side: int, k: int, c, opening: bool, concealed := false) -> float:
	var factor := _fallback_scale[k] if c.fallback else 1.0
	match tactics[side]:
		"north_sea":
			if c.alive * 2 < c.total: factor *= 1.4
		"fusang":
			if opening and not c.ranged: factor *= 1.5
		"jade":
			if opening: factor *= 1.75 if concealed else 1.15
	return factor

# Run after every ordinary missile has resolved, before the shared battle
# model applies the pending damage. This includes trample and splash damage.
func oak_guarded(sim, man, side: int) -> bool:
	var k: int = _saints[side]
	if wonders[side] != "gaul" or k<0 or k==man.unit: return false
	var carrier = sim.army[k]
	return carrier.alive>0 and man.pos.distance_squared_to(carrier.center)<=AURA_SQUARED

func resolve(sim) -> void:
	siege.resolve(sim)
	_redirect_mirage_damage(sim)
	# Until expiry each decoy takes damage through the normal soldier path.
	for k in _mirages:
		if sim.tick < _mirage_expiry[k]:
			continue
		var c = sim.army[k]
		if c.alive == 0:
			continue
		for m in c.men:
			if m.hp > 0:
				sim.pending[m.id] = m.hp
	for k in sim.team_count:
		var scale := 1.0
		if wall_active(k, sim.tick):
			scale *= WALL_DAMAGE_SCALE
		if oath_active(k, sim.tick):
			scale *= OATH_DAMAGE_SCALE
		if scale == 1.0:
			continue
		for m in sim.army[k].men:
			sim.pending[m.id] *= scale
	for k in _protected:
		var c = sim.army[k]
		if c.routed >= 0:
			continue
		var side := int(k >= sim.split)
		for m in c.men:
			if sim.pending[m.id] <= 0:
				continue
			match wonders[side]:
				"gaul":
					if _saints[side] >= 0 and _saints[side] != k:
						var saint = sim.army[_saints[side]]
						if saint.alive > 0 and m.pos.distance_squared_to(saint.center) <= AURA_SQUARED:
							sim.pending[m.id] *= 0.85
				"holy_see":
					var absorbed := minf(shields[m.id], sim.pending[m.id])
					shields[m.id] -= absorbed
					sim.pending[m.id] -= absorbed
				_:
					if tactics[side] == "byzantium":
						sim.pending[m.id] *= 0.8
	if "pharaoh" in wonders and sim.tick > 0 and sim.tick <= 32 * sim.hz and sim.tick % (8 * sim.hz) == 0:
		for k in sim.team_count:
			var side := int(k >= sim.split)
			if wonders[side] != "pharaoh":
				continue
			var c = sim.army[k]
			for m in c.men:
				if m.hp > 0 and m.hp < c.max_hp and _near_site(side, m.pos):
					m.hp = minf(c.max_hp, m.hp + c.max_hp * 0.03)

# A low-tier decoy can absorb a share of incoming damage for nearby real friends.
# Each point spends real remaining decoy HP; one hit cannot be redirected twice.
func _redirect_mirage_damage(sim) -> void:
	if _mirage_cover.is_empty():
		return
	for victim in sim.men:
		if victim.hp <= 0 or victim.unit in _mirages or sim.pending[victim.id] <= 0.0:
			continue
		var victim_side: int = int(victim.unit >= sim.split)
		var guards := []
		var cover := 0.0
		for k in _mirage_cover:
			if int(k >= sim.split) != victim_side or sim.tick >= _mirage_expiry[k]:
				continue
			var company = sim.army[k]
			var profile: Dictionary = _mirage_cover[k]
			if company.alive == 0 or victim.pos.distance_squared_to(company.center) > profile.radius_squared:
				continue
			cover = maxf(cover, profile.fraction)
			for man in company.men:
				if man.hp > sim.pending[man.id]:
					guards.append(man)
		var remaining: float = sim.pending[victim.id] * cover
		for guard in guards:
			if remaining <= 0.0:
				break
			var amount: float = minf(remaining, guard.hp - sim.pending[guard.id])
			sim.redirect_pending(victim.id, guard.id, amount)
			remaining -= amount

func prevent_rout(sim, k: int, c) -> bool:
	var side := int(k >= sim.split)
	if c.alive == 0:
		if wonders[side] == "byzantium" and not _phoenix[side]:
			_revive(sim, side, k, c)
			return true
		return false
	if wonders[side] != "north_sea" or not _near_site(side, c.center):
		return false
	if not _raven.has(k):
		_raven[k] = true
		sim.record_event(k, "渡鸦战旗")
	_refresh_extent(c)
	return true

func _refresh_extent(c) -> void:
	c.slot_center = Vector2.ZERO
	c.extent = 0.0
	for m in c.men:
		if m.hp > 0:
			c.slot_center += m.slot
			c.extent = maxf(c.extent, m.pos.distance_to(c.center))
	c.slot_center /= c.alive

func _revive(sim, side: int, k: int, c) -> void:
	_phoenix[side] = true
	_restored.append(k)
	# The shared rout branch counts survivors after damage. For a standing
	# company the ordinary count has already run before prevent_rout.
	var was_routed: bool = c.routed >= 0
	c.routed = -1
	c.regrouping = false
	c.charge_through_ticks = 0
	c.charge_turn_ticks = 0
	c.charging = false
	c.braced = false
	c.alive = ceili(c.total * 0.5)
	if not was_routed: sim.counts[side] += c.alive
	c.morale_base = c.alive
	c.axis = Vector2.RIGHT if side == 0 else Vector2.LEFT
	c.orders.clear()
	c.focus = -1
	c.target = -1
	c.reached_enemy = -1
	c.fallback = false
	c.retreat_hold = false
	c.evade_ticks = 0
	c.safe_ticks = 0
	c.can_evade = true
	c.center = Vector2.ZERO
	for i in c.alive:
		var m = c.men[i]
		m.slot = _formation[k][i]
		m.pos = _origin[k] + m.slot * c.axis.x
		m.last_pos = m.pos
		m.hp = c.max_hp
		m.died = -100
		m.hit = -100
		m.aim = -1
		m.run_up = 0
		m.cool = sim.tick
		m.moving = false
		m.face = c.axis
		c.center += m.pos
	c.center /= c.alive
	_refresh_extent(c)
	phoenix_fx.append({"pos":c.center, "tick":sim.tick, "side":side})
	sim.record_event(k, "浴火金凤")

# Honor the original woods' detection radius and reveal timer. Keep this
# rectangle private to the owning side, including on a map without terrain.
func refresh_grove(sim) -> void:
	if "jade" not in wonders:
		return
	var hidden := false
	for k in sim.team_count:
		var side := int(k >= sim.split)
		if wonders[side] != "jade":
			continue
		var c = sim.army[k]
		if not sim.features:
			c.concealed = false
		if c.routed >= 0 or sim.tick < c.reveal_until or not inside(side, c.center):
			continue
		c.concealed = true
		for j in range(sim.split if side == 0 else 0, sim.team_count if side == 0 else sim.split):
			var enemy = sim.army[j]
			if enemy.routed < 0 and c.center.distance_to(enemy.center) <= Field.SIGHT + c.extent + enemy.extent:
				c.concealed = false
				break
		hidden = hidden or c.concealed
	if hidden:
		for c in sim.army:
			if c.focus >= 0 and sim.army[c.focus].concealed:
				c.focus = -1
			for i in range(c.orders.size() - 1, -1, -1):
				var j: int = c.orders[i].target
				if j >= 0 and sim.army[j].concealed:
					c.orders.remove_at(i)
			for m in c.men:
				if m.aim >= 0 and sim.army[sim.men[m.aim].unit].concealed:
					m.aim = -1

func fingerprint() -> int:
	return [factions, wonders, tactics, zones, _phoenix, shields, shots,
		_wall_until, _wall_inside, _oath_until, _rout_state, structures, _manual].hash()
