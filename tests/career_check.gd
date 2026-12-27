extends SceneTree

const Career = preload("res://src/career.gd")
const Duel = preload("res://src/versus.gd")
const Realm = preload("res://src/realm.gd")
const Store = preload("res://src/realm_store.gd")
var failures := 0

class Link:
	var start := ""

	func poll() -> String:
		var event := start
		start = ""
		return event

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _campaign() -> void:
	var career := Career.new("")
	for emblem in Realm.ROSTER.size():
		var realm := Realm.new()
		realm.conquered.connect(career.record_clear.bind(career.profile))
		realm.start_ember(emblem, 1)
		for i in realm.owner.size():
			realm.owner[i] = emblem if i < 120 else (emblem + 1) % 16
		realm._victory()
		check(realm.milestone == 50 and career.revision == emblem + 1, "halfway records a clear")
		realm.owner.fill(emblem)
		realm._victory()
		realm.milestone = 0
		realm._victory()
		check(career.row(Realm.ROSTER[emblem]).clears == 1, "emblem maps to campaign faction %d" % emblem)
	check(career.row().clears == 16 and career.row().games == 0, "career counts campaign clears without adding battles")

func _checkpoints() -> void:
	var store := Store.new("")
	var initial := Realm.new()
	var other := Realm.new()
	check(initial.rng.seed != other.rng.seed, "fresh campaigns get independent seeds")
	initial.start_ember(0, 1)
	initial.rng.seed = -9007199254740993
	check(store.save(0, initial), "save campaign before victory")
	initial.rng.randi()
	check(store.save(1, initial), "copy a later checkpoint of the same campaign")
	other.start_ember(0, 1)
	check(store.save(2, other), "different campaign, same faction")
	var career := Career.new("")
	check(not career.export_data().has("conquests"), "v1 exports omit empty history")
	for slot in [0, 1, 0, 2]:
		var scene = load("res://src/campaign.gd").new()
		scene.w = 640
		scene.h = 360
		scene.career = career
		scene._command("mode_pve")
		scene.world.store = store
		scene.world.choosing_slot = true
		scene._command("realm_resume_%d" % slot)
		var realm = scene.world.r
		check(realm.player == 0, "resume existing realm")
		for i in realm.owner.size(): realm.owner[i] = realm.player if i < 120 else 1
		realm._victory()
		realm.owner.fill(realm.player)
		realm._victory()
		var expected := 2 if slot == 2 else 1
		check(career.row(Realm.ROSTER[0]).clears == expected, "one clear per campaign, not per checkpoint")
		var snapshot := career.export_data()
		check(snapshot.conquests.has("-9007199254740993"), "seed retained beyond safe JS integers")
		scene.free()
		career = Career.new("")
		check(career.restore_data(JSON.parse_string(JSON.stringify(snapshot))), "reload campaign history")
	var invalid := career.export_data()
	invalid.conquests = {"bad-id": true}
	check(not career.restore_data(invalid), "invalid checkpoint history")

func _duel(career: Career, seat: int, winner: int, match_seed: int, final: bool, agrees: bool) -> void:
	var duel := Duel.new(seat, [2, 4], match_seed, 0)
	duel.match_verified.connect(career.record_match.bind(match_seed, career.profile))
	duel.battle.phase = "result"
	duel.battle.outcome = 1 - seat
	duel.battle.match_over = final
	duel.battle.match_winner = winner
	duel.report = "summary".sha256_text()
	var before := career.total_events()
	duel.update(self)
	check(career.total_events() == before, "local result alone cannot settle")
	duel.receive({"op": "report", "round": 1, "data": duel.report if agrees else "different".sha256_text()})
	duel.update(self)
	duel.update(self)
	check(duel.verified == agrees, "compare both peers")

func _pvp() -> void:
	var career := Career.new("")
	_duel(career, 0, 0, 1, false, true)
	_duel(career, 0, 0, 2, true, false)
	check(career.revision == 0, "ignore partial and conflicting reports")
	_duel(career, 0, 0, 1, true, true)
	_duel(career, 0, 0, 1, true, true)
	_duel(career, 1, 1, 3, true, true)
	check(career.row().streak == 2 and career.row(4).wins == 1, "guest wins in host coordinates")
	_duel(career, 0, -1, 4, true, true)
	_duel(career, 0, 1, 5, true, true)
	_duel(career, 0, 1, 6, true, true)
	var total := career.row()
	check(total.games == 5 and total.wins == 2 and total.losses == 2 and total.draws == 1, "only verified matches")
	check(total.rate == 40.0 and career.row(2).rate == 25.0, "use game-weighted rates")
	check(total.streak == 0 and total.best_streak == 2 and career.row(4).streak == 1, "independent streaks")

func _routing() -> void:
	var scene = load("res://src/campaign.gd").new()
	scene.w = 640
	scene.h = 360
	scene.career = Career.new("")
	scene.link = Link.new()
	for mode in ["lan", "remote"]:
		scene.connecting = true
		scene.home.mode = mode
		scene.link.start = JSON.stringify({"type": "start", "host": 1, "guest": 2, "map": 0, "seat": 1, "seed": 77})
		scene._poll_online()
		var duel = scene.duel
		duel.battle.phase = "result"
		duel.battle.match_over = true
		duel.battle.match_winner = 1
		duel.report = "verified".sha256_text()
		duel.other_report = duel.report
		scene._poll_online()
		check(scene.career.row(2).wins == int(mode == "remote"), "only the remote guest earns a win")
	scene.free()

func _profiles() -> void:
	var path := "user://career_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var career := Career.new(path)
	career.record_clear(0, "")
	career.select_profile("first")
	check(career.total_events() == 0, "no guest migration")
	career.record_clear(1, "")
	career.record_match(1, 0, 0, 700, "first")
	check(career.storage_ok and career.total_events() == 2, "initial login may finish mid-game")
	career.select_profile("second")
	career.record_match(1, 1, 0, 701, "first")
	check(career.total_events() == 0, "account switch cannot steal a match")
	career = Career.new(path)
	check(career.row().clears == 1 and career.revision == 0, "reload guest")
	career.select_profile("first")
	career.record_match(1, 1, 0, 701, "first")
	check(career.row(1).losses == 1 and career.total_events() == 3, "reload and suppress replay")
	check(career.revision == 1, "duplicate match cannot invalidate sync")
	for suffix in ["offline", "first".sha256_text()]:
		DirAccess.remove_absolute(path + "_" + suffix + ".json")
	var blocked := Career.new(path + "/missing")
	blocked.record_clear(0, "")
	check(not blocked.storage_ok and blocked.total_events() == 1, "failure keeps session data")

func _sync() -> void:
	var original := Career.new("")
	for i in 70:
		original.record_match(0, 0, 0, i, "")
	original.record_clear(2, "")
	var data = JSON.parse_string(JSON.stringify(original.export_data()))
	check(data.recent.size() == Career.RECENT_LIMIT, "bounded replay window")
	var restored := Career.new("")
	check(restored.restore_data(data) and restored.row() == original.row(), "JSON restore")
	data.factions.gaul.wins = -1
	check(not restored.restore_data(data), "reject negative score")
	data.factions.gaul.wins = 1.5
	check(not restored.restore_data(data), "reject fractional score")
	data.factions.gaul.wins = 2
	check(not restored.restore_data(data), "reject impossible streak")
	check(not restored.restore_data({"version": 2}), "reject unknown versions")
	check(not restored.restore_data({"version": "1"}), "reject malformed version type")
	check(restored.revision == 1 and restored.row() == original.row(), "failed restore has no side effects")
	var copy := restored.export_data()
	copy.factions.clear()
	check(restored.total_events() == 71, "export cannot mutate live state")

func _initialize() -> void:
	_campaign()
	_checkpoints()
	_pvp()
	_profiles()
	_sync()
	_routing()
	print("Career failures: ", failures)
	quit(1 if failures else 0)
