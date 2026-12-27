extends RefCounted

# Scores are absolute counters. Only the rate board uses latest-value updates.
signal player_name_changed
signal daily_submission(step: String)

const RATE_MIN = 30
const FACTIONS = 16
var career
var daily
var bridge
var cloud
var state := "platform"
var cloud_state := "off"
var alias_name := ""
var player_name := ""
var player_avatar: Texture2D
var identity_sync_error := false
var boards := {}
var leaders := {}
var _waiting := {}
var _requested := []
var pending := {}
var failed := {}
var available := []
var active := ""
var _sent := {}
var _sending := {}
var _retry := false
var _revision := -1
var _poll_delay := 0.0
var _digest
var _daily_dirty_day := ""
var _daily_sent_day := ""
var _sending_day := ""
var _boards_day := ""

func setup(records, daily_data = null) -> void:
	career = records
	daily = daily_data
	if OS.has_feature("web"):
		bridge = JavaScriptBridge.get_interface("LzqjRanks")
		cloud = JavaScriptBridge.get_interface("LzqjCloud")
		_digest = JavaScriptBridge.create_callback(_hash_text)

func _hash_text(args: Array) -> void:
	var request = args[0]
	request.hash = str(request.value).sha256_text()

func connect_host() -> void:
	if not bridge or state in ["loading", "ready"]:
		return
	state = "loading"
	if _digest:
		bridge.init(_digest)
	else:
		bridge.init()

func refresh_identity() -> bool:
	if not bridge:
		return false
	if state != "ready":
		connect_host()
		return false
	bridge.refreshIdentity()
	return true

func show(key: String, force: bool = false) -> void:
	_requested.clear()
	active = key
	if key == "daily" and daily and _boards_day != daily.date_key():
		_boards_day = daily.date_key()
		boards.erase("daily")
		force = true
	connect_host()
	if state != "ready":
		return
	if force and _retry:
		_retry = false
		_send_changes()
	if force and cloud and (cloud_state in ["error", "conflict"] or (key.is_empty() and cloud_state == "synced")):
		cloud_state = "loading"
		cloud.start(career.profile)
	if key.is_empty() or key not in available or pending.has(key):
		return
	if not force and boards.has(key):
		return
	failed.erase(key)
	pending[key] = true
	bridge.load(key)

func request_leaders(keys: Array) -> void:
	active = ""
	_requested = keys.duplicate()
	if state != "ready":
		return
	var needed = []
	for key in keys:
		if key in available and not leaders.has(key) and not _waiting.has(key):
			needed.append(key)
			_waiting[key] = true
	if not needed.is_empty():
		bridge.leaders(JSON.stringify(needed))

func _accept(event: Dictionary) -> void:
	var key = str(event.get("key", ""))
	match event.type:
		"ready":
			if str(event.get("profile", "")).is_empty():
				_accept({"type": "unavailable", "reason": "account"})
				return
			career.select_profile(event.profile)
			player_avatar = null
			alias_name = str(event.get("name", ""))
			player_name = str(event.get("nick", "")).strip_edges()
			identity_sync_error = false
			available = event.get("keys", [])
			state = "ready"
			_revision = -1
			if cloud:
				cloud_state = "loading"
				cloud.start(career.profile)
			_send_changes()
			if _requested.is_empty():
				show(active)
			else:
				request_leaders(_requested)
			player_name_changed.emit()
		"identity":
			player_name = str(event.get("name", "")).strip_edges()
			identity_sync_error = false
			player_name_changed.emit()
		"identity_error":
			identity_sync_error = true
			player_name_changed.emit()
		"avatar":
			var data := str(event.get("data", ""))
			if state == "ready" and not data.is_empty() and data.length() <= 32768:
				var picture := Image.new()
				if picture.load_png_from_buffer(Marshalls.base64_to_raw(data)) == OK and picture.get_size() == Vector2i(64, 64):
					player_avatar = ImageTexture.create_from_image(picture)
		"unavailable":
			state = event.get("reason", "platform")
			cloud_state = "off"
			alias_name = ""
			player_name = ""
			player_avatar = null
			identity_sync_error = false
			player_name_changed.emit()
			available.clear()
			boards.clear()
			leaders.clear()
			_waiting.clear()
			pending.clear()
			failed.clear()
			_sending.clear()
			_sent.clear()
			_daily_dirty_day = ""
			_daily_sent_day = ""
			_sending_day = ""
			_boards_day = ""
			_retry = false
			career.select_profile("")
		"board", "error":
			pending.erase(key)
			if event.type == "error":
				failed[key] = true
			else:
				boards[key] = event
				leaders[key] = event.rows[0] if not event.rows.is_empty() else {}
				failed.erase(key)
		"leader", "leader_error":
			_waiting.erase(key)
			if not leaders.has(key):
				leaders[key] = event.get("row", {"failed": true})
		"saved":
			_sent.merge(_sending, true)
			if _sending.has("daily"):
				daily_submission.emit("submit_ok")
				_daily_sent_day = _sending_day
				if _daily_sent_day == _daily_dirty_day:
					_daily_dirty_day = ""
			for board in _sending:
				boards.erase(board)
				leaders.erase(board)
			var reload = _sending.has(active)
			_sending.clear()
			_sending_day = ""
			if reload:
				show(active, true)
			elif not _requested.is_empty():
				request_leaders(_requested)
			_send_changes()
		"failed":
			if _sending.has("daily"): daily_submission.emit("submit_failed")
			_sending.clear()
			_sending_day = ""
			_retry = true

func daily_changed() -> void:
	if not daily:
		return
	_daily_dirty_day = daily.day_key
	_retry = false
	_send_changes()

func scores() -> Dictionary:
	var totals = career.row()
	var values = {}
	if totals.wins > 0:
		values["total"] = totals.wins
	if totals.games >= RATE_MIN:
		values["rate"] = roundi(totals.rate * 100.0)
	for i in FACTIONS:
		var row = career.row(i)
		if row.wins > 0:
			values["pvp_%d" % i] = row.wins
		if row.clears > 0:
			values["clear_%d" % i] = row.clears
	if daily and _daily_dirty_day != "" and _daily_dirty_day == daily.day_key and daily.day_key == daily.date_key() and daily.best > 0:
		values["daily"] = daily.best
	return values

func _send_changes() -> void:
	if state != "ready" or _retry or not _sending.is_empty():
		return
	var values = scores()
	# Daily best is independent of career cloud merges, and only scores earned in
	# this logged-in session are sent so another local account cannot claim them.
	if cloud_state in ["loading", "conflict"]:
		values = {"daily": values["daily"]} if values.has("daily") else {}
	var today = daily.date_key() if daily else ""
	for key in values:
		var sent_value = _sent.get(key, -1)
		if key == "daily" and _daily_sent_day != today:
			sent_value = -1
		if key in available and sent_value != values[key]:
			_sending[key] = values[key]
	if not _sending.is_empty():
		_sending_day = daily.day_key if _sending.has("daily") and daily else ""
		if _sending.has("daily"): daily_submission.emit("submit_start")
		bridge.submit(JSON.stringify(_sending))

# A second device must never silently overwrite a separate line of progress.
# Returns 1 for newer local records, -1 for newer cloud records, 2 for a fork.
static func compare(local: Dictionary, remote: Dictionary) -> int:
	if remote.is_empty():
		return 0 if local.factions.is_empty() else 1
	if not remote.get("factions") is Dictionary or typeof(remote.get("version")) not in [TYPE_INT, TYPE_FLOAT] or remote.get("version") != local.version:
		return 2
	var direction = 0
	var local_runs = local.get("conquests", {})
	var cloud_runs = remote.get("conquests", {})
	if not cloud_runs is Dictionary:
		return 2
	if not local_runs.has_all(cloud_runs.keys()):
		direction = -1
	if not cloud_runs.has_all(local_runs.keys()):
		if direction < 0:
			return 2
		direction = 1
	var ids = local.factions.duplicate()
	ids.merge(remote.factions)
	for id in ids:
		var here = local.factions.get(id, {})
		var there = remote.factions.get(id, {})
		if not there is Dictionary:
			return 2
		for field in ["wins", "losses", "draws", "clears", "best_streak"]:
			var value = there.get(field, 0)
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0 or value != floor(value):
				return 2
			var change = signi(int(here.get(field, 0)) - int(value))
			if change != 0:
				if direction == -change:
					return 2
				direction = change
	var own = local.get("recent", [])
	if not remote.get("recent") is Array:
		return 2
	var other = []
	for seed in remote.recent:
		if typeof(seed) not in [TYPE_INT, TYPE_FLOAT] or seed != floor(seed):
			return 2
		other.append(int(seed))
	if not own.is_empty() and not other.is_empty():
		if direction == 0 and own.back() != other.back():
			return 2
		if direction == 1 and other.back() not in own:
			return 2
		if direction == -1 and own.back() not in other:
			return 2
	return direction

func _save_cloud() -> void:
	if cloud and cloud_state in ["synced", "saving"]:
		cloud_state = "saving"
		cloud.save(career.profile, JSON.stringify(career.export_data()))

func resume_cloud() -> void:
	if cloud and state == "ready":
		cloud_state = "loading"
		cloud.resume(career.profile)

func _cloud_event(event: Dictionary) -> void:
	if event.get("type") == "cloud_paused":
		if str(event.get("profile", "")) == career.profile:
			cloud_state = "paused"
		return
	if state != "ready" or event.get("profile", "") != career.profile:
		return
	match event.type:
		"remote":
			cloud_state = "synced"
			match compare(career.export_data(), event.data):
				-1:
					if not career.restore_data(event.data):
						cloud_state = "error"
				1:
					_save_cloud()
				2:
					cloud_state = "conflict"
			_revision = career.revision
		"stored":
			cloud_state = "synced"
		"cloud_off":
			cloud_state = "off"
		"cloud_error":
			cloud_state = "error"
		"conflict":
			cloud_state = "conflict"
	_send_changes()

func tick(delta: float) -> bool:
	if not bridge or state not in ["ready", "loading"]:
		return false
	if daily and _boards_day != "" and _boards_day != daily.date_key():
		_boards_day = ""
		boards.erase("daily")
		if active == "daily" and state == "ready":
			show("daily", true)
	_poll_delay -= delta
	if _poll_delay > 0 and _revision == career.revision:
		return false
	_poll_delay = 0.16
	var changed = false
	for event in JSON.parse_string(bridge.poll()):
		_accept(event)
		changed = true
	if cloud:
		for event in JSON.parse_string(cloud.poll()):
			_cloud_event(event)
			changed = true
	if _revision != career.revision:
		_revision = career.revision
		if state == "ready":
			_retry = false
			_save_cloud()
			_send_changes()
		changed = true
	return changed

func save_label() -> String:
	if not career.storage_ok:
		return "本机保存失败"
	if _retry:
		return "上榜失败 · 请刷新"
	match cloud_state:
		"paused": return "云同步已暂停"
		"loading": return "读取云端战绩"
		"saving": return "等待云端同步"
		"synced": return "云端已同步"
		"error": return "仅本机 · 请刷新"
		"conflict": return "两端战绩有冲突"
	return "本机战绩"
