extends RefCounted

signal match_verified(faction: int, seat: int, winner: int)

# Both devices draft and simulate in canonical host-left order. Each drafts privately.
const Model = preload("res://src/campaign_model.gd")
const Clock = preload("res://src/lockstep.gd")
const PolicyState = preload("res://src/policy_state.gd")
var clock
var loaded = false
var requested = false
var battle
var seat: int
var locked = false
var other_locked = false
var sent = false
var plan = {}
var report = ""
var other_report = ""
var verified = false
var failed = ""
var next_ready = false
var relay_required := false
var reconnecting := ""
var _previous := ""
var _verify_requested := false
var _relay_ok := false
var _report_ms := 0
var _reconnect_ms := 0

func _init(side: int, factions: Array, seed_value: int, map_index: int = 1, quick: bool = false, map_spec = null):
	seat = side
	battle = Model.new(seed_value, true)
	preload("res://src/match_options.gd").configure(battle, quick)
	battle.versus = true
	var Terrain = preload("res://src/field_features.gd")
	var norm_spec = null
	if map_spec is Dictionary and Terrain.CustomMaps.is_valid_spec(map_spec):
		var slot: int = map_index if Terrain.is_custom_map(map_index) else int(Terrain.CustomMaps.SLOT_MIN)
		map_index = slot
		battle.features = Terrain.from_spec(map_spec, slot)
		norm_spec = battle.features.to_spec()
	elif map_index > 0:
		battle.features = Terrain.new(map_index)
		if Terrain.is_custom_map(map_index):
			norm_spec = battle.features.to_spec()
	battle.factions = factions
	battle.enable_policies()
	battle.phase = "deploy"
	if norm_spec != null:
		_previous = JSON.stringify([seed_value, factions, map_index, quick, battle.layout_revision, norm_spec]).sha256_text()
	else:
		_previous = JSON.stringify([seed_value, factions, map_index, quick, battle.layout_revision]).sha256_text()

func draft():
	var local = Model.new(0, battle.merged_deployment)
	local.set_arena_seed(battle.arena_seed)
	local.versus = true
	local.cfg.life = battle.cfg.life
	local.cfg.rounds = battle.cfg.rounds
	local.cfg.initial_gold = battle.cfg.initial_gold
	local.features = battle.features
	local.round_no = battle.round_no
	local.next_id = battle.next_id
	local.policies_enabled = battle.policies_enabled
	local.faction_passives_enabled = battle.faction_passives_enabled
	local.phase = "opening" if local.round_no == 1 else "deploy"
	local.board = battle.board
	local.deploy_bounds = battle.deploy_bounds
	local.arena_offset = battle.arena_offset
	for i in 2:
		for key in ["gold","tiers","life","wins","factions","policy"]:
			local[key][i] = battle[key][i]
		local.sites[i] = battle.sites[i].duplicate()
		local.armies[i] = battle.armies[i].duplicate(true)
	local.auto_militia(seat)
	return local

func lock_in(local) -> bool:
	if locked or local.phase != "deploy" or local.armies[seat].is_empty(): return false
	if local.policy_due(seat) or not local.placement_complete(seat): return false
	var sold = []
	for c in battle.armies[seat]:
		if local.find_company(seat, c.id).is_empty():
			sold.append(c.id)
	# Keep the original wire format for drafts with zero or one sale.
	if sold.size() <= 1:
		sold = -1 if sold.is_empty() else sold[0]
	var units = []
	for c in local.armies[seat]:
		if c.round == local.round_no:
			var item := [c.kind,c.cell.x,c.cell.y,int(c.get("rot",0)),int(c.get("density",0))]
			units.append(item)
	plan = {"sold":sold,"tier":local.tiers[seat],"units":units,"policy":PolicyState.encode(local,seat)}
	locked = true
	return true

func _number(n, lo: int, hi: int) -> bool:
	return (n is float or n is int) and n >= lo and n <= hi and n == int(n)

# Replay only the delta against the last agreed board. Never accept a peer's
# balance, survivors or positions of retained units.
func _apply(side: int, data) -> bool:
	if not data is Dictionary or not data.get("units") is Array: return false
	if data.units.size() > battle.MAX_COMPANIES: return false
	var sales = data.get("sold")
	if _number(sales, -1, battle.next_id - 1):
		sales = [] if sales == -1 else [sales]
	if not sales is Array or sales.size() > battle.armies[side].size(): return false
	var sold: Array[int] = []
	for value in sales:
		if not _number(value, 0, battle.next_id - 1): return false
		var id := int(value)
		if id in sold or battle.find_company(side, id).is_empty(): return false
		sold.append(id)
	if not _number(data.get("tier"),battle.tiers[side],battle.cfg.upgrade_costs.size()+1): return false
	var pick = data.get("policy", [-1])
	if not pick is Array or pick.is_empty() or not _number(pick[0], -1, 2): return false
	if battle.policy_due(side):
		if not battle.choose_policy(side, int(pick[0])): return false
	elif pick[0] != battle.policy[side]:
		return false
	if not PolicyState.restore_sites(battle, side, pick): return false
	for id in sold:
		if battle.sell(side, id) != "": return false
	while battle.tiers[side] < data.tier:
		if not battle.upgrade(side): return false
	for u in data.units:
		if not u is Array or u.size() not in [3,4,5]: return false
		if not _number(u[0],0,battle.cfg.units.size()-1) or not _number(u[1],0,battle.COLS-1) or not _number(u[2],0,battle.ROWS-1): return false
		if u.size() >= 4 and not _number(u[3],0,1): return false
		if u.size() == 5 and not _number(u[4],0,1): return false
		var kind = int(u[0])
		var rot := int(u[3]) if u.size() >= 4 else 0
		var density := int(u[4]) if u.size() == 5 else 0
		var cell = Vector2i(int(u[1]),int(u[2]))
		if battle.buy(side,kind,cell,rot,density) != "": return false
	return not battle.armies[side].is_empty()

func receive(msg: Dictionary):
	if failed != "": return
	if msg.get("round") != battle.round_no: return
	match msg.get("op"):
		"lock": other_locked = true
		"plan":
			if not locked or not other_locked or battle.phase != "deploy": return
			var plans = [plan,plan]
			plans[1-seat] = msg.get("data")
			if not _apply(0,plans[0]) or not _apply(1,plans[1]) or not battle.start():
				failed = "阵容校验失败，请使用相同版本重新建房"
			else:
				clock = Clock.new(battle, seat, _previous)
		"loaded":
			if clock and seat == 0: loaded = true
		"report":
			if battle.phase != "result" or (clock and not clock.stopped): return
			var value = msg.get("data")
			if not value is String or value.length() != 64 or (other_report != "" and value != other_report):
				failed = "战果摘要异常，本局已停止"
				return
			other_report = value
		"next":
			if battle.phase == "result" and other_report != "": next_ready = true

func packet(op: String, data = null) -> String:
	return JSON.stringify({"round":battle.round_no,"op":op,"data":data})

func connection_status(reason: String) -> void:
	if failed != "": return
	var now = Time.get_ticks_msec()
	if reason == "":
		if clock: clock.received_ms = now
		if _report_ms: _report_ms = now
	elif reconnecting == "":
		_reconnect_ms = now
	reconnecting = reason

func confirm_relay(round_no: int, digest: String, error: String) -> void:
	if not _verify_requested or verified or round_no != battle.round_no: return
	if error != "" or digest != report:
		failed = error if error != "" else "房间战果校验失败"
	else:
		_relay_ok = true

func update(link):
	if failed != "": return
	if reconnecting != "":
		if Time.get_ticks_msec() - _reconnect_ms > 50000: failed = "重连超时，本局已结束"
		return
	if locked and other_locked and not sent:
		sent = true
		link.send(packet("plan",plan))
	if clock and not clock.stopped:
		if not requested and (seat == 1 or loaded):
			requested = true
			if seat == 0: link.beginSync()
			else: link.send(packet("loaded"))
		if Time.get_ticks_msec() - clock.received_ms > 20000:
			failed = "等待同步帧超时，请重新建房"
		return
	if battle.phase == "result" and report == "":
		if not clock or not clock.stopped or clock.failed != "" or clock.result_digest != clock.digest():
			failed = "本地战果校验失败，本局已停止"
			return
		report = clock.result_digest
		_report_ms = Time.get_ticks_msec()
		link.send(packet("report",report))
	if verified or report == "": return
	if _report_ms and Time.get_ticks_msec() - _report_ms > 20000:
		failed = "战果核对超时，本局不计成绩"
		return
	if other_report == "": return
	if report != other_report:
		failed = "双方战果不一致，本局已停止"
		return
	if relay_required and not _relay_ok:
		if not _verify_requested:
			_verify_requested = true
			link.verify(battle.round_no, report)
		return
	verified = true
	if battle.match_over:
		match_verified.emit(battle.factions[seat], seat, battle.match_winner)

func advance():
	if failed != "" or reconnecting != "" or not verified or not next_ready or not battle.advance(): return false
	_previous = report
	_report_ms = 0
	_verify_requested = false
	_relay_ok = false
	clock = null
	loaded = false
	requested = false
	locked = false
	other_locked = false
	sent = false
	plan = {}
	report = ""
	other_report = ""
	verified = false
	next_ready = false
	return true
