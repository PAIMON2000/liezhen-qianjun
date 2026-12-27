extends RefCounted

const Marks = preload("res://src/field_marks.gd")
const Book = preload("res://src/policy_book.gd")
const Art = preload("res://src/policy_art.gd")
const AT = preload("res://src/ui_a_theme.gd")
const KINDS := ["被动", "奇观", "经济", "战术"]
var cards = preload("res://src/policy_cards.gd").new()
var expanded := -1
var editing := false
var moving := -1
var hover := Vector2i(-1, -1)
var grab := Vector2.ZERO

func reset() -> void:
	expanded = -1
	cards.reset()
	editing = false
	cancel()

func cancel() -> void:
	cards.cancel()
	moving = -1
	hover = Vector2i(-1, -1)
	grab = Vector2.ZERO

func pending(g) -> bool:
	return g.game.phase == "deploy" and g.game.policies_enabled and g.game.policy_due(g._my_side()) and (not g.duel or g.duel.failed == "")

func can_view(g) -> bool:
	return g.game.passives_active() or (g.world != null and g.game.phase == "battle")

func choose(g, slot: int) -> void:
	if slot < 0 or not pending(g):
		return
	var model = g.game
	var me: int = g._my_side()
	if not model.choose_policy(me, slot):
		g._deny("本回合无法再选国策")
		return
	if g.duel:
		model.auto_militia(me)
	g._clear_selection()
	g.sound.play_effect("confirm")
	cards.reset()
	if model.site_limit(me) > 0:
		begin(g)
	else:
		g._notify("国策已生效 · " + Book.title_for(model.faction_id(me), slot))
	g.queue_redraw()

func begin(g) -> void:
	editing = true
	g.deploy_shift = 0.0
	g.deploy_overview = false
	g.deploy_center = g._deploy_home_center()
	g.deploy_zoom = 1.0
	g.dialog = ""
	g._clear_selection()
	g._cancel_gesture()

func action(g, key: String) -> bool:
	if key == "policies" and can_view(g):
		g.dialog = "policies"
		g.queue_redraw()
		return true
	if not g.game.policies_enabled:
		return false
	var model = g.game
	if key == "edit_sites":
		begin(g)
	elif key == "site_done":
		if not model.placement_complete(g._my_side()):
			g._deny("请布置所有位置，或点一键布置")
		else:
			editing = false
			g._clear_selection()
	elif key == "site_finish_auto":
		if not editing or not g.options.standard_ai(g) or not model.sites[0].is_empty(): return true
		if model.auto_sites(0) and model.placement_complete(0):
			editing = false
			g._clear_selection()
			g.sound.play_effect("place")
			g._notify("已自动布置，可在国策中重新调整")
		else:
			g._deny("空间不足，请手动调整位置")
	elif key == "site_auto":
		if not model.auto_sites(g._my_side()):
			g._deny("空间不足，请调整位置")
		else:
			g.sound.play_effect("place")
	elif key == "site_clear":
		model.sites[g._my_side()].clear()
	elif key == "start" and model.phase == "deploy" and not model.placement_complete(g._my_side()):
		begin(g)
		g._deny("请完成国策布置")
	else:
		return false
	g.queue_redraw()
	return true

# 与图鉴共用 policy_entries：我方、敌方两列各列 1 项被动 + 3 项可选国策的完整说明。
func detail_columns(g) -> Array:
	var game = g.game
	var city_preview: bool = not game.policies_enabled and (g.world != null or game.faction_passives_enabled)
	var me: int = g._my_side()
	var out := []
	for i in 2:
		var side: int = me ^ i
		var faction_index := int(game.factions[side])
		var pick := int(game.policy[side])
		var hint := "第 %d 回合可选" % game.policy_round() if pick < 0 else "已选定"
		if pick < 0 and game.phase != "opening" and game.round_no >= game.policy_round():
			hint = "开战后揭晓敌方国策" if i == 1 else "待选择国策"
		var entries: Array = g.book.policy_entries(game, faction_index, true)
		# The codex compares modes. A match only needs its own numbers.
		for slot in 3:
			if city_preview:
				entries[slot + 1].lines = ["需在竞技模式中使用"]
				continue
			var id: String = game.faction_id(side)
			if Book.lines(id, slot, true) != Book.lines(id, slot, false):
				entries[slot + 1].lines = Array(Book.lines(id, slot, game.cfg.rounds == 7))
		if city_preview:
			hint = "城邦会战无三选一"
			pick = -1
			match game.faction_id(side):
				"tsardom": entries[0].lines = ["每次战败额外获得 25 金"]
				"north_sea": entries[0].lines = ["每场战斗敌方每有一队退场，获得 5 金，最多 30 金"]
				"zhendan": entries[0].lines = ["每次获胜额外获得 30 金"]
				"pharaoh": entries[0].lines = ["每日额外获得 15 金"]
				"sultanate": entries[0].lines = ["国库每存 50 金，每日获得 5 金利息，最多 25 金"]
				"crowns": entries[0].lines = ["每日首次招募主力部队少花 15 金"]
		out.append({
			"side": side,
			"faction_index": faction_index,
			"id": game.faction_id(side),
			"title": ("我方" if i == 0 else "敌方") + " · " + str(g.Pixels.NAMES[faction_index]),
			"pick": pick,
			"hint": hint,
			"entries": entries,
		})
	return out

func _wrap(g, value: String, width: float, size: int) -> Array[String]:
	var lines: Array[String] = []
	var line := ""
	for ch in value:
		if AT.measure(g,line+ch,size) > width:
			lines.append(line)
			line = ""
		line += ch
	if line != "": lines.append(line)
	return lines

func details(g) -> void:
	g.buttons.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var game = g.game
	var wid: float = g.UI.content_bounds(g.w).size.x
	var x: float = g.UI.content_bounds(g.w).position.x
	AT.header(g, "阵营国策", "close", "返回")
	var edit: bool = game.phase == "deploy" and game.site_limit(g._my_side()) > 0 and (not g.duel or not g.duel.locked)
	var body_top := 70.0
	var body_bottom: float = g.h - (44.0 if edit else 8.0)
	var col_gap := 8.0
	var col_w := (wid - col_gap) * 0.5
	var head_h := 28.0
	var row_gap := 4.0
	var rows_top := body_top + head_h + 2.0
	var row_h := (body_bottom - rows_top - row_gap * 3.0) / 4.0
	var cols := detail_columns(g)
	if expanded >= 0:
		var col: Dictionary = cols[expanded / 4]
		var index := expanded % 4
		var item: Dictionary = col.entries[index]
		var panel := Rect2(x+12,76,wid-24,244)
		AT.Art.veil(g,panel,0.95)
		AT.tc(g,g.w/2,110,col.title+"  ·  "+item.title,18,AT.TITLE)
		var content := _wrap(g,"  ".join(item.lines),panel.size.x-48,15)
		for j in content.size():
			AT.tl(g,panel.position.x+24,141+j*20,content[j],15,AT.IVORY,panel.size.x-48)
		AT.labeled_button(g,"policy_collapse",Rect2(g.w/2-84,266,168,44),"返回对比",true)
		return
	for i in 2:
		var col: Dictionary = cols[i]
		var side := int(col.side)
		var away: bool = side == 1 and game.factions[0] == game.factions[1]
		var cx := x + i * (col_w + col_gap)
		AT.chamfer(g, Rect2(cx, body_top, col_w, head_h), 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.92), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		g.room.standard(g, game.factions[side], Vector2(cx + 14, body_top + 3), 16, away)
		g.renderer.text(g, cx + 26, body_top + 19, col_w - 138, col.title, 14, AT.TITLE if i == 0 else AT.IVORY, null, HORIZONTAL_ALIGNMENT_LEFT)
		g.renderer.text(g, cx + col_w - 114, body_top + 18, 108, col.hint, 10, AT.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT)
		for row in 4:
			var entry: Dictionary = col.entries[row]
			var chosen: bool = int(col.pick) >= 0 and row - 1 == int(col.pick)
			var box := Rect2(cx, rows_top + row * (row_h + row_gap), col_w, row_h)
			AT.chamfer(g, box, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.90 if chosen else 0.78), AT.CARD_BORDER if chosen else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
			var accent: Color = g.pixels.inks[side] if row == 0 else [g.UI.AQUA, g.UI.GOLD, Color("85caff")][row - 1]
			if chosen:
				accent = g.GOLD
			g.draw_rect(Rect2(box.position.x + 1, box.position.y + 5, 3, box.size.y - 10), accent)
			var art_size := minf(row_h - 12.0, 38.0)
			var art := Rect2(box.position.x + 8, box.position.y + (row_h - art_size) * 0.5, art_size, art_size)
			if row == 0:
				g.room.standard(g, game.factions[side], Vector2(art.get_center().x, art.position.y), art_size * 44.0 / 54.0, away)
			else:
				Art.draw(g, col.id, row - 1, art, Color.WHITE, away)
			var tx := art.end.x + 10.0
			var tag_w := 38.0 if chosen else 0.0
			var text_w := box.end.x - tx - 10.0 - tag_w
			var lines: Array = entry.lines
			var dense_lines := lines.size() >= 3 or row_h < 58.0
			var title_base := box.position.y + (14.0 if dense_lines else 17.0)
			g.renderer.text(g, tx, title_base, text_w, "%s · %s" % [KINDS[row], entry.title], 12 if dense_lines else 13, accent, null, HORIZONTAL_ALIGNMENT_LEFT)
			if chosen:
				g.renderer.text(g, box.end.x - 38.0, title_base, 32.0, "已选", 11, g.GOLD, null, HORIZONTAL_ALIGNMENT_RIGHT)
			if lines.is_empty():
				continue
			var visible: Array[String] = []
			for line in lines:
				visible.append_array(_wrap(g,str(line),text_w,11))
			var limit := 3 if row_h >= 55 else 2
			if visible.size() > limit:
				g.buttons["policy_more_%d" % (i*4+row)] = box
				visible = _wrap(g,str(lines[0]),text_w,11)
				if visible.size() >= limit:
					visible.resize(limit-1)
					visible[-1] = visible[-1].left(-1) + "…"
				visible.append("查看完整说明 ›")
			for j in visible.size():
				var more := visible[j] == "查看完整说明 ›"
				AT.tl(g,tx,title_base+13+j*12,visible[j],11,AT.TITLE if more else AT.IVORY,text_w)
	if edit:
		var action := Rect2(g.w * 0.5 - 90, g.h - 44, 180, 44)
		AT.labeled_button(g, "edit_sites", action, "调整布置", true)

func bar(g, y: float) -> void:
	var model = g.game
	var me: int = g._my_side()
	var id = model.faction_id(me)
	var title = Book.title_for(id, 0)
	var size = model.site_size(me)
	var label = "%s　%d / %d　·　%d×%d 格" % [title, model.sites[me].size(), model.site_limit(me), size.x, size.y]
	var hint = "点阵地放置，拖动调整，点已放的图案收回"
	if id == "zhendan": hint = "点选或拖动放置，可覆盖友军，点墙收回"
	if id in ["khanate", "fusang"]:
		hint = "标记最近的己方" + ("骑兵，开战从侧翼出击" if id == "khanate" else "部队，开战时生成分身")
		var cell := _marker_cell(g)
		if cell != g.NO_CELL:
			var target := _marked_company(model, cell, me)
			if target.is_empty():
				hint = "当前没有骑兵，招募骑兵后生效" if id == "khanate" else "当前没有部队，招募部队后生效"
			else:
				var name: String = model.unit(target.kind).name
				if id == "khanate":
					hint = name + ("  ·  从上侧出击" if cell.y < model.ROWS / 2 else "  ·  从下侧出击")
				else:
					hint = "开战时复制  ·  " + name
	if g.notice_time > 0: hint = g.notice
	var mid = y + g._deploy_height() * 0.5
	g.draw_rect(Rect2(0, y, g.w, 1), Color(183/255.0, 146/255.0, 87/255.0, 0.42))
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	g.buttons["site_token"] = Rect2(bounds.position.x + 6, mid-33, 68, 66)
	Art.draw(g, id, 0, Rect2(bounds.position.x + 14,mid-27,52,52))
	var area = bounds.size.x - 355
	g._text(bounds.position.x + 80,mid-7,area,label,16,g.GOLD)
	g._text(bounds.position.x + 80,mid+16,area,hint,12,g.WHITE)
	AT.labeled_button(g, "site_clear", Rect2(bounds.end.x-268, mid-25, 84, 50), "重摆", false, not model.sites[me].is_empty(), 14)
	var empty: bool = g.options.standard_ai(g) and model.sites[me].is_empty()
	AT.labeled_button(g, "site_auto", Rect2(bounds.end.x-179, mid-25, 84, 50), "预排" if empty else "一键布置", false, true, 14)
	if empty:
		AT.labeled_button(g, "site_finish_auto", Rect2(bounds.end.x-90, mid-25, 84, 50), "自动完成", true, true, 14)
	else:
		AT.labeled_button(g, "site_done", Rect2(bounds.end.x-90, mid-25, 84, 50), "完成布置", model.placement_complete(me), true, 14)

func press(g, point: Vector2) -> void:
	var game = g.game
	var me: int = g._my_side()
	var local = g.unproject(point) - game.zone(me).position
	var size: Vector2i = game.site_size(me)
	moving = -1
	grab = Vector2.ZERO
	if g.field.has_point(point):
		var here = Vector2i((local/game.PITCH).floor())
		for i in game.sites[me].size():
			var cell: Vector2i = game.sites[me][i]
			if Rect2i(cell, size).has_point(here):
				moving = i
				grab = Vector2(cell) + Vector2(size) / 2 - local / game.PITCH
				break
	motion(g, point)

func motion(g, point: Vector2) -> void:
	var game = g.game
	var me: int = g._my_side()
	var pos: Vector2 = g.unproject(point)
	hover = g.NO_CELL
	if g.field.has_point(point) and game.zone(me).has_point(pos):
		var size: Vector2i = game.site_size(me)
		var top = (pos - game.zone(me).position)/game.PITCH + grab - Vector2(size)/2
		hover = Vector2i(top.round()).clamp(Vector2i.ZERO,game.GRID-size)
	g.queue_redraw()

func release(g, point: Vector2) -> void:
	motion(g, point)
	var game = g.game
	var me: int = g._my_side()
	if moving >= 0 and not g.moved:
		game.remove_site(me, moving)
		g.sound.play_effect("back")
	elif hover != g.NO_CELL:
		var original = game.sites[me].duplicate()
		if moving >= 0: game.remove_site(me, moving)
		if not game.place_site(me, hover):
			game.sites[me] = original
			g._deny("位置重叠或数量已满，请拖动已放置的图案")
		else:
			g.notice_time = 0
			g.sound.play_effect("place")
	cancel()
	g.queue_redraw()

func _marker_cell(g) -> Vector2i:
	var placed: Array = g.game.sites[g._my_side()]
	if g.gesture == "site" and hover != g.NO_CELL and (placed.is_empty() or moving >= 0):
		return hover
	return g.NO_CELL if placed.is_empty() else placed[0]

func _marked_company(model, cell: Vector2i, me: int = 0) -> Dictionary:
	var troops: Array = model.armies[me]
	var marker: Vector2 = model.zone(me).position + (Vector2(cell) + Vector2.ONE * 0.5) * model.PITCH
	var index: int = model.BattleRules.nearest_to_marker(model, troops, marker, model.faction_id(me) == "khanate")
	return troops[index] if index >= 0 else {}

func preview(g) -> void:
	var me: int = g._my_side()
	if editing and g.game.faction_id(me) in ["fusang", "khanate"]:
		var cell := _marker_cell(g)
		if cell != g.NO_CELL:
			var target := _marked_company(g.game, cell, me)
			if not target.is_empty():
				var area: Rect2i = g.game.company_rect(target)
				var origin: Vector2 = g.game.zone(me).position + Vector2(area.position) * g.game.PITCH
				var end: Vector2 = origin + Vector2(area.size) * g.game.PITCH
				Marks.footprint(g, Rect2(g.project(origin), g.project(end) - g.project(origin)).grow(1), Marks.GOLD, true)
	if not editing or g.gesture != "site" or hover == g.NO_CELL: return
	var size = g.game.site_size(me)
	var valid = moving >= 0 or g.game.sites[me].size() < g.game.site_limit(me)
	for i in g.game.sites[me].size():
		if i != moving and Rect2i(g.game.sites[me][i], size).intersects(Rect2i(hover, size)):
			valid = false
	var origin = g.game.zone(me).position + Vector2(hover)*g.game.PITCH
	var box = Rect2(g.project(origin), g.project(origin+Vector2(size)*g.game.PITCH)-g.project(origin))
	var ink = g.GREEN if valid else g.RED
	Marks.footprint(g, box, Marks.soft(ink), true)
