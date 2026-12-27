extends "res://src/battle.gd"

const Timeline = preload("res://src/battle_timeline.gd")
var timeline: Timeline
const PolicyCombat = preload("res://src/policy_combat.gd")
var policy: PolicyCombat
var passive_rally_sides := [false, false]

# Only a lack of progress can end a live standoff. Slow advances, orders and
# regrouping all need to work even before either side lands its first hit.
const SEEK_SECONDS = 90
const STALEMATE_SECONDS = SEEK_SECONDS + 60
const STALEMATE = "长期未接战"
# Realm battles end a hopeless mop-up: once a side outnumbers the enemy 30:1,
# a 30-second countdown awards the battle unless the ratio falls back.
const OVERRUN_RATIO = 30
const OVERRUN_SECONDS = 30
var _last_progress := 0
var _best_gap := {}
var _seeking := false
var _overrun_enabled := false
var _overrun_since := -1
var _overrun_side := -1
var _skirmish_movement: Dictionary
var _behavior_profiles: Dictionary
var _skill_rules: Dictionary
var _prior_axes := PackedVector2Array()

func _init(adapter, plan: Dictionary):
	super(adapter, plan)
	preload("res://src/unit_behavior.gd").bind_army(adapter, army)
	_skirmish_movement = adapter.campaign.cfg.skirmish_movement
	_behavior_profiles = adapter.campaign.cfg.behavior_profiles
	_skill_rules = adapter.campaign.cfg.skill_rules
	timeline = Timeline.new(self)
	scripted_rout_target = int(adapter.campaign.get_meta("tutorial_rout_target", -1))
	for k in team_count:
		review_stats.append({"shots":0, "precontact_shots":0, "damage_dealt":0.0, "damage_taken":0.0,
			"overkill":0.0, "blocked_damage":0.0, "armor_blocked":0.0, "ranged_evaded":0, "brace_damage":0.0, "splash_hits":0})
	if adapter.campaign.get("policies_enabled"):
		policy = PolicyCombat.new(self, adapter)
	if adapter.campaign.passives_active():
		for side in 2:
			passive_rally_sides[side] = adapter.campaign.faction_id(side) == "holy_see"
	_overrun_enabled = adapter.campaign.get("realm") != null
	stat_dealt.resize(team_count)
	stat_taken.resize(team_count)
	stat_kills.resize(team_count)
	stat_ff.resize(team_count)
	_pairs.resize(team_count * team_count)
	_incoming_by.resize((team_count + 1) * men.size())
	_dirty_flag.resize(men.size())

# The sandbox keeps its original attacks. Campaign projectiles travel to world
# coordinates and never track the soldier that was targeted at release.
class Shot:
	var source:int
	var unit:int
	var origin:Vector2
	var goal:Vector2
	var power:float
	var launch:int
	var arrival:int
	var straight:bool
	var impacted := false
	var structure_hits: Array[int] = []

	func progress(at:int) -> float:
		return clampf(float(at-launch)/(arrival-launch),0,1)

const RUN_UP = 95.0
const CHARGE_FORWARD_DOT = 0.45
# Match the existing per-step formation turn in Battle._orders.
const AXIS_TURN = 0.06
const DANGER = 100.0
const CLEAR_DISTANCE = 135.0
const EVADE_SECONDS = 4
const DEFENSE_ARC = 0.5
const FALLBACK_POWER = 10.0
const RANGED_RECOVERY_SECONDS = 5
# A high arc leaves time to clear the blast even at short range.
const STONE_ARC_SECONDS = 2.5
const STONE_SPEED = 250.0
const BLOCK_FRONT = 0.9
const BLOCK_SIDE = 0.3
const DIRECT_BLOCK = 0.25
const FRIENDLY_DAMAGE_SCALE := 0.5
const CANNON_IMPACT_RADIUS := 12.0
const MELEE_FRONT = 0.3
const MELEE_SIDE = 0.1
const COUNTER_MULTIPLIER = 3
const SHOCK_FRONT_MULTIPLIER = 2.0
const SHOCK_REAR_MULTIPLIER = 2.5
const CHARGE_THROUGH_SECONDS = 3.5
const CHARGE_TURN_SECONDS = 0.8
const CHARGE_TURN_RATE = 0.14
const RUN_UP_DECAY_SECONDS = 0.65
# 冲锋质量至少超过守方重量这一比例，才会撞开阵线并贯阵。
const CHARGE_BREAK_RATIO = 1.15
const CHARGE_SCATTER_SHIFT = 18.0
const CHARGE_SCATTER_FAN = 0.7
# Heavy melee hits and splash blasts push through the same damped shove velocity.
# Values are total world-unit displacement before slot spring recovery.
const HEAVY_HIT_STAGGER_HP_RATIO := 0.34
const MELEE_STAGGER_FALLBACK := 4.0
const MELEE_STAGGER_MAX := 8.0
const BLAST_SHOVE_BASE := 15.0
var friendly_hits := 0
# Last projectile warning tick per friendly recipient, for the battle captions.
const FRIENDLY_WARNING_COOLDOWN_SECONDS := 3
var friendly_hit_ticks := {}
var charges := 0
var charge_breaks := 0
var _pending_shoves := {}
var scripted_rout_target := -1
var counters := 0
var blocks := 0
var evasions := 0
var _musket_volley := {}
var review_stats: Array[Dictionary] = []

func queue_damage(attacker: int, target: Man, amount: float, counter_attack := false, friendly_scale := FRIENDLY_DAMAGE_SCALE) -> void:
	var reduction := minf(amount, army[target.unit].armor)
	review_stats[target.unit].armor_blocked += reduction
	amount = maxf(1.0, amount - reduction)
	# Scale friendly damage after armor and the normal one-point minimum.
	if (attacker < split) == (target.unit < split):
		amount *= friendly_scale
	_credit(target.id, attacker, amount)
	if counter_attack:
		var key := attacker * men.size() + target.id
		_counter_by[key] = _counter_by.get(key, 0.0) + amount

# Batteries only hit enemies. The extra source row belongs to the victim's opponent.
func queue_siege_damage(target: Man, amount: float) -> void:
	_credit(target.id, team_count, amount)

# Transient presentation inbox, never included in battle events or lockstep.
var projectile_fx: Array[Dictionary] = []

# Presentation-only telemetry. Never read by rules, summary() or lockstep hashes.
var stat_dealt := PackedFloat32Array()
var stat_taken := PackedFloat32Array()
var stat_kills := PackedInt32Array()
var stat_ff := PackedFloat32Array()
var stat_misc := PackedFloat32Array([0.0, 0.0])
var _pairs := PackedFloat32Array()
var stat_misc_kills := PackedInt32Array([0, 0])
var _counter_by := {}
var _incoming_by := PackedFloat32Array()
var _dirty_flag := PackedByteArray()
var _dirty_targets := PackedInt32Array()

func cue_projectile(kind: String, pos: Vector2, axis := Vector2.ZERO, radius := 0.0, source_unit := -1, policy_source := "") -> void:
	if projectile_fx.size() >= 192: return
	var event := {"kind":kind, "pos":pos, "axis":axis, "radius":radius, "tick":tick, "source_unit":source_unit}
	if not policy_source.is_empty(): event.policy_source = policy_source
	projectile_fx.append(event)

# Use living soldiers so gaps and moving formations affect the preview too.
func path_targets(k:int, a:Vector2, b:Vector2) -> Array[int]:
	var hits:Array[int] = []
	if army[k].ranged or a.is_equal_approx(b): return hits
	var reach = army[k].reach
	var start = split if k < split else 0
	var end = team_count if k < split else split
	for j in range(start,end):
		var enemy = army[j]
		if enemy.routed >= 0 or enemy.concealed: continue
		if Geometry2D.get_closest_point_to_segment(enemy.center,a,b).distance_to(enemy.center) > enemy.extent+reach: continue
		for m in enemy.men:
			if m.hp <= 0: continue
			if Geometry2D.get_closest_point_to_segment(m.pos,a,b).distance_squared_to(m.pos) <= reach*reach:
				hits.append(j)
				break
	hits.sort_custom(func(x,y): return a.distance_squared_to(army[x].center) < a.distance_squared_to(army[y].center))
	return hits

# Opening concealment ends permanently upon detection. Terrain may still
# conceal a revealed unit using its usual rules.
func refresh_stealth():
	if policy:
		policy.refresh_grove(self)
	for k in team_count:
		var c = army[k]
		if not c.stealth: continue
		var stealth: Dictionary = _skill_rules.stealth
		var spotted = tick >= roundi(stealth.seconds * hz) or c.first >= 0 or c.routed >= 0
		for j in range(split if k<split else 0,team_count if k<split else split):
			var enemy = army[j]
			if enemy.routed < 0 and c.center.distance_to(enemy.center) < stealth.detection_margin + c.extent + enemy.extent:
				spotted = true
				break
		if spotted:
			c.stealth = false
			if not features: c.concealed = false
		else:
			c.concealed = true

func step():
	if result != "": return
	super.step()
	timeline.finish_step(self)
	_clear_damage_scratch()
	for c in army:
		_refresh_ammo_state(c)
	if policy:
		policy.after_step(self)
	refresh_stealth()
	if result == "" and _overrun_enabled:
		_overrun_check()
	if result == "" and limit == 0 and tick % hz == 0:
		_check_progress()

func _overrun_check() -> void:
	var side := -1
	if counts[1] > 0 and counts[0] >= OVERRUN_RATIO * counts[1]: side = 0
	elif counts[0] > 0 and counts[1] >= OVERRUN_RATIO * counts[0]: side = 1
	if side < 0:
		_overrun_since = -1
		_overrun_side = -1
		return
	if _overrun_side != side or _overrun_since < 0:
		_overrun_side = side
		_overrun_since = tick
	if tick - _overrun_since >= OVERRUN_SECONDS * hz:
		winner = _overrun_side
		result = "兵力悬殊 · " + ("我方胜" if winner == 0 else "敌方胜")

func overrun_seconds_left() -> int:
	if _overrun_since < 0: return -1
	return maxi(0, OVERRUN_SECONDS - (tick - _overrun_since) / hz)

func _resolve() -> void:
	# Apply the breakthrough shove after every simultaneous strike and the two
	# separation passes, so no rider loses its charge bonus to an earlier hit.
	_apply_charge_shoves()
	super._resolve()
	if result != "":
		return
	var all_routed := [_all_routed(0, split), _all_routed(split, team_count)]
	if not all_routed[0] and not all_routed[1]:
		return
	if all_routed[0] != all_routed[1]:
		winner = 1 if all_routed[0] else 0
	else:
		winner = -1
	result = "我方胜" if winner == 0 else ("敌方胜" if winner == 1 else "平局")

# Alive companies keep a side in the fight until their own rout recovery completes.
func _all_routed(from: int, to: int) -> bool:
	for k in range(from, to):
		var c: Company = army[k]
		if c.alive > 0 and c.routed < 0:
			return false
	return true

func _check_progress() -> void:
	for m in men:
		if m.hit > tick - hz:
			_last_progress = tick
			_best_gap.clear()
			_seeking = false
			return
	# Compare each pursuit or waypoint with its closest approach so shuffling
	# against an obstacle cannot keep the simulation alive indefinitely.
	for k in team_count:
		var c := army[k]
		if c.routed >= 0:
			continue
		var key: Variant
		var goal: Vector2
		if not c.orders.is_empty():
			key = c.orders[0]
			goal = movement_goal(c)
		elif c.target >= 0:
			key = Vector2i(k, c.target)
			goal = movement_goal(c)
		elif c.searching:
			key = c.search_goal
			goal = c.search_goal
		else:
			continue
		var gap := c.center.distance_to(goal)
		var best: float = _best_gap.get(key, INF)
		if gap + 1.0 < best:
			_best_gap[key] = gap
			# Revealing a motionless enemy is not itself progress.
			if best < INF or not c.orders.is_empty():
				_last_progress = tick
	var idle := tick - _last_progress
	if idle >= SEEK_SECONDS * hz:
		_seeking = true
	if _seeking:
		# Two concealed armies can otherwise wait forever.
		for c in army:
			c.concealed = false
			c.reveal_until = tick + 2 * hz
	if idle >= STALEMATE_SECONDS * hz:
		result = STALEMATE

func stalemate_seconds_left() -> int:
	return STALEMATE_SECONDS - (tick - _last_progress) / hz

# A thrower's last attack order becomes a focus at throwing range. The
# marching branch only sees the nine local cells. Focus uses the full target
# formation and still resolves contact, ammunition and reload per soldier.
func _focus_in_throwing_range(c: Company) -> void:
	if c.orders.size() != 1 or c.orders[0].target < 0:
		return
	var target: int = c.orders[0].target
	var enemy: Company = army[target]
	if enemy.concealed or not targetable(enemy):
		return
	if c.center.distance_to(enemy.center) > c.reach + c.extent + enemy.extent:
		return
	for m in c.men:
		if m.hp <= 0 or m.ammo <= 0:
			continue
		for n in enemy.men:
			if n.hp > 0 and m.pos.distance_squared_to(n.pos) <= c.reach * c.reach:
				c.focus = target
				c.orders.pop_front()
				return

func _align_ground_charge(c:Company, enemy:Company, prior:Vector2) -> void:
	if enemy.can_brace:
		return
	var point: Vector2 = c.orders[0].point
	var path := point - c.center
	var contact := enemy.center - c.center
	var forward := path.normalized()
	if contact.dot(path) >= path.length_squared() or contact.normalized().dot(forward) < 0.94:
		return
	if features:
		var margin := clampf(c.extent + 14,18,90)
		if not features.bend(c.center,point,margin).is_equal_approx(point) or not features.bend(c.center,enemy.center,margin).is_equal_approx(enemy.center):
			return
	# Replace this step's turn, never add a second rotation.
	c.axis = prior.rotated(clampf(prior.angle_to(contact),-AXIS_TURN,AXIS_TURN)).normalized()
	# Trample depends on the actual track. Only follow a straight, centered
	# approach when there is still room to finish the pass before the waypoint.
	if not c.trample or absf(contact.cross(forward)) > ARRIVAL or absf(forward.angle_to(contact)) <= AXIS_TURN:
		return
	var pass_length := contact.length() + c.speed * CHARGE_THROUGH_SECONDS
	if path.length() <= pass_length or not c.axis.is_equal_approx(contact.normalized()):
		return
	var exit := c.center + c.axis * pass_length
	if not features or features.bend(c.center,exit,clampf(c.extent + 14,18,90)).is_equal_approx(exit):
		c.advance_dir = c.axis

# Only campaign orders can opt into a defensive lock. Keep it across
# the transition from an attack order to persistent focus.
var _guard_targets := {}

func set_guard(c, target: int):
	if target < 0: _guard_targets.erase(c)
	else: _guard_targets[c] = target

func guard_target(c) -> int:
	var target: int = _guard_targets.get(c, -1)
	if target < 0 or c.routed >= 0 or army[target].alive <= 0: return -1
	if c.orders.is_empty(): return target if c.focus == target else -1
	return target if c.orders.size() == 1 and c.orders[0].target == target else -1

func _guard_rider(c):
	var target := guard_target(c)
	if target < 0:
		_guard_targets.erase(c)
		return
	var rider = army[target]
	if c.target != target or rider.concealed or rider.routed >= 0: return
	# Match Battle._orders range and facing. Check the named rider, not
	# the nearest rider or a path bend around an obstacle.
	var delta: Vector2 = rider.center - c.center
	c.braced = delta.length_squared() < 125.0 * 125.0 and c.axis.dot(delta.normalized()) >= 0.94

# Resolve the final kind after temporary formations have been transformed.
func behavior_of(c: Company) -> String:
	return _behavior_profiles[c.kind].behavior

# Navigation memory belongs to one waypoint, never to the next command.
var _skirmish_routes := {}

func skirmish_route_state(c: Company) -> Array:
	var route: Dictionary = _skirmish_routes.get(c, {})
	if route.is_empty() or c.orders.is_empty() or route.order != c.orders[0]: return []
	# The order object is local to each peer. Only hash its numeric progress.
	return [route.side, route.best, route.since, route.anchor, route.moved, route.occupied]

func _orders():
	if _prior_axes.size() != team_count: _prior_axes.resize(team_count)
	for k in team_count:
		_prior_axes[k] = army[k].axis
		if army[k].skirmish:
			_track_skirmish_route(k, army[k])
	super._orders()
	for k in team_count:
		var c = army[k]
		if _guard_targets.has(c): _guard_rider(c)
		if c.routed >= 0: continue
		var behavior := behavior_of(c)
		if behavior == "thrower":
			_focus_in_throwing_range(c)
		# Retire every checked sighting, including co-located contacts. The
		# shared selector compares squared distance strictly below INF and
		# replaces this sentinel on the next visible observation.
		if c.target < 0 and c.orders.is_empty() and not c.regrouping and c.focus < 0:
			for j in range(split if k < split else 0, team_count if k < split else split):
				if army[j].concealed and c.center.distance_squared_to(c.last_known[j]) <= 18.0 * 18.0:
					c.last_known[j] = Vector2.INF
		var passing: bool = c.charge_through_ticks > 0 or c.charge_turn_ticks > 0
		if c.charge_through_ticks > 0:
			c.charge_through_ticks -= 1
			if c.charge_through_ticks == 0:
				c.charge_turn_ticks = roundi(CHARGE_TURN_SECONDS * hz)
				c.charge_turn_dir = c.charge_through_dir
		elif c.charge_turn_ticks > 0:
			if c.advance_dir.length_squared() > 0.0001 and c.charge_turn_dir.length_squared() > 0.0001:
				var turn = clampf(c.charge_turn_dir.angle_to(c.advance_dir), -CHARGE_TURN_RATE, CHARGE_TURN_RATE)
				c.advance_dir = c.charge_turn_dir.rotated(turn).normalized()
				c.charge_turn_dir = c.advance_dir
				c.axis = c.advance_dir
			c.charge_turn_ticks -= 1
		var path_enemy := -1
		if not c.ranged and not c.orders.is_empty() and c.orders[0].target < 0:
			var hits = path_targets(k,c.center,c.orders[0].point)
			if not hits.is_empty():
				path_enemy = hits[0]
				c.target = path_enemy
		if c.ranged: _threat(k,c)
		c.charging = false
		for m in c.men:
			if m.hp <= 0: continue
			# Take the same snapshot for both sides before anyone turns or hits.
			m.facing_at_start = m.face
			m.velocity = (m.pos-m.last_pos)*hz
			if behavior == "rider":
				if c.charge_through_ticks > 0:
					m.run_up = RUN_UP
				elif c.charge_turn_ticks > 0:
					m.run_up = maxf(0.0, m.run_up - RUN_UP / (CHARGE_TURN_SECONDS * hz))
				else:
					var step = m.pos-m.last_pos
					if m.moving and m.shove.length_squared() < SHOVE_STOP * SHOVE_STOP and step.dot(m.face) > c.speed/hz*0.35:
						m.run_up = minf(RUN_UP,m.run_up+minf(step.length(),c.speed/hz))
					else:
						m.run_up = maxf(0.0, m.run_up - RUN_UP / (RUN_UP_DECAY_SECONDS * hz))
					if m.run_up >= RUN_UP: c.charging = true
			if c.trample and m.moving:
				_try_trample(m, c)
			m.last_pos = m.pos
		if c.charging and not passing and path_enemy >= 0:
			_align_ground_charge(c, army[path_enemy], _prior_axes[k])
		if (c.charge_through_ticks > 0 or c.charge_turn_ticks > 0) and c.alive > 0:
			# Keep the breakthrough mass and dust cues alive while riders pass through and turn.
			c.charging = true

func ranged_recovery_progress(c:Company) -> float:
	return float(c.safe_ticks)/(RANGED_RECOVERY_SECONDS*hz)

func _refresh_ammo_state(c: Company) -> void:
	if c.ammo_max <= 0 or c.out_of_ammo: return
	for m in c.men:
		if m.hp > 0 and m.ammo > 0: return
	# Reserve ammo spent: keep shooting at half damage and half fire rate.
	c.out_of_ammo = true

func will_drop_move(k: int) -> bool:
	var c: Company = army[k]
	if not c.ranged or c.skirmish or c.fallback:
		return false
	# The first danger tick clears waypoints even when it goes straight to melee.
	return c.evade_ticks > 0 or _scan_threat(k, c).nearby

# Read-only so input checks and the simulation agree without advancing escape timers.
func _scan_threat(k: int, c: Company) -> Dictionary:
	var nearby = false
	var pursuit = false
	var away = Vector2.ZERO
	var steering := c.skirmish and not c.orders.is_empty()
	var radius: float = _skirmish_movement.avoid_distance if steering else (CLEAR_DISTANCE if c.skirmish and c.evade_ticks > 0 else DANGER)
	var limit := maxf(radius, CLEAR_DISTANCE)
	var closest := INF
	var ranged_blocker := false
	var obstacle := Vector2.ZERO
	var threats: Array[Vector2] = []
	var point: Vector2 = c.orders[0].point if steering else Vector2.ZERO
	var free_finish := steering and c.center.distance_to(point) <= limit - c.extent - 18.0
	var point_gap := INF
	var finish := c.center.move_toward(point, maxf(0, c.center.distance_to(point) - ARRIVAL + 1.0)) if steering else Vector2.ZERO
	var clearance := c.extent + 18.0
	var start = split if k < split else 0
	var end = team_count if k < split else split
	for j in range(start,end):
		var other = army[j]
		if other.concealed or other.routed >= 0 or other.center.distance_to(c.center) > limit+other.extent: continue
		var steer_radius := limit if other.ranged and not other.skirmish else radius
		var local_best := INF
		var nearest := Vector2.ZERO
		for n in other.men:
			if n.hp <= 0: continue
			var d = n.pos.distance_squared_to(c.center)
			if c.skirmish and d < local_best:
				local_best = d
				nearest = n.pos - c.center
			if steering:
				point_gap = minf(point_gap, n.pos.distance_squared_to(point))
			if free_finish and Geometry2D.get_closest_point_to_segment(n.pos, c.center, finish).distance_squared_to(n.pos) < clearance * clearance:
				free_finish = false
			if d < CLEAR_DISTANCE*CLEAR_DISTANCE: pursuit = true
			if steering and d < closest and d <= steer_radius * steer_radius:
				closest = d
				ranged_blocker = other.ranged and not other.skirmish
				obstacle = n.pos - c.center
			if d > radius*radius: continue
			nearby = true
			away += (c.center-n.pos)*other.points
		if c.skirmish and local_best <= limit * limit:
			threats.append(nearest)
	return {"nearby": nearby, "pursuit": pursuit, "away": away, "obstacle": obstacle,
		"point_gap_sq":point_gap, "threats": threats, "free_finish": free_finish, "ranged_blocker":ranged_blocker}

func _track_skirmish_route(k: int, c: Company) -> void:
	if c.routed >= 0 or c.orders.is_empty():
		_skirmish_routes.erase(c)
		return
	var order = c.orders[0]
	var distance := c.center.distance_to(order.point)
	var route: Dictionary = _skirmish_routes.get(c, {})
	if route.is_empty() or route.order != order:
		_skirmish_routes[c] = {"order":order, "side":0, "best":distance, "since":tick, "anchor":c.center, "moved":tick, "occupied":0}
		return
	if distance < route.best - ARRIVAL:
		route.best = distance
		route.since = tick
	if c.center.distance_to(route.anchor) > ARRIVAL:
		route.anchor = c.center
		route.moved = tick
	# A moving opponent can lead a long detour. Check physical stall
	# independently from a full circuit without progress toward the goal.
	# A blocked point is not an arrival. Resume the next paid order, or
	# normal auto-fire, without consuming a command point or changing focus.
	if route.occupied >= 2 * hz or tick - route.moved >= 2 * hz or (tick - route.since) * c.speed / hz > TAU * _skirmish_movement.avoid_distance:
		c.orders.pop_front()
		record_event(k, "绕行受阻")
		_skirmish_routes.erase(c)
		if not c.orders.is_empty(): _track_skirmish_route(k, c)

func _route_score(c: Company, heading: Vector2, threats: Array[Vector2]) -> float:
	var look := c.speed
	var end := c.center + heading * look
	var clearance := minf(c.extent, 32.0) + 5.0
	var inner := bounds.grow(-clearance)
	if not inner.has_point(end) and end.distance_to(end.clamp(inner.position, inner.end)) > c.center.distance_to(c.center.clamp(inner.position, inner.end)):
		return -10000.0
	if features:
		# bend() allows a destination in the formation margin. A detour is
		# only a probe, so keep the full clearance even at its far end.
		var start_local: Vector2 = c.center - features.origin_offset
		var end_local: Vector2 = end - features.origin_offset
		for wall: Rect2 in features.WALLS:
			var pad := wall.grow(clearance)
			if pad.has_point(start_local):
				var nearest := start_local.clamp(wall.position, wall.end)
				if (start_local - nearest).dot(heading) < 0.0: return -10000.0
			elif features._hit(pad, start_local, end_local) != null:
				return -10000.0
	var score := 0.0
	for offset in threats:
		var distance := offset.length()
		var after := offset.distance_to(heading * look)
		score -= maxf(0.0, minf(distance, _skirmish_movement.avoid_distance) - after)
	return score

# Keep the original waypoint and normal reload timer. Deep inside the
# avoidance radius, open the gap even when a pursuer is on the flank.
func _steer_skirmish(c: Company, scan: Dictionary) -> void:
	var route: Dictionary = _skirmish_routes[c]
	var obstacle: Vector2 = scan.obstacle
	var close := c.center.distance_to(c.orders[0].point) < c.extent + 32.0
	var covered: bool = scan.point_gap_sq < pow(c.extent + 5.0, 2) and c.center.distance_to(c.orders[0].point) <= DANGER
	var blocked: bool = covered or (close and scan.point_gap_sq < pow(c.extent + 18.0, 2))
	route.occupied = route.occupied + 1 if blocked and not scan.free_finish else 0
	if scan.free_finish: return
	# Keep tracking a lone pursuer in the outer scan band after a turn.
	# Otherwise a single step beyond the radius snaps us back into its path.
	if obstacle.is_zero_approx() and route.side != 0 and scan.threats.size() == 1:
		obstacle = scan.threats[0]
	if obstacle.is_zero_approx(): return
	if route.occupied > 0 and scan.ranged_blocker and scan.threats.size() == 1 and obstacle.length() > c.extent + 20.0:
		# Keep firing while the blocker retreats. Leave a gap to break contact.
		c.advance_dir = Vector2.ZERO
		return
	# A retreating foot archer uses the same danger radius. Following that
	# moving radius exactly makes both formations oscillate in lockstep.
	var inward := obstacle.normalized()
	var closing := inward.dot(c.advance_dir)
	var pressure := clampf(2.0 - 2.5 * obstacle.length() / _skirmish_movement.avoid_distance, 0.0, 1.0)
	var bias: float = _skirmish_movement.outward_bias * maxf(closing, pressure)
	var circling: bool = scan.ranged_blocker and scan.threats.size() == 1
	if circling:
		var ahead: float = (c.orders[0].point - c.center - obstacle).dot(inward)
		var stand_off := lerpf(c.extent + 30.0, DANGER + 5.0, clampf((ahead + 40.0) / 60.0, 0.0, 1.0))
		bias = clampf((stand_off - obstacle.length()) / c.speed, -1.0, 1.0)
	elif scan.threats.size() == 1 and obstacle.length() > _skirmish_movement.avoid_distance:
		# Only ease out of the turn beyond the original safety radius.
		# Measure excess clearance in seconds of travel, preserving the
		# existing response to a fast pursuer inside the radius.
		bias = maxf(-1.0, bias - (obstacle.length() - _skirmish_movement.avoid_distance) / c.speed)
	if closing <= -bias / sqrt(1.0 + bias * bias):
		if scan.threats.size() <= 1 or _route_score(c, c.advance_dir, scan.threats) >= -1.0: return
		# Retreating from the closest soldier can run straight at a second company.
		bias = maxf(0.0, bias)
	var tangent := inward.orthogonal()
	if route.side == 0:
		route.side = -1 if tangent.dot(c.advance_dir) < 0.0 else 1
	tangent *= route.side
	var heading := (tangent - inward * bias).normalized()
	var obstacles: Array[Vector2] = []
	if not circling and obstacle.length() <= _skirmish_movement.avoid_distance: obstacles = scan.threats
	var score := _route_score(c, heading, obstacles)
	if not circling and tangent.dot(c.advance_dir) < -0.25:
		# The nearest company may have changed. Keep the chosen side only
		# while it still leads around the threat, not back into the previous arc.
		var alt := (-tangent - inward * bias).normalized()
		var alt_score := _route_score(c, alt, obstacles)
		if alt_score >= score and alt_score >= -1.0:
			route.side *= -1
			heading = alt
			score = alt_score
	if score < -1.0:
		for option in [(-tangent - inward * bias).normalized(), -inward, scan.away.normalized(), tangent, -tangent]:
			if option.is_zero_approx(): continue
			var value := _route_score(c, option, obstacles)
			if value > score + 1.0:
				score = value
				heading = option
		if heading.dot(tangent) < -0.5: route.side *= -1
	c.advance_dir = heading if score > -10000.0 else Vector2.ZERO

func _threat(k: int, c: Company) -> void:
	var scan := _scan_threat(k, c)
	var nearby: bool = scan.nearby
	var pursuit: bool = scan.pursuit
	var away: Vector2 = scan.away
	if c.skirmish:
		if not c.orders.is_empty():
			_steer_skirmish(c, scan)
			c.evade_ticks = 0
			return
		if not nearby:
			c.evade_ticks = 0
			return
		if c.evade_ticks == 0: record_event(k,"撤射")
		c.escape_dir = away.normalized() if away.length_squared() > 0.01 else -c.axis
		var score := _route_score(c, c.escape_dir, scan.threats)
		if score < -1.0:
			var side := c.escape_dir.orthogonal()
			for option in [side, -side, (c.escape_dir + side).normalized(), (c.escape_dir - side).normalized()]:
				var value := _route_score(c, option, scan.threats)
				if value > score + 1.0:
					c.escape_dir = option
					score = value
		c.evade_ticks += 1
		return

	# Count safe time from separation, even if the escape is still in progress.
	if not nearby:
		if not pursuit: c.can_evade = true
		if not c.fallback and c.evade_ticks == 0 and c.safe_ticks == 0: return
		if c.evade_ticks > 0:
			c.evade_ticks = c.evade_ticks+1 if c.evade_ticks < EVADE_SECONDS*hz else 0
		c.safe_ticks += 1
		if c.safe_ticks >= RANGED_RECOVERY_SECONDS*hz:
			c.safe_ticks = 0
			c.evade_ticks = 0
			c.fallback = false
			c.retreat_hold = false
			record_event(k,"恢复远程")
		return

	c.safe_ticks = 0
	if c.fallback: return
	if c.evade_ticks == 0: c.orders.clear()
	# An uninterrupted pursuit gets only one escape attempt.
	if c.evade_ticks >= EVADE_SECONDS*hz or (c.evade_ticks == 0 and not c.can_evade):
		c.fallback = true
		c.retreat_hold = false
		c.evade_ticks = 0
		c.can_evade = false
		record_event(k,"转为近战")
		return
	if c.evade_ticks == 0: record_event(k,"撤离")
	c.can_evade = false
	if away.length_squared() > 0.01: c.escape_dir = away.normalized()
	elif c.evade_ticks == 0: c.escape_dir = -c.axis
	c.evade_ticks += 1

func _charge_through_direction(m:Man, c:Company, n:Man) -> Vector2:
	var direction: Vector2 = c.advance_dir
	if direction.length_squared() < 0.0001:
		direction = c.axis
	if direction.length_squared() < 0.0001:
		direction = m.facing_at_start
	if direction.length_squared() < 0.0001:
		direction = m.pos.direction_to(n.pos)
	return direction.normalized()

# A successful breakthrough does not just nudge its one target. Every nearby
# defender lighter than the charging mass is thrown outward in a fan; heavier
# formations resist because their share of the same impulse is below the cutoff.
func _queue_charge_shove(source_unit:int, c:Company, direction:Vector2, charge_mass:float) -> void:
	var contact: Vector2 = c.center + direction * minf(c.extent * 0.5, 18.0)
	var side := Vector2(-direction.y, direction.x)
	var attacker_left: bool = source_unit < split
	for other_index in army.size():
		var other: Company = army[other_index]
		if other.alive <= 0 or other.routed >= 0 or other.concealed:
			continue
		if (other_index < split) == attacker_left:
			continue
		var ratio: float = charge_mass / maxf(other.weight, 0.1)
		if ratio <= CHARGE_BREAK_RATIO:
			continue
		var thrust: float = sqrt(clampf((ratio - CHARGE_BREAK_RATIO) / 1.2, 0.0, 1.0))
		var reach: float = maxf(48.0, other.extent + 20.0)
		for man in other.men:
			if man.hp <= 0:
				continue
			var delta: Vector2 = man.pos - contact
			var dist: float = delta.length()
			if dist > reach:
				continue
			var falloff: float = maxf(0.22, 1.0 - dist / reach)
			var fan: float = clampf(delta.dot(side) / maxf(reach * 0.46, 1.0), -1.5, 1.5)
			var jitter: float = sin(float(man.id) * 12.9898 + float(tick) * 0.37)
			var push: Vector2 = direction * (CHARGE_SCATTER_SHIFT * thrust * falloff)
			push += side * (CHARGE_SCATTER_SHIFT * thrust * falloff * (CHARGE_SCATTER_FAN * fan + 0.24 * jitter))
			_pending_shoves[man.id] = _pending_shoves.get(man.id, Vector2.ZERO) + push

# Turn this tick's desired total shove into an initial velocity. Each following
# simulation tick advances by one small step in battle.gd; nothing teleports.
func _apply_charge_shoves() -> void:
	for man in live:
		if not _pending_shoves.has(man.id):
			continue
		man.shove += _pending_shoves[man.id] * hz * (1.0 - SHOVE_DECAY)
		man.shove_warmup = SHOVE_RAMP.size()
	_pending_shoves.clear()

func _try_trample(m: Man, c: Company) -> void:
	var rule: Dictionary = _skill_rules.trample
	if m.velocity.length() <= c.speed * rule.speed_fraction: return
	_melee_area(m.unit, m.pos, rule.radius, c.power * rule.fraction, null, maxi(1, roundi(rule.cooldown_seconds * hz)))

# Trample runs before _index(), when live still describes the last step.
# Resolve both area skills against current protection and health in ID order.
func _melee_area(source: int, center: Vector2, radius: float, amount: float, primary: Man, trample_ticks := 0) -> void:
	var radius_sq := radius * radius
	for j in range(split if source < split else 0, team_count if source < split else split):
		var enemy: Company = army[j]
		if not targetable(enemy): continue
		for other in enemy.men:
			if other == primary or other.hp <= 0 or other.pos.distance_squared_to(center) > radius_sq: continue
			if trample_ticks > 0:
				if other.trampled_at >= 0 and tick - other.trampled_at < trample_ticks: continue
				other.trampled_at = tick
			queue_damage(source, other, amount)

func _melee_skill_damage(m: Man, c: Company, first_hit: bool, amount: float) -> float:
	if c.iaido and first_hit: amount *= _skill_rules.iaido.multiplier
	if c.fury and m.hp <= c.max_hp * _skill_rules.fury.health_fraction:
		amount *= _skill_rules.fury.multiplier
	return amount

# Unit and structure attacks consume the same reload, reveal and burst state.
# Do not spend any of these until range and obstruction checks succeed.
func _commit_attack(m: Man, c: Company, distance: float, behavior: String, low_ammo: bool) -> void:
	if c.first < 0:
		c.first = tick
		c.first_dist = distance
		record_event(m.unit,"首攻")
	# A catapult can defend itself while reloading without resetting its next shot.
	if c.fallback: m.melee_cool = tick+roundi(1.2*hz)+rng.randi_range(-2,2)
	elif behavior == "musket":
		_musket_volley[m.unit] = tick
	else:
		if m.burst_left==0: m.burst_left = c.burst
		m.burst_left -= 1
		var cd: int = 4 if m.burst_left>0 else c.interval+rng.randi_range(-2,2)
		m.cool = tick + (cd * 2 if low_ammo else cd)
	if features: c.reveal_until = tick+features.REVEAL*hz
	elif policy and policy.wonders[int(m.unit >= split)] == "jade":
		c.reveal_until = tick + policy.Field.REVEAL * hz
	m.swing = tick

func _fire_volley(m: Man, target: Man, c: Company, amount: float, distance: float) -> void:
	for i in c.volley:
		_launch(m, target, c, amount, distance, i)
	if m.ammo > 0: m.ammo -= 1
	_refresh_ammo_state(c)

func _strike(m:Man,n:Man,c:Company,distance:float):
	if policy and policy.decoy(m.unit):
		return
	var behavior := behavior_of(c)
	var melee_weak: bool = c.fallback
	var low_ammo: bool = c.ranged and c.ammo_max > 0 and m.ammo == 0
	# Decide before checking lanes. A thrower in contact cannot swap to a distant target.
	var throwing := behavior == "thrower" and m.ammo > 0 and distance > 14.0
	if behavior == "thrower" and not throwing and distance > 14.0:
		return
	var projectile := throwing or (c.ranged and not melee_weak)
	# Crossbows wait for a clear lane. Muskets and artillery commit to the shot.
	if projectile and c.straight and behavior not in ["musket", "cannon"] and c.pierce == 0:
		var first = _intercept(m.pos,n.pos,m.id)
		if first >= 0 and (men[first].unit < split) == (m.unit < split):
			# Try a different lane in the target formation before holding fire.
			var line = army[n.unit].men
			var found = false
			var start: int = m.id + tick
			var lane_step := 7
			# With seven survivors both the sample stride and the retry delay
			# alias to zero. Rotate three consecutive lanes per retry instead.
			if line.size() % lane_step == 0:
				start += 3 * floori(float(tick) / lane_step)
				lane_step = 1
			for i in 3:
				var alt = line[(start + i * lane_step) % line.size()]
				if alt.hp <= 0 or alt == n or m.pos.distance_to(alt.pos) > c.reach: continue
				if throwing and m.pos.distance_to(alt.pos) <= 14.0: continue
				var body = _intercept(m.pos,alt.pos,m.id)
				if body < 0 or (men[body].unit < split) == (m.unit < split): continue
				n = alt
				distance = m.pos.distance_to(n.pos)
				m.face = m.pos.direction_to(n.pos)
				found = true
				break
			if not found:
				m.cool = tick+7
				return
	var first_hit := m.swing < 0
	_commit_attack(m, c, distance, behavior, low_ammo)
	# Record the pose before the last projectile consumes its ammunition.
	m.swing_bash = melee_weak or (behavior == "thrower" and not throwing)
	var amount = (FALLBACK_POWER if melee_weak else c.power)*rng.randf_range(0.87,1.13)
	if low_ammo and not melee_weak:
		amount *= 0.5
	if policy:
		amount *= policy.attack_scale(int(m.unit >= split), m.unit, c, first_hit, c.concealed)
	if behavior == "thrower":
		if throwing:
			m.ammo -= 1
			_launch(m,n,c,amount,distance)
			return
		m.ammo = 0
	if c.ranged and not c.fallback:
		_fire_volley(m, n, c, amount, distance)
		return
	# All projectile attacks returned above and were counted in _launch.
	review_stats[m.unit].shots += 1
	if contact < 0:
		review_stats[m.unit].precontact_shots += 1
	amount = _melee_skill_damage(m, c, first_hit, amount)
	var defender = army[n.unit]
	if defender.kind == "guard": timeline.guard_contact(m.id, tick)
	var facing = n.facing_at_start.dot(n.pos.direction_to(m.pos))
	if behavior == "rider":
		if m.run_up >= RUN_UP and m.facing_at_start.dot(m.pos.direction_to(n.pos)) > CHARGE_FORWARD_DOT:
			if defender.braced and defender.axis.dot(n.pos.direction_to(m.pos)) >= DEFENSE_ARC:
				var counter = defender.power * COUNTER_MULTIPLIER
				if policy:
					counter *= policy.attack_scale(int(n.unit >= split), n.unit, defender, false)
				queue_damage(int(n.unit), m, counter, true)
				if counters == 0: record_event(n.unit,"架枪反击")
				counters += 1
			else:
				var rear: bool = facing <= -DEFENSE_ARC
				amount *= (SHOCK_REAR_MULTIPLIER if rear else SHOCK_FRONT_MULTIPLIER) if c.cavalry_role == "shock" else (2.0 if rear else 1.5)
				if policy and policy.tactics[int(m.unit >= split)] == "gaul":
					amount *= 1.4
				if rear: timeline.rear(tick, m.unit, n.unit)
				if charges == 0: record_event(m.unit,"背冲" if rear else "冲锋")
				if rear and n.unit == scripted_rout_target and defender.routed < 0:
					if charges > 0: record_event(m.unit,"背冲")
					_break_ranks(n.unit, defender)
				charges += 1
				# 只要冲锋质量压过守方重量，就撞开整段阵线并继续贯阵。
				var charge_mass: float = c.weight * CHARGE_WEIGHT_BONUS
				if charge_mass > defender.weight * CHARGE_BREAK_RATIO:
					var through_dir: Vector2 = _charge_through_direction(m, c, n)
					if c.charge_through_ticks <= 0 and c.charge_turn_ticks <= 0:
						c.charge_through_dir = through_dir
						c.charge_through_ticks = roundi(CHARGE_THROUGH_SECONDS * hz)
						charge_breaks += 1
						_queue_charge_shove(m.unit, c, through_dir, charge_mass)
				if c.cavalry_role == "shock":
					damage_organization(defender, REAR_CHARGE_ORGANIZATION_DAMAGE if rear else CHARGE_ORGANIZATION_DAMAGE)
		m.run_up = 0
	if defender.shield > 0:
		amount *= 1.0 - defender.shield * (MELEE_FRONT if facing >= DEFENSE_ARC else (MELEE_SIDE if facing > -DEFENSE_ARC else 0.0))
	if behavior != "rider" and not melee_weak:
		# Side and rear blows erode cohesion; braced pikes keep their footing.
		if not defender.braced:
			if facing <= -DEFENSE_ARC:
				damage_organization(defender, REAR_MELEE_ORGANIZATION_DAMAGE)
			elif facing < DEFENSE_ARC:
				damage_organization(defender, SIDE_ORGANIZATION_DAMAGE)
		var stagger: float = float(_behavior_profiles[c.kind].get("stagger", 0.0))
		if stagger <= 0.0 and amount >= maxf(defender.max_hp, 1.0) * HEAVY_HIT_STAGGER_HP_RATIO:
			stagger = MELEE_STAGGER_FALLBACK
		if stagger > 0.0:
			var push_dir: Vector2 = m.pos.direction_to(n.pos)
			if push_dir.length_squared() < 0.0001:
				push_dir = c.advance_dir if c.advance_dir.length_squared() > 0.0001 else Vector2.RIGHT
			var mass_factor: float = clampf(c.weight / maxf(defender.weight, 0.1), 0.55, 1.5)
			if defender.braced:
				mass_factor *= 0.45
			var push: Vector2 = push_dir * minf(MELEE_STAGGER_MAX, stagger * mass_factor)
			_pending_shoves[n.id] = _pending_shoves.get(n.id, Vector2.ZERO) + push
			damage_organization(defender, 3.0)
	queue_damage(int(m.unit), n, amount)
	if c.cleave > 0:
		_melee_area(m.unit, m.pos if c.spin else n.pos, c.cleave, amount * _skill_rules.cleave.fraction, n)

# Structure shots reuse the normal reload and ballistic rules through a
# stationary dummy point, without registering a fake soldier in the roster.
func strike_structure(m:Man, structure:Dictionary, c:Company, distance:float) -> void:
	var low_ammo: bool = c.ammo_max > 0 and m.ammo == 0
	var first_hit := m.swing < 0
	_commit_attack(m, c, distance, behavior_of(c), low_ammo)
	m.swing_bash = false
	m.face = m.pos.direction_to(structure.pos)
	var amount:float = c.power * rng.randf_range(0.87, 1.13)
	if policy:
		amount *= policy.attack_scale(int(m.unit >= split), m.unit, c, first_hit, c.concealed)
	if low_ammo: amount *= 0.5
	var target := Man.new()
	target.pos = structure.pos
	_fire_volley(m, target, c, amount, distance)

# 手动锁敌仍瞄阵心。界面查询不依赖本步的临时空间索引或战斗随机序列。
func archer_friendly_risk(source: int, target: int) -> bool:
	if source < 0 or target < 0 or source >= team_count or target >= team_count or (source < split) == (target < split):
		return false
	var c: Company = army[source]
	var enemy: Company = army[target]
	if behavior_of(c) != "archer" or c.arrow_area <= 0 or c.fallback or enemy.concealed or not targetable(enemy):
		return false
	var radius := c.arrow_area + maxf(12.0, enemy.extent * 0.65)
	var center := c.center + (enemy.center - c.center).limit_length(c.reach)
	for k in range(0 if source < split else split, split if source < split else team_count):
		var ally: Company = army[k]
		if not targetable(ally):
			continue
		for man: Man in ally.men:
			if man.hp > 0 and man.pos.distance_squared_to(center) < radius * radius:
				return true
	return false

# 固定九点近似均匀圆盘，采样与真实箭矢都按单兵射程截断。x 对敌，y 对友。
const ARROW_SAMPLES = [
	Vector2.ZERO, Vector2(0.47, 0), Vector2(-0.47, 0), Vector2(0, 0.47), Vector2(0, -0.47),
	Vector2(0.64, 0.64), Vector2(-0.64, 0.64), Vector2(-0.64, -0.64), Vector2(0.64, -0.64)
]

func _arrow_estimate(m: Man, c: Company, center: Vector2, spread: float, power: float) -> Vector2:
	var samples := PackedVector2Array()
	for offset: Vector2 in ARROW_SAMPLES:
		samples.append(m.pos + (center + spread * offset - m.pos).limit_length(c.reach))
	var score := Vector2.ZERO
	var clipped := m.pos + (center - m.pos).limit_length(c.reach)
	var radius := spread + c.arrow_area
	for man: Man in _candidates(clipped, clipped, radius):
		if man.pos.distance_squared_to(clipped) > radius * radius:
			continue
		var company: Company = army[man.unit]
		var ally := (m.unit < split) == (man.unit < split)
		if not ally and company.concealed:
			continue
		var hits := 0
		for point: Vector2 in samples:
			if man.pos.distance_squared_to(point) < c.arrow_area * c.arrow_area:
				hits += 1
		if hits == 0:
			continue
		var facing := man.facing_at_start.dot(man.pos.direction_to(m.pos))
		var block := BLOCK_FRONT if facing >= DEFENSE_ARC else (BLOCK_SIDE if facing > -DEFENSE_ARC else 0.0)
		var expected := hits * maxf(1.0, power - company.armor) * (1.0 - company.ranged_evasion)
		expected *= 1.0 - block * company.arrow_shield
		if ally:
			score.y += expected
		else:
			score.x += expected
	return score / ARROW_SAMPLES.size()

func _safe_arrow_center(m: Man, c: Company, enemy: Company, spread: float) -> Vector2:
	var center := enemy.center
	if behavior_of(c) != "archer" or c.focus >= 0 or not c.orders.is_empty():
		return center
	var power := c.power * (0.5 if c.ammo_max > 0 and m.ammo == 0 else 1.0)
	var base := _arrow_estimate(m, c, center, spread, power)
	if base.y <= 0.0:
		return center
	# 不停射、不改锁定。允许单箭让出至多两成预期对敌伤害，净收益须增加至少一成基础伤害。
	var best := center
	var best_score := base.x - base.y + power * 0.1
	var depth := m.pos.direction_to(center) * minf(enemy.extent * 0.5, c.arrow_area)
	var side := depth.orthogonal()
	for shift: Vector2 in [depth * 0.5, depth, depth + side, depth - side, side, -side]:
		var point := center + shift
		if m.pos.distance_squared_to(point) > c.reach * c.reach:
			continue
		var score := _arrow_estimate(m, c, point, spread, power)
		if score.x >= maxf(0.01, base.x * 0.8) and score.y < base.y and score.x - score.y > best_score:
			best_score = score.x - score.y
			best = point
	return best

func _launch(m:Man,n:Man,c:Company,amount:float,distance:float,index:=0):
	var behavior := behavior_of(c)
	if behavior == "archer": timeline.units[m.unit].last_arrow = tick
	review_stats[m.unit].shots += 1
	if contact < 0:
		review_stats[m.unit].precontact_shots += 1
	var shot = Shot.new()
	shot.source = m.id
	shot.unit = m.unit
	shot.origin = m.pos
	shot.power = amount
	shot.launch = tick
	shot.straight = c.straight
	shot.goal = n.pos
	if c.volley>1:
		var angle = TAU*index/c.volley + m.id*0.7
		if index>0: shot.goal += Vector2.from_angle(angle)*rng.randf_range(17,45)
		shot.arrival = tick+ceili((0.8+distance/360.0)*hz)+index
	elif behavior == "lob":
		# Snapshot the ground exactly. Only the occupants at impact take damage.
		shot.arrival = tick + ceili((STONE_ARC_SECONDS + distance/STONE_SPEED)*hz)
	else:
		var duration = maxi(1,ceili(distance*hz/(600.0 if shot.straight else 430.0)))
		shot.arrival = tick + duration
		var spread = c.ballistic_spread*distance/c.reach if shot.straight else 8.0*distance/c.reach
		if c.arrow_area > 0:
			spread = maxf(12.0,army[n.unit].extent*0.65)
			shot.goal = _safe_arrow_center(m, c, army[n.unit], spread)
		shot.goal += Vector2.RIGHT.rotated(rng.randf()*TAU)*spread*sqrt(rng.randf())
		shot.goal = m.pos + (shot.goal-m.pos).limit_length(c.reach)
	missiles.append(shot)
	if behavior in ["cannon", "musket"] and not c.concealed:
		cue_projectile(c.kind, shot.origin, shot.origin.direction_to(shot.goal))

# Aim checks see the same positions as _move. Flight and ground impacts
# happen after movement and both separation passes, and need a fresh grid.
enum QueryPhase { SCAN, AIM, FLIGHT }
var _query_phase := QueryPhase.SCAN
var _impact_heads := PackedInt32Array()
var _impact_next := PackedInt32Array()
var _nearby: Array[Man] = []

func _index() -> void:
	super()
	_query_phase = QueryPhase.AIM

func _finish_musket_volleys() -> void:
	for k in _musket_volley:
		if _musket_volley[k] != tick: continue
		var c = army[k]
		for gun in c.men:
			gun.cool = tick + (c.interval * 2 if c.ammo_max > 0 and gun.ammo == 0 else c.interval)

func _move() -> void:
	if policy:
		policy.before_move(self)
	# Never carry a dead, concealed or protected target into the swing branch.
	for m: Man in live:
		if m.aim >= 0 and (men[m.aim].hp <= 0 or not targetable(army[men[m.aim].unit]) or army[men[m.aim].unit].concealed):
			m.aim = -1
	super()
	_finish_musket_volleys()
	if policy:
		policy.after_move(self)
	_query_phase = QueryPhase.SCAN

func _break_ranks(k: int, c: Company):
	if policy and policy.prevent_rout(self, k, c):
		return
	super(k, c)

func rally_seconds(c: Company) -> float:
	# 圣座战术改为加快士气恢复，不再固定缩短半秒。
	if passive_rally_sides[int(c.men[0].unit >= split)]:
		return super(c) * 0.5
	return super(c)

# Keep the movement index intact. Build this only for batches of impacts.
func _index_impacts() -> void:
	if _impact_heads.is_empty():
		_impact_heads.resize(heads.size())
		_impact_next.resize(men.size())
	_impact_heads.fill(-1)
	for m: Man in live:
		var local := m.pos - bounds.position
		var cell := stride * (1 + int(local.y / CELL)) + 1 + int(local.x / CELL)
		_impact_next[m.id] = _impact_heads[cell]
		_impact_heads[cell] = m.id
	_query_phase = QueryPhase.FLIGHT

# Conservative bounds only. The caller still performs the exact intersection.
# The scratch list is reused by the next query, never retained by a shot.
func _candidates(a: Vector2, b: Vector2, radius: float) -> Array[Man]:
	if _query_phase == QueryPhase.SCAN:
		return live
	# Cover float rounding at cell boundaries without expanding the actual hit radius.
	var pad := Vector2.ONE * (radius + 0.001)
	var lo := (a.min(b) - bounds.position - pad) / CELL
	var hi := (a.max(b) - bounds.position + pad) / CELL
	var left := maxi(0, floori(lo.x))
	var right := mini(stride - 3, floori(hi.x))
	var top := maxi(0, floori(lo.y))
	var bottom := mini(heads.size() / stride - 3, floori(hi.y))
	var aiming := _query_phase == QueryPhase.AIM
	var grid := heads if aiming else _impact_heads
	_nearby.clear()
	for y: int in range(top, bottom + 1):
		var row := stride * (y + 1) + 1
		for cell: int in range(row + left, row + right + 1):
			var i := grid[cell]
			while i >= 0:
				var m: Man = men[i]
				_nearby.append(m)
				i = m.link if aiming else _impact_next[i]
	return _nearby

# Return the first eligible body on this part of the trajectory.
func _intercept(a:Vector2,b:Vector2,source:int,skip:Array = []) -> int:
	var radius := diameter * 0.5
	var axis := a.direction_to(b)
	var length := a.distance_to(b)
	var best := INF
	var hit := -1
	# The same exception applies to aim checks and every segment in flight.
	var source_unit := men[source].unit
	var pass_unit := source_unit if army[source_unit].pass_company else -1
	var pass_friendly := behavior_of(army[source_unit]) == "cannon"
	# The grid visits cells out of ID order. A tie still goes to the first
	# soldier in live (ascending ID), as in the original scan.
	var candidates := live if a == b else _candidates(a, b, radius)
	for m: Man in candidates:
		if m.id == source or m.unit == pass_unit or m.id in skip: continue
		if pass_friendly and (m.unit < split) == (source_unit < split): continue
		var delta := m.pos - a
		var along := delta.dot(axis)
		if along < -radius or along > minf(best,length)+radius: continue
		var side := absf(delta.cross(axis))
		if side > radius: continue
		var half_chord := sqrt(maxf(0,radius*radius-side*side))
		var enter := along - half_chord
		if enter <= length and (enter < best or (enter == best and m.id < hit)) and along + half_chord >= 0:
			hit = m.id
			best = enter
	return hit

func _impact(shot:Shot,m:Man,amount:float) -> bool:
	var cannon := behavior_of(army[shot.unit]) == "cannon"
	if army[m.unit].ranged_evasion > 0 and rng.randf() < army[m.unit].ranged_evasion:
		m.blocked_at = tick
		evasions += 1
		review_stats[m.unit].ranged_evaded += 1
		return false
	if army[m.unit].arrow_shield > 0 and army[shot.unit].splash == 0 and not cannon:
		var facing = m.face.dot(m.pos.direction_to(shot.origin))
		var chance = BLOCK_FRONT if facing >= DEFENSE_ARC else (BLOCK_SIDE if facing > -DEFENSE_ARC else 0.0)
		chance *= army[m.unit].arrow_shield
		if shot.straight: chance *= DIRECT_BLOCK
		if rng.randf() < chance:
			m.blocked_at = tick
			blocks += 1
			review_stats[m.unit].blocked_damage += amount
			return false
	if (m.unit < split) == (shot.unit < split):
		friendly_hits += 1
		var cooldown := FRIENDLY_WARNING_COOLDOWN_SECONDS * hz
		if tick - int(friendly_hit_ticks.get(m.unit, -cooldown)) >= cooldown:
			friendly_hit_ticks[m.unit] = tick
	if army[shot.unit].splash > 0 or cannon:
		review_stats[shot.unit].splash_hits += 1
	queue_damage(shot.unit, m, amount, false, 1.0 if cannon else FRIENDLY_DAMAGE_SCALE)
	return true

func _cannon_burst(shot: Shot, center: Vector2, axis: Vector2) -> void:
	for m: Man in _candidates(center, center, CANNON_IMPACT_RADIUS):
		if m.pos.distance_squared_to(center) < CANNON_IMPACT_RADIUS * CANNON_IMPACT_RADIUS:
			_impact(shot, m, shot.power)
	cue_projectile("burst", center, axis, CANNON_IMPACT_RADIUS, shot.unit)

# Radial blast shove applies velocity directly because missiles resolve after
# separation; the next tick's _advance_shoves steps it out with warmup.
func _blast_shove(m:Man, center:Vector2, radius:float) -> void:
	var c := army[m.unit]
	if c.routed >= 0 or m.hp <= 0:
		return
	var delta: Vector2 = m.pos - center
	var dist := delta.length()
	var dir: Vector2 = delta / dist if dist > 0.01 else Vector2.RIGHT.rotated(float(m.id % 16) * TAU / 16.0)
	var falloff: float = 1.0 - 0.55 * clampf(dist / maxf(radius, 1.0), 0.0, 1.0)
	var mass_factor: float = clampf(1.4 / maxf(c.weight, 0.1), 0.5, 1.5)
	if c.braced:
		mass_factor *= 0.5
	var disp: float = BLAST_SHOVE_BASE * falloff * mass_factor
	m.shove += dir * disp * (float(hz) * (1.0 - SHOVE_DECAY))
	m.shove_warmup = SHOVE_RAMP.size()

func _resolve_missiles():
	if policy and policy.siege.has_barriers:
		policy.siege.constrain(self)
	_query_phase = QueryPhase.SCAN
	for i in range(missiles.size()-1,-1,-1):
		var shot:Shot = missiles[i]
		if shot.straight:
			if tick <= shot.launch: continue
		elif tick < shot.arrival:
			continue
		# One isolated shot costs less to scan than to rebuild an entire grid.
		if _query_phase == QueryPhase.SCAN and missiles.size() > 1:
			_index_impacts()
		if shot.straight:
			var cannon := behavior_of(army[shot.unit]) == "cannon"
			var a = shot.origin.lerp(shot.goal,shot.progress(tick-1))
			var b = shot.origin.lerp(shot.goal,shot.progress(tick))
			if a == b:
				if cannon:
					if tick < shot.arrival: continue
					_cannon_burst(shot, shot.goal, Vector2.ZERO)
				missiles.remove_at(i)
				continue
			var structure_hit := -1
			if policy and PolicyCombat.is_siege_engine(army[shot.unit]):
				structure_hit = policy.segment_structure(int(shot.unit >= split), a, b, shot.structure_hits)
			if structure_hit >= 0:
				var point := Geometry2D.get_closest_point_to_segment(policy.structures[structure_hit].pos, a, b)
				if cannon: _cannon_burst(shot, point, a.direction_to(b))
				else: cue_projectile("burst", point, a.direction_to(b), 0.0, shot.unit)
				policy.damage_structure(structure_hit, shot.power, int(shot.unit >= split), self)
				missiles.remove_at(i)
				continue
			var hit = _intercept(a,b,shot.source)
			if features != null:
				var wall: Dictionary = features.wall_hit(a, b)
				if wall.hit:
					var wall_first: bool = hit < 0
					if hit >= 0:
						var axis_dir: Vector2 = a.direction_to(b)
						var body_dist: float = maxf(0.0, (men[hit].pos - a).dot(axis_dir))
						wall_first = float(wall.dist) <= body_dist
					if wall_first:
						# Solid houses/walls absorb direct fire; arcing shots clear them.
						if cannon: _cannon_burst(shot, wall.point, a.direction_to(b))
						else: cue_projectile("dust", wall.point, a.direction_to(b), 0.0, shot.unit)
						missiles.remove_at(i)
						continue
			if hit >= 0:
				if cannon: _cannon_burst(shot, men[hit].pos, a.direction_to(b))
				else:
					_impact(shot,men[hit],shot.power)
					cue_projectile("spark", men[hit].pos, a.direction_to(b), 0.0, shot.unit)
				shot.impacted = true
			if not shot.impacted and tick < shot.arrival: continue
			if not shot.impacted:
				if cannon: _cannon_burst(shot, shot.goal, Vector2.ZERO)
				else: cue_projectile("dust", shot.goal, Vector2.ZERO, 0.0, shot.unit)
		else:
			var splash := army[shot.unit].splash
			var arrow_area := army[shot.unit].arrow_area
			var radius := maxf(splash,arrow_area)
			var closest := -1
			var best := 7.0 * 7.0
			var area_hits := 0
			for m: Man in _candidates(shot.goal, shot.goal, radius if radius > 0 else 7.0):
				var d := m.pos.distance_squared_to(shot.goal)
				if splash > 0:
					if d < splash*splash and _impact(shot,m,shot.power*(1.0-0.65*sqrt(d)/splash)):
						_blast_shove(m, shot.goal, splash)
				elif arrow_area > 0:
					if d < arrow_area*arrow_area:
						_impact(shot,m,shot.power)
						area_hits += 1
				elif d < best or (d == best and m.id < closest):
					best = d
					closest = m.id
			if closest >= 0: _impact(shot,men[closest],shot.power)
			if splash > 0:
				cue_projectile("rocket" if army[shot.unit].volley > 1 else "stone", shot.goal, Vector2.ZERO, splash, shot.unit)
			else:
				cue_projectile("spark" if closest >= 0 or area_hits > 0 else "dust", shot.goal, shot.origin.direction_to(shot.goal), arrow_area, shot.unit)
			if policy and splash > 0 and PolicyCombat.is_siege_engine(army[shot.unit]):
				policy.splash_structures(shot.goal, splash, shot.power, int(shot.unit >= split), self)
		missiles.remove_at(i)
	_query_phase = QueryPhase.SCAN
	if policy:
		policy.resolve(self)

func _credit(target_id: int, source: int, amount: float) -> void:
	pending[target_id] += amount
	_incoming_by[source * men.size() + target_id] += amount
	if _dirty_flag[target_id] == 0:
		_dirty_flag[target_id] = 1
		_dirty_targets.append(target_id)

# Transfer already-resolved damage while preserving attacker attribution.
func redirect_pending(from_id: int, to_id: int, amount: float) -> void:
	var fraction := clampf(amount / maxf(pending[from_id], 0.00001), 0.0, 1.0)
	var width := men.size()
	var total := 0.0
	for source in team_count + 1:
		total += _incoming_by[source * width + from_id]
	pending[from_id] -= amount
	pending[to_id] += amount
	if _dirty_flag[to_id] == 0:
		_dirty_flag[to_id] = 1
		_dirty_targets.append(to_id)
	if total <= 0.0:
		return
	for source in team_count + 1:
		var key := source * width + from_id
		var share := _incoming_by[key] * fraction
		if share <= 0.0:
			continue
		_incoming_by[key] -= share
		_incoming_by[source * width + to_id] += share
		if _counter_by.has(key):
			var counter: float = _counter_by[key] * fraction
			_counter_by[key] -= counter
			var dest := source * width + to_id
			_counter_by[dest] = _counter_by.get(dest, 0.0) + counter

func _apply_pending(c: Company) -> void:
	for m in c.men:
		if m.hp > 0.0 and pending[m.id] > 0.0:
			_record_damage(m)
	super(c)
	# The shared rout branch bypasses _break_ranks on pursuit deaths.
	if policy and c.routed >= 0 and c.alive == 0:
		policy.prevent_rout(self, c.men[0].unit, c)

func _regroup(k: int, c: Company) -> void:
	# A phoenix revived by _apply_pending already has its deployment pose.
	if c.routed >= 0:
		super(k, c)

func _record_damage(m: Man) -> void:
	# Policies have already reduced pending damage and spent shields. Split both
	# HP loss and post-mitigation excess by the same simultaneous contributions.
	var damage := minf(m.hp, pending[m.id])
	var excess := maxf(0.0, pending[m.id] - m.hp)
	var victim := m.unit
	var enemy_side := int(victim < split)
	stat_taken[victim] += damage
	review_stats[victim].damage_taken += damage
	var width := men.size()
	var total := 0.0
	var largest := 0.0
	var killer := -1
	for source in range(team_count + 1):
		var raw := _incoming_by[source * width + m.id]
		total += raw
		# Stable roster order breaks exact ties, without consuming simulation RNG.
		if raw > largest:
			largest = raw
			killer = source
	if total <= 0.0:
		stat_misc[enemy_side] += damage
		return
	for source in range(team_count + 1):
		var key := source * width + m.id
		var raw := _incoming_by[key]
		if raw <= 0.0: continue
		var share := damage * raw / total
		var killed := damage >= m.hp and killer == source
		if source == team_count:
			stat_misc[enemy_side] += share
			if killed: stat_misc_kills[enemy_side] += 1
			continue
		_pairs[source * team_count + victim] += share
		if int(source >= split) != enemy_side:
			stat_ff[source] += share
			continue
		if behavior_of(army[source]) == "rider": timeline.rider_damage(self, source, victim)
		stat_dealt[source] += share
		if killed: stat_kills[source] += 1
		var stats := review_stats[source]
		stats.damage_dealt += share
		stats.overkill += excess * raw / total
		stats.brace_damage += damage * float(_counter_by.get(key, 0.0)) / total

func _clear_damage_scratch() -> void:
	if _dirty_targets.is_empty():
		return
	var width := men.size()
	_counter_by.clear()
	for target_id in _dirty_targets:
		_dirty_flag[target_id] = 0
		for s in range(team_count + 1):
			_incoming_by[s * width + target_id] = 0.0
	_dirty_targets.clear()

func company_stats() -> Array:
	var rows: Array = []
	for k in team_count:
		var c: Company = army[k]
		var side := 1 if k >= split else 0
		var threat := ""
		var threat_best := 0.5
		for s in team_count:
			if (s >= split) == (k >= split):
				continue
			var value := _pairs[s * team_count + k]
			if value > threat_best:
				threat_best = value
				threat = str(army[s].name)
		rows.append({"index": k, "name": str(c.name), "kind": str(c.kind), "side": side,
			"total": int(c.total), "left": int(c.alive), "lost": maxi(0, int(c.total) - int(c.alive)),
			"dealt": roundi(stat_dealt[k]), "taken": roundi(stat_taken[k]), "kills": int(stat_kills[k]),
			"ff": roundi(stat_ff[k]), "threat": threat, "is_misc": false})
	for s in 2:
		if stat_misc[s] >= 1.0 or stat_misc_kills[s] > 0:
			rows.append({"index": -1, "name": "国策机关", "kind": "", "side": s,
				"total": 0, "left": 0, "lost": 0, "dealt": roundi(stat_misc[s]), "taken": 0,
				"kills": stat_misc_kills[s], "ff": 0, "threat": "", "is_misc": true})
	return rows
