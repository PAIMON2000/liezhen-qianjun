extends RefCounted

const Marks = preload("res://src/field_marks.gd")
const OakFX = preload("res://src/oak_fx.gd")
const Pixels = preload("res://src/pixel_units.gd")

const DEFAULT_TEXT_COLOR = preload("res://src/pixel_ui.gd").LIGHT
const Model = preload("res://src/campaign_model.gd")
const BattleReview = preload("res://src/battle_review.gd")
const OpeningA = preload("res://src/opening_a.gd")
const ResultA = preload("res://src/result_a.gd")
const SettingsA = preload("res://src/settings_a.gd")
const SettingsDataA = preload("res://src/settings_data_a.gd")
const AT = preload("res://src/ui_a_theme.gd")
const FOOT_NEW = Color("b2c79a")
const FOOT_OLD = Marks.GOLD
const FOOT_ENEMY = Marks.RED

var march_dust = preload("res://src/march_dust.gd").new()
# A skin can register a foreground pass while drawing this frame's terrain.
var scenery_layer = null
var debug_view = preload("res://src/battle_debug.gd").new()

var ribbon = preload("res://src/battle_ribbon.gd").new()
var _route_detail := ""
var card_hint := ""
var card_hint_left := 0.0
var card_hint_point := Vector2.ZERO
var card_hint_phase := ""
static var _fog_texture: GradientTexture2D
var _contact_shadow: ImageTexture

func inscription(g, x: float, baseline: float, width: float, value: String, size: int, ink: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var face: Font = g.font
	text(g, x - 0.7, baseline, width, value, size, Color("160e08d9"), face, align)
	text(g, x + 1, baseline + 1, width, value, size, Color("1b110d"), face, align)
	text(g, x, baseline, width, value, size, ink, face, align)

func text(g, x: float, baseline: float, width: float, value: String, size: int = 14, color: Color = DEFAULT_TEXT_COLOR, face: Font = null, align := HORIZONTAL_ALIGNMENT_CENTER):
	var shadow := face == null and color.v > 0.6
	if not face: face = g.font
	if width <= 0 or value.is_empty(): return
	# Shape in screen pixels. Fit long names without changing the control or its neighbours.
	var pixel_size = maxi(1, roundi(size * g.scale.x))
	var available = maxi(1, floori(width * g.scale.x))
	if value.length() * pixel_size >= available:
		var measured = face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x
		if measured > available:
			pixel_size = maxi(1, floori(pixel_size * available / measured))
			while pixel_size > 1 and face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x > available:
				pixel_size -= 1
	var at = (Vector2(x, baseline) * g.scale).round()
	g.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE / g.scale)
	if shadow:
		g.draw_string(face, at + Vector2.ONE, value, align, available, pixel_size, Color(g.UI.INK, color.a))
	g.draw_string(face, at, value, align, available, pixel_size, color)
	g.draw_set_transform(Vector2.ZERO)

func panel(g, rect: Rect2, fill: Color, border: Color = Color.TRANSPARENT):
	g.UI.panel(g, rect, fill, border)

func show_card_hint(g, value: String, local: Vector2, card: Rect2) -> void:
	card_hint = value
	card_hint_left = 1.8
	card_hint_point = Vector2(local.x, card.position.y - 5)
	card_hint_phase = g.game.phase
	g.queue_redraw()

func tick_card_hint(g, delta: float) -> void:
	if card_hint_left <= 0.0: return
	if card_hint_phase != g.game.phase or g.dialog != "" or g.settings_open:
		card_hint_left = 0.0
	else:
		card_hint_left = maxf(0.0, card_hint_left - delta)
	if card_hint_left <= 0.0: g.queue_redraw()

func card_hint_box(g) -> Rect2:
	var bounds: Rect2 = g.UI.content_bounds(g.w, g.h).grow(-3)
	var width := minf(ceilf(AT.measure(g, card_hint, 14)) + 16, bounds.size.x)
	var size := Vector2(width, 24)
	var at := card_hint_point - Vector2(width / 2, size.y)
	return Rect2(at.clamp(bounds.position, bounds.end - size), size)

func draw_card_hint(g) -> void:
	if card_hint_left <= 0.0 or card_hint_phase != g.game.phase or g.dialog != "" or g.settings_open: return
	var box := card_hint_box(g)
	AT.Art.surface(g, g.UI.skin(g), box, "panel")
	inscription(g, box.position.x + 4, g.UI.text_baseline(box, 14), box.size.x - 8, card_hint, 14, g.WHITE)

func button(g, key: String, area: Rect2, title: String, primary = false, enabled = true, size = 15, tab = false, switching = false):
	if enabled: g.buttons[key] = area
	var down: bool = g.pressed_key == key and not g.moved
	if title in ["返回", "返回主菜单"] and not tab:
		back_button(g, key, area, title, size, enabled)
		return
	g.UI.button(g, area, primary, enabled, down, tab, title.is_empty())
	if title.is_empty(): return
	var ink: Color = g.UI.skin(g).accent if primary else g.WHITE
	if down: ink = Color.WHITE
	if not enabled: ink = Color("aaa699")
	if tab:
		inscription(g, area.position.x + 4, g.UI.text_baseline(area, size) + (1 if down else 0), area.size.x - 8, title, size, ink)
		return
	if switching:
		g.UI.bracket_label(g, area, title, size, ink, 1.0 if down else (0.55 if primary else 0.0), down, enabled)
	else:
		g.UI.action_label(g, area, title, size, ink, down, enabled)

# Brass back arrow and label centred as one group inside the button bounds.
func back_button(g, key: String, area: Rect2, label := "返回", size := 14, enabled := true) -> void:
	if enabled: g.buttons[key] = area
	var down: bool = enabled and g.pressed_key == key and not g.moved
	if down: g.draw_rect(area.grow(-2), Color("ffda89", 0.08))
	var drop := 2.0 if down else 0.0
	var icon_span := 22.0
	var gap := 6.0
	var room_w := maxf(8.0, area.size.x - icon_span - gap - 10.0)
	var text_w: float = g.UI.measure_label(g.font, g.scale.x, label, size, room_w)
	var total := icon_span + gap + text_w
	var left := maxf(area.position.x + 4.0, roundf(area.get_center().x - total * 0.5))
	ribbon.draw_icon(g, "back", Vector2(left + icon_span * 0.5, area.get_center().y + drop), down)
	var ink := (Color("ffe598") if down else Color("e8bc73")) if enabled else Color("aaa699")
	inscription(g, left + icon_span + gap, roundf(area.get_center().y + size * 0.34) + drop, room_w, label, size, ink, HORIZONTAL_ALIGNMENT_LEFT)

func settings_button(g, area: Rect2):
	_a_button(g, "settings", area, "")
	AT.ui_icon(g, "gear", area.get_center(), 17, AT.IVORY)
	if g.sound.muted:
		g.draw_rect(Rect2(area.end - Vector2(12, 13), Vector2(7, 7)), g.RED)

func page_title(g, x: float, y: float, width: float, title: String, back: String, label: String):
	var back_width := 92 if width < 720 else 108
	var book_width := 76 if width < 720 else 94
	back_button(g, back, Rect2(x, y, back_width, 44), label, 15)
	var guide := Rect2(x + back_width + 6, y, book_width, 44)
	_a_button(g, "book", guide, "兵种图鉴")
	var gear := Rect2(guide.end.x + 6, y, 44, 44)
	g._settings_button(gear)
	var cx := x + width / 2
	var half := minf(96, cx - gear.end.x - 8)
	g._text(cx - half, y + 29, half * 2, title, 22, g.GOLD)
	g.UI.divider(g, Vector2(cx, y + 41), half)
	g.UI.header_ornament(g, x + width, y + 22, minf(220, width / 2 - half - 20))

func draw_settings(g):
	g.buttons.clear()
	g.flags.clear()
	g.locators.clear()
	if g.settings_tab in ["data", "account"]:
		SettingsDataA.draw(g, g.w, g.h, g.ranks.sync.cloud != null, g.wipe_armed, g.wipe_message, g.ranks.sync.cloud_state == "paused", g.wipe_cloud_armed, g.settings_tab == "account")
	else:
		SettingsA.draw(g, g.sound, g._can_replay_lesson())

var disabled_tools: Dictionary = {}
var deploy_panels: Array[Rect2] = []

func panel_at(point: Vector2) -> bool:
	for area in deploy_panels:
		if area.has_point(point): return true
	return false

func disabled_tool_at(point: Vector2) -> bool:
	for area in disabled_tools.values():
		if area.has_point(point): return true
	return false

func draw(g):
	disabled_tools.clear()
	deploy_panels.clear()
	g.buttons.clear()
	g.flags.clear()
	g.locators.clear()
	g.draw_rect(Rect2(-g.position / g.scale, g.get_viewport_rect().size / g.scale), g.UI.skin(g).bg)
	g._draw_page()
	if g.dialog == "support": g.support.draw(g)
	if g.settings_open: g._draw_settings()
	if g.home.privacy_doc: g.home.draw_privacy_doc(g)
	if g.home.licenses_doc: g.home.draw_licenses_doc(g)
	if g.duel and (g.online_panel.opened or (g.duel.reconnecting != "" and g.duel.failed == "")):
		g.online_panel.draw(g)
	if g.tutorial.lesson and g.tutorial.lesson.stage == "charge":
		g.tutorial.draw_coach(g)
	if g.battle_resume:
		g.battle_resume.draw(g)
	debug_view.draw(g)
	AT.press_feedback(g)
	draw_card_hint(g)

func ensure_pixel_matchup(g) -> void:
	if g.pixels.factions == g.game.factions and g.pixels.teams.size() == 2 and g.pixels.poses.size() == 2: return
	g.pixels.matchup(g.game.factions[0], g.game.factions[1])

func compact_draft(_g) -> bool:
	return false

func deployment_tools(g) -> bool:
	return g.game.phase == "deploy" and not g._on_map() and not g.flow.replaying and not g.tutorial.lesson and not g.tutorial.uses_overlay() and not g.policies.editing and not g.policies.pending(g)

func draw_page(g):
	g._ensure_pixel_matchup()
	if g.tutorial.uses_overlay():
		g.tutorial.draw(g)
		return
	if g.home.notice_open:
		g.home.draw_notice(g)
		return
	if g._on_map():
		g.world.draw(g)
		return
	if g.duel and g.duel.failed != "":
		page_ground(g)
		g._text(0,g.h/2-30,g.w,"联机中断",22,g.GOLD)
		g._text(0,g.h/2+2,g.w,g.duel.failed,14)
		_a_button(g, "leave",Rect2(g.w/2-100,g.h/2+28,200,48),"返回主菜单",true)
		g.online_panel.button(g, Rect2(g.w / 2 - 100, g.h / 2 + 85, 200, 44))
		return
	if g.dialog in ["ranks", "honors", "history"]:
		page_ground(g)
	if g.dialog == "book":
		book_ground(g)
		g.book.draw(g)
		return
	if g.dialog == "ranks":
		g.ranks.draw(g)
		return
	if g.dialog == "honors":
		g.honors.draw(g)
		return
	if g.dialog == "daily":
		g.daily.draw(g)
		return
	if g.dialog == "history":
		g.archive.draw(g)
		return
	if g.game.phase == "opening":
		if g.room.active and g.home.mode != "ai": g.home.draw(g)
		elif g.room.active: g.room.draw(g)
		else: g._opening()
		if g.dialog == "policies": g.policies.details(g)
		return
	if g.policies.pending(g):
		g.policies.cards.draw(g)
		if g.dialog != "": g._modal()
		return
	if g.game.phase != "result" or g.in_result_hold() or g.round_break():
		g._board()
		g._header()
	if g.game.phase == "deploy" and not compact_draft(g) and g.dialog == "" and not g.policies.editing and not g.settings_open and not (g.duel and g.online_panel.blocks(g)):
		var left: float = g.UI.content_bounds(g.w).end.x - 72
		if deployment_tools(g): left -= 2 * ribbon.WIDTH + ribbon.COLUMN_GAP + 8
		var can_rotate: bool = g.game.supports_rotation and not (g.duel and g.duel.locked) and not g.policies.pending(g)
		if can_rotate and g.preview == g.NO_CELL:
			var chosen: Dictionary = g.game.find_company(g._my_side(), g.selected_id)
			can_rotate = not chosen.is_empty() and g.game.can_rotate_company(g._my_side(), chosen)
		var sparse: bool = g.input.drag_density(g) == 1
		if AT.mist(g):
			AT.Art.veil(g, Rect2(left,70,64,76),0.73)
			AT.Art.rule(g,left+6,107,52)
			if not can_rotate and not g.world and not g.duel and not g.tutorial.lesson:
				AT.tc(g,left+32,167,"选中后可用",11,AT.IVORY,true)
		_deploy_tool_a(g, "density", Rect2(left, 64, 64, 44), "阵型", can_rotate and not g.tutorial.lesson, sparse)
		_deploy_tool_a(g, "rotate", Rect2(left, 108, 64, 44), "旋转", can_rotate)
		if g.world and not g.game.supports_rotation:
			g._text(left - 10, 170, 150, "战役固定阵型与朝向", 11, g.DIM)
	if g.game.phase == "deploy": g._deploy_bar()
	elif g.game.phase == "battle":
		if g.flow.replaying: g.flow.replay_bar(g)
		else: g._battle_bar()
		stamina_pips(g)
	elif g.round_break():
		# Leave the battlefield visible while the reliable peer exchange completes.
		if g.duel and not g.in_result_hold():
			g._text(0, g.h - 32, g.w, "同步下一回合…", 13, g.GOLD)
	elif not g.in_result_hold(): g._result()
	if deployment_tools(g) and not compact_draft(g) and ribbon.available(g) and not g._dragging_card():
		var keys := []
		var active_keys := []
		var layout := battle_ribbon_layout(g)
		for key in layout:
			if key == "menu": continue
			g.buttons[key] = layout[key]
			keys.append(key)
		if g.deploy_flags_visible: active_keys.append("toggle_flags")
		if g.damage_marks_visible: active_keys.append("toggle_marks")
		if "chart_open" in g and g.chart_open: active_keys.append("mini_map")
		if g.battle_stats_open: active_keys.append("battle_stats")
		ribbon.draw(g, keys, active_keys, true)
	if battle_stats_available(g) and g.dialog == "" and not g.settings_open and not g._dragging_card() and not (g.duel and g.online_panel.blocks(g)):
		if g.game.phase == "deploy" and not deployment_tools(g) and not compact_draft(g):
			g.buttons["battle_stats"] = battle_stats_shortcut(g)
			ribbon.draw_item(g, "battle_stats", "统计", g.battle_stats_open)
		if g.battle_stats_open:
			_battle_stats(g)
	if g.game.phase == "result" and not g.in_result_hold() and g.dialog == "" and not g.settings_open and not _result_uses_a(g) and not g.flow.replaying:
		_a_button(g, "battle_stats", Rect2(g.w / 2 + 48, 12, 118, 40), "部队统计", false, true, 13)
	if g.dialog == "policies": g.policies.details(g)
	elif g.dialog == "reserve": g.options.prompt(g)
	elif g.dialog != "" and not g.settings_open: g._modal()



func page_ground(g) -> void:
	if AT.mist(g) and g.dialog in ["ranks","honors"]:
		AT.home_backdrop(g)
		AT.hanging(g,Rect2(g.w*0.5-280,-44,560,g.h+76))
	elif AT.mist(g) and (g.dialog in ["history","policies"] or g.policies.pending(g)):
		AT.reading_desk(g)
	else:
		AT.camp(g, 0.42)


func book_ground(g) -> void:
	if AT.mist(g): AT.reading_desk(g)
	else: AT.camp(g, 0.16)


func muster_field(g) -> void:
	const Grove = preload("res://skins/fort_foliage.gd")
	var screen := Rect2(0, 0, g.w, g.h)
	if "landscape" in g and g.landscape and g.landscape.fort_meadow:
		var ground: Texture2D = g.landscape.fort_meadow
		var crop: Rect2 = g.UI.cover_source(Rect2(Vector2.ZERO, ground.get_size()), screen.size)
		g.draw_texture_rect_region(ground, screen, crop, Color(1.17, 1.18, 1.0))
	else:
		g.draw_rect(screen, Color("899854"))
	Grove.grass(g, screen)
	# Fixed staggered groves keep the centre clear and never consume match RNG.
	for row in 5:
		for col in range(-1, ceili(g.w / 17.0) + 1):
			var x := col * 17.0 + (row % 2) * 9
			var edge := absf(2 * x / g.w - 1)
			var wave := sin(x * 0.052) * 7 + cos(x * 0.13) * 3
			var y := row * 13.0 + wave
			var kind := posmod(col + row * 7, Grove.LEAVES.size())
			var light := 0.73 + 0.1 * sin(col * 11 + row)
			Grove.tree(g, kind, Vector2(x, y - 46 + 96 * pow(edge, 5)), 36, light)
			Grove.tree(g, kind, Vector2(x, g.h + y - 5 - 97 * pow(edge, 6)), 37, light)
	field_shade(g)

func field_shade(g) -> void:
	var dark := Color("1c160ddc")
	var clear := Color("1c160d00")
	for end in [0, 1]:
		var y: float = g.h * end
		var mid: float = g.h * (0.49 if end == 0 else 0.53)
		g.draw_polygon(PackedVector2Array([Vector2(0,y), Vector2(g.w,y), Vector2(g.w,mid), Vector2(0,mid)]), PackedColorArray([dark, dark, clear, clear]))

func field_header(g, title: String, back: String, label: String, show_policies := false) -> void:
	g.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(g.w, 0), Vector2(g.w, 52), Vector2(0, 52)]), PackedColorArray([Color("1d130eb8"), Color("1d130eb8"), Color("1d130e00"), Color("1d130e00")]))
	var back_w: float = ribbon.item_width(g, label)
	g.buttons[back] = Rect2(6, 3, back_w, 44)
	var links := ["book", "policies", "settings"] if show_policies else ["book", "settings"]
	for i in links.size():
		g.buttons[links[i]] = Rect2(6 + back_w + 8 + i * (ribbon.WIDTH + 8), 3, ribbon.WIDTH, 44)
	ribbon.draw_item(g, back, label, false, "back")
	ribbon.draw(g, links, [])
	if g.sound.muted: g.draw_rect(Rect2(g.buttons.settings.position + Vector2(24, 28), Vector2(5, 5)), g.RED)
	if not title.is_empty():
		var last_end: float = g.buttons[links[-1]].end.x
		var title_left := last_end + 20
		var title_right: float = g.UI.header_end(g.w, g.w) - 10
		if title_right - title_left < 60:
			title_left = last_end + 8
			title_right = maxf(title_left + 40, g.UI.header_end(g.w, g.w) - 8)
		var px := maxi(1, roundi(23 * g.scale.x))
		var text_w: float = minf(g.font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x / g.scale.x, maxf(1.0, title_right - title_left))
		var center_x := clampf(g.w / 2, title_left + text_w / 2, title_right - text_w / 2)
		inscription(g, center_x - text_w / 2 - 2, 33, text_w + 4, title, 23, g.GOLD)

func opening(g):
	OpeningA.draw(g)


func _battle_flag(g, side: int, at: Vector2, width: float, away: bool) -> void:
	if away and g.world and g.world.r.ember and g.world.r.source >= 0:
		var enemy: int = g.world.r.enemy()
		if enemy >= 16:
			var height := width * 54.0 / 44.0
			g.world._local_flag(g, enemy, at + Vector2(0,height/2),height)
			return
	g.room.standard(g,g.pixels.factions[side],at,width,away)

func shield(g, x: float, side: int, y_offset := 0.0):
	if g.world and g.game.editing and side == 1: return
	var away: bool = side == 1 and g.pixels.factions[0] == g.pixels.factions[1]
	var life_visible: bool = not g.world and g.game.phase == "deploy" and not compact_draft(g)
	_battle_flag(g, side, Vector2(x, (3 if life_visible else 0) + y_offset), 23 if life_visible else 32, away)
	if life_visible:
		inscription(g, x - 16, 43, 32, str(g.game.life[side]), 13, g.pixels.inks[side])

func header_trim(g, left: float):
	var right = g.w - 44
	g.UI.divider(g, Vector2((left + right) / 2, 22), (right - left) / 2)

func army_count(g, side: int, x: float, width: float):
	var enemy = side != g._my_side()
	var show_points = enemy and not g.duel
	var count = ("%d人" if width < 85 else "  %d 人") % g.game.sim.counts[side]
	g._text(x, 18 if show_points else 27, width, ("敌方" if enemy else "我方") + count, 15, g.pixels.inks[side])
	if show_points:
		g._text(x, 36, width, "敌方体力 %d/%d" % [g.game.cp[side], g.game.command_limit(side)], 12, g.DIM)

# Keep hit areas independent of the small glyphs and labels on the field.
func field_link(g, key: String, area: Rect2, label: String, size := 14, floating := false, enabled := true) -> void:
	if enabled: g.buttons[key] = area
	var down: bool = enabled and g.pressed_key == key and not g.moved
	var ink: Color = g.GOLD if down else (Color("ffedcb") if enabled else g.DIM)
	if AT.mist(g) and key in ["speed","pause","reselect_army","undo_recent","cancel"] and not floating:
		if key == "pause" or down: AT.Art.ember(g,area.grow(-4))
		else: g.draw_rect(Rect2(area.position.x,area.position.y+8,1,area.size.y-16),AT.Art.HAIR)
	else:
		AT.button(g, area, false, not enabled, down)
	if floating:
		if down: g.draw_rect(area, Color(g.GOLD, 0.16))
		inscription(g, area.position.x + 2, area.get_center().y + size * 0.34, area.size.x - 4, label, size, ink)
		return
	if label != "" and g.UI.use_brackets(label):
		g.UI.action_label(g, area, label, size, ink, down, enabled)
		return
	if down: g.draw_rect(area, Color(g.GOLD, 0.16))
	if label != "":
		inscription(g, area.position.x + 2, area.get_center().y + size * 0.34, area.size.x - 4, label, size, ink)

func _shade(g, y: float, height: float, top := false) -> void:
	var dark := Color("251911ef") if g.game.phase == "battle" else Color(g.BG, 0.94)
	var light := Color(g.BG, 0.68) if top or g.game.phase == "deploy" else Color("25191100")
	var a := dark if top else light
	var b := light if top else dark
	g.draw_polygon(PackedVector2Array([Vector2(0, y), Vector2(g.w, y), Vector2(g.w, y + height), Vector2(0, y + height)]), PackedColorArray([a, a, b, b]))

func _caption(g) -> String:
	var caption = ("军团整编" if g.game.editing else "城邦会战") if g.world else "第 %d / %d 回合" % [g.game.round_no, g.game.cfg.rounds]
	if g.tutorial.lesson: caption = "布阵与克制" if g.tutorial.lesson.basics() else "骑兵背冲"
	elif g.flow.daily_active: caption = "每日残局"
	elif g.flow.replaying: caption = "回放 · 第 %d 回合" % g.game.round_no
	return caption

func planning_orders(g) -> bool:
	return g.game.phase == "battle" and g.paused and g.game.tick == 0 and g.options.standard_ai(g)

func pause_label(g) -> String:
	if planning_orders(g): return "开战"
	return "继续" if g.paused else "暂停"

func _stage(g) -> String:
	var deploy: bool = g.game.phase == "deploy"
	var stage = "聚焦我方" if g.deploy_overview else "查看全场"
	if g.game.phase == "result": stage = "会战结束"
	elif g.duel and not deploy:
		if g.duel.clock.epoch < 0: stage = "正在同步战场"
		elif g.duel.clock.prep_left > 0: stage = "准备指挥 · %d 秒" % ceili(g.duel.clock.prep_left / 30.0)
		else: stage = "实时交战  %.1f 秒" % (float(g.game.tick) / g.game.HZ)
	elif planning_orders(g):
		return "等待开战"
	elif not deploy:
		stage = ("已暂停" if g.paused or g.dialog != "" else "交战中") + "  %.1f 秒" % (float(g.game.tick) / g.game.HZ)
	if g.game.phase == "battle" and g.game.sim.overrun_seconds_left() >= 0:
		stage = "兵力悬殊 · %d 秒后判胜" % g.game.sim.overrun_seconds_left()
	elif g.game.phase == "battle" and g.game.sim.stalemate_seconds_left() <= 15:
		stage = "未接战 · %d 秒后结算" % g.game.sim.stalemate_seconds_left()
	return stage

func battle_score_bounds(g) -> Rect2:
	return Rect2(g.w / 2 - 182, 0, 364, 60)

const RIBBON_RIGHT_MARGIN := 6.0
# Stay below the top-right platform corner (56px) and above the bottom playback buttons (h - 58).
const RIBBON_BOTTOM_LIMIT := 62.0

func dragging_order(g) -> bool:
	return g.game.phase == "battle" and g.gesture == "unit" and g.moved

func battle_ribbon_layout(g) -> Dictionary:
	if g.tutorial.lesson:
		return {}
	if dragging_order(g): return {"menu": AT.menu_box(g)}
	var draft := deployment_tools(g)
	if draft and g._dragging_card(): return {"menu": AT.menu_box(g)}
	var keys := []
	if draft or not g.battle_tools_folded:
		if battle_stats_available(g): keys.append("battle_stats")
		if not g.flow.replaying and (draft or not g.duel): keys.append("book")
		if draft or g.policies.can_view(g): keys.append("policies")
		if "chart_open" in g:
			keys.append("toggle_flags")
			keys.append("mini_map")
		keys.append("toggle_marks")
	var toggle := "tools_unfold" if g.battle_tools_folded else "tools_fold"
	var edge: float = g.UI.content_bounds(g.w).end.x - RIBBON_RIGHT_MARGIN
	var bottom: float = g.h - RIBBON_BOTTOM_LIMIT
	var rects := {"menu": AT.menu_box(g)}
	rects.merge(ribbon.tool_grid(keys, edge, bottom - 44.0 - ribbon.ROW_GAP, 44.0))
	if not draft: rects[toggle] = Rect2(edge - ribbon.WIDTH, bottom - 44.0, ribbon.WIDTH, 44.0)
	return rects

func _battle_controls(g) -> Array:
	var layout: Dictionary = battle_ribbon_layout(g)
	var links := []
	for key in layout:
		links.append([key, layout[key], ribbon.LABELS.get(key, "")])
	return links

func _battle_obstacles(g, tight := false) -> Array:
	if g.game.phase != "battle" or (g.tutorial.uses_overlay() and not g.tutorial.uses_battle_hud()): return []
	var boxes := []
	if tight:
		# Let overhead text sit clear of the central banners and both side blocks.
		var cx: float = g.w / 2
		boxes.append(Rect2(cx - 104, 0, 208, 60))
		for side in 2:
			boxes.append(Rect2(cx - 182 if side == 0 else cx + 108, 0, 74, 56))
	else:
		boxes.append(battle_score_bounds(g))
	for link in _battle_controls(g): boxes.append(link[1])
	if battle_stats_available(g) and g.battle_stats_open: boxes.append(battle_stats_overlay_bounds(g))
	return boxes

func _battle_header(g) -> void:
	if AT.mist(g):
		AT.Art.veil(g, Rect2(g.w*0.5-230, 1, 400, 55), 0.83)
		AT.Art.rule(g, g.w*0.5-226, 52, 392)
	else:
		AT.vgrad(g, Rect2(0, 0, g.w, 78), Color(4/255.0, 12/255.0, 20/255.0, 0.90), Color(4/255.0, 12/255.0, 20/255.0, 0.0))
	var keys := []
	var active := []
	for link in _battle_controls(g):
		if link[0] == "menu":
			AT.menu(g, "menu", false, true)
			continue
		g.buttons[link[0]] = link[1]
		keys.append(link[0])
	if g.buttons.has("toggle_flags") and g.flags_visible: active.append("toggle_flags")
	if g.buttons.has("toggle_marks") and g.damage_marks_visible: active.append("toggle_marks")
	if "chart_open" in g and g.chart_open and g.buttons.has("mini_map"): active.append("mini_map")
	if g.battle_stats_open and g.buttons.has("battle_stats"): active.append("battle_stats")
	ribbon.draw(g, keys, active, true)
	var cx: float = g.w / 2
	for side in 2:
		var dir := 2 * side - 1
		var x := cx + dir * 82
		if g.duel:
			g._shield(cx + dir * (72 if g.w < 760 else 84), side)
		else:
			var away: bool = side == 1 and g.pixels.factions[0] == g.pixels.factions[1]
			_battle_flag(g, side, Vector2(x, 5), 40, away)
		var tx := cx - 155 if side == 0 else cx + 103
		var label := "我方" if side == g._my_side() else "敌方"
		var count: int = g.game.sim.counts[side]
		g._text(tx, 23, 52, "%s %d人" % [label, count], 13, Color("f0e2c5"))
		if not g.world:
			g._text(tx, 40, 52, "生命 %d" % g.game.life[side], 11, Color("f3d294"))
	g._text(cx - 46, 22, 92, _caption(g), 15, Color("f2d8a0"))
	g._text(cx - 46, 39, 92, _stage(g), 11, Color("cfc2a7"))

func header(g):
	if g.game.phase == "battle" or g.in_result_hold() or g.round_break():
		_battle_header(g)
		return
	if not g.world and not g.duel and not g.tutorial.lesson:
		_deploy_header_a(g)
		return
	_shade(g, 0, 52, true)
	var half := 52
	var view := Rect2(g.w / 2 - half, 1, half * 2, 41)
	var right: float = g.UI.header_end(g.w, g.UI.content_bounds(g.w).end.x)
	if AT.mist(g): AT.Art.veil(g, Rect2(g.w*0.5-230,0,400,56), 0.80)
	AT.menu(g, "menu", false, true)
	var links := [] if deployment_tools(g) else ["book"]
	if not deployment_tools(g) and g.game.policies_enabled: links.append("policies")
	for i in links.size():
		g.buttons[links[i]] = Rect2(g.w * 0.5 - 154, 1 + i * 29, 66, 27)
	ribbon.draw(g, links, [])
	# Draft and battle share canonical sides: host on the left, guest on the right.
	g._shield(view.position.x - 20, 0)
	g._shield(view.end.x + 20, 1)
	field_link(g, "deploy_view", view, "")
	g._text(view.position.x, 18, view.size.x, _caption(g), 14, g.GOLD)
	g._text(view.position.x, 36, view.size.x, _stage(g), 12, g.GREEN)
	var x := view.end.x + 38
	var span := minf(92, right - x)
	var detail := ""
	if g.duel: detail = "已锁定" if g.duel.other_locked else "布阵中"
	elif g.world: detail = g.world.r.sites[g.game.city if g.game.editing else g.world.r.dest][0]
	if g.world and not g.game.editing:
		# The enemy musters only as the battle starts. Show the garrison size
		# instead of a camera button that would pan to an empty field.
		var r = g.world.r
		var site: int = r.dest if r.owner[r.source] == r.player else r.source
		g._text(x, 27 if detail.is_empty() else 18, span, "敌阵 %d 队" % r.army[site].size(), 14, g.WHITE)
	elif not g.deploy_overview:
		var box := Rect2(x, 1, span, 41)
		field_link(g, "deploy_side", box, "")
		g._text(x, 27 if detail.is_empty() else 18, span, "看敌方" if g.deploy_shift < 0.5 else "看我方", 14, g.WHITE)
	if not detail.is_empty(): g._text(x, 36, span, detail, 12, g.DIM)
	if g.world: return
	for side in 2:
		var width := minf(80, right - view.end.x)
		var hp: float = width * g.game.life[side] / g.game.cfg.life
		var edge := view.position.x if side == 0 else view.end.x
		g.draw_rect(Rect2(edge - width if side == 0 else edge, 48, width, 2), g.LINE)
		g.draw_rect(Rect2(edge - hp if side == 0 else edge, 48, hp, 2), g.pixels.inks[side])


func _deploy_header_a(g) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	var mist := AT.mist(g)
	if mist:
		AT.Art.veil(g, Rect2(ox+90, 12, 400, 44), 0.79)
		AT.Art.rule(g, ox+94, 52, 392)
	else:
		AT.Art.surface(g, g.UI.skin(g), Rect2(ox+164, 12, 326, 44), "panel")
	AT.menu(g, "menu", false, true)
	var links := [["deploy_view",162,76,_stage(g)]]
	if not deployment_tools(g): links.append(["book",394,48,"图鉴"])
	var hidden: bool = not g.world and not g.duel and not g.tutorial.lesson and g.game.armies[1-g._my_side()].is_empty()
	if hidden:
		AT.tc(g, ox+266, 49, "敌阵隐藏", 10, AT.TITLE)
	if not g.deploy_overview:
		links.append(["deploy_side",238,56,"看敌方" if g.deploy_shift < 0.5 else "看我方"])
	if not deployment_tools(g) and g.game.policies_enabled: links.append(["policies",442,48,"国策"])
	for entry in links:
		var area := Rect2(ox+entry[1],12,entry[2],44)
		if hidden and entry[0] == "deploy_side":
			g.buttons[entry[0]] = area
			AT.tc(g, area.get_center().x, 29, entry[3], 12, AT.IVORY)
			continue
		if mist:
			g.buttons[entry[0]] = area
			AT.tc(g, area.get_center().x, 38, entry[3], 12, AT.IVORY)
			if entry[1] != 162: g.draw_rect(Rect2(area.position.x,24,1,19),AT.Art.HAIR)
		else:
			AT.labeled_button(g,entry[0],area,entry[3],false,true,12)
	g.draw_rect(Rect2(ox+294,24,1,19),AT.Art.HAIR)
	g._text(ox+299,30,90,_caption(g),12,AT.TITLE)
	for side in 2:
		var flag_x: float = 310.0 + ox + side * 44
		var away: bool = side == 1 and g.pixels.factions[0] == g.pixels.factions[1]
		AT.banner(g, int(g.pixels.factions[side]), flag_x, 31, 13, away)
		AT.tl(g, flag_x+10, 44, str(g.game.life[side]), 12, AT.IVORY, 25)


func _deploy_tool_a(g, key: String, area: Rect2, label: String, enabled: bool, active := false) -> void:
	if enabled:
		g.buttons[key] = area
	else:
		disabled_tools[key] = area
	var down: bool = enabled and g.pressed_key == key and not g.moved
	if AT.mist(g):
		if active or down: AT.Art.ember(g, area.grow(-3))
	else:
		AT.button(g, area, active or down, not enabled, down)
	AT.tc(g, area.get_center().x, area.get_center().y + 5, label, 13, AT.IVORY if enabled else AT.DISABLED_INK)

func unit_icon(g, rect: Rect2, kind: int, ink: Color) -> void:
	g.UnitIcons.draw(g, rect, g.game.unit(kind), ink)

func coin(g, point: Vector2, radius: float):
	ribbon.draw_icon(g, "gold", point, false, radius * 2.8)

# 结算页的“下一回合 +收入”主按钮：金币堆放在文字左侧，文字与图标整体居中。
func _coin_button(g, key: String, box: Rect2, label: String, enabled := true):
	if enabled: g.buttons[key] = box
	var down: bool = g.pressed_key == key and not g.moved
	g.UI.button(g, box, true, enabled, down)
	var ink: Color = g.UI.skin(g).accent if enabled else Color("aaa699")
	if down: ink = Color.WHITE
	var drop := 1.0 if down else 0.0
	var pixel := maxi(1, roundi(15 * g.scale.x))
	var text_width: float = g.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel).x / g.scale.x
	var icon_width := 25.0
	var gap := 5.0
	var total := text_width + icon_width + gap
	var left: float = box.get_center().x - total * 0.5
	g.UI.label_ornament(g, box, enabled, down)
	coin(g, Vector2(left + icon_width * 0.5, box.get_center().y - 3.0 + drop), 8.0)
	inscription(g, left + icon_width + gap, box.get_center().y + 5.0 + drop, text_width + 8.0, label, 15, ink, HORIZONTAL_ALIGNMENT_LEFT)

var _glint_time := 0.0
var _glint := 0.0

func tick_mobilization(g, delta: float) -> void:
	if not g.buttons.has("upgrade") or not g.game.can_upgrade(g._my_side()):
		_glint_time = 0.0
		_glint = 0.0
		return
	_glint_time = fmod(_glint_time + delta, 2.4)
	var glow := snappedf(smoothstep(0, 0.48, 0.48 - absf(_glint_time - 0.6)), 0.08)
	if glow != _glint:
		_glint = glow
		g.queue_redraw()

func projected_gold(g) -> int:
	if not g.options.standard_ai(g) or g.moving_id >= 0 or g.policies.editing: return -1
	var cell = g.hover_cell if g._dragging_card() else g.preview
	if cell == g.NO_CELL: return -1
	if g.game.placement_error(0, g.selected_kind, cell, -1, g.placement_rot, g.placement_density) != "": return -1
	return g.game.gold[0] - g.game.price(0, g.selected_kind)

func _mobilization(g, y: float, projected := -1) -> void:
	var me: int = g._my_side()
	var left: float = g.UI.content_bounds(g.w).end.x - 156.0
	if deployment_tools(g):
		left -= 2 * ribbon.WIDTH + ribbon.COLUMN_GAP + 8
		if g.duel: left = g.UI.content_bounds(g.w).position.x + 6
	if AT.mist(g) and not g.world and not g.duel and not g.tutorial.lesson:
		var area := Rect2(left-4, y-44, 154, 44)
		var cost: int = g.game.upgrade_cost(me)
		deploy_panels.append(area)
		if cost > 0: g.buttons["upgrade"] = area
		AT.Art.veil(g, area.grow_individual(0,-3,0,-3),0.81)
		AT.Art.rule(g,left-2,y-5,150)
		var split := left+63 if projected < 0 else left+80
		g.draw_rect(Rect2(split,y-33,1,22),AT.Art.HAIR)
		coin(g,Vector2(left+10,y-22),6)
		var money := str(g.game.gold[me]) if projected < 0 else "%d→%d" % [g.game.gold[me],projected]
		g._text(left+19,y-17,split-left-21,money,14,g.GOLD)
		var label := "动员 %d" % cost if cost > 0 else "动员满级"
		if projected < 0 and cost > g.game.gold[me]: label = "动员差 %d 金" % (cost-g.game.gold[me])
		if _glint > 0: AT.Art.rule(g,split+1,y-6,area.end.x-split-4,Color(AT.TITLE,_glint))
		g._text(split+2,y-17,area.end.x-split-8,label,13,AT.IVORY if g.game.can_upgrade(me) else g.DIM)
		return
	deploy_panels.append(Rect2(left+4, y-67, 148, 67))
	var text_x := left + 33.0
	var text_right := left + 152.0
	var number_w: float = g.UI.measure_label(g.font, g.scale.x, "0000金", 15, text_right - text_x)
	var label_w := text_right - text_x - number_w
	var budget_label := "国库可用·" if g.world else "当前预算·"
	if not g.world and not g.tutorial.lesson:
		if g.flow.daily_active: budget_label = "残局预算·"
		elif g.game.round_no == g.game.cfg.rounds: budget_label = "末轮预算·"
		else: budget_label = "余金可留·"
	var budget_w: float = g.UI.measure_label(g.font, g.scale.x, budget_label, 15, label_w)
	var budget_x := text_right - number_w - budget_w
	coin(g, Vector2(budget_x - 16, y - 53), 8)
	if projected >= 0:
		inscription(g, text_x, y - 48, text_right - text_x, "%d → %d 金" % [g.game.gold[me], projected], 15, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		inscription(g, text_x, y - 48, label_w, budget_label, 15, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		inscription(g, text_right - number_w, y - 48, number_w, "%d金" % g.game.gold[me], 15, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	if has_method("income_float"):
		call("income_float", g, text_right - number_w * 0.5, y - 48)
	var cost: int = g.game.upgrade_cost(me)
	if cost <= 0 or (g.duel and g.duel.locked):
		var locked_box := Rect2(left + 4, y - 38, 148, 38)
		g.UI.action_label(g, locked_box, "阵容已锁定" if g.duel and g.duel.locked else ("升本已满级" if g.world else "全军动员"), 14, Color("c8c2b4"), false, false)
		return
	var area := Rect2(left + 4, y - 38, 148, 38)
	g.buttons["upgrade"] = area
	var ready: bool = g.game.can_upgrade(me)
	var down: bool = g.pressed_key == "upgrade" and not g.moved
	AT.button(g, area, ready, not ready, down)
	if g.options.standard_ai(g) and cost > g.game.gold[me] and projected < 0:
		g.UI.action_label(g, area, "动员还差 %d 金" % (cost - g.game.gold[me]), 14, AT.DISABLED_INK, down, false)
		return
	var upgrade_label := "升本进阶 ·" if g.world else "动员进阶 ·"
	var upgrade_w: float = g.UI.measure_label(g.font, g.scale.x, upgrade_label, 14, label_w)
	var upgrade_x := text_right - number_w - upgrade_w
	var at := Vector2(upgrade_x - 16, area.get_center().y + (1.5 if down else 0.0))
	var glow := _glint if ready else 0.0
	var tint := Color.WHITE.lerp(Color(1.55, 1.43, 1.25), glow)
	ribbon.draw_icon(g, "upgrade", at, ready, 23, tint)
	var ink := (Color("ffda80") if ready else Color("c0c0c0")) if not down else Color.WHITE
	var baseline: float = g.UI.text_baseline(area, 14) + (1.0 if down else 0.0)
	inscription(g, text_x, baseline, label_w, upgrade_label, 14, ink, HORIZONTAL_ALIGNMENT_RIGHT)
	inscription(g, text_right - number_w, baseline, number_w, "%d金" % cost, 14, ink, HORIZONTAL_ALIGNMENT_RIGHT)
	if glow > 0:
		var star := at + Vector2(9, -7)
		g.draw_rect(Rect2(star - Vector2(3, 0.75), Vector2(6, 1.5)), Color("ffe485", glow))
		g.draw_rect(Rect2(star - Vector2(0.75, 4), Vector2(1.5, 8)), Color(Color.WHITE, glow))

func deploy_bar(g):
	var y = g.h - g._deploy_height()
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var left := bounds.position.x
	AT.Art.surface(g, g.UI.skin(g), Rect2(left, y, bounds.size.x, g.h - y), "panel")
	if AT.mist(g) and not g.duel and not g.policies.editing: AT.Art.rule(g,left+8,y+26,bounds.size.x-16)
	var projected := projected_gold(g)
	if not g.policies.editing: _mobilization(g, y, projected)
	if g.duel and g.duel.locked:
		g._text(0,y+37,g.w,"阵容已锁定   ·   等待对方",18,g.GOLD)
		g._text(0,y+63,g.w,"双方锁定后进入 15 秒指挥准备",14,g.DIM)
		return
	if g.policies.editing:
		g.policies.bar(g, y)
		return
	var me: int = g._my_side()
	var foe := 1 - me
	var info = g.game.unit(g.selected_kind)
	var company = g.game.find_company(me, g.selected_id)
	var action = "start"
	var title = "锁定阵容" if g.duel else "开始会战"
	if g.options.standard_ai(g): title = "进入战场"
	var editing = g.world and g.game.editing
	if editing: title = "解散军团" if not g.game.armies[me] and g.world.r.army[g.game.city] else "保存阵型"
	var size: Vector2i = g.game.deployment_tiles(g.selected_kind, g.placement_rot, g.placement_density)
	var summary = "%s  %d人  %d×%d  %s  移速%d" % [info.name,info.count,size.x,size.y,"疏阵·生命80%" if g.placement_density == 1 else "密阵",int(info.speed)]
	if info.reach > 26: summary += "  射程 %d" % g.game.effective_reach(me,g.selected_kind)
	var hint = "%s  ·  %s" % [summary,info.role]
	var secondary = ""
	var enabled = not g.game.armies[me].is_empty() or (editing and not g.world.r.army[g.game.city].is_empty())
	if g.world:
		hint = "%s · %d人 · 日费 %d · 拖空地平移"%[info.name,info.count,g.world.r.pay[g.selected_kind]]
	if g._dragging_card():
		hint = summary + "  ·  松手部署，点选后再点旋转"
		if g.options.standard_ai(g):
			hint = "拖到己方空地移位，拖出部署区取消" if g.moving_id >= 0 else "拖到己方空地招募，拖出部署区取消"
		enabled = false
	elif g.preview != g.NO_CELL:
		hint = summary + "  ·  点右侧「旋转」/「阵型」调整"
		secondary = "取消"
		action = "buy"
		title = "部署  −%d" % g.game.price(me,g.selected_kind)
		var error = g.game.placement_error(me,g.selected_kind,g.preview,-1,g.placement_rot,g.placement_density)
		enabled = error.is_empty()
		if not enabled: hint = error
	elif g.inspected_enemy >= 0 and not g.game.find_company(foe,g.inspected_enemy).is_empty():
		var kind = g.game.find_company(foe,g.inspected_enemy).kind
		info = g.game.unit(kind)
		hint = "敌方%s  ·  %d人  ·  %s" % [info.name, info.count, info.role]
		if info.reach > 26: hint += "  ·  射程 %d" % g.game.effective_reach(foe, kind)
	elif not company.is_empty():
		info = g.game.unit(company.kind)
		var company_size: Vector2i = g.game.deployment_tiles(company.kind, company.get("rot", 0), company.get("density", 0))
		hint = "%s  %d人  %d×%d · %s · 移速%d · %s" % [info.name, info.count, company_size.x, company_size.y, "疏阵·生命80%" if int(company.get("density", 0)) == 1 else "密阵", int(info.speed), info.role]
		if info.reach > 26: hint += "  ·  射程 %d" % g.game.effective_reach(me,company.kind)
		secondary = "取消"
		action = "sell"
		if company.get("preset",false):
			action = "preset_sell"
			title = "预设不可售"
			hint += "  ·  预设不可出售"
			enabled = false
		elif company.get("permanent",false):
			action = "undo_buy"
			title = "遣散"
			var value: int = g.game.sell_value(me, company)
			hint += " · 不退款" if value == 0 else " · 返还 %d 金" % value
			hint += " · 可拖动"
		elif company.round == g.game.round_no:
			action = "undo_buy"
			title = "撤销  +%d" % g.game.sell_value(me,company)
			hint += "  ·  可拖动"
			if g.game.can_rotate_company(me, company): hint += "  ·  再点旋转"
		else:
			title = "出售  +%d" % g.game.sell_value(me, company)
			hint += "  ·  位置锁定"
	if action == "start" and enabled and not editing and not (g.duel and g.duel.locked) and g.options.warning(g.game, me) != "":
		title = "锁定确认" if g.duel else "开战确认"
		if g.options.standard_ai(g): title = "确认布阵"
	if projected >= 0:
		var cost: int = g.game.upgrade_cost(me)
		var extra := "已满级" if cost <= 0 else ("招募后仍可动员" if projected >= cost else "招募后动员还差 %d 金" % (cost - projected))
		var tip := "拖出取消" if g._dragging_card() else "可调整阵型和朝向"
		if g.input.drag_density(g) == 1: tip = "疏阵 · 生命80%"
		hint = "%s · %s · %s" % [info.name, tip, extra]
	if g.notice_time > 0 and not g._dragging_card() and g.preview == g.NO_CELL: hint = g.notice
	var available = 174 if g.duel else bounds.size.x - (252 if g.world else 120)
	g._text(left+6, y+18, available, hint, 13, g.GOLD if g.notice_time > 0 or g.preview != g.NO_CELL else g.WHITE)
	g._text(bounds.end.x - 113 if g.duel else left+available+6, y+18, 107, "军团 %d / %d" % [g.game.armies[me].size(), g.game.company_limit(me)], 13, g.DIM)
	if g.world:
		var r = g.world.r
		var bill = r.upkeep(r.player) - r.wage(r.army[g.game.city]) + r.wage(g.game.roster())
		var net = r.income(r.player) - bill
		g._text(bounds.end.x-137, y+18, 132, "日费 %d  净%+d" % [bill, net], 12, g.GREEN if net >= 0 else g.RED)
	if editing and secondary == "": secondary = "退出"
	# Every recruit owns the same slot through preview, cancel, selection and sale.
	var action_width = 0 if g.duel else 166
	var cards = g.game.recruits(me)
	var step = (bounds.size.x-action_width-9) / cards.size()
	for slot in cards.size():
		var kind = cards[slot]
		var card = Rect2(left + 6 + step*slot, y+27, step-4, 61)
		if not g.duel and cards.size() == 8:
			var pitch: float = (bounds.size.x-168)/8
			card = Rect2(left+10+pitch*slot,y+30,pitch,56)
		if g.duel:
			# Use the full safe width for four columns. Actions stay in the row above.
			var columns = ceili(cards.size()/2.0)
			var row = slot / columns
			var count = mini(columns,cards.size()-row*columns)
			var pitch = (bounds.size.x-action_width-9)/count
			card = Rect2(left+6+pitch*(slot%columns),y+34+42*row,pitch-4,40)
		var chosen = g.selected_id < 0 and g.inspected_enemy < 0 and kind == g.selected_kind
		var unlocked = g.game.unlocked(me,kind)
		var affordable = unlocked and g.game.gold[me] >= g.game.price(me,kind) and g.game.armies[me].size() < g.game.company_limit(me)
		g._recruit_card(card, kind, chosen, unlocked, affordable, g.duel != null)
		g.buttons["kind_" + str(kind)] = card
	var secondary_box = Rect2(bounds.end.x-169, y+27, 53, 61)
	var action_box = Rect2(bounds.end.x-112, y+27, 106, 61)
	if not g.duel and cards.size() == 8:
		secondary_box = Rect2(bounds.end.x-158,y+30,44,56)
		action_box = Rect2(bounds.end.x-114,y+30,108,56)
	if g.duel:
		secondary_box = Rect2(left + 186, y - 12, 60, 44)
		action_box = Rect2(left + 250, y - 12, 106, 44)
	var cancel_key = "edit_cancel" if editing and secondary == "退出" else "cancel"
	var recent: Dictionary = g.options.recent_edit(g.game) if g.options.standard_ai(g) else {}
	if secondary != "":
		field_link(g, cancel_key, secondary_box, secondary, 14)
		if action == "undo_buy" and not recent.is_empty() and recent.label != "招募":
			var undo_box := Rect2(action_box.position, Vector2(51, 61))
			field_link(g, "undo_recent", undo_box, "", 14)
			AT.tc(g, undo_box.get_center().x, y + 53, "撤销", 13, AT.IVORY)
			AT.tc(g, undo_box.get_center().x, y + 71, recent.label, 11, AT.IVORY)
			action_box.position.x += 55
			action_box.size.x -= 55
			field_link(g, action, action_box, "", 14)
			AT.tc(g, action_box.get_center().x, y + 53, "退兵", 13, AT.IVORY)
			AT.tc(g, action_box.get_center().x, y + 71, "+%d金" % g.game.sell_value(me, company), 11, AT.IVORY)
			return
	elif enabled and action == "start" and not recent.is_empty():
		field_link(g, "undo_recent", secondary_box, "", 14)
		AT.tc(g, secondary_box.get_center().x, y + 53, "撤销", 13, AT.IVORY)
		AT.tc(g, secondary_box.get_center().x, y + 71, ("+%d金" % (recent.gold - recent.balance)) if recent.label == "招募" else recent.label, 11, AT.IVORY)
	elif action == "start" and enabled and g.options.standard_ai(g) and g.options.can_reselect(g.game):
		field_link(g, "reselect_army", secondary_box, "重选", 14)
	if AT.mist(g) and not g.duel and enabled and action == "start":
		g.buttons[action] = action_box
		AT.Art.ember(g,action_box.grow_individual(0,-9,-8,-9),0.26)
		var cx: float = action_box.get_center().x-4
		if title == "进入战场":
			AT.tc(g,cx,action_box.get_center().y-1,title,15,AT.Art.WARM_TEXT)
			AT.tc(g,cx,action_box.get_center().y+14,"进场后停止招募",10,AT.IVORY)
		else:
			AT.tc(g,cx,action_box.get_center().y+5,title,16,AT.Art.WARM_TEXT)
	elif enabled and action == "start" and title == "进入战场":
		_a_button(g, action, action_box, "", true, true, 15)
		var cx := action_box.get_center().x
		AT.tc(g, cx, y + 53, title, 15, AT.Art.INK)
		AT.tc(g, cx, y + 72, "进场后停止招募", 11, AT.Art.INK)
	else:
		_a_button(g, action, action_box, title, action != "sell", enabled, 15)


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)

func overview_centered(g) -> bool:
	return is_equal_approx(g.zoom, g.camera.battle_min_zoom(g)) and g.camera_pan.is_equal_approx(g.camera.overview_pan(g))

# Lower-left stamina diamonds use 13x13 pixel line-art on integer
# coordinates (no AA polygons/lines). Regen fills interior rows bottom-up in whole
# pixels instead of scaling a smaller diamond. Purely drawn so drags pass through.
const PIP_SPACING := 20.0
const PIP_RADIUS := Vector2(7, 7)
const PIP_OUTLINE_ROWS := [
	"......#......",
	".....###.....",
	"....##.##....",
	"...##...##...",
	"..##.....##..",
	".##.......##.",
	"##.........##",
	".##.......##.",
	"..##.....##..",
	"...##...##...",
	"....##.##....",
	".....###.....",
	"......#......",
]
const PIP_CORE_ROWS := [
	".............",
	".............",
	".............",
	"......#......",
	".....###.....",
	"....#####....",
	"...#######...",
	"....#####....",
	".....###.....",
	"......#......",
	".............",
	".............",
	".............",
]
# Interior inside the outline (Manhattan distance <= 4); spans rows 2..10 (9 rows).
const PIP_INNER_ROWS := [
	".............",
	".............",
	"......#......",
	".....###.....",
	"....#####....",
	"...#######...",
	"..#########..",
	"...#######...",
	"....#####....",
	".....###.....",
	"......#......",
	".............",
	".............",
]

func _draw_pip_rows(g, pos: Vector2, rows: Array, color: Color, min_row := 0, max_row := 13) -> void:
	var origin: Vector2 = pos - Vector2(6, 6)
	for y in range(maxi(0, min_row), mini(rows.size(), max_row)):
		var line: String = rows[y]
		var start := -1
		for x in 14:
			if x < 13 and line[x] == "#":
				if start < 0: start = x
			elif start >= 0:
				g.draw_rect(Rect2(origin + Vector2(start, y), Vector2(x - start, 1)), color)
				start = -1

func draw_stamina_pips(g, center: Vector2, limit: int, cp_now: int, ratio: float) -> void:
	var spacing := PIP_SPACING
	var span := float(limit - 1) * spacing
	var snapped_center := center.round()
	for i in limit:
		var pos: Vector2 = (snapped_center + Vector2(-span * 0.5 + i * spacing, 0)).round()
		_draw_pip_rows(g, pos, PIP_INNER_ROWS, Color("18222b"))
		if i < cp_now:
			_draw_pip_rows(g, pos, PIP_OUTLINE_ROWS, Color("ffd166"))
			_draw_pip_rows(g, pos, PIP_CORE_ROWS, Color("f2c23e"))
		else:
			_draw_pip_rows(g, pos, PIP_OUTLINE_ROWS, Color("536574"))
			if i == cp_now and cp_now < limit and g.game.stamina_enabled and ratio > 0.0:
				var filled := clampi(ceili(ratio * 9.0), 1, 9)
				_draw_pip_rows(g, pos, PIP_INNER_ROWS, Color("f2c23e"), 11 - filled, 11)

func stamina_pips(g) -> void:
	var me: int = g._my_side()
	var limit: int = g.game.command_limit(me)
	if limit <= 0: return
	var cp_now: int = mini(g.game.cp[me], limit)
	var ratio := clampf(float(g.game.cp_regen[me]) / Model.CP_REGEN_TICKS, 0.0, 1.0) if cp_now < limit else 0.0
	draw_stamina_pips(g, stamina_bounds(g).get_center(), limit, cp_now, ratio)

func battle_bar(g):
	var y = g.h-68
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var start := bounds.end.x - (120 if g.duel else 140)
	var me = g.duel.seat if g.duel else 0
	AT.Art.surface(g, g.UI.skin(g), Rect2(bounds.position.x, y, bounds.size.x, g.h - y), "panel")
	var f = g.game.fighter(g.inspected_enemy if g.inspected_enemy >= 0 else g.selected_id)
	var preview := dragging_order(g) and _route_detail != ""
	var guard: bool = not dragging_order(g) and g.input.can_guard(g, f)
	var extend: bool = guard or (not dragging_order(g) and g.input.can_pursue_route(g, f))
	var ground_route: bool = not dragging_order(g) and g.input.can_extend_route(g, f)
	if preview:
		AT.tl(g, bounds.position.x + 8, y + 44, g.attack_hint, 13, AT.IVORY, start - bounds.position.x - 14)
		AT.tl(g, bounds.position.x + 8, y + 61, _route_detail, 12, g.GOLD, start - bounds.position.x - 14)
	elif extend:
		var choosing: bool = g.input.picking_pursuit(g)
		var summary := "%s · 移动 %d 段后整队" % [f.company.name, f.company.orders.size()]
		var note := "拖路线末端续令 · 再耗 1 点"
		if guard:
			summary = "拖向敌军追击 · 迎击可架枪"
			note = "拖路线末端续令 · 每段 1 点" if ground_route else "迎击耗 1 点 · 出圈继续追击"
			var guarded: int = g.game.sim.guard_target(f.company)
			if guarded >= 0:
				var rider = g.game.sim.army[guarded]
				summary = ("架枪中 · " if f.company.braced and f.company.target == guarded else "迎击 · ") + rider.name
			if choosing:
				summary = "点选近战骑队 · 转正后架枪"
				note = "消耗 1 点体力 · 点空地取消"
			elif g.game.cp[me] <= 0:
				note = "迎击需要 1 点体力 · 回复中"
		elif choosing:
			summary = "点选敌军 · 到点后追击"
			note = "再耗 1 点体力 · 点空地取消"
		elif g.game.cp[me] <= 0:
			note = "追击还需 1 点体力 · 回复中"
		if g.notice_time > 0: note = str(g.notice)
		AT.tl(g, bounds.position.x + 8, y + 44, summary, 12, AT.IVORY, start - bounds.position.x - 124)
		AT.tl(g, bounds.position.x + 8, y + 61, note, 12, g.GOLD, start - bounds.position.x - 124)
		field_link(g, "route_append", Rect2(start - 108, y + 12, 100, 44), "取消选敌" if choosing else ("迎击骑队" if guard else "到点追击"), 14)
	elif ground_route:
		AT.tl(g, bounds.position.x + 8, y + 44, "%s · 移动 %d 段" % [f.company.name, f.company.orders.size()], 12, AT.IVORY, start - bounds.position.x - 14)
		AT.tl(g, bounds.position.x + 8, y + 61, "拖路线末端续令 · 每段 1 点", 12, g.GOLD, start - bounds.position.x - 14)
	elif g.options.standard_ai(g) and g.selected_id >= 0 and g.undo_orders.is_empty():
		AT.tl(g, bounds.position.x + 8, y + 41, "拖动这支部队下令", 13, AT.IVORY, 161)
		AT.tl(g, bounds.position.x + 8, y + 58, "拖向空地移动，拖向敌军攻击", 11, AT.MUTED, 161)
	elif g.options.standard_ai(g) and g.paused and not g.undo_orders.is_empty():
		AT.tl(g, bounds.position.x + 8, y + 43, "已下令 · 本次消耗 1 格体力", 12, AT.IVORY, 161)
		AT.tl(g, bounds.position.x + 8, y + 60, "开战前可撤回" if planning_orders(g) else "继续后不可撤回", 12, AT.MUTED, 161)
	else:
		AT.tl(g, bounds.position.x + 8, y + 41, "拖向空地移动，拖向敌军攻击", 12, AT.IVORY, 161)
		AT.tl(g, bounds.position.x + 8, y + 58, "每次下令消耗 1 格体力 · 轻点查看", 10, AT.MUTED, 161)
	var width := 196.0
	var left := bounds.position.x + 174.0
	if preview or extend or ground_route:
		pass # The drag preview spans both text columns.
	elif g.notice_time > 0:
		g._text(left, y + 39, width, g.notice, 13, Color("f2d8a0"))
	elif not f.is_empty() and (f.side == me or not f.company.concealed):
		var title = g.policy_field.NAMES.get(f.get("special", ""), g.game.unit(f.kind).name)
		var status = g._company_state(f)
		var hint = "%s%s  ·  %d / %d 人" % ["敌方" if f.side != me else "", title, f.company.alive, f.company.total]
		if g.policy_field.Actors.is_actor(f):
			hint = "%s%s  ·  生命 %d / %d" % ["敌方" if f.side != me else "", title,
				ceili(maxf(0, f.company.men[0].hp)), ceili(f.company.max_hp)]
		if status != "": hint += "  ·  " + status
		var detail = "士气 %d%%" % roundi(f.company.morale * 100.0)
		if f.company.ranged:
			detail += "  ·  射程 %d" % f.company.reach
		else:
			detail += "  ·  组织 %d" % roundi(f.company.organization)
		if f.get("special", "") == "saint": detail += "  ·  180 以内友军减伤 15%"
		if f.get("special", "") == "elephant": detail += "  ·  行进时造成范围冲击"
		var extra: String = g.attack_hint if f.side == me else ""
		var shift := 8 if extra != "" else 0
		g._text(left, y + 30 - shift, width, hint, 16, Color("f2d8a0"))
		g._text(left, y + 50 - shift, width, detail, 13, Color("d8c9ad"))
		if extra != "": g._text(left, y + 60, width, extra, 12, Color("e8bd7a"))
	elif planning_orders(g):
		g._text(left, y + 30, width, "可先下令，也可直接开战", 14, Color("f2d8a0"))
		g._text(left, y + 51, width, "开战前可撤回指令", 12, AT.MUTED)
	elif g.duel and g.duel.clock.prep_left > 0:
		var ready_hint := "可提前下令 · 双方准备后立即开战"
		if g.duel.clock.ready[me]: ready_hint = "已准备 · 等待对方或倒计时结束"
		elif g.duel.clock.ready[1-me]: ready_hint = "对方已准备 · 双方准备后立即开战"
		g._text(left, y + 39, width, ready_hint, 13, Color("f2d8a0"))
	if g.duel:
		var clock = g.duel.clock
		if clock.prep_left > 0:
			_a_button(g, "ready",Rect2(start,y+10,112,48),"已准备" if clock.ready[me] else "准备开战",true,clock.can_order() and clock.pending.is_empty())
		else:
			g._text(start,y+30,112,"实时同步",15,g.GREEN)
			g._text(start,y+49,112,"第 %d 步" % g.game.tick,12,g.DIM)
		return
	if g.tutorial.lesson:
		return
	if g.paused and not g.undo_orders.is_empty():
		field_link(g, "undo", Rect2(stamina_bounds(g).end.x + 10, y, 54, 30), "撤回", 13)
	field_link(g, "speed", Rect2(start,y+10,50,48), "%d×" % g.speed)
	field_link(g, "pause", Rect2(start+55, y+10, 79, 48), "")
	g.UI.icon(g, "play" if g.paused else "pause", Vector2(start+74, y+34), g.GOLD, 1.5)
	inscription(g, start+85, y+39, 40, pause_label(g), 15, g.GOLD)

func result(g):
	if _result_uses_a(g):
		ResultA.draw(g)
		return
	g.buttons.clear()
	page_ground(g)
	for side in 2:
		var x_flag: float = g.w / 2 + (2 * side - 1) * minf(278, g.w / 2 - 56)
		var away: bool = side == 1 and g.pixels.factions[0] == g.pixels.factions[1]
		_battle_flag(g, side, Vector2(x_flag, g.h / 2 - 66), 88, away)
	var x = g.w/2-200
	var y = g.h/2-119
	if g.flow.replaying:
		g.flow.replay_end(g)
		return
	g.flow.result_details(g, x, y)
	g.UI.divider(g, Vector2(g.w/2, y+80 if not g.world else y+102), 112)
	var winner = g.game.match_winner if g.game.match_over else g.game.outcome
	var me = g.duel.seat if g.duel else 0
	var title = "平局" if winner < 0 else ("我方胜利" if winner == me else "敌方胜利")
	if g.world:
		g._text(x,y+42,400,g.world.r.sites[g.world.r.dest][0]+"会战",17,g.DIM)
		g._text(x,y+86,400,title,27,g.GOLD)
		var recap = "双方按实际存活队伍原地休整"
		if winner >= 0:
			var r = g.world.r
			var loser = r.enemy() if winner == 0 else r.player
			var side = "敌方" if winner == 0 else "我方"
			var site = r.source if r.owner[r.source] == loser else r.dest
			var states = g.game.realm_result()
			var keep: int = states[1 if site == r.dest else 0].troops.size()
			if site == r.dest and r.owner.count(loser)==1:
				recap = side+"最后一座城邦失守"
			else:
				var home = r.capitals[loser]
				if home == site and site == r.dest:
					for j in r.owner.size():
						if j != site and r.owner[j] == loser:
							home = j
							break
				recap = "%s损失 %d 队，%d 队撤回%s"%[side,r.army[site].size()-keep,keep,r.sites[home][0]]
				if loser == r.player and keep < r.army[site].size():
					g._text(x, y + 151, 400, "战后可为伤兵补员 · 拒绝则带伤休整", 13, g.GOLD)
		g._text(x,y+129,400,recap,15)
		_a_button(g, "settle",Rect2(x+32,y+167,336,50),"返回大地图",true)
		return
	if g.flow.daily_active:
		g._text(x, y+29, 400, "每日残局   ·   " + g.daily.day_key, 15, g.DIM)
		g._text(x, y+69, 400, title, 28, g.GOLD)
		g._text(x, y+96, 400, "歼敌 %d 分 · 余兵 %d 分 · ×%d%%" % [g.daily.enemy_points, g.daily.survivor_points, g.daily.result_percent], 13, g.DIM)
		g._text(x, y+121, 400, "本次 %d 分   ·   今日最佳 %d 分" % [g.daily.score, g.daily.best], 18, g.GREEN)
		var note = "刷新今日最佳" if g.daily.record else "同一阵容，试试不同的军令"
		if not g.daily.storage_ok(): note = "存储不可用，成绩仅本次有效"
		g._text(x, y+143, 400, note, 14, g.DIM)
		_a_button(g, "daily_exit", Rect2(x+12, y+167, 116, 50), "主菜单", false, true, 15)
		_a_button(g, "daily_board", Rect2(x+142, y+167, 116, 50), "排行榜", false, true, 15)
		_a_button(g, "daily_retry", Rect2(x+272, y+167, 116, 50), "再次挑战", true, true, 15)
		return
	g._text(x,y+29,400,"对战结束" if g.game.match_over else "第 %d 回合结束" % g.game.round_no,15,g.DIM)
	g._text(x,y+69,400,title,28,g.GOLD)
	g._text(x,y+104,200,"我方  %d 生命  %d 胜" % [g.game.life[me],g.game.wins[me]],16,g.pixels.inks[me])
	g._text(x+200,y+104,200,"敌方  %d 生命  %d 胜" % [g.game.life[1-me],g.game.wins[1-me]],16,g.pixels.inks[1-me])
	if g.game.outcome < 0:
		g._text(x, y+139, 400, "本回合平局，双方生命不变", 15, g.DIM)
	else:
		var survivors = PackedStringArray()
		for tier in range(1, g.TIERS.size()):
			if g.game.survivors_by_tier.has(tier):
				survivors.append("%s × %d" % [g.TIERS[tier], g.game.survivors_by_tier[tier]])
		var victor = "我方" if g.game.outcome == me else "敌方"
		var loser = "敌方" if g.game.outcome == me else "我方"
		g._text(x, y+128, 400, "%s余兵    %s" % [victor, "  +  ".join(survivors)], 14, g.DIM)
		g._text(x, y+151, 400, "%s受到 %d 点伤害" % [loser, g.game.damage], 15, g.GOLD)
	var review := BattleReview.lines(g.game, me)
	var review_y: float = y + (288 if g.h < 500 else 300)
	for i in review.size():
		g._text(x - 18, review_y + i * 19, 436, review[i], 12, g.GREEN if i == 0 else g.DIM)
	var next_label = "下一回合   +%d 金" % g.game.next_income(me)
	if g.duel:
		_a_button(g, "leave",Rect2(x+16,y+167,109,50),"退出联机")
		var label = "返回主菜单" if g.game.match_over else next_label
		if not g.duel.verified: label = "等待双方核对战果"
		if g.waiting_next: label = "等待对方继续"
		var next_box := Rect2(x+134, y+167, 250, 50)
		if label == next_label:
			_coin_button(g, "next", next_box, label, g.duel.verified and not g.waiting_next)
		else:
			_a_button(g, "leave_end" if g.game.match_over else "next", next_box, label, true, g.duel.verified and not g.waiting_next)
		return
	if g.game.match_over:
		_a_button(g, "restart_final", Rect2(x+32, y+167, 336, 50), "再来一局", true)
	else:
		_coin_button(g, "next", Rect2(x+32, y+167, 336, 50), next_label)


func _result_uses_a(g) -> bool:
	return not g.flow.replaying


func battle_stats_available(g) -> bool:
	if g.in_result_hold() or g.tutorial.lesson or g.flow.replaying:
		return false
	if deployment_tools(g): return true
	if g.flow.has_previous_stats(g): return true
	if g.game.sim == null or not g.game.sim.has_method("company_stats"): return false
	if g.game.phase == "result": return true
	return g.game.phase in ["deploy", "battle"] and (g.options.standard_ai(g) or g.duel != null)


func battle_stats_shortcut(g) -> Rect2:
	if deployment_tools(g) or compact_draft(g): return battle_ribbon_layout(g).get("battle_stats", Rect2())
	if g.game.phase == "deploy":
		var edge: float = g.UI.content_bounds(g.w).end.x - 1.0
		return Rect2(edge - 72 - 74, 58, 74, 44)
	return battle_ribbon_layout(g).get("battle_stats", Rect2())


func battle_stats_overlay_bounds(g) -> Rect2:
	var left: float = g.UI.content_bounds(g.w).position.x + 4
	if g.game.phase == "deploy" and not g.flow.has_previous_stats(g): return Rect2(left, 58, 176, 106)
	return Rect2(left, 58, 176, 170 if g.game.phase == "result" else 208)


func battle_stat_rows(g) -> Array:
	if not battle_stats_available(g): return []
	if g.flow.has_previous_stats(g): return g.flow.last_round_stats
	if g.game.phase == "deploy" or g.game.sim == null: return []
	var rows: Array = g.game.sim.company_stats()
	if g.game.phase != "battle": return rows
	var me: int = g._my_side()
	# A concealed enemy unit cannot be inspected through the live chart.
	return rows.filter(func(row):
		return row.side == me or row.is_misc or not g.game.sim.army[row.index].concealed)


func _battle_stats(g) -> void:
	const UnitCounters = preload("res://src/unit_counters.gd")
	if g.game.phase == "deploy" and not g.flow.has_previous_stats(g):
		var empty_box := battle_stats_overlay_bounds(g)
		deploy_panels.append(empty_box)
		for key in g.buttons.keys():
			if Rect2(g.buttons[key]).intersects(empty_box): g.buttons.erase(key)
		AT.chamfer(g, empty_box, 4.0, Color(5/255.0, 15/255.0, 25/255.0, 0.88), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		_a_button(g, "battle_stats_close", Rect2(empty_box.position + Vector2(116, 4), Vector2(56, 44)), "收起", false, true, 13)
		g._text(empty_box.position.x + 4, empty_box.position.y + 32, 108, "部队统计", 14, AT.IVORY)
		g._text(empty_box.position.x + 4, empty_box.position.y + 65, 168, "暂无战斗记录", 13, AT.IVORY)
		g._text(empty_box.position.x + 4, empty_box.position.y + 84, 168, "会战后显示贡献统计", 12, AT.MUTED)
		return
	var rows: Array = battle_stat_rows(g)
	var me: int = g._my_side()
	var side: int = me if g.battle_stats_side == 0 else 1 - me
	var metric: String = g.battle_stats_metric
	var per_page := 3 if g.game.phase == "result" else 5
	var page_data := UnitCounters.rows_for_side(rows, side, g.battle_stats_page, per_page, metric)
	var items: Array = page_data.items
	var box := battle_stats_overlay_bounds(g)
	var row_h := 19.0
	var top := box.position.y + 65.0
	var count := maxi(1, items.size())
	var paging: bool = int(page_data.pages) > 1
	box.size.y = 65.0 + count * row_h + (46.0 if paging else 5.0)
	var x := box.position.x
	var y := box.position.y
	# The chart is an ordinary HUD overlay, not a modal. Only its own bounds
	# consume pointer input. Keep the rest of the battlefield live.
	deploy_panels.append(box)
	for key in g.buttons.keys():
		if Rect2(g.buttons[key]).intersects(box): g.buttons.erase(key)
	AT.chamfer(g, box, 4.0, Color(5/255.0, 15/255.0, 25/255.0, 0.88), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	_a_button(g, "stats_side_1" if g.battle_stats_side == 0 else "stats_side_0", Rect2(x + 4, y + 4, 54, 44), "我方 ↔" if g.battle_stats_side == 0 else "敌方 ↔", true, true, 12)
	_a_button(g, "stats_taken" if metric == "dealt" else "stats_damage", Rect2(x + 60, y + 4, 54, 44), "输出 ↔" if metric == "dealt" else "承伤 ↔", true, true, 12)
	_a_button(g, "battle_stats_close", Rect2(x + 116, y + 4, 56, 44), "收起", false, true, 13)
	var totals := UnitCounters.side_totals(rows, side)
	var round_no: int = g.game.round_no - (1 if g.game.phase == "deploy" else 0)
	var round_label := "%d回合%s · 合计 %d" % [round_no, "实时" if g.game.phase == "battle" else "战后", int(totals[metric])]
	g.renderer.text(g, x + 7, y + 61, box.size.x - 14, round_label, 11, AT.IVORY, null, HORIZONTAL_ALIGNMENT_LEFT)
	var maximum := 1
	for row in rows:
		maximum = maxi(maximum, int(row[metric]))
	if items.is_empty():
		g._text(x + 4, top + 13, box.size.x - 8, "暂无战斗记录", 12, AT.MUTED)
	for i in items.size():
		var r: Dictionary = items[i]
		var row_top := top + i * row_h
		var caption := str(r.get("name", ""))
		if not bool(r.get("is_misc", false)):
			var serial := 0
			var total := 0
			for other in rows:
				if other.side == side and other.name == caption:
					total += 1
					if other.index <= r.index: serial += 1
			if total > 1: caption += " · %d" % serial
		var value: int = int(r[metric])
		var ink: Color = AT.TITLE if int(page_data.page) == 0 and i == 0 else AT.IVORY
		g.renderer.text(g, x + 7, row_top + 11, 105, caption, 11, ink, null, HORIZONTAL_ALIGNMENT_LEFT)
		g.renderer.text(g, x + 112, row_top + 11, 57, str(value), 11, ink, null, HORIZONTAL_ALIGNMENT_RIGHT)
		var bar := Rect2(x + 7, row_top + 14, box.size.x - 14, 3)
		g.draw_rect(bar, Color("5a64634b"))
		bar.size.x *= float(value) / float(maximum)
		g.draw_rect(bar, g.pixels.inks[side] if metric == "dealt" else Color("d5ac6b"))
	if paging:
		var by := top + count * row_h + 2.0
		_a_button(g, "stats_prev", Rect2(x + 4, by, 52, 44), "上页", false, int(page_data.page) > 0, 12)
		_a_button(g, "stats_next", Rect2(x + 120, by, 52, 44), "下页", false, int(page_data.page) < int(page_data.pages) - 1, 12)
		g._text(x + 58, by + 27, 60, "%d/%d" % [int(page_data.page) + 1, int(page_data.pages)], 12, AT.MUTED)

func modal(g):
	g.buttons.clear()
	if g.dialog == "replay_menu":
		g.draw_rect(Rect2(0, 0, g.w, g.h), Color(0.01, 0.04, 0.07, 0.82))
		var cx: float = g.w * 0.5
		var cy: float = g.h * 0.5
		AT.chamfer(g, Rect2(cx-138, cy-110, 276, 220), 8, g.BG, AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		AT.tc(g, cx, cy-77, "回放菜单", 18, AT.IVORY)
		_a_button(g, "close", Rect2(cx-107, cy-62, 214, 44), "继续观看" if not g.paused else "返回回放", true)
		_a_button(g, "policies", Rect2(cx-107, cy-10, 214, 44), "查看国策", false, g.game.policies_enabled)
		_a_button(g, "replay_exit", Rect2(cx-107, cy+42, 214, 44), "退出回放")
		return
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.82))
	var x = g.w/2 - 210
	var show_exit = g.dialog == "menu" and not g.world and not g.duel
	var y = g.h/2 - (132 if show_exit else 104)
	var bottom: float = y + (258.0 if show_exit else 200.0)
	AT.chamfer(g, Rect2(x - 14, y - 18, 448, bottom - (y - 18)), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.ornament(g, g.w/2, y + 54, 200, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	if g.dialog == "menu":
		if g.duel:
			g._settings_button(Rect2(x + 10, y + 7, 44, 44))
		else:
			var sbox := Rect2(x + 10, y + 7, 74, 44)
			g.buttons["settings"] = sbox
			AT.button(g, sbox, false, false, g.pressed_key == "settings" and not g.moved)
			AT.ui_icon(g, "gear", Vector2(sbox.position.x + 17, sbox.get_center().y), 15.0, AT.ICON_GOLD)
			AT.tl(g, sbox.position.x + 31, sbox.get_center().y + 4, "设置", 12, AT.IVORY, 38)
	var title = "%s  对  %s" % [g.Pixels.NAMES[g.pixels.factions[0]],g.Pixels.NAMES[g.pixels.factions[1]]]
	var detail = "军备阶段出售次数不限，开战时双方补满兵力"
	var note = "每个移动目标消耗 1 点，暂停时可撤回新指令"
	if g.game.phase == "battle":
		detail = "拖动我方单位到敌军攻击，拖到空地移动，每次 1 点"
		note = "近战沿途自动攻击，远程锁定后进入射程就开火"
	var key = "restart"
	var action = "新对战"
	if g.duel:
		title = "双人联机"
		g.online_panel.button(g, Rect2(x + (60 if g.dialog == "menu" else 10), y + 7, 90, 44))
		detail = "每回合可提前下令，开战后双方实时指挥"
		note = "此菜单不会暂停对局，退出将结束联机"
		key = "leave"
		action = "退出联机"
	if g.world and g.game.editing and g.dialog in ["menu","disband"]:
		var disband = g.dialog == "disband"
		key = "edit_disband" if disband else "edit_cancel"
		action = "确认解散" if disband else "放弃修改"
		title = "解散这支军团？" if disband else "军团整编"
		detail = "解散不会退还招募费用" if disband else "拖动军团调整站位，拖动空地查看战场"
		note = "保存时扣除新兵费用，新增部队从次日开始维护"
	elif g.world and g.dialog in ["menu","restart"]:
		key = "forfeit" if g.dialog == "restart" else "restart"
		action = "确认弃战" if g.dialog == "restart" else "放弃此战"
		title = "确定放弃此战？" if g.dialog == "restart" else "城邦会战"
		if g.game.phase != "battle": detail = "开战时扣除国库招兵费用，胜利后保留阵型"
		note = "弃战按实际残部撤回首都，无重整金"
	elif g.dialog == "menu" and not g.duel:
		if g.tutorial.lesson:
			title = "骑兵背冲"
			key = "lesson_retry"
			action = "重练背冲"
		elif g.flow.daily_active:
			title = "每日残局"
			detail = "同日阵容固定，每次只打一回合"
			note = "挑战结束后保留今日最高分"
			action = "重新挑战"
		_a_button(g, "lesson_exit" if g.tutorial.lesson else "quit_campaign", Rect2(x + 18, y + 194, 384, 50), "退出到主菜单", false, true, 15)
	if g.dialog == "quit_campaign":
		title = "退出到主菜单？"
		detail = "本局的阵容和进度将清空"
		note = ""
		key = "confirm_home"
		action = "确认退出"
	elif g.dialog == "restart" and not g.world:
		title = "重新开始对战？"
		detail = "将清空本局的回合、阵容和金币"
		note = ""
		key = "restart_final"
		action = "重新开始"
	elif g.dialog == "upgrade":
		var me: int = g._my_side()
		var level = g.game.tiers[me] + 1
		var cost = g.game.upgrade_cost(me)
		title = ("势力升本  ·  " if g.world else "军团动员  ·  ") + g.TIERS[level]
		var names = PackedStringArray()
		var cheapest := 999999
		for kind in g.game.recruits(me):
			var unit = g.game.unit(kind)
			if unit.tier == level: cheapest = mini(cheapest, g.game.price(me,kind))
			if unit.tier == level: names.append("%s %d 金" % [unit.name,g.game.price(me,kind)])
		detail = "解锁  " + "  ·  ".join(names)
		var remaining = g.game.gold[me] - cost
		if remaining < 0:
			note = "升本需 %d 金，还差 %d 金。招募费用另计。" % [cost, -remaining] if g.world else "动员需 %d 金，还差 %d 金。招募费用另计。" % [cost, -remaining]
		elif not g.game.can_upgrade(me):
			note = "国库不足以支付升本，请先攒钱。" if g.world else "动员后余款不足以招募，请先部署一队。"
		else:
			note = "升本花费 %d 金，剩余 %d 金。招募费用另计。" % [cost, remaining] if g.world else "动员花费 %d 金，剩余 %d 金。招募费用另计。" % [cost, remaining]
		key = "confirm_upgrade"
		action = "确认升本" if g.world else "确认动员"
		if not g.world and g.game.can_upgrade(me) and not names.is_empty():
			note = "动员 %d 金，余 %d 金 · 含首队新兵最低 %d 金" % [cost,remaining,cost+cheapest]
			if remaining < cheapest:
				note += "，还差 %d 金" % (cheapest-remaining)
				action = "仅动员"
		if g.tutorial.lesson and g.tutorial.lesson.stage == "upgrade":
			var rider = g.tutorial.lesson.RIDER_KIND
			var rider_price: int = g.game.price(me, rider)
			detail = "动员 %d 金 → 余额 %d 金" % [cost, remaining]
			note = "再招募%s %d 金，剩 %d 金" % [g.game.unit(rider).name, rider_price, remaining - rider_price]
			action = "确认动员 %d 金" % cost
	elif g.dialog == "sell":
		var me: int = g._my_side()
		var company = g.game.find_company(me,g.selected_id)
		title = "出售%s？" % g.game.unit(company.kind).name
		detail = "返还 %d 金" % g.game.sell_value(me, company)
		note = ""
		key = "confirm_sell"
		action = "确认出售"
	g.renderer.text(g, x + 12, y + 39, 396, title, 20, Color("f2d8a0"), null, HORIZONTAL_ALIGNMENT_CENTER)
	g.renderer.text(g, x + 12, y + 82, 396, detail, 14, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	g.renderer.text(g, x + 12, y + 110, 396, note, 13, AT.MUTED, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	var back := "返回"
	if g.dialog == "menu" and g.game.phase == "battle" and not g.duel:
		back = ("返回战场" if g.game.tick == 0 else "返回暂停画面") if g.paused else "继续战斗 · %s×" % g.speed
	_a_button(g, "close", Rect2(x + 18, y + 134, 186, 50), back, g.dialog == "menu")
	_a_button(g, key, Rect2(x + 216, y + 134, 186, 50), action, key == "leave" or g.dialog != "menu", g.dialog != "upgrade" or g.game.can_upgrade(g._my_side()))

func terrain(g):
	var view = g._view_rect()
	var outer = g.game.BATTLEFIELD
	var middle = g.game.board
	var arena = Rect2(g.project(outer.position),g.project(outer.end)-g.project(outer.position))
	var playable = arena.intersection(view)
	g.draw_rect(playable,Color("354d43"))
	var visible = Rect2(g.project(middle.position), middle.size * g._battle_scale()).intersection(view)
	if visible.has_area():
		g.draw_rect(visible,Color("405c4f"))
	var tile = Vector2(192, 128) * maxf(g._battle_scale(), 0.2)
	var start = g.project(middle.position).posmodv(tile)
	var zoom_factor: float = g.deploy_zoom if g.game.phase == "deploy" else g.zoom
	for x in range(-1,ceili(g.w/tile.x)):
		for y in range(-1,ceili(g.h/tile.y)):
			var origin = start + Vector2(x,y)*tile
			for point in [Vector2(0.14,0.37),Vector2(0.52,0.87),Vector2(0.87,0.19)]:
				var grass = origin + point*tile
				if not view.has_point(grass): continue
				var s = clampf(zoom_factor*0.85,0.8,2.3)
				g.draw_rect(Rect2(grass,Vector2(3,1)*s),Color("233f3960"))
				g.draw_rect(Rect2(grass-Vector2(s,s),Vector2(1,1.5)*s),Color("b5c77a59"))
				g.draw_rect(Rect2(grass-Vector2(-s,s*2),Vector2(1,2)*s),Color("b5c77a59"))
	# The fine grid continues past the original deployment zone.
	for i in range(1,32):
		var p = g.project(outer.position + outer.size * i / 32.0)
		var line = Color("b3d8c628") if i in [12,20] else Color("b3d8c60d")
		if p.x > 0 and p.x < g.w:
			Marks.grid_line(g, Vector2(p.x, playable.position.y), Vector2(p.x, playable.end.y), line)
		if p.y > view.position.y and p.y < view.end.y:
			Marks.grid_line(g, Vector2(playable.position.x, p.y), Vector2(playable.end.x, p.y), line)
	var mid = g.project(middle.get_center()).x
	if mid > 0 and mid < g.w:
		Marks.dashed_edge(g, Vector2(mid, playable.position.y), Vector2(mid, playable.end.y), Color("a7c2b3"), 0.24)
	# Continue the grass beyond the line, with a darker wash on non-playable land.
	var shade = Color("09171b80")
	for x in [arena.position.x,arena.end.x]:
		if x <= view.position.x or x >= view.end.x: continue
		var left = x == arena.position.x
		g.draw_rect(Rect2(0 if left else x,view.position.y,x if left else g.w-x,view.size.y),shade)
	for y in [arena.position.y,arena.end.y]:
		if y <= view.position.y or y >= view.end.y: continue
		var top = y == arena.position.y
		g.draw_rect(Rect2(playable.position.x,view.position.y if top else y,playable.size.x,y-view.position.y if top else view.end.y-y),shade)

func boundary(g, a: Vector2,b: Vector2):
	Marks.dashed_edge(g, a, b, Marks.RANGE_GOLD, 0.44)

# Each ray ends at the farthest intersection with a living shooter's range.
# A facing direction clips the outline to the formation's forward sector.
func range_outline(g, center: Vector2, offsets: PackedVector2Array, reach: float, facing := Vector2.ZERO) -> PackedVector2Array:
	var ring = PackedVector2Array()
	var sector = facing.length_squared() > 0
	var steps = 64 if sector else 128
	for i in range(steps + 1 if sector else steps):
		var angle = facing.angle() + (float(i) / steps - 0.5) * g.RANGE_ARC if sector else TAU * i / steps
		var ray = Vector2.from_angle(angle)
		var farthest = 0.0
		for offset in offsets:
			var side = offset.cross(ray)
			var chord = reach*reach - side*side
			if chord >= 0:
				farthest = maxf(farthest,offset.dot(ray)+sqrt(chord))
		ring.append(g.project(center + ray*farthest))
	return ring

func show_range(g, center: Vector2, offsets: PackedVector2Array, reach: float, side: int, ready = true, facing := Vector2.ZERO, emphasized = true):
	if offsets.is_empty(): return
	var polygon := PackedVector2Array()
	if facing.length_squared() > 0: polygon.append(g.project(center))
	polygon.append_array(g._range_outline(center, offsets, reach, facing))
	var top: float = maxf(55.0, g.field.position.y)
	var bottom: float = g.field.end.y - 3.0
	if g.game.phase == "battle":
		var stamina: Rect2 = stamina_bounds(g)
		if stamina.has_area(): bottom = minf(bottom, stamina.position.y - 3.0)
	if bottom <= top: return
	var clip := PackedVector2Array([Vector2(0, top), Vector2(g.w, top), Vector2(g.w, bottom), Vector2(0, bottom)])
	Marks.range_surface(g, polygon, Marks.RANGE_GOLD if side == 0 else Marks.RANGE_RED, ready, emphasized, clip)

func _passive_ranges(g, pending: Vector2i) -> void:
	var me: int = g._my_side()
	for side in 2:
		var selected = g.inspected_enemy if side != me else g.selected_id
		for company in g.game.armies[side]:
			if company.id == selected or (side == me and company.id == g.moving_id and pending != g.NO_CELL): continue
			var reach = g.game.effective_reach(side,company.kind)
			var rot := int(company.get("rot", 0))
			var density := int(company.get("density", 0))
			if reach > 26:
				var facing = Vector2.RIGHT if side == 0 else Vector2.LEFT
				g._show_range(g.game.center(side,company.kind,company.cell,rot,density),g.game.formation_offsets(company.kind,rot,density,side),reach,side,true,facing,false)

func deploy_range(g, pending: Vector2i):
	if not compact_draft(g): _passive_ranges(g, pending)
	var me: int = g._my_side()
	var kind = g.selected_kind
	var side = me
	var rot: int = g.input.drag_rot(g) if pending != g.NO_CELL else g.placement_rot
	var density: int = g.input.drag_density(g) if pending != g.NO_CELL else g.placement_density
	if pending == g.NO_CELL:
		side = (1 - me) if g.inspected_enemy >= 0 else me
		var company = g.game.find_company(side,g.inspected_enemy if side else g.selected_id)
		if company.is_empty(): return
		kind = company.kind
		pending = company.cell
		rot = int(company.get("rot", 0))
		density = int(company.get("density", 0))
	var reach = g.game.effective_reach(side,kind)
	if reach > 26:
		var facing = Vector2.RIGHT if side == 0 else Vector2.LEFT
		g._show_range(g.game.center(side,kind,pending,rot,density),g.game.formation_offsets(kind,rot,density,side),reach,side,true,facing)

func battle_range(g):
	var f = g.game.fighter(g.inspected_enemy if g.inspected_enemy >= 0 else g.selected_id)
	if f.is_empty() or (f.side != g._my_side() and f.company.concealed) or f.company.routed >= 0: return
	var c = f.company
	if f.get("special", "") == "saint":
		g._show_range(c.center, PackedVector2Array([Vector2.ZERO]), g.policy_field.AURA, f.side)
		return
	if not c.ranged: return
	var offsets = PackedVector2Array()
	var center = g._company_pos(f)
	for m in c.men:
		if m.hp > 0: offsets.append(g._man_pos(m)-center)
	g._show_range(center,offsets,c.reach,f.side,c.skirmish or (not c.fallback and c.evade_ticks == 0 and c.safe_ticks == 0),c.axis)

func landing_marks(g, sim):
	if not g.damage_marks_visible: return
	var marked = []
	for shot in sim.missiles:
		var radius = sim.army[shot.unit].splash
		if radius <= 0: continue
		if marked.any(func(item): return item.side == (shot.unit < sim.split) and item.point.distance_squared_to(shot.goal) < radius * radius * 0.36): continue
		marked.append({"side":shot.unit < sim.split,"point":shot.goal})
		var tint = Marks.RANGE_GOLD if shot.unit < sim.split else Marks.RANGE_RED
		var p = g.project(shot.goal)
		var axes = Vector2.ONE * radius * g._battle_scale()
		# Four separated perimeter ticks preserve the true warning radius.
		for direction in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
			var edge: Vector2 = p + direction * axes
			var length := clampf(axes.x * 0.14, 1.0, 3.0)
			var ink := Color(tint, 0.48 + 0.38 * shot.progress(sim.tick))
			Marks.edge(g, edge - direction.orthogonal() * length, edge + direction.orthogonal() * length, ink, ink.a)


func soldier_scale(g):
	return 0.81

func unit_scale(g) -> float:
	var world_scale: float = g._deploy_scale() if g.game.phase == "deploy" else g._battle_scale()
	return world_scale * Pixels.FIELD_CELL_WORLD / (2.0 * Pixels.FIELD_EXTENT) * g._soldier_scale()

# Units draw all the way to the bottom window edge in battle; command bar text,
# pips and buttons render on top instead of hiding units in a reserved band.
func unit_view(g) -> Rect2:
	if (g.game.phase == "battle" or g.in_result_hold()) and not g.flow.replaying:
		return Rect2(0, 0, g.w, g.h)
	return g.field

static func _get_fog_texture() -> GradientTexture2D:
	if _fog_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.34, 0.7, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.58), Color(1, 1, 1, 0.2), Color(1, 1, 1, 0)])
		_fog_texture = GradientTexture2D.new()
		_fog_texture.gradient = gradient
		_fog_texture.fill = GradientTexture2D.FILL_RADIAL
		_fog_texture.fill_from = Vector2(0.5, 0.5)
		_fog_texture.fill_to = Vector2(0.5, 0.0)
		_fog_texture.width = 128
		_fog_texture.height = 128
	return _fog_texture

func _fog_band(g, edge_a: Vector2, edge_b: Vector2, inward: Vector2, depth: float, strength: float, ink := Color("172c32")) -> void:
	var steps := 10
	for i in steps:
		var t0 := float(i) / steps
		var t1 := float(i + 1) / steps
		var a0 := pow(1.0 - t0, 1.8) * strength
		var a1 := pow(1.0 - t1, 1.8) * strength
		var q0 := edge_a + inward * depth * t0
		var q1 := edge_b + inward * depth * t0
		var q2 := edge_b + inward * depth * t1
		var q3 := edge_a + inward * depth * t1
		g.draw_polygon(PackedVector2Array([q0, q1, q2, q3]), PackedColorArray([
			Color(ink, a0), Color(ink, a0), Color(ink, a1), Color(ink, a1)]))

func _fog_edge_puffs(g, edge_a: Vector2, edge_b: Vector2, inward: Vector2, depth: float, seed: float) -> void:
	var tex := _get_fog_texture()
	var length := edge_a.distance_to(edge_b)
	if length < 4.0: return
	# Scale the original fog texture with the projected edge, so its puffs
	# don't spill across the whole battlefield in the tactical overview.
	var puff_scale := clampf(depth / 115.0, 0.2, 1.0)
	var count := maxi(1, ceili(length / (115.0 * puff_scale)))
	var screen := Rect2(0, 0, g.w, g.h)
	for i in count + 1:
		var t := float(i) / maxf(float(count), 1.0)
		var wave := sin(float(i) * 2.37 + seed)
		var drift := sin(float(i) * 4.91 + seed * 1.7)
		var base := edge_a.lerp(edge_b, t)
		var dark_size := Vector2(290.0 + wave * 45.0, 250.0 + drift * 35.0) * puff_scale
		var dark_center := base + inward * (depth * 0.1 + wave * 20.0 * puff_scale)
		var dark_box := Rect2(dark_center - dark_size / 2, dark_size)
		if screen.intersects(dark_box):
			g.draw_texture_rect(tex, dark_box, false, Color("20383f", 0.68))
		var mist_size := Vector2(235.0 + drift * 38.0, 185.0 + wave * 28.0) * puff_scale
		var mist_center := base + inward * (depth * 0.34 + drift * 24.0 * puff_scale)
		var mist_box := Rect2(mist_center - mist_size / 2, mist_size)
		if screen.intersects(mist_box):
			g.draw_texture_rect(tex, mist_box, false, Color("8ea8a3", 0.17))

func minimap_fog(g, box: Rect2) -> void:
	_fog_band(g, box.position, Vector2(box.end.x, box.position.y), Vector2.DOWN, 11.0, 0.85)
	_fog_band(g, Vector2(box.position.x, box.end.y), box.end, Vector2.UP, 11.0, 0.85)
	_fog_band(g, box.position, Vector2(box.position.x, box.end.y), Vector2.RIGHT, 11.0, 0.85)
	_fog_band(g, Vector2(box.end.x, box.position.y), box.end, Vector2.LEFT, 11.0, 0.85)

func war_fog_depth(g) -> float:
	var scale: float = g._deploy_scale() if g.game.phase == "deploy" else g._battle_scale()
	return clampf(g.camera.FOG_EDGE_DEPTH * scale, 24.0, 300.0)

func war_fog(g) -> void:
	var outer: Rect2 = g.game.BATTLEFIELD
	var arena := Rect2(g.project(outer.position), g.project(outer.end) - g.project(outer.position))
	var depth := war_fog_depth(g)
	var solid := Color("172c32")
	var screen := Rect2(0, 0, g.w, g.h)
	var visible := arena.intersection(screen)
	if not visible.has_area():
		g.draw_rect(screen, solid)
		return
	# Match the opaque exterior to the start of the gradient. Clip the
	# four strips without overlapping them or crossing the visible corners.
	for box: Rect2 in [
		Rect2(0, 0, g.w, visible.position.y),
		Rect2(0, visible.end.y, g.w, g.h - visible.end.y),
		Rect2(0, visible.position.y, visible.position.x, visible.size.y),
		Rect2(visible.end.x, visible.position.y, g.w - visible.end.x, visible.size.y)]:
		if box.has_area(): g.draw_rect(box, solid)
	var tl := arena.position
	var tr := Vector2(arena.end.x, arena.position.y)
	var bl := Vector2(arena.position.x, arena.end.y)
	var br := arena.end
	# Anchor the clouds to the actual field edges rather than the viewport.
	# Their spacing stays stable as the player pans across the world.
	var edges := []
	for edge in [[tl, bl, Vector2.RIGHT, 1.1], [tr, br, Vector2.LEFT, 2.7],
		[tl, tr, Vector2.DOWN, 4.2], [bl, br, Vector2.UP, 5.9]]:
		var bounds := Rect2(edge[0], edge[1] - edge[0]).grow(depth * 1.6)
		if not bounds.intersects(screen): continue
		edges.append(edge)
		_fog_band(g, edge[0], edge[1], edge[2], depth, 1.0, solid)
	# All clouds sit above all gradients so perpendicular edges don't clip
	# their soft silhouettes at the corners.
	for edge in edges:
		_fog_edge_puffs(g, edge[0], edge[1], edge[2], depth, edge[3])

func building_areas(g, features) -> void:
	if features == null or not dragging_order(g): return
	var view := unit_view(g)
	var cursor: Vector2 = g.unproject(g.drag_point)
	for wall: Rect2 in features.WALLS:
		var area: Rect2 = features.blocked_area(wall)
		var box := Rect2(g.project(area.position), g.project(area.end) - g.project(area.position))
		var visible := box.intersection(view)
		if not visible.has_area(): continue
		var active := area.has_point(cursor)
		var ink := Color("ff8b70") if active else Color("db9b78")
		g.draw_rect(visible, Color("b64f38", 0.28 if active else 0.12))
		# Clip only the original edges; the edge of the viewport is not a wall.
		for x in [box.position.x, box.end.x]:
			if x >= view.position.x and x <= view.end.x:
				g.draw_line(Vector2(x, visible.position.y), Vector2(x, visible.end.y), Color("35231c", 0.8), 3)
				g.draw_line(Vector2(x, visible.position.y), Vector2(x, visible.end.y), ink, 1)
		for y in [box.position.y, box.end.y]:
			if y >= view.position.y and y <= view.end.y:
				g.draw_line(Vector2(visible.position.x, y), Vector2(visible.end.x, y), Color("35231c", 0.8), 3)
				g.draw_line(Vector2(visible.position.x, y), Vector2(visible.end.x, y), ink, 1)

func board(g):
	g._panel(g.field, Color("293936"))
	if g.game.phase == "deploy":
		g._terrain()
		g._grid()
		war_fog(g)
		return
	var sim = g.game.sim
	var base_pan: Vector2 = g.camera_pan
	g.camera_pan += g.effects.projectiles.offset(g)
	scenery_layer = null
	g._terrain()
	g.policy_field.ground(g)
	march_dust.draw(g)
	if g.game.phase == "battle":
		g._battle_range()
		g._landing_marks(sim)
	var unit_scale = g._unit_scale()
	var view_tick: float = g.camera.render_tick(g)
	var strikes = []
	var defenses = []
	var hit_sparks: Array = []
	var soldiers = []
	var residue = g.effects.projectiles.residue
	var residue_view := unit_view(g)
	var heads := {}
	for m in sim.men:
		if sim.army[m.unit].concealed and g.game.fighters[m.unit].side != g._my_side(): continue
		var world_pos: Vector2 = g._man_pos(m)
		var p = g.project(world_pos)
		if not residue_view.has_point(p): continue
		var age: int = sim.tick - m.died
		if m.hp <= 0 and age >= g.Pixels.Frames.FALL_TICKS:
			var dead_special: String = g.game.fighters[m.unit].get("special", "")
			if dead_special != "" and dead_special != "mirage" and age < sim.hz * 4:
				g.draw_line(p - Vector2(2, 1), p + Vector2(2, 1), Color("101a1bb0"), 1.5)
			continue
		var f = g.game.fighters[m.unit]
		var holding: bool = g.in_result_hold()
		var pose_tick: int = g.result_pose_tick() if holding else sim.tick
		var tint = Color.WHITE
		if m.hp <= 0:
			tint = residue.CORPSE_TINT if residue.retained(m) else Color(0.85, 0.82, 0.82, 1.0 - float(age) / g.Pixels.Frames.FALL_TICKS)
		elif f.company.routed >= 0: tint = Color(0.96, 0.94, 0.92, 0.84)
		var concealed_own: bool = m.hp > 0 and f.company.concealed and f.side == g._my_side()
		if concealed_own:
			tint = Color(tint.r * 0.78, minf(1.0, tint.g * 1.06), tint.b * 0.86, 0.5)
		var extent = g.Pixels.FIELD_EXTENT * unit_scale
		if not holding and m.hp <= 0 and age >= 4 and age < 11:
			OakFX.draw(g,"fall",p+Vector2.DOWN*extent*0.45,extent,(age-4)/7.0)
		var view_offset: Vector2 = g.effects.soldier_view_offset(g, f, m, extent, view_tick, holding)
		p += view_offset
		var left = g.effects.facing_left(m, f.company, f.side)
		var pose = g.effects.stable_pose(m, f.company, pose_tick, sim.men, holding)
		var special_actor: bool = f.has("special") and g.policy_field.Actors.is_actor(f) and m.hp > 0
		var height: float = g.policy_field.Actors.extent_for(f.special, extent) if special_actor else extent
		var depth_y: float = p.y
		if scenery_layer != null and m.hp > 0:
			# Only units admitted by the visibility and viewport filters above can
			# affect scenery. Use the same final point as the animated sprite.
			depth_y = scenery_layer.place_unit(g, soldiers, p, f.kind, height, m.id)
			if concealed_own:
				tint = scenery_layer.concealed_tint
		if m.hp > 0 and (g.game.phase == "battle" or holding):
			heads[f.id] = minf(heads.get(f.id, INF), p.y - height * 0.55)
		var draw_soldier: Callable
		if special_actor or g.game.policies_enabled:
			draw_soldier = g.policy_field.paint.bind(g, f, m, p, tint, extent, left, pose)
		else:
			draw_soldier = g.pixels.paint.bind(g, p, f.kind, f.side, extent, left, tint, pose)
		# Corpses stay under living feet; inspected actors draw last so a lone
		# flag bearer does not vanish behind a whole opposing company.
		var layer := 0 if m.hp <= 0 else (2 if special_actor and (f.id == g.selected_id or f.id == g.inspected_enemy) else 1)
		soldiers.append([layer, depth_y, m.id, draw_soldier])
		if m.hp > 0 and not special_actor:
			_ground_shadow(g, p, f.kind, extent, tint.a, left)
		if not holding and m.hp > 0 and (sim.tick-m.blocked_at < 3 or sim.tick-m.trampled_at < 4):
			defenses.append([m, view_offset])
		if not holding and m.hp > 0 and view_tick - float(m.hit) >= 0.0 and view_tick - float(m.hit) < 3.0:
			hit_sparks.append([m, p, extent, f.company.armor >= 3.0])
		var release: bool = (f.company.ranged or f.company.kind == "thrower") and not m.swing_bash
		var swing_window := 3 if release else (6 if f.company.kind == "rider" and not m.swing_bash else 4)
		if OakFX.strike_key(f,m.swing_bash) in ["guard","knight"] and not m.swing_bash:
			swing_window += 2
		if not holding and sim.tick - m.swing < swing_window and m.hp > 0 and f.company.routed < 0:
			# Cannon and musket flashes are already tied to the launch event.
			if not release or f.company.kind not in ["musket", "cannon"]:
				strikes.append(m)
	g.effects.draw_ground(g, sim, unit_scale)
	residue.draw_ground(g, sim, residue_view, g.Pixels.FIELD_EXTENT * unit_scale)
	if scenery_layer != null:
		scenery_layer.queue_props(g, soldiers, view_tick)
	preload("res://src/wildlife_view.gd").queue(g, soldiers, view_tick, g.Pixels.FIELD_EXTENT * unit_scale)
	soldiers.sort_custom(g._compare_soldier_draw)
	for soldier in soldiers:
		soldier[3].call()
	# Keep both sides' contact cues visible when their front ranks overlap.
	g.effects.begin_strikes()
	for m in strikes:
		g.effects.draw_strike(g, g.game.fighters[m.unit], m, unit_scale)
	for entry in defenses:
		var m = entry[0]
		var f = g.game.fighters[m.unit]
		var left = g.effects.facing_left(m, f.company, f.side)
		OakFX.defense(g,m,g.project(g._man_pos(m))+entry[1],g.Pixels.FIELD_EXTENT*unit_scale,-1 if left else 1,view_tick)
	for sp in hit_sparks:
		_draw_hit_sparks(g, sp[0], sp[1], sp[2], view_tick, sp[3])
	_draw_missiles(g, sim)
	if g.game.policies_enabled: g.policy_field.events(g)
	g.effects.projectiles.draw(g)
	residue.draw_smoke(g, sim, residue_view, g.Pixels.FIELD_EXTENT * unit_scale, view_tick)
	g.effects.projectiles.draw_damage_ranges(g)
	if dragging_order(g): building_areas(g, sim.features)
	g.camera_pan = base_pan
	if g.tutorial.uses_overlay() and not g.tutorial.uses_battle_hud():
		if g.game.phase == "battle": g.effects.draw(g, heads)
		if g.game.phase == "battle" and g.game.policies_enabled: g.policy_field.weather(g)
		return
	if g.flags_visible or g.tutorial.uses_battle_hud():
		var visible := []
		for f in g.game.fighters:
			if f.company.alive <= 0 or (f.side != g._my_side() and f.company.concealed): continue
			var anchor: Vector2 = g.project(g._company_pos(f))
			if not unit_view(g).has_point(anchor): continue
			visible.append(f)
		var fold := flag_level(g)
		# Draw focused markers last, including when a melee collapses into a single point.
		for focused in [false, true]:
			for f in visible:
				if (f.id == g.selected_id or f.id == g.inspected_enemy) != focused: continue
				flag(g, f, fold)
	if g.game.phase == "battle": g._place_locators()
	if g.game.phase == "battle": g.effects.draw(g, heads)
	g.attack_hint = ""
	_route_detail = ""
	var current = g.game.fighter(g.selected_id)
	if not current.is_empty(): g._draw_orders(current)
	for id in g.locators: g._draw_locator(g.game.fighter(id),g.locators[id])
	war_fog(g)
	if g.game.phase == "battle" and g.game.policies_enabled: g.policy_field.weather(g)

# Pure view-only flinch / strike lunge shared with battle_feedback so effects
# anchored to a soldier use the exact same drawn position. Never touches m.pos.
func _hit_view_offset(tick: float, m, extent: float) -> Vector2:
	return preload("res://src/battle_feedback.gd").hit_view_offset(tick, m, extent)

func _swing_motion_offset(g, m, company, extent: float, view_tick: float) -> Vector2:
	return preload("res://src/battle_feedback.gd").swing_motion_offset(g, m, company, extent, view_tick)

func _draw_hit_sparks(g, m, at: Vector2, extent: float, view_tick: float, armored: bool) -> void:
	var age: float = view_tick - float(m.hit)
	if age < 0.0 or age >= 3.0:
		return
	var f: Dictionary = g.game.fighters[m.unit]
	var policy = g.game.sim.policy
	var protected_now: bool = policy != null and policy.oak_guarded(g.game.sim,m,f.side)
	var key := "ward" if protected_now else ("armor" if armored else "soft")
	OakFX.draw(g,key,at-m.face*extent*0.13,extent,age/3.0,-1 if m.face.x>=0 else 1)

# Draw only the confirmed flight paths, using the same interpolation as the troops.
func _draw_missiles(g, sim) -> void:
	if sim.missiles.is_empty(): return
	var arc_scale := clampf(g.zoom, 0.38, 1.65)
	var density: float = g.scale.x
	for shot in sim.missiles:
		var c = sim.army[shot.unit]
		var progress: float = g._missile_progress(shot)
		if progress == 0 and c.kind in ["cannon", "musket"]: continue
		var source: Vector2 = g.project(shot.origin)
		var delta: Vector2 = g.project(shot.goal) - source
		var heavy: bool = c.splash > 0 or c.kind == "cannon"
		var arc := 0.0 if shot.straight else (30.0 if heavy else 15.0) * arc_scale
		var p := source + delta * progress
		p.y -= sin(progress * PI) * arc
		if not unit_view(g).has_point(p): continue
		p = (p * density).round() / density
		# The short streak follows the visible arc tangent, including at its crest.
		var tangent := delta - Vector2(0, cos(progress * PI) * PI * arc)
		var speed := tangent.length()
		var axis := tangent / speed if speed > 0.0 else Vector2.ZERO
		var fighter: Dictionary = g.game.fighters[shot.unit]
		OakFX.missile(g,fighter,shot,p,axis,progress,g.Pixels.FIELD_EXTENT*g._unit_scale())

# Snap the center-to-company ray to the nearest free slot around the viewport.
# Allow 40 companies around the 640×360 viewport even with the minimap open.
func reserved_overlay(g):
	return Rect2()

func stamina_bounds(g) -> Rect2:
	if g.game.phase != "battle": return Rect2()
	var limit: int = g.game.command_limit(g._my_side())
	if limit <= 0: return Rect2()
	var width = (limit - 1) * PIP_SPACING + 2 * PIP_RADIUS.x
	var y: float = g.h - (83 if g.flow.replaying else 54)
	return Rect2(g.UI.content_bounds(g.w).position.x + 8, y - PIP_RADIUS.y, width, 2 * PIP_RADIUS.y)

# Visit the outer grid first. Where the map or standards cover an edge,
# use inner rows without ever recycling a slot assigned to another unit.
func _locator_slots(g, rim: Rect2) -> PackedVector2Array:
	var obstacles := _battle_obstacles(g)
	obstacles.append_array(g.flags.values())
	obstacles.append(Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE))
	if g._reserved_overlay().has_area(): obstacles.append(g._reserved_overlay())
	if stamina_bounds(g).has_area(): obstacles.append(stamina_bounds(g))
	var cols := floori(rim.size.x / 33)
	var rows := floori(rim.size.y / 33)
	var slots := PackedVector2Array()
	var inner := PackedVector2Array()
	for x in cols + 1:
		for y in rows + 1:
			var depth := mini(mini(x, cols - x), mini(y, rows - y))
			if depth > 1 and y != 2: continue
			var point := rim.position + rim.size * Vector2(x, y) / Vector2(cols, rows)
			var blocked := false
			for box in obstacles:
				if box.grow(20).has_point(point):
					blocked = true
					break
			if blocked: continue
			if depth == 0: slots.append(point)
			else: inner.append(point)
	slots.append_array(inner)
	return slots

func place_locators(g):
	g.locators.clear()
	if not g.flags_visible: return
	var rim = g.field.grow(-21)
	var slots := PackedVector2Array()
	var initialized := false
	for f in g.game.fighters:
		if f.company.alive <= 0 or (f.side != g._my_side() and f.company.concealed): continue
		var pos = g.project(g._company_pos(f))
		if unit_view(g).has_point(pos): continue
		if not initialized:
			slots = _locator_slots(g, rim)
			initialized = true
		if slots.is_empty(): break
		var delta = pos-rim.get_center()
		var ratio = (delta/rim.size).abs()
		var hit = rim.get_center()+delta/(2.0*maxf(ratio.x,ratio.y))
		var best = 0
		for i in range(1,slots.size()):
			if hit.distance_squared_to(slots[i]) < hit.distance_squared_to(slots[best]): best = i
		g.locators[f.id] = slots[best]
		slots.remove_at(best)

var _locator_art := {}

func _locator_badge(dye: Color, selected: bool) -> Texture2D:
	var key := Vector2i(dye.to_rgba32() >> 8, int(selected))
	if _locator_art.has(key): return _locator_art[key]
	var art := Image.create(23, 25, false, Image.FORMAT_RGBA8)
	for y in 25:
		var inset: int = maxi(0, 2 - y) if y < 16 else [0, 0, 1, 1, 2, 3, 5, 7, 9][y - 16]
		for x in range(inset, 23 - inset):
			var edge := mini(mini(x, 22 - x) - inset, mini(y, 24 - y))
			var ink := dye.lightened(0.08) if x < 11 else dye
			if edge == 0: ink = Color("28190f")
			elif edge == 1 or (y >= 19 and edge == 2):
				ink = Color("ffeaa0") if selected else Color("d5a360")
				if x > 11 and not selected: ink = ink.darkened(0.23)
			elif y == 2: ink = Color("ffe29a") if selected else ink.lightened(0.28)
			elif x in [3, 19] and y in [4, 16]: ink = Color("ffdd8c")
			art.set_pixel(x, y, ink)
	_locator_art[key] = ImageTexture.create_from_image(art)
	return _locator_art[key]

func draw_locator(g, f: Dictionary, at: Vector2):
	var dir := at.direction_to(g.project(g._company_pos(f)))
	var selected: bool = f.id == g.selected_id or f.id == g.inspected_enemy
	var routed: bool = f.company.routed >= 0
	var dye := _company_dye(g, f.side).darkened(0.15)
	if routed: dye = Color("56514b")
	var badge := _locator_badge(dye, selected)
	var origin := (at - Vector2(11.5, 12.5)).round()
	g.draw_texture(badge, origin + Vector2(1, 1), Color("1b100bb0"))
	g.draw_texture(badge, origin)
	var ink: Color = g.DIM if routed else (g.GOLD if selected else Color("fff0c8"))
	g.policy_field.icon(g, f, Rect2(at - Vector2(6.5, 8), Vector2(13, 13)), ink)
	# Stepped pointer keeps a crisp silhouette at diagonal angles.
	var arrow: Color = g.DIM if routed else (g.GOLD if selected else g.pixels.inks[f.side])
	for shadow in [true, false]:
		for i in 4:
			for j in range(i - 3, 4 - i):
				var p := (at + dir * (13 + i * 1.8) + dir.orthogonal() * j * 1.6).round()
				g.draw_rect(Rect2(p - Vector2.ONE * (2 if shadow else 1), Vector2.ONE * (4 if shadow else 2)), g.UI.INK if shadow else arrow)

func locator_at(g, local: Vector2) -> int:
	if not g.flags_visible: return -1
	var nearest = -1
	var best = 20.0*20.0
	for id in g.locators:
		var distance = local.distance_squared_to(g.locators[id])
		if distance <= best:
			best = distance
			nearest = id
	return nearest

# A possible approach, not the opponent's actual order. Compare two constant-speed
# paths at the same instant, so crossing the same spot much later is not a warning.
func rider_warning(g, current: Dictionary, route: PackedVector2Array) -> String:
	var best := INF
	var warning := ""
	for enemy in g.game.fighters:
		var rider = enemy.company
		if enemy.side == current.side or rider.kind != "rider" or rider.concealed or rider.routed >= 0 or rider.alive <= 0: continue
		var front = null
		var nearest := INF
		for friend in g.game.fighters:
			var c = friend.company
			if friend.side != current.side or c.kind == "rider" or c.concealed or c.routed >= 0 or c.alive <= 0: continue
			var distance: float = rider.center.distance_to(c.center)
			if distance < nearest:
				nearest = distance
				front = c
		if front == null: front = current.company
		var wing := "上路" if rider.center.y < front.center.y - 40 else ("下路" if rider.center.y > front.center.y + 40 else "中路")
		var velocity: Vector2 = rider.center.direction_to(front.center) * rider.speed
		var arrival: float = rider.center.distance_to(front.center) / maxf(1.0, rider.speed)
		var elapsed := 0.0
		var speed: float = maxf(1.0, current.company.speed)
		for i in range(1, route.size()):
			if elapsed >= arrival: break
			var delta := route[i] - route[i - 1]
			var length := minf(delta.length() / speed, arrival - elapsed)
			var relative := delta.normalized() * speed - velocity
			var gap: Vector2 = route[i - 1] - (rider.center + velocity * elapsed)
			var t := clampf(-gap.dot(relative) / maxf(0.001, relative.length_squared()), 0.0, length)
			var contact: float = rider.extent + current.company.extent + maxf(rider.reach, current.company.reach)
			var closest := (gap + relative * t).length()
			if closest <= contact and elapsed + t < best:
				best = elapsed + t
				warning = "%s敌骑可能交锋 · 约 %.1f 秒" % [wing, best]
			elapsed += length
		if front != current.company and arrival < best:
			best = arrival
			warning = "%s敌骑可能直取%s" % [wing, front.name]
	return warning

func _archer_range(c, target) -> bool:
	for m in c.men:
		if m.hp <= 0: continue
		for n in target.men:
			if n.hp > 0 and m.pos.distance_squared_to(n.pos) <= c.reach * c.reach: return true
	return false

func route_detail(g, current: Dictionary, orders: Array, route: PackedVector2Array) -> String:
	if orders.is_empty() or g.tutorial.lesson: return ""
	var c = current.company
	var target: int = orders.back().target
	var cost := "本次 1 点体力" if g.game.cp[current.side] > 0 else "体力不足"
	if c.kind == "rider":
		var length := 0.0
		for i in range(1, route.size()):
			length += route[i - 1].distance_to(route[i])
		var action := "到点整队" if target < 0 else "锁定" + str(g.game.sim.army[target].name)
		if target >= 0 and orders.size() > 1: action = "到点后锁定" + str(g.game.sim.army[target].name)
		if target < 0 and g.attack_hint.begins_with("沿途攻击"): action = "沿途攻击 · 到点整队"
		g.attack_hint = "%s · 畅行约 %.1f 秒 · 路线共 %d 点体力" % [action, length / maxf(1.0, c.speed), orders.size()]
		var risk := rider_warning(g, current, route)
		return cost + (" · " + risk if risk != "" else " · 未计交战和目标移动")
	if g.pressed_key == "route_tail" and target < 0:
		g.attack_hint = "追加移动 · 共 %d 段" % orders.size()
		return cost
	if c.kind == "archer" and c.arrow_area > 0 and target >= 0:
		if c.evade_ticks > 0 and not c.skirmish: return "自动撤离中 · 不能下令"
		if c.fallback: return cost + " · 当前近战"
		if c.ammo_max > 0 and c.ammo_ratio() <= 0: cost += " · 减射"
		if not _archer_range(c, g.game.sim.army[target]): return cost + " · 尚未进入射程"
		if g.game.sim.archer_friendly_risk(current.unit, target): cost += " · 落区有友军，可能误伤"
		return cost
	return ""

func _order_route(features, start: Vector2, point: Vector2, margin: float) -> PackedVector2Array:
	var route := PackedVector2Array([start])
	if features:
		for step in 12:
			var turn: Vector2 = features.bend(route[-1], point, margin)
			if turn == point or route.has(turn): break
			route.append(turn)
	route.append(point)
	return route

func draw_orders(g, current: Dictionary):
	var last = g._company_pos(current)
	var orders = current.company.orders.duplicate()
	var path := PackedVector2Array([last])
	var preview_structure: Dictionary = {}
	var blocked_preview := false
	var blocked_point := Vector2.ZERO
	var features = g.game.sim.features
	var margin: float = clampf(current.company.extent + 14, 18, 90)
	var previewing: bool = g.gesture == "unit" and g.moved and g.input.can_drop_unit(g, g.drag_point)
	if previewing and g.pressed_key == "route_tail" and not g.input.tail_drag_valid(g, current):
		previewing = false
		_route_detail = "原路线已结束 · 未耗体力"
	if previewing:
		var target_id = g.input.drag_target(g, g.drag_point)
		if target_id < 0 and not g.game.BATTLEFIELD.has_point(g.unproject(g.drag_point)):
			g.attack_hint = "超出战场边界"
			return
		if g.game.is_structure_target(target_id) and g.game.sim.policy:
			preview_structure = g.game.sim.policy.from_target(target_id)
		var destination: Vector2 = g.unproject(g.drag_point)
		blocked_preview = target_id < 0 and features != null and (features.blocked(destination) or features.blocked(g.game.waypoint(current.kind, destination)))
		if blocked_preview:
			blocked_point = destination
			previewing = false
		else:
			var preview_order = g.game.make_order(current, destination, target_id)
			if preview_order == null: return
			if not g.input.appending_route(g): orders.clear()
			orders.append(preview_order)
	if not previewing and current.company.focus >= 0:
		orders.append(g.Model.Battle.Order.new(Vector2.ZERO,current.company.focus))
	var sheep: Dictionary = g.game.wildlife.animal(g.input.drag_target(g, g.drag_point)) if previewing else g.game.wildlife.locked_target(g.game, current.id)
	var wildlife_bounds := Rect2()
	if not sheep.is_empty() and sheep.dead < 0:
		wildlife_bounds = preload("res://src/wildlife_view.gd").screen_bounds(g, sheep)
	var marked = {}
	var locked_sid: int = g.game.sim.policy.locked_structure(current.unit) if g.game.sim.policy else -1
	var siege: bool = not preview_structure.is_empty() or (locked_sid >= 0 and not previewing)
	for i in orders.size():
		var order = orders[i]
		if order.target >= 0 and g.game.sim.army[order.target].concealed: break
		var point = order.destination(g.game.sim.army)
		var dest = g.project(point)
		var route := _order_route(null if order.target >= 0 and current.company.ranged else features, last, point, margin)
		if previewing: path.append_array(route.slice(1))
		var hits = []
		for segment in range(1,route.size()):
			hits.append_array(g.game.sim.path_targets(current.unit,route[segment-1],route[segment]))
		var screen := PackedVector2Array()
		for p in route:
			screen.append(g.project(p))
		var attacks_wildlife: bool = wildlife_bounds.has_area() and i == orders.size() - 1
		if attacks_wildlife:
			screen[-1] = wildlife_bounds.get_center()
			dest = screen[-1]
		var attacking: bool = order.target >= 0 or siege or attacks_wildlife
		var start_gap := 5.0
		if i == 0 and g.flags.has(current.id):
			start_gap = _tag_gap(g.flags[current.id], screen[0].direction_to(screen[1]))
		var end_gap := 18.0 if attacking else 10.0
		if order.target >= 0 and g.flags.has(g.game.fighters[order.target].id):
			var tag: Rect2 = g.flags[g.game.fighters[order.target].id]
			end_gap = _tag_gap(tag.grow(3).merge(Rect2(dest - Vector2(13, 13), Vector2(26, 26))), screen[-1].direction_to(screen[-2]))
		order_trail(g, screen, attacking or not hits.is_empty(), start_gap, end_gap)
		for j in hits:
			if not marked.has(j): marked[j] = false
		if order.target >= 0:
			marked[order.target] = true
			if current.company.kind == "rider" and i == orders.size()-1 and i > 0:
				g.attack_hint = "到点追击 · " + g.game.fighters[order.target].company.name
			elif g.attack_hint == "":
				g.attack_hint = "锁定攻击 · " + g.game.fighters[order.target].company.name
		elif not siege and not attacks_wildlife and unit_view(g).has_point(dest):
			move_marker(g, dest, i == orders.size() - 1 and (g.input.can_extend_route(g, current) or (previewing and not g.tutorial.lesson)))
			if not current.company.ranged and (current.company.kind != "rider" or i == orders.size()-1):
				_regroup_slots(g, current.company, order.point)
				if g.attack_hint == "":
					g.attack_hint = "沿途攻击 · 到点重新整队" if not marked.is_empty() else "移动重整 · 到点重新列队"
		last = point
	if previewing:
		_route_detail = route_detail(g, current, orders, path)
	if current.company.searching and current.company.orders.is_empty() and not previewing:
		var search_dest: Vector2 = g.project(current.company.search_goal)
		Marks.dashed_edge(g, g.project(last), search_dest, Marks.RANGE_GOLD, 0.60)
		if unit_view(g).has_point(search_dest):
			move_marker(g, search_dest)
		g.attack_hint = "搜寻敌踪 · 前往敌人最后出现的位置"
	if g.attack_hint == "" and not marked.is_empty(): g.attack_hint = "沿途攻击 · 继续前往落点"
	for j in marked:
		attack_marker(g, g.project(g.game.sim.army[j].center), marked[j], g.flags.get(g.game.fighters[j].id, Rect2()))
	if wildlife_bounds.has_area():
		attack_marker(g, wildlife_bounds.get_center(), not previewing, wildlife_bounds)
		g.attack_hint = "锁定攻击 · 羊"
	if not preview_structure.is_empty():
		g._attack_marker(g.project(preview_structure.pos), false)
		if g.attack_hint == "": g.attack_hint = "攻城锁定 · " + str(preview_structure.name)
	if locked_sid >= 0 and not previewing:
		var locked: Dictionary = g.game.sim.policy.structure(locked_sid)
		g._attack_marker(g.project(locked.pos), true)
		if g.attack_hint == "": g.attack_hint = "锁定建筑 · " + str(locked.name)
	if blocked_preview:
		# A rejected drag must not erase a previously issued command. Overlay the
		# attempted movement in red and mark the invalid endpoint explicitly.
		var start: Vector2 = last if g.input.appending_route(g) else g._company_pos(current)
		var route := _order_route(features, start, blocked_point, margin)
		for i in range(1, route.size()):
			g.draw_dashed_line(g.project(route[i - 1]), g.project(route[i]), Color("ff8b70"), 2, 6)
		var at: Vector2 = g.project(blocked_point)
		for diagonal in [Vector2(6, 6), Vector2(6, -6)]:
			Marks.edge(g, at - diagonal, at + diagonal, Marks.RANGE_RED)
		g.attack_hint = "建筑不可通行"
		_route_detail = "建筑不可通行 · 未耗体力"

const ROUTE_INK := Color("301b14")
const ROUTE_GOLD := Color("ffc448")
const ROUTE_RED := Color("ff593b")

func _tag_gap(tag: Rect2, dir: Vector2) -> float:
	return 3.0 + minf(tag.size.x / maxf(0.001, absf(dir.x)), tag.size.y / maxf(0.001, absf(dir.y))) * 0.5

# Space the marks along the whole path so bends don't reset the pattern.
func order_trail(g, path: PackedVector2Array, attack: bool, start_gap: float, end_gap: float) -> void:
	var length := -start_gap - end_gap
	for i in range(1, path.size()):
		length += path[i-1].distance_to(path[i])
	if length < 4: return
	const SPACING := 11.0
	var count := maxi(1, floori(length / SPACING))
	var distance := start_gap + length - (count - 0.5) * SPACING
	if count == 1: distance = start_gap + length * 0.5
	var ink := ROUTE_RED if attack else ROUTE_GOLD
	var index := 0
	for i in range(1, path.size()):
		var a := path[i-1]
		var b := path[i]
		var span := a.distance_to(b)
		var dir := a.direction_to(b)
		while distance < span and index < count:
			var p := (a + dir * distance).round()
			if unit_view(g).has_point(p):
				if (index - count + 1) % 4 == 0 and length >= 10:
					if attack: _route_arrow(g, p - dir * 3, dir, ink)
					_route_arrow(g, p + dir * (3 if attack else 0), dir, ink)
				else:
					g.draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color(ROUTE_INK, 0.8))
					g.draw_rect(Rect2(p - Vector2.ONE, Vector2(2, 2)), ink)
			distance += SPACING
			index += 1
		distance -= span

func _route_arrow(g, p: Vector2, dir: Vector2, ink: Color) -> void:
	p = p.round()
	for width in [4, 2]:
		for j in range(-3, 4):
			var at := (p + dir * (1.5 - absi(j)) + dir.orthogonal() * j).round()
			g.draw_rect(Rect2(at - Vector2.ONE * (width * 0.5), Vector2.ONE * width), ROUTE_INK if width == 4 else ink)
	g.draw_rect(Rect2((p + dir * 1.5).round() - Vector2.ONE, Vector2(2, 1)), Color("fff3c4"))

func _regroup_slots(g, c, point: Vector2) -> void:
	for m in c.men:
		if m.hp <= 0:
			continue
		var slot: Vector2 = m.slot - c.slot_center
		var world: Vector2 = point + c.axis * slot.x - c.axis.orthogonal() * slot.y
		var at: Vector2 = g.project(world)
		if g.field.has_point(at):
			g.draw_rect(Rect2((at - Vector2.ONE).round(), Vector2(3, 3)), Color(ROUTE_GOLD, 0.38), false, 1)

func move_marker(g, pos: Vector2, extendable := false) -> void:
	var p := pos.round()
	# The foot of the pennant sits exactly on the destination.
	for j in range(-3, 4):
		var w := 6 - absi(j) * 2
		g.draw_rect(Rect2(p + Vector2(-w-1, j), Vector2(2*w+3, 1)), ROUTE_INK)
		if w > 0: g.draw_rect(Rect2(p + Vector2(-w, j), Vector2(2*w+1, 1)), ROUTE_GOLD)
	g.draw_rect(Rect2(p + Vector2(-1, -17), Vector2(3, 18)), ROUTE_INK)
	g.draw_rect(Rect2(p + Vector2(0, -16), Vector2(1, 16)), Color("fff3ba"))
	for j in 9:
		var w := 8 - mini(j, 8-j)
		g.draw_rect(Rect2(p + Vector2(1, j-15), Vector2(w+2, 1)), ROUTE_INK)
		if j > 0 and j < 8:
			g.draw_rect(Rect2(p + Vector2(1, j-15), Vector2(w, 1)), Color("fff3ba") if j == 1 else (ROUTE_GOLD if j < 6 else Color("d57920")))

	if extendable:
		var plus := p + Vector2(11, -2)
		g.draw_rect(Rect2(plus - Vector2(5, 5), Vector2(11, 11)), ROUTE_INK)
		g.draw_rect(Rect2(plus - Vector2(3, 1), Vector2(7, 3)), ROUTE_GOLD)
		g.draw_rect(Rect2(plus - Vector2(1, 3), Vector2(3, 7)), ROUTE_GOLD)

func attack_marker(g, pos: Vector2, locked: bool, tag := Rect2()):
	if not g.field.has_point(pos): return
	var radius := Vector2.ONE * (13 if locked else 9)
	if tag.has_area(): radius = radius.max(tag.size * 0.5 + Vector2(3, 3))
	var arm := 7 if locked else 4
	for x in [-1, 1]:
		for y in [-1, 1]:
			var p := (pos + radius * Vector2(x, y)).round()
			var h := Rect2(p, Vector2(-arm*x, -2*y)).abs()
			var v := Rect2(p, Vector2(-2*x, -arm*y)).abs()
			g.draw_rect(h.grow(1), ROUTE_INK)
			g.draw_rect(v.grow(1), ROUTE_INK)
			g.draw_rect(h, ROUTE_RED)
			g.draw_rect(v, ROUTE_RED)
			g.draw_rect(Rect2(p, Vector2(-2*x, -2*y)).abs(), Color("ffdda1"))

func dragging_card(g) -> bool:
	return g.gesture in ["card","reposition"] and g.moved

func deploy_foot_color(g, side: int, company: Dictionary) -> Color:
	if side != g._my_side(): return FOOT_ENEMY
	return FOOT_NEW if int(company.round) == g.game.round_no else FOOT_OLD

var oak_pick_points := []

func grid(g):
	oak_pick_points.clear()
	g.deploy_tags.clear()
	var me: int = g._my_side()
	var view = g._view_rect()
	var step = g.game.PITCH * g._deploy_scale()
	var tile_step: Vector2 = step * Vector2(g.game.deployment_tile())
	var dragging = g._dragging_card() or g.policies.editing
	var pending = g.hover_cell if dragging else g.preview
	for side in 2:
		var zone = g.game.zone(side)
		var rect = Rect2(g.project(zone.position),step * Vector2(g.game.GRID))
		var color = g.pixels.inks[side]
		g._zone_surface(rect,tile_step,side,color,dragging,pending)
	g.policy_field.ground(g)
	g._deploy_range(pending)
	var mid = g.project(g.game.board.get_center()).x
	var dash_y = view.position.y
	while dash_y < view.end.y:
		Marks.grid_line(g, Vector2(mid, dash_y), Vector2(mid, minf(dash_y + 6, view.end.y)), Color("b2c7ba44"))
		dash_y += 12
	var layouts := []
	for side in 2:
		for company in g.game.armies[side]:
			if company.id == g.moving_id and pending != g.NO_CELL: continue
			var movable = side == me and company.round == g.game.round_no
			var foot_color: Color = deploy_foot_color(g, side, company)
			var tint = g.RED if company.id == g.inspected_enemy else foot_color
			var layout = deploy_layout(g,company.kind,side,company.cell,int(company.get("rot",0)),int(company.get("density",0)))
			layout["id"] = company.id
			if company.has("guard_slot"): layout["local_guard"] = company.strength
			layout["foot_color"] = foot_color
			layout["selected"] = company.id == g.selected_id or company.id == g.inspected_enemy
			if layout.sprig:
				oak_pick_points.append([side,company.id,layout.points,layout.extent * (0.85 if Pixels.foot_y(company.kind) > 46 else 0.52)])
			formation_body(g,company.kind,side,tint,false,movable,layout)
			layouts.append([company.kind,side,tint,false,layout])
	var pending_rot: int = g.input.drag_rot(g)
	var pending_density: int = g.input.drag_density(g)
	if pending != g.NO_CELL:
		var error = g.game.placement_error(me,g.selected_kind,pending,g.moving_id,pending_rot,pending_density)
		var tint = FOOT_NEW if error.is_empty() else g.RED
		var pending_layout = deploy_layout(g,g.selected_kind,me,pending,pending_rot,pending_density)
		pending_layout["foot_color"] = tint
		formation_body(g,g.selected_kind,me,tint,true,false,pending_layout)
	if not g.tutorial.uses_overlay():
		for focused in [false, true]:
			for entry in layouts:
				if entry[4].selected != focused: continue
				formation_tag(g,entry[0],entry[1],entry[2],entry[3],entry[4])
		if not g.tutorial.lesson:
			_deploy_legend(g)
	if g.game.policies_enabled:
		g.policy_field.markers(g)
		if g.policies.editing:
			g.policies.preview(g)
			return
	if pending != g.NO_CELL:
		var error = g.game.placement_error(me,g.selected_kind,pending,g.moving_id,pending_rot,pending_density)
		var tint = FOOT_NEW if error.is_empty() else g.RED
		if dragging:
			var center = g.project(g.game.center(me,g.selected_kind,pending,pending_rot,pending_density))
			var distance = step.y * g.game.deployment_rect(g.selected_kind,pending,pending_rot,pending_density).size.y / 2 + 17
			var above = center.y - distance
			var y = above if above > g.field.position.y + 12 else center.y + distance
			var label := "松手部署"
			if g.options.standard_ai(g):
				label = "松手移位" if g.moving_id >= 0 else "松手招募 −%d 金" % g.game.price(me, g.selected_kind)
			g._drag_label(Vector2(center.x,y),label if error.is_empty() else error,tint)
	elif dragging:
		var label_at: Vector2 = g.drag_point - Vector2(0, 32)
		if panel_at(g.drag_point) or disabled_tool_at(g.drag_point) or g.input.button_at(g, g.drag_point) != "":
			label_at = g.field.get_center()
		g._drag_label(label_at,"松手取消" if g.options.standard_ai(g) else "拖入我方区域",g.pixels.inks[me])
	elif g.game.armies[me].is_empty() and g.deploy_shift < 0.5 and not g.tutorial.lesson:
		var zone: Rect2 = g.game.zone(me)
		var zx: Vector2 = g.project(zone.position)
		g._text(zx.x,g.field.get_center().y+5,g.project(zone.end).x - zx.x,"拖动兵牌到这里",15,g.pixels.inks[me])
	if not compact_draft(g) and g.game.armies[1 - me].is_empty() and not dragging and not g.world and (g.duel or g.tutorial.lesson):
		g._hidden_army()

func hidden_army(g):
	var ezone: Rect2 = g.game.zone(1 - g._my_side())
	var zx: Vector2 = g.project(ezone.position)
	g._text(zx.x,g.field.get_center().y+5,g.project(ezone.end).x - zx.x,"开战后揭晓敌阵" if g.deploy_overview else "敌阵隐藏",13,g.pixels.inks[1 - g._my_side()])

func drag_label(g, point: Vector2, value: String, tint: Color):
	var width = maxf(84, value.length()*13+16)
	var center = point.clamp(Vector2(width/2+3,g.field.position.y+13),Vector2(g.w-width/2-3,g.field.end.y-13))
	g._panel(Rect2(center-Vector2(width/2,12),Vector2(width,24)),g.BG,tint)
	g._text(center.x-width/2,center.y+5,width,value,13,tint)

func _deploy_legend(g) -> void:
	# Realm deployments never lock old companies and never show the enemy.
	var items := [["新募可动", FOOT_NEW, 52], ["在役可动", FOOT_OLD, 52]] if g.world \
		else [["新军可动", FOOT_NEW, 52], ["历史锁定", FOOT_OLD, 52], ["敌方", FOOT_ENEMY, 40]]
	var box := Rect2(g.UI.content_bounds(g.w).position.x, g.field.end.y - (38 if g.duel else 28), 76 + 68 * items.size() - 62, 22)
	deploy_panels.append(box)
	if AT.mist(g): AT.Art.veil(g,box,0.75)
	else:
		g.draw_rect(box, Color(g.BG, 0.78))
		g.draw_rect(box, Color(g.LINE, 0.7), false, 1)
	var x := box.position.x + 8
	for item in items:
		Marks.disc(g, Vector2(x, box.position.y + 11), 4, Marks.RANGE_SHADOW)
		Marks.disc(g, Vector2(x, box.position.y + 11), 3, item[1])
		g._text(x + 8, box.position.y + 15, item[2], item[0], 11, item[1])
		x += 68.0

# Match the rounded sprite scale and the unit's measured support pixels.
func ground_shadow_rect(g, at: Vector2, kind: int, extent: float, left: bool) -> Rect2:
	var density: float = g.scale.x
	var pixels := maxi(4, roundi(extent * density))
	var contact: Vector2i = g.pixels.ground_contact(kind)
	var center_x := (contact.x + contact.y) * 0.5 - 32.0
	if left: center_x = -center_x
	var native_width := float(contact.y - contact.x + 3)
	var size := Vector2(maxf(1.0, roundf(native_width * pixels / 32.0)),
		maxf(1.0, roundf(clampf(native_width * 0.21, 5.0, 11.0) * pixels / 32.0)))
	var feet := (at * density).round() + Vector2(center_x, Pixels.foot_y(kind) - 31.0) * pixels / 32.0
	return Rect2((feet - size * 0.5).round() / density, size / density)

func contact_shadow_texture() -> ImageTexture:
	if _contact_shadow == null:
		var image := Image.create(32, 12, false, Image.FORMAT_RGBA8)
		for y in image.get_height():
			for x in image.get_width():
				var p := (Vector2(x, y) + Vector2.ONE * 0.5) / Vector2(image.get_size()) * 2.0 - Vector2.ONE
				var alpha := 0.34 * clampf((1.0 - p.length_squared()) * 2.0, 0.0, 1.0)
				image.set_pixel(x, y, Color(0.13, 0.11, 0.08, alpha))
		_contact_shadow = ImageTexture.create_from_image(image)
	return _contact_shadow

# One short contact shadow per living unit, shared by preview and combat.
func _ground_shadow(g, at: Vector2, kind: int, extent: float, opacity: float, left: bool) -> void:
	g.draw_texture_rect(contact_shadow_texture(), ground_shadow_rect(g, at, kind, extent, left), false, Color(1, 1, 1, opacity))

func deploy_layout(g, kind: int, side: int, cell: Vector2i, rot: int = 0, density: int = 0) -> Dictionary:
	var scale: float = g._deploy_scale()
	var grid_area: Rect2i = g.game.deployment_rect(kind, cell, rot, density)
	var size: Vector2i = grid_area.size / g.game.deployment_tile()
	var span = Vector2(grid_area.size) * g.game.PITCH * scale
	var top_left: Vector2 = g.project(g.game.zone(side).position + Vector2(grid_area.position) * g.game.PITCH)
	var center_world: Vector2 = g.game.center(side,kind,cell,rot,density)
	var center = g.project(center_world)
	var axis_x = 1.0 if side == 0 else -1.0
	var extent: float = g.Pixels.FIELD_EXTENT * unit_scale(g)
	var sprig: bool = not g.tutorial.lesson and Pixels.unit_row(kind, g.game.factions[side]) >= 0
	var offsets = g.game.formation_offsets(kind,rot,density,side)
	var points := PackedVector2Array()
	var left = INF
	var right = -INF
	var top = INF
	var bottom = -INF
	for offset in offsets:
		var p = g.project(center_world + offset * axis_x)
		points.append(p)
		left = minf(left,p.x)
		right = maxf(right,p.x)
		top = minf(top,p.y)
		bottom = maxf(bottom,p.y)
	var pad := extent * (0.66 if sprig and Pixels.foot_y(kind) == 46 else 1.0)
	var soldiers_rect = Rect2(Vector2(left,top)-Vector2.ONE*pad,
		Vector2(right-left,bottom-top)+Vector2.ONE*pad*2)
	return {"center":center,"area":Rect2(top_left,span),"grid_area":grid_area,"points":points,"top":top,"bottom":bottom,
		"sprig":sprig,"soldiers_rect":soldiers_rect,"extent":extent,"cell":cell,"size":size,"rot":rot,"density":density,"id":-1}

func formation(g, kind: int, side: int, cell: Vector2i, color: Color, pending = false, movable = false):
	var layout = deploy_layout(g,kind,side,cell)
	formation_body(g,kind,side,color,pending,movable,layout)
	formation_tag(g,kind,side,color,pending,layout)

func formation_body(g, kind: int, side: int, color: Color, pending: bool, movable: bool, layout: Dictionary) -> void:
	var area: Rect2 = layout.area
	var size: Vector2i = layout.get("size", g.game.footprints[kind])
	var selected: bool = layout.get("selected", false)
	var wall_overlap = g.game.policies_enabled and g.policy_field.overlaps(area, side)
	var step: Vector2 = area.size / Vector2(size)
	if pending:
		Marks.footprint(g, area, Marks.soft(color), true)
		var grid_lines := PackedVector2Array()
		for x in range(1, size.x):
			var gx: float = area.position.x + x * step.x
			grid_lines.append(Vector2(gx, area.position.y))
			grid_lines.append(Vector2(gx, area.end.y))
		for y in range(1, size.y):
			var gy: float = area.position.y + y * step.y
			grid_lines.append(Vector2(area.position.x, gy))
			grid_lines.append(Vector2(area.end.x, gy))
		if not grid_lines.is_empty():
			Marks.grid(g, grid_lines, Color(Marks.soft(color), 0.28))
		for x in size.x:
			for y in size.y:
				var tile = Rect2(area.position+Vector2(x,y)*step,step).grow(-1)
				var grid_step: Vector2i = layout.grid_area.size / size
				var occupied := Rect2i(layout.grid_area.position + Vector2i(x, y) * grid_step, grid_step)
				if g.game.armies[side].any(func(c): return c.id != g.moving_id and g.game.company_rect(c).intersects(occupied)):
					g.draw_rect(tile, Color(Marks.RANGE_RED, 0.12))
					Marks.edge(g, tile.position + Vector2(3, 3), tile.end - Vector2(3, 3), Marks.RANGE_RED)
					Marks.edge(g, Vector2(tile.end.x - 3, tile.position.y + 3), Vector2(tile.position.x + 3, tile.end.y - 3), Marks.RANGE_RED)
	else:
		var foot_color: Color = layout.get("foot_color", color)
		var focus: bool = selected or color == g.GOLD
		var rim: Color = Marks.RANGE_GOLD if focus and side == g._my_side() else Marks.soft(foot_color)
		Marks.footprint(g, area, rim, focus)
		var cell_lines := PackedVector2Array()
		for x in range(1, size.x):
			var gx: float = area.position.x + x * step.x
			cell_lines.append(Vector2(gx, area.position.y))
			cell_lines.append(Vector2(gx, area.end.y))
		for y in range(1, size.y):
			var gy: float = area.position.y + y * step.y
			cell_lines.append(Vector2(area.position.x, gy))
			cell_lines.append(Vector2(area.end.x, gy))
		if not cell_lines.is_empty():
			Marks.grid(g, cell_lines, Color(rim, 0.15 if focus else 0.08))

	var extent: float = layout.extent
	var base_tint = Color(1.08,1.1,1.12) if selected and not pending else Color.WHITE
	if pending: base_tint.a = 0.48
	var order := []
	for p in layout.points:
		_ground_shadow(g, p, kind, extent, base_tint.a, side == 1)
		order.append(p)
	order.sort_custom(func(a, b): return a.y < b.y)
	var pose: int = g.Pixels.Frames.IDLE
	for pos in order:
		var dim = wall_overlap and g.policy_field.inside(g.unproject(pos),side)
		var tint = Color(base_tint.r,base_tint.g,base_tint.b,base_tint.a * (0.5 if dim else 1.0))
		if pending and color == g.RED: tint = Color(1.0,0.68,0.68,tint.a)
		g.pixels.paint(g,pos,kind,side,extent,side == 1,tint,pose)

# Reuse one pixel-woven pennant for each cloth colour, width and height.
var _pennants := {}

func _company_dye(g, side: int) -> Color:
	var nation: int = g.pixels.factions[side]
	if side == 1 and nation == g.pixels.factions[0]: return Color(g.Pixels.AWAY[nation][1])
	return Color(g.room.DYES[nation])

func _draw_standard(g, box: Rect2, side: int, selected: bool) -> void:
	var nation: int = g.pixels.factions[side]
	var away: bool = side == 1 and nation == g.pixels.factions[0]
	var dye := _company_dye(g, side)
	var size := Vector2i(box.size)
	var key := Vector3i(size.x, size.y, nation + (16 if away else 0))
	if not _pennants.has(key):
		var art := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
		var cloth := dye.lerp(Color("201718"), 0.26)
		for y in size.y:
			var cut := mini(y, size.y - 1 - y) / 2 if size.x > 16 else 0
			var end := size.x - cut
			for x in range(1, end):
				var light := 0.94 + 0.16 * sin(x * 0.71) + 0.07 * sin(x * 1.49)
				var thread := cloth * Color(light, light, light)
				if y == 0 or y == size.y - 1 or x == end - 1: thread = Color("2a1b10")
				elif y == 1 or y == size.y - 2 or x == end - 2: thread = Color("c8934f")
				elif y == 2: thread = thread.lightened(0.18)
				art.set_pixel(x, y, thread)
		_pennants[key] = ImageTexture.create_from_image(art)
	var cloth_rect := Rect2(box.position, Vector2(box.size.x if side == 0 else -box.size.x, box.size.y))
	g.draw_texture_rect(_pennants[key], Rect2(cloth_rect.position + Vector2(1, 1), cloth_rect.size), false, Color("180e09a0"))
	g.draw_texture_rect(_pennants[key], cloth_rect, false, Color(1.3, 1.22, 1.15) if selected else Color.WHITE)
	var pole := Vector2(box.position.x if side == 0 else box.end.x - 1, box.position.y - 1)
	g.draw_rect(Rect2(pole - Vector2(1, 0), Vector2(3, box.size.y + 4)), Color("37200f"))
	g.draw_rect(Rect2(pole, Vector2(1, box.size.y + 3)), Color("d5964c"))
	g.draw_rect(Rect2(pole - Vector2(1, 1), Vector2(3, 3)), g.GOLD)
	g.draw_rect(Rect2(pole - Vector2(0, 1), Vector2.ONE), g.WHITE)

func _tag_hits_tools(g, rect: Rect2) -> bool:
	if battle_stats_available(g):
		if rect.intersects(battle_stats_shortcut(g)): return true
		if g.battle_stats_open and rect.intersects(battle_stats_overlay_bounds(g)): return true
	if deployment_tools(g):
		var layout := battle_ribbon_layout(g)
		for key in layout:
			if key != "menu" and rect.intersects(layout[key]): return true
	var edge: float = g.UI.content_bounds(g.w).end.x
	if deployment_tools(g): edge -= 2 * ribbon.WIDTH + ribbon.COLUMN_GAP + 8
	return rect.intersects(Rect2(edge - 76, 56, 76, 100))

func formation_tag(g, kind: int, side: int, color: Color, pending: bool, layout: Dictionary) -> void:
	if pending: return
	if deployment_tools(g) and not g.deploy_flags_visible: return
	# The banner reports fighting strength, including reserves outside the preview.
	var count_text := str(int(g.game.unit(kind).count))
	if layout.has("local_guard"): count_text="守%d" % layout.local_guard
	var compact := compact_draft(g)
	var size := Vector2(38 if count_text.length() < 3 else 44, 16 if compact else 18)
	# At the furthest zoom, a fixed-size pennant can cover several adjacent
	# formations. Keep distant badges within their individual deployment area.
	var distant: bool = g.deploy_zoom < 0.9
	var packed: bool = g.deploy_zoom < 0.55
	if distant:
		var span: Vector2 = layout.area.size.floor().max(Vector2(5, 6))
		packed = packed or span.x < 20 or span.y < 12
		size = (Vector2(11, 9) if packed else Vector2(24 if count_text.length() < 3 else 28, 12)).min(span)
	# Keep the pennant anchored at the formation centre, just like in combat.
	var chosen := Rect2(layout.center - size / 2, size)
	var tag_view: Rect2 = g.field
	if compact:
		# The compact header ends at y=53; top-row pennants may use the
		# clear space above the regular deployment input area.
		tag_view = Rect2(0, 53, g.w, g.field.end.y - 53)
	if not tag_view.encloses(chosen) or _tag_hits_tools(g, chosen): return
	if not g._dragging_card() and chosen.intersects(Rect2(g.UI.content_bounds(g.w).end.x - 156, g.field.end.y - 62, 156, 62)): return
	if (g._dragging_card() or g.preview != g.NO_CELL) and chosen.intersects(Rect2(8, g.field.end.y - 28, 206, 22)): return
	if layout.get("id",-1) >= 0: g.deploy_tags[layout.id] = [side,chosen]

	var selected: bool = layout.get("selected", false) or color == g.GOLD
	if distant:
		g.draw_rect(chosen, g.GOLD if selected else g.UI.INK)
		g.draw_rect(chosen.grow(-1), _company_dye(g, side))
		if packed:
			g._unit_icon(chosen.grow(-1), kind, g.WHITE)
		else:
			g._unit_icon(Rect2(chosen.position + Vector2(2, 2), Vector2(8, 8)), kind, g.WHITE)
			inscription(g, chosen.position.x + 11, chosen.position.y + 9, chosen.size.x - 13, count_text, 8, g.WHITE)
		return
	_draw_standard(g, chosen, side, selected)
	var p := chosen.position + Vector2(4 if side == 0 else 7, 0)
	var ink: Color = g.GOLD if selected else Color("ffe6aa")
	g._unit_icon(Rect2(p + Vector2(0, 3), Vector2(11, 11)), kind, ink)
	inscription(g, p.x + 12, p.y + 13, chosen.size.x - 23, count_text, 11, g.WHITE)

func flag_padding(g, height: float) -> float:
	return maxf(10, (44 - height) / 2)

func company_state(g, f: Dictionary) -> String:
	var c = f.company
	if c.routed >= 0: return "溃退" if g.game.sim.is_fleeing(c) else "重整"
	if c.concealed: return "隐形"
	if c.morale <= g.game.sim.shake: return "动摇"
	if c.evade_ticks > 0: return "撤射" if c.skirmish else "撤离"
	if g.game.sim.ranged_recovery_progress(c) > 0: return "恢复"
	if c.fallback: return "近战"
	if c.out_of_ammo: return "减射"
	if c.braced: return "架枪"
	if c.charge_through_ticks > 0: return "穿阵"
	if c.kind == "rider" and c.orders.size() > 1 and c.orders.back().target >= 0:
		return "冲锋" if c.charging else "行军"
	if c.regrouping: return "整队"
	if c.charging: return "冲锋"
	if c.organization < c.organization_base * 0.55: return "散乱"
	if g.game.policies_enabled and g.game.sim.policy:
		if g.game.sim.policy.wall_active(f.unit, g.game.sim.tick): return "铁壁"
		if g.game.sim.policy.oath_active(f.unit, g.game.sim.tick): return "誓言"
	return ""

func flag_fits(g, tag: Rect2, occupied: Array) -> bool:
	var outline = tag.grow(2)
	for obstacle in occupied:
		if outline.intersects(obstacle): return false
	return true

func flag_level(g) -> int:
	var visible_height := unit_view(g).size.y / maxf(0.001, g._battle_scale())
	if visible_height > g.game.BOARD.size.y * 2.0: return 2
	if visible_height > g.game.BOARD.size.y: return 1
	return 0

func flag(g, f: Dictionary, fold: int):
	var c = f.company
	var pos = g.project(g._company_pos(f))
	if not unit_view(g).has_point(pos): return
	var compact := fold > 0
	var crowded := fold == 1
	var packed := fold == 2
	var chosen = f.id == g.selected_id or f.id == g.inspected_enemy
	var custom = f.side == g._my_side() and g.honors.equipped("flag") > 0 and not g.flow.replaying and not compact
	var size := Vector2(40, 22)
	if crowded: size = Vector2(16, 26)
	if packed: size = Vector2(5, 8)
	# Keep the marker attached to the company. Occlusion never changes its anchor.
	var tag := Rect2(pos - size / 2, size)
	var corner := Rect2(Vector2(g.w - g.UI.CORNER_SIZE.x, 0), g.UI.CORNER_SIZE)
	if not unit_view(g).encloses(tag) or tag.grow(g._flag_padding(size.y)).intersects(corner): return
	if not flag_fits(g, tag, _battle_obstacles(g)): return
	if tag.intersects(g._reserved_overlay()) or tag.intersects(stamina_bounds(g)): return
	var team = g.pixels.inks[f.side]
	g.flags[f.id] = tag
	if packed:
		g.draw_rect(tag, g.UI.INK)
		g.draw_rect(tag.grow(-0.75), _company_dye(g, f.side))
		g.UnitIcons.draw_mark(g, tag.grow(-0.5), g.UnitIcons.key(g.game.unit(f.kind)), team)
		return

	# Opposite swallowtails distinguish the two sides even with similar colours.
	var p = tag.position
	var q = tag.end
	_draw_standard(g, tag, f.side, chosen)
	if c.concealed:
		var leaf_at: Vector2 = p + Vector2(6 if f.side == 0 else -6, -1)
		Marks.disc(g, leaf_at, 4, g.UI.INK)
		g.UnitIcons.draw_mark(g, Rect2(leaf_at - Vector2.ONE * 4, Vector2.ONE * 8), "concealed", Color("7fd693"))
	var icon = Rect2(p + Vector2(2 if f.side == 0 else 7, 2), Vector2(13, 13))
	if crowded: icon = Rect2(p + Vector2(3, 2), Vector2(10, 10))
	if custom:
		icon = Rect2(p + Vector2(1 if f.side == 0 else 6, 3), Vector2(10, 10))
		g.honors.draw_flag(g, icon)
		icon.position.x += 11
	g.policy_field.icon(g, f, icon, team)
	if crowded:
		inscription(g, p.x + 1, p.y + 20, 14, str(c.alive), 9, g.GOLD if chosen else g.WHITE)
	else:
		var count_width: float = q.x - icon.end.x - 2 if custom else 20.0
		g._text(icon.end.x, p.y + 14, count_width, str(c.alive), 12, g.GOLD if chosen else g.WHITE)

	var routed = c.routed >= 0
	var shaken = c.morale <= g.game.sim.shake
	if not compact or routed:
		var bar = Rect2(p.x + 2, q.y - 4, size.x - 4, 2)
		Marks.meter(g, bar, g.game.sim.rally_progress(c) if routed else c.morale, g.GOLD if routed or shaken else team)
		var recovery = g.game.sim.ranged_recovery_progress(c)
		if recovery > 0 and not routed:
			Marks.meter(g, Rect2(p.x + 2, q.y - 7, size.x - 4, 2), recovery, Marks.RANGE_GOLD)

	if routed or shaken:
		var alert = Vector2(p.x + 2 if f.side == 0 else q.x - 2, p.y + 3)
		Marks.disc(g, alert, 6, g.UI.INK)
		g.UnitIcons.draw_mark(g, Rect2(alert - Vector2.ONE * 5, Vector2.ONE * 10), "routed" if routed else "shaken", g.RED if routed else g.GOLD)
	elif c.charging or c.braced:
		var at := Vector2(p.x + 2 if f.side == 0 else q.x - 2, p.y + 3)
		Marks.disc(g, at, 5, g.UI.INK)
		g.UnitIcons.draw_mark(g, Rect2(at - Vector2.ONE * 4.5, Vector2.ONE * 9), "charge" if c.charging else "brace", g.GOLD if c.charging else Color("c4d9d6"))

func card_base(g, card: Rect2, kind: int, chosen: bool, unlocked: bool):
	var down: bool = g.pressed_key == "kind_" + str(kind) and not g.moved
	if AT.mist(g):
		if chosen or down:
			AT.Art.ember(g, card.grow(-1), 0.46 if down else 0.31)
			g.draw_rect(Rect2(card.get_center().x-2,card.end.y-3,5,2),AT.TITLE)
		return
	var fill := Color(5/255.0, 15/255.0, 25/255.0, 0.86 if unlocked else 0.48)
	if chosen or down:
		fill = Color(8/255.0, 24/255.0, 38/255.0, 0.94)
	var border: Color = AT.CARD_BORDER if chosen or down else (AT.BUTTON_BORDER if unlocked else Color(164/255.0, 136/255.0, 88/255.0, 0.14))
	AT.chamfer(g, card, 5.0, fill, border, AT.BUTTON_HIGHLIGHT if unlocked else Color.TRANSPARENT)
	if chosen:
		g.draw_line(Vector2(card.position.x + 9, card.position.y + 1.5), Vector2(card.end.x - 9, card.position.y + 1.5), Color(240/255.0, 210/255.0, 150/255.0, 0.5), 1.0)

func recruit_card(g, card: Rect2, kind: int, chosen: bool, unlocked: bool, affordable: bool, horizontal: bool):
	g._card_base(card, kind, chosen, unlocked)
	var me: int = g._my_side()
	var mid := card.get_center()
	var tint := Color.WHITE if unlocked else Color("978c78")
	# The wide online tray uses two rows. Both layouts keep a fixed hit box.
	var compact := AT.mist(g) and not horizontal
	var portrait := mid + (Vector2(-28, 0) if horizontal else (Vector2(0,-11) if compact else Vector2(5, -9)))
	# One shared pixel pitch for each tray, including cavalry and engines.
	var extent := minf(Pixels.CARD_EXTENT, (card.size.x - 4.0) * 0.5)
	g.pixels.paint(g, portrait, kind, me, extent, false, tint)
	var mark := card.position + (Vector2(10, 13) if horizontal else Vector2(5, 6))
	if not compact: g._unit_icon(Rect2(mark, Vector2(13, 13)), kind, g.GOLD if chosen else (g.pixels.inks[me] if unlocked else g.DIM))
	if horizontal:
		g._text(mid.x - 8, mid.y - 3, card.size.x * 0.5 + 4, g.game.unit(kind).name, 11, g.WHITE if unlocked else g.DIM)
	var price_at := mid + (Vector2(24, 9) if horizontal else Vector2(0, 15 if compact else 19))
	if unlocked:
		g._coin(price_at + Vector2(-14, 0), 4.5)
		g._text(price_at.x - 9, price_at.y + 5, 30, str(g.game.price(me, kind)), 13, g.GOLD if affordable else g.DIM)
	else:
		var lock := price_at - Vector2(8, 0)
		g.draw_rect(Rect2(lock - Vector2(4, 1), Vector2(8, 6)), g.DIM)
		g.draw_rect(Rect2(lock - Vector2(2, 4), Vector2(4, 5)), g.DIM, false, 1)
		g._text(price_at.x, price_at.y + 5, 17, "Ⅱ" if g.game.unit(kind).tier == 2 else "Ⅲ", 13, g.DIM)

func zone_surface(g, rect: Rect2, step: Vector2, side: int, color: Color, dragging: bool, pending: Vector2i):
	var me: int = g._my_side()
	var active: bool = side == me and (dragging or pending != g.NO_CELL)
	var veil := Color("173d47") if side == me else Color("632a22")
	g.draw_rect(rect, Color(veil, 0.10 if active else 0.035))
	Marks.box_edges(g, rect, Marks.soft(color), 0.52 if active else 0.35, g.field)
	if side != me: return
	var grid: Vector2i = g.game.deployment_grid()
	# Keep the line width at one screen pixel while the square spacing follows the camera.
	var px := 1.0
	var ink := Color(Marks.GOLD, 0.18 if active else 0.10)
	var line := Color(Marks.GOLD, 0.12 if active else 0.045)
	for x in range(1, grid.x):
		var start := rect.position + Vector2(step.x * x, 0)
		Marks.grid_line(g, start, start + Vector2(0, rect.size.y), line)
	for y in range(1, grid.y):
		var start := rect.position + Vector2(0, step.y * y)
		Marks.grid_line(g, start, start + Vector2(rect.size.x, 0), line)
	for x in range(1, grid.x):
		for y in range(1, grid.y):
			var point := (rect.position + step * Vector2(x, y)).round()
			if not g.field.has_point(point): continue
			var major := x % 4 == 0 and y % 4 == 0
			if major or active:
				var arm := 2.0 if major else 1.0
				g.draw_rect(Rect2(point - Vector2(arm, 0), Vector2(arm * 2 + px, px)), ink)
				g.draw_rect(Rect2(point - Vector2(0, arm), Vector2(px, arm * 2 + px)), ink)
			else:
				g.draw_rect(Rect2(point - Vector2.ONE * px, Vector2.ONE * 2 * px), ink)
