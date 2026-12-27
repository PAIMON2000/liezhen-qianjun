extends SceneTree

const Model = preload("res://src/campaign_model.gd")
const Renderer = preload("res://src/campaign_renderer.gd")

var failures := 0
var g

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL " + label)
	else:
		print("PASS ", label)

func _init() -> void:
	call_deferred("run")

func touch(at: Vector2, pressed: bool, id: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.position = g.to_global(at)
	event.index = id
	event.pressed = pressed
	root.push_input(event, true)

func move(at: Vector2, id: int = 0) -> void:
	var event := InputEventScreenDrag.new()
	event.position = g.to_global(at)
	event.index = id
	root.push_input(event, true)

func mouse_button(at: Vector2, button: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = g.to_global(at)
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)

func mouse_move(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = g.to_global(at)
	root.push_input(event, true)

func next_frame() -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

func tap(at: Vector2) -> void:
	touch(at, true)
	touch(at, false)
	await next_frame()

func free_cell(model, kind: int, rot: int = 0, near: Vector2i = Vector2i(12, 12)) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_dist := INF
	for x in model.COLS - model.footprint_of(kind, rot).x + 1:
		for y in model.ROWS - model.footprint_of(kind, rot).y + 1:
			var c := Vector2i(x, y)
			if model.placement_error(0, kind, c, -1, rot) != "": continue
			var d := Vector2(c - near).length_squared()
			if d < best_dist:
				best_dist = d
				best = c
	return best

func run() -> void:
	var model := Model.new(7)
	model.phase = "deploy"
	model.tiers = [3, 3]
	model.gold = [10000, 10000]
	var formations := {}
	for kind in model.cfg.units.size():
		var size: Vector2i = model.footprints[kind]
		var u: Dictionary = model.unit(kind)
		if size != Vector2i(int(u.count / u.files), int(u.files)) or size.x < 1 or size.y < 1:
			check(false, "footprint matches exact formation ranks and files for kind %d" % kind)
		formations[size] = true
	for size in [Vector2i(2, 6), Vector2i(2, 5), Vector2i(2, 4), Vector2i(2, 3), Vector2i(2, 2), Vector2i(1, 3), Vector2i(1, 2)]:
		check(formations.has(size), "roster includes formation " + str(size))

	var probe := Model.new(7)
	probe.phase = "deploy"
	probe.gold[0] = 1000
	var origin := Vector2i(5, 2)
	check(probe.buy(0, 3, origin) == "", "place archer for drift regression")
	var archer: Dictionary = probe.armies[0][0]
	for cycle in 3:
		for turn in 2: check(probe.rotate_company(0, archer.id) == "", "rotate archer")
		for turn in 2: check(probe.toggle_density(0, archer.id) == "", "change archer density")
		check(archer.cell == origin, "formation and rotation cycles preserve the placed cell")
	var guard_rot := 0
	model.rotate_company(0, -1)
	check(model.buy(0, 0, Vector2i(12, 12)) == "", "buy unrotated guard")
	var guard: Dictionary = model.armies[0][0]
	var old_center: Vector2 = model.center(0, 0, guard.cell)
	check(model.rotate_company(0, guard.id) == "", "rotate current company")
	check(model.company_size(guard) == Vector2i(5, 2), "2x5 becomes 5x2 after rotation")
	var rotated_center: Vector2 = model.center(0, 0, guard.cell, 1)
	check(absf(rotated_center.x - old_center.x) <= model.PITCH.x * 0.5 + 0.01 and absf(rotated_center.y - old_center.y) <= model.PITCH.y * 0.5 + 0.01, "rotation snaps box center within half a cell")
	var offsets: PackedVector2Array = model.formation_offsets(0, 1)
	var mean := Vector2.ZERO
	for p in offsets: mean += p
	mean /= offsets.size()
	check(mean.length() < 0.001, "rotated formation offsets stay centered")
	check(model.buy(0, 3, guard.cell) != "", "rotated footprint blocks overlap")
	model.phase = "battle"
	model.phase = "deploy"
	guard.round = model.round_no - 1
	check(not model.can_rotate_company(0, guard) and model.rotate_company(0, guard.id) != "", "historical company cannot rotate")

	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = Model.new(1221)
	root.add_child(g)
	for i in 4: await process_frame
	g.home.privacy_seen = true
	g.room.active = false
	g.game.phase = "deploy"
	g.game.tiers = [3, 3]
	g.game.gold = [5000, 5000]
	g.selected_kind = 1
	g.deploy_overview = true
	g.deploy_shift = 0.0
	g.deploy_zoom = 1.0
	g.deploy_center = g.game.deploy_bounds.get_center()
	g._resize()
	g._layout()
	await next_frame()

	# Tap to preview, tap preview to rotate, then buy.
	var target_cell := free_cell(g.game, 1, 0, Vector2i(12, 8))
	await tap(g.project(g.game.center(0, 1, target_cell, 0)))
	check(g.preview == target_cell, "tap creates placement preview")
	var preview_center: Vector2 = g.game.center(0, 1, g.preview, 0)
	await tap(g.project(preview_center))
	var rotated_preview: Vector2 = g.game.center(0, 1, g.preview, 1)
	check(g.placement_rot == 1 and absf(rotated_preview.x - preview_center.x) <= g.game.PITCH.x * 0.5 + 0.01 and absf(rotated_preview.y - preview_center.y) <= g.game.PITCH.y * 0.5 + 0.01, "second tap rotates preview around center")
	await g._command("buy")
	check(g.game.armies[0].size() == 1 and int(g.game.armies[0][0].get("rot", 0)) == 1, "buy rotated preview")
	await next_frame()
	var rotated_company: Dictionary = g.game.armies[0][0]
	var rotated_cell: Vector2i = rotated_company.cell
	var rotated_screen: Vector2 = g.project(g.game.center(0, 1, rotated_cell, 1))
	touch(rotated_screen, true)
	move(rotated_screen + Vector2(15, 0))
	check(g.moving_id == rotated_company.id and g.grab_delta.length() < 0.01, "rotated company drag uses its actual formation center")
	g.input.release(g, 0, rotated_screen, true)
	check(rotated_company.cell == rotated_cell, "canceling rotated company drag preserves its cell")

	# Drag to deploy. Select with the first tap and rotate with the second.
	g._command("kind_0")
	var drop_cell := free_cell(g.game, 0, 0, Vector2i(14, 18))
	var drop_screen: Vector2 = g.project(g.game.center(0, 0, drop_cell, 0))
	var card_screen: Vector2 = g.buttons.kind_0.get_center()
	var menu_screen: Vector2 = g.buttons.menu.get_center()
	var gold_before_drag: int = g.game.gold[0]
	touch(card_screen, true)
	move(menu_screen)
	check(g.gesture == "card" and g.moved and g.hover_cell == g.NO_CELL, "drag across menu keeps the card held")
	touch(menu_screen, true, 1)
	move(drop_screen, 1)
	check(g.gesture == "card" and g.touches.keys() == [0] and g.dialog == "", "second touch cannot cancel drag or activate menu")
	# Exercise each overlapping HUD hit area without depending on screen width
	# or on the renderer having already hidden the controls this frame.
	var overlay := Rect2(drop_screen - Vector2(8, 8), Vector2(16, 16))
	g.buttons["test_drag_overlay"] = overlay
	move(drop_screen)
	check(g.hover_cell == drop_cell, "button hit area does not block a valid drag preview")
	g.buttons.erase("test_drag_overlay")
	g.renderer.disabled_tools["test_drag_overlay"] = overlay
	move(drop_screen)
	check(g.hover_cell == drop_cell, "disabled tool does not block a valid drag preview")
	g.renderer.disabled_tools.erase("test_drag_overlay")
	g.renderer.deploy_panels.append(overlay)
	move(drop_screen)
	check(g.hover_cell == drop_cell and g.game.gold[0] == gold_before_drag, "panel does not block drag preview or spend gold")
	touch(drop_screen, false)
	touch(menu_screen, false, 1)
	g.renderer.deploy_panels.erase(overlay)
	await next_frame()
	check(g.game.armies[0].size() == 2 and g.game.gold[0] == gold_before_drag - g.game.price(0, 0) and g.dialog == "" and g.touches.is_empty(), "primary release deploys once through overlay while second touch is ignored")
	if g.game.armies[0].size() < 2:
		quit(1)
		return
	var placed: Dictionary = g.game.armies[0].back()
	var balance_after_drag: int = g.game.gold[0]
	card_screen = g.buttons.kind_0.get_center()
	touch(card_screen, true)
	move(drop_screen)
	touch(drop_screen, false)
	check(g.game.armies[0].size() == 2 and g.game.gold[0] == balance_after_drag, "overlapping formation rejects drop without spending gold")
	touch(card_screen, true)
	move(menu_screen)
	touch(menu_screen, false)
	check(g.game.armies[0].size() == 2 and g.dialog == "" and g.touches.is_empty(), "drop outside battlefield cancels without opening menu")
	touch(card_screen, true)
	move(drop_screen)
	g.input.release(g, 0, drop_screen, true)
	check(g.touches.is_empty() and g.gesture == "" and g.hover_cell == g.NO_CELL, "system cancel releases drag ownership")
	var zoom_before_pinch: float = g.deploy_zoom
	var center_before_pinch: Vector2 = g.deploy_center
	var ground_a: Vector2 = g.field.get_center() + Vector2(35, -20)
	var ground_b: Vector2 = ground_a + Vector2(25, 0)
	touch(ground_a, true)
	touch(ground_b, true, 1)
	move(ground_b + Vector2(20, 0), 1)
	check(g.gesture == "pinch" and g.deploy_zoom > zoom_before_pinch, "two fingers starting on open ground can still zoom")
	touch(ground_b + Vector2(20, 0), false, 1)
	touch(ground_a, false)
	g.deploy_zoom = zoom_before_pinch
	g.deploy_center = center_before_pinch
	g._layout()
	await next_frame()
	check(g.selected_id == -1, "dragged unit tracked without replacing start button")
	var size_before: Vector2i = g.game.company_size(placed)
	await tap(g.project(g.game.center(0, placed.kind, placed.cell, int(placed.get("rot", 0)))))
	check(g.selected_id == placed.id and g.game.company_size(placed) == size_before, "first tap after drag selects without rotating")
	await tap(g.project(g.game.center(0, placed.kind, placed.cell, int(placed.get("rot", 0)))))
	check(g.game.company_size(placed) == Vector2i(size_before.y, size_before.x), "second tap rotates placed unit")

	# Keyboard R rotates the selected company too.
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	g.input.handle(g, key)
	check(g.game.company_size(placed) == size_before, "R key rotates back")

	# Unwind a mixed draft without crossing an economy or round boundary.
	var edited_model = g.game
	var saved_army: Array = g.game.armies[0].duplicate(true)
	var saved_balance: int = g.game.gold[0]
	var destination := free_cell(g.game, placed.kind, 0, Vector2i(6, 12))
	var from_screen: Vector2 = g.project(g.game.center(0, placed.kind, placed.cell))
	var to_screen: Vector2 = g.project(g.game.center(0, placed.kind, destination))
	var zoom_before: float = g.deploy_zoom
	mouse_button(from_screen, MOUSE_BUTTON_LEFT, true)
	mouse_move(to_screen)
	mouse_button(to_screen, MOUSE_BUTTON_RIGHT, true)
	mouse_button(to_screen, MOUSE_BUTTON_RIGHT, false)
	mouse_button(to_screen, MOUSE_BUTTON_WHEEL_UP, true)
	check(g.gesture == "reposition" and g.moving_id == placed.id and g.touches.has(-1) and g.deploy_zoom == zoom_before, "right click and wheel cannot interrupt mouse reposition")
	mouse_move(menu_screen)
	mouse_move(to_screen)
	mouse_button(to_screen, MOUSE_BUTTON_LEFT, false)
	check(placed.cell == destination and g.game.gold[0] == saved_balance, "left release after crossing UI moves selected company without spending")
	await next_frame()
	mouse_button(to_screen, MOUSE_BUTTON_LEFT, true)
	mouse_move(menu_screen)
	mouse_button(menu_screen, MOUSE_BUTTON_LEFT, false)
	check(placed.cell == destination and g.dialog == "" and g.touches.is_empty(), "invalid reposition leaves company in place and restores input")
	g._command("undo_recent")
	check(g.game.armies[0] == saved_army and g.game.gold[0] == saved_balance, "undo movement restores cell without gold")
	g._command("undo_recent")
	check(g.game.company_size(g.game.armies[0].back()) != size_before, "undo keyboard rotation")
	g._command("undo_recent")
	check(g.game.armies[0] == saved_army, "undo tap rotation")
	g.game.round_no += 1
	check(g.options.recent_edit(g.game).is_empty(), "draft history cannot cross rounds")
	g.game.round_no -= 1
	g._command("undo_recent")
	check(g.game.armies[0].size() == 1, "undo second purchase")
	g._command("undo_recent")
	g._command("undo_recent")
	check(g.game.armies[0].is_empty() and g.game.gold[0] == 5000, "two purchases refunded exactly once")
	edited_model.armies[0].assign(saved_army)
	edited_model.gold[0] = saved_balance
	placed = edited_model.armies[0].back()

	# Enemy red, historical yellow, fresh green foot rings and locked history drag.
	check(g.renderer.deploy_foot_color(g, 0, placed) == Renderer.FOOT_NEW, "fresh unit has green feet")
	check(g.game.buy(1, 1, Vector2i(3, 6)) == "", "place enemy company")
	check(g.renderer.deploy_foot_color(g, 1, g.game.armies[1][0]) == Renderer.FOOT_ENEMY, "enemy unit has red feet")
	placed.round = 0
	check(g.renderer.deploy_foot_color(g, 0, placed) == Renderer.FOOT_OLD, "historical unit has yellow feet")
	g.selected_id = -1
	g.deploy_overview = true
	g.deploy_zoom = 1.0
	g.deploy_center = g.game.deploy_bounds.get_center()
	g._layout()
	await process_frame
	var locked_cell: Vector2i = placed.cell
	var locked_screen: Vector2 = g.project(g.game.center(0, placed.kind, placed.cell, int(placed.get("rot", 0))))
	var dest_screen := locked_screen + Vector2(90, 0)
	touch(locked_screen, true)
	move(dest_screen)
	touch(dest_screen, false)
	await process_frame
	check(placed.cell == locked_cell, "historical yellow unit cannot be dragged")

	# Actual standard AI entry enables merged deployment; soldier coordinates remain replayable.
	var merged := Model.new(99)
	g.options.configure_ai(merged, false)
	merged.phase = "deploy"
	merged.tiers = [3, 3]
	merged.gold = [5000, 5000]
	g.game = merged
	g._clear_selection()
	g.deploy_center = merged.deploy_bounds.get_center()
	g._layout()
	await next_frame()
	check(merged.deployment_tile() == Vector2i(4, 4) and merged.PITCH * Vector2(merged.deployment_tile()) == Vector2(64, 64), "merged tile is square")
	check(merged.deployment_grid() == Vector2i(9, 14), "expand each side by three square tiles at the rear and flanks")
	var original := Model.new(99)
	original.set_arena_offset(merged.arena_offset)
	for side in 2:
		var before := original.zone(side)
		var after := merged.zone(side)
		check(after.size == before.size + Vector2(192, 384) and is_equal_approx(after.position.y, before.position.y - 192) and is_equal_approx(after.end.y, before.end.y + 192), "both flanks extend by 192 world units")
		check(is_equal_approx(after.end.x, before.end.x) if side == 0 else is_equal_approx(after.position.x, before.position.x), "frontline remains fixed")
	var spread_offsets := merged.formation_offsets(0)
	check(is_equal_approx(spread_offsets[0].distance_to(spread_offsets[1]), 24.0), "default infantry spacing is twenty-four")
	var cavalry_offsets := merged.formation_offsets(4)
	check(is_equal_approx(cavalry_offsets[0].distance_to(cavalry_offsets[1]), 22.0), "default cavalry spacing is twenty-two")
	var historical := Model.new(99)
	historical.use_deployment_layout(Model.EXPANDED_LAYOUT)
	var historic_offsets := historical.formation_offsets(0)
	check(historical.deployment_grid() == merged.deployment_grid() and is_equal_approx(historic_offsets[0].distance_to(historic_offsets[1]), 20.0), "previous expanded records retain twenty-unit spacing")
	var formations_fit := true
	for kind in merged.cfg.units.size():
		for rot in 2:
			for density in 2:
				var half_span := Vector2(merged.deployment_tiles(kind, rot, density) * merged.deployment_tile()) * merged.PITCH * 0.5
				for side in 2:
					for offset in merged.formation_offsets(kind, rot, density, side):
						if not Rect2(-half_span, half_span * 2).grow(-4.6).has_point(offset):
							formations_fit = false
	check(formations_fit, "all normal unit formations fit their reserved tiles after spreading")
	var contact_image: Image = g.renderer.contact_shadow_texture().get_image()
	check(contact_image.get_pixel(0, 0).a == 0.0 and contact_image.get_pixel(16, 6).a > 0.25, "rounded shadow fades at the corners")
	var foot: Vector2i = g.pixels.ground_contact(0)
	check(foot.x > 0 and foot.y < 64 and foot.y - foot.x < 32, "infantry shadow measures the actual narrow foot contact")
	var shadow: Rect2 = g.renderer.ground_shadow_rect(g, Vector2(150, 140), 0, 20.0, false)
	var reverse_shadow: Rect2 = g.renderer.ground_shadow_rect(g, Vector2(150, 140), 0, 20.0, true)
	check(shadow.size == reverse_shadow.size and shadow.size.x > shadow.size.y and shadow.get_center().y > 140.0 and absf((shadow.get_center().x + reverse_shadow.get_center().x) * 0.5 - 150.0) <= 1.0 / g.scale.x, "shadow stays at the feet and mirrors with the sprite")
	var previous_zoom: float = g.deploy_zoom
	g.deploy_zoom = g.camera.default_deploy_zoom(g)
	var initial_view: Rect2 = g.camera.deploy_view(g)
	check(initial_view.position.x > merged.zone(0).position.x and initial_view.end.x < merged.zone(1).end.x and initial_view.position.y > merged.zone(0).position.y and initial_view.end.y < merged.zone(0).end.y, "default camera hides both rear and both flank boundaries")
	g.deploy_zoom = previous_zoom
	for kind in [0, 4, 6]:
		var count := 2 if kind == 0 else 1
		for rot in 2:
			var tiles := merged.deployment_tiles(kind, rot)
			check(tiles == (Vector2i(count, 1) if rot else Vector2i(1, count)), "merged tile count kind %d rot %d" % [kind, rot])
			for side in 2:
				var cell := merged.snap_cell(side, kind, merged.zone(side).get_center(), rot)
				var layout: Dictionary = g.renderer.deploy_layout(g, kind, side, cell, rot)
				var expected := merged.formation_offsets(kind, rot, 0, side)
				var same: bool = layout.points.size() == expected.size()
				for i in expected.size():
					var offset := expected[i] * (1 if side == 0 else -1)
					same = same and layout.points[i].is_equal_approx(g.project(merged.center(side, kind, cell, rot) + offset))
				var screen_tile: Vector2 = layout.area.size / Vector2(layout.size)
				check(same and layout.size == tiles and screen_tile.is_equal_approx(Vector2(64, 64) * g._deploy_scale()), "preview uses square tiles kind %d rot %d side %d" % [kind, rot, side])
				var edge := merged.snap_cell(side, kind, merged.zone(side).end, rot)
				check(Rect2i(Vector2i.ZERO, merged.GRID).encloses(merged.deployment_rect(kind, edge, rot)), "merged edge stays inside zone")
	var extension := merged.legacy_cell_offset(0)
	var large := Vector2i(9, 9) + extension
	check(merged.buy(0, 0, large) == "", "buy two-tile vertical formation")
	var big: Dictionary = merged.armies[0][0]
	check(merged.company_rect(big) == Rect2i(Vector2i(8, 8) + extension, Vector2i(4, 8)), "two complete vertical square tiles are reserved")
	var padding_point := merged.zone(0).position + (Vector2(8.5, 8.5) + Vector2(extension)) * merged.PITCH
	check(merged.company_at(0, padding_point) == big.id, "padding is part of placement hit area")
	check(merged.placement_error(0, 6, Vector2i(9, 13) + extension, -1, 1) == "方阵重叠", "a square within a large formation is blocked")
	check(merged.placement_error(0, 6, Vector2i(13, 9) + extension) == "", "adjacent merged tile is available")
	var legacy := {"kind": 6, "cell": Vector2i(11, 10)}
	check(merged.company_rect(legacy) == Rect2i(8, 8, 8, 4), "old unaligned formation reserves complete squares")
	check(merged.placement_error(0, 0, large + Vector2i.ONE) != "", "unaligned formation is rejected")
	check(merged.rotate_company(0, big.id) == "" and merged.company_rect(big).size == Vector2i(8, 4), "rotate reserves horizontal square tiles")
	check(merged.rotate_company(0, big.id) == "" and big.cell == large, "rotate back restores merged anchor")
	g._command("kind_6")
	var small := Vector2i(13, 17) + extension
	var target: Vector2 = g.project(merged.center(0, 6, small))
	await tap(target)
	check(g.preview == small, "tap snaps to a merged tile")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/deploy_square_preview.png")
	g.input.density_preview(g)
	check(merged.deployment_tiles(6, 0, 1) == Vector2i.ONE and merged.deployment_tiles(0, 0, 1) == Vector2i(1, 3), "sparse formations reserve enough square tiles")
	g.input.density_preview(g)
	check(g.preview == small and g.placement_density == 0, "density cycle restores merged preview anchor")
	await g._command("buy")
	check(merged.armies[0].size() == 2 and merged.company_rect(merged.armies[0].back()).size == Vector2i(4, 4), "confirm occupies a single square tile")
	var drag_cell := Vector2i(5, 21) + extension
	var drag_target: Vector2 = g.project(merged.center(0, 0, drag_cell))
	touch(g.buttons.kind_0.get_center(), true)
	move(drag_target)
	check(g.hover_cell == drag_cell, "drag preview snaps to merged tiles")
	touch(drag_target, false)
	await next_frame()
	check(merged.armies[0].size() == 3 and merged.armies[0].back().cell == drag_cell, "drag release commits the displayed merged placement")

	# Online draft wire format carries optional rotation in canonical battle cells.
	const Versus = preload("res://src/versus.gd")
	var peer := Versus.new(0, [0, 0], 321, 0, false)
	peer.battle.phase = "deploy"
	peer.battle.tiers = [3, 3]
	check(peer._apply(1, {"sold": -1, "tier": 3, "units": [[0, 5, 5, 1]]}), "apply rotated plan over wire")
	var wire_company: Dictionary = peer.battle.armies[1][0]
	check(int(wire_company.get("rot", 0)) == 1 and wire_company.cell == Vector2i(5, 5), "wire rotation keeps canonical cell coordinates")
	check(not peer._apply(1, {"sold": -1, "tier": 3, "units": [[1, 4, 16, 2]]}), "reject invalid rotation value on wire")

	# Simulation spawn matches rotated formation offsets.
	var sim_model := Model.new(99)
	sim_model.phase = "deploy"
	sim_model.tiers = [3, 3]
	sim_model.gold = [5000, 5000]
	sim_model.buy(0, 0, Vector2i(16, 10), 1)
	sim_model.buy(1, 4, Vector2i(3, 10), 1)
	check(sim_model.start(), "start battle with rotated companies")
	for side in 2:
		var company: Dictionary = sim_model.armies[side][0]
		var f: Dictionary = sim_model.fighter(company.id)
		var c_axis: Vector2 = f.company.axis
		var expected_offsets: PackedVector2Array = sim_model.formation_offsets(company.kind, int(company.get("rot", 0)))
		var spawn_center: Vector2 = sim_model.center(side, company.kind, company.cell, int(company.get("rot", 0)))
		var matches := true
		for i in expected_offsets.size():
			if f.company.men[i].pos.distance_to(spawn_center + Vector2(expected_offsets[i].x * c_axis.x, expected_offsets[i].y * c_axis.x)) > 0.01:
				matches = false
		check(matches, "simulation spawns rotated offsets for side %d" % side)

	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/deploy_rotation_check.png")
	print("Deploy rotation check failures: ", failures)
	if g.sound != null:
		g.sound.muted = true
		for voice in g.sound._voices:
			voice.stop()
		for player in g.sound._music:
			player.stop()
	g.queue_free()
	for i in 4: await process_frame
	await create_timer(0.15).timeout
	quit(1 if failures else 0)
