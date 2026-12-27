extends SceneTree

const Audio = preload("res://src/battle_audio.gd")
const Rules = preload("res://src/rules.gd")
const Battle = preload("res://src/battle.gd")
const Model = preload("res://src/campaign_model.gd")

class Listener:
	var muted := false
	var effects_enabled := true
	var cues := []
	var accents := []

	func play_effect(key: String) -> void:
		cues.append(key)

	func battle_cue(event: String) -> void:
		accents.append(event)

class Viewer:
	var field := Model.BOARD

	func _my_side() -> int:
		return 1

	func project(pos: Vector2) -> Vector2:
		return pos

var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _sandbox() -> void:
	var audio = Audio.new()
	var sound = Listener.new()
	var rules = Rules.new()
	var sim = Battle.new(rules, rules.setup())
	for i in 90:
		sim.step()
		var seed_before = sim.rng.state
		audio.age(1.0 / (4 * sim.hz))
		audio.observe(sim, sound)
		_check(sim.rng.state == seed_before and sim.tick == i + 1, "sound changed simulation")
	_check("march" in sound.cues and "gallop" in sound.cues, "infantry and cavalry")
	_check(sound.cues.size() <= 5, "movement throttled in real time at 4x")
	var count: int = sound.cues.size()
	audio.age(2.0)
	audio.observe(sim, sound)
	_check(sound.cues.size() == count, "no extra steps when paused")
	var fresh = Battle.new(rules, rules.setup())
	fresh.step()
	audio.observe(fresh, sound)
	_check(sound.cues.size() == count + 1, "restart resets audio")

func _campaign() -> void:
	var model = Model.new(42)
	model.versus = true
	model.phase = "deploy"
	model.buy(0, 3, Vector2i(12, 6+model.DEPLOY_ROW_MARGIN))
	model.buy(1, 0, Vector2i(2, 6+model.DEPLOY_ROW_MARGIN))
	model.start()
	var sim = model.sim
	var audio = Audio.new()
	var sound = Listener.new()
	var viewer = Viewer.new()
	viewer.field = model.board
	var company = sim.army[0]
	var defender = sim.army[1].men[0]
	# Use the actual animation timestamps without running a full campaign.
	for key in ["volley", "shot", "siege", "clash"]:
		company.straight = key == "shot"
		company.splash = 32 if key == "siege" else 0
		sim.tick += 4
		for man in company.men:
			man.swing = sim.tick - 2
			man.swing_bash = key == "clash"
		audio.age(1)
		audio.observe(sim, sound, false, viewer)
	_check(sound.cues == ["volley", "shot", "siege", "clash"], "one cue per wave, including melee fallback")
	sim.tick += 1
	defender.hit = sim.tick
	sim.record_event(0, "首攻")
	sim.record_event(1, "架枪反击")
	audio.age(1)
	audio.observe(sim, sound, false, viewer)
	_check(sound.cues.back() == "hit" and sound.accents == ["架枪反击"], "impact and priority highlight")
	for reason in ["seek", "muted", "disabled", "hidden", "outside"]:
		sim.tick += 1
		company.men[0].swing = sim.tick
		sim.record_event(0, "冲锋")
		company.concealed = reason == "hidden"
		viewer.field = Rect2() if reason == "outside" else model.board
		sound.muted = reason == "muted"
		sound.effects_enabled = reason != "disabled"
		audio.age(1)
		audio.observe(sim, sound, reason == "seek", viewer)
	viewer.field = model.board
	sim.tick += 1
	audio.age(1)
	audio.observe(sim, sound, false, viewer)
	_check(sound.cues.size() == 5 and sound.accents.size() == 1, "no leakage or delayed playback")
	sim.tick += 1
	sim.army[1].concealed = true
	sim.army[1].alive = 0
	sim.army[1].routed = sim.tick
	audio.age(1)
	audio.observe(sim, sound, false, viewer)
	_check(sound.cues.back() == "vanish", "guest hears own formation disappear")
	var fresh = Audio.new()
	sound.cues.clear()
	var heard := {}
	var policy = {"wonders": ["", "tsardom"], "shots": [{"launch": sim.tick,
		"origin": Vector2(-10, -100) + model.arena_offset, "goal": Vector2(200, 130) + model.arena_offset, "source": "coast"}]}
	fresh._support(policy, viewer, sound, heard)
	_check("wind" in sound.cues and "siege" in heard, "visible weather and incoming support")
	sim.tick += 1
	sim.record_event(1, "浴火金凤")
	fresh.age(1)
	fresh.observe(sim, sound, false, viewer)
	_check(sound.accents.back() == "浴火金凤", "phoenix highlight")
	# Contact and charge share one impact sample even with several events
	# in the same wave, and a paused frame cannot replay the deferred sample.
	sound.cues.clear()
	sound.accents.clear()
	sim.tick += 1
	sim.record_event(0, "近身接触")
	sim.record_event(0, "冲锋")
	sim.record_event(1, "重整归队")
	fresh.age(1)
	fresh.observe(sim, sound, false, viewer)
	_check(sound.cues == ["clash"] and sound.accents == ["冲锋"], "charge layers one contact sound and wins same-tick priority")
	fresh.age(1)
	fresh.observe(sim, sound, false, viewer)
	_check(sound.cues == ["clash"], "no deferred contact sound while paused")

	# Simultaneous rifle volley and fresh impacts layer as separate cues.
	viewer.field = model.board
	company.concealed = false
	company.straight = true
	company.splash = 0
	var layered_sound = Listener.new()
	var layered = Audio.new()
	# First pass consumes earlier test events so no deferred accent plays here.
	layered.observe(sim, layered_sound, false, viewer)
	layered_sound.cues.clear()
	layered_sound.accents.clear()
	sim.tick += 4
	for man in company.men:
		man.swing = -100
		man.swing_bash = false
		man.hit = -100
		man.blocked_at = -100
		man.moving = false
	company.men[0].swing = sim.tick
	company.men[1].hit = sim.tick
	layered.age(1.0)
	layered.observe(sim, layered_sound, false, viewer)
	_check("shot" in layered_sound.cues and "hit" in layered_sound.cues, "shot and impact cues layer in one wave")
	var layered_count: int = layered_sound.cues.size()
	layered.observe(sim, layered_sound, false, viewer)
	_check(layered_sound.cues.size() == layered_count, "layered cues still respect per-key cooldowns")

func _init() -> void:
	_sandbox()
	_campaign()
	print("Battle audio failures ", failures)
	quit(int(failures > 0))
