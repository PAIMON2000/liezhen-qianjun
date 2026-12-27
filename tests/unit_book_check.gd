extends "res://tests/campaign_touch.gd"

# Fill a private model only. Never add test units to a shipped campaign.
func fill_rosters():
	var model = g.game
	var template = model.unit(1).duplicate(true)
	var titles = g.room.CIVILIZATIONS.duplicate()
	for i in model.cfg.factions.size():
		var entry = model.cfg.factions[i]
		titles.erase(entry.get("name",g.Pixels.NAMES[i] if i < g.Pixels.NAMES.size() else entry.id))
	for title in titles:
		model.cfg.factions.append({"id":"test_%s" % title,"name":title,"recruits":[]})
	for i in model.cfg.factions.size():
		var recruits = model.cfg.factions[i].recruits
		while recruits.size() < 16:
			var kind = model.cfg.units.size()
			var u = template.duplicate(true)
			u.id = "fixture_%d" % kind
			u.type = "blade"
			u.name = "测试兵%d" % recruits.size()
			u.book = {"peer":"guard","skill":"测试技能","lines":["独立说明"],"tip":"阵营提示"}
			recruits.append(kind)
			model.cfg.units.append(u)
			model.footprints.append(model.footprints[1])

func _check_animation() -> void:
	g.set_process(false)
	await button("book_factions")
	await button("book_nation_0")
	g._process(1.1)
	await button("book_pick_1")
	check(g.book.preview_pose() == g.Pixels.Frames.READY, "swordsman restarts at wind-up")
	var before = root.get_texture().get_image()
	var tick = g.game.tick
	g._process(0.25)
	check(g.book.preview_pose() == g.Pixels.Frames.STRIKE, "preview attacks on selection")
	await RenderingServer.frame_post_draw
	var after = root.get_texture().get_image()
	for key in ["book_pick_1", "book_side_0", "book_side_1"]:
		var area = g.buttons[key]
		var rect = Rect2i(Rect2(g.to_global(area.position), area.size * g.scale))
		check(before.get_region(rect).get_data() != after.get_region(rect).get_data(), key + " visibly animates")
	check(g.game.tick == tick, "preview is independent of combat")
	var swap_area: Rect2 = g.buttons.get("book_swap", Rect2())
	check(swap_area.has_area() and not swap_area.intersects(g.buttons.book_side_0) and not swap_area.intersects(g.buttons.book_side_1), "side switch owns the middle gap")
	var active_before: int = g.book.active
	await button("book_swap")
	check(g.book.active == 1 - active_before, "side switch moves the choice to the other column")
	await button("book_swap")
	check(g.book.active == active_before and g.book.page == 0, "side switch toggles back")
	check(g.book.turn_page(1) and g.book.page == 1 and g.book.turn_page(-1) and g.book.page == 0, "page turn is clamped to the roster")
	wheel(g.buttons.book_side_0.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
	await RenderingServer.frame_post_draw
	check(g.book.page == 1, "mouse wheel turns the roster page")
	wheel(g.buttons.book_side_0.get_center(), MOUSE_BUTTON_WHEEL_UP)
	await RenderingServer.frame_post_draw
	check(g.book.page == 0, "mouse wheel turns back")
	var swipe_from: Vector2 = g.buttons.book_pick_1.get_center()
	touch(swipe_from, true)
	move(swipe_from + Vector2(-64, 0))
	touch(swipe_from + Vector2(-64, 0), false)
	await RenderingServer.frame_post_draw
	check(g.book.page == 1, "swiping the roster turns the page")
	var swipe_back: Vector2 = g.buttons.book_side_0.get_center()
	touch(swipe_back, true)
	move(swipe_back + Vector2(64, 0))
	touch(swipe_back + Vector2(64, 0), false)
	await RenderingServer.frame_post_draw
	check(g.book.page == 0, "swiping back returns to the previous page")
	await _key(KEY_RIGHT)
	check(g.book.page == 1, "right arrow turns the roster page")
	await _key(KEY_LEFT)
	check(g.book.page == 0, "left arrow turns the roster page")
	await _key(KEY_TAB)
	check(g.book.active == 1 - active_before, "Tab switches the side")
	await _key(KEY_TAB)
	check(g.book.active == active_before, "Tab switches the side back")
	g.set_process(true)

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)
	await RenderingServer.frame_post_draw

func _check_codex() -> void:
	var close_area = g.buttons.book_close
	var rules_area = g.buttons.book_rules
	var units_area = g.buttons.book_units
	var civics_area = g.buttons.book_civics
	var faction_area = g.buttons.book_factions
	check(close_area.position.y == rules_area.position.y and close_area.size.y == rules_area.size.y, "back shares the codex header row")
	check(close_area.position.x < rules_area.position.x and not close_area.intersects(rules_area), "back stays at the upper left without covering tabs")
	check(units_area.position.x < civics_area.position.x, "unit tab precedes policy tab")
	await button("book_civics")
	check(g.book.sites_mode and g.buttons.book_units == units_area and g.buttons.book_civics == civics_area, "policy codex keeps both tabs in place")
	check(g.buttons.book_close == close_area and g.buttons.book_rules == rules_area and g.buttons.book_factions == faction_area, "policy codex keeps header bounds")
	var all_titles := {}
	var all_lines := 0
	for i in 16:
		var entries: Array = g.book.policy_entries(g.game, i, true)
		check(entries.size() == 4, "four policies per faction %d" % i)
		var id: String = g.game.cfg.factions[i].id
		check(entries[0].title == g.book.PolicyBook.passive(id), "passive first %d" % i)
		for slot in 3:
			check(entries[slot + 1].title == g.book.PolicyBook.title_for(id, slot), "policy %d title %d" % [i, slot])
		for entry in entries:
			check(str(entry.title) != "" and entry.lines.size() > 0, "policy title and description %d" % i)
			all_titles[entry.title] = true
			all_lines += entry.lines.size()
	check(all_titles.size() == 64 and all_lines >= 64, "all 64 policies and their text are covered")
	for site in g.book.SITE_DETAILS:
		var site_entry: Dictionary = g.book.policy_entries(g.game, g.book._site_faction(g.game, site), true)[1]
		check(String(site_entry.lines[0]).begins_with(g.book.SITE_DETAILS[site][0]) and String(site_entry.lines[2]).begins_with("耐久"), "site mechanics stay in the codex " + site)
	shot("book_civics")
	await button("book_factions")
	check(g.book.choosing and not g.buttons.has("book_units") and not g.buttons.has("book_civics"), "codex faction picker replaces tabs")
	var tiles := []
	for i in 16:
		var key := "book_nation_%d" % i
		check(g.buttons.has(key), "codex nation tile " + str(i))
		if not g.buttons.has(key): continue
		var area: Rect2 = g.buttons[key]
		check(Rect2(0, 0, g.w, g.h).encloses(area) and area.size.x >= 40 and area.size.y >= 40, "codex nation target size")
		for other in tiles:
			check(not area.intersects(other), "codex nation tiles do not overlap")
		tiles.append(area)
	var notes := {}
	for i in 16:
		var note: String = g.book.faction_note(i)
		check(note != "" and note != "未收录" and not note.contains("种"), "codex nation shows a tactical note " + str(i))
		notes[note] = true
	check(notes.size() == 16, "each codex nation has a distinct tactical note")
	var wanted := {"rhine": "火力优势", "byzantium": "重型步兵", "khanate": "弓骑扰袭", "jade": "丛林奇袭"}
	for fid in wanted:
		var index := _faction_index(fid)
		check(index >= 0 and g.book.faction_note(index) == wanted[fid], "codex nation keeps requested tactical note " + fid)
	check(g.book.faction_note(-1) == "未收录", "empty faction slot has no tactical note")
	shot("book_civics_factions")
	await button("book_nation_4")
	check(not g.book.choosing and g.book.sites_mode and g.book.faction == 4, "picking a faction returns to policy codex")
	check(g.buttons.book_units == units_area and g.buttons.book_civics == civics_area and g.buttons.book_factions == faction_area, "policy header keeps bounds after picking a faction")
	shot("book_civics_2")
	await button("book_units")
	check(not g.book.sites_mode and g.buttons.has("book_side_0"), "unit tab returns to unit book")
	check(g.buttons.book_units == units_area and g.buttons.book_civics == civics_area, "unit tab keeps bounds after switching")
	await button("book_civics")
	check(g.book.sites_mode and g.buttons.book_units == units_area and g.buttons.book_civics == civics_area, "switching back keeps tab bounds")
	await button("book_units")
	await _check_wonder_entities()
	await _check_wide_faction_button()
	await _check_original_roster_fixed()

func _faction_index(fid: String) -> int:
	for i in g.game.cfg.factions.size():
		if g.game.cfg.factions[i].id == fid:
			return i
	return -1

func _check_wonder_entities() -> void:
	var model = g.game
	g.book._show_faction(_faction_index("victoria"))
	await button("book_civics")
	check(g.buttons.has("book_wonder_stat"), "placeable wonder offers stat comparison")
	await button("book_wonder_stat")
	check(not g.book.sites_mode and g.book.special_units.get(g.book.active, {}).get("site_key", "") == "victoria", "wonder stat button selects site for comparison")
	check(g.buttons.has("book_site_victoria"), "selected site tile is visible on roster page")
	if g.buttons.has("book_site_victoria"):
		await button("book_site_victoria")
	var site_st: Array = g.book.stats(model, g.book.pair[g.book.active], g.book.active)
	check(site_st[0] == 420.0 and site_st[1] == 32.0 and site_st[2] == 1.0 and site_st[3] == 400.0, "arrow tower combat stats in table")
	check(site_st[4] == 0.0 and site_st[5] == 420.0 and site_st[6] == "2 × 2" and site_st[8] == 0, "tower is a zero-speed entity with footprint and armor")

	var site_side: int = g.book.active
	await button("book_side_%d" % (1 - site_side))
	g.book.page = 0
	g.queue_redraw()
	await process_frame
	await process_frame
	await button("book_pick_%d" % model.cfg.factions[g.book.faction].recruits[1])
	check(g.book.special_units[site_side].get("site_key", "") == "victoria" and not g.book.special_units.has(g.book.active), "site and regular unit compare side by side")

	g.book.handle("book_site_zhendan")
	g.queue_redraw()
	await process_frame
	await process_frame
	check(g.buttons.has("book_site_zhendan"), "wall segment tile appears on its roster page")
	if g.buttons.has("book_site_zhendan"):
		await button("book_site_zhendan")
	var wall_st: Array = g.book.stats(model, g.book.pair[g.book.active], g.book.active)
	check(wall_st[0] == 260.0 and wall_st[1] == "无" and wall_st[4] == 0.0 and wall_st[5] == 1300.0 and wall_st[6] == "2 × 3", "wall segment totals five sections and zero speed")

	for spec in [["peacock", "elephant"], ["gaul", "saint"], ["fusang", "shadow"], ["sultanate", "mirage"]]:
		g.book._show_faction(_faction_index(spec[0]))
		g.book.handle("book_special_" + spec[1])
		g.queue_redraw()
		await process_frame
		await process_frame
		var key: String = "book_special_" + str(spec[1])
		check(g.buttons.has(key) and g.book.special_units[g.book.active].get("special", "") == spec[1], "special wonder unit tile selectable " + spec[1])
		if g.buttons.has(key):
			await button(key)
		var st: Array = g.book.stats(model, g.book.pair[g.book.active], g.book.active)
		check(st.size() == g.book.LABELS.size() and st[0] is float or st[0] is int, "special wonder unit has full stat row " + spec[1])

	g.book._show_faction(_faction_index("tsardom"))
	await button("book_civics")
	check(not g.buttons.has("book_wonder_stat"), "non-entity wonder has no unit stat button")
	await button("book_units")
	g.book.active = 0
	g.book.special_units.clear()
	g.book._show_faction(0)
	g.queue_redraw()
	await process_frame

func _check_wide_faction_button() -> void:
	for target in [Vector2i(640, 360), Vector2i(904, 500), Vector2i(2543, 1308)]:
		var ratio := minf(target.x / 640.0, target.y / 360.0)
		g.w = target.x / ratio
		g.h = target.y / ratio
		g.scale = Vector2.ONE * ratio
		g.position = Vector2.ZERO
		g.queue_redraw()
		await process_frame
		await process_frame
		check(g.buttons.has("book_factions"), "wide header keeps faction button %s" % target)
		if g.buttons.has("book_factions"):
			var area: Rect2 = g.buttons.book_factions
			var corner := Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)
			check(area.size == Vector2(56, 44) and not area.intersects(corner), "faction flag target size and corner clearance %s" % target)
		if g.buttons.has("book_side_0"):
			var min_left: float = g.w
			var max_right: float = 0.0
			for key in g.buttons:
				if str(key).begins_with("book_pick_") or str(key).begins_with("book_side_") or str(key) == "book_close":
					min_left = minf(min_left, g.buttons[key].position.x)
					max_right = maxf(max_right, g.buttons[key].end.x)
			check(min_left >= 60.0 and max_right <= g.w - 32.0, "codex keeps dynamic-island and right margins %s" % target)
	g._resize()
	g.queue_redraw()
	await process_frame
	await process_frame

func _check_original_roster_fixed() -> void:
	var clean = g.Model.new(1221)
	for spec in [["victoria", "book_site_victoria"], ["peacock", "book_special_elephant"]]:
		var f_idx := _faction_index(spec[0])
		var roster: Array = clean.cfg.factions[f_idx].recruits
		g.book.open(clean, roster[0])
		g.book._show_faction(f_idx)
		g.queue_redraw()
		await process_frame
		await process_frame
		check(roster.size() == 8 and g.book.page == 0, "real faction has eight recruits on page one " + spec[0])
		check(not g.buttons.has("book_page_-1") and not g.buttons.has("book_page_1"), "eight recruits never paginate " + spec[0])
		check(g.buttons.has(spec[1]), "extra unit slot visible " + str(spec[1]))
		var before := {}
		var complete := true
		for kind in roster:
			var key := "book_pick_%d" % kind
			if not g.buttons.has(key):
				complete = false
			else:
				before[key] = g.buttons[key]
				if g.buttons[key].size.y < 40 or (g.buttons.has(spec[1]) and g.buttons[key].intersects(g.buttons[spec[1]])):
					complete = false
		check(complete, "all eight recruits share page one clear of extra slot " + spec[0])
		shot("book_extra_strip_" + spec[0])
		await button(spec[1])
		var stable: bool = g.book.page == 0 and g.book.special_units.has(g.book.active)
		for kind in roster:
			var key := "book_pick_%d" % kind
			if not g.buttons.has(key) or (before.has(key) and g.buttons[key] != before[key]):
				stable = false
		check(stable, "selecting national-policy unit keeps page and eight tile rects fixed " + spec[0])
		var t3_kind: int = roster[6]
		check(clean.unit(t3_kind).tier == 3 and g.buttons.has("book_pick_%d" % t3_kind), "tier-3 recruit stays on first page " + spec[0])
		await button("book_pick_%d" % t3_kind)
		check(g.book.page == 0 and not g.book.special_units.has(g.book.active) and not g.buttons.has("book_page_1"), "picking tier-3 unit from extra stays on first page " + spec[0])
	g.book.open(g.game, g.game.cfg.factions[0].recruits[0])
	g.queue_redraw()
	await process_frame
	await process_frame

func run():
	g = load("res://campaign.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	for i in 4: await process_frame
	fill_rosters()
	var original = g.game.factions.duplicate()
	await button("book")
	shot("book_stats")
	await _check_codex()
	await _check_animation()
	var close_area = g.buttons.book_close
	var rules_area = g.buttons.book_rules
	var first_side = g.buttons.book_side_0
	await button("book_rules")
	check(g.buttons.book_rules == rules_area and g.buttons.book_close == close_area, "rules and compare keep their bounds")
	await button("book_rules")
	await button("book_factions")
	check(g.buttons.book_close == close_area, "back stays put in the faction picker")
	var areas = []
	for i in 16:
		var area = g.buttons["book_nation_%d" % i]
		check(Rect2(0,0,g.w,g.h).encloses(area) and area.size.y >= 40,"visible faction %d" % i)
		for other in areas: check(not area.intersects(other),"no shared hit areas")
		areas.append(area)
	shot("book_full")
	var right = g.book.pair[1]
	for i in 16:
		var roster = g.game.cfg.factions[i].recruits
		await button("book_nation_%d" % i)
		check(g.book.faction == i and g.book.pair[g.book.active] == roster[0], "flag switch picks the first unit %d" % i)
		check(g.book.page == 0 and not g.buttons.has("book_page_-1"),"roster opens at first page")
		for j in roster.size():
			if j > 0 and j%7 == 0: await button("book_page_%d" % (j/7))
			var key = "book_pick_%d" % roster[j]
			check(g.buttons[key].size.y >= 40 and g.buttons[key].size.x >= 40, "mobile unit target")
			check(g.buttons.book_side_0 == first_side and g.buttons.book_close == close_area, "fixed actions across rosters: side %s / %s, close %s / %s" % [g.buttons.book_side_0, first_side, g.buttons.book_close, close_area])
			# The other column's unit can be picked too: equal kinds compare equal.
			await button(key)
			check(g.book.pair == [roster[j],right],"selection %d/%d" % [i,j])
		check(not g.buttons.has("book_page_3"),"end of roster")
		await button("book_side_1")
		await button("book_side_0")
		check(g.book.page == 2 and g.buttons.has("book_pick_%d" % roster.back()),"restore selected page")
		await button("book_page_1")
		await button("book_factions")
		await button("book_close")
		check(g.book.page == 1 and g.book.faction == i,"cancel preserves page")
		if i < 15: await button("book_factions")
	var last = g.game.cfg.factions[15].recruits.back()
	var other = g.game.cfg.factions[14].recruits.back()
	await button("book_side_1")
	await button("book_factions")
	await button("book_nation_14")
	await button("book_page_1")
	await button("book_page_2")
	await button("book_pick_%d" % other)
	check(g.book.pair == [last,other],"two new factions compare")
	shot("book_paged")
	g.book.open(g.game,last)
	var lines = g.book.skills(g.game.unit(last))
	var guard = g.game.unit(0)
	var guard_stats = g.book.stats(g.game, 0)
	check(g.book.LABELS[8] == "护甲" and guard_stats[8] == guard.armor and guard_stats.size() == g.book.LABELS.size(), "armor has its own codex stat row")
	check(g.book.LABELS[10] == "重量" and is_equal_approx(guard_stats[10], guard.weight), "weight has its own codex stat row")
	check(g.book.pair == [last,0] and g.book.page == 2,"configured counterpart and initial page")
	check(lines[0] == "测试技能" and lines[1] == "独立说明" and lines[4] == "阵营提示","custom skill text")
	var roster0: Array = g.game.cfg.factions[0].recruits
	await button("book_factions")
	await button("book_nation_0")
	await button("book_pick_%d" % roster0[1])
	check(g.book.pair[0] == roster0[1], "choose a non-first unit after switching flags")
	await button("book_factions")
	await button("book_nation_0")
	check(g.book.pair[0] == roster0[1], "re-selecting the current banner keeps the chosen unit")
	await _check_same_unit_compare(roster0)
	await button("book_close")
	check(g.game.factions == original and g.game.gold == [550,550],"does not alter the match")
	for voice in g.sound._voices: voice.stop()
	for track in g.sound._music: track.stop()
	g.queue_free()
	await process_frame
	await process_frame
	print("Book 16 x 16 ",root.size," failures ",failures)
	quit(1 if failures else 0)

func _check_same_unit_compare(roster: Array) -> void:
	g.book.open(g.game, roster[1], roster[0])
	g.queue_redraw()
	await process_frame
	await process_frame
	check(g.book.pair == [roster[1], roster[0]], "distinct units before the like-for-like pick")
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var picked_peak: float = _rim_peak(image, g.buttons["book_pick_%d" % roster[1]])
	var compare_peak: float = _rim_peak(image, g.buttons["book_pick_%d" % roster[0]])
	var idle_peak: float = _rim_peak(image, g.buttons["book_pick_%d" % roster[5]])
	check(picked_peak > compare_peak + 0.2 and picked_peak > idle_peak + 0.2,
		"picked unit rim outshines the blue compare tile (%.2f / %.2f / %.2f)" % [picked_peak, compare_peak, idle_peak])
	var active_header: float = _rim_peak(image, g.buttons["book_side_0"])
	var other_header: float = _rim_peak(image, g.buttons["book_side_1"])
	var swap_peak: float = _rim_peak(image, g.buttons["book_swap"])
	check(active_header > other_header + 0.2 and active_header > swap_peak + 0.2,
		"edited side outshines the other side and the switch button (%.2f / %.2f / %.2f)" % [active_header, other_header, swap_peak])
	await button("book_pick_%d" % roster[0])
	check(g.book.pair == [roster[0], roster[0]], "picking the other side's unit compares the same unit")

# Brightest rim pixel of a tile in the rendered frame: the gold selection mark
# must be the brightest outline, with compare blue and the switch kept dimmer.
func _rim_peak(image: Image, area: Rect2) -> float:
	var origin: Vector2 = g.to_global(area.position)
	var left: int = int(round(origin.x))
	var top: int = int(round(origin.y))
	var right: int = int(round(origin.x + area.size.x * g.scale.x))
	var bottom: int = int(round(origin.y + area.size.y * g.scale.y))
	var peak := 0.0
	for x in range(left + 8, right - 8):
		# Stay inside the tile: adjacent headers share a border column and must
		# not leak their own highlight into this measurement.
		for dy in [0, 1, 2]:
			var row: int = clampi(top + dy, 0, image.get_height() - 1)
			peak = maxf(peak, image.get_pixel(x, row).get_luminance())
	for y in range(top + 8, bottom - 8):
		for dx in [0, 1, 2]:
			var col: int = clampi(left + dx, 0, image.get_width() - 1)
			peak = maxf(peak, image.get_pixel(col, y).get_luminance())
	return peak
