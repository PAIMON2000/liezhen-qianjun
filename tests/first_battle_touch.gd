extends "res://tests/campaign_touch.gd"

func place_card(kind: int, cell: Vector2i, drag: bool):
	var card = g.buttons["lesson_pick_%d" % kind].get_center()
	var slot = g.project(g.game.center(0, kind, cell))
	if drag:
		touch(card, true)
		move(slot)
		touch(slot, false)
		await RenderingServer.frame_post_draw
	else:
		var budget: int = g.game.gold[0]
		var count: int = g.game.armies[0].size()
		await tap(card)
		var lesson = g.tutorial.lesson
		var id: int = lesson.pending_company_id
		check(id >= 0 and g.game.gold[0] == budget - g.game.price(0, kind) and g.game.armies[0].size() == count + 1, "tapping a card recruits immediately")
		var source: Vector2 = g.tutorial._purchased_area(g).get_center()
		check(g.field.has_point(source), "the purchased company is visible")
		var missed: Vector2 = g.field.position + Vector2(12, 12)
		touch(source, true)
		move(missed)
		touch(missed, false)
		await RenderingServer.frame_post_draw
		check(lesson.pending_company_id == id and g.game.gold[0] == budget - g.game.price(0, kind), "missed relocation keeps the paid unit")
		await tap(source)
		await tap(slot)
		check(lesson.pending_company_id < 0 and g.game.find_company(0, id).cell == cell and g.game.gold[0] == budget - g.game.price(0, kind), "tap the purchased company then the gold slot without paying again")

func coach_drag(mode: String, from_card := false) -> void:
	await RenderingServer.frame_post_draw
	var lesson = g.tutorial.lesson
	var from: Vector2 = g.buttons["company_%d" % lesson.RIDER].get_center() if from_card else g.flags[lesson.RIDER].get_center()
	var dest: Vector2
	match mode:
		"flank": dest = g.project(lesson.flank_point)
		"behind": dest = g.project(lesson.behind_point)
		_: dest = g.flags[lesson.TARGET].get_center()
	touch(from, true)
	move(dest)
	touch(dest, false)
	g._process(0.05)
	await RenderingServer.frame_post_draw

func walk_coach() -> void:
	var lesson = g.tutorial.lesson
	if lesson.coach_step == "stamina":
		await button("lesson_coach_next")
	if lesson.coach_step == "flank":
		await coach_drag("flank")
	for i in 20 * g.Model.HZ:
		if lesson.coach_step == "behind": break
		g._process(1.0 / g.Model.HZ)
	if lesson.coach_step == "behind":
		await coach_drag("behind")
	for i in 20 * g.Model.HZ:
		if lesson.coach_step == "lock": break
		g._process(1.0 / g.Model.HZ)
	if lesson.coach_step == "lock":
		await coach_drag("lock")
	await RenderingServer.frame_post_draw

func finish_charge() -> void:
	for i in g.Model.LIMIT:
		if g.game.phase != "battle":
			break
		g._process(1.0 / g.Model.HZ)
	g._process(1.1)
	await RenderingServer.frame_post_draw
	check(g.game.phase == "result" and not g.in_result_hold(), "the live battle has a real result after the idle hold")

func run():
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	g._init_memory_placeholders()
	g.set_process(false)
	for i in 4: await process_frame
	var home_game = g.game
	shot("lesson_home")
	g.tutorial.pending = true
	await button("lesson")
	await button("lesson_exit")
	check(not g.tutorial.pending and g.game == home_game and g.buttons.has("lesson"), "first skip allows a later attempt")
	await button("lesson")
	var lesson = g.tutorial.lesson
	check(lesson.stage == "shield" and g.game.armies[0].is_empty(), "formation comes first")
	check(lesson.game.features == home_game.features and home_game.features != null, "tutorial uses the current live map")
	check(not g.buttons.has("lesson_demo"), "demonstration button is removed")
	shot("lesson_shield")
	await place_card(lesson.GUARD, lesson.FORMATION.shield.cell, false)
	check(lesson.stage == "archer" and g.game.gold[0] == 450, "recruit and move a frontline guard")
	shot("lesson_archer")
	await place_card(lesson.BOW, lesson.FORMATION.archer.cell, true)
	check(lesson.stage == "counter" and g.game.gold[0] == 330, "drag the archer card behind the guard")
	shot("lesson_counter")
	await button("lesson_pick_0")
	check(g.game.gold[0] == 330 and g.game.armies[0].size() == 2, "wrong counter costs nothing")
	shot("lesson_mistake")
	await place_card(lesson.PIKE, lesson.FORMATION.counter.cell, true)
	check(lesson.stage == "ready" and g.game.gold[0] == 150, "pikes face the enemy cavalry")
	shot("lesson_ready")
	var drill_deploy_zoom: float = g.deploy_zoom
	await button("lesson_start")
	check(g.renderer.active(g) and g.tutorial.uses_battle_hud(), "observation uses the regular battle deck")
	check(g.zoom > 1.1 and g.zoom <= drill_deploy_zoom, "observation retains a close deployment-scale camera")
	check(g.renderer.stamina_bounds(g).get_center().is_equal_approx(Vector2(g.w / 2, g.h - 80)), "observation shares the regular stamina anchor")
	g._process(2.0)
	await RenderingServer.frame_post_draw
	shot("lesson_observe")
	g._process(4.0)
	await RenderingServer.frame_post_draw
	check(lesson.stage == "review" and g.paused and g.game.sim.blocks > 0 and g.game.sim.counters > 0, "real drill results")
	shot("lesson_review")
	await button("lesson_next")
	check(g.game == lesson.game and g.game.phase == "deploy" and lesson.stage == "upgrade", "new flank scenario")
	check(lesson.game.features == home_game.features, "cavalry exercise keeps the live map")
	check(g.buttons.upgrade == Rect2(g.UI.content_bounds(g.w).end.x - 152, g.field.end.y - 38, 148, 38), "mobilization uses the current bottom-right UI")
	shot("lesson_upgrade")
	await button("upgrade")
	check(g.dialog == "upgrade", "real mobilization prompt")
	g._process(20.0)
	check(lesson.stage == "upgrade" and not lesson.assisted, "wait for a decision inside the confirmation")
	await button("confirm_upgrade")
	check(lesson.stage == "buy" and g.game.tiers[0] == 3 and g.game.gold[0] == 410, "unlock riders")
	shot("lesson_buy")
	var card = g.buttons.lesson_card.get_center()
	var slot = g.project(g.game.center(0, lesson.RIDER_KIND, lesson.BUY_CELL))
	check(g.field.encloses(g.tutorial._slot(g)), "rider drop zone stays below header")
	g._process(lesson.seconds_left() - 0.2)
	touch(card, true)
	move(g.field.get_center())
	g._process(2.0)
	touch(g.field.get_center(), false)
	g._process(2.0)
	check(lesson.stage == "buy" and g.game.gold[0] == 410, "missed placement costs nothing")
	await tap(card)
	check(lesson.stage == "buy" and g.game.phase == "deploy" and g.game.gold[0] == 10 and lesson.pending_company_id == lesson.RIDER, "tap recruits the rider before starting combat")
	var rider_source: Vector2 = g.tutorial._purchased_area(g).get_center()
	check(g.field.has_point(rider_source), "purchased rider is visible")
	var coach_deploy_zoom: float = g.deploy_zoom
	touch(rider_source, true)
	move(slot)
	touch(slot, false)
	check(g.game.phase == "battle" and g.game.gold[0] == 10 and g.paused, "buy opens a paused live battle")
	await RenderingServer.frame_post_draw
	check(lesson.stage == "charge" and g.speed == 1 and lesson.coach_step == "stamina", "coach opens at stamina explanation")
	check(g.renderer.active(g) and g.renderer.stamina_bounds(g).get_center().is_equal_approx(Vector2(g.w / 2, g.h - 80)), "coach uses the new battle deck and actual stamina location")
	for key in ["menu", "book", "pause", "speed", "toggle_flags", "mini_map", "tools_fold", "tools_unfold"]:
		check(not g.buttons.has(key), "tutorial hides standard battle control " + key)
	check(not g.buttons.has("lesson_exit") and g.flags.size() == 3, "native flags replace tutorial markers")
	shot("lesson_coach_stamina")
	g._command("pause")
	g._command("menu")
	check(g.paused and g.dialog == "" and lesson.coach_step == "stamina", "pause and menu stay unavailable during coaching")
	await button("lesson_coach_next")
	check(lesson.coach_step == "flank" and g.paused, "stamina card advances to drag lesson")
	await RenderingServer.frame_post_draw
	var rider_card: String = "company_%d" % lesson.RIDER
	check(g.buttons.has(rider_card) and not g.buttons.has("company_%d" % lesson.FRONT), "new rider card is usable without exposing other units")
	var card_box: Rect2 = g.buttons[rider_card]
	check(card_box == Rect2(g.UI.content_bounds(g.w).position.x + g.renderer.PITCH, g.h - 58, g.renderer.PITCH, 56), "rider card uses the standard battle dock geometry")
	shot("lesson_coach_flank")
	# Off-target drops are refused without spending stamina, and the move dot has no number.
	var wrong_dest: Vector2 = g.project(lesson.flank_point) + Vector2(-70, 40)
	touch(g.flags[lesson.RIDER].get_center(), true)
	move(wrong_dest)
	await RenderingServer.frame_post_draw
	shot("lesson_move_marker")
	touch(wrong_dest, false)
	g._process(0.05)
	await RenderingServer.frame_post_draw
	check(lesson.coach_step == "flank" and g.game.cp[0] == 5 and g.game.order_log.is_empty(), "off-target flank drop is refused for free")
	await coach_drag("flank", true)
	check(lesson.coach_step == "ride" and not g.paused and g.game.cp[0] == 4, "flank order spends one stamina and resumes automatically")
	shot("lesson_coach_ride")
	var zoom0: float = g.zoom
	check(zoom0 > 1.1 and zoom0 <= coach_deploy_zoom, "lesson 2 uses the close battle camera from deployment, zoom %.3f / %.3f" % [zoom0, coach_deploy_zoom])
	var wheel = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = g.to_global(g.field.get_center())
	g.input.handle(g, wheel)
	check(is_equal_approx(g.zoom, zoom0), "wheel zoom is locked during guided movement")
	for i in 50: g._process(1.0 / g.Model.HZ)
	await RenderingServer.frame_post_draw
	shot("lesson_gallop_sword")
	for i in 20 * g.Model.HZ:
		if lesson.coach_step == "behind": break
		g._process(1.0 / g.Model.HZ)
	await RenderingServer.frame_post_draw
	check(lesson.coach_step == "behind" and g.paused, "coach auto-pauses at side waypoint for the rear-ground drag")
	check(g.field.has_point(g.project(lesson.behind_point)) and g.flags.has(lesson.RIDER), "camera keeps the rider and next waypoint visible")
	shot("lesson_coach_behind")
	await coach_drag("behind")
	check(lesson.coach_step == "ride2" and not g.paused and g.game.order_log.size() == 2, "rear-ground order resumes automatically")
	for i in 20 * g.Model.HZ:
		if lesson.coach_step == "lock": break
		g._process(1.0 / g.Model.HZ)
	await RenderingServer.frame_post_draw
	check(lesson.coach_step == "lock" and g.paused, "coach pauses once rider is in position behind enemy")
	check(g.flags.has(lesson.RIDER) and g.flags.has(lesson.TARGET), "camera keeps both combat flags in reach at target-lock step")
	var lock_zoom: float = g.zoom
	var lock_pan: Vector2 = g.camera_pan
	shot("lesson_coach_lock")
	var cp_lock: int = g.game.cp[0]
	var orders_lock: int = g.game.order_log.size()
	await coach_drag("behind")
	check(lesson.coach_step == "lock" and g.game.cp[0] == cp_lock and g.game.order_log.size() == orders_lock, "ground drop in lock step is refused for free")
	await RenderingServer.frame_post_draw
	touch(g.flags[lesson.RIDER].get_center(), true)
	move(g.flags[lesson.TARGET].get_center())
	await RenderingServer.frame_post_draw
	check(g.gesture == "unit" and g.attack_hint.contains("锁定"), "dragging onto the enemy previews target lock")
	shot("lesson_target")
	touch(g.flags[lesson.TARGET].get_center(), false)
	g._process(0.05)
	check(lesson.coach_step == "" and not g.paused and g.zoom == lock_zoom and g.camera_pan.is_equal_approx(lock_pan), "target lock starts the charge without a camera jump")
	for id in [lesson.FRONT, lesson.RIDER]:
		for soldier in g.game.fighter(id).company.men:
			soldier.hp = 1
	await finish_charge()
	check(lesson.stage == "lost" and not g.tutorial.completed, "loss does not claim victory")
	check(g.buttons.size() == 2 and g.buttons.has("lesson_exit") and g.buttons.has("lesson_retry"), "loss offers only home and retry")
	g.tutorial.pending = true
	g.tutorial.update(g, 5.0)
	await RenderingServer.frame_post_draw
	check(g.tutorial.lesson == lesson and g.tutorial.pending and g.buttons.has("lesson_retry") and g.buttons.has("lesson_exit"), "waiting after defeat never skips the lesson")
	shot("lesson_loss")
	await button("lesson_retry")
	check(lesson.stage == "charge" and g.game.tick == 0 and g.paused, "retry after loss restarts the charge")
	g.sound.cinematic = true
	await walk_coach()
	check(not g.paused and lesson.coach_step == "" and g.renderer.active(g), "retry starts the strike using the regular battle deck")
	for i in 16 * g.Model.HZ:
		g._process(1.0 / g.Model.HZ)
		var recent_hit = g.game.sim.events.any(func(event):
			return event[1] == lesson.RIDER and event[2] == "背冲" and g.game.tick - int(event[0]) <= 1)
		if recent_hit:
			await RenderingServer.frame_post_draw
			shot("lesson_hit")
			break
		if lesson.stage != "charge": break
	await finish_charge()
	check(lesson.stage == "won" and lesson.rear_hit and g.game.match_winner == 0, "guided flank charge wins with a real rear strike")
	var routed: int = g.game.fighter(lesson.TARGET).company.routed
	check(routed >= 0 and g.game.sim.events.any(func(event):
		return event[1] == lesson.RIDER and event[2] == "背冲" and int(event[0]) == routed), "the enemy routs on the rear-charge tick")
	check(g.buttons.has("lesson_anvil") and g.buttons.has("lesson_quick"), "victory offers a practice or quick-match choice")
	check(not lesson.assisted and g.tutorial.completed, "manual win recorded before leaving")
	check(not g.archive.has_played_round() and g.honors.stats().games == 0, "practice never counts for progression")
	shot("lesson_win")
	g._process(3.0)
	check(g.tutorial.lesson == lesson and g.buttons.has("lesson_quick"), "victory waits for the player's choice")
	await button("lesson_quick")
	await RenderingServer.frame_post_draw
	check(g.tutorial.lesson == null and g.room.active and g.home.mode == "ai" and g.game.phase == "opening", "victory loads an AI match")
	check(g.options.quick and g.game.cfg.rounds == g.options.QUICK_ROUNDS and g.game.gold == [g.options.AI_QUICK_GOLD, g.options.AI_QUICK_GOLD], "the loaded match uses quick rules")
	check(g.pixels.factions == [g.Pixels.GAUL, g.Pixels.KHANATE] and g.game.factions == g.pixels.factions, "quick match auto-selects Oakspring versus Wolf Riders")
	shot("lesson_quick_room")
	await button("room_continue")
	await button("opening_0")
	g._command("start")
	if g.dialog == "reserve": await button("commit_draft")
	check(g.game.phase == "battle", "the quick match can enter a real battle")
	await button("menu")
	await button("quit_campaign")
	await button("confirm_home")
	check(g.home.mode == "" and g.room.active and g.game.phase == "opening", "the quick match can be abandoned from its battle menu")
	check(g.buttons.has("lesson"), "completed tutorial keeps its main-menu entry")
	await button("lesson")
	check(g.tutorial.lesson != null and g.tutorial.lesson.stage == "shield", "completed tutorial can be replayed from the main menu")
	var replay_home = g.tutorial._home_game
	await button("lesson_anvil")
	check(g.tutorial.lesson.stage == "compare" and g.paused, "optional practice before committing to a route")
	for route in g.tutorial.Lesson.ANVIL_ROUTES.size():
		await button("lesson_route_%d" % route)
		check(g.game.phase == "battle" and not g.paused and g.game.order_log.size() == [1, 2, 3, 2][route], "ordinary battle with submitted route")
		g._process(3.5)
		await RenderingServer.frame_post_draw
		check(g.game.tick == 7 * g.Model.HZ, "play the first seven seconds at double speed")
		if route == 1: shot("anvil_run")
		if route == 3: shot("anvil_middle")
		if route == 0:
			g._process(12.0)
			await RenderingServer.frame_post_draw
		else:
			await button("lesson_compare")
		check(g.paused and g.tutorial.lesson.comparisons.size() == route + 1, "route comparison kept")
	shot("anvil_compare")
	await button("lesson_route_1")
	await button("lesson_exit")
	check(g.game == replay_home and g.tutorial.completed and g.honors.stats().games == 0, "practice exits without changing player progression")
	await button("lesson")
	await button("lesson_exit")
	check(g.tutorial.lesson == null and g.tutorial.completed and g.home.mode == "", "leaving a replay keeps the win and returns home")
	check(g.buttons.has("lesson"), "the main-menu entry stays after a replay")
	await button("settings")
	check(g.buttons.has("lesson_replay"), "completed tutorial remains available from main-menu settings")
	await button("settings_close")
	g.queue_free()
	await create_timer(0.15).timeout
	print("First battle UI failures ", failures)
	quit(int(failures > 0))
