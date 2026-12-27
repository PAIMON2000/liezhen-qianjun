extends "res://tests/campaign_touch.gd"

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	for i in 4: await process_frame
	var model = g.game
	model.features = null
	model.phase = "deploy"
	model.versus = true
	model.gold = [5000, 5000]
	for side in 2:
		for i in model.MAX_COMPANIES:
			var kind = [0, 1, 3][i % 3]
			var cell := Vector2i(-1, -1)
			for y in model.ROWS - model.footprint_of(kind, 0).y + 1:
				for x in model.COLS - model.footprint_of(kind, 0).x + 1:
					if model.placement_error(side, kind, Vector2i(x, y)) == "":
						cell = Vector2i(x, y)
						break
				if cell.x >= 0: break
			check(model.buy(side, kind, cell) == "", "place full roster")
	check(model.start(), "start full roster")
	g._layout()
	var frame: Rect2 = g.camera.formation_bounds(g)
	g._fit(g._initial_zoom(), true)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.flags_visible and g.flags.is_empty(), "flags hidden by default after engagement")
	var stack_key := "stack_%d" % model.fighters[0].id
	await button(stack_key)
	check(g.renderer.card_hint == model.unit(model.fighters[0].kind).name and g.renderer.card_hint_left > 0, "stack tap shows unit name")
	var card_key := "company_%d" % model.fighters[0].id
	await button(card_key)
	check(g.selected_id == model.fighters[0].id and g.renderer.card_hint_left > 0 and g.renderer.card_hint == model.unit(model.fighters[0].kind).name, "company tap selects and shows unit name")
	check(g.UI.content_bounds(g.w, g.h).encloses(g.renderer.card_hint_box(g)), "name stays in safe area")
	await button(stack_key)
	var routed = model.fighters[0].company
	routed.routed = model.sim.tick
	g.selected_id = -1
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	var read_only := "unit_name_%d" % model.fighters[0].id
	var stamina = model.cp.duplicate()
	await button(read_only)
	check(g.selected_id == -1 and model.cp == stamina and g.renderer.card_hint_left > 0 and g.renderer.card_hint == model.unit(model.fighters[0].kind).name, "routed card still identifies the unit without selecting")
	routed.routed = -1
	g.renderer.close_stack()
	g.renderer.tick_card_hint(g, 2.0)
	check(g.renderer.card_hint_left == 0, "unit name expires even when paused")
	g.selected_id = -1
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("toggle_flags")
	check(g.flags_visible, "player can show flags after engagement")
	var screen_frame := Rect2(g.project(frame.position), g.project(frame.end) - g.project(frame.position))
	var clear_view: Rect2 = g.camera.command_frame(g)
	check(clear_view.grow(0.1).encloses(screen_frame) and screen_frame.get_center().is_equal_approx(clear_view.get_center()), "near view frames visible companies")
	check(screen_frame.end.x < g.buttons.tools_fold.position.x, "formations clear expanded ribbon")
	check(not g.flags.is_empty() and g.locators.is_empty(), "near view fits full roster")
	_check_uniform_flags("near view shares one flag size")
	_check_placement()
	for f in model.fighters:
		if g.flags.has(f.id): continue
		var box := Rect2(g.project(f.company.center) - Vector2(20, 13), Vector2(40, 26))
		check(not g.field.encloses(box) or not g._flag_fits(box, g.renderer._battle_obstacles(g)) or box.grow(13).intersects(_corner()) or box.intersects(g.renderer.stamina_bounds(g)) or box.intersects(g._reserved_overlay()), "only obscured anchors can hide %s" % box)
	var concealed = model.fighters.back().company
	var original_center: Vector2 = concealed.center
	concealed.concealed = true
	var visible_frame: Rect2 = g.camera.formation_bounds(g)
	concealed.center = model.BATTLEFIELD.end
	check(g.camera.formation_bounds(g) == visible_frame, "hidden enemy position does not influence framing")
	concealed.center = original_center
	concealed.concealed = false
	var focus: Vector2 = g.field.get_center() + Vector2(12, 4)
	var world_point: Vector2 = g.unproject(focus)
	var initial_zoom: float = g.zoom
	var initial_cp = model.cp.duplicate()
	wheel(focus, MOUSE_BUTTON_WHEEL_UP)
	check(g.zoom > initial_zoom and g.unproject(focus).is_equal_approx(world_point), "near view wheel zoom preserves focus")
	wheel(focus, MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(g.zoom, initial_zoom), "manual zoom restores near level")
	var pan_before: Vector2 = g.camera_pan
	g._pan(Vector2(19, 7))
	check(g.camera_pan.is_equal_approx(pan_before + Vector2(19, 7)) and model.cp == initial_cp, "near view permits manual pan")
	await switch_battle_view()
	check(g._overview_centered(), "overview resets fitted camera pan and zoom")
	await switch_battle_view()
	check(g.unproject(clear_view.get_center()).is_equal_approx(frame.get_center()), "near button refits visible formations")
	await switch_battle_view()
	await RenderingServer.frame_post_draw
	check(g.flags.size() == model.MAX_COMPANIES * 2, "every company has a flag")
	_check_uniform_flags("overview uses minimum flags")
	_check_placement()
	shot("flags_full")
	var ally = model.fighters[0]
	var enemy = model.fighters[model.MAX_COMPANIES]
	var cp = model.cp.duplicate()
	var compact: Rect2 = g.flags[enemy.id]
	check(not enemy.company.ranged, "inspect a melee enemy")
	await tap(compact.get_center())
	check(g.inspected_enemy == enemy.id and g.selected_id < 0, "inspect melee without ordering")
	await tap(compact.get_center())
	check(g.inspected_enemy < 0, "toggle enemy inspection")
	await tap(g.flags[ally.id].get_center())
	check(g.selected_id == ally.id, "switch to friendly flag")
	check(model.cp == cp, "inspection is free")
	enemy.company.concealed = true
	check(g._attack_at(compact.get_center()) < 0, "hidden target disabled before redraw")
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.flags.has(enemy.id) and not g.locators.has(enemy.id), "hide concealed enemy")
	enemy.company.concealed = false
	ally.company.charging = true
	check(g._company_state(ally) == "冲锋", "charge status")
	ally.company.charging = false
	ally.company.routed = model.sim.tick
	check(g._company_state(ally) == "溃退", "fleeing status")
	ally.company.routed = -1
	ally.company.morale = model.sim.shake
	check(g._company_state(ally) == "动摇", "morale warning at threshold")
	ally.company.concealed = true
	check(g._company_state(ally) == "隐形", "own hidden status")
	await button("toggle_flags")
	check(g.flags.is_empty() and g.selected_id == ally.id, "hide flags in overview without losing selection")
	g._fit(1.0)
	g._pan(g.field.get_center() - g.project(ally.company.center))
	await RenderingServer.frame_post_draw
	check(g.flags.is_empty(), "flags stay hidden after zooming in")
	var soldier = g.project(ally.company.men[0].pos)
	await tap(soldier)
	check(g.selected_id < 0, "tap a soldier to deselect without flags")
	await tap(soldier)
	check(g.selected_id == ally.id, "tap a soldier to select without flags")
	check(not g.chart_open, "minimap stays folded when zooming in")
	await button("toggle_flags")
	check(g.flags.has(ally.id) and g.selected_id == ally.id, "restore flags with the minimap folded")
	await button("mini_map")
	check(g._chart_visible(), "open minimap above the battlefield")
	await button("mini_map")
	check(model.cp == cp, "flag controls never spend command points")
	check(g.flags[ally.id].size.y > compact.size.y, "near view has room for morale")
	_check_uniform_flags("selected flag keeps the common size")
	_check_placement()
	shot("flags_near")
	# Crowd the top corner occupied by the platform menu; the left corner has no rail now.
	for x in [g.w - 15]:
		for f in model.fighters:
			f.company.center = g.unproject(g.field.position + Vector2(x, 15))
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		check(g.flags.is_empty(), "no displaced flags when centres are behind corner controls")
		_check_placement()
	for f in model.fighters:
		f.company.center = g.unproject(Vector2(g.w + 100, -100))
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.locators.size() == model.MAX_COMPANIES * 2, "every offscreen company gets a locator")
	var locator: Vector2 = g.locators.values()[0]
	await button("toggle_flags")
	check(g.locators.is_empty() and g.flags.is_empty() and g._locator_at(locator) == -1, "hidden flags also hide and disable offscreen locators")
	await button("toggle_flags")
	check(g.locators.size() == model.MAX_COMPANIES * 2, "restoring flags restores offscreen locators")
	shot("offscreen_shields")
	for at in g.locators.values():
		check(not _corner().grow(20).has_point(at), "locator avoids platform menu")
		check(not g.renderer.battle_score_bounds(g).grow(20).has_point(at), "locator clears standards")
		for box in g.buttons.values():
			check(not box.has_point(at), "locator clears controls")
		for other in g.locators.values():
			if at != other: check(at.distance_to(other) >= 32, "locator spacing")
	model.phase = "deploy"
	g._command("start")
	await RenderingServer.frame_post_draw
	check(model.phase == "battle" and g.flags_visible, "same match preserves the player’s banner setting")
	g.queue_free()
	await create_timer(0.2).timeout
	print("Battle flags ", root.size, " failures ", failures)
	quit(int(failures > 0))

func _corner() -> Rect2:
	return Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)

func _check_uniform_flags(label: String) -> void:
	check(not g.flags.is_empty(), label + " visible")
	var sizes := [Vector2(40, 22), Vector2(16, 26), Vector2(5, 8)]
	var expected: Vector2 = sizes[g.renderer.flag_level(g)]
	for tag in g.flags.values():
		check(tag.size.is_equal_approx(expected), label + " " + str(tag.size))

func _check_placement() -> void:
	for id in g.flags:
		var tag: Rect2 = g.flags[id]
		check(g.field.encloses(tag), "flag within field %d" % id)
		check(not tag.grow(g._flag_padding(tag.size.y)).intersects(_corner()), "flag avoids platform menu %d" % id)
		check(not tag.intersects(g._reserved_overlay()), "flag avoids map %d" % id)
		check(not tag.intersects(g.renderer.battle_score_bounds(g)), "flag avoids standards %d" % id)
		check(not tag.intersects(g.renderer.stamina_bounds(g)), "flag avoids stamina %d" % id)
		check(g._unit_at(tag.get_center(), g.game.fighter(id).side) == id, "tap flag %d" % id)
		var center = g.project(g._company_pos(g.game.fighter(id)))
		check(tag.get_center().is_equal_approx(center), "flag stays at company centre %d" % id)
