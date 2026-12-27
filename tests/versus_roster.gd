extends SceneTree

var g
var failures = 0

var start_event = {"type":"start","seat":0,"host":0,"guest":1,"seed":123}

func poll():
	return JSON.stringify(start_event)

func _init():
	call_deferred("run")

func check(ok, what):
	if not ok:
		failures += 1
		push_error(what)

func tap(point):
	g._press(0,point)
	g._release(0,point)
	await RenderingServer.frame_post_draw

func run():
	var requested = root.size
	root.unresizable = true
	root.size = requested
	g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	g.set_process(false)
	g.room.active = false
	for i in 4: await process_frame
	g.link = self
	g.connecting = true
	g._online_event()
	check(g.game.features != null,"legacy room defaults to forest")
	start_event.map = 0
	g.connecting = true
	g._online_event()
	check(g.game.features == null,"explicit plain map preserved")
	g.link = null
	for nation in g.game.cfg.factions.size():
		for seat in 2:
			var ids = [0,0]
			ids[seat] = nation
			g.duel = g.Versus.new(seat,ids,123)
			g._set_online_board(g.duel.draft())
			g._command("opening_0")
			await RenderingServer.frame_post_draw
			check(g.game.features != null,"forest by default")
			var zone = g.game.zone(seat)
			var ezone = g.game.zone(1 - seat)
			check(g.game.GRID==Vector2i(36,56) and is_equal_approx(g.game.board.get_center().x - g.game.zone(0).end.x,80.0),"wider rear, expanded flanks and fixed frontline")
			check(g.game.deployment_grid()==Vector2i(9,14),"all factions and both seats share the expanded square grid")
			var zone_screen = Rect2(g.project(zone.position), g.project(zone.end) - g.project(zone.position))
			check(is_equal_approx(zone_screen.size.aspect(), zone.size.aspect()), "unstretched deployment cells")
			if g.deploy_overview:
				check(absf(g.project(g.game.board.get_center()).x - g.field.get_center().x) < 0.01, "overview centered on midline")
			var home_inner: float = g.project(zone.end).x if seat == 0 else g.project(zone.position).x
			var enemy_inner: float = g.project(ezone.position).x if seat == 0 else g.project(ezone.end).x
			var home_span = absf(g.field.get_center().x - home_inner)
			var enemy_span = absf(enemy_inner - g.field.get_center().x)
			if g.deploy_overview:
				check(absf(home_span - enemy_span) < 0.01, "equal home and enemy spans")
			var roster = g.game.recruits(seat)
			check(roster.size()==8,"eight recruits per faction")
			var positions = {}
			check(g.buttons.has("start"),"lock formation")
			var primary = g.buttons.start
			for kind in roster:
				var key = "kind_"+str(kind)
				var rect = g.buttons[key]
				check(g.Pixels.portrait_region(kind,nation).has_area(),"portrait "+key)
				check(Rect2(0,g.field.end.y,g.w,g.h-g.field.end.y).encloses(rect),"inside bar "+key)
				check(rect.size.x >= (44 if g.renderer.compact_draft(g) else 122) and rect.size.y >= 40,"touch target "+key)
				for other in g.buttons:
					if other!=key: check(not rect.intersects(g.buttons[other]),"overlap "+key+" with "+other)
				positions[key] = rect
			if "--shots" in OS.get_cmdline_user_args() and seat == 1 and nation == 0:
				root.get_texture().get_image().save_png("res://.work/guest_%d.png" % root.size.x)
			if "--shots" in OS.get_cmdline_user_args() and seat == 0:
				root.get_texture().get_image().save_png("res://.work/pvp_%d_%d.png" % [nation,root.size.x])
			if not g.deploy_overview:
				g._command("deploy_view")
				await RenderingServer.frame_post_draw
			var overview_zone = Rect2(g.project(zone.position), g.project(zone.end) - g.project(zone.position))
			check(g.deploy_overview and g.field.has_point(g.project(g.game.zone(1).end)) and g.field.grow(0.01).encloses(overview_zone),"full overview")
			for cell in [g.game.snap_cell(seat, roster[0], zone.position), g.game.snap_cell(seat, roster[0], zone.end)]:
				var point = g.project(g.game.center(seat,roster[0],cell))
				var area: Rect2i = g.game.deployment_rect(roster[0], cell)
				check(g.field.has_point(point) and area.position % Vector2i(4,4) == Vector2i.ZERO and Rect2i(Vector2i.ZERO, g.game.GRID).encloses(area) and g.game.snap_cell(seat, roster[0], g.unproject(point))==cell,"square edge placement")
			if "--shots" in OS.get_cmdline_user_args() and seat == 0 and nation == 0:
				root.get_texture().get_image().save_png("res://.work/overview_%d.png" % root.size.x)
			g._command("deploy_view")
			await RenderingServer.frame_post_draw
			check(not g.deploy_overview and is_equal_approx(g.deploy_zoom, g.camera.default_deploy_zoom(g)),"restore focus")
			for kind in roster:
				var count: int = g.game.armies[seat].size()
				var gold: int = g.game.gold[seat]
				await tap(positions["kind_"+str(kind)].get_center())
				check(g.selected_kind==kind,"tap "+str(kind))
				if g.game.armies[seat].size() > count:
					await tap(g.buttons.undo_buy.get_center())
					check(g.game.armies[seat].size()==count and g.game.gold[seat]==gold,"undo direct recruitment for local seat")
			var c = g.game.armies[seat][0]
			await tap(g.project(g.game.center(seat,c.kind,c.cell)))
			check(g.buttons.has("cancel") and g.buttons.has("undo_buy"),"actions")
			check(g.buttons.get("undo_buy") == primary, "fixed primary action")
			for key in positions:
				check(positions[key]==g.buttons[key],"fixed cards "+key)
			await tap(g.buttons.cancel.get_center())
			check(g.buttons.get("start") == primary, "cancel restores same primary slot")
	check(root.size == requested, "fixed test viewport")
	print("PVP ",root.size," failures ",failures)
	quit(int(failures>0))
