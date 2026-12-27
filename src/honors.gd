extends RefCounted

# Remote matches and full conquests belong to Career. Only local completions
# and cosmetics live here. Never submit practice results to the leaderboards.
const Career = preload("res://src/career.gd")
const View = preload("res://src/honors_view.gd")
const UI = preload("res://src/pixel_ui.gd")
const VERSION = 1
const RECENT_LIMIT = 128
const LEVELS = [0, 20, 60, 140, 300, 600]
const RANKS = ["见习", "新锐", "精锐", "骁将", "名将", "统帅"]
const MODES = ["ai", "lan", "remote"]
const COUNTS = {"wins": 0, "losses": 0, "draws": 0}
# Reward indices are permanent. Each achievement grants a matching flag and
# title. They equip independently and never affect the battle model.
const SETS = [
	{"title": "领军者", "flag": "拂晓", "task": "初始装扮", "key": "games", "goal": 0},
	{"title": "初露锋芒", "flag": "赤羽", "task": "完成 1 局对战", "key": "games", "goal": 1},
	{"title": "常胜先锋", "flag": "流星", "task": "累计赢得 5 局对战", "key": "wins", "goal": 5},
	{"title": "军中骁将", "flag": "苍鹰", "task": "任一阵营达到 4 级", "key": "level", "goal": 4},
	{"title": "四方行者", "flag": "长风", "task": "为 4 个阵营获得精通", "key": "factions", "goal": 4},
	{"title": "运筹帷幄", "flag": "星盘", "task": "完成 3 天的残局挑战", "key": "daily", "goal": 3},
	{"title": "天下归心", "flag": "山河", "task": "战役统一 96 城", "key": "clears", "goal": 1},
	{"title": "一代统帅", "flag": "金冠", "task": "任一阵营达到 6 级", "key": "level", "goal": 6},
	{"title": "群星之主", "flag": "紫曜", "task": "为 16 个阵营获得精通", "key": "factions", "goal": 16}
]

var storage_ok := true
var tab := 0
var faction := 0
var page := 0
var item := "flag"
var preview := 0
var _career: Career
var _view := View.new()
var _path: String
var _web
var _ids: Array[String] = []
var _profiles := {}
# Temporary previews never enter the reward ledger or a saved profile.
var _trials := {}
var _errors := {}
var _profile := ""
var _data := {}
var _revision := -1
var _rows: Array[Dictionary] = []
var _summary := {}

# Empty path disables persistent writes in tests.
func _init(records: Career = null, path: String = "user://lzqj_honors_v1") -> void:
	_path = path
	if OS.has_feature("web"):
		_web = JavaScriptBridge.get_interface("LzqjCareerStore")
	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json")).factions:
		_ids.append(entry.id)
	setup(records if records != null else Career.new(""))

func setup(records: Career) -> void:
	_career = records
	_revision = -1
	_data = {}

func _refresh() -> void:
	if _data.is_empty() or _profile != _career.profile:
		_profile = _career.profile
		if not _profiles.has(_profile):
			_profiles[_profile] = _load_data()
		_data = _profiles[_profile]
		storage_ok = not _errors.has(_profile)
		_revision = -1
	if _career.revision == _revision:
		return
	_revision = _career.revision
	_rows.clear()
	_summary = {"factions": 0, "level": 1, "games": 0, "wins": 0, "losses": 0,
		"draws": 0, "daily": _data.days.size(), "clears": 0, "xp": 0, "unlocked": 0}
	for mode in MODES:
		_summary[mode] = COUNTS.duplicate()
	for i in _ids.size():
		var remote := _career.row(i)
		var row := {"wins": 0, "losses": 0, "draws": 0, "clears": remote.clears,
			"daily": _data.days.values().count(_ids[i])}
		for mode in MODES:
			var record: Dictionary = remote if mode == "remote" else _data[mode].get(_ids[i], COUNTS)
			for key in COUNTS:
				row[key] += record[key]
				_summary[mode][key] += record[key]
		row.games = row.wins + row.losses + row.draws
		row.xp = row.games * 10 + row.wins * 10 + row.daily * 30 + row.clears * 100
		row.level = 1
		while row.level < LEVELS.size() and row.xp >= LEVELS[row.level]:
			row.level += 1
		if row.xp > 0:
			_summary.factions += 1
		_summary.level = maxi(_summary.level, row.level)
		for key in ["games", "wins", "losses", "draws", "clears", "xp"]:
			_summary[key] += row[key]
		_rows.append(row)
	for i in range(1, SETS.size()):
		if _summary[SETS[i].key] >= SETS[i].goal:
			_summary.unlocked += 1

func stats() -> Dictionary:
	_refresh()
	return _summary.duplicate(true)

func mastery(index: int) -> Dictionary:
	_refresh()
	return _rows[index].duplicate() if index >= 0 and index < _rows.size() else {}

func unlocked(index: int) -> bool:
	_refresh()
	return index >= 0 and index < SETS.size() and _summary[SETS[index].key] >= SETS[index].goal

func equipped(kind: String) -> int:
	_refresh()
	if kind == "skin":
		return maxi(_skin_index(_data.skin), 0)
	return _data[kind] if kind in ["flag", "title"] and unlocked(_data[kind]) else 0

func equip(kind: String, index: int) -> bool:
	if kind == "skin":
		if not owns_skin(index):
			return false
		_trials.erase(_profile)
		if index != equipped(kind):
			_data.skin = UI.SKINS[index].id
			_save_data()
		return true
	if kind not in ["flag", "title"] or not unlocked(index):
		return false
	_data[kind] = index
	_save_data()
	return true

func _skin_index(id: String) -> int:
	for i in UI.SKINS.size():
		if UI.SKINS[i].id == id:
			return i
	return -1

func owns_skin(index: int) -> bool:
	_refresh()
	return index == 0 or (index > 0 and index < UI.SKINS.size() and UI.SKINS[index].id in _data.skins)

# Called only for a confirmed cosmetic award. Match results, achievements
# and preview actions have no authority to issue season rewards.
func grant_skin(id: String) -> bool:
	_refresh()
	if _skin_index(id) <= 0:
		return false
	if id not in _data.skins:
		_data.skins.append(id)
		_save_data()
	return storage_ok

func active_skin() -> int:
	_refresh()
	if _trials.has(_profile):
		return _trials[_profile]
	return equipped("skin")

func display_title() -> String:
	return SETS[equipped("title")].title

# One AI/LAN completion per match ID; only the first successful puzzle on
# each daily key grants XP. A failed attempt may always be retried.
func record_match(index: int, seat: int, winner: int, mode: String, event_id: String = "") -> String:
	if index < 0 or index >= _ids.size() or seat not in [0, 1] or winner not in [-1, 0, 1]:
		return ""
	if mode not in ["ai", "lan", "daily"] or event_id.length() > 128:
		return ""
	_refresh()
	var token := mode + "/" + event_id
	if mode == "daily":
		if event_id.is_empty() or event_id in _data.days or winner != seat:
			return ""
	elif not event_id.is_empty() and token in _data.recent:
		return ""
	var before := _summary
	if mode == "daily":
		_data.days[event_id] = _ids[index]
	else:
		if not event_id.is_empty():
			_data.recent.append(token)
			if _data.recent.size() > RECENT_LIMIT:
				_data.recent.pop_front()
		var result := "draws" if winner < 0 else ("wins" if winner == seat else "losses")
		var row: Dictionary = _data[mode].get(_ids[index], COUNTS.duplicate())
		row[result] += 1
		_data[mode][_ids[index]] = row
	_revision = -1
	_save_data()
	_refresh()
	for award in SETS:
		if before[award.key] < award.goal and _summary[award.key] >= award.goal:
			return "解锁称号「%s」与军旗「%s」" % [award.title, award.flag]
	return ""

func open(current: int = 0) -> void:
	_refresh()
	tab = 0
	page = 0
	faction = clampi(current, 0, _ids.size() - 1)
	item = "flag"
	preview = equipped(item)

func handle(key: String) -> bool:
	if key == "honor_back":
		return false
	if key.begins_with("honor_tab_"):
		tab = clampi(key.trim_prefix("honor_tab_").to_int(), 0, 3)
		page = 0
		preview = active_skin() if item == "skin" else equipped(item)
	elif tab == 0 and key.begins_with("honor_faction_"):
		faction = clampi(key.trim_prefix("honor_faction_").to_int(), 0, _ids.size() - 1)
	elif tab == 2 and key in ["honor_prev", "honor_next"]:
		page = clampi(page + (1 if key == "honor_next" else -1), 0, 1)
	elif tab == 2 and key.begins_with("honor_award_"):
		preview = clampi(key.trim_prefix("honor_award_").to_int(), 1, SETS.size() - 1)
		tab = 3
		item = "flag"
	elif tab == 3:
		if key in ["honor_flag", "honor_title", "honor_skin"]:
			item = key.trim_prefix("honor_")
			preview = active_skin() if item == "skin" else equipped(item)
		elif key.begins_with("honor_preview_"):
			var limit := UI.SKINS.size() if item == "skin" else SETS.size()
			preview = clampi(key.trim_prefix("honor_preview_").to_int(), 0, limit - 1)
		elif key == "honor_try" and item == "skin":
			if active_skin() == preview:
				_trials.erase(_profile)
			elif not owns_skin(preview):
				_trials[_profile] = preview
		elif key == "honor_equip":
			equip(item, preview)
	return true

func draw(g: Node2D) -> void:
	_view.draw(g, self)

func draw_flag(g: Node2D, box: Rect2) -> void:
	_view.banner(g, box, equipped("flag"))

func draw_identity(g: Node2D, box: Rect2, labeled: bool = true) -> void:
	var side := minf(box.size.x * 0.34, box.size.y - 10)
	draw_flag(g, Rect2(box.position.x + 5, box.get_center().y - side / 2, side, side))
	var two_lines := labeled and box.size.y >= 40
	if two_lines:
		g._text(box.position.x + side + 5, box.get_center().y - 3, box.size.x - side - 9, "荣誉", 12, g.DIM)
	var label_y := box.get_center().y + (13 if two_lines else 5)
	g._text(box.position.x + side + 5, label_y, box.size.x - side - 9, display_title(), 15, g.GOLD)

func _empty() -> Dictionary:
	return {"version": VERSION, "ai": {}, "lan": {}, "days": {}, "recent": [], "flag": 0, "title": 0,
		"skin": UI.SKINS[0].id, "skins": []}

func _valid_int(value: Variant, maximum: int = 2147483647) -> bool:
	return (value is int or value is float) and value >= 0 and value <= maximum and value == int(value)

func _validate(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.get("version") != VERSION:
		return {}
	if not raw.get("recent") is Array or raw.recent.size() > RECENT_LIMIT or not raw.get("days") is Dictionary:
		return {}
	var data := _empty()
	for id in raw.recent:
		if not id is String or id.length() > 132 or id in data.recent:
			return {}
		data.recent.append(id)
	for day in raw.days:
		if not day is String or day.is_empty() or day.length() > 128 or raw.days[day] not in _ids:
			return {}
		data.days[day] = raw.days[day]
	for key in ["flag", "title"]:
		if not _valid_int(raw.get(key), SETS.size() - 1):
			return {}
		data[key] = int(raw[key])
	# Skin fields are optional in v1. A removed style cannot invalidate records.
	if raw.get("skins") is Array:
		for id in raw.skins:
			if id is String and _skin_index(id) > 0 and id not in data.skins:
				data.skins.append(id)
	if raw.get("skin") in data.skins:
		data.skin = raw.skin
	for mode in ["ai", "lan"]:
		if not raw.get(mode) is Dictionary:
			return {}
		for id in raw[mode]:
			if id not in _ids or not raw[mode][id] is Dictionary:
				return {}
			var record := COUNTS.duplicate()
			for key in COUNTS:
				var value = raw[mode][id].get(key)
				if not _valid_int(value):
					return {}
				record[key] = int(value)
			data[mode][id] = record
	return data

func _slot() -> String:
	return "offline" if _profile.is_empty() else _profile.sha256_text()

func _load_data() -> Dictionary:
	if _path.is_empty():
		return _empty()
	var raw = ""
	if OS.has_feature("web"):
		raw = _web.load("honors.v1." + _slot()) if _web else null
	else:
		var filename := _path + "_" + _slot() + ".json"
		if FileAccess.file_exists(filename):
			raw = FileAccess.get_file_as_string(filename)
			if raw == "":
				raw = null
	if raw == "":
		return _empty()
	var doc := JSON.new()
	var parsed := _validate(doc.data) if raw is String and doc.parse(raw) == OK else {}
	if parsed.is_empty():
		_errors[_profile] = true
		return _empty()
	return parsed

func _save_data() -> void:
	storage_ok = _store()
	if storage_ok:
		_errors.erase(_profile)
	else:
		_errors[_profile] = true

func _store() -> bool:
	if _path.is_empty():
		return true
	var text := JSON.stringify(_data)
	if OS.has_feature("web"):
		return _web != null and _web.save("honors.v1." + _slot(), text) == true
	var filename := _path + "_" + _slot() + ".json"
	var tmp := FileAccess.open(filename + ".tmp", FileAccess.WRITE)
	if not tmp or not tmp.store_string(text):
		return false
	tmp.close()
	return DirAccess.rename_absolute(filename + ".tmp", filename) == OK
