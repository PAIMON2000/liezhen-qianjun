extends SceneTree

const Scene = preload("res://skins/golden_plain.tscn")
const Pixels = preload("res://src/pixel_units.gd")
const UnitBook = preload("res://src/unit_book.gd")

class PaintProbe extends Pixels:
	var calls: Array = []
	func _init():
		super(false)
	func paint(node: Node2D, at: Vector2, kind: int, side: int, extent: float, left = false, tint = Color.WHITE, pose = -1):
		calls.append({"at": at, "kind": kind, "side": side, "extent": extent})
		super(node, at, kind, side, extent, left, tint, pose)

class BookProbe extends UnitBook:
	var calls: Array = []
	func portrait(g, kind: int, at: Vector2, extent: float, away := false, slot := -1, special := ""):
		calls.append({"at": at, "kind": kind, "extent": extent, "special": special})
		super(g, kind, at, extent, away, slot, special)

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if ok: print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func shot(name: String) -> void:
	if "--shots" not in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.work/unit_scale_%s_%d.png" % [name, root.size.x])

func run() -> void:
	var g = Scene.instantiate()
	g.career = preload("res://src/career.gd").new("")
	g.sound.muted = true
	root.add_child(g)
	for i in 5: await process_frame
	g.set_process(false)
	var model = g.Model.new(42, true)
	model.phase = "deploy"
	model.factions = [0, 0]
	model.versus = true
	model.gold = [5000, 5000]
	model.tiers = [3, 3]
	model.features = null
	for side in 2:
		for kind in [0, 4, 6]:
			var best_cell := Vector2i(-1, -1)
			var best_distance := INF
			for y in range(model.ROWS):
				for x in range(model.COLS):
					var cell := Vector2i(x, y)
					if model.placement_error(side, kind, cell).is_empty():
						var center: Vector2 = model.center(side, kind, cell)
						var distance: float = center.distance_squared_to(model.board.get_center())
						if distance < best_distance:
							best_distance = distance
							best_cell = cell
			check(best_cell.x >= 0 and model.buy(side, kind, best_cell).is_empty(), "fixture places kind %d" % kind)
	g.game = model
	g.room.active = false
	g.flow.daily_active = true
	g.dialog = ""
	g.selected_kind = 0
	var probe := PaintProbe.new()
	g.pixels = probe
	probe.matchup(0, 0)
	g._fit()
	g._layout()
	g.queue_redraw()
	for i in 3: await process_frame
	for kind in [0, 4, 6]:
		var card: Rect2 = g.buttons.get("kind_%d" % kind, Rect2())
		var calls := probe.calls.filter(func(c): return c.kind == kind and card.has_point(c.at))
		check(not calls.is_empty() and calls.all(func(c): return is_equal_approx(c.extent, Pixels.CARD_EXTENT)), "recruit card uses shared native frame extent for kind %d" % kind)
	var field_extent: float = Pixels.FIELD_EXTENT * g._unit_scale()
	for kind in [0, 4, 6]:
		var calls := probe.calls.filter(func(c): return c.kind == kind and g.field.has_point(c.at))
		check(not calls.is_empty() and calls.all(func(c): return is_equal_approx(c.extent, field_extent)), "deployed unit shares field scale for kind %d" % kind)
	await shot("recruits")
	var book := BookProbe.new()
	g.book = book
	book.open(model, 0, 4)
	g.dialog = "book"
	g.queue_redraw()
	for i in 3: await process_frame
	var compare := book.calls.filter(func(c): return g.buttons.book_side_0.has_point(c.at) or g.buttons.book_side_1.has_point(c.at))
	check(compare.size() >= 2 and compare.all(func(c): return is_equal_approx(c.extent, compare[0].extent)), "both book comparison slots use an identical scale")
	var roster := book.calls.filter(func(c): return c.special == "" and g.buttons.get("book_pick_%d" % c.kind, Rect2()).has_point(c.at))
	check(roster.size() >= 7 and roster.all(func(c): return is_equal_approx(c.extent, roster[0].extent)), "book roster uses an identical scale for all ordinary units")
	await shot("book")
	g.dialog = ""
	var before: Vector2 = g.project(model.board.get_center())
	var deploy_scale: float = g._deploy_scale()
	var deploy_unit_scale: float = g._unit_scale()
	check(model.start(), "battle starts with infantry, cavalry and artillery")
	g.camera.begin_battle(g)
	g._layout()
	check(is_equal_approx(g._battle_scale(), deploy_scale) and is_equal_approx(g._unit_scale(), deploy_unit_scale), "deploy to battle preserves native pixel pitch")
	check(g.project(model.board.get_center()).is_equal_approx(before), "deployment and combat preserve projected position")
	g._zoom(1.2, g.field.get_center())
	check(is_equal_approx(g._unit_scale() / deploy_unit_scale, g._battle_scale() / deploy_scale), "battle units zoom in the same ratio as the ground")
	probe.calls.clear()
	g.queue_redraw()
	for i in 3: await process_frame
	for kind in [0, 4, 6]:
		var calls := probe.calls.filter(func(c): return c.kind == kind and g.field.has_point(c.at))
		check(not calls.is_empty() and calls.all(func(c): return is_equal_approx(c.extent, Pixels.FIELD_EXTENT * g._unit_scale())), "battle uses shared field scale for kind %d" % kind)
	await shot("battle")
	g.queue_free()
	await process_frame
	print("Unit scale failures ", failures)
	quit(int(failures > 0))
