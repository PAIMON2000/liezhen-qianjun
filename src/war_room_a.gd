extends RefCounted

# A-direction lobby for the AI room. It keeps the original g.buttons keys and
# delegates every value to the room/options; only the presentation is new.

const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
const Features = preload("res://src/field_features.gd")
const CustomMaps = preload("res://src/custom_maps.gd")
const BotBrain = preload("res://src/bot_brain.gd")

static func draw(g, room) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	if room.picker == "map":
		_map_picker(g, room, ox)
		return
	if room.picker == "difficulty":
		_difficulty_picker(g, room, ox)
		return
	if room.picker.begins_with("faction_"):
		_faction_picker(g, room, ox)
		return
	_backdrop(g, room)
	if AT.mist(g):
		AT.vgrad(g,Rect2(0,0,g.w,66),Color("221a1842"),Color("221a1800"))
		AT.rail(g,53)
		AT.rail(g,268)
		AT.menu(g, "camp_menu", false, true)
		AT.tc(g, ox+320, 41, "人机对战", 22, UI.skin(g).accent,true)
	else:
		AT.menu(g, "camp_menu")
		AT.tc(g, ox + 320, 53, "人机对战", 34, AT.Art.INK)
	_team(g, room, ox + 156, 0)
	_team(g, room, ox + 484, 1)
	_map_card(g, room, ox)
	_formats(g, ox)
	if g.home.a_menu.drawer:
		g.home.a_menu.draw_menu(g, true)


static func _backdrop(g, _room) -> void:
	AT.camp(g)
	if AT.mist(g):
		g.draw_rect(Rect2(0,0,g.w,g.h),Color("50372217"))
		AT.vgrad(g,Rect2(0,g.h-140,g.w,140),Color("15171900"),Color("151719ed"))


static func _team(g, room, cx: float, side: int) -> void:
	var nation: int = g.pixels.factions[side]
	var key := "faction_%d" % side
	var sign_x := cx + (-82 if side == 0 else 82)
	var away: bool = side == 1 and g.pixels.factions[0] == nation
	g.draw_rect(Rect2(sign_x - 1, 156, 3, 59), Color("685139"))
	AT.banner(g, nation, sign_x, 157, 34, away)
	AT.tc(g, cx, 140, ("我方 · " if side == 0 else "敌方 · ") + Pixels.NAMES[nation], 15, AT.IVORY, true)
	for i in 3:
		var kind: int = room.SHOWCASE[nation][i]
		var foot := Vector2(cx + (i - 1) * 44, 213)

		var extent := 28.0
		g.pixels.paint(g, foot - Pixels.foot_offset(kind, extent), kind, side, extent, side == 1)
	if AT.mist(g):
		AT.tc(g,cx,242,"选择阵营",13,AT.IVORY,true)
		AT.Art.rule(g,cx-55,254,110)
	else:
		AT.labeled_button(g, key, Rect2(cx - 60, 220, 120, 36), "选择阵营", false, true, 13)
	g.buttons[key] = Rect2(cx - 75, 114, 150, 148)


static func _map_card(g, room, ox: float) -> void:
	var cx := 320.0 + ox
	var card := Rect2(cx - 80, 78, 160, 174)
	var ink := AT.IVORY if AT.mist(g) else AT.Art.INK
	if AT.mist(g):
		AT.hanging(g,Rect2(cx-93,66,186,201))
	else:
		AT.Art.surface(g, UI.skin(g), card, "paper")
	AT.tc(g, cx, 102, "战场 · 点击更换", 11, ink)
	g._text(cx - 74, 127, 148, Features.map_title(room.map_index), 20, UI.skin(g).accent if AT.mist(g) else ink)
	var field: Texture2D = room.panorama_map if room.map_index > 0 else room.plain
	if field == null:
		field = room.meadow
	var thumb := Rect2(cx - 70, 136, 140, 71)
	if field:
		UI.cover(g, field, thumb)
		if not AT.mist(g): g.draw_rect(thumb, Color("426c6870"))
		g.draw_rect(thumb, Color("947755"), false, 1)
	g.buttons["map"] = Rect2(cx - 80, 78, 160, 130)
	g.buttons["difficulty_prev"] = Rect2(cx - 80, 208, 44, 44)
	g.buttons["difficulty"] = Rect2(cx - 36, 208, 72, 44)
	g.buttons["difficulty_next"] = Rect2(cx + 36, 208, 44, 44)
	g._text(cx - 44, 234, 88, BotBrain.title(g.options.difficulty).replace(" · ", "·"), 13, ink)
	if AT.mist(g):
		AT.ui_icon(g,"back",Vector2(cx-58,230),14,ink)
		AT.ui_icon(g,"next",Vector2(cx+58,230),14,ink)
		return
	AT.tc(g, cx - 58, 236, "‹", 22, AT.Art.INK)
	AT.tc(g, cx + 58, 236, "›", 22, AT.Art.INK)


static func _formats(g, ox: float) -> void:
	var formats := [
		["classic", "经典", g.options.AI_CLASSIC_ROUNDS, g.options.AI_CLASSIC_LIFE, g.options.AI_CLASSIC_GOLD],
		["quick", "快速", g.options.QUICK_ROUNDS, g.options.QUICK_LIFE, g.options.AI_QUICK_GOLD]]
	if not AT.mist(g): AT.Art.surface(g, UI.skin(g), Rect2(90 + ox, 276, 244, 55), "cloth")
	g.draw_rect(Rect2(212 + ox, 285, 1, 37), UI.skin(g).edge)
	for i in 2:
		var mode: Array = formats[i]
		var row := Rect2(90 + ox + i * 122, 276, 122, 55)
		g.buttons[mode[0]] = row
		var active: bool = g.options.quick == (i == 1)
		var cx := row.get_center().x
		var tick := Rect2(cx - 25, 286, 12, 12)
		if AT.mist(g):
			if active: AT.Art.ember(g,row.grow(-2))
		else: g.draw_rect(tick, UI.skin(g).action if active else AT.IVORY, active)
		if active:
			AT.ui_icon(g, "check", tick.get_center(), 16 if AT.mist(g) else 10, AT.Art.INK)
		AT.tc(g, cx + 9, 297, mode[1], 14, AT.IVORY)
		AT.tc(g, cx, 316, "%d回合  %d生命  %d金" % [mode[2], mode[3], mode[4]], 10, AT.IVORY)
	AT.labeled_button(g, "room_continue", Rect2(340 + ox, 276, 86, 55), "自选军团", false, true, 14, true)
	var entries: Array = g.game.openings(0)
	if entries.is_empty(): return
	var direct := Rect2(432 + ox, 276, 121, 55)
	AT.labeled_button(g, "direct_army", direct, "", true, true, 14, true)
	AT.tc(g, direct.get_center().x, 298, "直接布阵", 15, AT.primary_ink(g), true)
	AT.tc(g, direct.get_center().x, 317, "%s · %d金" % [entries[0].name, g.game.ai_opening_cost(0)], 11, AT.primary_ink(g))
	var remaining: int = g.game.gold[0] - g.game.ai_opening_cost(0)
	AT.tc(g, ox + 320, 347, "回合胜利扣对手 1 命 · 直接布阵后余 %d 金" % maxi(0, remaining), 11, AT.IVORY)


static func _picker_top(g, ox: float, title: String) -> void:
	AT.header(g, title, "room_close", "返回")


static func _faction_picker(g, room, ox: float) -> void:
	var side: int = 0 if room.picker == "faction_0" else 1
	_backdrop(g, room)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.36))
	_picker_top(g, ox, "选择我方阵营" if side == 0 else "选择敌方阵营")
	if AT.mist(g):
		AT.Art.veil(g,Rect2(60+ox,53,520,245),0.87)
		AT.Art.rule(g,68+ox,184,504)
	AT.tc(g, 320 + ox, 68, "点击军旗更换 · 双方可选同一阵营，以蓝红区分", 11, AT.IVORY, true)
	for i in room.CIVILIZATIONS.size():
		var id: int = Pixels.NAMES.find(room.CIVILIZATIONS[i])
		if id < 0:
			continue
		var selected: bool = id == g.pixels.factions[side]
		var enabled: bool = id in room.available
		var col: int = i % 8
		var row: int = i / 8
		var area := Rect2(61 + ox + col * 65, 76 + row * 112, 62, 104)
		var key := "country_%d" % id
		g.buttons[key] = area
		var down: bool = g.pressed_key == key and not g.moved
		var fill := Color(5/255.0, 15/255.0, 25/255.0, 0.90 if enabled else 0.42)
		var border: Color = AT.CARD_BORDER if selected or down else (AT.BUTTON_BORDER if enabled else Color(164/255.0, 136/255.0, 88/255.0, 0.14))
		if AT.mist(g):
			if selected or down: AT.Art.ember(g,area)
		else:
			AT.chamfer(g, area, 6.0, fill, border, AT.BUTTON_HIGHLIGHT if enabled else Color.TRANSPARENT)
		var away: bool = side == 1 and id == int(g.pixels.factions[0])
		room.standard(g, id, Vector2(area.get_center().x, area.position.y + 8), 38, away, selected or down, enabled)
		AT.tc(g, area.get_center().x, area.position.y + 80, room.CIVILIZATIONS[i], 11, Color("f0e2c5") if enabled else AT.DISABLED_INK)
		if selected:
			AT.ui_icon(g, "check", Vector2(area.end.x - 10, area.position.y + 10), 11.0, AT.ICON_GOLD)
		elif not enabled:
			AT.tc(g, area.get_center().x, area.position.y + 95, "未开放", 8, AT.DISABLED_INK)
		elif id == int(g.pixels.factions[1 - side]):
			AT.tc(g, area.get_center().x, area.position.y + 95, "可同阵营", 8, Color("9d8968"))


static func _map_thumb(g, room, entry: Dictionary, box: Rect2) -> void:
	room.draw_picker_thumb(g, box, entry)


static func _map_picker(g, room, ox: float) -> void:
	room._ui_g_ref = weakref(g)
	room.cme._g_ref = weakref(g)
	if room.cme.rename_open:
		room.cme.draw_rename(g, room)
		return
	if room.cme.active:
		room.cme.draw(g, room)
		return
	_backdrop(g, room)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.46))
	var head := Rect2(90 + ox, 8, 400, 46)
	if AT.mist(g): AT.Art.veil(g,head,0.9)
	AT.labeled_button(g,"room_close",Rect2(90+ox,9,76,44),"‹ 返回",false,true,13,true)
	for idx in 3:
		var key: String = ["map_tab_std", "map_tab_comp", "map_tab_custom"][idx]
		var area := Rect2(166 + ox + idx * 68, 9, 68, 44)
		AT.labeled_button(g,key,area,["标准","竞技","自定义"][idx],room.map_tab==idx,true,13,true)
	if room.map_tab != 2:
		AT.labeled_button(g,"custom_copy_official",Rect2(370+ox,9,120,44),"存为我的模板",false,true,12,true)
	AT.tc(g,320+ox,69,"选择战场",13,AT.IVORY)
	if room.map_tab == 2:
		_custom_picker(g, room, ox)
		return
	var entries: Array = room.picker_entries()
	var cols := 3
	var width := 166.0
	var height := 80.0
	var gap_x := 10.0
	var gap_y := 8.0
	var total_w := cols * width + (cols - 1) * gap_x
	var start_x := 320.0 + ox - total_w * 0.5
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var area := Rect2(start_x + (i % cols) * (width + gap_x), 78 + (i / cols) * (height + gap_y), width, height)
		var key := "map_pick_%d" % int(entry.index)
		g.buttons[key] = area
		var selected: bool = int(entry.index) == room.map_index
		var down: bool = g.pressed_key == key and not g.moved
		AT.chamfer(g, area, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.90), AT.CARD_BORDER if selected or down else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		var thumb := Rect2(area.position.x + 4, area.position.y + 4, area.size.x - 8, 44)
		_map_thumb(g, room, entry, thumb)
		g.draw_rect(thumb, Color(197/255.0, 158/255.0, 93/255.0, 0.42), false, 1.0)
		if selected:
			g.draw_rect(Rect2(thumb.position, Vector2(18, 18)), Color(3/255.0, 11/255.0, 18/255.0, 0.84))
			AT.ui_icon(g, "check", thumb.position + Vector2(9, 9), 12.0, AT.ICON_GOLD)
		AT.tl(g, area.position.x + 3, area.position.y + 61, str(entry.title), 11, Color("f0e2c5") if selected else Color("eadfc7"), area.size.x - 6.0)
		AT.tl(g, area.position.x + 3, area.position.y + 74, str(entry.tactic), 8, Color("a99a83"), area.size.x - 6.0)
	var hint := "竞技版：少量建筑与小片疏林，左右位置对称而组件异形，战区固定中央" if room.map_tab == 1 else "标准版：保留各地区原貌与随机偏移战区；点上方「存为我的模板」可另存修改"
	AT.tc(g, 320 + ox, 349, hint, 8, Color("b6a587"))


static func _custom_picker(g, room, ox: float) -> void:
	var all_custom := CustomMaps.list_maps()
	var x0 := 60.0 + ox
	var cw := 162.0
	var ch := 46.0
	var gx := 8.0
	var gy := 6.0
	var empty_area := Rect2(x0, 76, cw, ch)
	g.buttons["map_pick_0"] = empty_area
	var empty_selected: bool = room.map_index == 0
	AT.chamfer(g, empty_area, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.92), AT.CARD_BORDER if empty_selected else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tl(g, empty_area.position.x + 10, empty_area.position.y + 19, "空地", 12, Color("f2d8a0") if empty_selected else Color("eadfc7"), cw - 40)
	AT.tl(g, empty_area.position.x + 10, empty_area.position.y + 36, "官方地图 · 无树林与建筑", 8, Color("a99a83"), cw - 20)
	if empty_selected:
		AT.tc(g, empty_area.end.x - 16, empty_area.position.y + 20, "✓", 12, Color("f2d8a0"))

	var create_area := Rect2(x0 + cw + gx, 76, cw, ch)
	g.buttons["custom_new"] = create_area
	AT.chamfer(g, create_area, 6.0, Color(20/255.0, 42/255.0, 32/255.0, 0.92), Color("8fd19a"), AT.BUTTON_HIGHLIGHT)
	AT.tl(g, create_area.position.x + 10, create_area.position.y + 19, "＋ 新建自定义地图", 12, Color("b8f0c2"), cw - 20)
	AT.tl(g, create_area.position.x + 10, create_area.position.y + 36, "复制当前参考模板自由摆放", 8, Color("a5cbb0"), cw - 20)

	var page: int = clampi(int(room.custom_page), 0, maxi(0, (all_custom.size() - 1) / 8))
	var start := page * 8
	for j in 8:
		var idx := start + j
		if idx >= all_custom.size():
			break
		var e: Dictionary = all_custom[idx]
		var slot_pos := j + 2
		var col := slot_pos % 2
		var row := slot_pos / 2
		var area := Rect2(x0 + col * (cw + gx), 76 + row * (ch + gy), cw, ch)
		var key := "map_pick_%d" % int(e["slot"])
		g.buttons[key] = area
		var selected: bool = room.map_index == int(e["slot"])
		var down: bool = g.pressed_key == key and not g.moved
		AT.chamfer(g, area, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.92), Color("f2d8a0") if selected else (AT.CARD_BORDER if down else AT.BUTTON_BORDER), AT.BUTTON_HIGHLIGHT)
		if selected:
			AT.chamfer(g, Rect2(area.position.x, area.position.y + 6, 4, area.size.y - 12), 2.0, Color("d8b263"), Color.TRANSPARENT)
		var style_name := str(Features.MAP_NAMES[clampi(int(e["style"]), 1, 9)])
		AT.tl(g, area.position.x + 10, area.position.y + 19, String(e["name"]), 11, Color("f0e2c5") if selected else Color("eadfc7"), cw - 40)
		AT.tl(g, area.position.x + 10, area.position.y + 36, "%s风格 · 树林%d · 建筑%d" % [style_name, e.get("woods", []).size(), e.get("walls", []).size()], 8, Color("a99a83"), cw - 40)
		if selected:
			AT.tc(g, area.end.x - 16, area.position.y + 20, "✓", 12, Color("f2d8a0"))

	var rx := 404.0 + ox
	var rw := 176.0
	var use_rect := Rect2(rx, 76, rw, 30)
	AT.labeled_button(g, "custom_use", use_rect, "使用空地" if room.map_index == 0 else "使用这张地图", true, true, 11)
	if room.map_index == 0:
		_panel_btn(g, "custom_copy_official", Rect2(rx, 112, rw, 30), "复制为空白草稿")
	else:
		_panel_btn(g, "custom_edit", Rect2(rx, 112, rw, 30), "编辑这张地图")
		_panel_btn(g, "custom_rename", Rect2(rx, 148, rw, 30), "重命名")
		_panel_btn(g, "custom_dup", Rect2(rx, 184, rw, 30), "复制为新副本")
		_panel_btn(g, "custom_delete", Rect2(rx, 220, rw, 30), "确认删除？" if room.custom_del_arm else "删除这张地图")
	_panel_btn(g, "custom_page_prev", Rect2(rx, 258, 84, 28), "‹ 上页")
	_panel_btn(g, "custom_page_next", Rect2(rx + 92, 258, 84, 28), "下页 ›")

	AT.tc(g, rx + rw * 0.5, 299, "第 %d / %d 页" % [page + 1, maxi(1, ceili(float(all_custom.size()) / 8.0))], 9, Color("b6a587"))
	var sel_entry := CustomMaps.get_entry(int(room.map_index)) if Features.is_custom_map(int(room.map_index)) else {}
	if room.map_index == 0:
		AT.tl(g, rx + 2, 318, "当前选中：空地", 10, Color("f2d8a0"), rw - 4)
		AT.tl(g, rx + 2, 333, "直接使用或复制为空白草稿", 9, Color("b6a587"), rw - 4)
	elif not sel_entry.is_empty():
		AT.tl(g, rx + 2, 318, "当前选中：" + String(sel_entry["name"]), 10, Color("f2d8a0"), rw - 4)
		AT.tl(g, rx + 2, 333, "点「使用这张地图」回房间开打", 9, Color("b6a587"), rw - 4)
	else:
		AT.tl(g, rx + 2, 318, "点左侧卡片或新建一张地图", 10, Color("b6a587"), rw - 4)
	AT.tc(g, 320 + ox, 350, "空地可直接使用；自建地图保存在玩家本地，不影响任何官方地图", 8, Color("b6a587"))


static func _panel_btn(g, key: String, rect: Rect2, label: String) -> void:
	g.buttons[key] = rect
	var down: bool = g.pressed_key == key and not g.moved
	AT.chamfer(g, rect, 6.0, AT.BUTTON_FILL_STRONG if down else AT.BUTTON_FILL, AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tc(g, rect.get_center().x, rect.get_center().y + 5, label, 11, Color("eadfc7"))


static func _difficulty_picker(g, room, ox: float) -> void:
	_backdrop(g, room)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.46))
	_picker_top(g, ox, "选择人机难度")
	AT.tc(g, 320 + ox, 62, "仅改变 AI 决策能力，双方资源与兵种属性相同", 9, Color("b6a587"))
	var top := 78.0
	var bottom := 326.0
	var pitch := (bottom - top) / BotBrain.MAX_LEVEL
	for level in range(1, BotBrain.MAX_LEVEL + 1):
		var area := Rect2(60 + ox, top + (level - 1) * pitch, 520, pitch - 4)
		var key := "difficulty_pick_%d" % level
		g.buttons[key] = area
		var selected: bool = level == g.options.difficulty
		var down: bool = g.pressed_key == key and not g.moved
		AT.chamfer(g, area, 6.0, AT.BUTTON_FILL_STRONG if selected or down else AT.BUTTON_FILL, AT.CARD_BORDER if selected or down else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		AT.tl(g, area.position.x + 18, area.get_center().y + 5, BotBrain.title(level), 15, Color("f0e2c5") if selected else Color("d4c7af"), 116)
		AT.tl(g, area.position.x + 138, area.get_center().y + 4, BotBrain.LEVEL_DETAILS[level], 10, Color("d8c8aa") if selected else Color("a99a83"), area.size.x - 160)
		if selected:
			AT.ui_icon(g, "check", Vector2(area.end.x - 20, area.get_center().y), 13.0, AT.ICON_GOLD)
