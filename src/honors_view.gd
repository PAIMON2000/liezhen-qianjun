extends RefCounted

const UI = preload("res://src/pixel_ui.gd")
const Pixels = preload("res://src/pixel_units.gd")
const AT = preload("res://src/ui_a_theme.gd")
const TABS = ["阵营精通", "军团战绩", "成就", "装扮"]
const COLORS = [
	[Color("2e72bc"), Color("f4f1c1")], [Color("bf323c"), Color("ffdc69")],
	[Color("2e448a"), Color("fff4a8")], [Color("17866e"), Color("c4ffec")],
	[Color("3179a0"), Color("c7f6ff")], [Color("6341ac"), Color("ffe3b5")],
	[Color("21625e"), Color("fae6a3")], [Color("812336"), Color("ffd660")],
	[Color("392169"), Color("efa8fd")]
]
# Seven-bit rows keep the same silhouettes in the gallery and on the HUD.
const SIGILS = [
	[8, 42, 28, 62, 127, 0, 62],
	[7, 15, 29, 58, 52, 40, 64],
	[8, 8, 28, 127, 28, 8, 8],
	[65, 99, 119, 62, 28, 8, 28],
	[6, 9, 123, 0, 62, 3, 14],
	[28, 42, 73, 127, 73, 42, 28],
	[8, 28, 54, 99, 65, 28, 127],
	[8, 73, 107, 127, 62, 0, 62],
	[34, 119, 34, 8, 28, 62, 8]
]


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size, key == "honor_back" or key.begins_with("honor_tab_"))

func banner(g: Node2D, box: Rect2, index: int, locked := false) -> void:
	g.room.honor_standard(g, box, index, COLORS[index], SIGILS[index], locked)

func draw(g: Node2D, model: RefCounted) -> void:
	var size := Vector2(UI.content_bounds(g.w).size.x, minf(g.h - 16, 438))
	var frame := Rect2((Vector2(g.w, g.h) - size) / 2, size)
	var all: Dictionary = model.stats()
	var x := frame.position.x
	var y := frame.position.y
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.vgrad(g, Rect2(0, 0, g.w, 60), Color(4/255.0, 12/255.0, 20/255.0, 0.62), Color(4/255.0, 12/255.0, 20/255.0, 0.0))
	if not model.storage_ok:
		g._text(x, y + 14, size.x, "本机荣誉存储不可用", 13, g.RED)
		y += 20
		size.y -= 20
	if AT.mist(g): AT.Art.veil(g,Rect2(x,y,g.w-maxf(x+138,UI.CORNER_SIZE.x+2)-x,44))
	_a_button(g, "honor_back", Rect2(x, y, 128, 44), "返回主菜单", false, true, 14)
	var tab_left := maxf(x + 138, UI.CORNER_SIZE.x + 2)
	var step: float = (g.w - 2 * tab_left + 6) / TABS.size()
	for i in TABS.size():
		var box := Rect2(tab_left + step * i, y, step - 6, 44)
		_a_button(g, "honor_tab_%d" % i, box, TABS[i], model.tab == i, true, 16, true)
	var left := Rect2(x, y + 51, floorf(size.x * 0.335), size.y - 51)
	var right := Rect2(left.end.x + 8, left.position.y, frame.end.x - left.end.x - 8, left.size.y)
	AT.chamfer(g, left, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.82), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	match model.tab:
		0: _mastery(g, model, left, right)
		1: _records(g, model, left, right, all)
		2: _awards(g, model, left, right, all)
		3: _outfit(g, model, left, right)

func _art(g: Node2D, box: Rect2, reserve: float, index: int, emblem := false) -> void:
	var art := Rect2(box.position + Vector2(3, 3), Vector2(box.size.x - 6, box.size.y - reserve - 3))
	var extent := minf(art.size.y - 12, 138)
	if emblem:
		g.room.standard(g, index, art.get_center() - Vector2(0, extent * 0.5), extent * 0.81)
	else:
		banner(g, Rect2(art.get_center() - Vector2.ONE * extent / 2, Vector2.ONE * extent), index)

func _bar(g: Node2D, box: Rect2, fraction: float, color: Color) -> void:
	g.draw_rect(box, UI.INK)
	var fill := box.grow(-1)
	fill.size.x = roundf(fill.size.x * clampf(fraction, 0, 1))
	if fill.size.x >= 1:
		g.draw_rect(fill, color)

func _caption(g: Node2D, box: Rect2, offset: float, value: String, size: int, color: Color) -> void:
	g._text(box.position.x + 6, box.end.y - offset, box.size.x - 12, value, size, color)

func _tile(g: Node2D, key: String, box: Rect2, selected: bool) -> void:
	g.buttons[key] = box
	var down: bool = g.pressed_key == key and not g.moved
	AT.chamfer(g, box, 5.0, Color(8/255.0, 24/255.0, 38/255.0, 0.92) if selected or down else Color(5/255.0, 15/255.0, 25/255.0, 0.78), AT.CARD_BORDER if selected or down else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)

func _mastery(g: Node2D, model: RefCounted, left: Rect2, right: Rect2) -> void:
	_art(g, left, 175, model.faction, true)
	var current: Dictionary = model.mastery(model.faction)
	_caption(g, left, 150, Pixels.NAMES[model.faction], 19, g.GOLD)
	_caption(g, left, 126, "%d 级  ·  %s" % [current.level, model.RANKS[current.level - 1]], 16, g.GREEN)
	_caption(g, left, 103, _progress_text(model, current), 14, g.WHITE)
	_bar(g, Rect2(left.position.x + 14, left.end.y - 94, left.size.x - 28, 8), _progress(model, current), g.GREEN)
	_caption(g, left, 67, "%d 战  ·  %d 胜  ·  统一 %d 次" % [current.games, current.wins, current.clears], 13, g.WHITE)
	UI.divider(g, Vector2(left.get_center().x, left.end.y - 56), left.size.x / 3)
	_caption(g, left, 35, "对战 +10  ·  获胜再 +10", 13, g.DIM)
	_caption(g, left, 14, "残局首胜 +30  ·  统一 +100", 13, g.DIM)
	var pitch := (right.size + Vector2.ONE * 5) / 4
	for i in Pixels.NAMES.size():
		var box := Rect2(right.position + Vector2(i % 4, i / 4) * pitch, pitch - Vector2.ONE * 5)
		var row: Dictionary = model.mastery(i)
		var selected: bool = i == model.faction
		_tile(g, "honor_faction_%d" % i, box, selected)
		var mid := box.get_center()
		g._text(box.position.x + 3, mid.y - 10, box.size.x - 6, Pixels.NAMES[i], 14, g.GOLD if selected else g.WHITE)
		AT.banner(g, i, mid.x - 17, mid.y - 6, 17)
		g._text(mid.x - 6, mid.y + 10, 36, "%d 级" % row.level, 13, g.GREEN if row.xp > 0 else g.DIM)
		_bar(g, Rect2(box.position.x + 8, box.end.y - 11, box.size.x - 16, 5), _progress(model, row), g.GOLD)

func _progress_text(model: RefCounted, row: Dictionary) -> String:
	if row.level >= model.LEVELS.size():
		return "满级  ·  %d 精通" % row.xp
	return "精通  %d / %d" % [row.xp, model.LEVELS[row.level]]

func _progress(model: RefCounted, row: Dictionary) -> float:
	if row.level >= model.LEVELS.size():
		return 1.0
	var base: int = model.LEVELS[row.level - 1]
	return float(row.xp - base) / (model.LEVELS[row.level] - base)

func _records(g: Node2D, model: RefCounted, left: Rect2, right: Rect2, all: Dictionary) -> void:
	_art(g, left, 139, model.equipped("flag"))
	_caption(g, left, 111, model.display_title(), 20, g.GOLD)
	UI.divider(g, Vector2(left.get_center().x, left.end.y - 98), left.size.x / 3)
	_caption(g, left, 75, "累计对战  %d 局" % all.games, 15, g.DIM)
	var rate := "暂无胜率" if not all.games else "胜率 %.1f%%" % (100.0 * all.wins / all.games)
	_caption(g, left, 45, rate, 21, g.GREEN)
	_caption(g, left, 18, "平局计入总场次", 13, g.DIM)
	AT.chamfer(g, right, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.68), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	var headers := ["对战模式", "场次", "胜", "平", "负"]
	var mode_names := ["人机对战", "本地联机", "远程联机", "合计"]
	var tints := [g.WHITE, g.GOLD, g.GREEN, g.DIM, g.RED]
	var unit := (right.size.x - 12) / 6
	var row_height := (right.size.y - 119) / 4
	for col in headers.size():
		var x := right.position.x + 6 + (0 if col == 0 else col + 1) * unit
		var width := unit * (2 if col == 0 else 1)
		g._text(x, right.position.y + 24, width, headers[col], 14, g.DIM)
		for i in 4:
			var row: Dictionary = all[model.MODES[i]] if i < 3 else all
			var values := [mode_names[i], row.wins + row.draws + row.losses, row.wins, row.draws, row.losses]
			var y := right.position.y + 32 + i * row_height
			var fill: Color = Color(8/255.0, 24/255.0, 38/255.0, 0.92) if i == 3 else (Color(5/255.0, 15/255.0, 25/255.0, 0.48) if i % 2 == 0 else Color(5/255.0, 15/255.0, 25/255.0, 0.22))
			g.draw_rect(Rect2(x, y, width, row_height - 2), fill)
			g._text(x + 2, y + row_height / 2 + 5, width - 4, str(values[col]), 16, tints[col])
	var labels := ["残局过关", "一统山河", "阵营精通"]
	var counts := ["%d 天" % all.daily, "%d 次" % all.clears, "%d / 16" % all.factions]
	for i in 3:
		var area := Rect2(right.position.x + 6 + unit * i * 2, right.end.y - 81, unit * 2, 74)
		g._text(area.position.x, area.position.y + 24, area.size.x, labels[i], 14, g.DIM)
		g._text(area.position.x, area.position.y + 55, area.size.x, counts[i], 19, g.GOLD)

func _awards(g: Node2D, model: RefCounted, left: Rect2, right: Rect2, all: Dictionary) -> void:
	_art(g, left, 140, model.equipped("flag"))
	_caption(g, left, 110, "成就  %d / %d" % [all.unlocked, model.SETS.size() - 1], 20, g.GOLD)
	_bar(g, Rect2(left.position.x + 16, left.end.y - 97, left.size.x - 32, 9), float(all.unlocked) / (model.SETS.size() - 1), g.GREEN)
	_caption(g, left, 64, "每项解锁一面军旗", 15, g.WHITE)
	_caption(g, left, 43, "和一个称号", 15, g.WHITE)
	_caption(g, left, 16, "点选成就查看军旗", 13, g.DIM)
	var pitch := (right.size.y - 48) / 4
	for i in 4:
		var index: int = 1 + model.page * 4 + i
		var award: Dictionary = model.SETS[index]
		var done: bool = model.unlocked(index)
		var box := Rect2(right.position.x, right.position.y + pitch * i, right.size.x, pitch - 5)
		_tile(g, "honor_award_%d" % index, box, done)
		var side := minf(54, box.size.y - 10)
		var cy := box.get_center().y
		var x := box.position.x + side + 16
		banner(g, Rect2(box.position.x + 8, cy - side / 2, side, side), index, not done)
		g._text(x, cy - 3, 78, award.title, 16, g.GOLD if done else g.WHITE)
		g._text(x, cy + 16, 78, "军旗 · " + award.flag, 13, g.DIM)
		var width := box.end.x - x - 169
		g._text(x + 86, cy - 1, width, award.task, 14, g.WHITE)
		_bar(g, Rect2(x + 89, cy + 8, width - 6, 6), float(all[award.key]) / award.goal, g.GREEN if done else g.GOLD)
		var status := "已获得" if done else "%d / %d" % [all[award.key], award.goal]
		g._text(box.end.x - 79, cy + 5, 60, status, 14, g.GREEN if done else g.DIM)
		UI.icon(g, "next", Vector2(box.end.x - 14, cy), g.DIM, 1.2)
	_a_button(g, "honor_prev", Rect2(right.position.x, right.end.y - 44, 92, 44), "上一页", false, model.page > 0, 15, false, true)
	_a_button(g, "honor_next", Rect2(right.end.x - 92, right.end.y - 44, 92, 44), "下一页", false, model.page < 1, 15, false, true)
	g._text(right.position.x + 95, right.end.y - 16, right.size.x - 190, "%d  /  2" % [model.page + 1], 15, g.DIM)

func _outfit(g: Node2D, model: RefCounted, left: Rect2, right: Rect2) -> void:
	var step := (right.size.x + 5) / 3
	for i in 3:
		var key: String = ["flag", "title", "skin"][i]
		var box := Rect2(right.position.x + i * step, right.position.y, step - 5, 44)
		_a_button(g, "honor_" + key, box, ["军旗", "称号", "界面外观"][i], key == model.item, true, 15, true)
	if model.item == "skin":
		_skins(g, model, left, right)
		return
	var flag: int = model.preview if model.item == "flag" else model.equipped("flag")
	var award: Dictionary = model.SETS[model.preview]
	var title: String = award.title if model.item == "title" else model.display_title()
	_art(g, left, 143, flag)
	_caption(g, left, 118, title, 20, g.GOLD)
	_caption(g, left, 94, "军旗  ·  " + model.SETS[flag].flag, 15, g.WHITE)
	_caption(g, left, 69, award.task, 13, g.DIM)
	var equipped: int = model.equipped(model.item)
	var current: bool = equipped == model.preview
	var available: bool = model.unlocked(model.preview)
	var action := "装备军旗" if model.item == "flag" else "佩戴称号"
	var label := "已装备" if current else (action if available else "尚未解锁")
	_a_button(g, "honor_equip", Rect2(left.position.x + 8, left.end.y - 52, left.size.x - 16, 44), label, available and not current, available and not current, 16)
	var pitch := Vector2(right.size.x + 5, right.size.y - 44) / 3
	for i in model.SETS.size():
		var box := Rect2(right.position + Vector2(0, 49) + Vector2(i % 3, i / 3) * pitch, pitch - Vector2.ONE * 5)
		var done: bool = model.unlocked(i)
		var selected: bool = i == model.preview
		_tile(g, "honor_preview_%d" % i, box, selected)
		var color: Color = g.GOLD if selected else (g.WHITE if done else g.DIM)
		if model.item == "flag":
			var side := minf(box.size.y - 30, 66)
			banner(g, Rect2(box.get_center().x - side / 2, box.get_center().y - side / 2 - 9, side, side), i, not done)
			g._text(box.position.x + 6, box.end.y - 10, box.size.x - 12, model.SETS[i].flag, 14, color)
		else:
			g._text(box.position.x + 6, box.get_center().y, box.size.x - 12, model.SETS[i].title, 17, color)
			var status := "已装备" if i == equipped else ("可装备" if done else "未解锁")
			g._text(box.position.x + 6, box.get_center().y + 20, box.size.x - 12, status, 13, g.GREEN if done else g.DIM)
		if i == equipped:
			UI.icon(g, "check", Vector2(box.end.x - 13, box.position.y + 13), g.GREEN, 1.4)

func _skins(g: Node2D, model: RefCounted, left: Rect2, right: Rect2) -> void:
	var active: int = model.active_skin()
	var index: int = model.preview
	var owned: bool = model.owns_skin(index)
	var style: Dictionary = UI.SKINS[index]
	var scene := Rect2(left.position + Vector2(4, 4), Vector2(left.size.x - 8, left.size.y - 145))
	# The three landmarks live on the left edge, outside the main menu panels.
	var field := AT.faction_texture(style)
	if field:
		var crop := UI.cover_source(Rect2(Vector2.ZERO,field.get_size()),scene.size)
		crop.position.x = 0
		g.draw_texture_rect_region(field,scene,crop)
	AT.banner(g, Pixels.NAMES.find(style.name), scene.end.x - 39, scene.position.y + 12, 51)
	g.draw_rect(scene, style.trim, false, 1)
	_caption(g, left, 113, style.name, 20, style.accent)
	_caption(g, left, 90, "初始外观" if index == 0 else "赛季外观", 14, g.WHITE)
	_caption(g, left, 68, "已拥有" if owned else "试用至本次游戏退出", 13, g.DIM)
	var button := Rect2(left.position.x + 8, left.end.y - 52, left.size.x - 16, 44)
	if owned:
		var current: bool = active == index and model.equipped("skin") == index
		_a_button(g, "honor_equip", button, "已装备" if current else "装备界面", not current, not current, 16)
	else:
		_a_button(g, "honor_try", button, "结束试用" if active == index else "试用界面", true, true, 16)
	var pitch := (right.size.x + 5) / UI.SKINS.size()
	for i in UI.SKINS.size():
		var key := "honor_preview_%d" % i
		var box := Rect2(right.position + Vector2(i * pitch, 49), Vector2(pitch - 5, right.size.y - 49))
		g.buttons[key] = box
		var scheme: Dictionary = UI.SKINS[i]
		var selected_skin: bool = i == index
		var down: bool = g.pressed_key == key and not g.moved
		AT.hanging(g,box.grow_individual(8,11,8,6),scheme)
		if selected_skin or down:
			g.draw_rect(box.grow(-1),scheme.accent,false,2)
		var mid := box.get_center()
		AT.banner(g, Pixels.NAMES.find(scheme.name), mid.x, mid.y - 87, 59)
		g._text(box.position.x+4, mid.y + 13, box.size.x-8, scheme.name, 17, scheme.accent)
		g._text(box.position.x+4, mid.y + 36, box.size.x-8, scheme.place, 12, g.DIM)
		AT.Art.rule(g,box.position.x+14,mid.y+53,box.size.x-28,scheme.trim)
		var status := "已拥有" if model.owns_skin(i) else "可试用"
		if i == active:
			status = "已装备" if model.equipped("skin") == i else "试用中"
		g._text(box.position.x, mid.y + 81, box.size.x, status, 14, g.GREEN if i == active else g.DIM)
