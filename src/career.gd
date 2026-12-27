extends RefCounted

# Version 1 keeps independent counters by stable campaign.json ID. The aggregate
# streak depends on match order, but totals and rates always derive from the rows.
const VERSION = 1
const COUNTERS = ["clears", "wins", "losses", "draws"]
const EMPTY = {"clears": 0, "wins": 0, "losses": 0, "draws": 0, "streak": 0, "best_streak": 0}
const RECENT_LIMIT = 64
var profile := ""
var revision := 0
var storage_ok := true
var _ids: Array[String] = []
var _path: String
var _data: Dictionary
var _profiles := {}
var _storage_errors := {}
var _web

# An empty path gives test scenes their own in-memory records.
func _init(path: String = "user://lzqj_career_v1") -> void:
	_path = path
	for faction in JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json")).factions:
		_ids.append(faction.id)
	if OS.has_feature("web"):
		_web = JavaScriptBridge.get_interface("LzqjCareerStore")
	_data = _load_profile(profile)
	storage_ok = not _storage_errors.has(profile)

func select_profile(key: String) -> void:
	if key == profile:
		return
	profile = key
	_data = _load_profile(key)
	storage_ok = not _storage_errors.has(key)
	revision += 1

# -1 means all factions. A draw counts as a game and ends the winning streak.
func row(faction: int = -1) -> Dictionary:
	var result := EMPTY.duplicate()
	if faction == -1:
		for record in _data.factions.values():
			for key in COUNTERS:
				result[key] += record[key]
		result.streak = _data.streak
		result.best_streak = _data.best_streak
	elif faction >= 0 and faction < _ids.size():
		result = _data.factions.get(_ids[faction], EMPTY).duplicate()
	result.games = result.wins + result.losses + result.draws
	result.rate = 100.0 * result.wins / result.games if result.games else 0.0
	return result

func total_events() -> int:
	var total := row()
	return total.clears + total.games

func record_clear(faction: int, start_profile: String, run_id: String = "") -> void:
	_record(faction, "clears", -1, start_profile, run_id)

func record_match(faction: int, seat: int, winner: int, match_seed: int, start_profile: String) -> void:
	if seat not in [0, 1] or winner not in [-1, 0, 1] or not _count(match_seed):
		return
	var key := "draws" if winner == -1 else ("wins" if winner == seat else "losses")
	_record(faction, key, match_seed, start_profile)

func _record(faction: int, key: String, match_seed: int, start_profile: String, run_id: String = "") -> void:
	if faction < 0 or faction >= _ids.size():
		return
	# Login may complete during the first match. Never move a known player's
	# result to a different account if the active profile changes meanwhile.
	var owner := profile if start_profile.is_empty() else start_profile
	var data := _load_profile(owner)
	# A checkpoint can outlive any number of battles. Preserve campaign seeds as
	# decimal strings to keep all 64 bits across Godot, JavaScript and cloud JSON.
	if not run_id.is_empty():
		if data.conquests.has(run_id):
			return
		data.conquests[run_id] = true
	var id := _ids[faction]
	var record: Dictionary = data.factions.get(id, EMPTY.duplicate())
	if match_seed >= 0:
		# Every round of one duel shares its host-generated 31-bit seed.
		if match_seed in data.recent:
			return
		data.recent.append(match_seed)
		if data.recent.size() > RECENT_LIMIT:
			data.recent.pop_front()
		for bucket in [record, data]:
			bucket.streak = bucket.streak + 1 if key == "wins" else 0
			bucket.best_streak = maxi(bucket.best_streak, bucket.streak)
	record[key] += 1
	data.factions[id] = record
	_commit(owner, data)

func export_data() -> Dictionary:
	var snapshot := _data.duplicate(true)
	if snapshot.conquests.is_empty():
		snapshot.erase("conquests")
	return snapshot

func restore_data(data: Dictionary) -> bool:
	var candidate := _validated(data)
	if candidate.is_empty():
		return false
	_commit(profile, candidate)
	return true

func _count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 2147483647 and value == int(value)

func _blank() -> Dictionary:
	return {"version": VERSION, "factions": {}, "streak": 0, "best_streak": 0, "recent": [], "conquests": {}}

func _validated(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _count(raw.get("version")) or raw.version != VERSION:
		return {}
	if not raw.get("factions") is Dictionary or not raw.get("recent") is Array or raw.recent.size() > RECENT_LIMIT:
		return {}
	var data := _blank()
	for item in raw.recent:
		if not _count(item) or int(item) in data.recent:
			return {}
		data.recent.append(int(item))
	var wins := 0
	var clears := 0
	for id in raw.factions:
		if not id is String or id not in _ids or not raw.factions[id] is Dictionary:
			return {}
		var record := EMPTY.duplicate()
		for key in EMPTY:
			var value = raw.factions[id].get(key)
			if not _count(value):
				return {}
			record[key] = int(value)
		if record.streak > record.best_streak or record.best_streak > record.wins:
			return {}
		data.factions[id] = record
		wins += record.wins
		clears += record.clears
	# Earlier v1 records predate checkpoint support and have no seed history.
	var conquests = raw.get("conquests", {})
	if not conquests is Dictionary or conquests.size() > clears:
		return {}
	for seed_id in conquests:
		if not seed_id is String or not seed_id.is_valid_int() or str(int(seed_id)) != seed_id:
			return {}
		if not conquests[seed_id] is bool or not conquests[seed_id]:
			return {}
		data.conquests[seed_id] = true
	if not _count(raw.get("streak")) or not _count(raw.get("best_streak")):
		return {}
	if raw.streak > raw.best_streak or raw.best_streak > wins:
		return {}
	data.streak = int(raw.streak)
	data.best_streak = int(raw.best_streak)
	return data

func _slot(owner: String) -> String:
	return "offline" if owner.is_empty() else owner.sha256_text()

func _load_profile(owner: String) -> Dictionary:
	if _profiles.has(owner):
		return _profiles[owner]
	var data := _blank()
	if not _path.is_empty():
		var text = ""
		if OS.has_feature("web"):
			text = _web.load(_slot(owner)) if _web else null
		else:
			var file := _path + "_" + _slot(owner) + ".json"
			if FileAccess.file_exists(file):
				text = FileAccess.get_file_as_string(file)
				if text == "":
					text = null
		if not text is String or not text.is_empty():
			var json := JSON.new()
			if text is String and json.parse(text) == OK:
				data = _validated(json.data)
			else:
				data = {}
			if data.is_empty():
				_storage_errors[owner] = true
				data = _blank()
	_profiles[owner] = data
	return data

func _commit(owner: String, data: Dictionary) -> void:
	_profiles[owner] = data
	if _save(owner, data):
		_storage_errors.erase(owner)
	else:
		_storage_errors[owner] = true
	if profile == owner:
		_data = data
		storage_ok = not _storage_errors.has(owner)
		revision += 1

func _save(owner: String, data: Dictionary) -> bool:
	if _path.is_empty():
		return true
	var text := JSON.stringify(data)
	if OS.has_feature("web"):
		return _web != null and _web.save(_slot(owner), text) == true
	var file := _path + "_" + _slot(owner) + ".json"
	var tmp := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if not tmp or not tmp.store_string(text):
		return false
	tmp.close()
	return DirAccess.rename_absolute(file + ".tmp", file) == OK
