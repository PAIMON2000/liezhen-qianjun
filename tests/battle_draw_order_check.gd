extends SceneTree

const Scene = preload("res://skins/golden_plain.tscn")
const CampaignView = preload("res://src/campaign.gd")
const Pixels = preload("res://src/pixel_units.gd")
const Feedback = preload("res://src/battle_feedback.gd")

var failures := 0
var g
var recorder

class PaintRecorder extends Pixels:
	var calls: Array = []
	func _init():
		super(false)
	func paint(node: Node2D, at: Vector2, kind: int, side: int, extent: float, left = false, tint = Color.WHITE, pose = -1):
		calls.append({"at": at, "kind": kind, "side": side, "alpha": tint.a, "pose": pose})

class SabreAnchorProbe extends Feedback:
	var anchors: Array[Vector2] = []
	func _draw_atlas_strike(_g, f: Dictionary, _m, at: Vector2, _size: float, _facing: int, _age: float) -> void:
		if f.company.kind == "rider": anchors.append(at)

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func _capture_pair(upper, lower, dead) -> Vector3i:
	recorder.calls.clear()
	g.queue_redraw()
	await process_frame
	await process_frame
	var found_upper = -1
	var found_lower = -1
	var found_dead = -1
	for i in recorder.calls.size():
		var c = recorder.calls[i]
		if c["at"].distance_to(g.project(upper.pos)) < 1.0: found_upper = i
		if c["at"].distance_to(g.project(lower.pos)) < 1.0: found_lower = i
		if c["at"].distance_to(g.project(dead.pos)) < 1.0: found_dead = i
	return Vector3i(found_upper, found_lower, found_dead)

func run() -> void:
	var rows = [[1, 30.0, 5, null], [1, 10.0, 9, null], [0, 50.0, 2, null], [2, 5.0, 1, null], [1, 10.0, 3, null]]
	rows.sort_custom(CampaignView._compare_soldier_draw)
	check(rows.map(func(r): return r[2]) == [2, 3, 9, 5, 1], "comparator orders corpses, depth, tie-break and highlighted actors")

	g = Scene.instantiate()
	root.add_child(g)
	for i in 4:
		await process_frame
	g.game = g.Model.new(1221)
	g.game.features = null
	g.game.phase = "deploy"
	g.game.versus = true
	g.game.gold = [5000, 5000]
	for side in 2:
		for i in 4:
			var kind = [0, 1, 3, 4][i % 4]
			g.game.buy(side, kind, Vector2i(4 + 4 * i, 5 + 4 * side))
	check(g.game.start(), "start battle")
	g.game.policies_enabled = false
	g._layout()
	g._fit(g.FULL_VIEW)
	g.flags_visible = false
	recorder = PaintRecorder.new()
	recorder.factions = g.pixels.factions.duplicate()
	g.pixels = recorder

	var men = g.game.sim.men
	for m in men:
		m.pos = Vector2(-1000 - m.id * 5, -1000)
	var upper = men[20]
	var lower = men[3]
	var dead = men[10]
	g.set_process(false)
	upper.pos = g.unproject(g.field.get_center() + Vector2(0, -40))
	lower.pos = g.unproject(g.field.get_center() + Vector2(0, 40))
	dead.pos = g.unproject(g.field.get_center() + Vector2(0, 80))
	dead.hp = 0
	dead.died = g.game.sim.tick

	var order := await _capture_pair(upper, lower, dead)
	check(order.x >= 0 and order.y >= 0 and order.z >= 0, "recorder captured test soldiers")
	check(order.x < order.y and order.z < order.x,
		"lower soldier draws above upper soldier and corpse underneath (upper=%d lower=%d dead=%d)" % [order.x, order.y, order.z])

	upper.pos = g.unproject(g.field.get_center() + Vector2(0, 60))
	order = await _capture_pair(upper, lower, dead)
	check(order.x > order.y, "draw order follows position swap (upper=%d lower=%d)" % [order.x, order.y])

	g.game.policies_enabled = true
	upper.pos = g.unproject(g.field.get_center() + Vector2(0, -40))
	order = await _capture_pair(upper, lower, dead)
	check(order.x >= 0 and order.x < order.y, "policy paint path uses the same depth order (%d < %d)" % [order.x, order.y])

	# Persistent corpses are temporarily disabled: bodies vanish after the fall
	# animation, while living soldiers keep their normal depth order.
	g.game.policies_enabled = false
	upper.pos = g.unproject(g.field.get_center() + Vector2(-40, -60))
	dead.pos = g.unproject(g.field.get_center() + Vector2(45, 10))
	dead.died = g.game.sim.tick - g.Pixels.Frames.FALL_TICKS - 1
	var after_fall := await _capture_pair(upper, lower, dead)
	check(after_fall.z < 0 and after_fall.x >= 0, "fallen soldier leaves no body after the fall animation")
	dead.died = g.game.sim.tick - g.game.sim.hz * 10
	after_fall = await _capture_pair(upper, lower, dead)
	check(after_fall.z < 0, "no corpse or blood mark returns later")
	g.game.policies_enabled = true
	after_fall = await _capture_pair(upper, lower, dead)
	check(after_fall.z < 0 and after_fall.x >= 0, "policy paint path also leaves no corpse")
	g.game.policies_enabled = false
	dead.hp = 1.0

	# Pure view hit flinch changes render offset only and expires after 4 ticks.
	var saved_pos: Vector2 = upper.pos
	upper.hit = g.game.sim.tick
	var r_now: Vector2 = g.renderer._hit_view_offset(g.game.sim.tick, upper, 20.0)
	var r_next: Vector2 = g.renderer._hit_view_offset(g.game.sim.tick + 1, upper, 20.0)
	var r_end: Vector2 = g.renderer._hit_view_offset(g.game.sim.tick + 4, upper, 20.0)
	check(r_now.length() > r_next.length() and r_end.is_zero_approx() and upper.pos.is_equal_approx(saved_pos),
		"view hit flinch decays in four ticks without moving simulation position")
	recorder.calls.clear()
	g.queue_redraw()
	await process_frame
	await process_frame
	check(recorder.calls.size() > 0 and upper.pos.is_equal_approx(saved_pos), "battle board draw with active hit flinch runs cleanly")

	# Continuous 60 fps strike lunge moves drawn pixels smoothly and expires at 5 ticks.
	var sim_now = g.game.sim
	var saved_swing: int = upper.swing
	var saved_face: Vector2 = upper.face
	upper.swing = sim_now.tick
	upper.face = Vector2.RIGHT
	var lunge_mid: Vector2 = g.renderer._swing_motion_offset(g, upper, {"ranged": false}, 20.0, float(sim_now.tick) + 1.25)
	var lunge_end: Vector2 = g.renderer._swing_motion_offset(g, upper, {"ranged": false}, 20.0, float(sim_now.tick) + 5.0)
	check(lunge_mid.x > 0.0 and lunge_end.is_zero_approx() and upper.pos.is_equal_approx(saved_pos),
		"continuous melee lunge thrusts forward and decays without touching m.pos")
	var shot_recoil: Vector2 = g.renderer._swing_motion_offset(g, upper, {"ranged": true, "kind": "archer"}, 20.0, float(sim_now.tick) + 1.25)
	check(shot_recoil.x < 0.0, "ranged release recoils backward in view only")
	g.paused = true
	check(is_equal_approx(g.camera.render_tick(g), float(sim_now.tick)), "render_tick freezes at exact sim tick when paused")
	g.paused = false
	upper.swing = saved_swing
	upper.face = saved_face

	# Charging riders shift by wedge, lunge and flinch offsets; their slash FX
	# must use the exact drawn sprite anchor rather than the raw m.pos projection.
	var rider_man = null
	for m in men:
		if m.hp > 0 and g.game.fighters[m.unit].company.kind == "rider":
			rider_man = m
			break
	if rider_man != null:
		var rf = g.game.fighters[rider_man.unit]
		rider_man.pos = g.unproject(g.field.get_center() + Vector2(-60, -10))
		rf.company.center = rider_man.pos
		rf.company.charging = true
		rf.company.routed = -1
		rider_man.face = Vector2.RIGHT
		rider_man.velocity = Vector2.RIGHT * 60.0
		rider_man.moving = true
		rider_man.run_up = g.game.sim.RUN_UP
		rider_man.swing = g.game.sim.tick
		rider_man.hit = g.game.sim.tick
		g.game.phase = "battle"
		g.paused = true
		var saved_effects = g.effects
		var probe_fx := SabreAnchorProbe.new()
		g.effects = probe_fx
		probe_fx._track_charging(g.game.sim, true)
		recorder.calls.clear()
		g.queue_redraw()
		await process_frame
		await process_frame
		var sprite_at := Vector2.ZERO
		for c in recorder.calls:
			if c["kind"] == rf.kind and c["side"] == rf.side and c["alpha"] > 0.95:
				if probe_fx.anchors.has(c["at"]):
					sprite_at = c["at"]
		var matched := probe_fx.anchors.size() > 0 and sprite_at != Vector2.ZERO
		check(matched, "sabre slash anchors to the drawn rider sprite position, not un-offset m.pos")
		var raw_at: Vector2 = g.project(rider_man.pos)
		check(probe_fx.anchors.size() > 0 and probe_fx.anchors[0].distance_to(raw_at) > 1.0,
			"regression fixture has non-zero rider view offset")
		g.effects = saved_effects
		g.paused = false

	# Deploy preview draws formation icons from back rank to front rank (top to bottom).
	g.game = g.Model.new(77)
	g.game.features = null
	g.game.phase = "deploy"
	g.game.gold = [5000, 5000]
	g.game.buy(0, 0, Vector2i(4, 8))
	g._layout()
	g.deploy_overview = false
	g._dispatch("deploy_view")
	recorder.calls.clear()
	g.queue_redraw()
	await process_frame
	await process_frame
	var ys: Array = []
	for c in recorder.calls:
		if c["kind"] == 0 and c["side"] == 0 and g.field.has_point(c["at"]):
			ys.append(c["at"].y)
	var sorted_ys = ys.duplicate()
	sorted_ys.sort()
	var expected: int = g.renderer.deploy_layout(g, 0, 0, Vector2i(4, 8)).points.size()
	check(expected >= 8 and ys.size() == expected and ys == sorted_ys, "deploy formation draws rows top to bottom (%d icons)" % ys.size())

	print("FAILURES ", failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)
