extends SceneTree

class Sink:
	var steps := []
	var samples := []
	func beginSample(scene, mode, turn, count):
		samples.append([scene, mode, turn, count])
	func sample(tick, work, draw, debt):
		samples.append([tick, work, draw, debt])
	func endSample(reason, work, draw, tick = null):
		samples.append([reason, tick])
	func record(step: String, mode: String, turn: int, seconds: int) -> void:
		steps.append([step, mode, turn])

func _init() -> void:
	var g = preload("res://src/campaign.gd").new()
	var metrics = g.metrics
	metrics.bridge = Sink.new()
	g.home.notice_open = true
	metrics.observe(g)
	metrics.observe(g)
	g.home.notice_open = false
	g.tutorial.pending = true
	g.tutorial.lesson = preload("res://src/first_battle.gd").new()
	metrics.observe(g)
	g.tutorial.pending = false
	g.tutorial.lesson.stage = "won"
	metrics.observe(g)
	g.tutorial.lesson = null
	g.game.phase = "deploy"
	metrics.observe(g)
	metrics.action(g, "first_recruit")
	metrics.action(g, "first_recruit")
	g.flow.daily_active = true
	metrics.observe(g)
	g.flow.replaying = true
	metrics.observe(g)
	g.flow.replaying = false
	g.tutorial.lesson = preload("res://src/first_battle.gd").new()
	metrics.observe(g)
	g.tutorial.lesson = null
	metrics.observe(g)
	var sync = g.ranks.sync
	sync.daily_submission.connect(metrics._submission)
	sync._sending = {"daily": 25}
	sync._accept({"type": "failed"})
	sync._sending = {"daily": 25}
	sync._accept({"type": "saved"})
	var actual = metrics.bridge.steps
	var expected = [
		["notice", "system", 0], ["notice_confirm", "system", 0],
		["shield", "tutorial", 0], ["won", "tutorial", 0],
		["deploy", "ai", 1], ["first_recruit", "ai", 1], ["deploy", "daily", 1], ["replay", "history", 0],
		["shield", "practice", 0], ["lesson_exit", "practice", 0],
		["deploy", "daily", 1], ["submit_failed", "daily", 0], ["submit_ok", "daily", 0]
	]
	g.flow.daily_active = false
	g.game.phase = "battle"
	g.game.sim = SampleBattle.new()
	g.paused = true
	metrics.frame(g)
	g.paused = false
	metrics.frame(g)
	metrics.work_us = 125
	g.game.tick = 3
	metrics.frame(g)
	metrics.end_battle(g)
	var samples = metrics.bridge.samples
	g.free()
	print("Flow metrics: ", actual)
	quit(0 if actual == expected and samples == [["battle", "ai", 1, 50], [3, 125, 0, 0], ["end", 3]] else 1)

class SampleBattle:
	var counts := [20, 30]
