extends "res://tests/campaign_touch.gd"

func audit(name: String):
	var screen = Rect2(0, 0, g.w, g.h).grow(0.01)
	for key in g.buttons:
		var area = g.buttons[key]
		check(screen.encloses(area), "%s %s inside screen" % [name, key])
		var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
		check(content.encloses(area), "%s %s inside content safe area" % [name, key])
		for other in g.buttons:
			if key < other:
				check(not area.intersects(g.buttons[other]), "%s overlapping %s/%s" % [name, key, other])
	shot("ranks_" + name)

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.career = preload("res://src/career.gd").new("")
	root.add_child(g)
	for i in 5:
		await process_frame
	audit("title")
	var party = g.pixels.factions.duplicate()
	await button("ranks")
	audit("offline")
	check(g.dialog == "ranks" and not g.buttons.has("mode_ai"), "rankings are modal")
	await button("rank_rate")
	check(g.ranks._key() == "rate", "rate board")
	await button("rank_tab_1")
	await button("rank_pick")
	audit("picker")
	for i in 16:
		check(g.buttons.has("rank_pick_%d" % i), "all factions selectable")
	await button("rank_pick_2")
	check(g.ranks._key() == "clear_2", "campaign selection")
	for i in 35:
		g.career.record_match(2, 0, int(i % 3 == 0), i, "")
	g.career.record_clear(2, "")
	g.career.record_clear(2, "")
	await button("rank_tab_2")
	check(g.ranks._key() == "pvp_2", "same faction in duel")
	var rows = []
	var names = ["风林火山", "横槊赋诗", "金戈铁马", "气吞万里", "长风破浪", "运筹帷幄"]
	for i in names.size():
		rows.append({"name": "%s %04d" % [names[i], 2020 + i * 793], "rank": i + 1, "score": 294 - i * 47})
	for i in 4:
		g.ranks.sync.leaders["clear_%d" % i] = {"name": rows[i].name, "rank": 1, "score": 31 - 3 * i}
		g.ranks.sync.leaders["pvp_%d" % i] = rows[5 - i]
	g.ranks.sync.boards.pvp_2 = {"rows": rows, "me": {"rank": 24, "score": 23}}
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	audit("faction")
	await button("rank_next")
	check(g.ranks.page == 1 and not g.buttons.has("rank_next"), "last page")
	await button("rank_prev")
	await button("rank_tab_0")
	await button("rank_hall")
	audit("hall")
	await button("rank_next")
	check(g.buttons.has("rank_open_pvp_4"), "next four factions")
	await button("rank_prev")
	await button("rank_open_clear_2")
	check(g.ranks._key() == "clear_2" and not g.ranks.hall, "open a champion's board")
	await button("rank_tab_3")
	audit("career")
	await button("rank_pick")
	await button("rank_pick_2")
	check(g.ranks.personal == 2 and g.career.row(2).wins == 23, "personal faction")
	await button("rank_pick")
	await button("rank_pick_-1")
	check(g.ranks.personal == -1 and g.pixels.factions == party, "read only selection")
	await button("rank_tab_4")
	audit("daily_local")
	check(g.ranks._key() == "daily" and g.buttons.has("rank_daily_go") and not g.buttons.has("rank_pick"), "daily board tab without faction picker")
	for i in 6:
		g.daily._scores["2026-12-%02d" % (10 + i)] = [1200 - i * 30, i + 1]
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	audit("daily_local_rows")
	await button("rank_next")
	check(g.ranks.page == 1, "local daily paging")
	await button("rank_prev")
	await button("rank_daily_go")
	check(g.dialog == "daily" and g.buttons.has("daily_board") and g.buttons.has("daily_play"), "go to daily brief from board")
	audit("daily_brief")
	await button("daily_board")
	check(g.dialog == "ranks" and g.ranks.tab == 4, "open board from daily brief")
	await button("rank_back")
	check(g.dialog == "daily", "board back returns to daily brief")
	await button("daily_back")
	await button("ranks")
	await button("rank_back")
	check(g.dialog == "" and g.buttons.has("mode_ai"), "exit rankings")
	print("Rankings UI ", root.size, " failures ", failures)
	quit(int(failures > 0))
