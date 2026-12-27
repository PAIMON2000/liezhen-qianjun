extends "res://tests/campaign_touch.gd"

func _check_layout() -> void:
	var screen := Rect2(0, 0, g.w, g.h).grow(0.01)
	var corner := Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)
	for key in g.buttons:
		var box: Rect2 = g.buttons[key]
		check(screen.encloses(box), "%s fits" % key)
		if g.game.phase == "opening" and not g._on_map():
			var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
			check(content.encloses(box), "%s inside content safe area" % key)
		check(not corner.intersects(box), "%s stays clear of platform controls" % key)
		for other in g.buttons:
			if key < other:
				check(not box.intersects(g.buttons[other]), "%s and %s overlap" % [key, other])

func run() -> void:
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.career = preload("res://src/career.gd").new("")
	root.add_child(g)
	for i in 5:
		await process_frame
	var layout: Dictionary = g.buttons.duplicate()
	var inks: Array = g.pixels.inks.duplicate()
	shot("skin_harvest")
	for i in [1, 2, 0]:
		await button("honors")
		await button("honor_tab_3")
		await button("honor_skin")
		await button("honor_preview_%d" % i)
		_check_layout()
		check(g.honors.active_skin() != i, "preview does not switch themes")
		shot("skin_gallery_%d" % i)
		if i > 0:
			check(not g.buttons.has("honor_equip"), "trial cannot be equipped")
			await button("honor_try")
		else:
			await button("honor_equip")
		check(g.honors.active_skin() == i, "theme applied")
		await button("honor_back")
		check(g.buttons == layout and g.pixels.inks == inks, "match controls and teams preserved")
		shot("skin_home_%d" % i)
		if i == 1:
			await button("mode_pve")
			_check_layout()
			await button("realm_slots")
			_check_layout()
			await button("realm_new_0")
			await button("realm_pick_0")
			await button("realm_begin")
			_check_layout()
			check(g._on_map() and g.UI.skin(g).id == "frost", "realm keeps the frost theme")
			shot("skin_realm")
			await button("realm_exit")
			await button("realm_confirm")
	g.honors.open()
	g.honors.handle("honor_tab_3")
	g.honors.handle("honor_skin")
	g.honors.handle("honor_preview_2")
	g.honors.handle("honor_try")
	await button("mode_ai")
	await button("quick")
	await button("room_continue")
	await button("opening_0")
	check(g.game.phase == "deploy" and g.UI.skin(g).id == "jade", "deployment keeps the jade theme")
	shot("skin_deploy")
	await button("start")
	if g.dialog == "reserve": await button("commit_draft")
	check(g.game.phase == "battle" and g.UI.skin(g).id == "jade", "battle keeps the jade theme")
	shot("skin_battle")
	g.queue_free()
	# With vsync disabled six render frames can finish before one audio mix.
	await create_timer(0.2).timeout
	print("Interface skin UI ", root.size, " failures ", failures)
	quit(int(failures > 0))
