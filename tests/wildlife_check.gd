extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Terrain = preload("res://src/field_features.gd")
const Clock = preload("res://src/lockstep.gd")
const Resume = preload("res://src/battle_resume.gd")
const Archive = preload("res://src/battle_archive.gd")
class SaveView:
	var game
	var world = null
	var room = {"active":false}
	var home = {"mode":""}
	var flow = {"daily_active":false}
	var before_world = [0,1]
	func _my_side() -> int:
		return 0

var failures := 0

func _init():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func opening(map_index: int, seed: int = 1221) -> Model:
	var game = Model.new(seed)
	game.versus = true
	game.phase = "deploy"
	game.factions = [0, 1]
	game.features = Terrain.new(map_index)
	check(game._deploy_opening(0, 0), "home opening")
	check(game._deploy_opening(1, 0), "away opening")
	check(game.start(), "start")
	return game

func run():
	for map_index in [1, 10, 8]:
		for seed in [1221, 527, 42]:
			var game := opening(map_index, seed)
			var animals = game.wildlife.animals
			check(animals.size() == (0 if map_index == 8 else 3), "map scope and count %d/%d" % [map_index,seed])
			for sheep in animals:
				check(absf(sheep.pos.y - game.board.get_center().y) >= 115.0, "spawn outside center")
				check(game.board.has_point(sheep.pos) and not game.features.blocked(sheep.pos) and not game.features.forest(sheep.pos), "spawn visibly on open ground")
			print("map ", map_index, ", seed ", seed, ", sheep ", animals.map(func(a): return a.pos))
	var a := opening(10)
	var b := opening(10)
	var left := Clock.new(a, 0)
	var right := Clock.new(b, 1)
	check(a.wildlife.animals == b.wildlife.animals, "identical initial sheep")
	var sheep: Dictionary = a.wildlife.animals[0]
	var id: int = a.fighters[0].id
	var packet := ["order", a.round_no, 1, id, roundi(sheep.pos.x*16), roundi(sheep.pos.y*16), false, sheep.id]
	left._order(0, packet)
	right._order(0, packet)
	check(a.wildlife.locked_target(a,id) == sheep and a.order_log.size() == 1, "accepted network lock")
	check(a.cp[0] == a.command_limit(0)-1, "lock costs one point")
	check(left.fingerprint() == right.fingerprint(), "synchronized after order")
	for i in 120:
		a.step()
		b.step()
		check(left.fingerprint() == right.fingerprint(), "synchronized tick %d" % i)
	var mirror := opening(10)
	check(mirror.order(0,id,sheep.pos,false,sheep.id), "replay lock accepted")
	for i in 120: mirror.step()
	check(Clock.new(mirror,0).fingerprint() == left.fingerprint(), "deterministic replay")
	var view := SaveView.new()
	view.game = a
	var resume := Resume.new("")
	var row := resume._make_row(view)
	check(resume._valid_row(row), "checkpoint accepts a neutral target")
	var restored = resume._build_game(row)
	check(restored != null, "checkpoint starts")
	if restored != null:
		while restored.tick < a.tick and restored.phase == "battle":
			restored.step()
		check(Clock.new(restored,0).fingerprint() == left.fingerprint(), "checkpoint reproduces sheep and lock")
	while a.phase == "battle" and a.tick < 2400:
		a.step()
	check(a.phase == "result", "battle with sheep finishes")
	if a.phase == "result":
		var archive := Archive.new("")
		var index := archive.save_round(a, "人机", 0)
		check(index >= 0, "archive accepts sheep order")
		if index >= 0:
			var playback = archive.replay(index)
			check(playback != null, "archive replays sheep order")
			if playback != null:
				while playback.phase == "battle" and playback.tick < a.tick:
					playback.step()
				check(archive.verify(playback), "replay result matches")
	print("wildlife failures ", failures)
	quit(1 if failures else 0)
