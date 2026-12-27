extends "res://tests/campaign_touch.gd"

class TestLink:
	var sent := []
	func poll(): return ""
	func send(packet): sent.append(JSON.parse_string(packet).op)

class HeaderView extends "res://skins/golden_plain.gd":
	var crests := {}

	func _header():
		crests.clear()
		super()
		if renderer.has_method("round_flag_box") and duel and (renderer.compact_draft(self) or renderer.active(self)):
			for side in 2:
				crests[side] = renderer.round_flag_box(self, side)

	func _shield(x: float, side: int, y_offset: float = 0.0):
		crests[side] = Rect2(x - 16, 0, 32, 42)
		super(x, side, y_offset)

func audit(stage: String, seat: int):
	var corner = Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)
	var left: Rect2 = g.crests[0]
	var right: Rect2 = g.crests[1]
	check(is_equal_approx(left.get_center().x + right.get_center().x, g.w), stage + " symmetric crests")
	check(g.w / 2 - left.get_center().x <= 146 and left.end.x < g.w / 2 - 48, stage + " flank round")
	check(not right.intersects(corner), stage + " right crest visible")
	if g.buttons.has("deploy_view"):
		check(is_equal_approx(g.buttons.deploy_view.get_center().x, g.w / 2), "round centred")
	for key in g.buttons:
		var area = g.buttons[key]
		check(not area.intersects(left) and not area.intersects(right), stage + " clear of " + key)
		check(not area.intersects(corner), stage + " reserved corner " + key)
		for other in g.buttons:
			if key < other:
				check(not area.intersects(g.buttons[other]), stage + " " + key + " overlaps " + other)
	shot("duel_%d_%s" % [seat, stage])

func run():
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	g = HeaderView.new()
	root.add_child(g)
	g.set_process(false)
	g.room.active = false
	for i in 4: await process_frame
	for seat in 2:
		g.duel = g.Versus.new(seat, [0, 1], 123)
		g.duel.battle.life = [10, 9]
		g._set_online_board(g.duel.draft())
		g._command("opening_0")
		await RenderingServer.frame_post_draw
		check(g.pixels.factions == [0, 1] and g.game.life == [10, 9] and g.game.factions[seat] == seat, "canonical draft matches battle sides")
		check(g.game.deployment_tile() == Vector2i(4, 4), "both online seats use the common square deployment grid")
		for c in g.game.armies[seat]:
			var layout: Dictionary = g.renderer.deploy_layout(g, c.kind, seat, c.cell)
			check((layout.area.size / Vector2(layout.size)).is_equal_approx(Vector2(64, 64) * g._deploy_scale()), "online formation uses complete square tiles")
		audit("deploy", seat)
		var crests = g.crests.duplicate()
		if g.renderer.compact_draft(g):
			var before = g.game.gold.duplicate()
			var kind: int = g.game.recruits(seat)[0]
			await button("kind_%d"%kind)
			check(g.game.armies[seat].size()==4 and g.game.armies[1-seat].is_empty(), "tap recruits for the correct seat")
			check(g.game.gold[seat]==before[seat]-g.game.price(seat,kind) and g.game.gold[1-seat]==before[1-seat], "charge local seat only")
			await button("undo_buy")
			check(g.game.gold==before, "undo restores the local budget")
		await button("book")
		check(g.dialog == "book", "draft book remains accessible")
		await button("book_close")
		await button("upgrade")
		check(g.dialog == "upgrade", "mobilisation remains accessible")
		await button("close")
		if g.renderer.compact_draft(g):
			check(not g.buttons.has("deploy_side"), "draft has no floating side button")
			g._command("deploy_side")
			await RenderingServer.frame_post_draw
		else: await button("deploy_side")
		check(g.deploy_shift > 0.5, "show the opposing deployment")
		if g.renderer.compact_draft(g):
			check(not g.buttons.has("deploy_side"), "draft has no floating side button")
			g._command("deploy_side")
			await RenderingServer.frame_post_draw
		else: await button("deploy_side")
		if g.renderer.compact_draft(g):
			check(not g.buttons.has("deploy_view"), "draft has no floating overview button")
			g._command("deploy_view")
			await RenderingServer.frame_post_draw
		else: await button("deploy_view")
		check(g.deploy_overview and g.crests == crests, "overview keeps the crests fixed")
		if g.renderer.compact_draft(g):
			check(not g.buttons.has("deploy_view"), "draft has no floating overview button")
			g._command("deploy_view")
			await RenderingServer.frame_post_draw
		else: await button("deploy_view")
		var own_zone: Rect2 = g.game.zone(seat)
		var sample_cell: Vector2i = g.game.align_deployment_cell(g.selected_kind, Vector2(2, 12) + Vector2(g.game.legacy_cell_offset(seat)))
		var own_point: Vector2 = g.project(g.game.center(seat, g.selected_kind, sample_cell))
		check(g.game.armies[seat].size() == 3 and g.game.armies[1 - seat].is_empty(), "own opening army on seat side")
		check(g._drop_cell(own_point) == sample_cell and g.game.zone(seat).has_point(g.unproject(own_point)), "own zone snaps to the same square on either seat")
		check(own_zone.has_point(g.unproject(own_point)), "own zone maps under own side")
		check(g.duel.lock_in(g.game), "lock local draft")
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		audit("locked", seat)
		check(not g.buttons.has("start") and not g.buttons.has("upgrade"), "locked draft is read-only")
		var peer = g.Versus.new(1-seat, [0, 1], 123)
		var other = peer.draft()
		check(other.choose_opening(1, peer.seat) and peer.lock_in(other), "lock peer draft")
		g.duel.receive({"op":"lock", "round":1})
		g.duel.receive({"op":"plan", "round":1, "data":peer.plan})
		var draft_cells: Array = g.game.armies[seat].map(func(c): return "%d:%d:%d" % [c.kind, c.cell.x, c.cell.y])
		draft_cells.sort()
		g._set_online_board(g.duel.battle)
		var battle_cells: Array = g.game.armies[seat].map(func(c): return "%d:%d:%d" % [c.kind, c.cell.x, c.cell.y])
		battle_cells.sort()
		check(battle_cells == draft_cells, "seat %d company cells unchanged from deploy to battle" % seat)
		var mid_screen: float = g.project(g.game.board.get_center()).x
		for c in g.game.armies[seat]:
			var own_side_screen: bool = g.project(g.game.center(seat, c.kind, c.cell)).x > mid_screen
			check(own_side_screen == (seat == 1), "seat %d companies draw on matching side of midline" % seat)
		g.duel.clock.epoch = 0
		await RenderingServer.frame_post_draw
		check(g.pixels.factions == [0, 1] and g.game.life == [10, 9], "host first on shared board")
		check(g.crests == crests, "preparation keeps the crests fixed")
		audit("prepare", seat)
		check(g.buttons.has("ready") and not g.buttons.has("speed") and not g.buttons.has("pause"), "online ready instead of local playback")
		g.duel.clock.prep_left = 0
		g.game.step()
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		check(g.crests == crests, "combat keeps the crests fixed")
		audit("battle", seat)
		await button("menu")
		check(g.buttons.has("leave"), "online battle menu allows leaving the match")
		await button("close")
		if g.buttons.has("tools_unfold"): await button("tools_unfold")
		await button("policies")
		check(g.dialog == "policies", "policies remain accessible")
		await button("close")
		await check_round_barrier(seat)
	g.queue_free()
	await create_timer(0.15).timeout
	print("Versus header ", root.size, " failures ", failures)
	quit(int(failures > 0))

# Isolated transport. Use the real local report and feed the peer response later.
func check_round_barrier(seat: int) -> void:
	var old_link = g.link
	var link := TestLink.new()
	g.link = link
	var battle = g.game
	var duel = g.duel
	var recorded: int = g.archive.size()
	battle.sim.winner = 0 if seat == 0 else -1
	battle._finish()
	var previous: int = battle.gold[seat]
	var payout: int = battle.next_income(seat)
	duel.sent = true # The fixture exchanged plans directly, before installing the test link.
	duel.clock.stopped = true
	duel.clock.result_digest = duel.clock.digest()
	g._process(0.36)
	await RenderingServer.frame_post_draw
	check(g.in_result_hold() and link.sent == ["report"], "hold starts with report only")
	if seat == 0:
		duel.receive({"op":"report","round":1,"data":duel.report})
		duel.receive({"op":"next","round":1})
	g._process(0.7)
	if seat == 1:
		await RenderingServer.frame_post_draw
		check(g.round_break() and not g.buttons.has("next") and not g.buttons.has("battle_stats"), "no report page while waiting")
		check(link.sent == ["report"] and g.archive.size() == recorded and battle.gold[seat] == previous, "unverified battle cannot advance")
		duel.receive({"op":"report","round":1,"data":duel.report})
		g._process(0.05)
		g._process(0.05)
		check(g.waiting_next and battle.round_no == 1 and link.sent == ["report","next"], "single automatic next packet while awaiting peer")
		duel.receive({"op":"next","round":1})
		g._process(0.05)
	check(link.sent == ["report","next"] and not g.waiting_next, "one automatic acknowledgement")
	check(g.game.phase == "deploy" and g.game.round_no == 2 and g.game.gold[seat] == previous+payout, "private draft with seat income")
	check(g.renderer.battle_stats_available(g) and not g.renderer.battle_stat_rows(g).is_empty(), "next online deployment retains the verified round's contribution data")
	g._command("battle_stats")
	check(g.battle_stats_open and g.dialog == "", "online player can open the verified round statistics without a modal")
	g._command("battle_stats_close")
	check(not g.battle_stats_open and g.dialog == "", "online player can close the overlay without leaving private deployment")
	check(g.income_amount == payout and g.income_left > 0, "one visible credit")
	check(g.archive.size() == recorded+1, "one archived round " + g.archive.error)
	if seat == 1: check(g.game.life == [10,9], "draw leaves both helmets intact")
	g.link = old_link
