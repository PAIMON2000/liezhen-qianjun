extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Resume = preload("res://src/battle_resume.gd")
const Lockstep = preload("res://src/lockstep.gd")
const Scene = preload("res://campaign.tscn")
const Store = preload("res://src/realm_store.gd")
const View = preload("res://src/realm_view.gd")
const RealmBattle = preload("res://src/realm_battle.gd")

# Four concurrent scenes only exercise checkpoint logic. Avoid starting audio
# streams or loading the player's sound preferences in this process.
class SilentSound extends "res://src/game_sound.gd":
	func setup(_host: Node) -> void:
		pass

class Stub:
	var w := 1280.0
	var h := 720.0
	var left := false
	var encountered := false
	func _leave_world() -> void: left = true
	func _encounter() -> void: encountered = true

var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _fingerprint(game) -> int:
	return Lockstep.new(game, 0).fingerprint()

func _new_scene():
	var scene = Scene.instantiate()
	scene.sound = SilentSound.new()
	root.add_child(scene)
	scene.set_process(false)
	return scene

func _run() -> void:
	var path := "user://test_battle_resume_%d.json" % OS.get_process_id()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var g = _new_scene()
	g.battle_resume = Resume.new(path)

	var m := Model.new(4242)
	m.ai_difficulty = 6
	m.factions = [0, 1]
	m.gold = [3000, 3000]
	m.phase = "deploy"
	_check(m._deploy_opening(0, 0), "player opening placed")
	_check(m._deploy_opening(1, 1), "enemy opening placed")
	g.game = m
	g.options.restore_opening(m, 0)
	g.world = null
	g.duel = null
	g.room.active = true
	g.home.mode = "ai"
	g.paused = false
	_check(m.start(), "battle started")

	for step in 520:
		m.step()
		if step % 45 == 20:
			for f in m.fighters:
				if f.side == 0 and f.company.routed < 0 and f.get("special", "") != "mirage":
					var point: Vector2 = m.BATTLEFIELD.get_center() + Vector2(180 - step, 60 + f.id)
					if m.order(0, f.id, point, step % 2 == 1, -1):
						break
	var saved_tick: int = m.tick
	_check(saved_tick >= 500 and m.phase == "battle", "battle advanced before save")
	_check(m.order_log.size() > 2, "accepted orders recorded including AI")
	_check(g.battle_resume.save_now(g), "checkpoint saved to storage")
	_check(Resume.new(path).prompt_open, "saved row readable")
	var probe := Resume.new(path)
	var checkpoint := probe._pending.duplicate(true)
	for old_life in [20, 50]:
		checkpoint.max_life = old_life
		var old_path := str(path) + ".legacy"
		_check(Resume.new(old_path)._store.write_data(checkpoint), "old fixture")
		var old := Resume.new(old_path)
		_check(not old.has_pending() and old.damaged_notice and old.last_error == "checkpoint_invalid", "reject legacy save")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(old_path))

	g.paused = true
	var g2 = _new_scene()
	g2.home.notice_open = false
	g2.home.privacy_doc = false
	g2.battle_resume = Resume.new(path)
	_check(g2.battle_resume.prompt_open, "fresh manager offers resume prompt")
	g2.queue_redraw()
	await process_frame
	await process_frame
	_check(g2.buttons.has("resume_battle_go") and g2.buttons.has("resume_battle_drop"), "resume prompt draws modal buttons")

	g2._command("resume_battle_go")
	_check(g2.battle_resume.fast_forwarding, "resume command starts fast-forward")
	for i in 600:
		g2.battle_resume.tick(g2, 0.016)
		if not g2.battle_resume.fast_forwarding:
			break
	_check(not g2.battle_resume.fast_forwarding, "fast-forward completed")
	_check(g2.game is Model and g2.game.phase == "battle", "resumed model in battle phase")
	_check(g2.options.previous_opening(g2.game) == 0 and not g2.options.can_reselect(g2.game), "checkpoint remembers opening without enabling draft rollback")
	_check(g2.room.map_index == 0 and not g2.options.quick, "checkpoint restores empty map and classic format")
	_check(g2.game.tick == saved_tick, "resumed tick matches saved tick")
	_check(g2.game.ai_difficulty == 6 and g2.options.difficulty == 6, "AI difficulty restored with checkpoint")
	_check(_fingerprint(g2.game) == _fingerprint(g.game), "resumed battlefield fingerprint matches live battle")
	_check(JSON.stringify(g2.game.order_log) == JSON.stringify(g.game.order_log), "resumed order log matches")
	_check(g2.game.rng.state == g.game.rng.state and not g2.game.replay_mode and not g2.game.versus, "live rng and versus restored: %s vs %s replay=%s versus=%s" % [str(g2.game.rng.state), str(g.game.rng.state), str(g2.game.replay_mode), str(g2.game.versus)])

	# Use a separate checkpoint while the battle is still active. Faster battles
	# may legitimately finish during the continuation comparison below.
	var discard_path := "user://test_battle_resume_discard_%d.json" % OS.get_process_id()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(discard_path))
	var discard := Resume.new(discard_path)
	_check(discard.save_now(g), "second checkpoint saved for discard test")
	var g3 = _new_scene()
	g3.home.notice_open = false
	g3.battle_resume = Resume.new(discard_path)
	_check(g3.battle_resume.prompt_open, "second prompt open")
	g3._command("resume_battle_drop")
	_check(not g3.battle_resume.prompt_open and not Resume.new(discard_path).prompt_open, "discard removes checkpoint")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(discard_path))

	for step in 240:
		m.step()
		g2.game.step()
		if step == 60:
			var target: Vector2 = m.BATTLEFIELD.get_center() + Vector2(-90, 120)
			var a: bool = m.order(0, m.fighters[0].id, target, false, -1)
			var b: bool = g2.game.order(0, g2.game.fighters[0].id, target, false, -1)
			_check(a == b, "live order after resume accepted consistently")
	_check(_fingerprint(g2.game) == _fingerprint(g.game), "live continuation after resume stays identical")

	g2.game.phase = "result"
	g2.battle_resume.tick(g2, 0.016)
	_check(not Resume.new(path).prompt_open, "finished battle clears auto-checkpoint")

	# PVE battle resume restores realm map view and settles identically.
	var pve_path := "user://test_battle_resume_pve_%d.json" % OS.get_process_id()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(pve_path))
	var store := Store.new("")
	var w = View.new(store)
	var stub := Stub.new()
	w.command(stub, "realm_pick_0")
	w.command(stub, "realm_begin")
	w.r.target = w.r.rebel
	w.command(stub, "realm_move")
	w.command(stub, "realm_move")
	_check(w.r.source >= 0 and w.r.dest == w.r.rebel, "PVE encounter prepared and checkpointed")

	g.game = RealmBattle.new()
	g.game.prepare(w.r)
	g.world = w
	g.world.slot = 0
	g.room.active = false
	g.home.mode = ""
	g.flow.daily_active = false
	g.paused = false
	_check(g.game.start(), "PVE battle started")
	for step in 300:
		g.game.step()
		if step == 40:
			for f in g.game.fighters:
				if f.side == 0 and f.company.routed < 0:
					if g.game.order(0, f.id, g.game.BATTLEFIELD.get_center() + Vector2(120, -40), false, -1):
						break
	g.battle_resume = Resume.new(pve_path)
	g.battle_resume.world_store = store
	_check(g.battle_resume.save_now(g), "PVE checkpoint saved")
	var retired_path := "user://test_battle_resume_retired_%d.json" % OS.get_process_id()
	var retired_checkpoint := Resume.new(retired_path)
	retired_checkpoint._store.write_data(g.battle_resume._store.read_data())
	retired_checkpoint = Resume.new(retired_path)
	retired_checkpoint.world_store = Store.new("")
	retired_checkpoint.world_store._write(0, JSON.stringify({"version": 4, "owner": [0]}))
	retired_checkpoint.tick(g3, 0)
	_check(not retired_checkpoint.prompt_open and not retired_checkpoint.has_pending() and retired_checkpoint.world_store.read_slot(0).status == "retired", "retired PVE checkpoint is discarded before showing resume prompt")
	_check(retired_checkpoint._store.read_data().is_empty(), "retired battle checkpoint data cleared")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(retired_path))

	var g4 = _new_scene()
	g4.home.notice_open = false
	g4.battle_resume = Resume.new(pve_path)
	g4.battle_resume.world_store = store
	_check(g4.battle_resume.prompt_open, "PVE prompt opens after simulated reload")
	g4._command("resume_battle_go")
	for i in 800:
		g4.battle_resume.tick(g4, 0.016)
		if not g4.battle_resume.fast_forwarding:
			break
	_check(not g4.battle_resume.fast_forwarding and g4.world != null, "PVE resume completed with world restored: " + g4.battle_resume.last_error)
	_check(g4.game.has_method("realm_result") and g4.game.realm == g4.world.r, "resumed PVE battle linked to realm")
	_check(_fingerprint(g4.game) == _fingerprint(g.game), "PVE resumed fingerprint matches live")

	for step in 30000:
		if g.game.phase != "battle": break
		g.game.step()
	for step in 30000:
		if g4.game.phase != "battle": break
		g4.game.step()
	_check(g.game.phase == "result" and g4.game.phase == "result", "both PVE battles reached result")
	_check(g.game.outcome == g4.game.outcome and g.game.tick == g4.game.tick, "PVE result tick and outcome match")
	_check(_fingerprint(g4.game) == _fingerprint(g.game), "PVE result fingerprints match")

	g._settle(int(g.game.outcome), false)
	g4._settle(int(g4.game.outcome), false)
	_check(JSON.stringify(g.world.r.owner) == JSON.stringify(g4.world.r.owner) \
		and JSON.stringify(g.world.r.money) == JSON.stringify(g4.world.r.money) \
		and JSON.stringify(g.world.r.army) == JSON.stringify(g4.world.r.army), "PVE settlement writes identical realm map")
	g4.battle_resume.tick(g4, 0.016)
	_check(not Resume.new(pve_path).prompt_open, "PVE settlement clears mid-battle checkpoint")

	var scenes := [g, g2, g3, g4]
	for scene in scenes:
		scene.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(pve_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	_check(scenes.all(func(scene): return not is_instance_valid(scene)), "all checkpoint scenes freed")
	print("Battle resume failures ", failures)
	quit(int(failures > 0))
