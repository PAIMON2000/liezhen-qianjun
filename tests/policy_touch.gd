extends SceneTree

# Use a separate profile for test runs. -- --shots also captures the actual game viewport.
const Scene = preload("res://skins/golden_plain.tscn")
var g
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func frame():
	if DisplayServer.get_name() == "headless":
		await process_frame
		await process_frame
	else:
		await RenderingServer.frame_post_draw

func tap(at: Vector2):
	g._press(0,at)
	g._release(0,at)
	await frame()

func click(key: String):
	check(g.buttons.has(key), "missing " + key + ": " + str(g.buttons.keys()))
	if not g.buttons.has(key):
		quit(1)
		await process_frame
		return
	await tap(g.buttons[key].get_center())

func shot(label: String):
	if "--shots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless": return
	var img = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/policy-ui"))
	img.save_png("res://.work/policy-ui/%s-%d.png" % [label,img.get_width()])

func audit_content(label: String) -> void:
	var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
	for key in g.buttons:
		check(content.encloses(g.buttons[key]), "%s %s inside content safe area" % [label, key])
	for slot in 3:
		check(content.encloses(g.policies.cards.rect(g, slot)), "%s card %d inside content safe area" % [label, slot])
	check(content.encloses(g.policies.cards.confirm_rect(g)), "%s confirm inside content safe area" % label)

func check_preview(cards) -> void:
	g.set_process(false)
	await tap(cards.rect(g, 0).get_center())
	var tick = g.game.tick
	var rng_state = g.game.rng.state
	check(cards.preview.pose() == g.Pixels.Frames.READY, "wonder preview starts at wind-up")
	var before: Image
	var cut: Rect2i
	if DisplayServer.get_name() != "headless":
		await create_timer(0.32).timeout
		await frame()
		# Keep the comparison inside the main figure, excluding the two escorts.
		var card = cards.rect(g, 0)
		var center = g.to_global(Vector2(card.get_center().x, card.position.y + 60))
		cut = Rect2i(Rect2(center - Vector2.ONE * 22 * g.scale.x, Vector2.ONE * 44 * g.scale.x))
		before = root.get_texture().get_image().get_region(cut)
	g._process(0.22)
	await frame()
	check(cards.preview.pose() == g.Pixels.Frames.STRIKE, "wonder preview strikes")
	if before:
		check(before.get_data() != root.get_texture().get_image().get_region(cut).get_data(), "animated wonder in hand")
	check(g.game.tick == tick and g.game.rng.state == rng_state and g.game.policy[0] == -1, "pure card preview")
	g.set_process(true)

func check_city_policy_preview():
	var city = Scene.instantiate()
	city.game = preload("res://src/realm_battle.gd").new()
	city.world = preload("res://src/realm_view.gd").new(preload("res://src/realm_store.gd").new(""))
	city.game.phase = "battle"
	city.w = 640.0
	city.h = 360.0
	city.home.notice_open = false
	city.sound.muted = true
	var layout: Dictionary = city.renderer.battle_ribbon_layout(city)
	var gap := preload("res://src/battle_ribbon.gd").ROW_GAP
	check(layout.has("policies") and layout.has("book") and layout.policies.position.x == layout.book.position.x and is_equal_approx(layout.policies.end.y + gap, layout.book.position.y), "city policy tool above book with shared row gap")
	city._command("policies")
	check(city.dialog == "policies", "city opens shared policies overview")
	for col in city.policies.detail_columns(city):
		var entries: Array = city.book.policy_entries(city.game, col.faction_index, true)
		check(col.entries[0] == entries[0], "city shows the faction passive")
		for row in range(1, 4):
			check(col.entries[row].title == entries[row].title and col.entries[row].lines == ["需在竞技模式中使用"], "city explains competitive-only choice")
	check(not city.game.policies_enabled and not city.policies.pending(city) and not city.policies.action(city, "edit_sites"), "city policies stay read-only")
	city._command("close")
	check(city.dialog == "", "city closes policies overview")
	city.free()

func run():
	check_city_policy_preview()
	g = Scene.instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	g.sound.muted = true
	g.home.notice_open = false
	await frame()
	await click("mode_ai")
	await click("faction_0")
	await click("country_2")
	await click("classic")
	await click("camp_menu")
	await click("policies")
	check(g.dialog == "policies" and g.buttons.has("close"), "room opens policy overview")
	var cols: Array = g.policies.detail_columns(g)
	check(cols.size() == 2 and cols[0].side == 0 and cols[1].side == 1, "room policy overview shows both armies")
	var enemy_entries: Array = g.book.policy_entries(g.game, g.game.factions[1], true)
	check(cols[0].title.begins_with("我方") and cols[1].title.begins_with("敌方"), "policy columns label both sides")
	check(cols[1].entries.size() == 4, "enemy column lists passive and three policies")
	for row in 4:
		var expected: Array = enemy_entries[row].lines.filter(func(line): return not str(line).begins_with("快速局："))
		check(cols[1].entries[row].lines == expected and not expected.is_empty(), "classic shows only the applicable codex numbers %d" % row)
	check(cols[0].entries[1].lines.size() >= 2 and str(cols[0].entries[0].lines[0]) != "", "passive and wonder descriptions shown")
	audit_content("room_policies")
	shot("room_policies")
	await click("close")
	check(g.dialog == "", "close room policy overview")
	await click("room_continue")
	var m = g.game
	check(m.policies_enabled and m.faction_id(0) == "zhendan","economy lobby")
	shot("opening")
	await click("opening_0")
	await click("policies")
	check(g.dialog == "policies","inspect passive before choice")
	await click("close")
	# Skip combat time, keep the real draft, start, settlement and income path.
	for round_no in range(1,5):
		check(not g.policies.pending(g),"early choice")
		g._command("start")
		if g.dialog == "reserve": g._command("commit_draft")
		check(m.phase == "battle","start")
		m._finish()
		m.match_over = false
		g._process(1.1)
		await frame()
	var cards = g.policies.cards
	check(m.round_no == 5 and g.policies.pending(g),"round 5 prompt")
	await create_timer(0.38).timeout
	await frame()
	var pick = cards.rect(g,0).get_center()
	var ok = cards.confirm_rect(g).get_center()
	await tap(cards.rect(g, 2).get_center())
	check(cards.selected == 2, "raise the rightmost card")
	var top_right = Vector2(cards.rect(g, 2).get_center().x, g.UI.CORNER_SIZE.y - 1)
	check(cards._card_at(g, top_right) == -1, "raised card stays below the platform menu")
	await tap(pick)
	check(cards.selected == 0 and m.policy[0] == -1,"inspect before committing")
	await click("menu")
	check(g.dialog == "menu","menu during hand")
	await click("close")
	check(cards.selected == 0 and m.policy[0] == -1,"resume without committing")
	g._press(-1,ok,true)
	g._release(-1,ok)
	check(m.policy[0] == -1,"right click cannot commit")
	audit_content("hand")
	shot("hand")
	await tap(ok)
	check(m.policy[0] == 0 and g.policies.editing,"wall editor")
	var cell = m.armies[0][0].cell
	var point = g.project(m.zone(0).position + (Vector2(cell) + Vector2(1,1.5))*m.PITCH)
	await tap(point)
	check(m.sites[0].size() == 1 and m.sites[0][0] == cell,"wall on occupied cells")
	await click("site_done")
	check(g.policies.editing,"no partial placement")
	await tap(point)
	check(m.sites[0].is_empty(),"tap to remove")
	g._press(0,g.buttons.site_token.get_center())
	g._motion(0,point)
	g._release(0,point)
	check(m.sites[0].size() == 1,"drag wall")
	await frame()
	await click("site_clear")
	await click("site_auto")
	check(m.sites[0].size() == 5 and m.placement_complete(0),"five sites")
	g.notice_time = 0
	g.queue_redraw()
	await frame()
	check(g.buttons.site_clear.size == g.buttons.site_auto.size and g.buttons.site_auto.size == g.buttons.site_done.size, "site actions share size")
	check(is_equal_approx(g.buttons.site_auto.position.x - g.buttons.site_clear.end.x, g.buttons.site_done.position.x - g.buttons.site_auto.end.x), "site actions share gaps")
	shot("wall")
	await click("site_done")
	await click("policies")
	var chosen_cols: Array = g.policies.detail_columns(g)
	check(chosen_cols[0].pick == m.policy[0] and int(chosen_cols[0].pick) >= 0, "chosen policy marked in details")
	audit_content("details")
	shot("details")
	await click("edit_sites")
	await click("site_done")
	await click("start")
	if g.dialog == "reserve": await click("commit_draft")
	check(m.phase == "battle" and m.sim.policy.zones[0].size() == 5,"wall deployment")
	m.step()
	check(range(m.sim.split).any(func(k): return m.sim.policy.wall_active(k,m.sim.tick)),"wall entry buff")
	shot("battle")
	if g.buttons.has("tools_unfold"): await click("tools_unfold")
	await click("policies")
	check(g.dialog=="policies","battle policy details accessible from tools")
	shot("revealed")
	await click("close")
	m._finish()
	m.match_over = false
	g.speed = 4
	g._process(1.1)
	await frame()
	check(g.speed == 4,"AI keeps player speed across rounds")
	check(not g.policies.pending(g) and m.sites[0].size() == 5,"persists next round")
	for i in m.cfg.factions.size():
		g.game = g.Model.new(42)
		g.game.factions = [i,0]
		g.pixels.matchup(i,0)
		g.options.configure(g.game,true)
		g.game.enable_policies()
		if g.game.faction_id(0) == "pharaoh":
			var income = "".join(g.policies.detail_columns(g)[0].entries[2].lines)
			check(income.contains("75") and not income.contains("100"), "quick river bonus displays only 75 gold")
		g.game.round_no = 3
		g.game.phase = "deploy"
		g.selected_kind = g.game.recruits(0)[0]
		g.policies.reset()
		g._layout()
		g.queue_redraw()
		await frame()
		check(g.policies.pending(g) and cards._dealt,"quick choice")
		if i in [g.Pixels.GAUL, g.Pixels.PEACOCK]:
			await check_preview(cards)
		await tap(cards.rect(g,1).get_center())
		check(cards.selected == 1,"second card")
		g._press(1,cards.rect(g,0).get_center())
		g._motion(1,ok)
		await frame()
		g._release(1,ok)
		await frame()
		check(g.game.policy[0] == 0,"drag wonder " + str(i))
		if g.policies.editing:
			if i == g.Pixels.GAUL:
				await click("site_finish_auto")
				check(not g.policies.editing and g.game.placement_complete(0), "one tap completes the banner and returns to recruitment")
				await click("policies")
				await click("edit_sites")
			await click("site_auto")
			if i in [g.Pixels.FUSANG, g.Pixels.KHANATE]:
				var model = g.game
				var marker = model.sites[0][0]
				check(g.policies._marked_company(model, marker).is_empty(), "empty marker")
				model.gold[0] = 1000
				check(model.buy(0, g.selected_kind, Vector2i(18, 4)) == "", "first target")
				if i == g.Pixels.KHANATE:
					check(g.policies._marked_company(model, marker).is_empty(), "foot soldiers cannot flank")
					check(model.buy(0, 58, Vector2i(2, 4)) == "", "flanking cavalry")
				var target = g.policies._marked_company(model, marker)
				check(target.kind == (58 if i == g.Pixels.KHANATE else g.selected_kind), "correct marker target")
			await click("site_done")
	print("Policy touch failures: ",failures)
	g.queue_free()
	await process_frame
	quit(int(failures > 0))
