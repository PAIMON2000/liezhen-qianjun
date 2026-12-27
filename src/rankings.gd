extends RefCounted

const UI = preload("res://src/pixel_ui.gd")
const Pixels = preload("res://src/pixel_units.gd")
const AT = preload("res://src/ui_a_theme.gd")
const TABS = ["群英榜", "山河志", "争锋榜", "功勋录", "每日榜"]
const ICON = ["crown", "pve", "ai", "book", "star"]
const LIMIT = 5
var sync = preload("res://src/rank_sync.gd").new()
var return_dialog := ""
var tab := 0
var faction := 0
var personal := -1
var by_rate := false
var choosing := false
var hall := false
var hall_page := 0
var page := 0
var _rows := 0

func setup(records, daily_data = null) -> void:
	sync.setup(records, daily_data)

func tick(delta: float) -> bool:
	return sync.tick(delta)

func open(current: int, initial_tab: int = 0, back_to: String = "") -> void:
	faction = current
	personal = -1
	tab = clampi(initial_tab, 0, TABS.size() - 1)
	return_dialog = back_to
	by_rate = false
	choosing = false
	hall = false
	sync.leaders.clear()
	_select(true)

func _key() -> String:
	match tab:
		0: return "rate" if by_rate else "total"
		1: return "clear_%d" % faction
		2: return "pvp_%d" % faction
		4: return "daily"
	return ""

func _select(refresh: bool = false) -> void:
	page = 0
	sync.show(_key(), refresh)

# False closes the page. The picker never mutates the current party.
func handle(key: String) -> bool:
	if hall:
		if key == "rank_back":
			hall = false
			_select()
		elif key in ["rank_next", "rank_prev", "rank_refresh"]:
			if key == "rank_refresh":
				sync.leaders.clear()
				sync.connect_host()
			else:
				hall_page = clampi(hall_page + (1 if key == "rank_next" else -1), 0, 3)
			_hall_load()
		elif key.begins_with("rank_open_"):
			var id = key.get_slice("_", 3).to_int()
			if id >= 0 and id < Pixels.NAMES.size():
				hall = false
				faction = id
				tab = 1 if key.get_slice("_", 2) == "clear" else 2
				_select(true)
		return true
	if choosing:
		if key == "rank_back":
			choosing = false
		elif key.begins_with("rank_pick_"):
			var id = key.trim_prefix("rank_pick_").to_int()
			if id >= Pixels.NAMES.size() or id < (-1 if tab == 3 else 0):
				return true
			if tab == 3:
				personal = id
			else:
				faction = id
			choosing = false
			_select()
		return true
	if key.begins_with("rank_tab_"):
		tab = clampi(key.trim_prefix("rank_tab_").to_int(), 0, TABS.size() - 1)
		_select()
	elif key in ["rank_wins", "rank_rate"]:
		by_rate = key == "rank_rate"
		_select()
	elif key == "rank_pick":
		if tab in [1, 2, 3]: choosing = true
	elif key == "rank_daily_go":
		sync.active = ""
		return false
	elif key == "rank_hall":
		hall = true
		hall_page = 0
		_hall_load()
	elif key == "rank_refresh":
		_select(true)
	elif key in ["rank_prev", "rank_next"]:
		page = clampi(page + (1 if key == "rank_next" else -1), 0, _pages() - 1)
	elif key == "rank_back":
		sync.active = ""
		return false
	return true

func _pages() -> int:
	return maxi(1, ceili(float(_rows) / LIMIT))


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size, key.begins_with("rank_tab_") or (key == "rank_back" and not hall and not choosing))


func draw(g) -> void:
	var width = UI.content_bounds(g.w).size.x
	var height = minf(g.h - 16, 430)
	var x = (g.w - width) / 2
	var y = (g.h - height) / 2
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.vgrad(g, Rect2(0, 0, g.w, 60), Color(4/255.0, 12/255.0, 20/255.0, 0.62), Color(4/255.0, 12/255.0, 20/255.0, 0.0))
	if hall:
		_hall(g, Rect2(x, y, width, height))
		return
	var total_width = floorf(width * 0.325)
	var left = Rect2(x, y + 53, total_width, height - 53)
	var right = Rect2(left.end.x + 9, left.position.y, width - total_width - 9, left.size.y)
	_tabs(g, x, y)
	_banner(g, left)
	if tab == 3:
		_personal(g, right)
	else:
		_board(g, right)
	if choosing:
		_picker(g, Rect2(x, y, width, height))

func _navigation(g, x: float, y: float) -> void:
	_a_button(g, "rank_back", Rect2(x, y, 80, 44), "返回", false, true, 14)

func _refresh_enabled() -> bool:
	return sync.state != "loading" and not sync.pending.has(_key()) and sync.bridge != null

func _tabs(g, x: float, y: float) -> void:
	var left = maxf(x + 92, UI.CORNER_SIZE.x + 2)
	if AT.mist(g): AT.rail(g,y+48)
	_navigation(g, x, y)
	var step = (g.w - 2 * left + 6) / TABS.size()
	for i in TABS.size():
		var box = Rect2(left + step * i, y, step - 6, 44)
		var compact = box.size.x < 88
		_a_button(g, "rank_tab_%d" % i, box, TABS[i] if compact else "", i == tab, true, 16, true)
		if compact: continue
		UI.icon(g, ICON[i], box.get_center() - Vector2(29, 0), g.GOLD if i == tab else g.GOLD, 1.65)
		g._text(box.get_center().x - 15, UI.text_baseline(box, 16), 54, TABS[i], 16, g.GOLD if i == tab else g.WHITE)

func _banner(g, box: Rect2) -> void:
	var x = box.position.x
	var y = box.position.y
	var width = box.size.x
	var bottom = box.end.y
	var id = personal if tab == 3 else (-1 if tab in [0, 4] else faction)
	var art = Rect2(x + 3, y + 3, width - 6, box.size.y - 178)
	AT.chamfer(g, box, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.82), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var center = art.get_center()
	if id >= 0:
		g.room.standard(g, id, center - Vector2(0, minf(art.size.y - 5, 146) / 2), minf(art.size.y - 5, 146) * 0.81)
	else:
		var bw := minf(62.0, width * 0.29)
		var bh := bw * 54.0 / 44.0
		var top_y := art.get_center().y - bh * 0.5
		for side in 2:
			var nation = g.home.showcase[side]
			g.room.standard(g, nation, Vector2(x + width * (0.22 if side == 0 else 0.78), top_y), bw)
		var crest = "book" if tab == 3 else ("star" if tab == 4 else "crown")
		var crest_at := Vector2(x + width * 0.5, art.get_center().y - 2)
		UI.icon(g, crest, crest_at + Vector2(0, 1), UI.INK, 1.6)
		UI.icon(g, crest, crest_at, g.GOLD, 1.6)
	var title = ["运筹帷幄" if by_rate else "天下无双", "一统山河", "勇冠三军", "个人战绩", "每日残局"][tab]
	if tab == 3 and not sync.alias_name.is_empty():
		title = sync.player_name if not sync.player_name.is_empty() else sync.alias_name
	g._text(x + 8, bottom - 146, width - 16, title, 19, g.GOLD)
	UI.divider(g, Vector2(x + width / 2, bottom - 132), 56)
	var info = ["我的总胜率" if by_rate else "我的总胜场", "我的通关次数", "我的阵营胜场", "远程对战场次", "今日最佳"][tab]
	var row = sync.career.row(id)
	var value = ["%.2f%%" % row.rate if by_rate else "%d 胜" % row.wins, "%d 次" % row.clears,
		"%d 胜" % row.wins, "%d 场" % row.games, "%d 分" % (sync.daily.best if sync.daily else 0)][tab]
	if tab == 0 and by_rate and not row.games:
		value = "暂无"
	g._text(x + 6, bottom - 109, width - 12, info, 14, g.DIM)
	g._text(x + 6, bottom - 81, width - 12, value, 23)
	var daily_note = "北京时间零点重置"
	if _local_daily_mode():
		daily_note = "本机最佳 · 全服榜未接入" if sync.state != "ready" else "本机最佳 · 全服日榜未开放"
	var note = ["满 30 场可上榜" if by_rate else "按整局胜场排名", "每统一 96 城记一次", "只计远程对战", sync.save_label(), daily_note][tab]
	g._text(x + 4, bottom - 60, width - 8, note, 13, g.GREEN if tab == 3 else g.DIM)
	if tab == 0:
		_a_button(g, "rank_hall", Rect2(x + 8, bottom - 52, width - 16, 44), "诸国榜首", false, true, 15)
	elif tab == 4:
		_a_button(g, "rank_daily_go", Rect2(x + 8, bottom - 52, width - 16, 44), "前往今日残局", false, true, 16)
	else:
		var selector = Rect2(x + 8, bottom - 52, width - 16, 44)
		_a_button(g, "rank_pick", selector, "")
		g._text(x + 16, bottom - 24, width - 44, Pixels.NAMES[id] if id >= 0 else "全部阵营", 16)
		UI.icon(g, "next", selector.end - Vector2(20, 22), g.GOLD, 1.6)

func _status(key: String) -> Array:
	match sync.state:
		"platform": return ["全服榜需要平台支持", "可在功勋录查看本机战绩"]
		"config": return ["榜单尚未开放", "可在功勋录查看个人战绩"]
		"account": return ["暂时无法读取账号", "请确认已登录，再点刷新"]
		"loading": return ["正在读取榜单", ""]
	if key not in sync.available:
		return ["榜单尚未开放", "可在功勋录查看个人战绩"]
	if sync.pending.has(key):
		return ["正在读取榜单", ""]
	if sync.failed.has(key):
		return ["暂时无法读取榜单", "请稍后刷新"]
	return ["虚位以待", "等待首位上榜的将领"]

func _local_daily_mode() -> bool:
	return tab == 4 and (sync.state in ["platform", "config"] or (sync.state == "ready" and "daily" not in sync.available))

func _local_daily(g, box: Rect2) -> void:
	var rows = sync.daily.history_rows() if sync.daily else []
	_rows = rows.size()
	page = mini(page, _pages() - 1)
	var x = box.position.x
	var y = box.position.y
	var w = box.size.x
	var footer = box.end.y - 48
	AT.chamfer(g, box, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.66), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 23, 69, "名次", 14, g.DIM)
	g._text(x + 69, y + 23, w - 175, "挑战日期", 14, g.DIM)
	g._text(box.end.x - 106, y + 23, 106, "分数", 14, g.DIM)
	var step = (box.size.y - 127) / LIMIT
	if rows.is_empty():
		var center = Vector2(box.get_center().x, y + 32 + step * LIMIT / 2)
		UI.icon(g, "star", center - Vector2(0, 34), UI.BRASS, 3)
		g._text(x + 10, center.y + 10, w - 20, "本机还没有残局成绩", 17)
		g._text(x + 10, center.y + 36, w - 20, "进入今日残局挑战即可记录", 14, g.DIM)
	else:
		for i in LIMIT:
			var index = page * LIMIT + i
			if index >= _rows:
				break
			var row = rows[index]
			var at = y + 33 + i * step
			g.draw_rect(Rect2(x + 4, at, w - 8, step - 2), Color(5/255.0, 15/255.0, 25/255.0, 0.42) if i % 2 == 0 else Color(5/255.0, 15/255.0, 25/255.0, 0.18))
			g._text(x, at + step / 2 + 5, 69, str(index + 1), 16, g.WHITE)
			g._text(x + 69, at + step / 2 + 5, w - 175, str(row.day), 16, g.WHITE)
			g._text(box.end.x - 106, at + step / 2 + 5, 106, str(int(row.score)), 17, g.GOLD)
	g.draw_rect(Rect2(x + 5, footer - 42, w - 10, 36), Color(g.GOLD, 0.14))
	g._text(x + 8, footer - 19, w * 0.36, "今日最佳", 15, g.GREEN)
	g._text(x + w * 0.36, footer - 19, w * 0.64 - 8, "%d 分" % (sync.daily.best if sync.daily else 0), 16, g.GREEN)
	_a_button(g, "rank_prev", Rect2(x + 6, footer - 2, 84, 44), "上一页", false, page > 0, 14, false, true)
	_a_button(g, "rank_next", Rect2(box.end.x - 90, footer - 2, 84, 44), "下一页", false, page + 1 < _pages(), 14, false, true)
	g._text(x + 92, footer + 25, w - 184, "%d  /  %d" % [page + 1, _pages()], 15, g.DIM)

func _board(g, box: Rect2) -> void:
	if _local_daily_mode():
		_local_daily(g, box)
		return
	var key = _key()
	var data = sync.boards.get(key, {})
	var rows = data.get("rows", [])
	_rows = rows.size()
	page = mini(page, _pages() - 1)
	var x = box.position.x
	var y = box.position.y
	var w = box.size.x
	var footer = box.end.y - 48
	var unit = "胜率" if key == "rate" else ("通关次数" if tab == 1 else ("分数" if tab == 4 else "胜场"))
	AT.chamfer(g, box, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.76), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	_a_button(g, "rank_refresh", Rect2(box.end.x - 64, y + 2, 58, AT.TOUCH_HEIGHT), "刷新", false, _refresh_enabled(), 13)
	var chips_left := box.end.x - (172.0 if tab == 0 else 64.0)
	if tab == 0:
		_a_button(g, "rank_wins", Rect2(box.end.x - 172, y + 2, 48, AT.TOUCH_HEIGHT), "胜场", not by_rate, true, 13, true)
		_a_button(g, "rank_rate", Rect2(box.end.x - 118, y + 2, 48, AT.TOUCH_HEIGHT), "胜率", by_rate, true, 13, true)
		g._text(x, y + 29, 69, "名次", 14, g.DIM)
		g._text(x + 69, y + 29, maxf(40.0, chips_left - (x + 69) - 6), "仅显示昵称", 13, g.DIM)
	else:
		g._text(x, y + 29, 69, "名次", 14, g.DIM)
		g._text(x + 69, y + 29, maxf(40.0, chips_left - 108 - (x + 69)), "仅显示昵称", 13, g.DIM)
		g._text(chips_left - 108, y + 29, 102, unit, 13, g.DIM)
	var step = (box.size.y - 143) / LIMIT
	if rows.is_empty():
		var status = _status(key)
		var center = Vector2(box.get_center().x, y + 50 + step * LIMIT / 2)
		UI.pennant(g, center - Vector2(0, 40), 44, UI.skin(g), ICON[tab])
		g._text(x + 10, center.y + 10, w - 20, status[0], 17)
		g._text(x + 10, center.y + 36, w - 20, status[1], 14, g.DIM)
	else:
		for i in LIMIT:
			var index = page * LIMIT + i
			if index >= _rows:
				break
			var row = rows[index]
			var rank = int(row.rank)
			var at = y + 50 + i * step
			var ink = [g.WHITE, g.GOLD, Color("c1e2ff"), Color("f6b28e")][rank] if rank in [1, 2, 3] else g.WHITE
			var fill = Color(8/255.0, 24/255.0, 38/255.0, 0.72) if rank == 1 else (Color(5/255.0, 15/255.0, 25/255.0, 0.44) if i % 2 == 0 else Color(5/255.0, 15/255.0, 25/255.0, 0.18))
			g.draw_rect(Rect2(x + 4, at, w - 8, step - 2), fill)
			if rank == 1:
				UI.icon(g, "crown", Vector2(x + 34, at + step / 2), ink, 1.9)
			else:
				g._text(x, at + step / 2 + 5, 69, str(rank), 16, ink)
			g._text(x + 69, at + step / 2 + 5, w - 175, row.name, 16, ink)
			g._text(box.end.x - 106, at + step / 2 + 5, 106, _score(row.score), 17, ink)
	var my = data.get("me", {})
	var placement = "未上榜" if not data.is_empty() else "暂无名次"
	if not my.is_empty():
		placement = "第 %d 名" % int(my.rank)
	elif key == "rate" and sync.career.row().games < sync.RATE_MIN:
		placement = "还差 %d 场" % (sync.RATE_MIN - sync.career.row().games)
	g.draw_rect(Rect2(x + 5, footer - 42, w - 10, 36), Color(213/255.0, 172/255.0, 103/255.0, 0.14))
	g._text(x + 8, footer - 19, w * 0.36, "我的名次", 15, g.GREEN)
	g._text(x + w * 0.36, footer - 19, w * 0.64 - 8, placement, 16, g.GREEN)
	_a_button(g, "rank_prev", Rect2(x + 6, footer - 2, 84, 44), "上一页", false, page > 0, 14, false, true)
	_a_button(g, "rank_next", Rect2(box.end.x - 90, footer - 2, 84, 44), "下一页", false, page + 1 < _pages(), 14, false, true)
	var label = "%d  /  %d" % [page + 1, _pages()]
	if sync.failed.has(key) and not rows.is_empty():
		label = "刷新失败"
	elif sync.pending.has(key) and not rows.is_empty():
		label = "正在刷新"
	g._text(x + 92, footer + 25, w - 184, label, 15, g.DIM)

func _score(value: float) -> String:
	return "%.2f%%" % (value / 100.0) if _key() == "rate" else str(int(value))

func _personal(g, box: Rect2) -> void:
	var row = sync.career.row(personal)
	var labels = ["战役通关", "对战胜率", "最高连胜", "胜场", "败场", "平局"]
	var values = [str(row.clears), "%.2f%%" % row.rate if row.games else "暂无", str(row.best_streak),
		str(row.wins), str(row.losses), str(row.draws)]
	var inks = [g.GOLD, g.GREEN, g.GOLD, g.GREEN, g.RED, g.WHITE]
	var pitch = Vector2((box.size.x + 6) / 3, (box.size.y - 76) / 2)
	for i in 6:
		var cell = Rect2(box.position + Vector2(i % 3, i / 3) * pitch, pitch - Vector2(6, 6))
		AT.chamfer(g, cell, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.78), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		g._text(cell.position.x + 4, cell.get_center().y - 12, cell.size.x - 8, labels[i], 15, g.DIM)
		g._text(cell.position.x + 4, cell.get_center().y + 24, cell.size.x - 8, values[i], 23, inks[i])
	var foot = Rect2(box.position.x, box.end.y - 76, box.size.x, 76)
	AT.chamfer(g, foot, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.86), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	var favorite = -1
	var wins = 0
	for i in Pixels.NAMES.size():
		var count = sync.career.row(i).wins
		if count > wins:
			favorite = i
			wins = count
	var note = "最多胜场  ·  " + (Pixels.NAMES[favorite] if favorite >= 0 else "暂无")
	if personal >= 0:
		note = "阵营  ·  " + Pixels.NAMES[personal]
	g._text(foot.position.x + 5, foot.position.y + 29, foot.size.x - 10, "%s      当前连胜  ·  %d" % [note, row.streak], 15, g.GOLD)
	g._text(foot.position.x + 5, foot.position.y + 56, foot.size.x - 10, "胜率按整局计算，平局计入总场次", 13, g.DIM)

func _hall_load() -> void:
	var keys = []
	for i in 4:
		var id = hall_page * 4 + i
		keys.append("clear_%d" % id)
		keys.append("pvp_%d" % id)
	sync.request_leaders(keys)

func _hall(g, box: Rect2) -> void:
	var x = box.position.x
	var y = box.position.y
	var w = box.size.x
	_navigation(g, x, y)
	g._text(x, y + 28, w, "诸国榜首", 21, g.GOLD)
	var country = floorf(w * 0.28)
	var column = (w - country) / 2
	g._text(x, y + 68, country, "阵营", 15, g.DIM)
	g._text(x + country, y + 68, column, "山河志  ·  战役通关", 15, g.GOLD)
	g._text(x + country + column, y + 68, column, "争锋榜  ·  对战胜场", 15, g.GREEN)
	var step = (box.size.y - 124) / 4
	for i in 4:
		var id = hall_page * 4 + i
		var name = Pixels.NAMES[id]
		var at = y + 77 + i * step
		var height = step - 5
		var size = minf(56, height - 6)
		var level = at + height / 2
		AT.chamfer(g, Rect2(x, at, country - 4, height), 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.80), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		g.room._emblem(g, g.room.CIVILIZATIONS.find(name), Vector2(x + size / 2 + 7, level), size)
		g._text(x + size + 10, level + 5, country - size - 20, name, 16)
		for side in 2:
			var key = ("clear_" if side == 0 else "pvp_") + str(id)
			var area = Rect2(x + country + column * side, at, column - 4, height)
			_a_button(g, "rank_open_" + key, area, "")
			var leader = sync.leaders.get(key, {})
			var ink = g.GOLD if side == 0 else g.GREEN
			if leader.has("score"):
				g._text(area.position.x + 2, level + 5, area.size.x * 0.62, leader.name, 15)
				var value = "%d %s" % [int(leader.score), "次" if side == 0 else "胜"]
				g._text(area.position.x + area.size.x * 0.62, level + 5, area.size.x * 0.36, value, 15, ink)
			else:
				var label = "虚位以待" if sync.leaders.has(key) else "读取中"
				if key not in sync.available and sync.state != "loading":
					label = "暂无数据"
				elif leader.has("failed"):
					label = "读取失败"
				g._text(area.position.x, level + 5, area.size.x - 4, label, 14, g.DIM)
	var bottom = box.end.y - 44
	_a_button(g, "rank_prev", Rect2(x, bottom, 96, 44), "上一页", false, hall_page > 0, 15, false, true)
	_a_button(g, "rank_next", Rect2(box.end.x - 96, bottom, 96, 44), "下一页", false, hall_page < 3, 15, false, true)
	var guide = "点选成绩查看榜单" if sync.state == "ready" else _status("total")[0]
	g._text(x + 100, bottom + 27, w - 200, "%d / 4     %s" % [hall_page + 1, guide], 14, g.DIM)

func _picker(g, box: Rect2) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.88))
	AT.chamfer(g, box, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.80), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var x = box.position.x
	var y = box.position.y
	_a_button(g, "rank_back", Rect2(x + 10, y + 7, 86, 44), "返回")
	if tab == 3:
		_a_button(g, "rank_pick_-1", Rect2(x + 102, y + 7, 104, 44), "全部阵营", personal < 0)
	g._text(x, y + 37, box.size.x, "选择阵营", 19, g.GOLD)
	UI.divider(g, Vector2(box.end.x - 79, y + 29), 59)
	var step = Vector2((box.size.x - 14) / 4, (box.size.y - 63) / 4)
	for i in g.room.CIVILIZATIONS.size():
		var title = g.room.CIVILIZATIONS[i]
		var id = Pixels.NAMES.find(title)
		var key = "rank_pick_%d" % id
		var area = Rect2(Vector2(x + 10, y + 58) + Vector2(i % 4, i / 4) * step, step - Vector2(6, 6))
		var selected = id == (personal if tab == 3 else faction)
		var pressed = g.pressed_key == key and not g.moved
		g.buttons[key] = area
		AT.chamfer(g, area, 5.0, Color(8/255.0, 24/255.0, 38/255.0, 0.92) if selected else Color(5/255.0, 15/255.0, 25/255.0, 0.76), AT.CARD_BORDER if selected or pressed else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		var size = minf(area.size.y - 8, area.size.x * 0.4)
		g.room._emblem(g, i, Vector2(area.position.x + size / 2 + 5, area.get_center().y), size)
		g._text(area.position.x + size + 6, area.get_center().y + 5, area.size.x - size - 13, title, 16, g.GOLD if selected else g.WHITE)
