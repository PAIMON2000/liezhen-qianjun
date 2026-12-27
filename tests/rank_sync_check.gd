extends SceneTree

const Sync = preload("res://src/rank_sync.gd")
const Career = preload("res://src/career.gd")
var failures := 0

class Mock:
	var events := []
	var loads := []
	var sent := []
	var starts := []
	var extra_keys := []
	var refreshes := 0
	func init():
		events.append({"type": "ready", "profile": "alice", "name": "风林火山 1387", "nick": "初始昵称",
			"keys": ["total", "pvp_2", "clear_2", "rate"] + extra_keys})
	func refreshIdentity():
		refreshes += 1
	func submit(raw):
		sent.append(JSON.parse_string(raw))
	func load(key):
		loads.append(key)
	func start(user):
		starts.append(user)
	func save(user, raw):
		sent.append([user, JSON.parse_string(raw)])
	func poll():
		var text = JSON.stringify(events)
		events.clear()
		return text

class FakeDaily:
	var best := 1280
	var day_key := "2026-12-22"
	var today := "2026-12-22"
	func date_key() -> String:
		return today

func check(condition: bool, label: String):
	if not condition:
		push_error(label)
		failures += 1

func _init():
	var records = Career.new("")
	var sync = Sync.new()
	sync.setup(records)
	sync.bridge = Mock.new()
	sync.cloud = Mock.new()
	records.record_clear(2, "")
	sync.show("total")
	sync.tick(1.0)
	check(sync.bridge.loads == ["total"] and sync.cloud.starts == ["alice"], "wait for identity")
	var portrait := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	portrait.fill(Color("aaccee"))
	sync._accept({"type": "avatar", "data": Marshalls.raw_to_base64(portrait.save_png_to_buffer())})
	check(sync.player_avatar != null and sync.player_avatar.get_size() == Vector2(64, 64), "current TapTap portrait decoded into a local texture")
	check(records.total_events() == 0, "offline records remain separate")
	var other = Career.new("")
	for i in 29:
		other.record_match(2, 0, i % 2, 100 + i, "")
	sync.cloud.events.append({"type": "remote", "profile": "alice", "data": other.export_data()})
	sync.tick(1.0)
	check(records.total_events() == 29 and sync.cloud.sent.is_empty(), "restore first")
	check(sync.bridge.sent.size() == 1 and sync.bridge.sent[0].total == 15 and not sync.bridge.sent[0].has("rate"), "minimum games")
	sync.bridge.events.append({"type": "board", "key": "total", "rows": [], "me": {}})
	sync.bridge.events.append({"type": "saved"})
	sync.tick(1.0)
	check(sync.bridge.loads.size() == 2, "reload active board after changed score")
	records.record_match(2, 0, -1, 200, "")
	sync.tick(1.0)
	check(sync.bridge.sent[1].size() == 1 and sync.bridge.sent[1].rate == 5000, "draw included, no counter increments")
	check(sync.cloud.sent.size() == 1 and sync.cloud.sent[0][0] == "alice", "backup after settlement")
	sync.bridge.events.append({"type": "failed"})
	sync.tick(1.0)
	sync.show("rate", true)
	check(sync.bridge.sent.size() == 3 and sync.bridge.sent[2].rate == 5000, "retry same absolute score")
	sync.bridge.events.append({"type": "saved"})
	records.record_match(2, 0, 1, 201, "")
	sync.tick(1.0)
	check(sync.bridge.sent[-1].rate == 4839, "rate can fall")
	var branched = Career.new("")
	branched.record_clear(2, "")
	check(Sync.compare(records.export_data(), branched.export_data()) == 2, "no overwrite of divergent history")
	var remote = JSON.parse_string(JSON.stringify(other.export_data()))
	check(Sync.compare(records.export_data(), remote) == 1, "local contains cloud history")
	remote.recent = ["invalid"]
	check(Sync.compare(records.export_data(), remote) == 2, "ignore invalid remote history")
	var a = records.export_data()
	var b = records.export_data()
	a.conquests = {"21": true}
	b.conquests = {"42": true}
	check(Sync.compare(a, b) == 2, "different campaign histories cannot overwrite each other")
	check(sync.player_name == "初始昵称" and not sync.identity_sync_error, "ready carries platform nickname")
	check(sync.refresh_identity() and sync.bridge.refreshes == 1, "manual refresh calls bridge")
	sync.bridge.events.append({"type": "identity", "name": "  新同步昵称  "})
	sync.tick(1.0)
	check(sync.player_name == "新同步昵称" and not sync.identity_sync_error, "identity event updates nickname")
	sync.bridge.events.append({"type": "identity_error"})
	sync.tick(1.0)
	check(sync.identity_sync_error, "identity error keeps flag for UI")
	sync.bridge.events.append({"type": "unavailable", "reason": "account"})
	sync.tick(1.0)
	check(sync.state == "account" and sync.boards.is_empty() and sync.pending.is_empty(), "clear identity on change")
	check(sync.player_name == "", "unavailable clears synced nickname")
	check(records.profile == "" and records.row(2).clears == 1, "offline records restored")
	_daily()
	print("Rank sync failures ", failures)
	quit(int(failures > 0))

func _daily() -> void:
	var records = Career.new("")
	var fake := FakeDaily.new()
	var sync = Sync.new()
	sync.setup(records, fake)
	var bridge = Mock.new()
	bridge.extra_keys = ["daily"]
	sync.bridge = bridge
	sync.cloud = Mock.new()
	sync.show("daily")
	sync.tick(1.0)
	check(bridge.sent.is_empty(), "stored local best is not claimed on login")
	sync.daily_changed()
	check(bridge.sent.size() == 1 and bridge.sent[0].get("daily", 0) == 1280 and bridge.sent[0].size() == 1, "daily submits while career cloud loads")
	sync.tick(1.0)
	check(bridge.sent.size() == 1, "in-flight daily not duplicated")
	bridge.events.append({"type": "saved"})
	sync.tick(1.0)
	check(sync._daily_dirty_day == "" and sync._daily_sent_day == "2026-12-22", "daily save records period")
	fake.today = "2026-12-23"
	sync.tick(1.0)
	check(sync._boards_day == "2026-12-23" and not sync.boards.has("daily"), "midnight refreshes open daily board")
	fake.day_key = "2026-12-23"
	fake.best = 0
	sync.daily_changed()
	check(bridge.sent.size() == 1, "zero daily score is not submitted")
	fake.best = 1280
	sync.daily_changed()
	check(bridge.sent.size() == 2 and bridge.sent[-1].get("daily", 0) == 1280 and bridge.sent[-1].size() == 1, "same best on a new day still submits")
	bridge.events.append({"type": "unavailable", "reason": "account"})
	sync.tick(1.0)
	check(sync._daily_dirty_day == "", "account switch drops unsaved daily score")
	fake.day_key = "2026-12-22"
	fake.best = 1400
	sync.state = "ready"
	sync.daily_changed()
	check(bridge.sent.size() == 2, "previous day score never enters new period")
