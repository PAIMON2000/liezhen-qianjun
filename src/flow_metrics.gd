extends RefCounted

# Observe UI transitions only. Never read the simulation RNG or serialize player data.
var bridge
var _started := 0
var _actions := {}
var _step := ""
var _mode := ""
var _round := 0
var sampling := false
var work_us := 0
var draw_us := 0
var _scene := ""
var _sim_id := 0

# Report the previous frame's CPU work. JS keeps the rolling window and
# excludes hidden tabs. Never advance the simulation for a measurement.
func frame(g) -> void:
	var scene := ""
	var sim_id := 0
	if not g.flow.replaying and not g.home.notice_open:
		if g._on_map() and g.dialog == "" and not g.settings_open:
			scene = "map"
		elif g.game.phase == "battle" and g.game.sim != null and (g.duel or (not g.paused and g.dialog == "" and not g.settings_open)):
			if not g.duel or g.duel.failed == "":
				scene = "battle"
				sim_id = g.game.sim.get_instance_id()
	if scene != _scene or sim_id != _sim_id:
		if sampling: bridge.endSample("pause", work_us, draw_us)
		sampling = scene != ""
		_scene = scene
		_sim_id = sim_id
		if sampling:
			var mode := "tutorial" if g.tutorial.lesson else play_mode(g)
			var count: int = g.game.sim.counts[0] + g.game.sim.counts[1] if sim_id else 0
			bridge.beginSample(scene, mode, g.game.round_no if sim_id else 0, count)
	elif sampling:
		bridge.sample(g.game.tick if sim_id else 0, work_us, draw_us, 0 if g.duel else int(g.debt))
	work_us = 0
	draw_us = 0

func end_battle(g) -> void:
	if _scene != "battle": return
	bridge.endSample("end", work_us, draw_us, g.game.tick)
	sampling = false
	_scene = ""
	_sim_id = 0

func start(g) -> void:
	if not OS.has_feature("web") or not g.home.privacy_seen:
		return
	bridge = JavaScriptBridge.get_interface("LzqjMetrics")
	if bridge and bridge.start(ProjectSettings.get_setting("application/config/version")):
		_started = Time.get_ticks_msec()
		g.ranks.sync.daily_submission.connect(_submission)
		record("session_start", "system")
	else:
		bridge = null

func stop() -> void:
	sampling = false
	_scene = ""
	_sim_id = 0
	if bridge:
		bridge.stop()
		bridge = null

func record(step: String, mode: String, turn: int = 0) -> void:
	if bridge:
		bridge.record(step, mode, turn, floori((Time.get_ticks_msec() - _started) / 1000.0))

# First successful input per mode per launch. Do not store coordinates or unit IDs.
func action(g, step: String) -> void:
	if not bridge or g.tutorial.lesson or g.flow.replaying:
		return
	var mode := play_mode(g)
	var key := mode + "/" + step
	if not _actions.has(key):
		_actions[key] = true
		record(step, mode, g.game.round_no)

func _submission(step: String) -> void:
	record(step, "daily")

func play_mode(g) -> String:
	if g.flow.daily_active: return "daily"
	if g.world: return "realm"
	if g.duel: return g.home.mode
	return "ai"

func _enter(step: String, mode: String, turn: int = 0) -> void:
	if step == _step and mode == _mode and turn == _round:
		return
	if _step == "notice": record("notice_confirm", "system")
	if _mode in ["tutorial", "practice"] and mode != _mode and _step not in ["won", "lost"]:
		record("lesson_exit", _mode)
	_step = step
	_mode = mode
	_round = turn
	record(step, mode, turn)

func observe(g) -> void:
	if g.home.notice_open:
		_enter("notice", "system")
	elif g.tutorial.lesson:
		var lesson = g.tutorial.lesson
		var step: String = lesson.stage
		if step == "charge" and lesson.coach_step != "":
			step = lesson.coach_step
		_enter(step, "tutorial" if g.tutorial.pending or _mode == "tutorial" else "practice")
	elif g.flow.replaying:
		_enter("replay", "history")
	elif g.dialog in ["ranks", "history", "honors", "daily"]:
		_enter("view", g.dialog)
	elif g.connecting:
		_enter("connecting", g.home.mode)
	elif g.duel and g.duel.failed != "":
		_enter("connection_failed", g.home.mode)
	elif g._on_map():
		_enter("map", "realm")
	elif g.game.phase == "opening":
		if not g.room.active or g.duel or g.world:
			_enter("opening", play_mode(g))
			return
		_enter("menu" if g.home.mode == "" else "lobby", "home" if g.home.mode == "" else g.home.mode)
	elif g.game.phase in ["deploy", "battle", "result"]:
		var step: String = g.game.phase
		if step == "battle" and g.paused and g.game.tick == 0:
			step = "planning"
		_enter(step, play_mode(g), g.game.round_no)
