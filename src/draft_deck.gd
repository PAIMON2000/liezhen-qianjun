extends "res://src/battle_deck.gd"

# All live deployments use the same anchors as the battle that follows.
# Same one-unit right inset as the battle dock, including fractional mobile scales.
const INSET := 1.0

func hidden_opening(g) -> bool:
	return compact_draft(g) and not g.world and not g.flow.daily_active and g.game.round_no == 1 and g.game.armies[1-g._my_side()].is_empty()

func hidden_anchor(g) -> Vector2:
	return g.project(g.game.zone(1-g._my_side()).get_center())

# Keep the eye in the enemy zone. Its logical pixel grid is independent of zoom.
func _hidden_mark(g) -> void:
	var center := hidden_anchor(g)
	var s: float = g._deploy_scale()
	var clearance := minf(center.y - 55.0, g.field.end.y - center.y)
	var opacity := smoothstep(30 * s, 54 * s, clearance)
	if opacity <= 0 or center.x < -96 * s or center.x > g.w + 96 * s: return
	var eye := glyphs.sample("hidden_formation",32)
	var size := eye.get_size() * (80.0 * s / eye.get_width())
	var origin := center - Vector2(0, 14 * s) - size * 0.5
	g.draw_texture_rect(eye, Rect2(origin, size), false, Color(1, 0.97, 0.86, 0.64 * opacity))
	var px: float = s * g.scale.x
	var font_size := maxi(1, roundi(26 * px))
	var baseline: Vector2 = ((center + Vector2(0, 35 * s)) * g.scale).round()
	g.draw_set_transform(baseline / g.scale, 0, Vector2.ONE / g.scale)
	g.draw_string(g.font, Vector2(-96 * px, 0), "首回合隐藏阵型", HORIZONTAL_ALIGNMENT_CENTER, 192 * px, font_size, Color(1, 0.92, 0.71, 0.64 * opacity))
	g.draw_set_transform(Vector2.ZERO)

func compact_draft(g) -> bool:
	return g.game.phase == "deploy" and AT.mist(g) and not g.flow.replaying and not g.tutorial.lesson and not g.policies.editing

func header(g):
	if compact_draft(g): _deploy_header_a(g)
	else: super(g)

func _deploy_header_a(g) -> void:
	if not compact_draft(g):
		super(g)
		return
	_round_strip(g, [["menu", AT.menu_box(g), "菜单"]])
	if g._dragging_card(): return
	if g.duel:
		battle_text(g,g.w/2,79,168,"对方已锁定" if g.duel.other_locked else "对方布阵中",12)
	_tools(g)

# Pennants are laid out before input boxes. Reserve the same footprint here.
func _tag_hits_tools(g, rect: Rect2) -> bool:
	if not compact_draft(g): return super(g, rect)
	if g._dragging_card(): return false
	if battle_stats_available(g) and g.battle_stats_open and rect.intersects(battle_stats_overlay_bounds(g)): return true
	if rect.intersects(g._reserved_overlay()): return true
	if rect.intersects(budget_upgrade_bounds(g, g.UI.content_bounds(g.w))): return true
	var boxes := battle_ribbon_layout(g)
	for key in boxes:
		if key != "menu" and rect.intersects(boxes[key]): return true
	return false

func show_range(g, center: Vector2, offsets: PackedVector2Array, reach: float, side: int, ready = true, facing := Vector2.ZERO, emphasized = true):
	if not compact_draft(g):
		super(g, center, offsets, reach, side, ready, facing, emphasized)
		return
	if offsets.is_empty(): return
	# Clip the arc, never draw the rectangular clipping edge as a range limit.
	var path := PackedVector2Array()
	if facing.length_squared() > 0: path.append(g.project(center))
	path.append_array(g._range_outline(center, offsets, reach, facing))
	var end: float = g.field.end.y - 3
	var edge: float = g.UI.content_bounds(g.w).end.x - INSET - 2 * TOOL_WIDTH - ribbon.COLUMN_GAP - 2
	var top := end
	var boxes := battle_ribbon_layout(g)
	for key in boxes:
		if key != "menu": top = minf(top, boxes[key].position.y - 2)
	var clip := PackedVector2Array([Vector2(0, 57)])
	if top < end:
		clip.append_array(PackedVector2Array([Vector2(g.w, 57), Vector2(g.w, top), Vector2(edge, top), Vector2(edge, end), Vector2(0, end)]))
	else:
		clip.append_array(PackedVector2Array([Vector2(g.w, 57), Vector2(g.w, end), Vector2(0, end)]))
	Marks.range_surface(g, path, Marks.RANGE_GOLD if side == 0 else Marks.RANGE_RED, ready, emphasized, clip)

func zone_surface(g, rect: Rect2, step: Vector2, side: int, color: Color, dragging: bool, pending: Vector2i):
	if not compact_draft(g):
		super(g, rect, step, side, color, dragging, pending)
		return
	var placing: bool = side == g._my_side() and (dragging or pending != g.NO_CELL)
	var window := Rect2(0, 55, g.w, g.field.end.y - 55)
	var clipped := rect.intersection(window)
	if not clipped.has_area(): return
	if side != g._my_side() and hidden_opening(g): _hidden_mark(g)
	Marks.box_edges(g, rect, Marks.soft(color), 0.52 if placing else 0.32, window)
	if not placing: return
	var grid: Vector2i = g.game.deployment_grid()
	for i in range(1, grid.x):
		var x: float = rect.position.x + step.x * i
		if x <= clipped.position.x or x >= clipped.end.x: continue
		Marks.grid_line(g, Vector2(x, clipped.position.y), Vector2(x, clipped.end.y), Color(Marks.GOLD, 0.20 if i % 4 == 0 else 0.08))
	for i in range(1, grid.y):
		var y: float = rect.position.y + step.y * i
		if y > clipped.position.y and y < clipped.end.y:
			Marks.grid_line(g, Vector2(clipped.position.x, y), Vector2(clipped.end.x, y), Color(Marks.GOLD, 0.20 if i % 4 == 0 else 0.08))

func _deploy_legend(g) -> void:
	if not compact_draft(g): super(g)

func _slot(g, box: Rect2, kind: int, chosen: bool) -> void:
	var me: int = g._my_side()
	var key := "kind_" + str(kind)
	g.buttons[key] = box
	var unlocked: bool = g.game.unlocked(me, kind)
	var price: int = g.game.price(me, kind)
	var enough: bool = g.game.gold[me] >= price and g.game.armies[me].size() < g.game.company_limit(me)
	var selected := chosen and unlocked
	var x := box.get_center().x
	var y := box.position.y + (1 if g.pressed_key == key and not g.moved else (-4 if selected else 0))
	_plate(g, x, y, selected, false, 19)
	var tint := Color.WHITE if unlocked else Color("c5b9a6a8")
	_portrait(g, {"kind": kind, "side": me}, Vector2(x, y + 16), tint)
	if unlocked:
		glyphs.draw(g, "coin", Vector2(x - 13, y + 40), 9)
		battle_text(g, x + 5, y + 44, 28, str(price), 13, WHEAT if enough else Color("ff9984"))
	else:
		glyphs.draw(g, "lock", Vector2(x - 7, y + 39), 12)
		battle_text(g, x + 7, y + 44, 16, "Ⅱ" if g.game.unit(kind).tier == 2 else "Ⅲ", 12, BONE)
	if selected: glyphs.draw(g, "check", Vector2(x + 16, y + 5), 13)

func budget_upgrade_bounds(g, bounds: Rect2) -> Rect2:
	var tools_left: float = bounds.end.x - INSET - 2 * TOOL_WIDTH - ribbon.COLUMN_GAP
	return Rect2(tools_left - 8 - 108, g.h - 110, 108, 44)

func _budget(g, bounds: Rect2, projected: int) -> void:
	var y: float = g.h - 82
	var x := bounds.position.x
	var me: int = g._my_side()
	var balance: int = g.game.gold[me]
	var cost: int = g.game.upgrade_cost(me)
	var money := str(balance) if projected < 0 else "%d → %d" % [balance, projected]
	glyphs.draw(g, "coin", Vector2(x + 12, y), 18)
	var span := 50 if projected < 0 else 97
	battle_text(g, x + 24 + span * 0.5, y + 5, span, money, 16, WHEAT)
	income_float(g, x + 49, y + 5)
	var total: int = g.game.armies[me].size()
	var area := budget_upgrade_bounds(g, bounds)
	battle_text(g, area.position.x - 55, y + 5, 86, "军团 %d/%d" % [total, g.game.company_limit(me)], 13, BONE)
	deploy_panels.append(area)
	if cost > 0: g.buttons["upgrade"] = area
	var label := "动员满级" if cost <= 0 else "动员 %d" % cost
	if cost > balance: label = "动员差 %d" % (cost - balance)
	if g.world: label = label.replace("动员","升本")
	var ready: bool = g.game.can_upgrade(me)
	var center := Vector2(area.position.x + 11, y)
	var tint := Color.WHITE if ready else Color("c5b8a6cf")
	if cost <= 0: tint = Color("ffe4a5")
	var down: bool = g.pressed_key == "upgrade" and not g.moved
	glyphs.draw(g, "muster", center + (Vector2.DOWN if down else Vector2.ZERO), 23, tint)
	battle_text(g, center.x + 46, y + 5, 79, label, 14, WHEAT if ready else BONE)
	if ready and _glint > 0:
		AT.Art.rule(g, area.position.x + 6, y + 10, 96, Color(AT.TITLE, _glint))

func _action(g, key: String, box: Rect2, label: String, icon := "", primary := false, enabled := true) -> void:
	if enabled: g.buttons[key] = box
	var center := box.get_center()
	if g.pressed_key == key and not g.moved: center.y += 1
	if primary:
		AT.Art.ember(g, box.grow_individual(-1, -8, -1, -8), 0.42 if enabled else 0.1)
	if icon != "":
		glyphs.draw(g, icon, center - Vector2(0, 10), 17)
		center.y += 10
	var ink := WHEAT if primary else BONE
	battle_text(g, center.x, center.y + 5, box.size.x - 4, label, 16 if primary else 13, ink if enabled else Color("c3b7aa"))

func deploy_bar(g):
	if not compact_draft(g):
		super(g)
		return
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var me: int = g._my_side()
	var army: Array = g.game.armies[me]
	var cards: Array = g.game.recruits(me)
	var y: float = g.h - 64
	_rail(g, y)
	if g.duel and g.duel.locked:
		glyphs.draw(g,"lock",Vector2(g.w/2-91,y+32),20)
		battle_text(g,g.w/2+10,y+28,206,"已锁阵 · 等待对方" if not g.duel.other_locked else "已锁阵 · 同步中",16,WHEAT)
		battle_text(g,g.w/2+10,y+47,220,"双方锁定后进入指挥准备",12)
		return
	var selected: Dictionary = g.game.find_company(me, g.selected_id)
	var inspecting: Dictionary = g.game.find_company(1-me, g.inspected_enemy)
	var dragging: bool = g._dragging_card()
	var pending: bool = g.preview != g.NO_CELL
	var recent: Dictionary = g.options.recent_edit(g.game) if g.options.standard_ai(g) else {}
	var projected := projected_gold(g)
	_budget(g, bounds, projected)
	var row_y := y + 6
	for slot in cards.size():
		var box := Rect2(bounds.position.x + slot * PITCH, row_y, PITCH, 56)
		_slot(g, box, cards[slot], selected.is_empty() and inspecting.is_empty() and cards[slot] == g.selected_kind)
	var main := Rect2(bounds.end.x - INSET - 104, row_y, 104, 56)
	var aux := Rect2(main.position.x - 46, row_y, 46, 56)
	var hint := ""
	if dragging: return
	if pending:
		var error: String = g.game.placement_error(me, g.selected_kind, g.preview, -1, g.placement_rot, g.placement_density)
		hint = error
		if error == "" and g.placement_density == 1: hint = "疏阵 · 生命 80%"
		_action(g, "cancel", aux, "取消")
		_action(g, "buy", main, "部署 −%d" % g.game.price(me, g.selected_kind), "", true, error == "")
	elif not selected.is_empty():
		var value: int = g.game.sell_value(me, selected)
		var fixed: bool = selected.get("preset", false)
		var free: bool = selected.get("permanent", false)
		var fresh: bool = selected.round == g.game.round_no
		_action(g, "cancel", aux, "完成")
		if fixed:
			_action(g, "preset_sell", main, "不可出售", "", false, false)
		elif (fresh or free) and not recent.is_empty() and recent.label != "招募":
			var refund := Rect2(main.position + Vector2(52, 0), Vector2(52, 56))
			_action(g, "undo_recent", Rect2(main.position, Vector2(52, 56)), "撤销", "undo")
			g.buttons["undo_buy"] = refund
			battle_text(g, refund.get_center().x, refund.get_center().y, 49, "遣散" if free else "退兵", 13)
			battle_text(g, refund.get_center().x, refund.get_center().y + 15, 49, "无退款" if free and value == 0 else "+%d金" % value, 11, WHEAT)
		elif free:
			_action(g, "undo_buy", main, "遣散 · 无退款" if value == 0 else "遣散 +%d" % value)
		elif fresh:
			_action(g, "undo_buy", main, "退兵 +%d" % value)
		else:
			_action(g, "sell", main, "出售 +%d" % value)
	else:
		var title := "确认布阵"
		var enabled := not army.is_empty()
		if g.duel: title = "锁定阵容"
		if g.world or g.flow.daily_active: title = "开始会战"
		if g.world and g.game.editing:
			_action(g,"edit_cancel",aux,"退出")
			enabled = enabled or not g.world.r.army[g.game.city].is_empty()
			title = "解散军团" if enabled and army.is_empty() else "保存阵型"
		elif not recent.is_empty():
			_action(g, "undo_recent", aux, "撤销", "undo")
		elif g.options.standard_ai(g) and g.options.can_reselect(g.game):
			_action(g, "reselect_army", aux, "重选", "undo")
		_action(g, "start", main, title, "", true, enabled)
	if g.notice_time > 0 and not pending: hint = g.notice
	if hint.is_empty() and g.world:
		var r = g.world.r
		var bill: int = r.upkeep(r.player)-r.wage(r.army[g.game.city])+r.wage(g.game.roster())
		hint = "日费 %d · 净%+d" % [bill,r.income(r.player)-bill]
	if hint.is_empty(): return
	var start := bounds.position.x + 8
	var available: float = bounds.size.x - 2 * TOOL_WIDTH - ribbon.COLUMN_GAP - 18
	battle_text(g, start + available * 0.5, y - 51, available, hint, 13, WHEAT if pending or g.notice_time > 0 else BONE)
