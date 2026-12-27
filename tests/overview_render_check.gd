extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func run() -> void:
	var g = load("res://skins/golden_plain.tscn").instantiate()
	g.career = preload("res://src/career.gd").new("")
	root.add_child(g)
	for i in 6: await process_frame
	g.set_process(false)
	g.daily.refresh(1797868800)
	g.flow.play_daily(g)
	g._refresh_map()
	var normal_depth: float = g.renderer.war_fog_depth(g)
	g._zoom(0.01, Vector2(g.w * 0.75, g.h * 0.5))
	g.queue_redraw()
	for i in 4: await process_frame
	var screen := Rect2(0, 0, g.w, g.h)
	var world: Rect2 = g.game.BATTLEFIELD
	var projected := Rect2(g.project(world.position), world.size * g._deploy_scale())
	check(g.deploy_zoom > g.FULL_VIEW and is_equal_approx(g.deploy_zoom, g.camera.deploy_min_zoom(g)), "wheel stops at the fog-limited deployment zoom")
	check(projected.grow(0.01).encloses(screen) and projected.get_center().is_equal_approx(screen.get_center()), "overview fills the canvas including the HUD")
	check(projected.grow(-g.renderer.war_fog_depth(g)).has_point(screen.get_center()), "clear ground remains in the middle")
	var depth: float = g.renderer.war_fog_depth(g)
	var arena_height: float = g.game.BATTLEFIELD.size.y * g._deploy_scale()
	check(depth < normal_depth and depth < arena_height * 0.17, "overview fog leaves the battlefield centre clear")
	# The camera transition must use the zoom of the phase actually drawn.
	g.zoom = g.MAX_ZOOM
	check(is_equal_approx(g.renderer.war_fog_depth(g), depth), "deploy fog ignores inactive battle zoom")
	var tags: Array = g.deploy_tags.values()
	check(tags.size() == g.game.armies[0].size() + g.game.armies[1].size(), "daily overview draws all preset formations")
	for side in 2:
		for company in g.game.armies[side]:
			if not g.deploy_tags.has(company.id): continue
			var tag: Rect2 = g.deploy_tags[company.id][1]
			var center: Vector2 = g.game.center(side, company.kind, company.cell, company.get("rot", 0), company.get("density", 0))
			check(tag.size.x <= 28 and tag.size.y <= 12 and tag.get_center().is_equal_approx(g.project(center)), "overview badge fits and remains anchored")
			check(g.input.deploy_pick(g, tag.get_center(), side) == company.id, "overview badge still selects its company")
	for i in tags.size():
		for j in range(i + 1, tags.size()):
			check(not Rect2(tags[i][1]).intersects(tags[j][1]), "daily overview badges do not overlap")
	if "--shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/overview_fog_daily.png")
	g.deploy_zoom = 1.0
	g.deploy_center = g.game.board.get_center()
	g.queue_redraw()
	for i in 3: await process_frame
	check(not g.deploy_tags.is_empty() and Rect2(g.deploy_tags.values()[0][1]).size.x >= 38, "near view restores detailed pennants")
	check(g.game.start(), "daily battle starts")
	g._layout()
	g._fit(g.FULL_VIEW)
	check(g.zoom > g.FULL_VIEW and g._overview_centered(), "battle overview uses the same fog-limited zoom")
	projected = Rect2(g.project(world.position), world.size * g._battle_scale())
	check(projected.grow(0.01).encloses(screen) and projected.get_center().is_equal_approx(screen.get_center()), "battle overview fills the canvas")
	g._pan(Vector2(10000, 10000))
	projected = Rect2(g.project(world.position), world.size * g._battle_scale())
	check(projected.grow(0.01).encloses(screen), "panning at minimum zoom cannot expose empty outskirts")
	g.queue_free()
	await process_frame
	print("Overview render failures ", failures)
	quit(int(failures > 0))
