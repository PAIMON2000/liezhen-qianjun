extends SceneTree

# Two real Versus instances, with JSON passed through an in-memory link. Keep
# local drafts separate so the guest must mirror every unit and building.
const Duel = preload("res://src/versus.gd")
const Model = preload("res://src/campaign_model.gd")
const Archive = preload("res://src/battle_archive.gd")
const State = preload("res://src/policy_state.gd")
const Clock = preload("res://src/lockstep.gd")
var ids: Array
var seat := 0
var inputs := []
var packets := [{}, {}]
var stopped := false
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func send(raw: String) -> void:
	check(raw.to_utf8_buffer().size() <= 2048, "plan fits transport")
	packets[seat] = JSON.parse_string(raw)

func input(raw: String) -> void:
	inputs.append([seat, JSON.parse_string(raw)])

func finishSync() -> void:
	check(seat == 0, "only host stops frames")
	stopped = true

func pair(a: String, b: String, fast: bool, draft_reserve := 0) -> Array:
	var factions := [ids.find(a), ids.find(b)]
	var peers := []
	for i in 2:
		var peer := Duel.new(i, factions.duplicate(), 82251, 0, fast)
		var game: Model = peer.battle
		# Skip combat before the choice while paying the actual round incomes.
		for side in 2:
			var kind: int = game.recruits(side)[0]
			var x: int = 20 if side == 0 else game.COLS - 20 - game.footprints[kind].x
			check(game.buy(side, kind, game.align_deployment_cell(kind, Vector2(x, 6))) == "", "opening placement")
		while game.round_no < game.policy_round():
			game.phase = "result"
			if not game.advance():
				return []
		for side in 2:
			game.gold[side] += draft_reserve
		peers.append(peer)
	return peers

func recruit(game: Model, me: int) -> bool:
	if not game.upgrade(me) or not game.upgrade(me):
		return false
	var preferred := {"gaul":4, "khanate":59, "peacock":86}
	var kind: int = preferred.get(game.faction_id(me), game.recruits(me)[3])
	var other: int = game.recruits(me)[4]
	if game.faction_id(me) == "gaul":
		other = 31
	# Removing the first of two purchases must transfer any first-buy offer
	# correctly when the canonical peer rebuilds only the retained company.
	var first: int = game.next_id
	if game.buy(me, kind, game.nearest_deployment_cell(me, kind, Vector2i(2, 1))) != "" or game.buy(me, other, game.nearest_deployment_cell(me, other, Vector2i(9, 9))) != "":
		return false
	if game.sell(me, first) != "" or game.buy(me, kind, game.nearest_deployment_cell(me, kind, Vector2i(6, 4))) != "":
		return false
	return game.sell(me, game.armies[me][0].id) == ""

func exchange(peers: Array, picks: Array, extra: bool) -> bool:
	if peers.size() != 2:
		return false
	var drafts := []
	for p in peers:
		var me: int = p.seat
		var local: Model = p.draft()
		check(local.policy_due(me) and not p.lock_in(local), "cannot skip cards")
		if not local.choose_policy(me, picks[p.seat]):
			return false
		local.auto_militia(me)
		if extra and not recruit(local, me):
			return false
		if local.site_limit(me):
			check(not p.lock_in(local), "cannot lock missing sites")
			check(local.place_site(me, Vector2i(13, 4) if extra else Vector2i(20, 6)), "choose noncentral site")
			check(local.auto_sites(me), "complete placement")
		if not p.lock_in(local):
			return false
		drafts.append(local)
	for p in peers:
		seat = p.seat
		p.receive({"op":"lock", "round":p.battle.round_no})
		p.update(self)
	for p in peers:
		p.receive(packets[1 - p.seat])
		if not p.failed.is_empty() or p.battle.phase != "battle":
			return false
	var game: Model = peers[0].battle
	var guest: Model = peers[1].battle
	for key in ["armies", "gold", "tiers", "sites", "policy", "cp", "next_id"]:
		check(game[key] == guest[key], "canonical " + key)
	check(game.policy == picks, "choices revealed together")
	check(peers[0].clock.fingerprint() == peers[1].clock.fingerprint(), "initial battle state")
	for i in 2:
		var local: Model = drafts[i]
		check(game.gold[i] == local.gold[i] and game.tiers[i] == local.tiers[i], "same local balance")
		check(game.armies[i].size() == local.armies[i].size(), "same army size")
		for j in local.armies[i].size():
			var c: Dictionary = local.armies[i][j]
			var copy: Dictionary = game.armies[i][j]
			check(copy.cell == c.cell and copy.kind == c.kind and copy.paid == c.paid, "canonical unit cell and paid amount")
		check(game.sites[i] == local.sites[i], "canonical site coordinates")
		# A second draft from the canonical board must match.
		check(peers[i].draft().sites[i] == local.sites[i], "building round trip")
	return true

func play(peers: Array, six: bool) -> bool:
	inputs.clear()
	stopped = false
	for p in peers:
		seat = p.seat
		p.clock.start(self)
	for id in range(1, Clock.PREP + 2 * peers[0].battle.LIMIT + 10):
		var event := {"id":id, "inputs":inputs}
		inputs = []
		for p in peers:
			seat = p.seat
			var clock: Clock = p.clock
			clock.frame(event, self)
			if clock.failed != "":
				push_error(clock.failed)
				return false
			if id == 1:
				if six and seat == 1:
					for i in 8:
						clock.submit(self, p.battle.armies[1][0].id, Vector2(580, 260 + i * 16), false, -1)
					check(clock.pending.size() == 7, "only seven commands accepted")
				elif six:
					clock.submit(self, 10000, Vector2(540, 300), false, -1)
				elif seat == 0:
					clock.submit(self, p.battle.armies[0][0].id, Vector2(650, 300), false, 10010)
			if id == 2:
				check(p.battle.cp == ([4, 0] if six else [4, 5]), "stamina budgets and special IDs")
				clock.prepare(self)
		if stopped:
			break
	if not stopped:
		return false
	for p in peers:
		seat = p.seat
		p.clock.stop()
		check(p.clock.failed == "" and p.clock.checks == [{}, {}], "lockstep checkpoints")
		p.update(self)
	for p in peers:
		seat = p.seat
		p.receive(packets[1 - seat])
		p.update(self)
		check(p.verified and p.failed == "", "verified result with policies")
	return peers[0].verified and peers[1].verified

func replay_round(game: Model) -> bool:
	# Empty paths use LocalRecord's in-memory mode, never the player's history.
	var archive := Archive.new("")
	if archive.save_round(game, "联机", 1) != 0:
		push_error(archive.error)
		return false
	var share := archive.export_code(0)
	var imported := Archive.new("")
	if share.is_empty() or not imported.import_code(share):
		push_error("share failed " + archive.error + imported.error)
		return false
	for source in [archive, imported]:
		var replay: Model = source.replay(0)
		if not replay:
			push_error(source.error)
			return false
		check(State.snapshot(game) == State.snapshot(replay), "choices and sites restored")
		check(replay.fighters.size() == game.fighters.size(), "specials regenerated once")
		for i in game.LIMIT:
			if replay.phase != "battle":
				break
			replay.step()
		check(source.verify(replay), "local and shared replay " + source.error)
		check(Clock.new(replay, 1).fingerprint() == Clock.new(game, 1).fingerprint(), "identical final simulation")
	return true

func rejected_plans() -> void:
	var last_cell: int = Model.EXPANDED_GRID.x * Model.EXPANDED_GRID.y - 1
	for pick in [[0], [0, 0, 0, 6, 9, 12], [0, 0, 3, 6, 9, last_cell], [3], [0, 0, 3, 6, 9, 12, 15], [-1]]:
		var peer: Duel = pair("zhendan", "zhendan", false)[0]
		check(not peer._apply(1, {"policy":pick, "sold":-1, "tier":1, "units":[]}), "reject malformed wall or choice")

func run() -> bool:
	ids = Model.new(2).cfg.factions.map(func(f): return f.id)
	rejected_plans()
	for fast in [false, true]:
		for i in ids.size():
			for slot in 3:
				# Each faction plays both seats with each card in both modes.
				# Fund two upgrades and both purchases before testing discount transfer.
				var peers := pair(ids[i], ids[(i + 1) % ids.size()], fast, 400 if fast else 0)
				if not exchange(peers, [slot, slot], true):
					push_error("draft %s slot %d quick %s" % [ids[i], slot, fast])
					return false
		print("Verified 48 draft pairs, quick=", fast)
	for six in [false, true]:
		var peers := pair("peacock", "zhendan", true) if six else pair("zhendan", "sultanate", false)
		if not exchange(peers, [0, 2] if six else [0, 0], false):
			return false
		if not play(peers, six) or not replay_round(peers[0].battle):
			return false
		print("Verified peer reports, archive and sharing: ", peers[0].report)
		for p in peers:
			p.receive({"op":"next", "round":p.battle.round_no})
			check(p.advance(), "advance after verification")
			check(not p.draft().policy_due(p.seat), "choice persists")
		check(peers[0].battle.gold == peers[1].battle.gold, "next-round payout")
	print("Policy sync: ", checks, " checks, ", failures, " failures")
	return failures == 0

func _initialize() -> void:
	quit(0 if run() else 1)
