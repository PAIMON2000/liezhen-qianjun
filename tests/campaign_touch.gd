extends SceneTree

var g
var failures = 0

func _init():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		push_error(label)
		failures += 1

func touch(at: Vector2, pressed: bool, id = 0):
	var e = InputEventScreenTouch.new()
	e.index = id
	e.position = g.to_global(at)
	e.pressed = pressed
	root.push_input(e,true)

func move(at: Vector2,id = 0):
	var e = InputEventScreenDrag.new()
	e.index = id
	e.position = g.to_global(at)
	root.push_input(e,true)

func wheel(at: Vector2, direction: int):
	var e = InputEventMouseButton.new()
	e.button_index = direction
	e.position = g.to_global(at)
	e.pressed = true
	root.push_input(e,true)

func drag_unit(id: int, dest: Vector2):
	touch(g.flags[id].get_center(),true)
	move(dest)
	touch(dest,false)
	await RenderingServer.frame_post_draw

func tap(at: Vector2):
	touch(at,true)
	touch(at,false)
	await RenderingServer.frame_post_draw

func button(key: String):
	# A deliberate start/save is distinct from a double tap on the buy slot.
	if key == "start":
		while Time.get_ticks_msec() < g.input._buy_until:
			await process_frame
	if not g.buttons.has(key):
		check(false,"missing " + key)
		quit(1)
		return
	await tap(g.buttons[key].get_center())

func switch_battle_view():
	g._command("zoom_fit")
	await RenderingServer.frame_post_draw

func shot(name: String):
	if "--shots" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work"))
		var prefix = "golden" if "--golden-plain" in OS.get_cmdline_user_args() else "experiment"
		var img = root.get_texture().get_image()
		img.save_png("res://.work/%s_%s_%d.png" % [prefix,name,img.get_width()])

class VideoStub:
	var requests := 0

	func available() -> bool:
		return true

	func show(_callback) -> bool:
		requests += 1
		return true

	func cancel() -> bool:
		return true

func check_support():
	var original = g.support
	if not preload("res://src/support_panel.gd").ENABLED:
		check(original == null and not g.buttons.has("support"), "disabled support has no menu button")
		check(g.buttons.has("home_daily_play") and g.buttons.has("lesson"), "daily action and tutorial remain available without support")
		g._command("support")
		check(g.dialog == "", "disabled support cannot open by command")
		# Exercise the opt-in layout and the mock video without changing the release switch.
		g.support = preload("res://src/support_panel.gd").new("", false)
		g.support.changed.connect(g.queue_redraw)
		g.queue_redraw()
		await RenderingServer.frame_post_draw
	var box = g.buttons.support
	for key in g.buttons:
		if key != "support":
			check(not box.intersects(g.buttons[key]), "support clear of " + key)
	var background_button = g.buttons.honors.get_center()
	await button("support")
	check(g.dialog == "support" and g.buttons.keys() == ["support_close"], "offline support offers a safe return only")
	await tap(background_button)
	check(g.dialog == "support" and g.home.mode == "", "support blocks menu touches")
	await button("support_close")
	check(g.dialog == "" and g.buttons.has("mode_ai"), "return to main menu")
	var video := VideoStub.new()
	var panel = g.support
	panel._bridge = video
	await button("support")
	check(not g.buttons.has("support_watch"), "first round required")
	panel._ready_at = Time.get_ticks_msec() + 60000
	panel.open(true)
	panel.watch()
	check(video.requests == 0, "no ad during the first minute")
	panel._ready_at = 0
	panel.tick()
	await RenderingServer.frame_post_draw
	check(video.requests == 0, "ready panel still requires explicit consent")
	await button("support_watch")
	check(panel.pending and video.requests == 1, "one request after confirmation")
	await button("support_close")
	panel._finish(["earned"])
	check(not panel.pending and panel.stars == 0, "cancelled load cannot award a star")
	panel._bridge = null
	g.support = original
	g.queue_redraw()
	await RenderingServer.frame_post_draw

func check_room():
	check(g.room.active and not g.buttons.has("opening_0"),"lobby before opening")
	check(g.options.difficulty == 3 and g.game.ai_difficulty == 3,"room defaults to level three")
	check(g.buttons.has("difficulty") and g.buttons.has("difficulty_prev") and g.buttons.has("difficulty_next"),"difficulty controls visible")
	check(g.buttons.difficulty.end.y <= g.buttons.classic.position.y,"difficulty stays above match formats")
	await button("difficulty")
	for level in range(1,8):
		check(g.buttons.has("difficulty_pick_%d" % level),"difficulty option %d" % level)
	check(not g.buttons.has("room_continue"),"difficulty list blocks room actions")
	shot("difficulties")
	await button("difficulty_pick_7")
	check(g.options.difficulty == 7 and g.game.ai_difficulty == 7,"select highest difficulty")
	await button("difficulty_prev")
	check(g.options.difficulty == 6 and g.game.ai_difficulty == 6,"previous difficulty")
	await button("difficulty_next")
	check(g.options.difficulty == 7 and g.game.ai_difficulty == 7,"next difficulty")
	await button("difficulty")
	await button("difficulty_pick_3")
	shot("room")
	await button("map")
	check(g.buttons.has("map_tab_custom") and not g.buttons.has("room_continue"),"modal map choice")
	await button("map_tab_custom")
	check(g.buttons.has("map_pick_0"),"empty map choice")
	shot("maps")
	await button("map_pick_0")
	for side in 2:
		await button("faction_%d" % side)
		for id in g.Pixels.NAMES.size():
			check(g.buttons.has("country_%d" % id),"playable faction %d" % id)
		check(not g.buttons.has("country_-1"),"locked countries stay disabled")
		shot("country_%d" % side)
		await button("country_1")
		check(g.game.factions[side] == 1 and g.pixels.factions[side] == 1,"Rhine country and roster")
		await button("faction_%d" % side)
		await button("country_0")
	check(g.pixels.factions == [g.Pixels.GAUL,g.Pixels.GAUL],"both sides remain Gaul")
	await button("room_continue")
	await button("back_room")
	check(g.room.active and g.game.gold[0] == g.game.cfg.initial_gold and g.game.armies[0].is_empty(),"back without spending")
	await button("room_continue")

func check_team_colors():
	var frames = g.Pixels.Frames
	var faction: int = g.Pixels.GAUL
	var home: Image = g.pixels.kit(faction, false).get_image()
	var away: Image = g.pixels.kit(faction, true).get_image()
	var home_atlas: Image = g.pixels.animation(faction, false).get_image()
	var away_atlas: Image = g.pixels.animation(faction, true).get_image()
	# The approved Oak sprites use three livery shades. Gold and steel stay intact.
	var dye := {}
	for i in 3:
		dye[Color(["152954", "274887", "5279ba"][i]).to_rgba32()] = Color(g.Pixels.AWAY[faction][i])
	for row in 8:
		var kind: int = frames._kind(g.Pixels.FIRST[faction], row)
		var portrait := Rect2i(g.Pixels.portrait_region(kind, faction))
		var idle: Rect2i = frames.region(row, frames.IDLE, false, 32)
		var blue := home.get_region(portrait)
		var red := away.get_region(portrait)
		check(blue.get_data() == home_atlas.get_region(idle).get_data()
			and red.get_data() == away_atlas.get_region(idle).get_data(), "portrait uses native idle %d" % kind)
		var changed := 0
		var colors_ok := true
		for y in frames.TILE:
			for x in frames.TILE:
				var b := blue.get_pixel(x, y)
				var r := red.get_pixel(x, y)
				var expected: Color = dye.get(b.to_rgba32(), b)
				if b.a > 0.0:
					colors_ok = colors_ok and r == expected
					if b != r: changed += 1
				else:
					colors_ok = colors_ok and r.a == 0.0
		check(changed > 0 and colors_ok, "native portrait preserves all non-livery pixels %d" % kind)

func check_kits():
	var home = g.pixels.teams[0]
	var away = g.pixels.teams[1]
	var b = home.get_image()
	var r = away.get_image()
	# Inspect the actual 64px guard portrait, not the old 32px HUD slot.
	var origin := Vector2i(g.Pixels.portrait_region(0,g.Pixels.GAUL).position)
	for sample in [Vector2i(38,30),Vector2i(44,34),Vector2i(39,38)]:
		var at: Vector2i = origin + sample
		check(b.get_pixelv(at) == Color("274887") and r.get_pixelv(at) == Color("cf2032"),"blue home and red away")
	for sample in [Vector2i(41,30),Vector2i(39,32),Vector2i(42,36),Vector2i(41,38)]:
		var crest: Vector2i = origin + sample
		check(b.get_pixelv(crest) == Color("ffe4ae") and r.get_pixelv(crest) == Color("ffe4ae"),"gold sprig on both shields")
	g.pixels.matchup(g.Pixels.RHINE,g.Pixels.GAUL)
	check(g.pixels.teams[1] == home,"visiting Gaul keeps blue against Rhine")
	g.pixels.matchup(g.Pixels.RHINE,g.Pixels.RHINE)
	check(g.pixels.teams[0] != g.pixels.teams[1],"distinct Rhine kits")
	var rhine = g.pixels.teams[0]
	g.pixels.matchup(g.Pixels.GAUL,g.Pixels.RHINE)
	check(g.pixels.teams == [home,rhine],"two different home kits")
	g.pixels.matchup(g.Pixels.GAUL,g.Pixels.GAUL)
	check(g.pixels.teams == [home,away],"mirror match restores Gaul away red")

func check_ranges():
	g._command("restart_final")
	var model = g.game
	model.phase = "deploy"
	model.tiers = [3,3]
	model.gold = [1200,1200]
	for side in 2:
		for i in 3:
			var kind = [3,5,6][i]
			var preferred := Vector2i(12 if side == 0 else 2, 4 + 8 * i)
			var cell: Vector2i = model.snap_cell(side, kind, model.center(side, kind, preferred))
			check(model.buy(side, kind, cell) == "", "deploy ranged fixture without overlap")
	g._layout()
	await RenderingServer.frame_post_draw
	for company in model.armies[0]:
		var center = model.center(0,company.kind,company.cell)
		g._pan(g.field.get_center() - g.project(center))
		await RenderingServer.frame_post_draw
		await tap(g.project(center))
		check(g.selected_id == company.id,"select ranged formation")
		var offsets: PackedVector2Array = model.formation_offsets(company.kind)
		var reach = model.unit(company.kind).reach
		var edge = g._range_outline(center,offsets,reach)
		# The current layout scales each formation's spacing by its troop count.
		# Find the front rank's nearest shooter to the horizontal centerline.
		var nearest_row := INF
		for offset in offsets:
			if is_equal_approx(offset.x, offsets[0].x):
				nearest_row = minf(nearest_row, absf(offset.y))
		var expected = center.x + offsets[0].x + sqrt(reach*reach-nearest_row*nearest_row)
		check(absf(g.unproject(edge[0]).x-expected)<0.01,"coverage reaches outer shooter")
		var sector = g._range_outline(center,offsets,reach,Vector2.RIGHT)
		check(absf(g.unproject(sector[sector.size()/2]).x-expected)<0.01,"home sector reaches outer shooter")
		var opposite = g._range_outline(center,offsets,reach,Vector2.LEFT)
		check(g.unproject(opposite[opposite.size()/2]).x<center.x,"enemy sector faces left")
	shot("deploy_range")
	g._fit()
	await RenderingServer.frame_post_draw
	g._command("deploy_side")
	await RenderingServer.frame_post_draw
	check(g.deploy_shift==1.0 and g.field.has_point(g.project(model.zone(1).get_center())),"arena enemy side")
	g._command("deploy_side")
	await RenderingServer.frame_post_draw
	g._command("deploy_view")
	await RenderingServer.frame_post_draw
	var enemy = model.armies[1][1]
	await tap(g.project(model.center(1,enemy.kind,enemy.cell)))
	check(g.inspected_enemy == enemy.id and g.selected_id < 0,"inspect revealed enemy in deployment")
	await button("book")
	check(g.book.active==1 and g.book.pair[1]==enemy.kind,"inspected enemy on right in deployment")
	await button("book_close")
	await button("start")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	# The Golden Plain scene resets the flag overlay on entry. The base scene
	# has no map controls and keeps its flags visible for selecting companies.
	if "--golden-plain" in OS.get_cmdline_user_args():
		check(not g.flags_visible and g.flags.is_empty(), "flags hidden by default in engagement")
		await button("toggle_flags")
	else:
		check(g.flags_visible and not g.flags.is_empty(), "base scene starts with visible flags")
	for company in model.armies[0]:
		await tap(g.flags[company.id].get_center())
		check(g.selected_id == company.id,"show current ranged formation")
	await tap(g.flags[g.selected_id].get_center())
	await tap(g.flags[enemy.id].get_center())
	check(g.inspected_enemy == enemy.id and g.selected_id < 0 and model.cp[0] == 5,"inspect enemy without issuing orders")
	shot("enemy_range")
	await button("book")
	check(g.book.active==1 and g.book.pair[1]==enemy.kind,"inspected enemy on right in battle")
	await button("book_close")
	var stone = model.armies[0][2]
	await tap(g.flags[stone.id].get_center())
	check(g.inspected_enemy < 0 and g.selected_id == stone.id,"switch back to friendly range")
	for i in model.HZ*2: model.step()
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	shot("stone_range")
	await drag_unit(stone.id,g.flags[enemy.id].get_center())
	var catapult = model.fighter(stone.id).company
	check(model.cp[0] == 4 and g.selected_id == stone.id and catapult.orders.is_empty() and catapult.focus == model.fighter(enemy.id).unit,"enemy flag locks ranged fire for one point")
	shot("attack_lock")
	await button("book")
	check(g.book.pair==[stone.kind,enemy.kind] and g.book.active==0,"compare with locked target")
	await button("book_close")
	await drag_unit(stone.id,g.flags[model.armies[1][0].id].get_center())
	check(model.cp[0] == 3 and catapult.focus != model.fighter(enemy.id).unit,"retargeting costs one point")
	await button("undo")
	check(model.cp[0] == 4 and catapult.focus == model.fighter(enemy.id).unit,"undo restores locked enemy")
	await button("undo")
	check(model.cp[0] == 5 and catapult.focus == -1,"undo ranged focus and refund")

func check_camera(rider):
	g.flags_visible = true
	# Keep simulation positions and survivors fixed while awaiting camera draw frames.
	var was_paused = g.paused
	g.paused = true
	# A hidden enemy gets neither a locator nor a flag at full view.
	var visible = g.game.fighters.filter(func(f): return f.company.alive>0 and (f.side==0 or not f.company.concealed))
	var enemies = visible.filter(func(f): return f.side==1)
	var cp = g.game.cp.duplicate()
	var zoom = g.zoom
	var center = g.field.get_center()
	var arena = g.game.BATTLEFIELD
	for corner in [arena.position,arena.end,Vector2(arena.position.x,arena.end.y),Vector2(arena.end.x,arena.position.y)]:
		g._pan((center-g.project(corner))*2)
		await RenderingServer.frame_post_draw
		check(g.unproject(center).distance_to(corner) < 0.01,"corner can be centered")
		check(g.locators.size() == visible.size() and g.flags.is_empty(),"one locator per offscreen formation")
		for f in g.game.fighters:
			check(g.locators.has(f.id)==(f in visible),"locator respects concealment")
		for id in g.locators:
			var p = g.locators[id]
			check(g.field.grow(-19).has_point(p) and g._locator_at(p) == id,"visible individual bubble")
			for other in g.locators:
				if id != other: check(p.distance_to(g.locators[other]) >= 32,"no overlapping bubbles")
		var land_tap := Vector2.INF
		for offset in [Vector2(-65,0),Vector2(65,0),Vector2(0,-65),Vector2(0,65),Vector2(-95,45),Vector2(95,-45)]:
			var candidate: Vector2 = center + offset
			var on_button := false
			for area in g.buttons.values():
				if Rect2(area).grow(3).has_point(candidate): on_button = true; break
			if not on_button and g.field.grow(-8).has_point(candidate):
				land_tap = candidate
				break
		if land_tap != Vector2.INF:
			await tap(land_tap)
			check(g.game.cp == cp and rider.company.orders.is_empty(),"no orders on decorative land")
		await tap(g.locators[rider.id])
		check(g.project(rider.company.center).distance_to(center) < 0.01 and g.zoom == zoom,"bubble centers the camera at current zoom")
		check(g.selected_id == rider.id and g.game.cp == cp and not g.locators.has(rider.id),"bubble preserves selection and command points")
	var foe = enemies.back() if enemies else visible.back()
	var far_corner: Vector2 = arena.position if foe.company.center.distance_to(arena.position) < foe.company.center.distance_to(arena.end) else arena.end
	g._pan(center-g.project(far_corner))
	await RenderingServer.frame_post_draw
	await tap(g.locators[foe.id])
	var bubble_ok: bool = g.project(foe.company.center).distance_to(center)<0.01 and g.game.cp == cp and g.selected_id == rider.id
	if not bubble_ok:
		print("Enemy bubble diagnostics: distance=",g.project(foe.company.center).distance_to(center)," cp=",g.game.cp," expected_cp=",cp," selected=",g.selected_id," rider=",rider.id)
	check(bubble_ok,"enemy bubble never issues an attack")
	g.flags_visible = true
	await switch_battle_view()
	visible = g.game.fighters.filter(func(f): return f.company.alive>0 and (f.side==0 or not f.company.concealed))
	check(g.locators.is_empty() and g.flags.size() == visible.size(),"full view clears locators")
	# Edge preview fixture at the closest legal formation waypoint.
	var delta = g.game.waypoint(rider.kind,arena.position)-rider.company.center
	rider.company.center += delta
	for m in rider.company.men: m.pos += delta
	g._fit(1.6)
	g._pan(center-g.project(rider.company.center))
	await RenderingServer.frame_post_draw
	shot("rhine_edge")
	rider.company.center -= delta
	for m in rider.company.men: m.pos -= delta
	g.paused = was_paused

func check_crowded_rim():
	var model = g.Model.new(42)
	model.phase = "deploy"
	model.gold = [2000,2000]
	for side in 2:
		for i in model.MAX_COMPANIES:
			var spot := Vector2i(-1, -1)
			for y in model.ROWS - model.footprints[0].y + 1:
				for x in model.COLS - model.footprints[0].x + 1:
					if model.placement_error(side, 0, Vector2i(x, y)) == "":
						spot = Vector2i(x, y)
						break
				if spot.x >= 0: break
			check(model.buy(side, 0, spot) == "", "max roster setup")
	g.game = model
	g._command("start")
	g._fit(g.MAX_ZOOM)
	g._pan(g.field.get_center()-g.project(model.BATTLEFIELD.end))
	await RenderingServer.frame_post_draw
	g.flags_visible = true
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.locators.size() == 40, "all 40 locators visible")
	for id in g.locators:
		check(g._locator_at(g.locators[id]) == id,"each crowded locator addressable")
	model.fighters[0].company.alive = 0
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.locators.size() == 39 and not g.locators.has(0),"dead company has no bubble")
	g._command("restart_final")
	await RenderingServer.frame_post_draw
	check(g.locators.is_empty(),"discard previous battle bubbles")

func check_book():
	await button("camp_menu")
	var factions = g.game.factions.duplicate()
	await button("book")
	check(g.buttons.has("book_close") and not g.buttons.has("room_continue"),"codex replaces room input")
	shot("book_shields")
	await button("book_factions")
	shot("book_factions")
	check(not g.buttons.has("book_side_0") and not g.buttons.has("book_nation_-1"),"picker isolates input and disables empty slots")
	await button("book_close")
	check(g.dialog == "book" and not g.book.choosing,"back keeps the comparison")
	await button("book_factions")
	await button("book_nation_1")
	await button("book_pick_9")
	await button("book_side_1")
	await button("book_factions")
	await button("book_nation_0")
	await button("book_pick_5")
	check(g.book.pair == [9,5],"custom comparison across factions")
	shot("book_bows")
	for side in g.game.cfg.factions.size():
		if g.game.cfg.factions[side].recruits.is_empty(): continue
		await button("book_factions")
		await button("book_nation_"+str(side))
		for kind in g.game.cfg.factions[side].recruits:
			if not g.buttons.has("book_pick_"+str(kind)):
				await button("book_page_"+str(g.book.page+1))
			await button("book_pick_"+str(kind))
			var u = g.game.unit(kind)
			var lines = g.book.skills(u)
			check(g.book.pair[1] == kind and lines.size() == 5 and g.book.stats(g.game,kind)[5] == u.hp*u.count,"stats and skills for "+u.name)
			for line in lines:
				var size = 11 if line.length() > 18 else 12
				check(g.font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(size*g.scale.x)).x <= 221*g.scale.x,"text fits "+line)
	for kind in g.game.cfg.units.size():
		g.book.open(g.game,kind)
		check(g.book.pair[1]>=0 and g.book.pair[1]!=kind and kind in g.game.cfg.factions[g.book.faction].recruits,"automatic counterpart for "+g.game.unit(kind).name)
	await button("book_rules")
	shot("book_rules")
	await button("book_rules")
	await button("book_close")
	check(g.game.factions == factions and g.room.active and g.game.gold == [550,550],"codex keeps faction and budget")

# Find an empty visible cell, excluding live banners and the ends of ranks.
func free_tap(kind: int, preferred: Vector2i) -> Vector2:
	var best := INF
	var point := Vector2.ZERO
	for y in g.game.ROWS:
		for x in g.game.COLS:
			var cell := Vector2i(x,y)
			var dist := cell.distance_squared_to(preferred)
			if dist >= best or g.game.placement_error(0,kind,cell) != "": continue
			var pos: Vector2 = g.project(g.game.center(0,kind,cell))
			if g.input.drop_cell(g,pos) != cell or g.input.deploy_pick(g,pos,0) >= 0: continue
			best = dist
			point = pos
	check(best < INF, "visible empty deployment cell")
	return point

func check_rhine():
	# The bot's upgrade round was rolled on construction, before this seed reset.
	g.game.rng.seed = 1221
	g.game.bot_tech_round = 2
	await button("faction_0")
	await button("country_1")
	shot("rhine_room")
	await button("room_continue")
	shot("rhine_opening")
	await button("book")
	check(g.book.pair == [7,0],"codex opens on selected faction")
	await button("book_close")
	await button("opening_0")
	check(g.game.gold[0] == 260 and g.selected_kind == 7,"Rhine opening")
	for i in range(7,15): check(g.buttons.has("kind_"+str(i)),"Rhine recruit %d" % i)
	check(not g.buttons.has("kind_0"),"no foreign recruits")
	check(g.game.upgrade_cost(0) == 120, "Rhine's passive discounts mobilization by 30 gold")
	await button("upgrade")
	shot("rhine_tier")
	await button("confirm_upgrade")
	check(g.notice.contains("大军集结") and g.game.armies[0].size() == 3, "mobilization unlocks troops without recruiting")
	check(g.game.gold[0] == 140, "mobilization leaves 140 gold")
	g.game.gold[0] = g.game.price(0, 12)
	await button("kind_12")
	var pending = g.selected_id
	check(g.preview == g.NO_CELL and pending == g.game.armies[0].back().id and g.game.gold[0] == 0, "tap buys mounted shooter")
	await button("book")
	check(g.book.pair == [12,4],"codex uses current recruit")
	shot("book_rider")
	await button("book_close")
	check(g.selected_id == pending and g.selected_kind == 12 and g.game.gold[0] == 0, "new recruit survives codex")
	shot("rhine_deploy")
	await button("cancel")
	check(g.game.gold[0] == 0 and g.game.armies[0].back().kind == 12, "finish keeps mounted shooter")
	await button("start")
	check(g.game.armies[1].all(func(c): return c.kind in g.game.recruits(1)),"Gaul opponent")
	shot("rhine_battle")
	var rider = g.game.fighters[3]
	# Stage a melee pursuer inside the danger radius so the evade is not left to AI march lanes.
	for pursuer in g.game.fighters:
		if pursuer.side != rider.side and not pursuer.company.ranged and pursuer.company.kind != "catapult" and pursuer.company.kind != "thrower":
			var shift: Vector2 = rider.company.center + Vector2(70, 0) - pursuer.company.center
			for man in pursuer.company.men:
				man.pos += shift
				man.last_pos += shift
			pursuer.company.center += shift
			break
	var fired = false
	while g.game.phase == "battle" and g.game.tick < g.game.HZ*30:
		g.game.step()
		if rider.company.evade_ticks > 0 and g.game.sim.missiles.any(func(s): return s.unit == rider.unit and s.launch == g.game.tick):
			fired = true
			break
	check(fired and not rider.company.fallback,"auto-evade with live projectiles")
	if fired:
		g.selected_id = rider.id
		var tick = g.game.tick
		if g.buttons.has("tools_unfold"): await button("tools_unfold")
		await button("book")
		check(g.book.pair[0]==12 and g.game.armies[1].any(func(c): return c.kind==g.book.pair[1]),"compare selected rider with fielded opponent")
		await button("book_close")
		check(g.selected_id == rider.id and g.game.tick == tick and g.paused,"inspect while paused without changing battle")
		g._fit(g.MAX_ZOOM)
		g._pan(g.field.get_center()-g.project(rider.company.center+Vector2(50,0)))
		await RenderingServer.frame_post_draw
		shot("rhine_evade")
		await check_camera(rider)
	g._command("restart_final")
	await RenderingServer.frame_post_draw
	await button("faction_0")
	await button("country_0")

func run():
	var themed = "--golden-plain" in OS.get_cmdline_user_args()
	g = load("res://skins/golden_plain.tscn" if themed else "res://campaign.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	for i in 4: await process_frame
	check(g.buttons.has("mode_ai") and g.buttons.has("network_select") and not g.buttons.has("mode_remote"),"main menu modes")
	check(g.buttons.has("mode_pve"),"PVE campaign available")
	await check_support()
	await button("mode_pve")
	check(g.buttons.has("realm_pick_15"),"all factions available")
	check(not g.buttons.has("realm_map"), "classic map switch removed")
	await button("realm_pick_0")
	await button("realm_begin")
	var realm_home: int = g.world.r.selected
	var realm_rebel: int = g.world.r.rebel
	await button("realm_build")
	var kind = g.world.r.kinds(0)[0]
	shot("realm_edit")
	var army_before: int = g.game.armies[0].size()
	await button("kind_%d"%kind)
	g.deploy_zoom = 1.0
	g._layout()
	# Zoom changes both the grid projection and draw-time banner hit boxes.
	await RenderingServer.frame_post_draw
	if g.renderer.compact_draft(g):
		check(g.game.armies[0].size()==army_before+1 and g.selected_id==g.game.armies[0].back().id, "single tap buys exactly one local company")
		shot("realm_edit_bought")
		await button("cancel")
	else:
		await tap(g.project(g.game.center(0,kind,Vector2i(4,4))))
		await button("buy")
	check(g.game.armies[0].back().kind == kind and g.preview == g.NO_CELL, "local recruit committed before saving")
	var gold_after = g.world.r.START_GOLD[g.world.r.difficulty] - int(g.game.unit(kind).cost)
	await button("start")
	check(g.world.r.money[0] == gold_after,"local army raised")
	await button("realm_day")
	await tap(g.world.pos(g,realm_home))
	await tap(g.world.pos(g,realm_rebel))
	await button("realm_move")
	check(g.game.phase=="deploy" and g.game.armies[1].is_empty(),"hidden enemy")
	if g.deploy_overview:
		await button("deploy_view")
	check(not g.buttons.has("deploy_side"), "hidden enemy garrison has no camera toggle")
	var empty := Vector2.ZERO
	for y in range(int(g.field.position.y) + 20, int(g.field.end.y) - 20, 24):
		for x in range(int(g.w * 0.12), int(g.w * 0.4), 24):
			var probe := Vector2(x, y)
			if g.input.deploy_pick(g, probe, 0) < 0 and g.input.button_at(g, probe) == "":
				empty = probe
				break
		if empty != Vector2.ZERO: break
	check(empty != Vector2.ZERO and empty.x + g.w * 0.5 < g.field.end.x, "found empty ground for pan swipe")
	var swipe_end = Vector2(minf(empty.x + g.w * 0.5, g.field.end.x - 4), empty.y)
	touch(empty,true)
	move(swipe_end)
	touch(swipe_end,false)
	await RenderingServer.frame_post_draw
	check(g.deploy_shift==0 and g.preview==g.NO_CELL,"swipe without placing")
	await button("menu")
	await button("restart")
	await button("forfeit")
	check(g._on_map() and g.world.r.army[realm_home].size()==army_before+1 and g.world.r.spent[realm_home],"withdrawal keeps surviving companies")
	check(g.world.r.money[0] <= gold_after, "forfeiting awards no recovery gold")
	await button("realm_day")
	check(g.world.r.day == 3, "advance Ember campaign day")
	await button("realm_exit")
	await button("realm_confirm")
	shot("home")
	var original_factions = g.game.factions.duplicate()
	await button("book")
	check(g.book.active == 0 and g.book.faction == g.Pixels.VICTORIA, "home book opens on Victoria")
	check(g.book.country(g.book.pair[0]) == g.Pixels.VICTORIA and g.book.country(g.book.pair[1]) == g.Pixels.GAUL, "Victoria and Gaul comparison")
	shot("home_book")
	await button("book_factions")
	await button("book_nation_1")
	await button("book_pick_9")
	await button("book_rules")
	await button("book_close")
	check(g.game.factions == original_factions and g.pixels.factions == original_factions, "browsing leaves match selection unchanged")
	for mode in ["mode_lan","mode_remote","mode_ai"]:
		if mode != "mode_ai": await button("network_select")
		await button(mode)
		check(g.buttons.has("camp_menu" if mode == "mode_ai" else "home") and g.game.gold == [550,550],"mode can return without spending")
		check(g.game.life == [10, 10] and g.game.cfg.rounds == (15 if mode == "mode_ai" else 12), "competitive match settings")
		if mode == "mode_ai":
			var defaults = [g.Pixels.GAUL, g.Pixels.VICTORIA]
			check(g.game.factions == defaults and g.pixels.factions == defaults, "first AI match is Gaul against Victoria")
			await button("camp_menu")
			await button("book")
			check(g.book.faction == g.Pixels.GAUL, "room book follows the player")
			await button("book_close")
			await button("faction_1")
			await button("country_0")
			await button("camp_menu")
		await button("home")
	await button("book")
	check(not g.book.rules and g.book.faction == g.Pixels.RHINE and g.book.pair[0] == 9, "home book keeps the last selection")
	await button("book_close")
	await button("mode_ai")
	check(g.game.factions == [g.Pixels.GAUL, g.Pixels.GAUL] and g.pixels.factions == g.game.factions, "AI re-entry keeps a chosen mirror match")
	check_team_colors()
	check_kits()
	await check_book()
	await check_rhine()
	await check_crowded_rim()
	# Restart normally randomizes the next campaign. Restore the original Gaul fixture.
	g.game = g.Model.new(1221)
	await check_room()
	shot("initial")
	await button("opening_0")
	check(g.game.gold[0] == 230 and g.game.armies[0].size() == 3, "starting package")
	await RenderingServer.frame_post_draw
	var default_deploy_zoom: float = g.deploy_zoom
	check(is_equal_approx(default_deploy_zoom, g.camera.default_deploy_zoom(g)), "deployment opens at the default zoom")
	if g.game.layout_revision >= g.game.EXPANDED_LAYOUT:
		var visible: Rect2 = g._deploy_view()
		var home_zone: Rect2 = g.game.zone(0)
		var enemy_zone: Rect2 = g.game.zone(1)
		check(visible.position.x > home_zone.position.x and visible.end.x < enemy_zone.end.x and visible.position.y > home_zone.position.y and visible.end.y < home_zone.end.y, "default view excludes outer deployment edges")
	if g.renderer.compact_draft(g):
		var mark: Vector2 = g.renderer.hidden_anchor(g)
		check(g.renderer.hidden_opening(g), "first-round mark")
		check(not g.buttons.has("deploy_view") and not g.buttons.has("deploy_side"), "camera buttons removed")
		g._pan(Vector2(-100, 0))
		await RenderingServer.frame_post_draw
		var shifted: Vector2 = g.renderer.hidden_anchor(g)
		check(shifted.is_equal_approx(mark - Vector2(100, 0)) and g._button_at(shifted) == "", "enemy ground mark pans with terrain and accepts no input")
		shot("hidden_enemy")
		g._fit()
		await RenderingServer.frame_post_draw
	var cards = [1,3,0,2,4,5,6,31]
	for i in range(1,cards.size()):
		var prev: Rect2 = g.buttons["kind_"+str(cards[i-1])]
		var next: Rect2 = g.buttons["kind_"+str(cards[i])]
		check(prev.position.x < next.position.x and (prev.end.x <= next.position.x or is_equal_approx(prev.end.x, next.position.x)), "tier-ordered card hit areas may share an edge but never overlap")
	shot("deploy")
	await RenderingServer.frame_post_draw
	check(is_equal_approx(g.deploy_zoom, default_deploy_zoom), "reset restores initial deployment zoom")
	check(absf(g.project(g.game.board.get_center()).x - g.field.get_center().x) < 0.01, "deployment default view centers on the midline")
	var home_span = g.field.get_center().x - g.project(g.game.zone(0).end).x
	var enemy_span = g.project(g.game.zone(1).position).x - g.field.get_center().x
	check(absf(home_span - enemy_span) < 0.01 and home_span > 0.0, "deployment default view shows equal home and enemy spans")
	var tagged_company = g.game.armies[0][0]
	check(g.deploy_tags.has(tagged_company.id),"deployment banner drawn for company")
	await tap(g.deploy_tags[tagged_company.id][1].get_center())
	check(g.selected_id == tagged_company.id,"tapping deployment banner selects company")
	await tap(g.field.get_center() + Vector2(120, 0))
	check(g.selected_id < 0 or g.selected_id != tagged_company.id,"tap away clears company selection")
	g.deploy_zoom = 1.0
	g._layout()
	await button("kind_6")
	check(g.notice.contains("需动员精锐") and g.preview == g.NO_CELL, "locked card explains elite mobilization")
	check(g.renderer.card_hint == g.game.unit(6).name and g.renderer.card_hint_left > 0, "locked card identifies the unit")
	await button("kind_3")
	check(g.notice_time <= 0 and g.selected_kind == 3, "new pick immediately replaces the previous card notice")
	check(g.game.gold[0] == 110 and g.game.armies[0].back().kind == 3 and g.selected_id == g.game.armies[0].back().id,"buy archers at tier one")
	await button("undo_buy")
	await button("upgrade")
	check(g.buttons.has("confirm_upgrade"),"tier two is affordable immediately")
	await button("close")
	var guard = g.game.armies[0][0]
	var old = g.project(g.game.center(0,0,guard.cell))
	var target = free_tap(guard.kind, Vector2i(13,6))
	var target_cell = g.game.snap_cell(0,guard.kind,g.unproject(target))
	touch(old,true)
	move(target)
	touch(target,false)
	await RenderingServer.frame_post_draw
	check(guard.cell == target_cell and g.game.gold[0] == 230,"green company moves without repurchase")
	var blade = g.game.armies[0][1]
	var blade_position = g.project(g.game.center(0,1,blade.cell))
	touch(target,true)
	move(blade_position)
	touch(blade_position,false)
	await RenderingServer.frame_post_draw
	check(guard.cell == target_cell,"invalid move restores position")
	await tap(blade_position)
	await button("undo_buy")
	check(g.game.gold[0] == 330 and g.game.find_company(0, blade.id).is_empty(), "full refund")
	await button("kind_2")
	await tap(blade_position)
	check(g.preview == g.NO_CELL,"locked troop cannot be bought")
	await button("kind_1")
	check(g.game.gold[0] == 230 and g.preview == g.NO_CELL,"tap charges once")
	await button("undo_buy")
	await tap(blade_position)
	check(g.game.gold[0] == 330 and g.preview == blade.cell,"manual ground preview before payment")
	g._command("kind_0")
	g._command("kind_1")
	check(g.preview == blade.cell,"no drift when switching formation sizes")
	await button("cancel")
	check(g.preview == g.NO_CELL,"cancel deployment")
	var card = g.buttons.kind_1.get_center()
	var conflict = target
	touch(card,true)
	move(conflict)
	await RenderingServer.frame_post_draw
	shot("conflict")
	touch(conflict,false)
	await RenderingServer.frame_post_draw
	check(g.game.gold[0] == 330 and g.selected_id == -1,"overlap cancels without payment or selection")
	touch(card,true)
	var outside = g.project(g.game.board.get_center())
	move(outside)
	touch(outside,false)
	await RenderingServer.frame_post_draw
	check(g.game.gold[0] == 330 and g.preview == g.NO_CELL,"outside drop cancels")
	touch(card,true)
	move(target)
	move(outside)
	touch(outside,false)
	check(g.game.gold[0] == 330 and g.hover_cell == g.NO_CELL,"leaving the zone cancels drag")
	# The expanded deployment grid can put a legal model cell outside the
	# current viewport or behind the controls. Drag to a visible legal cell.
	var dest = free_tap(1, Vector2i(2, 4))
	var dest_cell = g.game.snap_cell(0, 1, g.unproject(dest))
	touch(card,true)
	move(dest)
	await RenderingServer.frame_post_draw
	shot("preview")
	check(g.game.gold[0] == 330 and g.hover_cell == dest_cell,"hover before payment")
	touch(dest,false)
	await RenderingServer.frame_post_draw
	check(g.game.gold[0] == 230 and g.game.armies[0].size() == 3,"release deploys once")
	var cell_a = g.project(Vector2(100, 200))
	var cell_b = g.project(Vector2(100, 200) + Vector2(g.game.PITCH.x, 0))
	var cell_c = g.project(Vector2(100, 200) + Vector2(0, g.game.PITCH.y))
	check(absf((cell_b - cell_a).length() / (cell_c - cell_a).length() - g.game.PITCH.x / g.game.PITCH.y) < 0.001,"deploy cells keep uniform aspect")
	g.deploy_zoom = 1.0
	g._layout()
	var deploy_probe = g.field.get_center() + Vector2(65, 5)
	var deploy_anchor = g.unproject(deploy_probe)
	wheel(deploy_probe,MOUSE_BUTTON_WHEEL_UP)
	check(g.deploy_zoom > 1.0 and g.unproject(deploy_probe).distance_to(deploy_anchor) < 0.01,"deploy wheel zoom anchors at pointer")
	wheel(deploy_probe,MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(g.deploy_zoom,1.0) and g.unproject(deploy_probe).distance_to(deploy_anchor) < 0.01,"deploy wheel zoom reverses")
	check(not g.buttons.has("zoom_in") and not g.buttons.has("zoom_out"),"deployment uses wheel and pinch without zoom buttons")
	g._command("deploy_view")
	await RenderingServer.frame_post_draw
	var overview_rect = Rect2(g.project(g.game.deploy_bounds.position), g.project(g.game.deploy_bounds.end) - g.project(g.game.deploy_bounds.position))
	check(g.field.grow(0.01).encloses(overview_rect) and is_equal_approx(overview_rect.size.aspect(), g.game.deploy_bounds.size.aspect()),"deploy overview fits bounds uniformly")
	g._command("deploy_view")
	await RenderingServer.frame_post_draw
	check(is_equal_approx(g.deploy_zoom, default_deploy_zoom), "leaving deploy overview restores default zoom")
	await button("start")
	check(g.game.phase == "battle", "start with a newly recruited company enters battle")
	if g.game.phase != "battle":
		quit(1)
		return
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	if g.buttons.has("toggle_flags") and not g.flags_visible: await button("toggle_flags")
	# A company behind the HUD now keeps its own anchor instead of borrowing an open slot.
	if not g.flags.has(0):
		g._pan(g.field.get_center() - g.project(g._company_pos(g.game.fighter(0))))
		await RenderingServer.frame_post_draw
	var flag = g.flags[0].get_center()
	var point = g.project(Vector2(580,245) + g.game.arena_offset)
	touch(flag,true)
	move(point)
	touch(point,false)
	await RenderingServer.frame_post_draw
	check(g.game.cp[0] == 4 and g.selected_id == 0,"drag a flag to issue an order")
	await button("undo")
	check(g.game.cp[0] == 5,"refund paused order")
	var first_company = g.game.fighter(0).company
	check(first_company.orders.is_empty() and not first_company.regrouping and first_company.regroup_point == Vector2.ZERO,"undo restores the idle regroup state")
	await tap(g.flags[0].get_center())
	check(g.selected_id == -1,"tap again to deselect")
	await tap(g.flags[0].get_center())
	check(g.selected_id == 0,"select by flag")
	var a = g.field.get_center()
	var b = a + Vector2(65,5)
	var initial_zoom = g.zoom
	var anchor = g.unproject(b)
	wheel(b,MOUSE_BUTTON_WHEEL_UP)
	check(g.zoom > initial_zoom and g.unproject(b).distance_to(anchor) < 0.01,"wheel zoom anchors at pointer")
	wheel(b,MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(g.zoom,initial_zoom) and g.unproject(b).distance_to(anchor) < 0.01,"wheel reverses")
	anchor = g.unproject((a+b)/2)
	touch(a,true)
	touch(b,true,1)
	move(b+Vector2(65,0),1)
	check(g.unproject((a+b+Vector2(65,0))/2).distance_to(anchor) < 0.01,"pinch follows moving midpoint")
	touch(b,false,1)
	touch(a,false)
	check(g.zoom > initial_zoom*1.9 and g.game.cp[0] == 5,"pinch without spending")
	# The larger battle viewport can put a company under the pinch midpoint.
	await RenderingServer.frame_post_draw
	for offset in [Vector2.ZERO, Vector2(95, 0), Vector2(-95, 0), Vector2(0, 75), Vector2(120, 60)]:
		var ground: Vector2 = g.field.get_center() + offset
		if g._unit_at(ground, 0) < 0 and g._unit_at(ground, 1) < 0 and g._locator_at(ground) < 0:
			a = ground
			break
	touch(a,true)
	check(g.gesture == "ground", "pan starts on open ground")
	move(a+Vector2(35,0))
	touch(a+Vector2(35,0),false)
	check(g.game.cp[0] == 5,"pan without spending")
	await switch_battle_view()
	var arena = g.game.BATTLEFIELD
	var view = Rect2(g.project(arena.position), g.project(arena.end) - g.project(arena.position))
	var canvas := Rect2(0, 0, g.w, g.h)
	check(view.grow(0.01).encloses(canvas) and view.get_center().is_equal_approx(canvas.get_center()), "fog-limited overview fills the canvas and stays centered")
	check(is_equal_approx(view.size.aspect(), arena.size.aspect()), "uniform field projection")
	check(is_equal_approx(g.zoom, g.camera.battle_min_zoom(g)), "overview stops at the fog-limited minimum")
	await tap(g.project(Vector2(580,325) + g.game.arena_offset))
	await tap(g.project(Vector2(680,345) + g.game.arena_offset))
	check(g.game.cp[0] == 5,"tapping ground never spends points")
	var bottom_world = Vector2(arena.get_center().x, arena.end.y - 4)
	var bottom_drop = Vector2(g.w * 0.5, g.h - 12)
	g._fit(g.camera.battle_min_zoom(g) * 1.4)
	g._pan(bottom_drop - g.project(bottom_world))
	var bottom_company = g.game.fighter(0)
	var bottom_shift: Vector2 = bottom_world + Vector2(0, -140) - bottom_company.company.center
	var bottom_point: Vector2 = g.game.waypoint(bottom_company.kind,bottom_world)
	bottom_company.company.center += bottom_shift
	for man in bottom_company.company.men:
		man.pos += bottom_shift
		man.last_pos += bottom_shift
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.field.has_point(bottom_drop) and g.game.BATTLEFIELD.has_point(g.unproject(bottom_drop)),"bottom drop is battlefield below the input viewport")
	check(g.input.button_at(g,bottom_drop) == "","bottom drop avoids command buttons")
	await drag_unit(0,bottom_drop)
	var bottom_ordered: bool = g.game.cp[0] == 4 and g.game.fighter(0).company.orders.size() == 1 and g.game.fighter(0).company.orders[0].point.distance_to(bottom_point) < 1
	if not bottom_ordered:
		print("Bottom drag diagnostics: cp=",g.game.cp[0]," orders=",g.game.fighter(0).company.orders," selected=",g.selected_id," gesture=",g.gesture," notice=",g.notice," expected=",bottom_point," unprojected=",g.unproject(bottom_drop))
	check(bottom_ordered,"drag command reaches open ground at the bottom edge")
	await button("undo")
	bottom_company.company.center -= bottom_shift
	for man in bottom_company.company.men:
		man.pos -= bottom_shift
		man.last_pos -= bottom_shift
	await switch_battle_view()
	await drag_unit(0,g.project(Vector2(580,325) + g.game.arena_offset))
	await drag_unit(0,g.project(Vector2(680,345) + g.game.arena_offset))
	check(g.game.cp[0] == 3 and g.game.fighter(0).company.orders.size() == 1,"second drag replaces movement")
	shot("orders")
	await button("undo")
	check(g.game.cp[0] == 4 and g.game.fighter(0).company.orders.size() == 1,"undo paused order")
	await drag_unit(0,g.project(Vector2(760,440) + g.game.arena_offset))
	check(g.game.fighter(0).company.orders.size() == 1,"replace waypoint")
	await button("undo")
	check(g.game.fighter(0).company.orders[0].point.distance_to(Vector2(580,325) + g.game.arena_offset) < 1,"restore overwritten path")
	await button("menu")
	await button("restart")
	await button("close")
	check(g.game.phase == "battle","cancel restart")
	await button("pause")
	await button("pause")
	check(g.undo_orders.is_empty(),"resume commits commands")
	while g.game.tick < 240 and g.game.phase == "battle": g.game.step()
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	shot("battle")
	while g.game.phase == "battle": g.game.step()
	g._process(0.016)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.in_result_hold() and not g.buttons.has("next"), "battle end holds on idle units before showing the result page")
	shot("result_hold")
	var next_gold = g.game.gold[0] + g.game.next_income()
	g._process(1.1)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(not g.buttons.has("next") and g.buttons.has("start"), "bypass intermediate result")
	check(g.game.round_no == 2 and g.game.gold[0] == next_gold, "next round pays the previewed income")
	shot("next")
	g.deploy_zoom = 1.0
	g._layout()
	target = g.project(g.game.center(0,0,guard.cell))
	touch(target,true)
	move(old)
	touch(old,false)
	await RenderingServer.frame_post_draw
	check(guard.cell == target_cell,"old position locked")
	await tap(target)
	await button("sell")
	await button("close")
	check(g.game.gold[0] == next_gold,"cancel sale")
	await button("sell")
	await button("confirm_sell")
	check(g.game.find_company(0, guard.id).is_empty() and g.game.gold[0] == next_gold + 70, "confirm sale")
	await button("upgrade")
	shot("tech")
	await button("confirm_upgrade")
	check(g.game.tiers[0] == 2 and g.game.gold[0] == next_gold + 70 - 150, "purchase tier 2")
	await button("kind_5")
	check(g.game.armies[0].back().kind == 5, "newly mobilized unit recruits on tap")
	shot("mixed")
	await button("undo_buy")
	check(g.game.gold[0] == next_gold + 70 - 150, "revoke even after old sale")
	var kept_blade = g.game.armies[0].filter(func(c): return int(c.kind) == 1)[0]
	await tap(g.project(g.game.center(0, 1, kept_blade.cell)))
	await button("sell")
	await button("confirm_sell")
	check(g.game.gold[0] == next_gold + 140 - 150 and g.game.armies[0].size() == 1, "confirm another old sale this round")
	await button("kind_4")
	await button("cancel")
	var rider = g.game.armies[0].back()
	await button("start")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	if g.buttons.has("toggle_flags") and not g.flags_visible: await button("toggle_flags")
	await switch_battle_view()
	await tap(g.flags[rider.id].get_center())
	var enemy = g.game.fighters[g.game.sim.split]
	var rider_company = g.game.fighter(rider.id).company
	await tap(g.project(enemy.company.center))
	check(g.game.cp[0] == 5 and rider_company.orders.is_empty(),"tapping enemy does not attack")
	rider_company.charge_turn_ticks = 12
	rider_company.charge_turn_dir = Vector2.RIGHT
	rider_company.charging = true
	for man in rider_company.men:
		man.run_up = g.game.sim.RUN_UP
	await drag_unit(rider.id,g.project(enemy.company.center))
	check(rider_company.orders.size() == 1 and rider_company.orders[0].target == enemy.unit and g.game.cp[0] == 4,"drag to enemy formation to lock attack")
	shot("rider_attack")
	await button("undo")
	check(rider_company.charge_turn_ticks == 12 and rider_company.charge_turn_dir == Vector2.RIGHT and rider_company.charging,"undo restores cavalry turn recovery")
	check(rider_company.men.all(func(man): return man.run_up == g.game.sim.RUN_UP),"undo restores every rider's charge run-up")
	# Keep the route through the enemy, but drop beyond any second company or banner.
	rider_company.charge_turn_ticks = 0
	rider_company.charge_turn_dir = Vector2.ZERO
	rider_company.charge_through_ticks = 6
	rider_company.charge_through_dir = Vector2.RIGHT
	var direction: Vector2 = rider_company.center.direction_to(enemy.company.center)
	var drop := Vector2.INF
	for distance in range(300, 1050, 50):
		var beyond: Vector2 = enemy.company.center + direction * distance
		var candidate: Vector2 = g.project(beyond)
		if g.game.BATTLEFIELD.has_point(beyond) and g.field.has_point(candidate) and g._attack_at(candidate) < 0:
			drop = candidate
			break
	check(drop.is_finite(), "open ground beyond enemy")
	if not drop.is_finite():
		quit(1)
		return
	touch(g.flags[rider.id].get_center(),true)
	move(drop)
	await RenderingServer.frame_post_draw
	check(g.attack_hint.begins_with("沿途攻击") and g.game.cp[0] == 5,"preview passing attack without charge")
	touch(drop,false)
	await RenderingServer.frame_post_draw
	check(g.attack_hint.begins_with("沿途攻击") and g.game.cp[0] == 4,"drag behind enemy for one point")
	shot("rider_pass")
	await button("undo")
	check(rider_company.charge_through_ticks == 6 and rider_company.charge_through_dir == Vector2.RIGHT,"undo restores an interrupted breakthrough")
	await drag_unit(rider.id,g.project(Vector2(390,-150) + g.game.arena_offset))
	var c = g.game.fighter(rider.id).company
	await button("pause")
	await drag_unit(rider.id,g.project(enemy.company.center))
	check(g.game.cp[0] == 3 and c.orders.size() == 1 and c.orders[0].target == enemy.unit,"redirect marching cavalry to enemy")
	await drag_unit(rider.id,g.project(Vector2(100,780) + g.game.arena_offset))
	check(g.game.cp[0] == 2 and c.orders.size() == 1 and c.orders[0].target < 0 and c.orders[0].point.distance_to(Vector2(100,780) + g.game.arena_offset) < 1,"turn cavalry away from attack immediately")
	await button("pause")
	shot("rerouted")
	await button("menu")
	await button("restart")
	await button("restart_final")
	check(g.game.phase == "opening" and g.room.active and g.buttons.has("room_continue"),"restart returns to room")
	await button("room_continue")
	await button("opening_2")
	check(g.game.gold[0] == 250 and g.game.armies[0][2].kind == 1,"shield opening includes a swordsman")
	g.deploy_zoom = 1.0
	g._layout()
	await button("upgrade")
	await button("confirm_upgrade")
	await tap(g.project(g.game.center(0, 1, g.game.armies[0][2].cell)))
	await button("undo_buy")
	await button("kind_2")
	check(g.selected_id == g.game.armies[0].back().id, "pikes selectable immediately")
	await button("cancel")
	check(g.game.gold[0] == 50 and g.game.armies[0].size() == 3 and g.game.armies[0].back().kind == 2, "replace swordsman with pikes on turn one")
	shot("opening_pikes")
	await button("upgrade")
	check(not g.buttons.has("confirm_upgrade"),"no upgrade on credit")
	await button("close")
	await button("start")
	while g.game.tick < 65 and g.game.phase == "battle": g.game.step()
	g._fit(g.MAX_ZOOM)
	g._pan(g.field.get_center()-g.project(g.game.fighters[2].company.center))
	await RenderingServer.frame_post_draw
	shot("pikes")
	await check_ranges()
	g.queue_free()
	await create_timer(0.2).timeout
	print("Mobile ",root.size," failures ",failures)
	quit(1 if failures else 0)
