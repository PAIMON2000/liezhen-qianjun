extends RefCounted

const AT = preload("res://src/ui_a_theme.gd")

# The replay owns its own simulation. Keep the live result or menu intact until
# the viewer exits, including an unresolved city battle or the daily result.
var daily_active := false
var replaying := false
var keeping_view := false
var seek_tick := 0
var replay_index := -1
var result_index := -1
var unlocked := ""
var _saved_sim := 0
var _resume := {}
var _daily_origin := []
var _verified := false
var _receive_web
var last_round_stats: Array = []
var _last_stats_round := 0
var _last_stats_model := 0
var _last_stats_duel := 0


func has_previous_stats(g) -> bool:
	if g.game.phase != "deploy" or last_round_stats.is_empty() or _last_stats_round != g.game.round_no - 1: return false
	if g.duel: return _last_stats_duel == g.duel.get_instance_id()
	return _last_stats_duel == 0 and _last_stats_model == g.game.get_instance_id()

func _change_game(g, model) -> void:
	g.game = model
	g.room.active = false
	g.dialog = ""
	g.selected_kind = model.recruits(0)[0]
	g.pixels.matchup(model.factions[0], model.factions[1])
	g._clear_selection()
	g.undo_orders.clear()
	g._cancel_gesture()
	g._fit(g._initial_zoom() if model.phase == "battle" else 1.0, model.phase == "battle")
	g._layout()
	g.speed = 1
	g.debt = 0.0
	g.paused = not replaying
	g.effects.reset()

func play_daily(g) -> void:
	if not daily_active:
		_daily_origin = g.pixels.factions.duplicate()
	daily_active = true
	_change_game(g, g.daily.create_game())
	g.options.begin_draft(g.game)
	g.deploy_overview = true

func leave_daily(g) -> void:
	daily_active = false
	g.pixels.matchup(_daily_origin[0], _daily_origin[1])
	g.home.mode = ""
	g._command("restart_final")

func finish(g) -> void:
	if g.in_result_hold():
		return
	var model = g.game
	if model.phase != "result" or not model.sim or _saved_sim == model.sim.get_instance_id():
		return
	if replaying:
		if not _verified:
			_verified = true
			g.archive.verify(model)
		return
	if g.duel and not g.duel.verified:
		return
	_saved_sim = model.sim.get_instance_id()
	if g.options.standard_ai(g) or g.duel:
		last_round_stats = model.sim.company_stats()
		_last_stats_round = model.round_no
		_last_stats_model = model.get_instance_id()
		_last_stats_duel = g.duel.get_instance_id() if g.duel else 0
	var seat = g._my_side()
	if g.metrics.bridge:
		var channel = g.metrics.play_mode(g)
		g.metrics.record("settled", channel, model.round_no)
		if daily_active or model.match_over:
			var winner = model.outcome if daily_active else model.match_winner
			var result = "draw" if winner < 0 else ("win" if winner == seat else "loss")
			g.metrics.record(result, channel, model.round_no)
	var mode = "联机" if g.duel else ("战役" if g.world else ("每日" if daily_active else "人机"))
	result_index = g.archive.save_round(model, mode, seat)
	unlocked = ""
	if daily_active:
		g.daily.finish(model)
		g.ranks.sync.daily_changed()
		unlocked = g.honors.record_match(model.factions[0], 0, model.outcome, "daily", g.daily.day_key)
	elif model.match_over and not g.world and (not g.duel or g.home.mode == "lan"):
		var id = "%s-%d-%d" % [mode, Time.get_unix_time_from_system(), model.sim.seed_value]
		unlocked = g.honors.record_match(model.factions[seat], seat, model.match_winner, "lan" if g.duel else "ai", id)

func _play(g, index: int, moment: bool) -> void:
	var model = g.archive.replay(index)
	if not model:
		g.queue_redraw()
		return
	keeping_view = replaying and moment
	var was_paused: bool = g.paused
	var rate: int = g.speed
	var zoom: float = g.zoom
	var pan: Vector2 = g.camera_pan
	if not replaying:
		_resume = {"game": g.game, "world": g.world, "dialog": g.dialog, "room": g.room.active,
			"factions": g.pixels.factions.duplicate(), "daily": daily_active, "speed": g.speed,
			"flags": g.flags_visible, "folded": g.battle_tools_folded,
			"effects": g.effects, "kind": g.selected_kind, "zoom": g.zoom, "pan": g.camera_pan,
			"deploy_zoom": g.deploy_zoom, "deploy_center": g.deploy_center}
		g.effects = preload("res://src/battle_feedback.gd").new()
	g.world = null
	daily_active = false
	replaying = true
	_verified = false
	replay_index = index
	seek_tick = 0
	if moment:
		var peak = _resume.effects.peak_tick if _resume.dialog != "history" else 0
		seek_tick = maxi(0, peak - 2 * model.HZ) if peak > 0 else g.archive.jump_tick(index)
	_change_game(g, model)
	if keeping_view:
		g.paused = was_paused
		g.speed = rate
		g.zoom = zoom
		g.camera_pan = pan
		g._layout()

func close_replay(g) -> void:
	replaying = false
	keeping_view = false
	seek_tick = 0
	g.game = _resume.game
	g.world = _resume.world
	g.room.active = _resume.room
	g.dialog = _resume.dialog
	g.pixels.matchup(_resume.factions[0], _resume.factions[1])
	daily_active = _resume.daily
	g.effects = _resume.effects
	g.speed = _resume.speed
	g.flags_visible = _resume.flags
	g.battle_tools_folded = _resume.folded
	g.selected_kind = _resume.kind
	g.zoom = _resume.zoom
	g.camera_pan = _resume.pan
	g.deploy_zoom = _resume.deploy_zoom
	g.deploy_center = _resume.deploy_center
	g.paused = true
	g._clear_selection()
	g._cancel_gesture()
	g._layout()
	_resume.clear()

# Never read the clipboard in the background. On the web a real paste field
# also works on mobile browsers that disallow programmatic clipboard access.
func _receive_code(args: Array, target: WeakRef) -> void:
	var g = target.get_ref()
	if g and g.dialog == "history" and args.size() == 1 and args[0] is String:
		if g.archive.import_code(args[0].strip_edges()):
			g.archive.transfer_status = "已载入回放，点选首行播放"
		g.queue_redraw()

func _transfer(g, index: int = -1) -> void:
	var code = "" if index < 0 else g.archive.export_code(index)
	g.archive.transfer_status = ""
	if index >= 0 and code.is_empty(): return
	g.archive.error = ""
	if OS.has_feature("web"):
		var bridge = JavaScriptBridge.get_interface("LzqjReplay")
		if not bridge:
			g.archive.error = "当前页面不支持传递回放码"
			return
		if not _receive_web:
			_receive_web = JavaScriptBridge.create_callback(_receive_code.bind(weakref(g)))
		bridge.open(code, _receive_web)
	elif not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		g.archive.error = "当前设备不支持剪贴板"
	elif index < 0:
		_receive_code([DisplayServer.clipboard_get()], weakref(g))
	else:
		DisplayServer.clipboard_set(code)
		g.archive.transfer_status = "回放码已复制，可分享给同版本的玩家"

func handle(g, key: String) -> bool:
	if replaying:
		match key:
			"menu": g.dialog = "replay_menu"
			"policies":
				if g.policies.can_view(g): g.dialog = "policies"
			"close": g.dialog = ""
			"replay_exit": close_replay(g)
			"replay_again": _play(g, replay_index, false)
			"replay_jump": _play(g, replay_index, true)
			"pause", "speed", "zoom_fit", "tools_fold", "tools_unfold": return false
		g._cancel_gesture()
		g.queue_redraw()
		return true
	if g.dialog == "honors":
		if not g.honors.handle(key): g.dialog = ""
	elif g.dialog == "daily":
		if key == "daily_play": play_daily(g)
		elif key == "daily_back": g.dialog = ""
		elif key == "daily_board":
			g.dialog = "ranks"
			g.ranks.open(g.pixels.factions[0], 4, "daily")
	elif g.dialog == "history":
		if key == "history_back":
			if g.archive.open_group >= 0: g.archive.close_group()
			else: g.dialog = ""
		elif key == "history_import": _transfer(g)
		elif key.begins_with("history_share_"): _transfer(g, key.trim_prefix("history_share_").to_int())
		elif key == "history_prev": g.archive.page_by(-1)
		elif key == "history_next": g.archive.page_by(1)
		elif key.begins_with("history_group_"):
			g.archive.open_group_at(key.trim_prefix("history_group_").to_int())
		elif key.begins_with("history_play_"):
			_play(g, key.trim_prefix("history_play_").to_int(), false)
	elif key in ["daily", "history", "honors"] and g.room.active and g.home.mode == "" and not g.world:
		g.dialog = key
		if key == "history":
			g.archive.close_group()
			g.archive.page_by(0)
		elif key == "daily": g.daily.refresh()
		elif key == "honors": g.honors.open(g.pixels.factions[0])
	elif key == "review_round" and g.game.phase == "result" and not g.duel and result_index >= 0:
		_play(g, result_index, true)
	elif daily_active and key == "daily_board" and g.game.phase == "result":
		g.dialog = "ranks"
		g.ranks.open(g.pixels.factions[0], 4)
	elif daily_active and key in ["confirm_home", "daily_exit"]:
		g.metrics.record("daily_exit", "daily")
		leave_daily(g)
	elif daily_active and key in ["restart_final", "daily_retry"]:
		g.metrics.record("daily_retry", "daily")
		play_daily(g)
	else:
		return false
	g._cancel_gesture()
	return true

func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)


func replay_bar(g) -> void:
	if g.renderer.has_method("replay_deck") and g.renderer.replay_deck(g):
		g.renderer.playback(g,seek_tick>0)
		return
	var y = g.h - 68
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	AT.Art.surface(g, g.UI.skin(g), Rect2(bounds.position.x, y, bounds.size.x, 68), "panel")
	_a_button(g, "replay_exit", Rect2(bounds.position.x + 6, y+10, 76, 48), "退出回放", false, true, 14)
	var x := bounds.end.x - 328
	var status = "正在定位关键时刻" if seek_tick > 0 else "战斗回放  ·  %.1f 秒" % (float(g.game.tick) / g.game.HZ)
	g._text(bounds.position.x + 86, y+28, 100, status, 15, AT.TITLE)
	g._text(bounds.position.x + 86, y+49, 100, g.effects.latest if g.effects.latest else "拖动平移  ·  双指缩放", 13, AT.MUTED)
	_a_button(g, "zoom_fit", Rect2(x, y+10, 54, 48), "近景" if g._overview_centered() else "全景", false, true, 15, false, true)
	_a_button(g, "replay_again", Rect2(x+60, y+10, 60, 48), "重播")
	_a_button(g, "replay_jump", Rect2(x+126, y+10, 66, 48), "关键帧")
	_a_button(g, "speed", Rect2(x+198, y+10, 48, 48), "%d×" % g.speed)
	_a_button(g, "pause", Rect2(x+252, y+10, 68, 48), "继续" if g.paused else "暂停", true)

func replay_end(g) -> void:
	var x = g.w / 2 - 204
	var y = g.h / 2 - 103
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.55))
	AT.chamfer(g, Rect2(x - 20, y - 26, 448, 236), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tc(g, g.w / 2, y + 44, "回放结束", 23, AT.TITLE, true)
	var result = g.game.outcome
	var title = "平局" if result < 0 else ("我方胜利" if result == g._my_side() else "敌方胜利")
	AT.tc(g, g.w / 2, y + 82, g.archive.error if g.archive.error else title, 17, g.RED if g.archive.error else AT.GOOD)
	g._text(x+12, y+112, 384, g.effects.power_text(g), 15)
	_a_button(g, "replay_again", Rect2(x+14, y+137, 185, 50), "重新播放")
	_a_button(g, "replay_exit", Rect2(x+209, y+137, 185, 50), "返回", true)

func result_details(g, x: float, y: float) -> void:
	var left = x - 20
	var moment = g.effects.peak_text
	if g.game.sim.result == g.game.sim.STALEMATE:
		moment = "双方长期无法接战，按剩余战力结算"
		if g.world and g.game.outcome < 0: moment = "长期未接战 · 双方休战"
	elif g.world and g.game.sim.result.begins_with("兵力悬殊"):
		moment = "兵力比超过 30:1 且 30 秒未逆转，优势方获胜"
	if moment == "": moment = "战斗时长  %.1f 秒" % (float(g.game.tick) / g.game.HZ)
	g._text(left + 8, y-17, 424, moment, 14, g.GOLD)
	g.draw_rect(Rect2(left+16, y-3, 408, 1), g.LINE)
	var detail = g.effects.power_text(g)
	if g.duel:
		g._text(left + 6, y+248, 306, detail, 14, g.DIM)
		var status = "战果已核对" if g.duel.verified else "正在核对战果"
		g._text(left + 6, y+270, 306, status, 13, g.GREEN if g.duel.verified else g.GOLD)
		g.online_panel.button(g, Rect2(left + 320, y + 229, 104, 44))
	else:
		g._text(left + 6, y+249, 294, detail, 15)
		var tip = "各队按存活比例折算兵价"
		if unlocked: tip = "新成就  ·  " + unlocked
		elif not g.archive.storage_ok(): tip = "回放未能保存到本机"
		g._text(left + 6, y+271, 294, tip, 13, g.GREEN if unlocked else g.DIM)
		_a_button(g, "review_round", Rect2(left+302, y+229, 123, 43), "精彩回放", false, result_index >= 0)
