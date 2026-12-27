extends RefCounted

const Marks = preload("res://src/field_marks.gd")
const Lesson = preload("res://src/first_battle.gd")
const Record = preload("res://src/local_record.gd")
const AT = preload("res://src/ui_a_theme.gd")
const PATH = "user://lzqj_first_battle_v1.json"
const CARDS = [Lesson.GUARD, Lesson.BOW, Lesson.PIKE]
var lesson
var _record
var _home_game
var _factions: Array
var _mistake := 0.0
var _hint := ""
var _tap_company_selected := false
var _coach_msg := ""
var _coach_msg_time := 0.0
var _coach_msg_step := ""
var pending := false
var completed := false

func setup(live: bool, has_played: bool) -> void:
	_record = Record.new(PATH if live else "")
	var status = _record.read_data().get("status", "")
	completed = status == "won"
	pending = live and not has_played and not completed and status != "skipped"

# Only the guided screens own the input and drawing. The charge is a regular battle.
func uses_overlay() -> bool:
	return lesson != null and lesson.stage != "charge"

func uses_battle_hud() -> bool:
	return lesson != null and lesson.stage in ["observe", "review", "charge"]

func can_drag_card(id: int) -> bool:
	return lesson != null and lesson.stage == "charge" and lesson.coach_step in ["flank", "behind", "lock"] and id == Lesson.RIDER

func begin(g) -> void:
	if not lesson:
		_home_game = g.game
		_factions = g.pixels.factions.duplicate()
	lesson = Lesson.new()
	lesson.use_map(_home_game.features)
	g.room.active = false
	_changed(g)
	g.sound.play_effect("open")

func _reset_controls(g) -> void:
	g.speed = 1
	g.debt = 0.0
	g.undo_orders.clear()
	g.settings_open = false
	g.effects.reset()
	g._clear_selection()
	if g.renderer.has_method("close_stack"): g.renderer.close_stack()

func _leave(g) -> void:
	if pending:
		_record.write_data({"status": "skipped"})
	pending = false
	lesson = null
	g.dialog = ""
	g.game = _home_game
	_home_game = null
	g.pixels.matchup(_factions[0], _factions[1])
	g.room.active = true
	g.paused = true
	_reset_controls(g)
	g._cancel_gesture()
	g.buttons.clear()
	g._fit()
	g._layout()

func _start_quick_match(g) -> void:
	_leave(g)
	g._entered_ai = true
	g.pixels.matchup(g.Pixels.GAUL, g.Pixels.KHANATE)
	g.game.factions = g.pixels.factions.duplicate()
	g.selected_kind = g.game.recruits(0)[0]
	g._command("mode_ai")
	g._command("quick")
	g.queue_redraw()

func _changed(g) -> void:
	_tap_company_selected = false
	if g.game != lesson.game:
		g.game = lesson.game
		g.pixels.matchup(g.game.factions[0], g.game.factions[1])
		_reset_controls(g)
		g._fit(g.START_ZOOM)
		g.deploy_zoom = 1.8 if lesson.basics() else 1.5
		g.deploy_center = Vector2(500, 300)
		if not lesson.basics():
			# Keep both the cavalry drop zone and the shield line inside the playfield.
			g.deploy_center.y = g.game.zone(0).position.y + (12 + g.game.legacy_cell_offset(0).y) * g.game.PITCH.y
	_mistake = 0.0
	g.dialog = ""
	g.paused = lesson.stage in ["review", "charge", "compare"]
	g.buttons.clear()
	g._cancel_gesture()
	g._layout()
	match lesson.stage:
		"archer", "counter", "ready": g.sound.play_effect("recruit")
		"anvil":
			g._fit(1.65)
			g.camera_pan = (g.game.BATTLEFIELD.get_center() - g.game.board.get_center()) * g._battle_scale()
			g.sound.play_effect("start")
		"observe":
			g.camera.begin_battle(g)
			_frame_training(g, g.camera.formation_bounds(g))
			g.sound.play_effect("start")
		"upgrade": g.sound.play_effect("open")
		"buy": g.sound.play_effect("upgrade")
		"charge":
			g.sound.play_effect("start")
			g.speed = 1
			g.notice_time = 0
			g.camera.begin_battle(g)
			_coach_camera(g, true)
		"won":
			completed = true
			pending = false
			_record.write_data({"status": "won"})

func finish(g) -> void:
	if lesson.settle():
		_changed(g)

func update(g, delta: float) -> void:
	if g.dialog != "" or not g.touches.is_empty():
		return
	if lesson.stage in ["lost", "compare"]:
		return
	if lesson.stage == "won":
		return
	_mistake = maxf(0, _mistake - delta)
	var before = lesson.stage
	var tick = g.game.tick
	lesson.update(delta)
	if lesson.stage != before:
		_changed(g)
	if lesson.stage in ["observe", "review"]:
		_frame_training(g, g.camera.formation_bounds(g))
	if tick != g.game.tick: g.effects.observe(g)
	g.queue_redraw()

func handle(g, key: String) -> void:
	match key:
		"lesson_exit": _leave(g)
		"lesson_quick":
			if lesson.stage == "won": _start_quick_match(g)
		"lesson_anvil":
			if (lesson.stage == "shield" and not pending) or lesson.stage == "won":
				lesson._enter("compare")
				_changed(g)
		"lesson_route_0", "lesson_route_1", "lesson_route_2", "lesson_route_3":
			if lesson.stage == "compare" and lesson.start_route(int(key.right(1))):
				_changed(g)
		"lesson_compare":
			if lesson.stage == "anvil":
				lesson.update(float(Lesson.ANVIL_TICKS) / g.game.HZ)
				_changed(g)
		"lesson_start":
			if lesson.start_drill(): _changed(g)
		"lesson_next":
			if lesson.start_flank(): _changed(g)
		"upgrade":
			g.dialog = "upgrade"
			g._cancel_gesture()
		"close":
			g.dialog = ""
			g._cancel_gesture()
		"confirm_upgrade":
			if lesson.upgrade(): _changed(g)
		"lesson_retry":
			if lesson.restart_charge(): _changed(g)
		"lesson_coach_next":
			if lesson.stage == "charge" and lesson.coach_step == "stamina":
				lesson.coach_step = "flank"
				g.sound.play_effect("select")

func coach_blocks_pause(_g) -> bool:
	return lesson != null and lesson.stage == "charge"

func live_update(g, delta: float) -> void:
	if lesson == null or lesson.stage != "charge":
		return
	_coach_msg_time = maxf(0.0, _coach_msg_time - delta)
	if lesson.coach_step in ["stamina", "flank", "behind", "lock"] and not g.paused:
		g.paused = true
	if lesson.coach_observe(g.paused):
		g.paused = true
		g.undo_orders.clear()
		g.selected_id = -1
		g._cancel_gesture()
		_coach_camera(g, true)
		g.sound.play_effect("open")
	elif g.paused and lesson.coach_step in ["ride", "ride2", "strike"]:
		g.paused = false
		g.undo_orders.clear()
		g.notice_time = 0
		if lesson.coach_step == "strike":
			lesson.coach_step = ""
		g.sound.play_effect("resume")
	if lesson.coach_step in ["ride", "ride2"]:
		_coach_camera(g)
	if g.paused or lesson.coach_step != "":
		g.queue_redraw()

# Returns true when the input event was consumed by the coach overlay.
func coach_press(g, local: Vector2) -> bool:
	if lesson == null or lesson.stage != "charge" or lesson.coach_step == "":
		return false
	if g.dialog != "" or g.settings_open:
		return false
	if g.pressed_key != "":
		if g.pressed_key == "lesson_coach_next":
			g.gesture = "button"
		elif g.pressed_key == "company_%d" % Lesson.RIDER and can_drag_card(Lesson.RIDER):
			g.pressed_unit = Lesson.RIDER
			g.gesture = "unit"
		else:
			g.gesture = "blocked"
		return true
	if g.paused and lesson.coach_step in ["flank", "behind", "lock"] and g.field.has_point(local):
		var rider_flag: Rect2 = g.flags.get(Lesson.RIDER, Rect2())
		var rider_c: Vector2 = g.project(g.game.fighter(Lesson.RIDER).company.center)
		if g.input.unit_at(g, local, 0) == Lesson.RIDER or rider_flag.grow(16).has_point(local) or local.distance_to(rider_c) < 58:
			g.pressed_unit = Lesson.RIDER
			g.gesture = "unit"
		else:
			g.gesture = "blocked"
		return true
	g.gesture = "blocked"
	return true

func coach_check_drop(g, unit_id: int, point: Vector2, enemy_id: int) -> bool:
	if lesson == null or lesson.stage != "charge":
		return true
	var err: String = lesson.coach_drop_error(unit_id, point, enemy_id)
	if err == "":
		return true
	_coach_msg = err
	_coach_msg_time = 3.0
	_coach_msg_step = lesson.coach_step
	g.sound.play_effect("error")
	g.queue_redraw()
	return false

func _frame_training(g, bounds: Rect2, restore_close := false) -> void:
	if not bounds.has_area(): return
	# Keep the same near-field camera as normal combat. Reframe only when the
	# formations or the next guided target would be covered by the HUD.
	var safe := Rect2(26, 62, g.w - 52, g.h - 158)
	if lesson.stage == "charge":
		# Cavalry ranks extend farther above their draggable flag.
		safe = Rect2(26, 78, g.w - 52, g.h - 172)
	var current_scale: float = g._battle_scale()
	var projected := Rect2(g.project(bounds.position), bounds.size * current_scale)
	var fit_scale := minf(safe.size.x / bounds.size.x, safe.size.y / bounds.size.y)
	var limit: float = g.deploy_zoom if restore_close else g.zoom
	var zoom := maxf(g.FULL_VIEW, minf(limit, g.zoom * fit_scale / current_scale))
	if safe.encloses(projected) and is_equal_approx(g.zoom, zoom): return
	g.zoom = zoom
	g.camera_pan = (g.game.BATTLEFIELD.get_center() - bounds.get_center()) * g._battle_scale() + safe.get_center() - g._view_rect().get_center()
	g.queue_redraw()

func _coach_camera(g, restore_close := false) -> void:
	var rider = g.game.fighter(Lesson.RIDER).company
	var enemy = g.game.fighter(Lesson.TARGET).company
	# Keep the actual order handles and the next target on screen. The battle
	# art can extend beneath the translucent rails exactly as in a live match.
	const PAD := Vector2(32, 32)
	var lo: Vector2 = rider.center.min(enemy.center) - PAD
	var hi: Vector2 = rider.center.max(enemy.center) + PAD
	var bounds := Rect2(lo, hi - lo)
	if lesson.coach_step == "stamina":
		var guard: Vector2 = g.game.fighter(Lesson.FRONT).company.center
		bounds = bounds.merge(Rect2(guard - PAD, PAD * 2))
	if lesson.coach_step in ["stamina", "flank", "ride", "behind", "ride2"]:
		var point: Vector2 = lesson.behind_point if lesson.coach_step in ["behind", "ride2"] else lesson.flank_point
		bounds = bounds.merge(Rect2(point - Vector2.ONE * 30, Vector2.ONE * 60))
	_frame_training(g, bounds, restore_close)

func _guide_company(g, at: Vector2) -> void:
	var tag: Rect2 = g.flags.get(Lesson.RIDER, Rect2(at - Vector2(14, 10), Vector2(28, 20)))
	Marks.corners(g, tag.grow(3), Marks.RANGE_GOLD, 6.0)

func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)


func _coach_card(g, title: String, note: String, button_key: String = "", button_text: String = "", primary: bool = true, note_tint: Color = Color.TRANSPARENT) -> void:
	if g.renderer.active(g):
		var bounds: Rect2 = g.UI.content_bounds(g.w)
		var left: float = bounds.position.x + g.renderer.PITCH * (3 if lesson.basics() else 2) + 6
		var right: float = bounds.end.x - 1 - g.renderer.CONTROL_WIDTH
		var width := right - left - 4
		var center := (left + right) * 0.5
		g.renderer.battle_text(g, center, g.h - 38, width, title, 15, g.renderer.WHEAT)
		g.renderer.battle_text(g, center, g.h - 17, width, note, 12, g.renderer.WHEAT if note_tint != Color.TRANSPARENT else g.renderer.BONE)
		if button_key != "":
			_a_button(g, button_key, Rect2(right, g.h - 58, g.renderer.CONTROL_WIDTH, 52), button_text, primary, true, 16)
		return
	var w = minf(g.UI.CONTENT_WIDTH, g.w - 24.0)
	var x = (g.w - w) * 0.5
	AT.chamfer(g, Rect2(x, 46, w, 74), 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var text_w = w - 28.0
	if button_key != "":
		_a_button(g, button_key, Rect2(x + w - 118, 69, 104, 36), button_text, primary, true, 14)
		text_w = w - 146.0
	g._text(x + 14, 71, text_w, title, 17, g.GOLD)
	g._text(x + 14, 99, text_w, note, 12, g.GOLD if note_tint != Color.TRANSPARENT else g.WHITE)

func draw_coach(g) -> void:
	if lesson == null or lesson.stage != "charge" or g.game.phase != "battle":
		return
	if g.dialog != "" or g.settings_open or lesson.coach_step == "" or not g.paused:
		return
	var dragging = g.gesture == "unit" and g.moved
	var modern: bool = g.renderer.active(g)
	if not modern:
		g.draw_rect(Rect2(0, 0, g.w, g.h), Color(0.02, 0.04, 0.07, 0.32 if dragging else 0.74))
	var rider_c: Vector2 = g.project(g.game.fighter(Lesson.RIDER).company.center)
	var enemy_c: Vector2 = g.project(g.game.fighter(Lesson.TARGET).company.center)
	match lesson.coach_step:
		"stamina":
			var limit = g.game.command_limit(0)
			var bounds: Rect2 = g.renderer.stamina_bounds(g)
			var pc := bounds.get_center()
			Marks.corners(g, bounds.grow(7), Marks.RANGE_GOLD, 6.0)
			if not modern:
				g.renderer.draw_stamina_pips(g, pc, limit, g.game.cp[0], 0.5)
				Marks.guide_arrow(g, Vector2(g.w * 0.5, 132), pc - Vector2(0, 24), Marks.RANGE_GOLD)
			_coach_card(g, "体力：每次下令消耗 1 格", "金色菱形是体力，随时间自动回复，暂停时不回", "lesson_coach_next", "下一步")
		"flank", "behind":
			var is_first = lesson.coach_step == "flank"
			var dest: Vector2 = g.project(lesson.coach_target())
			if not dragging:
				_guide_company(g, rider_c)
				g.renderer.order_trail(g, PackedVector2Array([rider_c, dest]), false, 24, 10)
			# The fixed target remains visible while the ordinary order preview
			# follows the finger. No second marker is needed on the same point.
			if not dragging or g.drag_point.distance_to(dest) > 6:
				g.renderer.move_marker(g, dest)
			var step_id = "flank" if is_first else "behind"
			var hint = _coach_msg if _coach_msg_time > 0.0 and _coach_msg_step == step_id else ("拖动骑士兵牌或军旗到金色旗帜" if modern else "按住金泉骑士拖到金色旗帜附近")
			var title = "第 1 步 · 拖向侧翼旗帜" if is_first else "第 2 步 · 拖到敌后旗帜"
			_coach_card(g, title, hint)
		"lock":
			if not dragging:
				_guide_company(g, rider_c)
				g.renderer.order_trail(g, PackedVector2Array([rider_c, enemy_c]), true, 24, 22)
			if not dragging or g._attack_at(g.drag_point) != Lesson.TARGET:
				g.renderer.attack_marker(g, enemy_c, true, g.flags.get(Lesson.TARGET, Rect2()))
			var hint = _coach_msg if _coach_msg_time > 0.0 and _coach_msg_step == "lock" else ("拖兵牌或军旗到敌军，松手锁定" if modern else "拖到敌军身上，出现红色四角准星后松手，消耗 1 格体力")
			_coach_card(g, "第 3 步 · 拖向敌军，锁定背冲", hint)

func press(g, at: Vector2) -> void:
	if lesson.pending_company_id >= 0:
		if g.pressed_key != "" and not g.pressed_key.begins_with("lesson_pick_") and g.pressed_key != "lesson_card":
			g.gesture = "button"
		elif g.pressed_key == "" and g.field.has_point(at) and _purchased_area(g).grow(8).has_point(at):
			g.gesture = "lesson_drag"
		elif g.pressed_key == "" and _tap_company_selected and g.field.has_point(at) and _slot(g).grow(18).has_point(at):
			g.gesture = "lesson_drag"
		else:
			g.gesture = "blocked"
			_tap_company_selected = false
			_mistake = 1.8
			_hint = "拖到金框，或点部队再点金框"
	elif g.pressed_key.begins_with("lesson_pick_"):
		var kind = int(g.pressed_key.trim_prefix("lesson_pick_"))
		if kind != Lesson.FORMATION[lesson.stage].kind:
			_mistake = 3.0
			_hint = _wrong_card(kind)
			g.gesture = "blocked"
			g.sound.play_effect("error")
			return
		_mistake = 0.0
		g.gesture = "lesson_drag"
	elif g.pressed_key == "lesson_card":
		g.gesture = "lesson_drag"
	elif g.pressed_key != "":
		g.gesture = "button"
	else:
		g.gesture = "blocked"
		if lesson.stage == "buy":
			_mistake = 1.8
			_hint = "点兵牌招募，或拖兵牌到金框"
		if Lesson.FORMATION.has(lesson.stage):
			_mistake = 2.5
			_hint = "点兵牌招募，或拖兵牌到金框"

func _wrong_card(kind: int) -> String:
	match lesson.stage:
		"shield": return "弓兵和长枪兵没有盾牌，选盾兵挡箭"
		"archer": return "后排离敌人远，选能越过盾兵射击的弓兵"
		_:
			if kind == Lesson.BOW: return "弓兵被贴身就会停射。试试长枪兵"
			return "盾牌挡不住冲锋加成。用长枪兵正面架枪"

func release(g, at: Vector2) -> void:
	var ok = false
	if lesson.stage == "buy" or Lesson.FORMATION.has(lesson.stage):
		var target: Dictionary = lesson.deployment_target()
		if g.pressed_key != "" and not g.moved and g.input.button_at(g, at) == g.pressed_key:
			if lesson.recruit(target.kind):
				_tap_company_selected = false
				_mistake = 0
				g.sound.play_effect("recruit")
			else:
				_mistake = 1.8
				_hint = "当前无法招募，请拖兵牌到金框"
				g.sound.play_effect("error")
			return
		var valid_slot: bool = g.field.has_point(at) and _slot(g).grow(18).has_point(at)
		if not g.moved and lesson.pending_company_id >= 0:
			if not (_tap_company_selected and valid_slot):
				_tap_company_selected = g.field.has_point(at) and _purchased_area(g).grow(8).has_point(at)
				if _tap_company_selected:
					_mistake = 2.5
					_hint = "已选中，点金框免费移位"
					g.sound.play_effect("select")
				return
		if valid_slot and (g.moved or _tap_company_selected):
			if lesson.stage == "buy":
				ok = lesson.buy(Lesson.BUY_CELL)
			else:
				ok = lesson.place(target.kind, target.cell)
		else:
			_hint = "位置不变。拖动新部队到金框" if lesson.pending_company_id >= 0 else "没有扣金币。把兵牌拖到金框内松手"
	if ok:
		_changed(g)
	else:
		_mistake = 1.8
		g.sound.play_effect("error")

func _slot(g) -> Rect2:
	var target = lesson.deployment_target()
	var area: Rect2i = g.game.deployment_rect(target.kind, target.cell)
	var step = g.game.PITCH * g._deploy_scale()
	var origin: Vector2 = g.project(g.game.zone(0).position + Vector2(area.position) * g.game.PITCH)
	return Rect2(origin, Vector2(area.size) * step)

func _purchased_area(g) -> Rect2:
	var company: Dictionary = g.game.find_company(0, lesson.pending_company_id)
	if company.is_empty(): return Rect2()
	var layout: Dictionary = g.renderer.deploy_layout(g, company.kind, 0, company.cell)
	return layout.area.merge(layout.soldiers_rect)

func _guide_line(g, start: Vector2, stop: Vector2, tint: Color) -> void:
	if start.distance_to(stop) < 12: return
	Marks.guide_arrow(g, start, stop, tint)

func _placement(g, card: Rect2, kind: int, cell: Vector2i, guide: bool) -> void:
	var slot = _slot(g)
	var dragging = g.gesture == "lesson_drag" and g.moved
	var over = dragging and slot.grow(18).has_point(g.drag_point)
	var ink = g.GREEN if over else g.GOLD
	Marks.footprint(g, slot, Marks.soft(ink), true)
	if over:
		g._formation(kind, 0, cell, g.GOLD, true)
	if guide or dragging:
		var start = Vector2(card.get_center().x, g.field.end.y - 5)
		var end = g.drag_point if dragging and not over else Vector2(slot.get_center().x, slot.end.y + 3)
		if lesson.pending_company_id >= 0:
			var purchased := _purchased_area(g)
			Marks.footprint(g, purchased, Marks.soft(g.BLUE), false)
			start = purchased.get_center()
			if not dragging or over: end = slot.get_center()
		_guide_line(g, start, end, ink)
	if dragging and not over:
		g.pixels.paint(g, g.drag_point, kind, 0, 35)

func _label(g, at: Vector2, title: String, tint: Color) -> Rect2:
	var width = maxf(40.0, title.length() * 13 + 12)
	var box = Rect2(at.round() - Vector2(width / 2, 11), Vector2(width, 22))
	AT.chamfer(g, box, 4.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), tint, Color.TRANSPARENT)
	g._text(box.position.x + 4, box.position.y + 16, width - 8, title, 13, tint)
	return box

func _unit_label(g, kind: int, cell: Vector2i, side: int, prefer_bottom: bool, title: String, tint: Color, placed: Array) -> void:
	var rect: Rect2 = g.renderer.deploy_layout(g, kind, side, cell).soldiers_rect
	var w = maxf(40.0, title.length() * 13 + 12)
	var cx = rect.get_center().x
	var cy = rect.get_center().y
	var above = rect.position.y - 14
	var below = rect.end.y + 14
	var candidates = [
		Vector2(cx, below if prefer_bottom else above),
		Vector2(cx, above if prefer_bottom else below),
		Vector2(cx + w * 0.9, above), Vector2(cx + w * 0.9, below),
		Vector2(cx - w * 0.9, above), Vector2(cx - w * 0.9, below),
		Vector2(rect.end.x + w * 0.5 + 8, cy), Vector2(rect.position.x - w * 0.5 - 8, cy),
	]
	var preferred: Vector2 = candidates[0]
	var best_cost = INF
	var best = Vector2.ZERO
	for candidate in candidates:
		var pos: Vector2 = candidate.clamp(g.field.position + Vector2(w * 0.5 + 2, 13), g.field.end - Vector2(w * 0.5 + 2, 13))
		var box = Rect2(pos - Vector2(w * 0.5, 11), Vector2(w, 22))
		var cost = pos.distance_squared_to(preferred) * 0.2 + pos.distance_squared_to(candidate)
		for other in placed:
			if box.intersects(other): cost += box.intersection(other).get_area() * 1000.0 + 50000.0
		if box.intersects(rect): cost += box.intersection(rect).get_area() * 1000.0 + 50000.0
		if cost < best_cost:
			best_cost = cost
			best = pos
	placed.append(_label(g, best, title, tint))

func _unit_tip(g) -> void:
	var kind = Lesson.GUARD
	var role = "前排挡箭"
	var detail = "正面可挡 %d%% 的普通箭，背后无防护" % roundi(g.game.Battle.BLOCK_FRONT * 100)
	match lesson.stage:
		"archer":
			kind = Lesson.BOW
			role = "后排抛射"
			detail = "能越过友军射击，被贴身时会停射撤离"
		"counter":
			kind = Lesson.ENEMY_RIDER
			role = "敌方冲锋"
			detail = "助跑后正面冲锋，造成 1.5 倍伤害"
		"ready":
			kind = Lesson.PIKE
			role = "架枪反骑"
			detail = "正面架枪抵消冲锋加成，还能反击"
	var enemy = lesson.stage == "counter"
	var x = g.w * 0.235
	var y = g.field.get_center().y
	var tint = g.RED if enemy else g.BLUE
	AT.chamfer(g, Rect2(x - 123, y - 44, 246, 88), 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), tint, AT.BUTTON_HIGHLIGHT)
	g.pixels.paint(g, Vector2(x - 89, y - 13), kind, int(enemy), 49, enemy)
	g._text(x - 60, y - 9, 174, g.game.unit(kind).name + "  ·  " + role, 17, tint)
	g._text(x - 115, y + 30, 230, detail, 13)

func _formation(g) -> void:
	var y = g.field.end.y
	_unit_tip(g)
	var placed: Array = [Rect2(Vector2(g.w * 0.235 - 123, g.field.get_center().y - 44), Vector2(246, 88))]
	for enemy in g.game.armies[1]:
		var upper = enemy.kind == Lesson.BOW
		_unit_label(g, enemy.kind, enemy.cell, 1, not upper, "敌弓兵" if upper else "敌骑兵", g.RED, placed)
	for ally in g.game.armies[0]:
		_unit_label(g, ally.kind, ally.cell, 0, ally.kind == Lesson.PIKE, g.game.unit(ally.kind).name, g.BLUE, placed)
	if lesson.stage == "ready":
		g._text(g.UI.content_bounds(g.w).position.x + 8, y + 37, g.UI.CONTENT_WIDTH - 168, "阵型就绪，看看两路如何迎敌", 18)
		g._text(g.UI.content_bounds(g.w).position.x + 8, y + 65, g.UI.CONTENT_WIDTH - 168, "上路盾兵挡箭，弓兵抛射。下路长枪兵正面迎击骑兵", 14, g.DIM)
		_a_button(g, "lesson_start", Rect2(g.UI.content_bounds(g.w).end.x - 149, g.h - 59, 137, 50), "开始会战", true, true, 18)
		return
	var title = "点盾兵兵牌招募"
	var note = "也可以直接把兵牌拖到金框"
	match lesson.stage:
		"archer":
			title = "拖弓兵兵牌到盾兵身后"
			note = "让盾兵先接敌，给弓兵留出射击距离"
		"counter":
			title = "下路骑兵冲来，谁能拦住它？"
			note = "点兵牌招募或拖入金框，选错不扣金"
	var target = Lesson.FORMATION[lesson.stage]
	var purchased: bool = lesson.pending_company_id >= 0
	var guide = lesson.stage != "counter" or lesson.demo or purchased or g.gesture == "lesson_drag"
	if purchased:
		title = "拖动已招募的" + g.game.unit(target.kind).name + "到金框"
		note = "也可点部队再点金框，移位免费"
		if _tap_company_selected: title = "已选中，点金框部署"
	if g.gesture == "lesson_drag" and g.moved and _slot(g).grow(18).has_point(g.drag_point):
		title = "松手部署" + g.game.unit(target.kind).name
	for i in CARDS.size():
		var kind = CARDS[i]
		var card = Rect2(g.UI.content_bounds(g.w).end.x - 248 + 82 * i, y + 4, 76, 66)
		var chosen = kind == target.kind and guide
		g._recruit_card(card, kind, chosen, true, not purchased, false)
		g._text(card.position.x, y + 86, card.size.x, g.game.unit(kind).name, 14, g.GOLD if chosen else g.WHITE)
		if not purchased: g.buttons["lesson_pick_%d" % kind] = Rect2(card.position, Vector2(card.size.x, 87))
		if kind == target.kind:
			_placement(g, card, kind, target.cell, guide)
	g._text(g.UI.content_bounds(g.w).position.x + 8, y + 37, g.UI.CONTENT_WIDTH - 264, title, 18)
	g._text(g.UI.content_bounds(g.w).position.x + 8, y + 65, g.UI.CONTENT_WIDTH - 264, _hint if _mistake > 0 else note, 14, g.GOLD if _mistake > 0 else g.DIM)

func _observe(g) -> void:
	var sim = g.game.sim
	var review = lesson.stage == "review"
	var modern: bool = g.renderer.active(g)
	if not modern: g._text(g.w / 2 + 86, 28, 80, "演练结束" if review else "自动交战", 16, g.BLUE)
	var title = "上路看盾兵，下路看长枪兵"
	var note = "部队会自动迎敌。盾兵正面能挡住大部分普通箭"
	var side_x = g.w / 2 - 224
	if sim.blocks > 0:
		title = "盾兵已挡箭，注意下路的骑兵"
		if not modern: _label(g, Vector2(side_x, g.field.get_center().y - 78), "盾兵挡箭  %d 次" % sim.blocks, g.BLUE)
	var archers = g.game.fighter(g.game.armies[0][1].id)
	if archers.company.first >= 0 and not modern:
		_label(g, Vector2(side_x, g.field.get_center().y - 46), "弓兵开始抛射", g.BLUE)
	if sim.counters > 0:
		title = "长枪兵架枪反击，挡住了正面冲锋"
		note = "架枪能抵消冲锋加成，骑兵从侧后方进攻就能避开"
		if not modern: _label(g, Vector2(side_x, g.field.get_center().y + 64), "架枪反击  %d 次" % sim.counters, g.GREEN)
	if review:
		title = "盾在前，弓在后，长枪正面迎骑兵"
		note = "下一课换你指挥骑兵，绕到敌人背后再冲锋"
		if modern:
			_coach_card(g, title, "挡箭 %d 次 · 架枪反击 %d 次" % [sim.blocks, sim.counters], "lesson_next", "下一课")
			return
		_a_button(g, "lesson_next", Rect2(g.UI.content_bounds(g.w).end.x - 149, g.h - 59, 137, 50), "下一课", true, true, 18)
	if modern:
		_coach_card(g, title, "挡箭 %d 次 · 架枪反击 %d 次" % [sim.blocks, sim.counters] if sim.blocks > 0 or sim.counters > 0 else note)
		return
	var width = g.UI.CONTENT_WIDTH - (168 if review else 16)
	g._text(g.UI.content_bounds(g.w).position.x + 8, g.h - 40, width, title, 18)
	g._text(g.UI.content_bounds(g.w).position.x + 8, g.h - 15, width, note, 14, g.DIM)

func _deploy(g) -> void:
	if lesson.basics():
		var x_stats = g.w / 2 + 86
		g._text(x_stats, 17, 80, g.TIERS[g.game.tiers[0]], 14, g.BLUE)
		g._coin(Vector2(x_stats + 18, 30), 6)
		g._text(x_stats + 27, 36, 40, str(g.game.gold[0]), 16, g.GOLD)
		_formation(g)
		return
	var buy = lesson.stage == "buy"
	var y = g.field.end.y
	g.renderer._mobilization(g, y)
	var card = Rect2(g.w / 2 - 31, y + 9, 94, 76)
	var width = card.position.x - g.UI.content_bounds(g.w).position.x - 16
	var price = g.game.price(0, Lesson.RIDER_KIND)
	var title = "点下方「动员进阶」"
	var note = "解锁骑士，绕到敌军背后打出双倍伤害"
	if buy:
		title = "点兵牌招募骑士"
		note = "也可拖兵牌到金框，招募 %d 金" % price
		if lesson.pending_company_id >= 0:
			title = "拖动骑士到金框内"
			note = "调整位置无需再次付费"
		if _mistake > 0: note = _hint if not _hint.is_empty() else "请把部队放在金框内"
		_placement(g, card, Lesson.RIDER_KIND, Lesson.BUY_CELL, true)
	elif g.buttons.has("upgrade"):
		var glow = 0.55 + 0.45 * sin(lesson.elapsed * 5.0)
		g.draw_rect(g.buttons.upgrade.grow(3), Color(g.GOLD, glow), false, 2)
	g._text(g.UI.content_bounds(g.w).position.x + 8, y + 36, width, title, 17, g.WHITE)
	g._text(g.UI.content_bounds(g.w).position.x + 8, y + 63, width, note, 13, g.GOLD if _mistake > 0 else g.DIM)
	g._recruit_card(card, Lesson.RIDER_KIND, buy, buy, buy and lesson.pending_company_id < 0, false)
	if buy and lesson.pending_company_id < 0: g.buttons["lesson_card"] = card
	var x = card.end.x + 8
	var text_width = g.UI.content_bounds(g.w).end.x - x - 8
	g._text(x, y + 37, text_width, "金泉骑士", 16, g.GOLD)
	g._text(x, y + 62, text_width, "部署后自动开战" if buy else "动员精锐后可招募", 13, g.DIM)
	if g.dialog == "upgrade": g._modal()

func _time_label(tick: int) -> String:
	return "—" if tick < 0 else "%.1f秒" % (float(tick) / Lesson.Model.HZ)

func _anvil(g) -> void:
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var x := bounds.position.x
	var w := bounds.size.x
	if lesson.stage == "anvil":
		# Show the remaining issued path, including the final moving target.
		var rider = g.game.fighters[2].company
		if rider.alive > 0 and rider.routed < 0 and not rider.orders.is_empty():
			var path := PackedVector2Array([g.project(rider.center)])
			for order in rider.orders:
				path.append(g.project(order.destination(g.game.sim.army)))
			g.renderer.order_trail(g, path, true, 15, 15)
		if AT.mist(g):
			AT.rail(g,44)
			AT.rail(g,g.h - 68)
			AT.vgrad(g,Rect2(0,g.h-102,g.w,102),Color.TRANSPARENT,Color("19140fbb"))
		else:
			AT.Art.surface(g, g.UI.skin(g), Rect2(x, 0, w, 44), "panel")
			AT.Art.surface(g, g.UI.skin(g), Rect2(x, g.h - 68, w, 68), "panel")
		_a_button(g, "lesson_exit", Rect2(x + 4, 0, 84, 44), "主菜单")
		g._text(x + 96, 28, g.UI.header_end(g.w, bounds.end.x) - x - 100, "%s  ·  %.1f 秒  ·  2 倍速" % [Lesson.ANVIL_ROUTES[lesson.route], float(g.game.tick) / g.game.HZ], 16, g.GOLD)
		var units = g.game.sim.timeline.units
		g._text(x + 4, g.h - 39, w - 134, "敌骑打盾  %s     我骑打弓  %s" % [_time_label(units[5].front_hit), _time_label(units[2].cut)], 15)
		g._text(x + 4, g.h - 15, w - 134, "盾队溃灭  %s     我骑背冲  %s" % [_time_label(units[0].broken), _time_label(units[2].rear)], 15, g.GOLD)
		_a_button(g, "lesson_compare", Rect2(bounds.end.x - 122, g.h - 56, 114, 44), "快进至对比")
		return
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(0.02, 0.04, 0.08, 0.65))
	AT.Art.surface(g, g.UI.skin(g), Rect2(x, 56, w, 298), "panel")
	g._text(x + 8, 78, w - 16, "铁砧练习  ·  盾弓骑对枪弓骑", 19, g.GOLD)
	g._text(x + 8, 98, w - 16, "普通背冲造成双倍伤害，只有第二课会直接判敌军溃退", 14)
	g._text(x + 8, 117, w - 16, "点路线看前 30 秒或至战斗结束。横线表示期间未发生", 13, g.DIM)
	var columns := ["敌骑打盾", "盾队溃灭", "我骑打弓", "我骑背冲", "仍在打的盾兵"]
	var col := (w - 126.0) / columns.size()
	for i in columns.size():
		g._text(x + 118 + i * col, 138, col, columns[i], 13, g.GOLD)
	var y := 96
	for index in [0, 1, 3, 2]:
		y += 46
		_a_button(g, "lesson_route_%d" % index, Rect2(x + 8, y, 106, 44), Lesson.ANVIL_ROUTES[index], index == lesson.route)
		if not lesson.comparisons.has(index):
			var tip = ["直接锁敌枪，留意敌骑动向", "贴近侧翼交错，再锁敌弓", "绕过敌骑，观察盾队能撑多久", "多绕一点，看切弓能否打出背冲"][index]
			g._text(x + 118, y + 28, w - 126, tip, 14, g.DIM)
			continue
		var row = lesson.comparisons[index]
		for i in row.size():
			var value = "%d 人" % row[i] if i == 4 and row[i] >= 0 else _time_label(row[i])
			g._text(x + 118 + i * col, y + 28, col, value, 14)
	g._text(x + 8, 344, w - 16, "切弓时还有几名盾兵在打？只算近两秒出手、仍存活且未溃的盾兵", 12, g.DIM)
	_a_button(g, "lesson_exit", Rect2(x + 4, 9, 84, 44), "主菜单")

func draw(g) -> void:
	g._board()
	if lesson.stage in ["observe", "review"] and g.renderer.active(g):
		g.renderer._battle_header(g)
		g._battle_bar()
		_observe(g)
		return
	if lesson.stage in ["anvil", "compare"]:
		_anvil(g)
		return
	if lesson.stage in ["won", "lost"]:
		_result(g)
		return
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var y = g.field.end.y
	if AT.mist(g):
		AT.rail(g,44)
		AT.rail(g,y)
		AT.vgrad(g,Rect2(0,g.h-102,g.w,102),Color.TRANSPARENT,Color("19140fbb"))
	else:
		AT.Art.surface(g, g.UI.skin(g), Rect2(bounds.position.x, 0, bounds.size.x, 44), "panel")
		AT.Art.surface(g, g.UI.skin(g), Rect2(bounds.position.x, y, bounds.size.x, g.h - y), "panel")
	_a_button(g, "lesson_exit", Rect2(bounds.position.x + 6, 1, 82, 44), "跳过教学", false, true, 14)
	var half = minf(82, g.w / 2 - 254) if lesson.stage in ["upgrade", "buy"] else 82
	var chapter = "第一课  ·  布阵与克制" if lesson.basics() else "第二课  ·  骑兵背冲"
	var right : float = g.UI.header_end(g.w, bounds.end.x)
	var chapter_x: float = g.w / 2 - half
	if lesson.stage == "shield" and not pending:
		_a_button(g, "lesson_anvil", Rect2(bounds.position.x + 92, 1, 84, 44), "铁砧练习", false, true, 14)
		chapter_x = maxf(chapter_x, bounds.position.x + 178)
	g._text(chapter_x, 28, minf(g.w / 2 + half, right) - chapter_x, chapter, 17, g.GOLD)
	if right >= g.w / 2 + 204 or g.game.phase != "deploy":
		g.room.standard(g, g.pixels.factions[0], Vector2(right - 20, 3), 30)
	if g.game.phase == "deploy":
		_deploy(g)
		return
	_observe(g)

func _result(g) -> void:
	var x = g.w * 0.5
	var y = g.h * 0.5
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.80))
	var won = lesson.stage == "won"
	if won:
		AT.chamfer(g, Rect2(x - 242, y - 114, 484, 228), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		g._text(x - 200, y - 55, 400, "初战教学完成", 29, g.GOLD)
		AT.ornament(g, x, y - 39, 188, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
		g._text(x - 218, y - 10, 436, "布阵克制 · 动员招募 · 侧翼背冲", 15, g.GREEN)
		g._text(x - 218, y + 16, 436, "快速人机 · %d 回合 · %d 生命 · %d 金" % [g.options.QUICK_ROUNDS, g.options.QUICK_LIFE, g.options.AI_QUICK_GOLD], 16, g.GOLD)
		g._text(x - 218, y + 38, 436, "回合获胜削减对方生命，耗尽生命获胜", 13, g.DIM)
		_a_button(g, "lesson_anvil", Rect2(x - 208, y + 52, 190, 48), "继续练习铁砧")
		_a_button(g, "lesson_quick", Rect2(x - 8, y + 52, 216, 48), "开始人机对战", true)
		return
	AT.chamfer(g, Rect2(x - 242, y - 116, 484, 232), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x - 200, y - 82, 400, "演练结束  ·  可从骑兵冲锋重试", 15, g.GREEN)
	g._text(x - 200, y - 35, 400, "这次没能取胜", 26, g.GOLD)
	AT.ornament(g, x, y - 17, 188, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	g._text(x - 218, y + 15, 436, "让盾兵牵制正面，再从敌人背后冲锋。", 16)
	_a_button(g, "lesson_exit", Rect2(x - 206, y + 47, 200, 48), "主菜单")
	_a_button(g, "lesson_retry", Rect2(x + 6, y + 47, 200, 48), "重练一次", true)
