extends "res://tests/campaign_touch.gd"

func _frame(name := ""):
	if g.battle_tools_folded:
		g._command("tools_unfold")
	g.queue_redraw()
	if DisplayServer.get_name() == "headless":
		await process_frame
		await process_frame
	else:
		await RenderingServer.frame_post_draw
		if name != "": shot("route_" + name)
		if name in ["extend","pick","guard"] and "--shots" in OS.get_cmdline_user_args():
			var boxes := {}
			for key in ["menu","route_append"]:
				var rect:Rect2 = g.buttons[key]
				var pos:Vector2 = g.to_global(rect.position)
				var size:Vector2 = g.to_global(rect.end) - pos
				boxes[key] = [pos.x,pos.y,size.x,size.y]
			var path := "res://.work/golden_route_%s_%d.json" % [name,root.get_texture().get_width()]
			var file := FileAccess.open(path,FileAccess.WRITE)
			file.store_line(JSON.stringify(boxes))

func _pick(point:Vector2, finger := 0):
	g.input.press(g,finger,point)
	g.input.release(g,finger,point)

func _redirect_queue() -> void:
	for side in 2:
		for chase in [false, true]:
			var game = g.Model.new(42)
			game.versus = true
			game.phase = "deploy"
			game.tiers = [3, 3]
			game.gold = [3000, 3000]
			for team in 2:
				check(game.buy(team, 4, Vector2i(10, 14)) == "", "redirect deployment")
			if not game.start():
				check(false, "redirect fixture starts")
				return
			var rider = game.fighters[side]
			var enemy = game.fighters[1 - side]
			var c = rider.company
			var first: Vector2 = c.center + Vector2.UP * 110
			var goal: Vector2 = enemy.company.center if chase else c.center + Vector2.DOWN * 110
			var target: int = enemy.id if chase else -1
			var label := " side %d chase %s" % [side, chase]
			check(game.order(side, rider.id, first) and game.order(side, rider.id, goal, true, target), "queue route" + label)
			check(not game.order(side, rider.id, goal, true, target) and game.cp[side] == 3 and game.order_log.size() == 2, "duplicate append is free" + label)
			check(game.order(side, rider.id, goal, false, target), "redirect immediately to queued destination" + label)
			check(c.orders.size() == 1 and c.orders[0].point == goal and c.regrouping == (not chase), "old leg removed" + label)
			check(not game.order(side, rider.id, goal, false, target) and game.cp[side] == 2 and game.order_log.size() == 3, "duplicate active order is free" + label)
			game.step()
			check(c.advance_dir.dot(c.center.direction_to(goal)) > 0.9, "follow redirected leg" + label)

func _building_outline_drawn(wall: Rect2) -> bool:
	# Inspect the actual rendered edge, away from the cursor and order trail.
	var point: Vector2 = g.to_global(g.project(wall.position + Vector2(0, wall.size.y * 0.25)))
	var center := Vector2i(point.round())
	var frame := root.get_texture().get_image()
	var found := 0
	for y in range(center.y - 4, center.y + 5):
		for x in range(center.x - 4, center.x + 5):
			var pixel := frame.get_pixel(x, y).to_html(false)
			if pixel in ["db9b78", "ff8b70"]: found += 1
	return found >= 2

func _building_route() -> void:
	# The synthetic finger stays pressed across rendered frames even when the
	# test runner's window loses desktop focus to another application.
	if root.focus_exited.is_connected(g._on_focus_lost):
		root.focus_exited.disconnect(g._on_focus_lost)
	var model = g.Model.new(42)
	model.versus = true
	model.features = g.Model.Features.new(1)
	model.phase = "deploy"
	model.gold = [3000, 3000]
	for side in 2:
		check(model.buy(side, 0, Vector2i(10, 14)) == "", "building route deploy")
	if not model.start():
		check(false, "building route start")
		return
	g.game = model
	g.undo_orders.clear()
	g.input.cancel(g)
	g._clear_selection()
	g.paused = true
	g._refresh_map()
	g._layout()
	g._fit(2.0)
	var features = model.sim.features
	var wall: Rect2 = features.blocked_area(features.WALLS.back())
	var blocked: Vector2 = wall.get_center()
	var start: Vector2 = Vector2(wall.position.x - 150, blocked.y)
	var goal: Vector2 = Vector2(wall.end.x + 150, blocked.y)
	var ally = model.fighters[0]
	for f in model.fighters:
		var position: Vector2 = start if f.side == 0 else goal + Vector2(1450, 400)
		var delta: Vector2 = position - f.company.center
		f.company.center = position
		for man in f.company.men:
			man.pos += delta
			man.last_pos = man.pos
	g._pan(g.field.get_center() - g.project(blocked))
	await _frame("building_idle")
	var graphical := DisplayServer.get_name() != "headless"
	if graphical:
		check(not _building_outline_drawn(wall), "building outline hidden at rest")
	var from: Vector2 = g.project(ally.company.men[0].pos)
	var inside: Vector2 = g.project(blocked)
	var outside: Vector2 = g.project(goal)
	var route: PackedVector2Array = g.renderer._order_route(features, start, goal, clampf(ally.company.extent + 14, 18, 90))
	check(route.size() > 2, "preview has a bend around building")
	for i in range(1, route.size()):
		check(features._hit(wall, route[i - 1], route[i]) == null, "route segment clears blocked footprint")
	check(features.blocked(wall.position + Vector2.ONE) and not features.blocked(wall.position - Vector2.ONE), "visible footprint matches destination check")
	g.input.press(g, 0, from)
	await _frame()
	if graphical:
		check(not _building_outline_drawn(wall), "press without dragging does not reveal outline")
	g.input.motion(g, 0, inside)
	check(g.gesture == "unit" and g.selected_id == ally.id, "drag picks the friendly company")
	await _frame("building_blocked")
	if graphical:
		check(_building_outline_drawn(wall), "invalid drag reveals building outline")
		check(g.attack_hint.contains("建筑不可通行") and g.renderer._route_detail.contains("未耗体力"), "blocked drag displays a warning")
	check(model.cp[0] == 5 and ally.company.orders.is_empty(), "invalid preview is read-only")
	g.input.motion(g, 0, outside)
	await _frame("building_detour")
	if graphical:
		check(_building_outline_drawn(wall), "valid move drag reveals building outline")
	g.input.release(g, 0, outside)
	await _frame("building_released")
	if graphical:
		check(not _building_outline_drawn(wall), "outline hidden after valid release with selected company")
	check(model.cp[0] == 4 and ally.company.orders.size() == 1 and ally.company.orders[0].point.is_equal_approx(goal), "valid drag across building issues a movement order")
	var issued: Array = ally.company.orders.duplicate()
	g.input.press(g, 0, from)
	g.input.motion(g, 0, inside)
	await _frame("building_keep_order")
	check(ally.company.orders == issued and model.cp[0] == 4, "blocked drag preserves issued route")
	g.input.release(g, 0, inside)
	await _frame()
	if graphical:
		check(not _building_outline_drawn(wall), "outline hidden after rejected release")
	check(ally.company.orders == issued and model.cp[0] == 4 and g.notice.contains("建筑不可通行"), "rejected drop preserves orders and stamina")
	var crossed := false
	var solid: Rect2 = features.WALLS.back()
	for i in 600:
		model.sim.step()
		for man in ally.company.men:
			if solid.has_point(man.pos): crossed = true
		if ally.company.orders.is_empty(): break
	check(not crossed and ally.company.orders.is_empty() and ally.company.center.distance_to(goal) < 30, "company follows the detour and reaches the destination")
	var enemy = model.fighters.back()
	var shift: Vector2 = start - enemy.company.center
	enemy.company.center += shift
	enemy.company.concealed = false
	for man in enemy.company.men:
		man.pos += shift
		man.last_pos = man.pos
	await _frame()
	var attack_point: Vector2 = g.project(enemy.company.men[0].pos)
	g.input.press(g, 0, g.project(ally.company.men[0].pos))
	g.input.motion(g, 0, attack_point)
	await _frame("building_attack")
	check(g.gesture == "unit" and g._attack_at(attack_point) == enemy.id, "drag previews attack target")
	if graphical:
		check(_building_outline_drawn(wall), "attack drag reveals building outline")
	g.input.release(g, 0, attack_point, true)
	await _frame()
	if graphical:
		check(not _building_outline_drawn(wall), "outline hidden after cancelled attack drag")

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(42)
	root.add_child(g)
	g.set_process(false)
	g.sound.muted = true
	if "--building-only" in OS.get_cmdline_user_args():
		for i in 3: await process_frame
		await _building_route()
		print("Building route failures ", failures)
		g.queue_free()
		await create_timer(0.1).timeout
		quit(int(failures > 0))
		return
	_redirect_queue()
	for i in 3: await process_frame
	var model = g.Model.new(42)
	model.versus = true
	model.phase = "deploy"
	model.tiers = [3, 3]
	model.gold = [360, 360]
	for side in 2:
		for i in 3:
			var kind = [0, 3, 4][i]
			var cell: Vector2i = [Vector2i(21, 14), Vector2i(13, 14), Vector2i(16, 7)][i]
			if side == 1: cell.x = model.COLS - model.footprints[kind].x - cell.x
			check(model.buy(side, kind, cell) == "", "deploy")
	check(model.start(), "start")
	g.game = model
	g.paused = true
	g.flags_visible = false
	g._layout()
	g._fit(1.0, true)
	await _frame()
	var rider = model.fighters[2]
	var enemy = model.fighters[4]
	var origin: Vector2 = g.project(rider.company.center)
	var point: Vector2 = model.fighters[3].company.center + Vector2(-80, -95)
	var start: Vector2 = g.project(point)
	var target: Vector2 = g.project(enemy.company.center)
	var path := PackedVector2Array([rider.company.center, point, enemy.company.center])
	var sim = model.sim
	var state = sim.rng.state
	var orders := [model.make_order(rider, point, -1), model.make_order(rider, enemy.company.center, enemy.id)]
	var detail: String = g.renderer.route_detail(g, rider, orders, path)
	check(detail.contains("交锋") and g.attack_hint.contains("锁定") and g.attack_hint.contains("共 2 点"), "route cost and possible interception")
	var detour := PackedVector2Array([path[0], sim.army[3].center + Vector2(-100, -170), path[2] + Vector2(100, -120), path[2]])
	check(g.renderer.rider_warning(g, rider, detour).contains("直取"), "long detour leaves the front vulnerable")
	var seconds: float = (path[0].distance_to(path[1]) + path[1].distance_to(path[2])) / rider.company.speed
	check(g.attack_hint.contains("%.1f 秒" % seconds), "ETA includes both segments")
	sim.army[5].concealed = true
	check(g.renderer.rider_warning(g, rider, path).is_empty(), "concealed cavalry excluded")
	sim.army[5].concealed = false
	check(model.cp[0] == 5 and sim.rng.state == state and rider.company.orders.is_empty(), "preview is read-only")
	g.input.press(g, 0, origin)
	g.input.motion(g, 0, start)
	await _frame("move")
	g.input.release(g, 0, start)
	await _frame("extend")
	check(g.input.can_extend_route(g, rider) and model.cp[0] == 4, "first waypoint")
	if not g.input.can_extend_route(g, rider):
		quit(1)
		return
	var handle: Vector2 = g.buttons.get("route_append", Rect2()).get_center()
	check(g.buttons.has("route_append") and g.buttons.route_append.has_point(handle), "handle is drawn")
	for key in g.buttons:
		if key != "route_append": check(not g.buttons[key].intersects(g.buttons.route_append), "no overlap with " + key)
	var leg = rider.company.orders[0]
	_pick(handle)
	check(g.input.picking_pursuit(g) and model.cp[0] == 4, "choose pursuit without spending")
	await _frame("pick")
	_pick(handle)
	check(not g.input.picking_pursuit(g), "tap handle again to cancel")
	_pick(handle)
	g.input.press(g,0,handle)
	g.input.motion(g,0,target)
	g.input.release(g,0,target)
	check(not g.input.picking_pursuit(g) and model.cp[0] == 4 and rider.company.orders == [leg], "sliding off cancel never issues a paid order")
	_pick(handle)
	_pick(start)
	check(not g.input.picking_pursuit(g) and rider.company.orders == [leg] and model.cp[0] == 4, "empty tap keeps regroup order")
	_pick(handle)
	g.input.press(g,0,target)
	g.input.release(g,0,target,true)
	check(not g.input.picking_pursuit(g) and model.cp[0] == 4, "system cancel is free")
	_pick(handle)
	g.input.press(g,0,target)
	enemy.company.concealed = true
	g.input.release(g,0,target)
	enemy.company.concealed = false
	check(model.cp[0] == 4 and rider.company.orders == [leg], "hidden target cannot receive pursuit")
	_pick(handle)
	g.input.press(g,0,target)
	rider.company.orders.clear()
	g.input.release(g,0,target)
	check(model.cp[0] == 4 and rider.company.orders.is_empty(), "late tap cannot replace a finished route")
	rider.company.orders.append(leg)
	model.cp[0] = 0
	_pick(handle)
	check(not g.input.picking_pursuit(g) and rider.company.orders == [leg], "no stamina keeps paid ground leg")
	model.cp[0] = 4
	var c = rider.company
	for phase in ["approach","through","turn"]:
		c.charge_through_ticks = 47 if phase == "through" else 0
		c.charge_turn_ticks = 7 if phase == "turn" else 0
		c.charge_through_dir = Vector2.RIGHT
		c.charge_turn_dir = Vector2.DOWN
		c.men[0].run_up = sim.RUN_UP
		c.charging = true
		var through: int = c.charge_through_ticks
		var turning: int = c.charge_turn_ticks
		if phase == "through":
			touch(handle,true)
			touch(handle,false)
			touch(target,true)
			touch(target,false)
		else:
			_pick(handle,-1)
			_pick(target,-1)
		check(model.cp[0] == 3 and c.orders.size() == 2 and c.orders[0] == leg and c.orders[1].target == enemy.unit and model.order_log.back()[5], "tap queues one pursuit " + phase)
		check(c.charging and c.men[0].run_up == sim.RUN_UP and c.charge_through_ticks == through and c.charge_turn_ticks == turning and c.charge_through_dir == Vector2.RIGHT and c.charge_turn_dir == Vector2.DOWN, "pursuit preserves current motion " + phase)
		g._command("undo")
		await _frame()
		check(model.cp[0] == 4 and c.orders == [leg] and c.regrouping, "undo pursuit restores regroup " + phase)
	c.charge_turn_ticks = 0
	c.charge_turn_dir = Vector2.ZERO
	c.charge_through_dir = Vector2.ZERO
	c.charging = false
	c.men[0].run_up = 0
	g.input.press(g, 0, handle)
	g.input.motion(g, 0, target)
	await _frame("lock")
	if DisplayServer.get_name() != "headless":
		check(g.attack_hint.contains("锁定") and g.attack_hint.contains("共 2 点"), "real HUD shows final lock and route cost")
	g.input.release(g, 0, target, true)
	check(model.cp[0] == 4 and rider.company.orders.size() == 1, "cancel preserves first leg")
	await _frame()
	g.input.press(g, 0, handle)
	g.input.motion(g, 0, target)
	g.input.release(g, 0, target)
	check(model.cp[0] == 3 and rider.company.orders.size() == 2 and rider.company.orders.back().target == enemy.unit and model.order_log.back()[5], "append to enemy")
	check(not g.input.can_extend_route(g, rider), "attack ends route")
	await _frame("queued")
	if DisplayServer.get_name() != "headless": check(g.attack_hint.contains("到点追击"), "queued pursuit replaces regroup hint")
	g.input.press(g, 0, origin)
	g.input.motion(g, 0, target)
	g.input.release(g, 0, target)
	check(model.cp[0] == 2 and c.orders.size() == 1 and c.orders[0].target == enemy.unit and not model.order_log.back()[5], "direct drag skips the waypoint to chase the same enemy now")
	g._command("undo")
	check(model.cp[0] == 3 and c.orders.size() == 2 and c.orders[0] == leg and c.orders[1].target == enemy.unit and c.regrouping, "undo immediate pursuit restores both legs")
	g._command("undo")
	check(model.cp[0] == 4 and rider.company.orders.size() == 1, "undo final leg only")
	g.input.press(g, 0, origin)
	g.input.motion(g, 0, target)
	g.input.release(g, 0, target)
	check(rider.company.orders.size() == 1 and rider.company.orders.back().target == enemy.unit, "direct drag still replaces")
	var bow = model.fighters[1]
	var shot_order := [model.make_order(bow, enemy.company.center, enemy.id)]
	check(g.renderer.route_detail(g, bow, shot_order, path).contains("尚未进入射程"), "range warning")
	g.input.press(g, 0, g.project(bow.company.center))
	g.input.motion(g, 0, target)
	await _frame("range")
	g.input.release(g, 0, target, true)
	# Bring the enemy front into contact with the shield line.
	var front = sim.army[3]
	var offset: Vector2 = sim.army[0].center + Vector2(25, 0) - front.center
	front.center += offset
	for m in front.men: m.pos += offset
	target = g.project(front.center)
	shot_order = [model.make_order(bow, front.center, model.fighters[3].id)]
	check(g.renderer.route_detail(g, bow, shot_order, path).contains("误伤"), "manual fire risk")
	g.input.press(g, 0, g.project(bow.company.center))
	g.input.motion(g, 0, target)
	await _frame("risk")
	g.input.release(g, 0, target)
	check(bow.company.focus == 3 and model.cp[0] == 2, "warning does not veto manual fire")
	for m in bow.company.men: m.ammo = 0
	var warning: String = g.renderer.route_detail(g, bow, shot_order, path)
	check(warning.contains("减射") and warning.contains("误伤"), "Reduced fire still carries friendly risk")
	# Use real units and the same touch path as route selection.
	g.undo_orders.clear()
	var guard_game = g.Model.new(42)
	guard_game.versus = true
	guard_game.phase = "deploy"
	guard_game.tiers = [3, 3]
	guard_game.gold = [3000, 3000]
	for side in 2:
		check(guard_game.buy(side, 2 if side == 0 else 4, Vector2i(20 if side == 0 else 3,14)) == "", "guard deployment")
	if not guard_game.start():
		quit(1)
		return
	g.game = guard_game
	g._fit(1.0, true)
	g.selected_id = guard_game.fighters[0].id
	var pike = guard_game.sim.army[0]
	target = g.project(guard_game.sim.army[1].center)
	origin = g.project(pike.center)
	await _frame()
	# The first draw of a new battle resets the tool drawer.
	if g.battle_tools_folded: await _frame()
	handle = g.buttons.get("route_append", Rect2()).get_center()
	check(g.buttons.has("route_append"), "guard handle")
	_pick(handle)
	await _frame("guard")
	check(g.input.picking_pursuit(g), "guard pick")
	_pick(target)
	check(guard_game.sim.guard_target(pike) == 1 and guard_game.cp[0] == 4 and guard_game.order_log.back().size() == 8, "guard order")
	g.input.press(g,0,origin)
	g.input.motion(g,0,target)
	g.input.release(g,0,target)
	check(guard_game.sim.guard_target(pike) < 0 and guard_game.cp[0] == 3, "replace with direct chase")
	g._command("undo")
	check(guard_game.sim.guard_target(pike) == 1 and guard_game.cp[0] == 4, "undo restores guard")
	g._command("undo")
	check(guard_game.sim.guard_target(pike) < 0 and guard_game.cp[0] == 5 and guard_game.order_log.is_empty(), "undo restores automatic defense")
	await _building_route()
	print("Route preview failures ", failures)
	g.queue_free()
	await create_timer(0.1).timeout
	quit(int(failures > 0))
