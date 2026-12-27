extends RefCounted

const OakFX = preload("res://src/oak_fx.gd")

# A view of the existing event stream. Visual effects have no simulation RNG,
# and never change online clock speed, orders or collision geometry.
const Actors = preload("res://src/policy_actors.gd")
const Infantry = preload("res://src/infantry_frames.gd")
const Pixels = preload("res://src/pixel_units.gd")
const RANK := {"背冲": 6, "架枪反击": 6, "冲锋": 5, "溃退": 4, "重整归队": 4,
	"渡鸦战旗": 3, "浴火金凤": 3,
	"退场": 3, "撤射": 2, "撤离": 2, "转为近战": 2, "恢复远程": 2, "首攻": 1}
const CHARGE := {"背冲": "背冲 ×2", "冲锋": "冲锋 ×1.5"}
const HEAVY_CHARGE := {"背冲": "背冲 ×2.8", "冲锋": "冲锋 ×2.1"}
const CHARGE_EASE_TICKS := 15.0
const FRIENDLY_CAPTION_INTERVAL := 8.0
var _seen := 0
var _friendly_seen := {}
var _friendly_caption_cooldown := 0.0
var _pulses: Array = []
var _contacts: Array = []
var _focus := 0.0
var _center := Vector2.ZERO
var _cooldown := 0.0
var _audio = preload("res://src/battle_audio.gd").new()
var projectiles = preload("res://src/projectile_fx.gd").new()
var _origin_zoom := 1.0
var _origin_pan := Vector2.ZERO
var _sim_id := 0
var _peak := 0
var peak_text := ""
var peak_tick := 0
var latest := ""
const Mounted = preload("res://src/mounted_frames.gd")
var _sweeps: Array[Vector2] = []
var _braced := {}
var _brace_at := {}
var _charging := {}
var _charge_at := {}
var _facing := {}
var _poses := {}

func reset() -> void:
	projectiles.clear()
	_seen = 0
	_friendly_seen.clear()
	_friendly_caption_cooldown = 0.0
	_sim_id = 0
	_peak = 0
	_focus = 0.0
	_cooldown = 0.0
	peak_text = ""
	peak_tick = 0
	latest = ""
	_pulses.clear()
	_contacts.clear()
	_sweeps.clear()
	_braced.clear()
	_brace_at.clear()
	_charging.clear()
	_charge_at.clear()
	_facing.clear()
	_poses.clear()

func facing_left(m, company, side: int) -> bool:
	var left: bool = Pixels.Frames.facing_left(m, company, side, _facing.get(m.id, null))
	_facing[m.id] = left
	return left

func stable_pose(m, company, tick: int, men: Array, idle: bool) -> int:
	var memory: Dictionary = _poses.get(m.id, {})
	var index: int = Pixels.Frames.pose_stable(m, company, tick, men, idle, memory)
	_poses[m.id] = memory
	return index

func cancel_camera(g) -> void:
	if _focus > 0:
		g.zoom = _origin_zoom
		g.camera_pan = _origin_pan
		_focus = 0

func age(delta: float) -> bool:
	_cooldown = maxf(0, _cooldown - delta)
	_friendly_caption_cooldown = maxf(0, _friendly_caption_cooldown - delta)
	_audio.age(delta)
	var animated: bool = projectiles.age(delta)
	if _pulses.is_empty() and _contacts.is_empty():
		return animated
	for p in _pulses:
		p.age += delta
	_pulses = _pulses.filter(func(p): return p.age < 1.18)
	for contact in _contacts:
		contact.age += delta
	_contacts = _contacts.filter(func(p): return p.age < 0.42)
	return true

func rate(g, delta: float) -> float:
	if _focus <= 0:
		return 1.0
	if not g.sound.cinematic or g.duel or g.speed != 1 or not g.touches.is_empty():
		cancel_camera(g)
		return 1.0
	if _focus <= delta:
		cancel_camera(g)
		return 1.0
	_focus -= delta
	var weight = pow(sin(PI * _focus / 0.95), 2)
	g.zoom = lerpf(_origin_zoom, minf(g.MAX_ZOOM, _origin_zoom * 1.42), weight)
	var toward = (g.game.board.get_center() - _center) * g._battle_scale()
	g.camera_pan = _origin_pan.lerp(toward, 0.65 * weight)
	return lerpf(1.0, 0.36, weight)

func observe(g, skipping: bool = false) -> void:
	var model = g.game
	var sim = model.sim
	if sim == null:
		return
	if _sim_id != sim.get_instance_id():
		reset()
		_sim_id = sim.get_instance_id()
	_track_braces(sim, skipping or model.phase != "battle")
	_track_charging(sim, skipping or model.phase != "battle")
	_audio.observe(sim, g.sound, skipping or model.phase != "battle", g)
	projectiles.consume(g, sim, skipping or model.phase != "battle", not skipping and model.phase == "result")
	if skipping:
		_pulses.clear()
		_contacts.clear()
	# record_event prepends. Read every new event, including those from the
	# same simulation tick when several formations meet.
	for i in range(sim.events.size() - _seen - 1, -1, -1):
		var evt = sim.events[i]
		var kind: String = evt[2]
		if not RANK.has(kind) and kind != "近身接触":
			continue
		var f = model.fighters[evt[1]]
		var own = f.side == g._my_side()
		if not own and f.company.concealed:
			continue
		if kind == "近身接触":
			if not skipping and model.phase == "battle":
				_contact(g, f, kind)
			continue
		var priority: int = RANK[kind]
		var label = kind
		if CHARGE.has(kind):
			var enhanced: bool = sim.policy != null and sim.policy.tactics[f.side] == "gaul"
			label = HEAVY_CHARGE[kind] if enhanced else CHARGE[kind]
		latest = "%.1f 秒   %s%s · %s" % [float(evt[0]) / model.HZ, "我方" if own else "敌方", f.company.name, label]
		if priority > _peak:
			_peak = priority
			peak_text = latest
			peak_tick = evt[0]
		if skipping or model.phase != "battle":
			continue
		var pos: Vector2 = g._company_pos(f)
		if not g.field.has_point(g.project(pos)):
			continue
		if priority == 1:
			if not f.company.ranged and f.company.kind != "thrower":
				_contact(g, f, kind)
			continue
		if CHARGE.has(kind) or kind == "架枪反击":
			_contact(g, f, kind)
		_pulses = _pulses.filter(func(p): return p.unit != f.id)
		if _pulses.size() >= 3:
			_pulses.pop_front()
		var tint = g.RED if kind in ["溃退", "退场"] else (g.GREEN if kind in ["重整归队", "恢复远程"] else g.GOLD)
		_pulses.append({"unit": f.id, "age": 0.0, "point": pos, "text": label, "tint": tint})
		if g.sound.cinematic and not g.tutorial.lesson and not g.duel and g.speed == 1 and _cooldown <= 0 and priority >= 4 and g.touches.is_empty() and g.zoom > g.camera.battle_min_zoom(g):
			_center = pos
			_origin_pan = g.camera_pan
			_origin_zoom = g.zoom
			_focus = 0.95
			_cooldown = 6.0
	_seen = sim.events.size()
	for unit in sim.friendly_hit_ticks:
		var hit_tick: int = sim.friendly_hit_ticks[unit]
		if _friendly_seen.get(unit, -1) == hit_tick:
			continue
		_friendly_seen[unit] = hit_tick
		if skipping or model.phase != "battle" or _friendly_caption_cooldown > 0.0:
			continue
		var f = model.fighters[unit]
		if f.side != g._my_side() and f.company.concealed:
			continue
		var pos: Vector2 = g._company_pos(f)
		if not g.field.has_point(g.project(pos)):
			continue
		_pulses = _pulses.filter(func(p): return p.unit != f.id)
		_pulses.append({"unit": f.id, "age": 0.0, "point": pos,
			"text": "别打队友", "tint": g.GOLD, "friendly_hit": true})
		_friendly_caption_cooldown = FRIENDLY_CAPTION_INTERVAL
	if model.phase == "result":
		cancel_camera(g)

# A braced wall is a repeatable view state rather than a simulation event. Remember
# when each company settles so a short glint can travel along its pikes on entry.
# Seeking and skipping only synchronize the set and never replay the flash.
func _track_braces(sim, skipping: bool) -> void:
	var current := {}
	for index in sim.army.size():
		var company = sim.army[index]
		if not company.braced or company.alive <= 0:
			continue
		current[index] = true
		if skipping:
			_brace_at.erase(index)
		elif not _braced.has(index):
			_brace_at[index] = sim.tick
	for id in _braced.keys():
		if not current.has(id):
			_brace_at.erase(id)
	_braced = current

# Company.charging turns on at one simulation threshold, but the presentation
# must not snap the whole formation into its wedge on that single frame.
# Track the view-only start tick and ramp each extra effect over 15 ticks.
func _track_charging(sim, skipping: bool) -> void:
	var current := {}
	for index in sim.army.size():
		var company = sim.army[index]
		if not company.charging or company.alive <= 0:
			continue
		current[index] = true
		if skipping:
			_charge_at[index] = sim.tick - int(CHARGE_EASE_TICKS)
		elif not _charging.has(index):
			_charge_at[index] = sim.tick
	for id in _charging.keys():
		if not current.has(id):
			_charge_at.erase(id)
	_charging = current

func charge_ease(sim, index: int) -> float:
	if sim == null or not _charging.has(index):
		return 0.0
	var age: float = float(sim.tick - int(_charge_at.get(index, sim.tick)))
	return smoothstep(0.0, 1.0, clampf(age / CHARGE_EASE_TICKS, 0.0, 1.0))

# Contact consumes the attacker's run-up before the through movement starts.
# The formation is already committed. Never write this display ratio to combat.
static func charge_ratio(company, man, maximum: float) -> float:
	if man.hp <= 0 or company.routed >= 0 or not company.charging: return 0.0
	if Pixels.Frames.passing(company): return 1.0
	return clampf(man.run_up / maximum, 0.0, 1.0)

func wake_strength(sim, company, man) -> float:
	var ratio := charge_ratio(company, man, sim.RUN_UP)
	return smoothstep(0.70, 0.96, ratio) * charge_ease(sim, man.unit)

# View-only ground layer, drawn under living soldiers and above terrain. Run-up
# dust follows the simulated hoof beat; nothing here consumes simulation RNG.
func draw_ground(g, sim, unit_scale: float) -> void:
	if sim == null:
		return
	for man in sim.men:
		if man.hp <= 0:
			continue
		var company = sim.army[man.unit]
		if company.routed >= 0:
			continue
		var fighter: Dictionary = g.game.fighters[man.unit]
		if company.concealed and fighter.side != g._my_side():
			continue
		var extent: float = Pixels.FIELD_EXTENT * unit_scale
		var at: Vector2 = g.project(g._man_pos(man)) + charge_view_offset(g, fighter, man, extent)
		if not g.field.grow(32.0).has_point(at):
			continue
		var facing := -1 if facing_left(man,company,fighter.side) else 1
		var phase := fposmod(float(man.walking)*1.35 + man.id*0.21,1.0)
		if fighter.get("special","") == "saint":
			OakFX.draw(g,"aura",at+Vector2.DOWN*extent*0.38,extent*1.3,fposmod(sim.tick/18.0,1.0),1,Color(1,1,1,0.7))
			OakFX.draw(g,"glint",at+Vector2(-0.22*facing,-0.55)*extent,extent,fposmod(sim.tick/12.0,1.0))
		elif company.charging and company.kind == "rider" and (man.moving or Pixels.Frames.passing(company)):
			var scale := charge_ratio(company, man, sim.RUN_UP) * charge_ease(sim, man.unit)
			if scale>0.25:
				OakFX.draw(g,"wake",at+Vector2(-0.46*facing,0.62)*extent,extent,phase,facing,Color(1,1,1,scale))
		elif company.braced and fighter.kind in Infantry.PIKE:
			var blink := fposmod(float(sim.tick)+man.id*3,25.0)/25.0
			OakFX.draw(g,"brace",at+Vector2(0.49*facing,-0.25)*extent,extent,blink,facing,Color(1,1,1,0.62))

func _contact(g, f: Dictionary, kind: String) -> void:
	var axis: Vector2 = f.company.axis.normalized()
	var point: Vector2 = g._company_pos(f) + axis * minf(f.company.extent * 0.5, 18.0)
	if not g.field.has_point(g.project(point)):
		return
	var accent := CHARGE.has(kind) or kind == "架枪反击"
	for contact in _contacts:
		if contact.unit == f.id and contact.accent and not accent:
			return
	_contacts = _contacts.filter(func(p): return p.unit != f.id)
	if _contacts.size() >= 3:
		var ordinary := _contacts.find_custom(func(p): return not p.accent)
		if ordinary >= 0:
			_contacts.remove_at(ordinary)
		elif accent:
			_contacts.pop_front()
		else:
			return
	_contacts.append({"unit": f.id, "point": point, "axis": axis, "age": 0.0,
		"accent": accent, "kind": kind, "side": f.side})

# Reset per board draw so paused frames and separate views have the same trails.
func begin_strikes() -> void:
	_sweeps.clear()

func _reserve_sweep(tip: Vector2, size: float, pixel: float) -> bool:
	if size < 8*pixel or _sweeps.size() >= 12: return false
	for other in _sweeps:
		if other.distance_squared_to(tip) < size*size*0.32: return false
	_sweeps.append(tip)
	return true

func _view_tick(g) -> float:
	var cam = g.get("camera")
	if cam != null and g.game.sim != null:
		return cam.render_tick(g)
	return float(g.game.sim.tick) if g.game != null and g.game.sim != null else 0.0

static func _mget(obj, key: String, fallback = null):
	if obj == null:
		return fallback
	if obj is Dictionary:
		return obj.get(key, fallback)
	var value = obj.get(key)
	return fallback if value == null else value

# Pure screen-space offset shared by a drawn soldier and every effect anchored to it.
static func hit_view_offset(tick: float, m, extent: float) -> Vector2:
	var age: float = tick - float(_mget(m, "hit", -1000.0))
	if age < 0.0 or age >= 4.0:
		return Vector2.ZERO
	var falloff: float = pow(1.0 - age / 4.0, 1.5)
	var back: Vector2 = -_mget(m, "face", Vector2.LEFT)
	if back.length_squared() < 0.001:
		back = Vector2.LEFT
	var side := Vector2(0, float((int(_mget(m, "id", 0)) * 7) % 3 - 1) * 0.28)
	return (back + side).normalized() * extent * 0.2 * falloff

static func swing_motion_offset(g, m, company, extent: float, view_tick: float) -> Vector2:
	var age: float = view_tick - float(_mget(m, "swing", -1000.0))
	if age < 0.0 or age >= 5.0:
		return Vector2.ZERO
	var pos: Vector2 = _mget(m, "pos", Vector2.ZERO)
	var face: Vector2 = _mget(m, "face", Vector2.RIGHT)
	var a: Vector2 = g.project(pos)
	var b: Vector2 = g.project(pos + face.normalized() * 8.0)
	var forward: Vector2 = a.direction_to(b) if b.distance_squared_to(a) > 0.0001 else Vector2.RIGHT
	var u: float = clampf(age / 5.0, 0.0, 1.0)
	var curve: float = sin(PI * pow(u, 0.5))
	if _mget(company, "ranged", false) and not bool(_mget(m, "swing_bash", false)):
		if _mget(company, "kind", "") in ["cannon", "catapult"]:
			return Vector2.ZERO
		return -forward * extent * 0.1 * curve
	return forward * extent * 0.22 * curve

func charge_view_offset(g, f: Dictionary, m, extent: float) -> Vector2:
	var company = f.get("company", null)
	if _mget(company, "kind", "") != "rider" or not bool(_mget(company, "charging", false)):
		return Vector2.ZERO
	var sim = _mget(g.get("game") if g is Object else null, "sim", null)
	var run_up_max: float = float(_mget(sim, "RUN_UP", 95.0))
	var ratio := clampf((charge_ratio(company, m, run_up_max) - 0.56) / 0.34, 0.0, 1.0)
	ratio *= charge_ease(sim, int(_mget(m, "unit", 0)))
	if ratio <= 0.0:
		return Vector2.ZERO
	var pos: Vector2 = _mget(m, "pos", Vector2.ZERO)
	var heading: Vector2 = _mget(m, "velocity", Vector2.ZERO)
	if heading.length_squared() < 1.0:
		heading = _mget(m, "face", Vector2.ZERO)
	if heading.length_squared() < 0.0001:
		return Vector2.ZERO
	heading = heading.normalized()
	var forward: Vector2 = g.project(pos + heading) - g.project(pos)
	if forward.length_squared() < 0.0001:
		return Vector2.ZERO
	forward = forward.normalized()
	var side := Vector2(-forward.y, forward.x)
	var anchor: Vector2 = g.project(g._man_pos(m))
	var center: Vector2 = g.project(g._company_pos(f)) if g.has_method("_company_pos") else g.project(_mget(company, "center", pos))
	var lateral: float = (anchor - center).dot(side)
	return side * lateral * 0.24 * ratio \
		+ forward * signf(lateral) * clampf(absf(lateral) / (extent * 1.3), 0.0, 1.0) * extent * 0.12 * ratio

func soldier_view_offset(g, f: Dictionary, m, extent: float, view_tick: float, holding: bool = false) -> Vector2:
	var company = f.get("company", null)
	if holding or float(_mget(m, "hp", 1.0)) <= 0.0 or int(_mget(company, "routed", -1)) >= 0:
		return Vector2.ZERO
	var offset := Vector2.ZERO
	if _mget(company, "kind", "") == "rider":
		offset += charge_view_offset(g, f, m, extent)
	elif _mget(company, "kind", "") == "cannon" and not bool(_mget(m, "swing_bash", false)):
		var sim = _mget(g.get("game") if g is Object else null, "sim", null)
		var sim_tick: float = float(_mget(sim, "tick", view_tick))
		var recoil := clampf(1.0 - (sim_tick - float(_mget(m, "swing", -1000.0))) / 4.0, 0.0, 1.0)
		offset -= Vector2(_mget(m, "face", Vector2.LEFT)) * extent * 0.18 * recoil * recoil
	offset += swing_motion_offset(g, m, company, extent, view_tick)
	offset += hit_view_offset(view_tick, m, extent)
	return offset

func draw_strike(g, f: Dictionary, m, unit_scale: float) -> void:
	var size: float = g.Pixels.FIELD_EXTENT * unit_scale
	var pixel: float = 1.0 / g.scale.x
	var view_tick: float = _view_tick(g)
	var age: float = view_tick - float(m.swing)
	var holding: bool = g.has_method("in_result_hold") and g.in_result_hold()
	var anchor_pos: Vector2 = g.project(g._man_pos(m)) + soldier_view_offset(g, f, m, size, view_tick, holding)
	var special: String = f.get("special", "")
	var actor := Actors.is_actor(f)
	var rider_cleave: bool = not actor and f.company.kind == "rider" and f.kind in Mounted.SABRES and not m.swing_bash and not f.company.ranged
	if age < 0: return
	var direction := -1 if facing_left(m,f.company,f.side) else 1
	if actor:
		size = Actors.extent_for(special, size)
	if rider_cleave:
		var focus := anchor_pos + Vector2(direction*0.82,0.0)*size
		if not _reserve_sweep(focus,size,pixel):
			OakFX.draw(g,"spark",focus,size,age/2.0,direction)
			return
	_draw_atlas_strike(g,f,m,anchor_pos,size,direction,age)

func _draw_atlas_strike(g, f: Dictionary, m, at: Vector2, size: float, direction: int, age: float) -> void:
	OakFX.strike(g,f,m,at,size,direction,age)

func draw(g, heads: Dictionary) -> void:
	if g.game.sim == null: return
	var current: bool = g.game.sim.get_instance_id() == _sim_id
	var pulses := _pulses if current else []
	var events := {}
	var busy = g.flags.values()
	busy.append(g._reserved_overlay())
	var bounds = g.field.grow(-3)
	# The bird rises in battle time and captions in real time. Reserve the
	# entire 1.6 s flight before placing any captions, even when paused.
	for pulse in pulses:
		if pulse.text == "浴火金凤":
			busy.append(Rect2(g.project(pulse.point) - Vector2(45, 96), Vector2(90, 121)))
	if current:
		for contact in _contacts:
			_draw_contact(g, contact, busy)
	_draw_charge_lines(g)
	for pulse in pulses:
		var fighter = g.game.fighter(pulse.unit)
		if fighter.is_empty() or (fighter.side != g._my_side() and fighter.company.concealed): continue
		events[pulse.unit] = pulse
		var at = g.project(pulse.point)
		if not g.field.has_point(at):
			continue
		var fade = clampf((1.18 - pulse.age) * 3.6, 0, 1)
		var color = Color(pulse.tint, fade)
		# Deliberately small shared atlas feedback at event origin.
		if not pulse.get("friendly_hit", false) and pulse.age < 0.46 and not pulse.text.begins_with("背冲") and not pulse.text.begins_with("冲锋") and pulse.text != "架枪反击":
			OakFX.draw(g, "status_tick", at, Pixels.FIELD_EXTENT * g._unit_scale(), pulse.age / 0.46, 1, Color(1,1,1,0.75))
	busy.append_array(g.renderer._battle_obstacles(g, true))
	for point in g.locators.values():
		busy.append(Rect2(point - Vector2(16, 16), Vector2(32, 32)))
	# Overhead text is limited to brief, decisive callouts; persistent states
	# belong to flag icons, morale bars, top ticker and the detail bar.
	for f in g.game.fighters:
		var pulse: Dictionary = events.get(f.id, {})
		var gone: bool = f.company.alive <= 0
		if not gone and not heads.has(f.id): continue
		var label: String = _overhead_label(pulse, gone)
		if label.is_empty(): continue
		var at: Vector2 = g.project(pulse.point if gone else g._company_pos(f))
		if not g.field.has_point(at): continue
		var top: float = heads.get(f.id, at.y - 6)
		var friendly_hit: bool = pulse.get("friendly_hit", false)
		if friendly_hit:
			top -= pulse.age * 8.0
		var width := label.length() * 12.0 + 4
		var box := Rect2(at.x - width / 2, top - 19, width, 16)
		for offset in [Vector2.ZERO, Vector2(0, -18), Vector2(0, 4), Vector2(0, 8),
				Vector2(26, 0), Vector2(-26, 0), Vector2(0, -36), Vector2(0, 18), Vector2(0, 36)]:
			var candidate := box
			candidate.position += offset
			candidate.position = candidate.position.clamp(bounds.position, bounds.end - candidate.size)
			if not g._flag_fits(candidate, busy): continue
			g.renderer.inscription(g, candidate.position.x, candidate.end.y - 3, width, label, 12, pulse.tint if friendly_hit else Color.WHITE)
			busy.append(candidate)
			break

const OVERHEAD_LABELS := ["背冲", "架枪反击", "冲锋", "溃退", "重整", "退场"]

func _overhead_label(pulse: Dictionary, gone: bool) -> String:
	if pulse.is_empty() or float(pulse.get("age", 99.0)) >= 0.95:
		return ""
	if pulse.get("friendly_hit", false):
		return str(pulse.text)
	if gone and pulse.get("text", "") != "退场":
		return ""
	var label: String = str(pulse.get("text", "")).get_slice(" ", 0)
	if label == "重整归队":
		label = "重整"
	return label if label in OVERHEAD_LABELS else ""

# Fast riders get a few crisp foreground streaks in addition to the ground
# dust. They follow the accumulated gait so paused frames and replays settle
# on the same marks, and they never cover more than the wake behind a rider.
func _draw_charge_lines(g) -> void:
	if g.game.sim == null:
		return
	var sim = g.game.sim
	if sim.get_instance_id() != _sim_id:
		return
	var unit_scale: float = g._unit_scale()
	var density: float = maxf(absf(g.scale.x), 0.01)
	for man in sim.men:
		if man.hp <= 0:
			continue
		var company = sim.army[man.unit]
		if company.kind != "rider" or company.routed >= 0 or not company.charging:
			continue
		if not man.moving and not Pixels.Frames.passing(company): continue
		var fighter: Dictionary = g.game.fighters[man.unit]
		if company.concealed and fighter.side != g._my_side():
			continue
		var extent: float = Pixels.FIELD_EXTENT * unit_scale
		if extent * density < 24.0:
			continue
		var ratio := charge_ratio(company, man, sim.RUN_UP) * charge_ease(sim, man.unit)
		if ratio < 0.7:
			continue
		var heading: Vector2 = man.velocity
		if heading.length_squared() < 1.0:
			heading = man.face
		if heading.length_squared() < 0.0001:
			continue
		heading = heading.normalized()
		var forward: Vector2 = g.project(man.pos + heading) - g.project(man.pos)
		if forward.length_squared() < 0.0001:
			continue
		forward = forward.normalized()
		var at: Vector2 = g.project(g._man_pos(man)) + charge_view_offset(g, fighter, man, extent)
		if not g.field.grow(48.0).has_point(at):
			continue
		var facing := -1 if forward.x < 0 else 1
		OakFX.draw(g,"rush",at-Vector2(facing*0.48,0.1)*extent,extent,fposmod(man.walking*1.35+man.id*0.21,1.0),facing,Color(1,1,1,0.7*ratio))

func _draw_contact(g, contact: Dictionary, _busy: Array) -> void:
	var t := float(contact.age) / 0.42
	var at: Vector2 = g.project(contact.point)
	var direction: Vector2 = contact.axis
	# Contact IDs include policy actors (10000+), not indices into fighters.
	var policy = _mget(_mget(g.game, "sim", null), "policy", null)
	var heavy: bool = policy != null and policy.tactics[contact.get("side",0)] == "gaul"
	var key := "stop" if contact.kind == "架枪反击" else ("heavy" if heavy else "contact")
	var extent: float = Pixels.FIELD_EXTENT*g._unit_scale()*(1.25 if contact.accent else 0.82)
	OakFX.draw(g,key,at,extent,t,-1 if direction.x<0 else 1)

static func power_text(g) -> String:
	var values = [0.0, 0.0]
	for f in g.game.fighters:
		if f.has("special"): continue
		values[f.side] += float(f.company.alive) / f.company.total * g.game.unit(f.kind).cost
	var me = g._my_side()
	return "剩余战力   %.1f  对  %.1f" % [values[me], values[1 - me]]
