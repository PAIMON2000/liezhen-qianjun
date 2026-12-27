extends RefCounted

const RealmLesson = preload("res://src/realm_lesson.gd")
const LocalRecord = preload("res://src/local_record.gd")
var _realm_progress: LocalRecord
var _realm_lesson_pending := false

func setup_realm_lesson(path: String = "user://lzqj_realm_lesson_v1.json") -> void:
	_realm_progress = LocalRecord.new(path)
	_realm_lesson_pending = _realm_progress.read_data().get("status", "") != "completed"

func _complete_realm_lesson() -> bool:
	# A storage failure must not block this session's campaign.
	_realm_lesson_pending = false
	return _realm_progress.write_data({"status": "completed"})

func _open_realm(g) -> void:
	if _realm_lesson_pending:
		g.world = RealmLesson.new(g)
	else:
		# Defer all campaign slot reads until the practice is over.
		g.world = preload("res://src/realm_view.gd").new()
		g.world.effect_requested.connect(g.sound.play_effect)
		g.world.r.conquered.connect(g._record_conquest.bind(g.career.profile), CONNECT_ONE_SHOT)
	g._cancel_gesture()

func advance_round(g) -> void:
	var previous_gold: int = g.game.gold[0]
	if not g.game.advance(): return
	g.policies.reset()
	g.sound.play_effect("coin")
	g.options.begin_draft(g.game)
	g._clear_selection()
	g._new_round_cue()
	g.show_income(previous_gold)
	if g.options.needs_recruit_tip(g.game):
		g._notify(g.options.draft_tip(g.game, g.options.direct_recruit(g)))
	g._fit()

func handle(g, key: String):
	if g.in_result_hold(): return
	if g.world is RealmLesson:
		if key == "realm_lesson_continue" and not _realm_lesson_pending and g.world.finished():
			_open_realm(g)
		elif key.begins_with("realm_"):
			var lesson = g.world
			lesson.command(g, key)
			if _realm_lesson_pending and lesson.step == RealmLesson.Step.DONE:
				lesson.progress_saved = _complete_realm_lesson()
		g.queue_redraw()
		return
	if g.home and g.home.a_menu and g.home.a_menu.handle_key(g, key): return
	if g.battle_resume and g.battle_resume.handle(g, key): return
	if g.duel:
		if g.online_panel.handle(g, key): return
		if g.online_panel.blocks(g):
			if key == "leave": g._exit_online()
			return
	if g.tutorial.uses_overlay() or (g.tutorial.lesson and (key in ["lesson_exit", "lesson_retry"] or key.begins_with("lesson_coach"))):
		g.tutorial.handle(g, key)
		return
	if g.tutorial.lesson and key in ["menu", "pause", "speed", "book", "mini_map", "toggle_flags", "toggle_marks", "tools_fold", "tools_unfold"]:
		return
	if g.dialog == "support":
		if key == "support_watch":
			g.support.watch()
		elif key == "support_close" and g.support.try_close():
			g.dialog = ""
		g._cancel_gesture()
		return
	if g.home.privacy_doc:
		if key == "privacy_doc_close":
			g.home.privacy_doc = false
			g._cancel_gesture()
		return
	if g.home.licenses_doc:
		if key == "licenses_doc_close":
			g.home.licenses_doc = false
			g._cancel_gesture()
		return
	if g.home.choosing_network or key == "network_select":
		g.home.choosing_network = key == "network_select"
		if key in ["network_select", "network_back"]:
			g._cancel_gesture()
			g.queue_redraw()
			return
	if key == "home_privacy":
		g.home.open_privacy()
		g._cancel_gesture()
		return
	if g.settings_open or key == "settings":
		if key == "lesson_replay" and g._can_replay_lesson():
			g.settings_open = false
			g.tutorial.begin(g)
			return
		if key in ["sound", "music", "effects"]: g.sound.toggle(key)
		elif key == "cinematic": g.sound.toggle_camera()
		elif key == "settings":
			g.settings_open = true
			g.settings_tab = ""
			g.wipe_message = ""
		elif key == "settings_close":
			if g.settings_tab in ["data", "account"]:
				g.settings_tab = "data" if g.settings_tab == "account" else ""
			else:
				g.settings_open = false
				g.settings_tab = ""
		elif key == "settings_privacy": g.home.open_privacy()
		elif key == "settings_licenses": g.home.open_licenses()
		elif key == "settings_data":
			g.settings_tab = "data"
			g.wipe_armed = false
			g.wipe_cloud_armed = false
			g.wipe_message = ""
			g.wipe_cloud_state = ""
		elif g.settings_tab in ["data", "account"]:
			if g.settings_tab == "account":
				if key in ["account_close", "data_back"]:
					g.settings_tab = "data"
				elif key in ["account_policy", "data_privacy"]:
					g.settings_tab = "data"
					g.home.open_privacy()
			elif key == "data_back":
				g.settings_tab = ""
				g.wipe_cloud_armed = false
			elif key == "data_privacy":
				g.home.open_privacy()
			elif key == "data_local":
				g._wipe_local()
			elif key == "data_account":
				g.settings_tab = "account"
				g.wipe_armed = false
				g.wipe_cloud_armed = false
			elif key == "data_cloud":
				if g.ranks.sync.cloud_state == "paused":
					g._resume_cloud()
				else:
					g._wipe_cloud()
		g._cancel_gesture()
		return
	if g.home.notice_open:
		if g.home.privacy_doc and key == "privacy_doc_close":
			g.home.privacy_doc = false
		elif key == "privacy_view":
			g.home.open_privacy()
		elif key == "privacy_agree":
			g.home.agree_privacy()
			if g.home.privacy_seen:
				g._init_persistent_state()
			if not g.home.notice_open and g.tutorial.pending:
				g.tutorial.begin(g)
		elif key == "privacy_decline":
			g.home.declined = true
		elif key == "privacy_back":
			g.home.declined = false
			g.home.exit_hint = false
		elif key == "privacy_exit":
			if OS.has_feature("web"):
				g.home.exit_hint = true
			else:
				g.get_tree().quit()
		elif key == "notice_confirm" and g.home.privacy_seen and not g.home.declined:
			g.home.acknowledge()
			if g.tutorial.pending: g.tutorial.begin(g)
			g.buttons.clear()
			g.queue_redraw()
		g._cancel_gesture()
		return
	if g.flow.handle(g, key): return
	if key == "policies": g.policies.expanded = -1
	if g.dialog == "policies":
		if key.begins_with("policy_more_"):
			g.policies.expanded = key.get_slice("_",2).to_int()
			g._cancel_gesture()
			return
		if g.policies.expanded >= 0 and key in ["close","policy_collapse"]:
			g.policies.expanded = -1
			g._cancel_gesture()
			return
	if key == "toggle_flags" and g.renderer.deployment_tools(g) and g.dialog == "" and not g.settings_open and not g._dragging_card():
		g.deploy_flags_visible = not g.deploy_flags_visible
		g.queue_redraw()
		return
	if key == "toggle_marks":
		var draft: bool = g.renderer.deployment_tools(g)
		if g.renderer.ribbon.available(g) and (draft or not g.battle_tools_folded) and not g.renderer.dragging_order(g) and not g._dragging_card():
			g.damage_marks_visible = not g.damage_marks_visible
			g.queue_redraw()
		return
	if key == "policies" and g.renderer.deployment_tools(g) and g.dialog == "" and not g.policies.can_view(g):
		g._deny("本场布阵暂无国策可查看")
		return
	if key in ["tools_fold", "tools_unfold"]:
		if g.game.phase == "battle" and g.dialog == "" and not g.settings_open and not g.tutorial.uses_overlay():
			g.battle_tools_folded = key == "tools_fold"
			g.queue_redraw()
		return
	if g.policies.pending(g) and g.dialog == "" and key not in ["menu", "leave", "restart_final"]:
		return
	# Preview the current matchup without activating opening income or policy effects.
	if g.room.active and g.home.mode == "ai" and g.game.phase == "opening" and not g.duel:
		if key == "policies" or (g.dialog == "policies" and key == "close"):
			g.dialog = "policies" if key == "policies" else ""
			g._cancel_gesture()
			return
	if g.policies.action(g, key): return
	if g.policies.editing and key == "start":
		g.policies.action(g,"site_done")
		return
	if key == "support" and g.support and g.dialog == "" and g.room.active and g.home.mode == "" and not g.world and g.game.phase == "opening":
		g.dialog = "support"
		g.support.open(g.archive.has_played_round())
		g._cancel_gesture()
		return
	if g.dialog == "reserve":
		if key == "close":
			g.dialog = ""
			if g.options.standard_ai(g):
				var example: int = g.options.affordable_example(g.game,g._my_side())
				if example >= 0:
					g._notify("可招%s · %s" % [g.game.unit(example).name, g.options.recruit_action(g)])
			g._cancel_gesture()
			return
		if key != "commit_draft": return
		g.dialog = ""
		key = "start"
	elif key == "start" and (not g.world or not g.game.editing) and g.preview == g.NO_CELL and (not g.duel or not g.duel.locked) and g.options.warning(g.game, g._my_side()) != "":
		g.dialog = "reserve"
		g.sound.play_effect("alert")
		g._cancel_gesture()
		return
	if g.dialog == "ranks":
		if not g.ranks.handle(key):
			if key == "rank_daily_go":
				g.dialog = "daily"
				g.daily.refresh()
			else:
				g.dialog = g.ranks.return_dialog
		g._cancel_gesture()
		return
	if key == "ranks" and g.room.active and g.home.mode == "" and not g.world and g.game.phase == "opening":
		g.dialog = "ranks"
		g.ranks.open(g.pixels.factions[0])
		g._cancel_gesture()
		return
	if key in ["mode_pve", "mode_remote"]:
		g.ranks.sync.connect_host()
	if key == "mode_pve":
		g.before_world = g.pixels.factions.duplicate()
		_open_realm(g)
		return
	if key.begins_with("realm_") and g._on_map():
		g.world.command(g,key)
		g.queue_redraw()
		return
	if g.world and not g._on_map():
		if g.game.editing:
			if key == "edit_cancel":
				g._finish_edit(false)
				return
			if key == "edit_disband" or (key == "start" and g.preview == g.NO_CELL):
				if key == "start" and g.game.armies[0].is_empty():
					if g.world.r.army[g.game.city]: g.dialog = "disband"
					g.queue_redraw()
				else: g._finish_edit(true)
				return
		if key in ["settle","next","forfeit"]:
			g._settle(1 if key == "forfeit" else g.game.outcome, key == "forfeit")
			return
	g.notice_time = 0
	if g.connecting: return
	if key == "deploy_side":
		g.deploy_overview = false
		g.deploy_shift = 1.0 if g.deploy_shift < 0.5 else 0.0
		g.deploy_center = g._deploy_home_center().lerp(g._deploy_enemy_center(), g.deploy_shift)
		g.queue_redraw()
		return
	if key == "deploy_view":
		g.deploy_shift = 0.0
		g.deploy_overview = not g.deploy_overview
		if g.deploy_overview:
			g.deploy_center = g.game.deploy_bounds.get_center()
			g.deploy_zoom = g.camera.overview_deploy_zoom(g)
		else:
			g.deploy_center = g.game.board.get_center()
			g.deploy_zoom = g.camera.default_deploy_zoom(g)
		g.queue_redraw()
		return
	if g.battle_stats_open and key in ["battle_stats_close", "stats_side_0", "stats_side_1", "stats_prev", "stats_next", "stats_damage", "stats_taken"]:
		if key == "battle_stats_close":
			g.battle_stats_open = false
		elif key in ["stats_side_0", "stats_side_1"]:
			var tab_side := 0 if key == "stats_side_0" else 1
			if g.battle_stats_side != tab_side:
				g.battle_stats_side = tab_side
				g.battle_stats_page = 0
		elif key == "stats_prev":
			g.battle_stats_page = maxi(0, g.battle_stats_page - 1)
		elif key == "stats_next":
			g.battle_stats_page += 1
		elif key in ["stats_damage", "stats_taken"]:
			g.battle_stats_metric = "dealt" if key == "stats_damage" else "taken"
			g.battle_stats_page = 0
		g._cancel_gesture()
		g.queue_redraw()
		return
	if key == "battle_stats" and g.dialog == "" and g.renderer.battle_stats_available(g) and not g.settings_open and not g._dragging_card() and not g.renderer.dragging_order(g):
		g.battle_stats_open = not g.battle_stats_open
		if g.battle_stats_open:
			g.battle_stats_side = 0
			g.battle_stats_page = 0
			g.battle_stats_metric = "dealt"
		g._cancel_gesture()
		g.queue_redraw()
		return
	if g.dialog == "book" and key != "leave" and key != "restart_final":
		if key == "book_close" and g.book.choosing: g.book.handle("book_factions")
		elif key == "book_close": g.dialog = ""
		else: g.book.handle(key)
		g.queue_redraw()
		return
	if key == "book":
		g._open_book()
		return
	if g.room.active and not g.duel and g.game.phase == "opening":
		if key == "lesson" and g.home.mode == "" and not g.world:
			g.tutorial.begin(g)
			return
		if key == "home" or key in ["mode_lan","mode_remote","mode_ai"]:
			if key == "mode_ai":
				g.options.configure_ai(g.game, g.options.quick, g.options.difficulty)
			elif key in ["mode_lan", "mode_remote"]:
				# A previous AI draft must not carry its length or budget into the lobby.
				var lobby = g.Model.new(-1, true)
				lobby.factions = g.pixels.factions.duplicate()
				lobby.features = g.game.features
				g.game = lobby
			if key == "mode_ai" and not g._entered_ai:
				g._entered_ai = true
				g.pixels.matchup(g.Pixels.GAUL, g.Pixels.VICTORIA)
				g.game.factions = g.pixels.factions.duplicate()
				g.selected_kind = g.game.recruits(0)[0]
			g.home.mode = "" if key == "home" else key.trim_prefix("mode_")
			g.home.launch_note = ""
			g.room.picker = ""
			g._cancel_gesture()
			return
		if g.home.mode == "": return
		if g.home.mode != "ai":
			if key == "launch_lan" and g.home.mode == "lan" and g.home.can_launch():
				var error = OS.shell_open(g.home.launcher())
				g.home.launch_note = "请用两台手机扫描房主分享的二维码" if error == OK else "请先启动「双机试玩」再扫码"
			elif key in ["create","join","code","match"] and g.home.available(g):
				g.metrics.record("request_" + key, g.home.mode)
				g.connecting = true
				g.saved_factions = g.pixels.factions.duplicate()
				g.link.open(g.home.mode,key,g.saved_factions[0],g.Pixels.NAMES[g.saved_factions[0]],g.room_tag_callback)
			elif key == "faction_0" or key == "room_close" or key.begins_with("country_"):
				g.room.handle(key,g.pixels)
				g.game.factions = g.pixels.factions.duplicate()
				g.selected_kind = g.game.recruits(0)[0]
			g.queue_redraw()
			return
	if g.duel:
		if key in ["leave","leave_end","back_room"]:
			g._exit_online()
			return
		if g.duel.failed != "" or key in ["pause","undo","speed","restart","restart_final"]: return
		if key == "ready":
			if g.duel.clock: g.duel.clock.prepare(g.link)
			return
		if key == "start":
			if g.preview == g.NO_CELL and g.duel.lock_in(g.game):
				g._clear_selection()
				g.sound.play_effect("confirm")
				g.link.send(g.duel.packet("lock"))
				g.queue_redraw()
			return
	if key in ["classic", "quick"] and g.game.phase == "opening" and g.room.active and g.home.mode == "ai" and not g.duel:
		g.options.choose(g, key == "quick")
		g._cancel_gesture()
		return
	if key in ["difficulty", "difficulty_prev", "difficulty_next"] or key.begins_with("difficulty_pick_"):
		if g.game.phase != "opening" or not g.room.active or g.home.mode != "ai" or g.duel:
			return
		if key == "difficulty":
			g.room.handle(key, g.pixels)
		else:
			var level: int = g.options.difficulty
			if key == "difficulty_prev":
				level = posmod(level - 2, g.options.BotBrain.MAX_LEVEL) + 1
			elif key == "difficulty_next":
				level = posmod(level, g.options.BotBrain.MAX_LEVEL) + 1
			else:
				level = key.trim_prefix("difficulty_pick_").to_int()
			g.options.choose_difficulty(g, level)
			g.room.picker = ""
		g._cancel_gesture()
		g.queue_redraw()
		return
	if key == "reselect_army":
		if g.options.standard_ai(g) and g.dialog == "" and g.preview == g.NO_CELL and g.options.reselect(g.game):
			g._clear_selection()
			g._cancel_gesture()
			g._layout()
		return
	if key == "direct_army":
		if g.room.active and g.home.mode == "ai" and g.options.standard_ai(g) and g.game.phase == "opening" and g.room.picker.is_empty() and g.dialog == "":
			g._command("room_continue")
			if not g.room.active and not g.game.openings(0).is_empty() and g.game.gold[0] >= g.game.ai_opening_cost(0):
				g._command("opening_0")
		return
	if g.game.phase == "opening" and (g.room.active or key == "back_room"):
		if key == "back_room":
			g.room.active = true
			# An opening preview may already include the Nile's first payment.
			# Returning to the faction picker must discard that preview.
			var fresh = g.Model.new(-1, true)
			g.options.configure_ai(fresh, g.options.quick, g.options.difficulty)
			fresh.factions = g.pixels.factions.duplicate()
			fresh.features = g.game.features
			g.game = fresh
		else:
			g.room.handle(key,g.pixels)
			g.game.factions = g.pixels.factions.duplicate()
			g.selected_kind = g.game.recruits(0)[0]
			if not g.room.active and not g.world and not g.flow.daily_active:
				g.options.configure_ai(g.game, g.options.quick, g.options.difficulty)
				g.game.enable_policies()
		g.queue_redraw()
		return
	if key.begins_with("opening_"):
		var me: int = g._my_side()
		if not g.world and not g.flow.daily_active and not g.duel and g.game.phase == "opening":
			g.game.enable_policies()
		var index := key.get_slice("_",1).to_int()
		var chosen: bool = g.options.choose_ai_opening(g.game, index) if g.options.standard_ai(g) else g.game.choose_opening(index, me)
		if chosen:
			if g.options.standard_ai(g): g.battle_tools_folded = false
			g.policies.reset()
			g.sound.play_effect("recruit")
			g.options.begin_draft(g.game, me)
			g._clear_selection()
			g._new_round_cue()
			if g.options.standard_ai(g):
				g._notify(g.options.draft_tip(g.game, g.options.direct_recruit(g)))
			else:
				g._notify(g.MOBILIZATION_NOTICES[g.game.tiers[me]])
			g._fit()
			g._layout()
		return
	if key.begins_with("kind_"):
		var me: int = g._my_side()
		g.selected_id = -1
		g.inspected_enemy = -1
		g.notice_time = 0
		var next_kind := key.get_slice("_",1).to_int()
		if next_kind != g.selected_kind:
			g.placement_rot = 0
			g.placement_density = 0
		g.selected_kind = next_kind
		if not g.game.unlocked(me,g.selected_kind):
			g.preview = g.NO_CELL
			g._deny("%s · %s · 招募 %d 金" % [g.game.unit(g.selected_kind).name, g.game.mobilization_requirement(g.selected_kind), g.game.price(me, g.selected_kind)])
			return
		if g.preview != g.NO_CELL:
			g.preview = g.game.snap_cell(me,g.selected_kind,g.preview_point,g.placement_rot,g.placement_density)
		if g.game.gold[me] < g.game.price(me,g.selected_kind):
			g.preview = g.NO_CELL
			g._deny("%s · 招募 %d 金 · 金币不足" % [g.game.unit(g.selected_kind).name, g.game.price(me, g.selected_kind)])
	match key:
		"cancel": g._clear_selection()
		"rotate":
			if g.game.phase != "deploy" or not g.game.supports_rotation or (g.duel and g.duel.locked): return
			if g.preview != g.NO_CELL:
				g.input.rotate_preview(g)
			elif g.selected_id >= 0:
				var chosen: Dictionary = g.game.find_company(g._my_side(), g.selected_id)
				if chosen.is_empty(): return
				var before: Dictionary = g.options.capture_edit(g, "旋转")
				var error: String = g.game.rotate_company(g._my_side(), g.selected_id)
				if error == "":
					g.options.record_edit(g, before)
					g.sound.play_effect("place")
					var tiles: Vector2i = g.game.deployment_tiles(chosen.kind, chosen.get("rot", 0), chosen.get("density", 0))
					g._notify("已旋转 · 当前 %d×%d格" % [tiles.x, tiles.y])
				else:
					g._deny(error)
		"density":
			if g.game.phase != "deploy" or not g.game.supports_rotation or (g.duel and g.duel.locked): return
			if g.preview != g.NO_CELL:
				g.input.density_preview(g)
			elif g.selected_id >= 0:
				var chosen: Dictionary = g.game.find_company(g._my_side(), g.selected_id)
				if chosen.is_empty(): return
				var before: Dictionary = g.options.capture_edit(g, "切阵")
				var error: String = g.game.toggle_density(g._my_side(), g.selected_id)
				if error == "":
					g.options.record_edit(g, before)
					var density := int(chosen.get("density", 0))
					g.sound.play_effect("place")
					g._notify("%s · 间距 %d%% · 生命 %d%%" % ["疏阵" if density == 1 else "密阵", 200 if density == 1 else 100, 80 if density == 1 else 100])
				else:
					g._deny(error)
		"buy":
			if g.preview == g.NO_CELL: return
			var before: Dictionary = g.options.capture_edit(g, "招募")
			var msg = g.game.buy(g._my_side(),g.selected_kind,g.preview,g.placement_rot,g.placement_density)
			g._clear_selection()
			if msg != "": g._deny(msg)
			else:
				g.options.record_edit(g, before)
				g.metrics.action(g, "first_recruit")
				g.sound.play_effect("recruit")
		"menu","sell","restart","upgrade","quit_campaign": g.dialog = key
		"confirm_home":
			g._command("restart_final")
			g.home.mode = ""
		"confirm_upgrade":
			g.dialog = ""
			if g.game.upgrade(g._my_side()):
				g.options.clear_edits()
				g._clear_selection()
				g.sound.play_effect("upgrade")
				g._notify(g.MOBILIZATION_NOTICES[g.game.tiers[g._my_side()]])
			else:
				g.sound.play_effect("error")
		"close": g.dialog = ""
		"undo_recent": g.options.undo_edit(g)
		"confirm_sell","undo_buy":
			g.dialog = ""
			var me: int = g._my_side()
			var gold = g.game.gold[me]
			var msg = g.game.sell(me,g.selected_id)
			g._clear_selection()
			if msg != "": g._deny(msg)
			else:
				g.options.clear_edits()
				g.sound.play_effect("coin" if g.game.gold[me] > gold else "back")
		"start":
			if g.preview == g.NO_CELL and g.game.start():
				g.sound.play_effect("start")
				g.effects.reset()
				g._clear_selection()
				g.camera.begin_battle(g)
				g.paused = true
				g.debt = 0
				g.undo_orders.clear()
			else:
				g.sound.play_effect("error")
		"rematch_ai":
			if not g.options.standard_ai(g) or g.game.phase != "result" or not g.game.match_over: return
			var previous: int = g.options.previous_opening(g.game)
			var terrain = g.game.features
			g._command("restart_final")
			g.game.features = terrain
			g._command("room_continue")
			if previous >= 0: g._command("opening_%d" % previous)
			g._cancel_gesture()
		"restart_final":
			g.policies.reset()
			g.game = g.Model.new(-1, true)
			g.options.configure_ai(g.game, g.options.quick, g.options.difficulty)
			g.effects.reset()
			g.room.active = true
			g.room.picker = ""
			g.dialog = ""
			g._clear_selection()
			g.game.factions = g.pixels.factions.duplicate()
			g.selected_kind = g.game.recruits(0)[0]
			g.speed = 1
			g.paused = true
			g.undo_orders.clear()
			g._fit()
		"pause":
			g.paused = not g.paused
			g.undo_orders.clear()
		"undo":
			if g.paused and not g.undo_orders.is_empty():
				var saved = g.undo_orders.pop_back()
				g.selected_id = saved.id
				g.inspected_enemy = -1
				var c = g.game.fighter(g.selected_id).company
				c.orders.assign(saved.orders)
				c.focus = saved.focus
				g.game.sim.set_guard(c, saved.get("guard_target", -1))
				c.retreat_hold = saved.get("retreat_hold", false)
				c.regrouping = saved.get("regrouping", false)
				c.regroup_point = saved.get("regroup_point", Vector2.ZERO)
				c.regroup_ticks = saved.get("regroup_ticks", 0)
				c.regroup_ready_ticks = saved.get("regroup_ready_ticks", 0)
				c.charge_through_ticks = saved.get("charge_through_ticks", 0)
				c.charge_through_dir = saved.get("charge_through_dir", Vector2.ZERO)
				c.charge_turn_ticks = saved.get("charge_turn_ticks", 0)
				c.charge_turn_dir = saved.get("charge_turn_dir", Vector2.ZERO)
				c.charging = saved.get("charging", false)
				var run_up: Array = saved.get("run_up", [])
				for i in mini(c.men.size(), run_up.size()):
					c.men[i].run_up = run_up[i]
				if g.game.sim and g.game.sim.policy:
					g.game.sim.policy.set_manual_lock(g.game.fighter(g.selected_id).unit, int(saved.get("structure", -1)))
				g.notice_time = 0
				g.game.cp[0] = mini(g.game.cp[0] + 1, g.game.command_limit(0))
				g.game.order_log.pop_back()
		"speed": g.speed = 1 if g.speed == 4 else g.speed * 2
		"zoom_fit": g._fit(g._initial_zoom() if g._overview_centered() else g.camera.battle_min_zoom(g), g._overview_centered())
	g._layout()
