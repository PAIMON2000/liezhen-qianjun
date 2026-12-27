extends "res://tests/campaign_touch.gd"

func audit(page: String) -> void:
	var screen := Rect2(0, 0, g.w, g.h).grow(0.01)
	for key in g.buttons:
		var box: Rect2 = g.buttons[key]
		check(screen.encloses(box), "%s %s fits" % [page, key])
		var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
		check(content.encloses(box), "%s %s inside content safe area" % [page, key])
		for other in g.buttons:
			if key < other:
				check(not box.intersects(g.buttons[other]), "%s buttons %s and %s overlap" % [page, key, other])
	shot("honors_" + page)

func run() -> void:
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	g = load("res://skins/golden_plain.tscn").instantiate()
	root.add_child(g)
	g.career = preload("res://src/career.gd").new("")
	g.honors = preload("res://src/honors.gd").new(g.career, "")
	for i in 5:
		await process_frame
	var original = g.pixels.factions.duplicate()
	g.honors.record_match(0, 0, 0, "ai", "touch")
	g.honors.record_match(1, 0, 0, "daily", "sample-day")
	g.career.record_clear(0, "")
	await button("honors")
	audit("mastery")
	check(not g.buttons.has("mode_ai"), "modal honors")
	for i in 16:
		check(g.buttons.has("honor_faction_%d" % i), "display all factions")
	await button("honor_faction_15")
	check(g.honors.faction == 15 and g.pixels.factions == original, "preview is independent of party")
	await button("honor_tab_1")
	audit("records")
	await button("honor_tab_2")
	audit("awards")
	await button("honor_next")
	check(not g.buttons.has("honor_next"), "bounded award pages")
	await button("honor_award_6")
	audit("outfit")
	await button("honor_equip")
	check(g.honors.equipped("flag") == 6, "flag equipped")
	await button("honor_title")
	await button("honor_preview_7")
	audit("locked")
	check(not g.buttons.has("honor_equip"), "locked preview has no action")
	await button("honor_preview_1")
	await button("honor_equip")
	check(g.honors.equipped("title") == 1 and g.honors.equipped("flag") == 6, "independent title")
	await button("honor_back")
	check(g.dialog == "" and g.buttons.has("mode_ai"), "exit to menu")
	audit("equipped")
	await _quick_match()
	g.queue_free()
	for i in 6:
		await process_frame
	print("Honors UI ", root.size, " failures ", failures)
	quit(int(failures > 0))

# End the fight by elimination, retaining both the normal result transition and the
# live screen's accounting hooks. This does not measure gameplay balance.
func _quick_match() -> void:
	var before: int = g.honors.stats().games
	await button("mode_ai")
	await button("quick")
	await button("room_continue")
	await button("opening_0")
	await button("start")
	if g.dialog == "reserve": await button("commit_draft")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("toggle_flags")
	check(g.game.phase == "battle" and g.game.cfg.rounds == 7 and g.game.life == [5, 5], "quick rules")
	shot("honors_field")
	var image := root.get_texture().get_image()
	var found := false
	var cloth: Color = preload("res://src/honors_view.gd").COLORS[6][0]
	for c in g.game.armies[0]:
		if not g.flags.has(c.id):
			continue
		var origin := Vector2i(g.to_global(g.flags[c.id].position))
		var area := image.get_region(Rect2i(origin, Vector2i(Vector2(18, 18) * g.scale)))
		for x in area.get_width():
			for y in area.get_height():
				if area.get_pixel(x, y).to_html(false) == cloth.to_html(false):
					found = true
	check(found, "equipped flag cloth visible on player tags")
	g.set_process(false)
	g.game.round_no = 7
	for c in g.game.sim.army.slice(g.game.sim.split):
		for m in c.men:
			m.hp = 0
		c.alive = 0
	g.paused = false
	g._process(0.2)
	await RenderingServer.frame_post_draw
	check(g.game.phase == "result" and g.game.match_over, "quick final result")
	check(g.in_result_hold() and g.honors.stats().games == before, "result hold delays settlement while units stand idle")
	g._process(1.1)
	check(not g.in_result_hold() and g.honors.stats().games == before + 1, "counts quick match after the result hold")
	g.flow.finish(g)
	g._process(0.2)
	check(g.honors.stats().games == before + 1 and g.career.row().games == 0, "settles once without changing online scores")
	shot("honors_quick_result")
