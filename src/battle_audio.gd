extends RefCounted

const Battle = preload("res://src/battle.gd")

# Real seconds per cue cooldown. Each sample plays at most one action cue and
# one impact/movement layer, so volleys layer with impacts or hoofbeats while
# two volleys (or two marches) never double-trigger on the same frame.
const INTERVALS := {
	"clash": 0.34, "hit": 0.36, "shot": 0.52, "volley": 0.55,
	"siege": 0.85, "vanish": 0.9, "gallop": 0.8, "march": 0.95,
}
const HIGHLIGHTS := {"背冲": 5, "架枪反击": 5, "冲锋": 4, "溃退": 3,
	"重整归队": 3, "渡鸦战旗": 2, "浴火金凤": 2, "首攻": 1}
var _sim_id := 0
var _tick := 0
var _observed_tick := -1
var _seen := 0
var _clock := 0.0
var _next_accent := 0.0
var _next_sample := 0.0
var _ready := {}

func age(delta: float) -> void:
	_clock += delta

# The campaign viewer defines the visible field and the local side. The
# sandbox has no hidden companies and listens to the whole battlefield.
func observe(sim: Battle, sound, skipping: bool = false, viewer = null) -> void:
	if _sim_id != sim.get_instance_id() or sim.tick < _tick:
		_sim_id = sim.get_instance_id()
		_tick = 0
		_observed_tick = -1
		_seen = 0
		_next_accent = 0
		_next_sample = 0
		_ready.clear()
	if skipping or sound.muted or not sound.effects_enabled or sim.result != "":
		_tick = sim.tick
		_observed_tick = sim.tick
		_seen = sim.events.size()
		return
	if _clock >= _next_accent and sim.events.size() > _seen:
		_accent(sim, sound, viewer)
	_seen = sim.events.size()
	var advanced := sim.tick != _observed_tick
	_observed_tick = sim.tick
	if not advanced or sim.tick == _tick or _clock < _next_sample:
		return
	var heard := {}
	var policy = sim.get("policy") if viewer else null
	if policy:
		_support(policy, viewer, sound, heard)
	for k in sim.army.size():
		if _audible(sim, k, viewer):
			_collect(sim.army[k], heard)
	_tick = sim.tick
	_next_sample = _clock + 0.06
	# Action first: hits used to sit ahead of shot/volley and mask weapon fire.
	var action := _play_ready(sound, heard, ["clash", "shot", "volley", "siege", "vanish"])
	var texture := _play_ready(sound, heard, ["hit", "gallop", "march"])
	if action != "" or texture != "":
		_next_sample = _clock + 0.15

func _play_ready(sound, heard: Dictionary, keys: Array) -> String:
	for key in keys:
		if heard.has(key) and _clock >= _ready.get(key, 0.0):
			sound.play_effect(key)
			_ready[key] = _clock + INTERVALS[key]
			return key
	return ""

func _support(policy, viewer, sound, heard: Dictionary) -> void:
	if _tick == 0 and "tsardom" in policy.wonders:
		sound.play_effect("wind")
	# Towers have no soldiers. Off-map support only sounds at a visible target.
	for shot in policy.shots:
		if shot.launch <= _tick:
			continue
		if viewer.field.has_point(viewer.project(shot.origin)) or viewer.field.has_point(viewer.project(shot.goal)):
			heard["siege" if shot.source in ["crowns", "coast"] else "volley"] = true

func _audible(sim: Battle, k: int, viewer) -> bool:
	if viewer == null:
		return true
	var company := sim.army[k]
	if company.concealed and int(k >= sim.split) != viewer._my_side():
		return false
	return viewer.field.has_point(viewer.project(company.center))

func _accent(sim: Battle, sound, viewer) -> void:
	# Events are prepended. Pick one audible accent for the whole wave.
	var cue := ""
	var priority := 0
	var contact := false
	var wave_tick := -1
	for i in sim.events.size() - _seen:
		var event = sim.events[i]
		if wave_tick >= 0 and event[0] < wave_tick:
			break
		var rank: int = HIGHLIGHTS.get(event[2], 0)
		if rank == 0 and event[2] != "近身接触":
			continue
		if not _audible(sim, event[1], viewer):
			continue
		wave_tick = event[0]
		contact = contact or event[2] == "近身接触"
		if rank > priority:
			cue = event[2]
			priority = rank
	if cue != "":
		sound.battle_cue(cue)
		_next_accent = _clock + 0.34
	# The drum/ring marks the event, while the existing clash sample gives
	# contact its own short accent. Share the regular sample cooldown.
	if (contact or cue in ["冲锋", "背冲"]) and _clock >= _ready.get("clash", 0.0):
		sound.play_effect("clash")
		_ready.clash = _clock + INTERVALS.clash
		_next_sample = _clock + 0.15

func _collect(company: Battle.Company, heard: Dictionary) -> void:
	if company.alive == 0:
		if company.routed > _tick:
			heard.vanish = true
		return
	var moving := 0
	for man: Battle.Man in company.men:
		if man.swing > _tick:
			if man.swing_bash or (not company.ranged and company.kind != "thrower"):
				heard.clash = true
			elif company.splash > 0 or company.kind == "cannon":
				heard.siege = true
			elif company.straight:
				heard.shot = true
			else:
				heard.volley = true
		if man.hit > _tick:
			heard.hit = true
		if man.blocked_at > _tick:
			heard.clash = true
		if man.moving and man.hp > 0:
			moving += 1
	# Ignore isolated soldiers adjusting position during close combat.
	if moving * 3 >= company.alive:
		if company.kind == "rider" or company.skirmish:
			heard.gallop = true
		else:
			heard.march = true
