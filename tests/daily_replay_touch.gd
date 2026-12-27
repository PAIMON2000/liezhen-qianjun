extends "res://tests/campaign_touch.gd"

# Keep the mock leaderboard on the fixture date even after midnight.
class DailyBoardFixture:
	var challenge
	var day_key: String:
		get: return challenge.day_key
	var best: int:
		get: return challenge.best

	func _init(source) -> void:
		challenge = source

	func date_key() -> String:
		return challenge.day_key

class BridgeMock:
	var sent: Array = []
	func submit(raw: String) -> void:
		sent.append(JSON.parse_string(raw))
	func poll() -> String:
		return "[]"

func _audit(tag: String) -> void:
	var screen := Rect2(0, 0, g.w, g.h).grow(0.01)
	for key in g.buttons:
		var box: Rect2 = g.buttons[key]
		check(screen.encloses(box), "%s %s clipped" % [tag, key])
		for other in g.buttons:
			if key < other:
				check(not box.intersects(g.buttons[other]), "%s %s overlaps %s" % [tag, key, other])
	if "--shots" in OS.get_cmdline_user_args():
		var dir := "res://.work/mission_test/"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		root.get_texture().get_image().save_png(dir + "%s_%d.png" % [tag, root.size.x])

func _advance() -> void:
	# Keep the normal timing and completion hooks. Only omit intermediate draws.
	for i in g.game.LIMIT + 2:
		if g.game.phase != "battle" or g.paused:
			break
		g._process(0.2)
	check(g.game.phase == "result", "finished battle")
	g._process(1.1)
	await RenderingServer.frame_post_draw

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.career = preload("res://src/career.gd").new("")
	root.add_child(g)
	# Other test windows may take desktop focus while synthetic taps are
	# running. Do not let the desktop auto-pause the replay between two taps.
	if g.get_window().focus_exited.is_connected(g._on_focus_lost):
		g.get_window().focus_exited.disconnect(g._on_focus_lost)
	for i in 6:
		await process_frame
	g.set_process(false)
	_audit("title")
	var original = g.game
	await button("history")
	_audit("empty")
	await button("history_back")
	g.daily.refresh(1797868800)
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	check(g.buttons.has("home_daily_play") and g.buttons.has("home_daily_board"), "daily controls live on the A menu card")
	_audit("brief")
	await button("home_daily_board")
	_audit("daily_board_local")
	check(g.dialog == "ranks" and g.ranks.tab == 4, "daily board from brief")
	await button("rank_back")
	check(g.dialog == "", "daily board returns to menu")
	await button("home_daily_play")
	_audit("draft")
	check(g.game != original and g.game.phase == "deploy", "daily deployment")
	var draft_tools: Dictionary = g.buttons.duplicate()
	for key in ["book", "toggle_flags", "mini_map"]:
		check(draft_tools.has(key), "daily draft tool " + key)
	await button("toggle_flags")
	check(not g.deploy_flags_visible and g.deploy_tags.is_empty(), "daily draft flags hide pennants")
	await button("toggle_flags")
	check(g.deploy_flags_visible and not g.deploy_tags.is_empty(), "daily draft flags restore pennants")
	await button("mini_map")
	check(g._chart_visible(), "daily draft minimap opens")
	var draft_center: Vector2 = g.deploy_center
	var draft_overview: bool = g.deploy_overview
	var draft_shift: float = g.deploy_shift
	var chart: Rect2 = g._chart()
	await tap(chart.position + chart.size * Vector2(0.25, 0.5))
	check(not g.deploy_center.is_equal_approx(draft_center), "daily draft minimap pans deployment camera")
	g.deploy_center = draft_center
	g.deploy_overview = draft_overview
	g.deploy_shift = draft_shift
	g._layout()
	await RenderingServer.frame_post_draw
	await button("mini_map")
	check(not g._chart_visible(), "daily draft minimap closes")
	check(g.game.features != null and g.game.features.map_index == g.daily.FACTION_MAP and g.landscape.terrain == g.game.features, "daily enters the faction battlefield and refreshes the scene")
	check(g.landscape.oak_trial.faction == g.Pixels.NAMES[g.game.factions[0]], "daily scene uses the assigned player faction theme")
	var daily_offset: Vector2 = g.game.arena_offset
	check(daily_offset.length() >= g.game.ARENA_MIN_SHIFT, "daily arena is randomly positioned")
	var spent := 0
	for reinforcement in g.game.armies[1].slice(3):
		spent += g.game.price(1, reinforcement.kind)
	var cheapest: int = g.game.recruits(1).map(func(k): return g.game.price(1, k)).min()
	check(spent > 0 and spent <= g.daily.EXTRA_GOLD and g.daily.EXTRA_GOLD - spent < cheapest, "enemy uses affordable reinforcements")
	check(g.game.gold[0] == g.daily.EXTRA_GOLD and g.deploy_overview, "daily 600 gold and deployment overview")
	check(g.game.deployment_tile() == Vector2i(4, 4), "entering daily through the menu uses merged squares")
	for side in 2:
		for company in g.game.armies[side]:
			var layout: Dictionary = g.renderer.deploy_layout(g, company.kind, side, company.cell)
			var square: Vector2 = layout.area.size / Vector2(layout.size)
			check(square.is_equal_approx(Vector2(64, 64) * g._deploy_scale()), "daily rendered footprint is made of square deployment tiles")
	var original_armies = g.game.armies.duplicate(true)
	var balance = g.game.gold.duplicate()
	await button("start")
	check(g.dialog == "reserve", "daily no-recruit reminder")
	if g.dialog == "reserve":
		_audit("reserve")
		await button("close")
		check(g.game.phase == "deploy" and g.game.gold == balance and g.game.armies == original_armies, "keep draft on cancel")
		await button("start")
		await button("commit_draft")
	check(g.game.phase == "battle" and g.paused, "start paused")
	_audit("daily_battle")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	for key in ["book", "toggle_flags", "mini_map"]:
		check(g.buttons.has(key) and g.buttons[key] == draft_tools[key], "daily battle tool shares draft position " + key)
	await button("toggle_flags")
	var id: int = g.game.armies[0][0].id
	await drag_unit(id, g.project(Vector2(610, 325) + g.game.arena_offset))
	check(g.game.cp[0] == 4 and g.game.order_log.size() == 1, "order recorded")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("undo")
	check(g.game.cp[0] == 5 and g.game.order_log.is_empty(), "undo removed from playback")
	await drag_unit(id, g.project(Vector2(580, 330) + g.game.arena_offset))
	await button("speed")
	await button("speed")
	await button("pause")
	var bridge := BridgeMock.new()
	g.ranks.sync.daily = DailyBoardFixture.new(g.daily)
	g.ranks.sync.bridge = bridge
	g.ranks.sync.state = "ready"
	g.ranks.sync.available = ["daily"]
	await _advance()
	g.ranks.sync.daily = g.daily
	g.ranks.sync.bridge = null
	g.ranks.sync.state = "platform"
	g.ranks.sync.available = []
	_audit("daily_result")
	check(g.daily.attempts == 1 and g.archive.size() == 1, "recorded once")
	check(bridge.sent.size() == 1 and int(bridge.sent[0].get("daily", 0)) == g.daily.best, "daily settlement submits best score")
	var result = g.game
	var score = g.daily.score
	var breakdown := [g.daily.enemy_points, g.daily.survivor_points, g.daily.result_percent]
	check(score == roundi((breakdown[0] + breakdown[1]) * breakdown[2] / 100.0), "result score matches displayed breakdown")
	await button("review_round")
	check(g.flow.replaying and g.game != result, "review starts another simulation")
	check(g.game.features != null and g.game.features.map_index == g.daily.FACTION_MAP and g.game.arena_offset == daily_offset and g.landscape.oak_trial.faction == g.Pixels.NAMES[g.game.factions[0]], "daily replay uses the same faction map and position")
	check(g.game.cp[0] == 4, "only retained order replayed")
	_audit("review")
	await button("menu")
	check(g.flow.replaying and g.dialog == "replay_menu", "menu does not exit replay")
	_audit("review_menu")
	g._process(0.2)
	check(g.game.tick == 0, "replay stops under menu")
	await button("close")
	if g.buttons.has("tools_unfold"): await button("tools_unfold")
	await button("toggle_flags")
	await button("tools_fold")
	await button("pause")
	await button("speed")
	await button("speed")
	await button("replay_jump")
	var target_tick: int = g.flow.seek_tick
	for frame in g.game.LIMIT:
		if g.flow.seek_tick == 0: break
		g._process(0.2)
	g._process(0.2)
	await RenderingServer.frame_post_draw
	check(g.game.tick == target_tick and g.paused and g.speed == 4, "paused seek stops on requested frame at retained speed")
	check(g.flags_visible and g.battle_tools_folded, "seek retains battle tools")
	await button("pause")
	await _advance()
	_audit("replay_result")
	check(g.archive.error.is_empty() and g.archive.size() == 1, "playback validated, no duplicate")
	await button("replay_exit")
	check(g.game == result and g.flow.daily_active and g.daily.score == score, "return to original score")
	check([g.daily.enemy_points, g.daily.survivor_points, g.daily.result_percent] == breakdown, "return to original score breakdown")
	_audit("restored_result")
	await button("daily_board")
	_audit("daily_board_result")
	check(g.dialog == "ranks" and g.ranks.tab == 4, "daily board from result")
	await button("rank_back")
	check(g.dialog == "" and g.flow.daily_active and g.game == result, "result board returns to original score")
	await button("daily_retry")
	check(g.game.phase == "deploy" and g.game.armies == original_armies, "retry same puzzle")
	check(g.game.features != null and g.game.features.map_index == g.daily.FACTION_MAP and g.game.arena_offset == daily_offset and g.landscape.oak_trial.faction == g.Pixels.NAMES[g.game.factions[0]], "daily retry retains the same faction map and position")
	await button("menu")
	await button("quit_campaign")
	await button("confirm_home")
	check(not g.flow.daily_active and g.buttons.has("history"), "exit to home")
	await button("history")
	_audit("history")
	check(g.buttons.has("history_import") and g.buttons.has("history_share_0"), "share controls")
	# Pass the code directly to avoid reading or replacing the system clipboard.
	var target: WeakRef = weakref(g)
	g.flow._receive_code(["invalid"], target)
	check(g.archive.error != "" and g.archive.size() == 1, "bad code leaves history intact")
	g.flow._receive_code([g.archive.export_code(0)], target)
	check(g.archive.transfer_status != "" and g.archive.error.is_empty() and g.archive.size() == 1, "share code round trip")
	await RenderingServer.frame_post_draw
	_audit("import")
	await button("history_play_0")
	_audit("history_review")
	check(g.flow.replaying and not g.paused, "play archived record")
	await button("pause")
	check(g.paused, "pause replay")
	await button("replay_again")
	check(g.game.tick == 0, "restart archive")
	await button("replay_jump")
	check(g.flow.replaying, "seek replay")
	await button("replay_exit")
	check(g.dialog == "history" and g.archive.size() == 1, "return to list")
	# A five-round match occupies one row on the match list and pages inside its group.
	var match_game = preload("res://src/campaign_model.gd").new(909)
	match_game.versus = true
	match_game.phase = "deploy"
	check(match_game.buy(0, 0, Vector2i(19, 6)) == "" and match_game.buy(1, 0, Vector2i(4, 6)) == "", "grouped touch match armies")
	for r in 5:
		if r > 0: check(match_game.advance(), "grouped touch advance")
		check(match_game.start(), "grouped touch round start")
		for i in match_game.LIMIT:
			if match_game.phase != "battle": break
			match_game.step()
		check(g.archive.save_round(match_game, "人机", 0) == 0, "grouped touch round saved")
	g.archive.close_group()
	g.queue_redraw()
	await RenderingServer.frame_post_draw
	_audit("history_grouped")
	check(g.archive.groups().size() == 2 and g.buttons.has("history_group_0") and g.buttons.has("history_play_5") and not g.buttons.has("history_play_0"), "five-round match collapses to one row")
	await button("history_group_0")
	_audit("history_group_rounds")
	check(g.archive.open_group == 0 and g.buttons.has("history_play_0") and g.buttons.has("history_play_3") and not g.buttons.has("history_play_4"), "group opens newest four rounds")
	await button("history_next")
	check(g.buttons.has("history_play_4") and not g.buttons.has("history_play_0"), "group round page two")
	await button("history_play_4")
	check(g.flow.replaying and g.game.round_no == 1, "play oldest round from group page two")
	await button("replay_exit")
	check(g.dialog == "history" and g.archive.open_group == 0, "exit replay returns to same group")
	await button("history_back")
	check(g.dialog == "history" and g.archive.open_group == -1 and g.buttons.has("history_group_0"), "back from group to match list")
	await button("history_back")
	check(g.buttons.has("home_daily_play"), "home still usable")
	g.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("Daily and replay touch ", root.size, " failures ", failures)
	quit(int(failures > 0))
