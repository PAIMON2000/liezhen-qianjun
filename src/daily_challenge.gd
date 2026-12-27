extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const Terrain = preload("res://src/field_features.gd")
const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
const Storage = preload("res://src/local_record.gd")
const DAYS_KEPT = 31
const DAY_SECONDS = 86400
const CHINA_OFFSET = 8 * 3600
const EXTRA_GOLD := 600
const SCORE_VERSION := 2
const SCORE_PATH := "user://lzqj_daily_v2.json"
const MAX_STORED_SCORE := 1000000
# The standard arena supplies all sixteen faction themes and a seeded field position.
const FACTION_MAP := 1

# day_key is the local challenge date in mainland China. A running game keeps
# its original date, even across midnight. Refresh only upon entering the page.
var day_key := ""
var map_index := FACTION_MAP
var title := ""
var budget := 0
var score := 0
var enemy_points := 0
var survivor_points := 0
var result_percent := 100
var best := 0
var attempts := 0
var record := false
var _day: int
var _store: Storage
var _scores := {}
var _roster := {}
var _factions: Array = []
var _extra_gold := 0
var _last_game: WeakRef

func _init(path: String = SCORE_PATH) -> void:
	_store = Storage.new(path)
	var data := _store.read_data()
	if data.get("version") == SCORE_VERSION and data.get("scores") is Dictionary:
		for date in data.scores:
			var entry = data.scores[date]
			if date is String and date.length() == 10 and entry is Array and entry.size() == 2:
				if Storage.whole(entry[0], 0, MAX_STORED_SCORE) and Storage.whole(entry[1], 0, 1000000):
					_scores[date] = [int(entry[0]), int(entry[1])]
	refresh()

static func date_key(unix_time: int = -1) -> String:
	if unix_time < 0:
		unix_time = int(Time.get_unix_time_from_system())
	var day: int = (unix_time + CHINA_OFFSET) / DAY_SECONDS
	return Time.get_date_string_from_unix_time(day * DAY_SECONDS)

func history_rows() -> Array:
	var rows: Array = []
	for day in _scores:
		rows.append({"day": day, "score": _scores[day][0], "attempts": _scores[day][1]})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.score > b.score if a.score != b.score else a.day > b.day)
	return rows

func refresh(unix_time: int = -1) -> void:
	if unix_time < 0:
		unix_time = int(Time.get_unix_time_from_system())
	_day = (unix_time + CHINA_OFFSET) / DAY_SECONDS
	day_key = date_key(unix_time)
	var entry: Array = _scores.get(day_key, [0, 0])
	best = entry[0]
	attempts = entry[1]
	map_index = FACTION_MAP
	title = Terrain.map_title(map_index) + " · 一战定胜负"
	# Rotate the human command through all factions every sixteen dates.
	var count := Pixels.NAMES.size()
	var player := (_day * 5) % count
	var opponent := (player + 1 + (_day / count * 7 + _day) % (count - 1)) % count
	_factions = [player, opponent]
	var preview := create_game()
	_roster.clear()
	for c in preview.armies[1]:
		_roster[c.kind] = _roster.get(c.kind, 0) + 1
	_extra_gold = preview.gold[0]

func create_game() -> Model:
	var game := Model.new(46000 + _day, true)
	game.factions = _factions.duplicate()
	game.cfg.rounds = 1
	game.tiers = [3, 3]
	game.features = Terrain.new(map_index)
	# Both sides keep their preset and receive EXTRA_GOLD of reinforcement value.
	# Presets can be rearranged but never sold for cash.
	game.phase = "deploy"
	game.gold = [2000, 2000]
	game._deploy_opening(1, (_day / 3) % 3)
	_reinforce_enemy(game, EXTRA_GOLD)
	var player_opening := _day % 3
	budget = game.opening_cost(player_opening) + EXTRA_GOLD
	game.gold = [budget, 0]
	game.cfg.initial_gold = budget
	game._deploy_opening(0, player_opening)
	for company in game.armies[0]:
		company.preset = true
	score = 0
	enemy_points = 0
	survivor_points = 0
	result_percent = 100
	record = false
	return game

func _reinforce_enemy(game: Model, amount: int) -> void:
	game.gold[1] = amount
	var pool: Array = game.recruits(1)
	var turn := int(_day)
	while game.gold[1] > 0 and game.armies[1].size() < game.MAX_COMPANIES:
		var best_kind := -1
		var best_cell := Vector2i(-1, -1)
		var best_score := -INF
		for offset in pool.size():
			var kind: int = pool[(offset + turn) % pool.size()]
			if not game.unlocked(1, kind) or game.price(1, kind) > game.gold[1]:
				continue
			var cell := _enemy_cell(game, kind)
			if cell.x < 0:
				continue
			var repeat := 0
			for company in game.armies[1]:
				if company.kind == kind:
					repeat += 1
			var score := float(game.price(1, kind)) - repeat * 45.0 + float((offset * 7 + turn) % 13)
			if score > best_score:
				best_score = score
				best_kind = kind
				best_cell = cell
		if best_kind < 0 or game.buy(1, best_kind, best_cell) != "":
			break

func _enemy_cell(game: Model, kind: int) -> Vector2i:
	var core := Rect2i(game.legacy_cell_offset(1), game.ORIGINAL_GRID)
	var desired_x := core.end.x - game.footprints[kind].x - 4 if game.unit(kind).reach > 100 else 5
	var mid_row := int(game.ROWS / 2) + int(_day % 5) - 2
	var best := Vector2i(-1, -1)
	var closest := INF
	var best_in_core := false
	for cell in game.deployment_cells(kind):
		if game.placement_error(1, kind, cell) != "": continue
		var in_core := core.encloses(game.deployment_rect(kind, cell))
		# Keep the original column-first preference, with the nearer centre row next.
		var column_rank := absi(cell.x - desired_x) * 2 + int(cell.x > desired_x)
		var row_rank := absi(cell.y - mid_row) * 2 + int(cell.y > mid_row)
		var distance := column_rank * (game.ROWS * 2 + 1) + row_rank
		if (in_core and not best_in_core) or (in_core == best_in_core and distance < closest):
			closest = distance
			best_in_core = in_core
			best = cell
	return best

func finish(game: Model) -> int:
	if game.phase != "result" or (_last_game and _last_game.get_ref() == game):
		return score
	_last_game = weakref(game)
	var enemy_value := 0.0
	var remaining := [0.0, 0.0]
	for f in game.fighters:
		if f.has("special"): continue
		var price: float = game.unit(f.kind).cost
		remaining[f.side] += price * f.company.alive / f.company.total
		if f.side == 1:
			enemy_value += price
	enemy_points = roundi(enemy_value if game.outcome == 0 else enemy_value - remaining[1])
	survivor_points = roundi(remaining[0])
	result_percent = 110 if game.outcome == 0 else (100 if game.outcome == -1 else 90)
	score = roundi((enemy_points + survivor_points) * result_percent / 100.0)
	record = score > best
	best = maxi(best, score)
	attempts += 1
	_scores[day_key] = [best, attempts]
	var keys := _scores.keys()
	keys.sort()
	for i in maxi(0, keys.size() - DAYS_KEPT):
		_scores.erase(keys[i])
	_store.write_data({"version": SCORE_VERSION, "scores": _scores})
	return score

func storage_ok() -> bool:
	return _store.ok

func _draw_enemy(g, area: Rect2) -> void:
	var columns := _roster.size() if _roster.size() <= 4 else ceili(_roster.size() / 2.0)
	if columns == 0: return
	var rows := ceili(float(_roster.size()) / columns)
	var pitch := minf(136, area.size.x / columns)
	var nation: int = _factions[1]
	var i := 0
	for kind in _roster:
		var row := i / columns
		var slots := mini(columns, _roster.size() - row * columns)
		var x := area.get_center().x + (i % columns - slots * 0.5) * pitch
		var y := area.position.y + (row + 0.5) * area.size.y / rows
		var label: String = g.game.unit(kind).name
		if _roster[kind] > 1: label += " ×%d" % _roster[kind]
		var extent := 36.0 if rows == 1 else 26.0
		var region := Pixels.portrait_region(kind, nation)
		if region.size.x > 0:
			AT.portrait(g, g.pixels, nation, kind, Vector2(x + 18, y), extent * 32.0 / region.size.x)
		g.renderer.text(g, x + 39, y + 5, pitch - 43, label, 13, g.WHITE, null, HORIZONTAL_ALIGNMENT_LEFT)
		i += 1

func draw(g: Node2D) -> void:
	var width := UI.content_bounds(g.w).size.x
	var x: float = (g.w - width) / 2.0
	var y: float = (g.h - 350.0) / 2.0
	var center: float = g.w / 2.0
	var right := UI.header_end(g.w, x + width)
	AT.camp(g, 0.48)
	AT.hanging(g, Rect2(x-10, y+38, width+20, 257))
	AT.labeled_button(g, "daily_back", Rect2(x, y, 100, 44), "返回", false, true, 14)
	var heading: Color = UI.skin(g).accent
	g._text(x, y + 29, width, "每日残局", 22, heading)
	AT.ornament(g, center, y + 41, 130, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	g._text(right - 105, y + 27, 105, day_key, 15, g.DIM)
	for side in 2:
		var name: String = Pixels.NAMES[_factions[side]]
		var dx: float = x + 44 if not side else x + width - 44
		g.room.standard(g, _factions[side], Vector2(dx, y + 69), 46, side == 1 and _factions[0] == _factions[1])
		var tx: float = x + 64 if not side else x + width - 150
		g._text(tx, y + 87, 86, "我方" if not side else "对手", 14, UI.AQUA if not side else g.RED)
		g._text(tx, y + 115, 86, name, 16)
	g._text(center - 101, y + 89, 202, title, 17, heading)
	g._text(center - 100, y + 115, 200, "总额 %d金 · 可增援 %d金" % [budget, _extra_gold], 14)
	g._text(x + 14, y + 172, 78, "敌方阵容", 14, heading)
	_draw_enemy(g, Rect2(x + 96, y + 135, width - 102, 64))
	g.draw_rect(Rect2(x + 14, y + 200, width - 28, 1), Color(177/255.0, 146/255.0, 92/255.0, 0.32))
	g._text(x + 14, y + 220, 78, "挑战规则", 14, heading)
	g._text(x + 100, y + 220, width - 112, "全军动员，预设可移不可卖。体力自动恢复，战至一方兵力归零。", 13)
	g._text(x + 12, y + 246, width - 24, "歼敌价值＋剩余价值 · 胜利按全歼 ×110% · 平局 ×100% · 失败 ×90%", 14, g.DIM)
	var tip := "北京时间零点更新  ·  同日阵容固定  ·  可反复挑战"
	if not _store.ok:
		tip = "本机存储不可用，成绩仅在本次游戏有效"
	g._text(x, y + 270, width, tip, 13, g.DIM if _store.ok else g.RED)
	var best_w := width * 0.5
	g._text(x + 8, y + 326, best_w - 16, "最佳 %d 分  ·  挑战 %d 次" % [best, attempts], 15, UI.AQUA)
	AT.labeled_button(g, "daily_board", Rect2(x + best_w + 8, y + 293, 92, 55), "排行榜", false, true, 16)
	AT.labeled_button(g, "daily_play", Rect2(x + best_w + 108, y + 293, width - best_w - 108, 55), "再战一次" if attempts else "进入布阵", true, true, 18)
