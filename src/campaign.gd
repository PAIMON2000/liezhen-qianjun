extends Node2D

const Model = preload("res://src/campaign_model.gd")
const Pixels = preload("res://src/pixel_units.gd")
const UnitBook = preload("res://src/unit_book.gd")
const UnitIcons = preload("res://src/unit_icons.gd")
const UI = preload("res://src/pixel_ui.gd")
const BG = UI.BG
const PANEL = UI.PANEL
const LINE = UI.EDGE
const WHITE = UI.LIGHT
const DIM = UI.DIM
const GOLD = UI.GOLD
const BLUE = Color("81cdff")
const RED = Color("ff9384")
const GREEN = UI.AQUA
var sound = preload("res://src/game_sound.gd").new()
var settings_open := false
# "data" shows the privacy / wipe panel inside settings.
var settings_tab := ""
var wipe_armed := false
var wipe_cloud_state := ""
var wipe_cloud_armed := false
var wipe_message := ""
var _wipe_running := false
const TIERS = ["", "Ⅰ " + Model.TIER_NAMES[1], "Ⅱ " + Model.TIER_NAMES[2], "Ⅲ " + Model.TIER_NAMES[3]]
const MOBILIZATION_NOTICES = [
	"",
	"先锋开路  ·  战鼓初响，先锋部队率先集结。",
	"大军集结  ·  军令已达，各路主力奔赴战场。",
	"精锐尽出  ·  决战之时，举国精锐悉数听命。",
]
const NO_CELL = Vector2i(-1, -1)
const TAP_SLOP = 7.0
const FULL_VIEW = Model.BOARD.size.x / Model.BATTLEFIELD.size.x
const START_ZOOM = 1.55
const START_DEPLOY_ZOOM = 1.55
const MAX_ZOOM = 3.5
const RANGE_ARC = PI * 0.55
const RESULT_HOLD_SECONDS := 1.0
const LifeLossFx = preload("res://src/life_loss_fx.gd")
const INCOME_SECONDS := 1.6

var world
var before_world = []
var game = Model.new(-1, true)
var career = preload("res://src/career.gd").new("")
var _persistent_ready := false
var options = preload("res://src/match_options.gd").new()
var policies = preload("res://src/policy_view.gd").new()
var policy_field = preload("res://src/policy_field.gd").new()
var metrics = preload("res://src/flow_metrics.gd").new()
var flow = preload("res://src/session_flow.gd").new()
var commands = preload("res://src/campaign_commands.gd").new()
const ROUND_CUE := 1.32
var round_cue := 0.0
var cue_waiting := false
var cue_model_id := 0
var cue_round := 0
const BattleDeck = preload("res://src/battle_deck.gd")
var input = preload("res://src/deck_input.gd").new()
var renderer = preload("res://src/draft_deck.gd").new()
var camera = preload("res://src/campaign_camera.gd").new()
var online = preload("res://src/campaign_online.gd").new()
var effects = preload("res://src/battle_feedback.gd").new()
var net_smooth = preload("res://src/net_interpolation.gd").new()
var honors
var daily
var archive
var battle_resume
var support
var tutorial = preload("res://src/first_battle_view.gd").new()
var pixels = Pixels.new(false)
var room = preload("res://src/war_room.gd").new()
var home = preload("res://src/main_menu.gd").new()
var _entered_ai := false
var _home_book = UnitBook.new()
var _match_book = UnitBook.new()
var book = _home_book
var ranks = preload("res://src/rankings.gd").new()
const Versus = preload("res://src/versus.gd")
var link
var connecting = false
var duel
const OnlinePanel = preload("res://src/online_panel.gd")
var online_panel = OnlinePanel.new()
var waiting_next = false
var saved_factions = []
var saved_map = 0
var room_tag_callback
var font = SystemFont.new()
var buttons = {}
var flags = {}
var flags_visible := true
var deploy_flags_visible := true
var damage_marks_visible := false
var battle_tools_folded := false
var locators = {}
var deploy_tags = {}
var selected_kind = game.recruits(0)[0]
var placement_rot := 0
var placement_density := 0
var moving_id = -1
var grab_delta := Vector2.ZERO
var selected_id = -1
var inspected_enemy = -1
var preview = NO_CELL
var preview_point: Vector2
var hover_cell = NO_CELL
var paused = true
var speed = 1
var debt = 0.0
var income_amount := 0
var income_left := 0.0
var _income_model := 0
var _income_round := 0
var result_hold_left := 0.0
var _result_hold_sim := 0
var _result_hold_done_sim := 0
var notice = ""
var notice_time = 0.0
var dialog = ""
var battle_stats_open := false
var battle_stats_side := 0
var battle_stats_page := 0
var battle_stats_metric := "dealt"
var undo_orders = []
var w: float
var h: float
var field: Rect2
var zoom = 1.0
var camera_pan = Vector2.ZERO
var deploy_overview = false
var deploy_shift = 0.0
var deploy_zoom := START_DEPLOY_ZOOM
var deploy_center := Vector2.INF

var touches = {}
var gesture = ""
var origin: Vector2
var pressed_key = ""
var pressed_unit = -1
var attack_hint = ""
var drag_point: Vector2
var moved = false

func _on_map():
	return world != null and game.phase == "opening" and (world.r.source < 0 or world.incoming or world.auto_battle != null)

func _record_conquest(faction: int, start_profile: String) -> void:
	# Restore replaces the seed in-place after opening the campaign menu.
	# Use it at victory, not the new view's temporary seed or the mutable RNG state.
	career.record_clear(faction, start_profile, str(world.r.rng.seed))

func _leave_world():
	world = null
	pixels.matchup(before_world[0],before_world[1])
	room.active = false
	home.mode = ""
	_command("restart_final")

func _encounter(town = -1):
	var r = world.r
	room.active = false
	game = preload("res://src/realm_battle.gd").new()
	var city: int = town if town >= 0 else r.dest
	var map_index: int = world.Chart.BATTLEFIELDS[r.homes[city]] if r.ember else world.Chart.battlefield(city)
	game.prepare(r,town,map_index)
	if not game.editing: options.begin_draft(game)
	_fit()
	pixels.matchup(game.factions[0],game.factions[1])
	selected_kind = game.recruits(0)[0]
	_clear_selection()
	_layout()

func _finish_edit(save: bool):
	var r = world.r
	if save:
		if not game.save_formation():
			sound.play_effect("error")
			return
		r.selected = game.city
		r.target = -1
		r.news = "已保存阵型" if r.army[game.city] else "军团已解散"
		world.save_edit()
	elif game.has_method("rollback"):
		game.rollback()
	_command("restart_final")

func _settle(outcome: int, forfeited: bool = false) -> void:
	var r = world.r
	world.settle(outcome, forfeited, game)
	world.focus(self,r.selected)
	_command("restart_final")

func _init_memory_placeholders() -> void:
	options.setup(false)
	career = preload("res://src/career.gd").new("")
	honors = preload("res://src/honors.gd").new(career, "")
	daily = preload("res://src/daily_challenge.gd").new("")
	archive = preload("res://src/battle_archive.gd").new("")
	battle_resume = preload("res://src/battle_resume.gd").new("")
	ranks.setup(career, daily)
	tutorial.setup(false, false)

func _init_persistent_state() -> void:
	if _persistent_ready:
		return
	_persistent_ready = true
	var live = is_inside_tree() and get_tree().current_scene == self
	options.setup(live)
	career = preload("res://src/career.gd").new("user://lzqj_career_v1")
	honors = preload("res://src/honors.gd").new(career, "user://lzqj_honors_v1" if live else "")
	daily = preload("res://src/daily_challenge.gd").new(preload("res://src/daily_challenge.gd").SCORE_PATH if live else "")
	archive = preload("res://src/battle_archive.gd").new("user://lzqj_history_v1.json" if live else "")
	battle_resume = preload("res://src/battle_resume.gd").new("user://lzqj_battle_resume_v1.json" if live else "")
	ranks.setup(career, daily)
	const SupportPanel = preload("res://src/support_panel.gd")
	if SupportPanel.ENABLED:
		support = SupportPanel.new("user://lzqj_support_v1.json" if live else "", archive.has_played_round())
		support.changed.connect(queue_redraw)
	tutorial.setup(live, archive.has_played_round())
	if live:
		commands.setup_realm_lesson()
		home.rotate_showcase()
		metrics.start(self)

func _ready():
	sound.setup(self)
	sound.play_music("menu")
	var live = get_tree().current_scene == self
	if live:
		home.first_launch()
	if live and not home.privacy_seen:
		_init_memory_placeholders()
	else:
		_init_persistent_state()
	if OS.has_feature("web"):
		link = JavaScriptBridge.get_interface("LzqjLink")
		room_tag_callback = JavaScriptBridge.create_callback(_room_tag)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	get_window().title = ProjectSettings.get_setting("application/config/name")
	get_window().focus_exited.connect(_on_focus_lost)
	font.font_names = PackedStringArray(UI.SERIF + ["SimHei", "Noto Sans CJK SC", "PingFang SC", "Droid Sans Fallback"])
	font.font_weight = 600
	get_viewport().size_changed.connect(_resize)
	_resize()
	if tutorial.pending and not home.notice_open:
		_command.call_deferred("lesson")

func _on_focus_lost():
	_cancel_gesture()
	if game.phase == "battle" and not duel and not tutorial.lesson: paused = true
	if battle_resume: battle_resume.save_now(self)

func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED and battle_resume:
		battle_resume.save_now(self)

func _resize():
	var area = get_viewport_rect()
	if OS.has_feature("mobile"):
		var safe = Rect2(DisplayServer.get_display_safe_area()).intersection(area)
		if safe.has_area(): area = safe
	var ratio = minf(area.size.x / 640.0, area.size.y / 360.0)
	if ratio <= 0: return
	w = area.size.x / ratio
	h = area.size.y / ratio
	position = area.position
	scale = Vector2.ONE * ratio
	_layout()
	_cancel_gesture()

func _sync_music() -> void:
	if support and support.pending:
		sound.play_music("")
		return
	var quiet = settings_open or (duel and duel.failed != "")
	match game.phase:
		"battle":
			# Keep the opening of the battle theme for the end of preparation.
			var waiting = duel and duel.clock and duel.clock.prep_left > 0
			var planning = not duel and not flow.replaying and paused and game.tick == 0
			if waiting or planning:
				sound.play_music("deploy", true)
			else:
				sound.play_music("battle", quiet or paused or dialog != "")
		"result":
			sound.play_music("deploy", true)
		"deploy":
			sound.play_music("deploy", quiet)
		_:
			var track = "realm" if world else ("menu" if room.active else "deploy")
			sound.play_music(track, quiet)

func _process(delta):
	if room == null or home == null or renderer == null:
		set_process(false)
		return
	if game.phase == "opening": battle_stats_open = false
	if metrics.bridge: metrics.frame(self)
	renderer.tick_card_hint(self, delta)
	if world != null and world.auto_battle != null:
		world.advance_auto(self)
		queue_redraw()
		return
	if _on_map() and world.r.ember and world.r.player >= 0 and world.movement.advance(delta):
		queue_redraw()
	if round_cue > 0 or cue_waiting: _tick_round_cue(delta)
	if income_left > 0.0:
		if not income_current():
			income_left = 0.0
		elif _cue_visible():
			income_left = maxf(0.0, income_left - delta)
			queue_redraw()
	if metrics.bridge: metrics.observe(self)
	if battle_resume and battle_resume.tick(self, delta): return
	if room.active and home.mode == "ai" and game.phase == "opening" and room.picker.is_empty() and dialog == "" and not settings_open:
		room.tick_prompt(self, delta)
	if game.phase == "deploy" and dialog == "" and not settings_open and not tutorial.lesson:
		renderer.tick_mobilization(self, delta)
	var smooth_redraw = false
	if duel and game.phase == "battle":
		smooth_redraw = net_smooth.tick(delta)
	if dialog == "support":
		support.tick()
	if ranks.tick(delta) and (dialog == "ranks" or game.phase in ["deploy", "battle", "result"]):
		queue_redraw()
	if dialog == "book" and book.animate(delta):
		queue_redraw()
	if settings_tab in ["data", "account"] and wipe_cloud_state != "":
		_poll_cloud_wipe()
	if dialog == "" and policies.pending(self) and policies.cards.preview.advance(delta):
		queue_redraw()
	var was_fighting = game.phase == "battle"
	var before = game.tick
	if was_fighting and (duel or (not paused and dialog == "" and not settings_open)):
		if effects.age(delta): queue_redraw()
	if connecting or duel:
		var failed = duel and duel.failed != ""
		var poll_start := Time.get_ticks_usec() if metrics.sampling else 0
		_poll_online()
		if metrics.sampling: metrics.work_us += Time.get_ticks_usec() - poll_start
		if not failed and duel and duel.failed != "":
			result_hold_left = 0.0
			settings_open = false
			_cancel_gesture()
			sound.play_effect("alert")
	if duel and was_fighting and game.phase == "battle" and before != game.tick:
		net_smooth.advance(game.sim)
	_sync_music()
	if tutorial.uses_overlay():
		tutorial.update(self, delta)
		return
	if tutorial.lesson and tutorial.lesson.stage == "charge":
		tutorial.live_update(self, delta)
	if duel and duel.failed != "": return
	if notice_time > 0:
		notice_time -= delta
		if notice_time <= 0: queue_redraw()
	if _process_result_hold(delta):
		return
	var seeking = flow.replaying and flow.seek_tick > game.tick
	if duel:
		if smooth_redraw and game.phase == "battle": queue_redraw()
		if not was_fighting or (before == game.tick and game.phase == "battle"): return
	else:
		if game.phase != "battle" or (paused and not seeking) or dialog != "" or settings_open: return
		var playback = speed * effects.rate(self, delta)
		debt = minf(debt + minf(delta, 0.2) * playback * game.HZ, playback * game.HZ * 0.3)
		if seeking: debt = flow.seek_tick - game.tick
		if debt < 1:
			# Keep drawing interpolated positions on frames between 15 Hz steps.
			queue_redraw()
			return
		var frame_start = Time.get_ticks_usec()
		while debt >= 1 and game.phase == "battle":
			camera.capture_step_start(self)
			game.step()
			camera.capture_step_end(self)
			debt -= 1
			if Time.get_ticks_usec() - frame_start > 14000: break
		if metrics.sampling: metrics.work_us += Time.get_ticks_usec() - frame_start
		if seeking:
			debt = 0
			if game.tick >= flow.seek_tick: flow.seek_tick = 0
	effects.observe(self, seeking)
	if _process_result_hold(delta):
		return
	if inspected_enemy >= 0:
		var enemy = game.fighter(inspected_enemy)
		if enemy.is_empty() or enemy.company.routed >= 0 or enemy.company.concealed:
			inspected_enemy = -1
	elif selected_id >= 0 and game.fighter(selected_id).company.routed >= 0:
		_notify("所选军团已退场" if game.fighter(selected_id).company.alive == 0 else "军团溃退 · 将自动重整")
		selected_id = -1
	queue_redraw()

func _process_result_hold(delta: float) -> bool:
	if game.phase != "result" or game.sim == null:
		return false
	var sim_id: int = game.sim.get_instance_id()
	if _result_hold_done_sim == sim_id:
		if duel and duel.verified:
			flow.finish(self)
			if round_break(): online.advance_round(self)
		return true
	if _result_hold_sim != sim_id:
		_start_result_hold()
	result_hold_left = maxf(0.0, result_hold_left - delta)
	if result_hold_left > 0.0:
		_sync_music()
		queue_redraw()
		return true
	_finish_result_transition()
	queue_redraw()
	return true

# Single-encounter modes and historical playback have their own result actions.
func round_break() -> bool:
	return game.phase == "result" and not game.match_over and not world and not tutorial.lesson \
		and not flow.daily_active and not flow.replaying

func show_income(previous_gold: int) -> void:
	income_amount = maxi(0, game.gold[_my_side()] - previous_gold)
	income_left = INCOME_SECONDS if income_amount > 0 else 0.0
	_income_model = game.get_instance_id()
	_income_round = game.round_no
	queue_redraw()

func income_current() -> bool:
	return game.phase == "deploy" and _income_model == game.get_instance_id() and _income_round == game.round_no

func in_result_hold() -> bool:
	return game != null and game.phase == "result" and game.sim != null \
		and _result_hold_sim == game.sim.get_instance_id() and result_hold_left > 0.0

func result_pose_tick() -> int:
	if game == null or game.sim == null:
		return 0
	return game.sim.tick + roundi((RESULT_HOLD_SECONDS - result_hold_left) * Model.HZ)

func life_loss_effect() -> bool:
	return game != null and game.phase == "result" and game.damage > 0 and game.outcome >= 0 \
		and not world and not tutorial.lesson and not flow.daily_active and not flow.replaying

func life_loss_age() -> float:
	return LifeLossFx.DURATION * clampf(1.0 - result_hold_left / RESULT_HOLD_SECONDS, 0.0, 1.0)

func _start_result_hold() -> void:
	if metrics.bridge: metrics.end_battle(self)
	_result_hold_sim = game.sim.get_instance_id()
	result_hold_left = RESULT_HOLD_SECONDS
	debt = 0.0
	settings_open = false
	dialog = ""
	selected_id = -1
	inspected_enemy = -1
	locators.clear()
	_cancel_gesture()
	effects.cancel_camera(self)

func _finish_result_transition() -> void:
	_result_hold_done_sim = game.sim.get_instance_id()
	result_hold_left = 0.0
	var winner = game.match_winner if game.match_over and not flow.replaying else game.outcome
	sound.result(winner, _my_side())
	_sync_music()
	# Practice uses the same controls and simulation, but has no match record.
	if tutorial.lesson:
		tutorial.finish(self)
		return
	flow.finish(self)
	settings_open = false
	dialog = ""
	_cancel_gesture()
	notice_time = 0
	selected_id = -1
	inspected_enemy = -1
	if round_break():
		if duel:
			online.advance_round(self)
		else:
			commands.advance_round(self)

func _can_replay_lesson() -> bool:
	return tutorial.completed and room.active and home.mode == "" and game.phase == "opening" and not world and not duel and dialog == ""

# Two-step arming: the first tap warns, the second tap deletes and restarts.
func _wipe_local() -> void:
	if not wipe_armed:
		wipe_armed = true
		wipe_message = "再次点击确认清除本机数据，清除后无法恢复"
		return
	if OS.has_feature("web"):
		if _wipe_running:
			return
		metrics.stop()
		# Web user:// is memory-only. Reload discards it after the bridge clears our keys.
		var wipe = JavaScriptBridge.get_interface("LzqjWipe")
		if wipe and bool(wipe.local()):
			_wipe_running = true
			wipe_message = "本机数据清除中…"
			queue_redraw()
			return
		wipe_armed = false
		wipe_message = "本机数据未完全清除，请重试"
		queue_redraw()
		return
	if _wipe_saves():
		get_tree().reload_current_scene()
	else:
		wipe_armed = false
		wipe_message = "本机数据未完全清除，请重试"
		queue_redraw()

# Never traverse subdirectories or touch files imported by a different game.
func _wipe_saves() -> bool:
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	var success := true
	for name in dir.get_files():
		var base := name.trim_suffix(".tmp")
		if base.begins_with("lzqj_") or base in ["custom_maps.json", "world_notice_v1.txt", "privacy_consent_v1.txt", "privacy_consent_v7.txt"]:
			if dir.remove(name) != OK:
				success = false
	return success

func _wipe_cloud() -> void:
	var cloud = ranks.sync.cloud
	if cloud == null:
		wipe_message = "当前环境不支持云存档"
		queue_redraw()
		return
	if not wipe_cloud_armed:
		wipe_cloud_armed = true
		wipe_message = "再点一次确认：删除并暂停同步"
		queue_redraw()
		return
	wipe_cloud_armed = false
	cloud.wipe(ranks.sync.career.profile)
	wipe_cloud_state = "wiping"
	wipe_message = "正在清除云端存档并暂停同步…"
	queue_redraw()

func _resume_cloud() -> void:
	if ranks.sync.cloud == null:
		wipe_message = "当前环境不支持云存档"
		queue_redraw()
		return
	wipe_message = "正在恢复云端同步…"
	wipe_cloud_state = ""
	ranks.sync.resume_cloud()
	queue_redraw()

func _poll_cloud_wipe() -> void:
	if wipe_cloud_state != "wiping":
		return
	var status = str(ranks.sync.cloud.wipeStatus())
	if status == "wiping":
		return
	wipe_cloud_state = ""
	match status:
		"done":
			wipe_message = "云端存档已清除，已暂停自动同步"
			ranks.sync.cloud_state = "paused"
		"storage": wipe_message = "无法保存暂停设置，未清除云档"
		"unsupported": wipe_message = "当前环境不支持云存档"
		_: wipe_message = "清除失败，请稍后重试"
	queue_redraw()

static func _compare_soldier_draw(a: Array, b: Array) -> bool:
	if a[0] != b[0]: return a[0] < b[0]
	if a[1] != b[1]: return a[1] < b[1]
	return a[2] < b[2]

func _deploy_height() -> int:
	return camera.deploy_height(self)

func _layout():
	camera.layout(self)

func _deploy_base_scale() -> float:
	return camera.deploy_base_scale(self)

func _deploy_scale() -> float:
	return camera.deploy_scale(self)

func _deploy_min_zoom() -> float:
	return camera.deploy_min_zoom(self)

func _deploy_home_center() -> Vector2:
	return camera.deploy_home_center(self)

func _deploy_enemy_center() -> Vector2:
	return camera.deploy_enemy_center(self)

func _deploy_view() -> Rect2:
	return camera.deploy_view(self)

func _view_rect() -> Rect2:
	return camera.view_rect(self)

func _battle_scale() -> float:
	return camera.battle_scale(self)

func project(point: Vector2) -> Vector2:
	return camera.project(self, point)

func unproject(point: Vector2) -> Vector2:
	return camera.unproject(self, point)

func _man_pos(m) -> Vector2:
	return camera.man_pos(self, m)

func _company_pos(f: Dictionary) -> Vector2:
	return camera.company_pos(self, f)

func _missile_progress(shot) -> float:
	return camera.missile_progress(self, shot)

func _pan(delta: Vector2):
	return camera.pan(self, delta)

func _zoom(factor: float, at: Vector2):
	return camera.zoom(self, factor, at)

func _initial_zoom():
	return camera.initial_zoom(self)

func _formation_zoom(limit: float) -> float:
	return camera.formation_zoom(self, limit)

func _fit(level = 1.0, framed = false):
	camera.fit(self, level, framed)

func _room_tag(args: Array):
	online.room_tag(self, args)

func _exit_online():
	return online.exit_online(self)

func _set_online_board(model):
	online.set_online_board(self, model)

func _online_event():
	return online.online_event(self)

func _poll_online():
	return online.poll_online(self)

func _text(x: float, baseline: float, width: float, value: String, size: int = 14, color: Color = WHITE):
	return renderer.text(self, x, baseline, width, value, size, color)

func _panel(rect: Rect2, fill: Color, border: Color = Color.TRANSPARENT):
	renderer.panel(self, rect, fill, border)

func _button(key: String, area: Rect2, title: String, primary = false, enabled = true, size = 15, tab = false, switching = false):
	renderer.button(self, key, area, title, primary, enabled, size, tab, switching)

func _settings_button(area: Rect2):
	renderer.settings_button(self, area)

func _page_title(x: float, y: float, width: float, title: String, back: String, label: String):
	renderer.page_title(self, x, y, width, title, back, label)

func _draw_settings():
	renderer.draw_settings(self)

# Only entering a new draft (opening or settlement) arms a notice.
# A policy choice owns the screen first. Opening a menu never restarts it.
func _new_round_cue() -> void:
	if game.phase != "deploy" or world or tutorial.lesson or flow.daily_active or flow.replaying: return
	if not renderer.has_method("announce"): return
	# Re-selecting the opening formation keeps the same match and round.
	if cue_model_id == game.get_instance_id() and cue_round == game.round_no: return
	cue_model_id = game.get_instance_id()
	cue_round = game.round_no
	cue_waiting = true
	_tick_round_cue(0.0)

func _cue_visible() -> bool:
	return game.phase == "deploy" and dialog == "" and not settings_open and not policies.pending(self) and not policies.editing and not (duel and online_panel.blocks(self))

func _tick_round_cue(delta: float) -> void:
	if game.phase != "deploy" or cue_model_id != game.get_instance_id() or cue_round != game.round_no:
		cue_waiting = false
		round_cue = 0.0
		return
	if cue_waiting:
		if not _cue_visible(): return
		cue_waiting = false
		round_cue = ROUND_CUE
	elif not _cue_visible() or gesture != "":
		round_cue = 0.0
	else:
		round_cue = maxf(0.0, round_cue - delta)
	queue_redraw()

func _draw():
	if renderer == null or room == null or home == null:
		return
	var draw_start := Time.get_ticks_usec() if metrics.sampling else 0
	renderer.draw(self)
	if round_cue > 0 and _cue_visible(): renderer.announce(self, ROUND_CUE - round_cue)
	if metrics.sampling: metrics.draw_us += Time.get_ticks_usec() - draw_start

func _ensure_pixel_matchup() -> void:
	renderer.ensure_pixel_matchup(self)

func _draw_page():
	return renderer.draw_page(self)

func _opening():
	renderer.opening(self)

func _shield(x: float, side: int, y_offset := 0.0):
	return renderer.shield(self, x, side, y_offset)

func _header_trim(left: float):
	renderer.header_trim(self, left)

func _army_count(side: int, x: float, width: float):
	renderer.army_count(self, side, x, width)

func _header():
	return renderer.header(self)

func _unit_icon(rect: Rect2, kind: int, ink: Color) -> void:
	renderer.unit_icon(self, rect, kind, ink)

func _coin(point: Vector2, radius: float):
	renderer.coin(self, point, radius)

func _deploy_bar():
	return renderer.deploy_bar(self)

func _overview_centered() -> bool:
	return renderer.overview_centered(self)

func _battle_bar():
	return renderer.battle_bar(self)

func _result():
	return renderer.result(self)

func _modal():
	renderer.modal(self)

func _terrain():
	renderer.terrain(self)

func _boundary(a: Vector2,b: Vector2):
	renderer.boundary(self, a, b)

func _range_outline(center: Vector2, offsets: PackedVector2Array, reach: float, facing := Vector2.ZERO) -> PackedVector2Array:
	return renderer.range_outline(self, center, offsets, reach, facing)

func _show_range(center: Vector2, offsets: PackedVector2Array, reach: float, side: int, ready = true, facing := Vector2.ZERO, emphasized = true):
	return renderer.show_range(self, center, offsets, reach, side, ready, facing, emphasized)

func _deploy_range(pending: Vector2i):
	return renderer.deploy_range(self, pending)

func _battle_range():
	return renderer.battle_range(self)

func _landing_marks(sim):
	renderer.landing_marks(self, sim)

func _soldier_scale():
	return renderer.soldier_scale(self)

func _unit_scale() -> float:
	return renderer.unit_scale(self)

func _board():
	return renderer.board(self)

func _reserved_overlay():
	return renderer.reserved_overlay(self)

func _place_locators():
	renderer.place_locators(self)

func _draw_locator(f: Dictionary, at: Vector2):
	renderer.draw_locator(self, f, at)

func _locator_at(local: Vector2) -> int:
	return renderer.locator_at(self, local)

func _draw_orders(current: Dictionary):
	return renderer.draw_orders(self, current)

func _attack_marker(pos: Vector2, locked: bool):
	return renderer.attack_marker(self, pos, locked)

func _dragging_card() -> bool:
	return renderer.dragging_card(self)

func _grid():
	return renderer.grid(self)

func _hidden_army():
	renderer.hidden_army(self)

func _drag_label(point: Vector2, value: String, tint: Color):
	renderer.drag_label(self, point, value, tint)

func _formation(kind: int, side: int, cell: Vector2i, color: Color, pending = false, movable = false):
	return renderer.formation(self, kind, side, cell, color, pending, movable)

func _flag_padding(height: float) -> float:
	return renderer.flag_padding(self, height)

func _company_state(f: Dictionary) -> String:
	return renderer.company_state(self, f)

func _flag_fits(tag: Rect2, occupied: Array) -> bool:
	return renderer.flag_fits(self, tag, occupied)

func _card_base(card: Rect2, kind: int, chosen: bool, unlocked: bool):
	renderer.card_base(self, card, kind, chosen, unlocked)

func _recruit_card(card: Rect2, kind: int, chosen: bool, unlocked: bool, affordable: bool, horizontal: bool):
	renderer.recruit_card(self, card, kind, chosen, unlocked, affordable, horizontal)

func _zone_surface(rect,step,side,color,dragging,pending):
	renderer.zone_surface(self, rect, step, side, color, dragging, pending)

func _notify(message: String):
	notice = message
	notice_time = 1.8
	queue_redraw()

func _deny(message: String) -> void:
	sound.play_effect("error")
	_notify(message)

func _clear_selection():
	preview = NO_CELL
	selected_id = -1
	inspected_enemy = -1
	notice_time = 0

func _command(key: String):
	if in_result_hold(): return
	if round_cue > 0: round_cue = 0.0
	if renderer is BattleDeck and renderer.consume(self, key): return
	var before = sound.effect_serial
	var on_ribbon: bool = key in renderer.ribbon.LABELS and renderer.ribbon.available(self)
	var play_again = key == "restart_final" and game.phase == "result" and game.match_over and not world
	_dispatch(key)
	if on_ribbon and before == sound.effect_serial:
		sound.play_effect("ring")
	elif play_again and before == sound.effect_serial:
		sound.play_effect("confirm")
	elif key != "restart_final" and before == sound.effect_serial:
		sound.feedback(key, paused)

func _dispatch(key: String):
	commands.handle(self, key)

func _open_book() -> void:
	var in_room = game.phase == "opening" and room.active and not duel
	if in_room and home.mode == "":
		book = _home_book
		if book.pair.is_empty():
			book.open(game, Pixels.LINEUPS[Pixels.VICTORIA][1], Pixels.LINEUPS[Pixels.GAUL][1])
		book.rules = false
	else:
		book = _match_book
		var kind = selected_kind
		if game.phase == "opening":
			var me := _my_side()
			kind = 0 if game.factions[me] == Pixels.GAUL else game.recruits(me)[0]
		if in_room:
			book.open(game, kind)
		else:
			book.open_match(game, _my_side(), selected_id, inspected_enemy, kind)
	book.replay_attack()
	dialog = "book"
	queue_redraw()

func _my_side() -> int:
	if flow.replaying: return archive.seat
	return duel.seat if duel else 0

func _drop_cell(local: Vector2) -> Vector2i:
	return input.drop_cell(self, local)

func _plan(local: Vector2):
	input.plan(self, local)

func _drop_card(local: Vector2):
	input.drop_card(self, local)

func _unit_at(local: Vector2, side = 0) -> int:
	return input.unit_at(self, local, side)

func _attack_at(local: Vector2) -> int:
	return input.attack_at(self, local)

func _issue(local: Vector2, enemy_id: int):
	input.issue(self, local, enemy_id)

func _button_at(local: Vector2) -> String:
	return input.button_at(self, local)

func _cancel_gesture():
	input.cancel(self)

func _press(id: int, local: Vector2, right = false):
	input.press(self, id, local, right)

func _motion(id: int, local: Vector2):
	input.motion(self, id, local)

func _release(id: int, local: Vector2, canceled = false):
	input.release(self, id, local, canceled)

func _unhandled_input(event):
	if input == null:
		return
	input.handle(self, event)
