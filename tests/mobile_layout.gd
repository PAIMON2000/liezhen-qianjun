extends "res://tests/campaign_touch.gd"

func audit(page: String):
	var screen = Rect2(0, 0, g.w, g.h).grow(0.01)
	var corner := Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)
	for entry in ["menu", "camp_menu"]:
		if g.buttons.has(entry):
			check(g.buttons[entry] == Rect2(g.w / 2 - 230, 12, 72, 44), page + ": shared menu anchor")
	if g.buttons.has("ranks") and g.buttons.has("settings") and g.buttons.has("mode_ai"):
		var last_nav: String = "support" if g.buttons.has("support") else "settings"
		var navigation: Rect2 = g.buttons.ranks.merge(g.buttons[last_nav])
		check(is_equal_approx(navigation.get_center().x, g.buttons.mode_ai.get_center().x), page + ": shortcuts centred on cloth")
	if g.buttons.has("home_daily_play") and g.buttons.has("lesson"):
		check(g.buttons.home_daily_play.position.x > g.buttons.lesson.end.x, page + ": daily card sits beside the mode column")
	for prefix in ["honor_tab_", "rank_tab_"]:
		if g.buttons.has(prefix + "0"):
			var last = prefix + ("4" if prefix == "rank_tab_" and g.buttons.has("rank_tab_4") else "3")
			var tabs: Rect2 = g.buttons[prefix + "0"].merge(g.buttons[last])
			check(is_equal_approx(tabs.get_center().x, g.w / 2), page + ": centred tabs")
	if g.game.phase == "opening" and g.dialog == "" and g.buttons.has("book") and g.buttons.has("settings") and not g.buttons.has("camp_menu") and (g.buttons.has("back_room") or g.buttons.has("home")):
		var back: Rect2 = g.buttons.get("back_room", g.buttons.get("home"))
		check(is_equal_approx(back.position.x, g.w / 2 - 230), page + ": return shares the menu column")
		check(g.buttons.book.position.y == g.buttons.settings.position.y and g.buttons.book.end.x < g.buttons.settings.position.x, page + ": tools share a separate group")
	for key in g.buttons:
		var box = g.buttons[key]
		check(screen.encloses(box), "%s: %s outside %s" % [page, key, box])
		if box.has_area():
			check(minf(box.size.x,box.size.y) >= 43.99, "%s: %s below 44px target %s" % [page,key,box])
			var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
			check(content.encloses(box), "%s: %s outside content safe area %s" % [page, key, content])
		check(not corner.intersects(box), "%s: %s in platform menu %s" % [page, key, box])
		for other in g.buttons:
			if key < other:
				check(not box.intersects(g.buttons[other]), "%s: %s overlaps %s" % [page, key, other])
	shot(page)

func stable(before: Dictionary, keys: Array):
	for key in keys:
		check(g.buttons.has(key) and g.buttons[key] == before[key], "stable " + key)

func check_menu_pages() -> void:
	var original = g.support
	g.support = preload("res://src/support_panel.gd").new("", false)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	audit("support_menu")
	g.support = original
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	await button("book")
	audit("book")
	await button("book_rules")
	audit("rules")
	await button("book_rules")
	await button("book_factions")
	audit("book_factions")
	await button("book_nation_0")
	await button("book_close")
	await button("history")
	audit("history")
	await button("history_back")
	await button("home_daily_board")
	audit("daily_board")
	await button("rank_back")
	await button("honors")
	for i in 4:
		await button("honor_tab_%d" % i)
		audit("honors_%d" % i)
	await button("honor_back")
	await button("lesson")
	audit("lesson")
	await button("lesson_anvil")
	audit("anvil_routes")
	await button("lesson_route_2")
	audit("anvil_observe")
	await button("lesson_compare")
	audit("anvil_compare")
	await button("lesson_exit")


func check_menu_touch() -> void:
	var touch_min: float = preload("res://src/ui_a_theme.gd").TOUCH_HEIGHT
	var keys := ["ranks", "history", "book", "settings", "honors",
		"mode_ai", "network_select", "mode_pve", "home_daily_board", "home_daily_play",
		"home_privacy", "home_project_link", "lesson"]
	for key in keys:
		if g.buttons.has(key):
			check(g.buttons[key].size.x >= touch_min - 0.01 and g.buttons[key].size.y >= touch_min - 0.01,
				"menu touch target " + key + " " + str(g.buttons[key].size))
	var a = g.home.a_menu
	var leader: Rect2 = g.buttons.honors
	check(leader.position.x == g.buttons.mode_ai.position.x and leader.size.x == g.buttons.mode_ai.size.x and leader.end.y == g.buttons.mode_ai.position.y, "leader target covers the full row")
	check(not g.buttons.has("home_name_action"), "nickname shares the flag target")
	for offset in [Vector2(24, 22), Vector2(80, 12), Vector2(100, 32), leader.size - Vector2(1, 1)]:
		await tap(leader.position + offset)
		check(g.dialog == "honors" and not a.name_action, "leader row opens honors at " + str(offset))
		await button("honor_back")
	var before_name: String = a._local_name
	var before_suffix: String = a._local_suffix
	var sync = g.ranks.sync
	var before_state: String = sync.state
	var before_alias: String = sync.alias_name
	var before_player: String = sync.player_name
	var old_clipboard: String = DisplayServer.clipboard_get()
	var profile_path := "user://lzqj_menu_profile_v1.json"
	var had_profile := FileAccess.file_exists(profile_path)
	var saved_profile := FileAccess.get_file_as_string(profile_path) if had_profile else ""
	sync.state = "ready"
	sync.alias_name = "风林火山 1387"
	sync.player_name = "青松测试"
	g._command("home_name_action")
	await RenderingServer.frame_post_draw
	var key_event := InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_SPACE
	root.push_input(key_event, true)
	check(a.name_action and g.home.mode == "", "nickname blocks shortcuts")
	key_event.keycode = KEY_ESCAPE
	root.push_input(key_event, true)
	await RenderingServer.frame_post_draw
	check(not a.name_action and g.home.mode == "", "Escape dismisses nickname")
	g._command("home_name_action")
	await RenderingServer.frame_post_draw
	check(a.player_tag(g) == "青松测试#1387", "平台 nickname drives player tag")
	var action_keys: Array = g.buttons.keys()
	action_keys.sort()
	check(action_keys == ["home_name_cancel", "home_name_copy", "home_name_sync"], "name modal offers copy and sync, no rename")
	for key in g.buttons:
		check(g.buttons[key].size.y >= touch_min - 0.01, "name action target " + key)
	touch(Vector2(80, 200), true)
	await RenderingServer.frame_post_draw
	check(g.pressed_key == "", "name modal hides menu rows")
	touch(Vector2(80, 200), false)
	await RenderingServer.frame_post_draw
	check(a.name_action, "tapping outside keeps the nickname dialog")
	await button("home_name_copy")
	check(not a.name_action and DisplayServer.clipboard_get() == "青松测试#1387", "copy copies platform nickname tag")
	check(g.buttons.has("mode_ai") and g.buttons.has("honors"), "copy returns to the menu")
	g._command("home_name_action")
	await RenderingServer.frame_post_draw
	await button("home_name_sync")
	check(not a.name_action and a._local_name == "青松测试", "sync without bridge keeps cached nickname")
	sync.player_name = "新昵称玩家"
	sync.player_name_changed.emit()
	check(a.player_tag(g) == "新昵称玩家#1387", "identity event refreshes displayed nickname")
	var stored: Dictionary = a._profile_storage().read_data()
	check(str(stored.get("name", "")) == "新昵称玩家" and str(stored.get("suffix", "")) == "1387", "synced nickname cached locally")
	sync.player_name = ""
	check(a.player_tag(g) == "风林火山#1387", "missing platform nickname falls back to pseudonym alias")
	check(not ("renaming" in a) and not ("_edit" in a), "in-game rename state removed")
	var name_font_ok := true
	for ch in "玩家昵称同步自账号":
		if not g.font.has_char(ch.unicode_at(0)):
			name_font_ok = false
	check(name_font_ok, "nickname modal text exists in the UI font")
	check(g.home.mode == "" and g.buttons.has("honors"), "nickname modal returns to the menu")
	DisplayServer.clipboard_set(old_clipboard)
	sync.state = before_state
	sync.alias_name = before_alias
	sync.player_name = before_player
	a._local_name = before_name
	a._local_suffix = before_suffix
	a._profile_record = null
	a._name_loaded = false
	if had_profile:
		var file := FileAccess.open(profile_path, FileAccess.WRITE)
		if file:
			file.store_string(saved_profile)
	elif FileAccess.file_exists(profile_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(profile_path))
	g.queue_redraw()
	await RenderingServer.frame_post_draw


func run():
	var requested = root.size
	# Keep the mobile render target independent of the host desktop window.
	root.content_scale_size = requested
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path = "user://mobile_layout_test.cfg"
	g.game = g.Model.new(1221)
	root.add_child(g)
	g.set_process(false)
	for i in 5: await process_frame
	audit("title")
	var daily_target: Vector2 = g.buttons.home_daily_play.get_center()
	await button("camp_menu")
	audit("home_menu")
	check(not g.buttons.has("mode_ai"), "drawer blocks background")
	await tap(daily_target)
	check(g.buttons.has("mode_ai") and g.dialog == "" and not g.home.a_menu.drawer, "outside tap only dismisses drawer")
	await check_menu_touch()
	await check_conditional_pages()
	audit("title_after_name_test")
	var previous_y := -1.0
	for key in ["mode_ai", "network_select", "mode_pve", "lesson"]:
		var item: Rect2 = g.buttons[key]
		check(item.position.y >= previous_y and item.position.x < g.w * 0.5, "left rail " + key)
		previous_y = item.end.y
	var home_factions = g.pixels.factions.duplicate()
	var example = g.home.showcase.duplicate()
	g.tutorial.completed = true
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	audit("home_completed")
	check(g.buttons.has("lesson") and g.buttons.has("home_daily_play"), "completed tutorial keeps its home row while the A daily card remains")
	check(g.home.showcase == example and g.pixels.factions == home_factions, "menu leaves both lineups unchanged")
	if not OS.has_feature("web"):
		var path := "user://test_showcase_%d.json" % OS.get_process_id()
		var seen := []
		for i in g.Pixels.NAMES.size():
			g.home.rotate_showcase(path)
			var pair: Array = g.home.showcase
			check(pair[0] != pair[1] and not seen.has(pair[0]), "distinct rotating armies")
			seen.append(pair[0])
		DirAccess.remove_absolute(path)
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		audit("home_rotated")
		check(g.pixels.factions == home_factions, "rotation never changes a draft")
		g.home.showcase = example
	g.tutorial.completed = false
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	await check_menu_pages()
	var spotlight = g.buttons.mode_ai
	touch(spotlight.get_center(), true)
	move(g.buttons.mode_pve.get_center())
	touch(g.buttons.mode_pve.get_center(), false)
	check(g.home.mode == "", "sliding into another button cancels")
	g.tutorial.completed = true
	await button("settings")
	audit("settings")
	var top_buttons := [g.buttons.settings_privacy, g.buttons.settings_data, g.buttons.settings_licenses]
	for i in range(1, top_buttons.size()):
		check(top_buttons[i].size == top_buttons[0].size and top_buttons[i].position.y == top_buttons[0].position.y, "settings links share size and row")
		check(is_equal_approx(top_buttons[i].position.x - top_buttons[i - 1].end.x, 10), "settings link gaps equal")
	check(g.buttons.lesson_replay.size == g.buttons.settings_close.size and g.buttons.lesson_replay.position.y == g.buttons.settings_close.position.y, "settings bottom actions share size and row")
	check(is_equal_approx(g.buttons.settings_close.position.x - g.buttons.lesson_replay.end.x, 12), "settings bottom action gap")
	check(absf(g.buttons.lesson_replay.merge(g.buttons.settings_close).get_center().x - top_buttons[0].merge(top_buttons[2]).get_center().x) < 0.6, "settings bottom actions centred")
	var settings = g.buttons.duplicate()
	await button("cinematic")
	stable(settings, settings.keys())
	await button("cinematic")
	var muted = g.sound.muted
	await button("sound")
	check(g.sound.muted != muted and AudioServer.is_bus_mute(0) == g.sound.muted, "master bus toggled")
	stable(settings, settings.keys())
	var config = ConfigFile.new()
	check(config.load(g.sound.path) == OK and config.get_value("audio", "muted") == g.sound.muted, "mute persisted")
	await button("sound")
	for channel in ["music", "effects"]:
		var initial = g.sound.get(channel + "_enabled")
		await button(channel)
		stable(settings, settings.keys())
		check(g.sound.get(channel + "_enabled") != initial and g.sound.muted == muted, channel + " separate switch")
		await button(channel)
	await button("settings_close")
	g.tutorial.completed = false
	await button("ranks")
	var tabs = g.buttons.duplicate()
	await button("rank_rate")
	stable(tabs, ["rank_rate", "rank_wins", "rank_back"])
	await button("rank_hall")
	audit("rank_hall")
	await button("rank_back")
	for i in 5:
		await button("rank_tab_" + str(i))
		stable(tabs, ["rank_tab_0", "rank_tab_1", "rank_tab_2", "rank_tab_3", "rank_tab_4", "rank_back"])
		audit("ranks_" + str(i))
		if i in [1, 2, 3]:
			var picker = g.buttons.rank_pick
			await button("rank_pick")
			audit("ranks_picker_" + str(i))
			await button("rank_pick_0")
			check(g.buttons.rank_pick == picker, "faction selector stays put")
		elif i == 4:
			check(g.buttons.has("rank_daily_go") and not g.buttons.has("rank_pick"), "daily tab has no faction selector")
	await button("rank_back")
	await button("network_select")
	audit("network_select")
	await button("network_back")
	for mode in ["mode_lan", "mode_remote"]:
		await button("network_select")
		await button(mode)
		audit(mode)
		await button("home")
	await button("mode_ai")
	audit("ai")
	var room = g.buttons.duplicate()
	await button("camp_menu")
	audit("room_menu")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	await RenderingServer.frame_post_draw
	check(not g.home.a_menu.drawer and g.buttons.has("map"), "Escape stays in room")
	await button("camp_menu")
	check(g.buttons.has("home") and not g.buttons.has("map"), "room drawer isolates its actions")
	var gold = g.game.gold.duplicate()
	await button("policies")
	check(g.dialog == "policies" and g.buttons.has("close"), "room policy preview")
	audit("room_policies")
	for key in g.buttons.keys():
		if key.begins_with("policy_more_"):
			await button(key)
			audit("expanded_policy")
			check(g.buttons.has("policy_collapse"), "full policy explanation opens")
			await button("policy_collapse")
			check(g.buttons.has(key), "policy detail returns to comparison")
			break
	escape.keycode = KEY_SPACE
	root.push_input(escape, true)
	check(g.dialog == "policies" and g.room.active, "space cannot start through policies")
	escape.keycode = KEY_ESCAPE
	root.push_input(escape, true)
	await RenderingServer.frame_post_draw
	check(g.home.mode == "ai" and g.buttons.has("map"), "Escape leaves policy preview in the room")
	check(g.dialog == "" and g.game.gold == gold, "preview preserves room budget")
	stable(room, room.keys())
	for preset in ["quick", "classic"]:
		await button(preset)
		stable(room, room.keys())
	await button("faction_0")
	await button("country_" + str(g.room.Pixels.NAMES.find("照川禁军")))
	stable(room, room.keys())
	await button("map")
	audit("regions")
	await button("map_tab_std")
	var standard_maps: Array = g.room.picker_entries()
	for i in standard_maps.size():
		if i > 0: await button("map")
		var map_id := int(standard_maps[i].index)
		await button("map_pick_" + str(map_id))
		await RenderingServer.frame_post_draw
		stable(room, room.keys())
		var texture = g.room.panorama_map
		var box = Vector2(minf(g.w - 24, 900), minf(g.h - 10, 430) - 201)
		var source = g.UI.cover_source(Rect2(Vector2.ZERO, texture.get_size()), box)
		check(is_equal_approx(source.size.aspect(), box.aspect()), "panorama aspect")
		if map_id == 2: audit("sakura")
	await button("faction_0")
	audit("teams")
	await button("country_0")
	stable(room, room.keys())
	await button("direct_army")
	check(g.game.phase == "deploy" and g.game.gold[0] == 230 and g.buttons.has("reselect_army"), "one tap takes the displayed army to deployment")
	await button("reselect_army")
	check(g.game.phase == "opening" and g.game.gold[0] == 550 and g.buttons.has("opening_0"), "reselect restores opening without leaving room setup")
	await button("back_room")
	await button("room_continue")
	audit("lineup")
	await button("opening_0")
	audit("roster")
	check(g.buttons.menu == g.renderer.AT.menu_box(g), "menu uses shared anchor")
	check(not g.buttons.has("deploy_view") and not g.buttons.has("deploy_side"), "camera shortcuts removed")
	var panel_keys := ["book", "policies", "battle_stats", "toggle_flags", "mini_map", "toggle_marks"]
	for key in panel_keys:
		check(g.buttons.has(key) and g.buttons[key].position.y >= 56 and g.buttons[key].size.y == 46, "tools stay below flags " + key)
	var draft_tools: Dictionary = g.buttons.duplicate()
	check(g.renderer.battle_stat_rows(g).is_empty(), "first deployment has no historical statistics")
	await button("battle_stats")
	check(g.battle_stats_open and g.buttons.has("battle_stats_close") and not g.buttons.has("stats_taken"), "first deployment explains absent statistics without fake rows")
	await button("battle_stats_close")
	check(not g.battle_stats_open, "empty statistics overlay closes")
	await button("toggle_marks")
	check(g.damage_marks_visible, "damage markers can be selected before battle")
	await button("toggle_flags")
	check(not g.deploy_flags_visible and g.deploy_tags.is_empty(), "draft flags toggle hides pennants")
	await button("toggle_flags")
	check(g.deploy_flags_visible and not g.deploy_tags.is_empty(), "draft flags toggle restores pennants")
	await button("mini_map")
	check(g._chart_visible(), "draft minimap opens")
	await button("mini_map")
	check(not g._chart_visible(), "draft minimap closes")
	stable(draft_tools, panel_keys)
	for k in g.game.recruits(0):
		check(g.buttons["kind_"+str(k)].size.is_equal_approx(Vector2(46,56)), "match battle card pitch")
	for tool in ["rotate", "density"]:
		check(not g.renderer.disabled_tools.has(tool) and not g.buttons.has(tool), "no invisible tool when idle " + tool)
	g.notice_time = 0
	for company in g.game.armies[0]:
		var center = g.game.center(0, company.kind, company.cell, int(company.get("rot", 0)), int(company.get("density", 0)))
		check(g.deploy_tags.has(company.id), "each opening unit has a pennant at %s in %s" % [g.project(center), g.field])
		if not g.deploy_tags.has(company.id): continue
		var tag: Rect2 = g.deploy_tags[company.id][1]
		check(tag.position.y >= 53 and tag.end.y <= g.field.end.y and not tag.intersects(g.buttons.upgrade), "pennant stays below the header and clear of mobilization")
		check(tag.get_center().is_equal_approx(g.project(center)), "pennant anchored to deployment centre")
		if tag.get_center().y < g.field.position.y:
			await tap(tag.get_center())
			check(g.selected_id == company.id, "upper row pennant remains selectable")
			g._clear_selection()
			g.queue_redraw()
			await RenderingServer.frame_post_draw
	check(g.buttons.policies.end.y + g.renderer.ribbon.ROW_GAP == g.buttons.book.position.y, "policies above book")
	check(g.buttons.upgrade.end.y == g.h - 66 and g.buttons.upgrade.end.x < g.buttons.toggle_marks.position.x, "mobilize has its own clear budget slot")
	for key in panel_keys: check(not g.buttons.upgrade.intersects(g.buttons[key]), "mobilize clear of " + key)
	var treasury = g.game.gold[0]
	g.game.gold[0] = g.game.upgrade_cost(0)
	g.renderer.tick_mobilization(g, 0.6)
	check(g.renderer._glint > 0.9, "mobilization shines at exact cost")
	await RenderingServer.frame_post_draw
	shot("mobilize_ready")
	g.game.gold[0] -= 1
	g.renderer.tick_mobilization(g, 0.1)
	check(g.renderer._glint == 0, "no glow below upgrade cost")
	await RenderingServer.frame_post_draw
	shot("mobilize_short")
	g.game.gold[0] = treasury
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	await button("policies")
	check(g.dialog == "policies", "deploy policy shortcut opens")
	await button("close")
	var original = g.buttons.duplicate()
	var free_ground := Vector2(g.w / 2 + 42, 78)
	check(g._button_at(free_ground) == "", "old view slot is ground")
	var old_center: Vector2 = g.deploy_center
	touch(free_ground, true)
	move(free_ground - Vector2(55, 0))
	touch(free_ground - Vector2(55, 0), false)
	await RenderingServer.frame_post_draw
	check(g.deploy_center.x > old_center.x, "drag on old view slot pans")
	stable(original, ["book", "policies", "start"])
	g._fit()
	await RenderingServer.frame_post_draw
	var keys = original.keys().filter(func(s): return s.begins_with("kind_") or s in ["upgrade", "menu", "book"])
	g.deploy_zoom = 1.0
	g._layout()
	await RenderingServer.frame_post_draw
	# Pick a legal visible destination after fitting the current deployment layout.
	# A fixed cell can project above the HUD boundary at this camera scale.
	var recruit_point := Vector2.INF
	var recruit_cell: Vector2i = g.NO_CELL
	var preferred: Vector2 = g.game.center(0, 3, Vector2i(5, 6))
	var distance := INF
	for cell in g.game.deployment_cells(3):
		if not g.game.placement_error(0, 3, cell).is_empty(): continue
		var world: Vector2 = g.game.center(0, 3, cell)
		var point: Vector2 = g.project(world)
		if not g.field.grow(-8).has_point(point) or g.input.button_at(g, point) != "" or g.renderer.panel_at(point) or g.renderer.disabled_tool_at(point): continue
		if g.input.deploy_pick(g, point, 0) >= 0: continue
		if world.distance_squared_to(preferred) < distance:
			distance = world.distance_squared_to(preferred)
			recruit_point = point
			recruit_cell = cell
	check(recruit_point.is_finite(), "visible free recruit destination")
	if not recruit_point.is_finite():
		quit(1)
		return
	var balance: int = g.game.gold[0]
	var cost: int = g.game.price(0, 3)
	touch(g.buttons.kind_3.get_center(), true)
	move(g.buttons.menu.get_center())
	touch(g.buttons.menu.get_center(), false)
	await RenderingServer.frame_post_draw
	check(g.notice.contains("未扣金") and g.game.gold[0] == balance and g.dialog == "", "off-board drop cancels without buying or opening menu")
	check(g.renderer.projected_gold(g) == -1, "cancel clears forecast")
	touch(g.buttons.kind_3.get_center(), true)
	move(recruit_point)
	await RenderingServer.frame_post_draw
	for key in panel_keys: check(not g.buttons.has(key), "drag hides " + key)
	check(g.game.gold[0] == balance and g.hover_cell != g.NO_CELL, "drag preview is free")
	check(g.renderer.projected_gold(g) == balance - cost, "drag forecasts actual balance")
	shot("drag_recruit")
	touch(recruit_point, false)
	await RenderingServer.frame_post_draw
	check(g.game.gold[0] == balance - cost, "releasing a recruit charges exactly once")
	check(not g.buttons.has("reselect_army"), "no destructive reselect after editing")
	shot("recruited")
	await button("undo_recent")
	check(g.game.gold[0] == balance, "undo restores the budget")
	await button("kind_3")
	check(g.renderer.card_hint == g.game.unit(3).name and g.renderer.card_hint_left > 0, "recruit tap shows unit name")
	check(g.renderer.card_hint_box(g).end.y < g.buttons.kind_3.position.y, "recruit name appears above tapped card")
	check(g.game.gold[0] == balance - cost and g.selected_id == g.game.armies[0].back().id, "tap recruits and selects")
	var purchased: Dictionary = g.game.armies[0].back()
	var purchased_id: int = purchased.id
	var original_cell: Vector2i = purchased.cell
	var center: Vector2 = g.project(g.game.center(0, 3, original_cell))
	var from: Vector2 = g.deploy_tags[purchased_id][1].get_center() if g.deploy_tags.has(purchased_id) else center
	recruit_point = g.project(g.game.center(0, 3, recruit_cell))
	var destination := recruit_point + from - center
	touch(from, true)
	move(destination)
	await RenderingServer.frame_post_draw
	check(g.game.gold[0] == balance - cost and g.renderer.projected_gold(g) == -1, "moving a purchased unit requires no second payment")
	touch(destination, false)
	await RenderingServer.frame_post_draw
	check(g.game.find_company(0, purchased_id).cell == recruit_cell and g.game.gold[0] == balance - cost, "tap recruit can be dragged to a new cell")
	await button("undo_recent")
	check(g.game.find_company(0, purchased_id).cell == original_cell and g.game.gold[0] == balance - cost, "undo movement preserves the purchased unit and balance")
	await tap(from)
	await button("undo_buy")
	check(g.game.gold[0] == balance, "return the new unit for full price")
	await tap(recruit_point)
	check(g.game.gold[0] == balance, "tap placement only previews")
	check(g.renderer.projected_gold(g) == balance - cost, "tap and drag forecasts match")
	var anchor = g.preview
	for key in ["density", "density", "rotate", "rotate"]:
		check(not g.buttons.has(key) and not g.renderer.disabled_tools.has(key), "no formation button in preview " + key)
		g._command(key)
		await RenderingServer.frame_post_draw
	check(g.preview == anchor, "changing formation and facing twice returns to the same grid anchor")
	audit("pending")
	stable(original, keys)
	check(g.buttons.buy == original.start, "buy occupies primary slot")
	await button("buy")
	check(g.game.gold[0] == balance - cost, "confirm charges the same cost as drag")
	await tap(original.start.get_center())
	check(g.game.phase == "deploy" and g.game.gold[0] == balance - cost and g.buttons.has("undo_recent"), "repeat tap after buying must not lock deployment")
	await tap(g.project(g.game.center(0, 3, recruit_cell)))
	stable(original, keys)
	check(g.buttons.undo_buy == original.start, "undo occupies primary slot")
	await button("undo_buy")
	stable(original, keys)
	await button("upgrade")
	audit("upgrade")
	await button("close")
	await button("menu")
	audit("commands")
	await button("settings")
	check(not g.buttons.has("start"), "modal blocks board")
	await button("settings_close")
	await button("close")
	await button("start")
	check(g.dialog == "reserve" and g.game.phase == "deploy", "unused draft opens a choice")
	audit("reserve")
	await button("close")
	check(g.game.gold[0] == 230 and g.game.phase == "deploy", "return to recruitment without spending")
	await button("start")
	await button("commit_draft")
	audit("combat")
	check(g.renderer.pause_label(g) == "开战" and g.renderer._stage(g) == "等待开战", "entry is planning rather than a resumed fight")
	check(g.round_cue == 0 and g.buttons.has("tools_unfold") and not g.buttons.has("book"), "no cue or popup after commit")
	await button("tools_unfold")
	stable(draft_tools, panel_keys)
	check(g.damage_marks_visible, "deployment damage marker choice persists into battle")
	var ribbon = g.renderer.ribbon
	var cursor := InputEventMouseMotion.new()
	cursor.position = g.to_global(g.buttons.book.get_center())
	root.push_input(cursor, true)
	await RenderingServer.frame_post_draw
	check(ribbon._hover == "book", "mouse highlights book")
	shot("ribbon_hover")
	cursor.position = g.to_global(g.field.get_center())
	root.push_input(cursor, true)
	check(ribbon._hover == "", "moving off clears the highlight")
	var flag_box: Rect2 = g.buttons.toggle_flags
	var was_visible: bool = g.flags_visible
	await tap(flag_box.end - Vector2(18, 18))
	check(g.flags_visible != was_visible, "tap flag label to toggle")
	shot("ribbon_active")
	var own: int = g.game.fighters[0].id
	var book_point: Vector2 = g.buttons.book.get_center()
	var stamina_before = g.game.cp[0]
	touch(g.flags[own].get_center(), true)
	move(book_point)
	check(g.input.can_drop_unit(g, book_point), "fast drag ignores stale ribbon")
	await RenderingServer.frame_post_draw
	check(not g.buttons.has("book") and not g.buttons.has("mini_map") and g.buttons.has("menu"), "drag clears ribbon only")
	touch(g.buttons.menu.get_center(), false)
	await RenderingServer.frame_post_draw
	check(g.game.cp[0] == stamina_before and g.notice.contains("指令取消") and g.buttons.has("book") and g.dialog == "", "invalid release explains cancellation and restores ribbon")
	var saved_pan = g.camera_pan
	var was_paused = g.paused
	g.paused = true
	var tools_left := minf(g.buttons.toggle_flags.position.x, g.buttons.book.position.x)
	# Put the source flag well clear of both columns; the target is still the hidden book button.
	g._pan(Vector2(tools_left - 65, book_point.y - 42) - g.project(g._company_pos(g.game.fighter(own))))
	await RenderingServer.frame_post_draw
	await drag_unit(own, book_point)
	check(g.game.cp[0] == stamina_before - 1 and g.buttons.has("book") and g.dialog == "", "drop over hidden book issues one order")
	check(g.renderer.pause_label(g) == "开战" and g.buttons.has("undo"), "planning orders stay reversible")
	shot("order_placed")
	if g.buttons.has("undo"): await button("undo")
	g.camera_pan = saved_pan
	g.paused = was_paused
	g.selected_id = -1
	g.notice_time = 0
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	await tap(g.flags[own].get_center())
	check(g.selected_id == own, "inspect own unit")
	shot("selected_unit")
	await tap(g.flags[own].get_center())
	check(g.selected_id == -1, "clear unit inspection")
	await button("toggle_flags")
	var primary = g.buttons.duplicate()
	var first: Rect2 = primary.book
	check(not g.chart_open and not g._chart_visible(), "map starts folded")
	check(g.field.position.y == 0, "battle terrain reaches the top")
	var dock_edge: float = g.UI.content_bounds(g.w).end.x - 1.0
	check(primary.toggle_flags.end.y + g.renderer.ribbon.ROW_GAP == primary.mini_map.position.y and primary.mini_map.end.y + g.renderer.ribbon.ROW_GAP == primary.toggle_marks.position.y, "display tools have equal row spacing above dock")
	check(primary.toggle_flags.position.x == primary.mini_map.position.x and primary.mini_map.position.x == primary.toggle_marks.position.x, "display tools share the left column")
	var stats_row: Rect2 = primary.toggle_flags if primary.has("policies") else primary.mini_map
	check(primary.battle_stats.position.y == stats_row.position.y and primary.book.position.y == primary.toggle_marks.position.y, "information and display tools share row baselines")
	if g.game.policies_enabled:
		check(primary.policies.position.x == primary.book.position.x and primary.policies.position.y == primary.mini_map.position.y, "policies above book on the middle grid row")
	check(primary.has("battle_stats") and primary.battle_stats.position.x == primary.book.position.x and primary.battle_stats.size == primary.book.size and primary.toggle_marks.end.x + g.renderer.ribbon.COLUMN_GAP == primary.book.position.x, "statistics, book and policies form a separate equal-size information column")
	check(g.renderer.glyphs.sample("battle_stats", 20).get_image().get_used_rect().has_area(), "statistics has a visible pixel glyph")
	check(is_equal_approx(first.end.x, dock_edge) and first.end.y < primary.tools_fold.position.y, "popup aligned inside safe edge")
	var stamina: Rect2 = g.renderer.stamina_bounds(g)
	var letters = g.renderer.letters
	for glyph in letters.title(14) + "战前指挥":
		var tile: Image = letters._letter(glyph, 32).get_image()
		check(tile.get_used_rect().has_area(), "round title has visible pixels for " + glyph)
	check(stamina.get_center().is_equal_approx(Vector2(g.w/2, g.h-80)), "stamina centered above cards")
	check(not primary.has("stamina_info") and g.input.button_at(g, stamina.get_center()).is_empty(), "stamina is a display without a button")
	check(g.input.button_at(g, stamina.get_center() - Vector2(0, 20)).is_empty(), "ground above stamina has no invisible button")
	for key in ["speed", "pause", "tools_fold"]:
		check(primary[key].position.x > g.w / 2 and primary[key].position.y >= g.h - 64, "playback and tools at lower right")
	check(not primary.has("map_woods") and not primary.has("map_buildings") and not primary.has("zoom_fit"), "folded map hides tools")
	await button("mini_map")
	check(g.chart_open and g._chart_visible(), "map opens on the left")
	await button("battle_stats")
	check(g.battle_stats_open and not g.chart_open and g.dialog == "", "statistics tool opens and clears the overlapping map")
	audit("combat_statistics")
	await button("battle_stats")
	check(not g.battle_stats_open, "statistics tool closes its own chart")
	await button("mini_map")
	check(g.chart_open, "map remains accessible from the same tools")
	stable(primary, ["book", "toggle_flags", "mini_map", "pause", "speed"])
	primary = g.buttons.duplicate()
	check(g.UI.content_bounds(g.w, g.h).encloses(g._chart()) and g._chart().end.x < primary.book.position.x and not g._chart().intersects(primary.menu), "expanded chart on the left away from right rail")
	check(g._chart().end.y < stamina.position.y and g._chart().position.y >= 56.0, "chart above stamina and below corner")
	for key in ["zoom_fit", "map_woods", "map_buildings"]:
		check(not primary.has(key), "no map toolbar " + key)
	audit("combat_map")
	var points = g.game.cp.duplicate()
	var chart: Rect2 = g._chart()
	var dest := chart.position + chart.size * 0.25
	touch(chart.get_center(), true)
	move(dest)
	touch(dest, false)
	await RenderingServer.frame_post_draw
	var expected: Vector2 = g.game.BATTLEFIELD.position + g.game.BATTLEFIELD.size * 0.25
	check(g.unproject(g.field.get_center()).distance_to(expected) < 1 and g.game.cp == points, "map drag moves camera for free")
	await tap(chart.get_center())
	check(g.camera_pan.is_zero_approx() and g.game.cp == points, "map tap recentres camera")
	for i in 2:
		await button("mini_map")
		stable(primary, ["mini_map", "toggle_flags", "pause"])
	for i in 3:
		await button("speed")
		await button("pause")
		stable(primary, ["pause", "speed", "menu", "book"])
	await switch_battle_view()
	audit("overview")
	var arena = g.game.BATTLEFIELD
	var extent = g.project(arena.end) - g.project(arena.position)
	check(is_equal_approx(extent.aspect(), arena.size.aspect()), "world art is proportional")
	var world_view := Rect2(g.project(arena.position), extent)
	var canvas := Rect2(0, 0, g.w, g.h)
	check(world_view.grow(0.01).encloses(canvas) and world_view.get_center().is_equal_approx(canvas.get_center()), "fog-limited overview fills and centers the canvas")
	check(is_equal_approx(g._chart().size.aspect(), arena.size.aspect()), "mini map is proportional")
	check(not g.chart_open, "overview folds the map")
	await switch_battle_view()
	stable(primary, ["mini_map", "pause", "speed"])
	check(g.zoom > g.FULL_VIEW, "near view restores combat zoom")
	if not g.flags_visible: await button("toggle_flags")
	for step in 2:
		if g.speed != 4: await button("speed")
	await button("tools_fold")
	check(g.buttons.has("tools_unfold") and not g.buttons.has("book") and not g.buttons.has("battle_stats"), "manual fold clears the field including statistics")
	await check_results()
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.game.phase == "deploy" and not g.buttons.has("next"), "automatic round transition")
	stable(primary, panel_keys)
	audit("round_two_draft_tools")
	await button("start")
	if g.dialog == "reserve": await button("commit_draft")
	check(g.game.round_no == 2 and g.buttons.has("tools_unfold"), "same match keeps toolbar folded on round two")
	check(g.flags_visible and g.speed == 4 and g.paused, "next round remembers flags and speed but waits for orders")
	await button("tools_unfold")
	check(g.buttons.has("book") and g.buttons.has("mini_map"), "toolbar restores on demand")
	var actual = Vector2i(g.get_viewport_rect().size)
	check(actual == requested, "test viewport stayed at " + str(requested))
	g.queue_free()
	await create_timer(0.2).timeout
	print("Layout ", actual, " failures ", failures)
	quit(int(failures > 0))

# Exercise gates with in-memory values only. Never dispatch agreement, report,
# cloud deletion, battle restoration or advertisement actions from this fixture.
func inspect_state(page: String) -> void:
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	audit(page)


func check_results() -> void:
	# Finish the isolated fixture without submitting a score or advancing a save.
	for i in range(g.game.sim.split, g.game.sim.army.size()):
		var enemy = g.game.sim.army[i]
		enemy.alive = 0
		for man in enemy.men:
			man.hp = 0
	# Exercise the real round limit, then reuse the snapshot for a mid-match cut.
	var current_round: int = g.game.round_no
	g.game.round_no = int(g.game.cfg.rounds)
	g.game.step()
	check(g.game.phase == "result" and g.game.match_over and 0 not in g.game.life, "round cap opens the final report")
	await inspect_state("result")
	g.battle_stats_open = true
	await inspect_state("statistics")
	g.battle_stats_open = false
	g.flow.daily_active = true
	await inspect_state("daily_result")
	g.flow.daily_active = false
	g.duel = g.Versus.new(0, [0, 1], 123)
	await inspect_state("online_result")
	g.duel = null
	g.flow.replaying = true
	await inspect_state("replay_end")
	g.flow.replaying = false
	g.game.round_no = current_round
	g.game.match_over = false
	g.game.match_winner = -1
	g._process(0.36)
	await inspect_state("helmet_cut")
	g._process(0.7)
	g._process(0.32)
	await inspect_state("round_income")


func check_conditional_pages() -> void:
	var privacy = g.home.privacy_seen
	g.home.notice_open = true
	g.home.privacy_seen = false
	await inspect_state("consent")
	check(g.buttons.has("privacy_agree"), "first launch consent")
	g.home.privacy_seen = true
	await inspect_state("notice")
	g.home.notice_open = false
	g.home.privacy_seen = privacy
	g.home.privacy_doc = true
	await inspect_state("privacy")
	g.home.privacy_doc = false
	g.home.licenses_doc = true
	await inspect_state("licenses")
	g.home.licenses_doc = false
	g.settings_open = true
	g.settings_tab = "data"
	await inspect_state("data")
	g.wipe_armed = true
	await inspect_state("wipe_confirm")
	g.wipe_armed = false
	g.settings_tab = "account"
	await inspect_state("account")
	g.settings_tab = ""
	g.settings_open = false
	var original = g.support
	g.support = preload("res://src/support_panel.gd").new("", false)
	g.dialog = "support"
	await inspect_state("support")
	g.support.pending = true
	await inspect_state("support_pending")
	g.support = original
	g.dialog = "daily"
	await inspect_state("daily")
	g.dialog = ""
	var resume = g.battle_resume
	g.battle_resume = preload("res://src/battle_resume.gd").new("")
	g.battle_resume.prompt_open = true
	await inspect_state("resume_prompt")
	check(g.buttons.has("resume_battle_go"), "continue interrupted battle")
	g.battle_resume._pending = {"realm_slot": 1, "tick": 120}
	await inspect_state("resume_campaign")
	g.battle_resume.fast_forwarding = true
	await inspect_state("restoring")
	check(g.buttons.is_empty(), "restoring blocks input")
	g.battle_resume = resume
	g.duel = g.Versus.new(0, [0, 1], 123)
	g.duel.reconnecting = "正在重新连接"
	await inspect_state("reconnecting")
	g.duel.reconnecting = ""
	g.duel.failed = "连接已断开"
	await inspect_state("disconnected")
	g.online_panel.opened = true
	await inspect_state("report")
	check(not g.buttons.has("report_send"), "report requires a reason")
	g.online_panel.selected = 0
	await inspect_state("report_selected")
	check(g.buttons.has("report_send"), "reason enables send")
	g.online_panel.sending = true
	await inspect_state("report_pending")
	g.online_panel.sending = false
	g.online_panel.completed = true
	await inspect_state("report_done")
	g.online_panel.completed = false
	g.online_panel.selected = -1
	g.online_panel.opened = false
	g.duel = null
	await inspect_state("home_restored")
	await check_realm_pages()


func check_realm_pages() -> void:
	g.world = preload("res://src/realm_view.gd").new(preload("res://src/realm_store.gd").new(""))
	var world = g.world
	world.choosing_slot = true
	await inspect_state("realm_slots")
	check(not g.buttons.has("realm_lesson"), "no lesson replay in slots")
	world.choosing_slot = false
	await inspect_state("realm_picker")
	check(not g.buttons.has("realm_lesson"), "no lesson replay in picker")
	g.world = preload("res://src/realm_lesson.gd").new(g)
	await inspect_state("realm_lesson_capital")
	var practice = g.world
	practice.tap(g, practice.pos(g, practice.r.selected))
	practice.tap(g, practice.pos(g, practice.r.guard))
	await inspect_state("realm_lesson_guard")
	practice.command(g, "realm_cancel")
	practice.command(g, "realm_exit")
	await inspect_state("realm_lesson_menu")
	check(g.buttons.has("realm_lesson_home") and not g.buttons.has("realm_lesson_leave"), "menu cannot skip to campaign")
	g.world = world
	world.preview = 0
	world.overwrite = true
	await inspect_state("realm_overwrite")
	world.save_slots[0] = {"status": "unavailable"}
	await inspect_state("realm_no_storage")
	world.overwrite = false
	world.slot_error = ""
	world.r.start_ember(0, 1)
	world.zoom = 4.8
	world.focus(g, world.r.selected)
	await inspect_state("realm_map")
	check(g.buttons.realm_exit == Rect2(g.w / 2 - 230, 12, 72, 44), "realm uses the shared menu")
	world.confirm = true
	await inspect_state("realm_menu")
	world.save_failed = true
	await inspect_state("realm_save_failed")
	world.save_failed = false
	world.confirm = false
	world.replenish = {"hurt": 5, "cost": 15}
	await inspect_state("realm_replenish")
	world.replenish = {}
	world.r.strategy_due = 1
	await inspect_state("realm_strategy")
	world.r.strategy_due = 0
	for milestone in [50, 100]:
		world.r.milestone = milestone
		await inspect_state("realm_milestone_%d" % milestone)
	world.r.milestone = 0
	world.r.end = "战役结束"
	await inspect_state("realm_end")
	g.world = null
	await inspect_state("realm_return")
