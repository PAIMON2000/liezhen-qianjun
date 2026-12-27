extends "res://tests/campaign_touch.gd"

const PEERS := ["toggle_flags", "mini_map", "toggle_marks", "battle_stats", "policies", "book"]
const SIZES := [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1280, 720), Vector2i(2560, 1334)]

func set_view(size: Vector2i) -> void:
	var ratio := minf(size.x / 640.0, size.y / 360.0)
	g.w = size.x / ratio
	g.h = size.y / ratio
	g.scale = Vector2.ONE * ratio
	g._layout()

func select_skin(index: int) -> void:
	g.honors.active_skin()
	g.honors._trials[g.honors._profile] = index

func check_grid(layout: Dictionary, label: String) -> void:
	var safe: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
	for key in PEERS:
		check(layout.has(key), label + " visible " + key)
		if not layout.has(key): return
		var box: Rect2 = layout[key]
		check(safe.encloses(box) and box.size.y >= 44.0, label + " safe touch target " + key)
		for other in PEERS:
			if layout.has(other) and key != other: check(not box.intersects(layout[other]), label + " non-overlap " + key + " / " + other)
	for row in 3:
		var display: Rect2 = layout[PEERS[row]]
		var information: Rect2 = layout[PEERS[row + 3]]
		check(display.position.y == information.position.y and display.size == information.size and display.end.x + g.renderer.ribbon.COLUMN_GAP == information.position.x, label + " aligned row " + str(row))
	if g.renderer.compact_draft(g):
		var budget: Rect2 = g.renderer.budget_upgrade_bounds(g, g.UI.content_bounds(g.w))
		check(safe.encloses(budget) and budget.end.y == g.h - 66, label + " own budget rectangle")
		for key in PEERS:
			check(not budget.intersects(layout[key]), label + " budget clear of " + key)

func verify_rendered() -> void:
	for size in SIZES.slice(0, 3):
		root.content_scale_size = size
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.size = size
		await process_frame
		g._resize()
		for skin in [0, 1, 2]:
			select_skin(skin)
			g._fit()
			g.queue_redraw()
			await RenderingServer.frame_post_draw
			var label := "rendered %s / skin %d" % [str(size), skin]
			var layout: Dictionary = g.renderer.battle_ribbon_layout(g)
			check_grid(layout, label)
			for key in PEERS:
				check(g.buttons.has(key) and g.buttons[key] == layout[key], label + " rendered target " + key)
				if not g.buttons.has(key): return
				for other in g.buttons:
					if key != other: check(not g.buttons[key].intersects(g.buttons[other]), label + " clear of " + other)
			if g.buttons.has("upgrade"):
				for key in PEERS: check(not g.buttons.upgrade.intersects(g.buttons[key]), label + " upgrade clear of " + key)
			else:
				check(false, label + " mobilization accessible")
			await button("battle_stats")
			check(g.battle_stats_open and g.buttons.has("battle_stats_close") and not g.buttons.has("stats_taken"), label + " first-round empty panel")
			await button("battle_stats_close")
			check(not g.battle_stats_open and g.buttons.has("battle_stats"), label + " close restores peers")
			var markers: bool = g.damage_marks_visible
			await button("toggle_marks")
			check(g.damage_marks_visible != markers, label + " real touch toggles markers")
			await button("toggle_marks")
			if size == Vector2i(844, 390) and skin == 0 and "--capture" in OS.get_cmdline_user_args():
				root.get_texture().get_image().save_png("res://.work/deploy-panel-1228.png")
	print("Rendered deployment profiles 9")

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path = "user://deploy_panel_check_audio.cfg"
	g.sound.muted = true
	root.add_child(g)
	g._init_memory_placeholders()
	g.set_process(false)
	g.room.active = false
	g.home.mode = "ai"
	var model = g.Model.new(42, true)
	g.game = model
	g.options.configure_ai(model, false)
	model.enable_policies()
	model.phase = "deploy"
	model.versus = true
	var first: Vector2i = model.nearest_deployment_cell(0, model.recruits(0)[0], Vector2i(12, 6))
	var second: Vector2i = model.nearest_deployment_cell(1, model.recruits(1)[0], Vector2i(2, 6))
	check(model.buy(0, model.recruits(0)[0], first) == "" and model.buy(1, model.recruits(1)[0], second) == "", "real opening armies")
	g._fit()
	if DisplayServer.get_name() != "headless": await verify_rendered()
	var layouts := {}
	for skin in [0, 1, 2]:
		select_skin(skin)
		for size in SIZES:
			set_view(size)
			var label := "skin %d / %s" % [skin, str(size)]
			var layout: Dictionary = g.renderer.battle_ribbon_layout(g)
			check_grid(layout, label)
			layouts[label] = layout
			g.battle_tools_folded = true
			check(g.renderer.battle_ribbon_layout(g) == layout, label + " draft panel is discoverable even with battle folding remembered")
			g.gesture = "card"
			g.moved = true
			check(g.renderer.battle_ribbon_layout(g).keys() == ["menu"], label + " drag hides the panel")
			g._cancel_gesture()
			g.battle_tools_folded = false
	select_skin(0)
	set_view(SIZES[0])
	check(g.renderer.battle_stats_available(g) and g.renderer.battle_stat_rows(g).is_empty(), "first deployment offers an honest empty statistics state")
	g._command("battle_stats")
	check(g.battle_stats_open and g.dialog == "", "empty statistics is an overlay")
	g._command("battle_stats_close")
	check(not g.battle_stats_open, "empty statistics can close")
	model.policies_enabled = false
	model.faction_passives_enabled = false
	check(g.renderer.battle_ribbon_layout(g).has("policies"), "no-policy deployment preserves the tool slot")
	g._command("policies")
	check(g.notice.contains("暂无国策") and g.dialog == "", "no-policy tool explains the unavailable state")
	model.policies_enabled = true
	g.battle_tools_folded = true
	g._command("toggle_marks")
	check(g.damage_marks_visible, "preselection works with battle folding remembered")
	g.gesture = "card"
	g.moved = true
	g._command("toggle_marks")
	check(g.damage_marks_visible, "drag cannot accidentally change effects")
	g._cancel_gesture()
	check(model.start(), "real battle begins")
	check(g.damage_marks_visible, "preselected damage marker survives battle start")
	for skin in [0, 1, 2]:
		select_skin(skin)
		for size in SIZES:
			set_view(size)
			g.battle_tools_folded = false
			var label := "skin %d / %s" % [skin, str(size)]
			var battle: Dictionary = g.renderer.battle_ribbon_layout(g)
			for key in PEERS:
				check(battle.has(key) and battle.get(key) == layouts[label].get(key), label + " stable battle anchor " + key)
			g.battle_tools_folded = true
			check(not g.renderer.battle_ribbon_layout(g).has("toggle_marks"), label + " battle folding hides markers")
	print("Deploy panel profiles ", SIZES.size() * 3, " failures ", failures)
	model = null
	g.queue_free()
	await create_timer(0.2).timeout
	quit(int(failures > 0))
