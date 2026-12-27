extends SceneTree

const Daily = preload("res://src/daily_challenge.gd")
const Archive = preload("res://src/battle_archive.gd")
const Model = preload("res://src/campaign_model.gd")
const Terrain = preload("res://src/field_features.gd")
const Realm = preload("res://src/realm.gd")
const RealmBattle = preload("res://src/realm_battle.gd")
const Clock = preload("res://src/lockstep.gd")
const Storage = preload("res://src/local_record.gd")
const FIRST_DAY = 1797868800
var failures := 0
var daily_path: String
var history_path: String
var snapshots: Array = []

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	if OS.has_feature("web"):
		quit(1)
		return
	# For a cold-start test, run once with -- write <unique-id> and a second
	# time with -- read <same-id>. No argument also tests a JSON round-trip.
	var args := OS.get_cmdline_user_args()
	var phase := "both"
	var prefix := "user://test_daily_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	if not args.is_empty():
		if args.size() != 2 or args[0] not in ["write", "read"] or not args[1].is_valid_int():
			quit(1)
			return
		phase = args[0]
		prefix = "user://test_daily_restart_%d_" % args[1].to_int()
	daily_path = prefix + "scores.json"
	history_path = prefix + "history.json"
	var proof_path := prefix + "expected.json"
	var proof := Storage.new(proof_path)
	var success := true
	if phase != "read":
		for path in [daily_path, history_path, proof_path]:
			if FileAccess.file_exists(path):
				push_error("Use a fresh test ID")
				quit(1)
				return
		success = _write_fixtures()
		check(proof.write_data({"snapshots": snapshots}), "persist expected states")
	if phase == "write":
		print("Wrote ", snapshots.size(), " battle fixtures, failures ", failures)
		quit(int(not success or failures > 0))
		return
	snapshots = proof.read_data().get("snapshots", [])
	check(snapshots.size() == 4, "persisted original states")
	success = success and snapshots.size() == 4 and _read_fixtures()
	for path in [daily_path, history_path, proof_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("Daily and replay failures ", failures)
	quit(int(not success or failures > 0))

func _write_fixtures() -> bool:
	_check_score_formula()
	var daily := Daily.new(daily_path)
	var sides := {}
	var positions := {}
	for i in 32:
		daily.refresh(FIRST_DAY + i * 86400)
		var game := daily.create_game()
		var duplicate := daily.create_game()
		sides[game.factions[0]] = true
		positions[game.arena_offset] = true
		check(game.features != null and game.features.map_index == Daily.FACTION_MAP, "daily uses the standard faction battlefield")
		check(Terrain.is_fort(daily.map_index) and not Terrain.is_fixed_arena(daily.map_index), "daily enables faction scenery and random positions")
		check(game.arena_offset.length() >= game.ARENA_MIN_SHIFT, "daily battlefield uses a randomized position")
		var terrain_stats: Dictionary = game.arena_terrain_stats()
		check(terrain_stats.buildings in range(game.ARENA_MIN_BUILDINGS, game.ARENA_MAX_BUILDINGS + 1), "daily terrain has buildings in the battle area")
		check(game.features.map_index == duplicate.features.map_index and game.arena_offset == duplicate.arena_offset and game.arena_seed == duplicate.arena_seed, "same day repeats the exact battlefield")
		check(game.factions[0] != game.factions[1], "distinct factions")
		check(game.cfg.rounds == 1 and game.tiers == [3, 3], "single round, all troops")
		# A single elite can spend the entire affordable reinforcement budget.
		var spent := 0
		for reinforcement in game.armies[1].slice(3):
			spent += game.price(1, reinforcement.kind)
		var cheapest: int = game.recruits(1).map(func(k): return game.price(1, k)).min()
		check(game.armies[0].size() == 3 and spent > 0 and spent <= Daily.EXTRA_GOLD and Daily.EXTRA_GOLD - spent < cheapest, "preset player and fully funded enemy reinforcements")
		check(game.armies == duplicate.armies and game.factions == duplicate.factions, "identical drafts")
		check(game.deployment_tile() == Vector2i(4, 4), "daily challenge uses merged square cells")
		for side in 2:
			for j in game.armies[side].size():
				var company: Dictionary = game.armies[side][j]
				var area: Rect2i = game.company_rect(company)
				check(area.position % game.deployment_tile() == Vector2i.ZERO and area.size == game.deployment_tiles(company.kind) * game.deployment_tile(), "daily formation reserves whole squares")
				for k in range(j + 1, game.armies[side].size()):
					var other: Rect2i = game.company_rect(game.armies[side][k])
					check(not area.intersects(other), "daily formations have disjoint occupancy")
					if side == 0:
						check(not area.grow(game.deployment_tile().x).intersects(other), "daily preset formations have a full square gap")
		var size_before: int = game.armies[0].size()
		var gold_before: int = game.gold[0]
		for company in game.armies[0]:
			check(company.get("preset", false) and game.sell(0, company.id) != "", "preset company cannot be sold")
		check(game.armies[0].size() == size_before and game.gold[0] == gold_before, "rejected preset sales never refund")
		check(game.gold[0] == Daily.EXTRA_GOLD and Daily.EXTRA_GOLD == 600, "allows 600 gold reinforcements")
		check(game.start() and duplicate.start(), "start")
		check(game.sim.seed_value == duplicate.sim.seed_value and game.armies == duplicate.armies, "identical seed and no extra enemy recruitment")
	check(sides.size() == 16 and positions.size() > 1, "all sixteen factions and different battlefield positions across days")
	daily.refresh(0)
	check(daily.day_key == "1970-01-01", "UTC+8 morning")
	daily.refresh(16 * 3600)
	check(daily.day_key == "1970-01-02", "UTC+8 midnight")
	daily.refresh(FIRST_DAY)
	var game := daily.create_game()
	var preset_gold: int = game.gold[0]
	var preset_size: int = game.armies[0].size()
	var extra_kind := -1
	for kind in game.recruits(0):
		if game.unlocked(0, kind) and game.price(0, kind) <= preset_gold:
			extra_kind = kind
			break
	if extra_kind >= 0:
		var placed := false
		for x in range(2, 12):
			for y in range(2, game.ROWS - 2):
				if game.buy(0, extra_kind, Vector2i(x, y)) == "":
					placed = true
					break
			if placed: break
		var added_id: int = game.armies[0].back().id
		check(placed and game.sell(0, added_id) == "" and game.gold[0] == preset_gold and game.armies[0].size() == preset_size, "reinforcement can still be undone before start")
	check(game.start(), "daily start")
	_finish(game)
	var first_score := daily.finish(game)
	check(first_score >= 0 and first_score == roundi((daily.enemy_points + daily.survivor_points) * daily.result_percent / 100.0) and daily.best == first_score, "daily score bounds")
	check(daily.finish(game) == first_score and daily.attempts == 1, "duplicate settlement")
	var scores := Daily.new(daily_path)
	scores.refresh(FIRST_DAY)
	check(scores.best == first_score and scores.attempts == 1, "persisted daily score")
	scores.refresh(FIRST_DAY + 86400)
	check(scores.best == 0 and scores.attempts == 0, "separate dates")
	scores.refresh(FIRST_DAY)
	check(scores.attempts == 1, "previous score retained")
	check(Daily.date_key(0) == "1970-01-01" and Daily.date_key(16 * 3600) == "1970-01-02", "static date key uses UTC+8")
	var history: Array = scores.history_rows()
	check(history.size() == 1 and history[0].day == scores.day_key and history[0].score == first_score and history[0].attempts == 1, "history rows expose best and attempts")
	var saved := Archive.new(history_path)
	check(saved.save_round(game, "每日") == 0, "daily archive")
	check(saved.save_round(game, "每日") == 0 and saved.size() == 1, "idempotent")
	print("Daily complete ", daily.day_key, " score ", first_score)
	_versus(saved)
	_world(saved)
	_bot(saved)
	_legacy_fixed_orders()
	return true

func _read_fixtures() -> bool:
	var loaded := Archive.new(history_path)
	var daily := Daily.new(daily_path)
	daily.refresh(FIRST_DAY)
	check(daily.attempts == 1, "challenge score survives restart")
	check(loaded.size() == 4 and loaded.storage_ok(), "four disk records")
	check(loaded.replay(-1) == null and loaded.replay(4) == null, "out-of-bounds record")
	for i in loaded.size():
		var replay := loaded.replay(i)
		if not replay:
			check(false, "open replay %d — %s" % [i, loaded.error])
			continue
		check(not replay.order(0, 0, Vector2.ZERO), "read only")
		if i == 2:
			check(loaded.seat == 1 and replay.cfg.rounds == 7 and replay.cfg.life == 5, "guest metadata")
			check(replay.life == [4, 4] and replay.wins == [1, 1], "round start restored")
			check(loaded.jump_tick(i) == 15, "jump to guest order - 2 seconds")
		var actual := _finish(replay)
		check(actual == snapshots[i].map(func(n): return int(n)), "reconstructed positions, HP and RNG state %d" % i)
		if i == 3:
			var scorer := Daily.new("")
			scorer.refresh(FIRST_DAY)
			var original := scorer.create_game()
			var saved: Dictionary = loaded._records[i]
			check(int(saved.map) == Daily.FACTION_MAP and int(saved.arena_seed) == original.arena_seed and replay.arena_seed == original.arena_seed, "daily archive records the original map and arena seed")
			check(replay.features != null and replay.features.map_index == Daily.FACTION_MAP and replay.arena_offset == original.arena_offset, "daily replay retains its original battlefield and position")
			check(scorer.finish(replay) == daily.best, "same best score after replay")
		check(loaded.verify(replay), "round %d — %s" % [i, loaded.error])
		check(loaded.save_round(replay, "回放") == -1, "playback never enters archive")
	check(loaded.size() == 4, "unchanged history after replay")
	_share(loaded)
	_check_expired(loaded)
	_long_battle()
	_expanded_layout_replay()
	_match_groups()
	_damage_control(loaded)
	return true

func _check_expired(loaded: Archive) -> void:
	var path := history_path + ".mixed"
	var previous: Dictionary = loaded._records[0].duplicate(true)
	var other: Dictionary = previous.duplicate(true)
	previous.max_life = 20
	other.max_life = 50
	var store := Storage.new(path)
	check(store.write_data({"format": Archive.FORMAT, "records": [previous, other, loaded._records[0]]}), "mixed archive")
	var history := Archive.new(path)
	check(history.size() == 3 and history.has_played_round(), "old results retained")
	for i in 2:
		check(history._records[i].outcome == previous.outcome, "retain winner")
		check(history.replay(i) == null and history.error == Archive.EXPIRED, "no expired playback")
		check(history.export_code(i) == "" and history.error == Archive.EXPIRED, "no expired sharing")
		var code := history._pack(history._payload(history._records[i]))
		check(not history.import_code(code) and history.error == Archive.EXPIRED, "expired share notice")
	check(history.replay(2) != null and history.size() == 3, "current playback still works")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _run_to_result(game: Model) -> void:
	check(game.start(), "group round start")
	for i in game.LIMIT:
		if game.phase != "battle": break
		game.step()
	check(game.phase == "result", "group round result")

func _match_groups() -> void:
	var archive := Archive.new("")
	var game := Model.new(707)
	game.versus = true
	game.phase = "deploy"
	check(game.buy(0, 0, Vector2i(19, 6)) == "" and game.buy(1, 0, Vector2i(4, 6)) == "", "group match armies")
	for r in 3:
		if r > 0:
			check(game.advance(), "group match advance")
		_run_to_result(game)
		check(archive.save_round(game, "联机", 0) == 0, "group round saved")
	check(archive.size() == 3 and archive.groups() == [[0, 1, 2]], "same match rounds grouped newest first")
	archive.open_group_at(0)
	check(archive.open_group == 0 and archive.round_page == 0, "open multi-round group")
	archive.page_by(1)
	check(archive.round_page == 0, "short group does not page")
	archive.close_group()
	check(archive.open_group == -1, "close group returns to match list")

	var other := Model.new(708)
	other.versus = true
	other.phase = "deploy"
	check(other.buy(0, 0, Vector2i(19, 6)) == "" and other.buy(1, 0, Vector2i(4, 6)) == "", "other match armies")
	_run_to_result(other)
	check(archive.save_round(other, "联机", 0) == 0 and archive.groups() == [[0], [1, 2, 3]], "separate matches stay separate")

	var legacy: Array = []
	for row in archive._records:
		var stripped: Dictionary = row.duplicate(true)
		stripped.erase("match")
		legacy.append(stripped)
	var legacy_path := "user://test_match_groups_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	Storage.new(legacy_path).write_data({"format": Archive.FORMAT, "records": legacy})
	var loaded_legacy := Archive.new(legacy_path)
	check(loaded_legacy.groups() == [[0], [1, 2, 3]], "legacy disk records chain consecutive rounds")
	if FileAccess.file_exists(legacy_path):
		DirAccess.remove_absolute(legacy_path)
	legacy[2]["round"] = 9
	var gapped := Archive.new("")
	gapped._records = legacy
	check(gapped.groups() == [[0], [1], [2], [3]], "round gaps split legacy groups")

	var guest := Archive.new("")
	check(guest.import_code(archive.export_code(1)), "share round from group")
	check(guest.groups() == [[0]] and guest.size() == 1, "imported code stays a standalone row")

func _long_battle() -> void:
	# Recorded retreat orders keep both catapults outside firing range until past the old 90s deadline.
	for legacy in [false, true]:
		var game := Model.new(42)
		game.versus = true
		game.phase = "deploy"
		game.tiers = [3, 3]
		for side in 2:
			check(game.buy(side, 6, Vector2i(0 if side == 0 else game.COLS - game.footprints[6].x, 6)) == "", "distant deployment")
		check(game.start(), "start long battle")
		for side in 2:
			game.order(side, game.armies[side][0].id, Vector2(-400 if side == 0 else 1600, 166), false)
		var old_end := 90 * Model.HZ
		if legacy:
			game.sim.limit = old_end
		for i in old_end:
			game.step()
		check((game.phase == "result") == legacy, "only old recordings end at ninety seconds")
		if not legacy:
			check(game.order(0, 0, Vector2.ZERO, false, 1), "orders after the old deadline")
			game.order(1, game.armies[1][0].id, Vector2.ZERO, false, 0)
			for i in 300 * Model.HZ:
				if game.phase != "battle": break
				game.step()
			check(game.phase == "result" and game.tick > old_end, "finish after a long march")
		var saved := Archive.new("")
		check(saved.save_round(game, "联机") == 0, "archive long or historical battle")
		var guest := Archive.new("")
		check(guest.import_code(saved.export_code(0)), "import long or historical battle")
		var replay := guest.replay(0)
		if not replay:
			check(false, "load long battle")
			continue
		for i in game.tick:
			replay.step()
		check(guest.verify(replay), "reproduce the original end of each battle")

func _expanded_layout_replay() -> void:
	for revision in [Model.EXPANDED_LAYOUT, Model.CURRENT_LAYOUT]:
		var game := Model.new(92, true)
		game.use_deployment_layout(revision)
		game.phase = "deploy"
		game.versus = true
		for side in 2:
			var cell := game.nearest_deployment_cell(side, 0, Vector2i(33 if side == 0 else 1, 25), 0, side)
			check(game.buy(side, 0, cell, 0, side) == "", "expanded replay fixture")
		_run_to_result(game)
		var archive := Archive.new("")
		check(archive.save_round(game, "联机") == 0, "save expanded layout revision %d" % revision)
		var imported := Archive.new("")
		check(imported.import_code(archive.export_code(0)), "share expanded layout revision %d" % revision)
		var replay := imported.replay(0)
		if replay == null:
			check(false, "restore expanded layout revision")
			continue
		check(replay.layout_revision == revision and replay.formation_offsets(0) == game.formation_offsets(0) and replay.armies[1][0].density == 1, "restore exact geometry and density")
		for i in replay.LIMIT:
			if replay.phase != "battle": break
			replay.step()
		check(imported.verify(replay), "expanded battle remains deterministic for revision %d" % revision)

func _finish(game: Model) -> Array:
	var clock := Clock.new(game, 0)
	var states := []
	for step in game.LIMIT:
		if game.phase != "battle":
			break
		game.step()
		if game.tick == 90:
			states.append(clock.fingerprint())
	check(game.phase == "result", "reached result")
	states.append(clock.fingerprint())
	if not game is Archive.Playback:
		snapshots.push_front(states)
	return states

func _versus(archive: Archive) -> void:
	var game := Model.new(8812)
	game.versus = true
	game.phase = "deploy"
	game.cfg.life = 5
	game.cfg.rounds = 7
	game.life = [4, 4]
	game.wins = [1, 1]
	game.round_no = 3
	game.next_id = 21
	check(game.buy(0, 1, Vector2i(19, 4)) == "", "first army")
	check(game.buy(1, 0, Vector2i(4, 4)) == "", "second army")
	check(game.start(), "versus start")
	check(game.order(0, 21, Vector2(520.125, 172.4321)), "prep move")
	check(not game.order(0, 21, Vector2(520.125, 172.4321)), "reject duplicate")
	for i in 45:
		game.step()
	check(game.order(1, 22, Vector2.ZERO, false, 21), "guest target")
	_finish(game)
	check(game.order_log.size() == 2, "only accepted orders")
	check(archive.save_round(game, "联机", 1) == 0, "guest archive")

func _world(archive: Archive) -> void:
	var realm := Realm.new()
	realm.pick(1)
	realm.source = 2
	realm.dest = 4
	realm.army[2] = [realm.kinds(1)[0], realm.kinds(1)[0], realm.kinds(1)[0]]
	realm.army[4] = [realm.kinds(2)[0]]
	var game := RealmBattle.new(552)
	game.prepare(realm)
	check(game.start(), "city encounter")
	_finish(game)
	check(archive.save_round(game, "战役") == 0, "city archive")

func _bot(archive: Archive) -> void:
	var game := Model.new(221)
	game.phase = "deploy"
	game.tiers = [2, 2]
	check(game.buy(0, 1, Vector2i(20, 6)) == "", "AI test infantry")
	check(game.buy(0, 3, Vector2i(14, 6)) == "", "AI test archers")
	check(game.buy(1, 4, Vector2i(3, 6)) == "", "AI test cavalry")
	check(game.start(), "AI start")
	_finish(game)
	check(not game.order_log.is_empty() and game.order_log.front()[1] == 1, "AI order captured")
	check(archive.save_round(game, "人机") == 0, "AI archive")

func _legacy_fixed_orders() -> void:
	var game := Model.new(4321)
	game.stamina_enabled = false
	game.cfg.command_points = 4
	game.versus = true
	game.phase = "deploy"
	check(game.buy(0, 1, Vector2i(19, 4)) == "" and game.buy(1, 0, Vector2i(4, 4)) == "", "legacy fixture armies")
	game.start()
	var aid: int = game.armies[0][0].id
	game.order(0, aid, Vector2(560, 210))
	for i in 90:
		game.step()
	game.order(0, aid, Vector2(610, 240))
	for i in game.LIMIT:
		if game.phase != "battle": break
		game.step()
	var saved := Archive.new("")
	check(saved.save_round(game, "人机") == 0, "legacy fixed-mode save")
	var row: Dictionary = saved._records[0].duplicate(true)
	row.erase("stamina")
	row.erase("cp_bonus")
	var memory := Archive.new("")
	memory._records = [row]
	var local: Model = memory.replay(0)
	for i in game.LIMIT:
		if not local or local.phase != "battle": break
		local.step()
	check(local != null and memory.verify(local), "legacy record without stamina flag replays")
	var legacy_code := memory.export_code(0)
	var imported := Archive.new("")
	check(imported.import_code(legacy_code), "legacy fixed-points share code imports: " + imported.error)
	var shared: Model = imported.replay(0)
	for i in game.LIMIT:
		if not shared or shared.phase != "battle": break
		shared.step()
	check(shared != null and imported.verify(shared), "legacy share code replays identically")

func _share(archive: Archive) -> void:
	# Randomly shifted fields can produce a non-integer Vector2 coordinate whose
	# last decimal digit changes when Godot parses the full-precision JSON.
	var fractional_row: Dictionary = archive._records[2].duplicate(true)
	var point := Vector2(1213.3951416015625, 369.35711669921875)
	fractional_row.orders[0][3] = point.x
	fractional_row.orders[0][4] = point.y
	var fractional_payload := archive._payload(fractional_row)
	var decoded := archive._unpack(archive._pack(fractional_payload))
	check(not decoded.is_empty() and archive._payload(decoded) == fractional_payload, "fractional battlefield coordinates retain replay identity after sharing")
	var guest := Archive.new("")
	var codes := []
	for i in archive.size():
		var code := archive.export_code(i)
		check(code.begins_with(Archive.SHARE_PREFIX) and code.length() <= Archive.MAX_CODE, "compact code")
		check(guest.import_code(code), "import replay %d %s" % [i, guest.error])
		check(guest.export_code(0) == code, "stable encoding")
		codes.append(code)
	check(guest.size() == archive.size(), "unique imports")
	if guest.size() != archive.size():
		return
	check(guest.import_code(codes[2]) and guest.size() == archive.size(), "deduplicate and reorder")
	var legacy_code := String(codes[0]).replace("LZQJ1.", "ROOK1.")
	check(not guest._unpack(legacy_code).is_empty() and guest._unpack(legacy_code) == guest._unpack(codes[0]), "legacy ROOK1 code decodes")
	check(guest.export_code(0) == codes[2] and guest._records[0].mode == "分享", "new first record")
	var replay := guest.replay(0)
	if replay:
		_finish(replay)
		check(guest.verify(replay) and guest.seat == 1, "shared playback verified")
	else:
		check(false, "shared simulation created")
	var original: Array = guest._records.duplicate(true)
	var record: Dictionary = archive._records[0].duplicate(true)
	record.mode = "private"
	record.date = "hidden"
	check(archive._pack(archive._payload(record)) == codes[0], "no local metadata")
	var invalid := ["", "LZQJ0.", codes[0].left(-2), "a".repeat(Archive.MAX_CODE + 1),
		guest._pack([]), guest._pack([[[[1]]]]), guest._pack(["data"])]
	for field in ["map", "rules", "seat", "seed", "tick", "points"]:
		var altered: Dictionary = record.duplicate(true)
		altered[field] = -1
		invalid.append(guest._pack(guest._payload(altered)))
	for kind in 7:
		var altered: Dictionary = record.duplicate(true)
		match kind:
			0: altered.roster[0][2] = 100000
			1: altered.roster[0][3] = 23
			2: altered.factions[0] = 1
			3: altered.roster[0][3] = altered.roster[1][3]
			4: altered.roster[0][1] = altered.roster[1][1]
			5: altered.orders[0][2] = 99999
			6: altered.rules = int(altered.rules) ^ 1
		invalid.append(guest._pack(guest._payload(altered)))
	for code in invalid:
		check(not guest.import_code(code) and not guest.error.is_empty(), "bad import rejected")
	check(guest._records == original, "invalid imports do not modify history")
	print("Share code lengths ", codes.map(func(code): return code.length()), ", invalid cases ", invalid.size())

func _damage_control(archive: Archive) -> void:
	var row: Dictionary = archive._records.front().duplicate(true)
	row.roster[0][2] = 999999
	var data := {"format": Archive.FORMAT, "records": [null, {}, row, archive._records[1]]}
	check(archive._store.write_data(data), "write malformed history")
	var loaded := Archive.new(history_path)
	check(loaded.size() == 1 and loaded.replay(0) != null, "skip only damaged records")
	loaded._records[0].rules = 0
	check(loaded.replay(0) == null and not loaded.error.is_empty(), "reject incompatible unit rules")

func _check_score_formula() -> void:
	var scorer := Daily.new("")
	scorer.refresh(FIRST_DAY)
	for outcome in [0, -1, 1]:
		var game := scorer.create_game()
		check(game.start(), "score fixture starts")
		var enemy_total := 0
		var enemy_lost := 0.0
		var survivors := 0.0
		for f in game.fighters:
			var cost: int = game.unit(f.kind).cost
			f.company.alive = f.company.total / 2
			var fraction: float = float(f.company.alive) / f.company.total
			if f.side == 1:
				enemy_total += cost
				enemy_lost += cost * (1.0 - fraction)
			else:
				survivors += cost * fraction
		game.outcome = outcome
		game.phase = "result"
		var result := scorer.finish(game)
		var expected_enemy := enemy_total if outcome == 0 else roundi(enemy_lost)
		var expected_percent := 110 if outcome == 0 else (100 if outcome == -1 else 90)
		check(scorer.enemy_points == expected_enemy, "enemy score including full victory credit")
		check(scorer.survivor_points == roundi(survivors), "surviving troop value")
		check(scorer.result_percent == expected_percent, "outcome multiplier")
		check(result == roundi((expected_enemy + roundi(survivors)) * expected_percent / 100.0), "weighted daily score")
