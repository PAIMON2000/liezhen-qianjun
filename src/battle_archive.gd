extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const LEGACY_LIMIT = 90 * Model.HZ
const Terrain = preload("res://src/field_features.gd")
const Wildlife = preload("res://src/battle_wildlife.gd")
const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
const Storage = preload("res://src/local_record.gd")
const Policies = preload("res://src/policy_state.gd")
const CAPACITY = 36
const PAGE_SIZE = 4
const FORMAT = 1
const SHARE_PREFIX = "LZQJ1."
const LEGACY_SHARE_PREFIX = "ROOK1."
const MAX_CODE = 8192
const MAX_DECODED = 16384
# Numeric fields only. Never send local time, account, room or display name.
const SHARE_FIELDS = ["seed", "map", "seat", "round", "rounds", "max_life",
	"points", "tiers", "wins", "life", "gold", "factions", "roster", "orders",
	"rules", "tick", "contact", "outcome", "cp", "damage", "alive"]

# Replay uses the original battle seed, the original formation IDs (they may
# have gaps after sales), and every accepted input, including AI and remote
# players. The historical result is never fed to the simulation as an input.
class Playback extends Model:
	var inputs: Array = []
	var expected: Dictionary
	var cursor := 0
	var input_error := false

	func _battle_seed() -> int:
		return int(expected.seed)

	func order(_side: int, _id: int, _destination: Vector2, _append: bool = false, _enemy_id: int = -1, _guard := false) -> bool:
		return false

	func apply_inputs() -> void:
		while cursor < inputs.size() and inputs[cursor][0] == tick:
			var a: Array = inputs[cursor]
			if not super.order(int(a[1]), int(a[2]), Vector2(a[3], a[4]), a[5], int(a[6]), a.size() == 8):
				input_error = true
			cursor += 1

	func step() -> void:
		if phase == "battle":
			super.step()
			apply_inputs()

var map_index := 0
var seat := 0
var error := ""
var last_index := -1
var page := 0
var open_group := -1
var round_page := 0
var transfer_status := ""
var _records: Array = []
var _store: Storage
var _previous: WeakRef

func _init(path: String = "user://lzqj_history_v1.json") -> void:
	_store = Storage.new(path)
	var data := _store.read_data()
	if data.get("format") == FORMAT and data.get("records") is Array:
		var cfg := Model.new(0)
		for record in data.records.slice(0, CAPACITY):
			if _valid(record, cfg):
				_records.append(record)


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)

func size() -> int:
	return _records.size()

func has_played_round() -> bool:
	return _records.any(func(row): return row.mode != "分享")

func storage_ok() -> bool:
	return _store.ok

func page_by(delta: int) -> void:
	transfer_status = ""
	error = ""
	if open_group >= 0:
		var list := groups()
		if open_group >= list.size():
			close_group()
			return
		var count: int = list[open_group].size()
		round_page = clampi(round_page + delta, 0, maxi(0, (count - 1) / PAGE_SIZE))
		return
	page = clampi(page + delta, 0, maxi(0, (groups().size() - 1) / PAGE_SIZE))

func close_group() -> void:
	open_group = -1
	round_page = 0
	transfer_status = ""
	error = ""

func open_group_at(index: int) -> void:
	var list := groups()
	if index < 0 or index >= list.size() or list[index].size() < 2:
		return
	open_group = index
	round_page = 0
	transfer_status = ""
	error = ""

# Group record indices (newest first) into matches. New rows carry a local-only
# match id shared by every round of one Model instance; legacy rows without it
# chain only when adjacent rounds continue the same score and life totals.
func groups() -> Array:
	var result: Array = []
	var by_match := {}
	for i in _records.size():
		var row: Dictionary = _records[i]
		var key := ""
		if row.get("match") is String and row.match != "":
			key = "m:" + row.match
			if by_match.has(key):
				result[by_match[key]].append(i)
				continue
		if key == "" and row.mode != "分享" and not result.is_empty():
			var prev: Array = result.back()
			if prev.back() == i - 1 and _chains(row, _records[i - 1]):
				prev.append(i)
				continue
		if key != "":
			by_match[key] = result.size()
		result.append([i])
	return result

func _chains(older: Dictionary, newer: Dictionary) -> bool:
	if older.mode == "分享" or newer.mode != older.mode:
		return false
	if int(older.round) + 1 != int(newer.round):
		return false
	for field in ["map", "seat", "max_life", "points", "rounds"]:
		if int(older[field]) != int(newer[field]):
			return false
	if _ints(older.factions) != _ints(newer.factions):
		return false
	var next_life := _ints(older.life)
	var next_wins := _ints(older.wins)
	if int(older.outcome) >= 0:
		var winner := int(older.outcome)
		next_life[1 - winner] = maxi(0, next_life[1 - winner] - int(older.damage))
		next_wins[winner] += 1
	return _ints(newer.life) == next_life and _ints(newer.wins) == next_wins

# Normalize integer-valued JSON floats after a cold start for deduplication.
func _canonical(value: Variant) -> Variant:
	if value is Array:
		return value.map(_canonical)
	if value is float and value == int(value):
		return int(value)
	return value

func _payload(row: Dictionary) -> Array:
	var values := []
	for field in SHARE_FIELDS:
		values.append(_canonical(row[field]))
	# Commands are replayed through Vector2. Normalize their coordinates to that
	# precision so a JSON round-trip cannot turn an identical order into a new replay.
	for order in values[SHARE_FIELDS.find("orders")]:
		var point := Vector2(order[3], order[4])
		order[3] = _canonical(point.x)
		order[4] = _canonical(point.y)
	# Offset points (+64, above the 0..32 legacy range) tags a stamina replay
	# without changing code length or prefix.
	if row.get("stamina", false):
		values[SHARE_FIELDS.find("points")] = int(row.points) + 64
	values[SHARE_FIELDS.find("points")] += 128 * int(row.get("layout_revision", 0))
	if row.has("policies"):
		values.append(_canonical(row.policies))
	if row.has("arena_seed"):
		values.append(int(row.arena_seed))
	return values

func _pack(values: Array) -> String:
	var bytes := JSON.stringify(values, "", true, true).to_utf8_buffer()
	if bytes.size() > MAX_DECODED:
		return ""
	var body := Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_DEFLATE))
	var code := SHARE_PREFIX + body + ".%08x" % body.hash()
	return code if code.length() <= MAX_CODE else ""

const EXPIRED := "战报已过期"

static func expired(row: Dictionary) -> bool:
	return Storage.whole(row.get("max_life"), 1, 50) and int(row.max_life) in [20, 50]

func export_code(index: int) -> String:
	error = "未找到这场会战"
	if index < 0 or index >= size():
		return ""
	var row: Dictionary = _records[index]
	if expired(row):
		error = EXPIRED
		return ""
	if _rules(Model.new(0), row.roster) != int(row.rules):
		error = "兵种规则已更新，暂时无法分享"
		return ""
	var code := _pack(_payload(row))
	error = "" if code else "回放数据过大，无法分享"
	return code

func _unpack(code: String) -> Dictionary:
	if code.length() > MAX_CODE:
		return {}
	code = code.strip_edges()
	if (not code.begins_with(SHARE_PREFIX) and not code.begins_with(LEGACY_SHARE_PREFIX)) or code.get_slice_count(".") != 3:
		return {}
	var body := code.get_slice(".", 1)
	if body.length() < 12 or body.length() % 4 != 0 or code.get_slice(".", 2) != "%08x" % body.hash():
		return {}
	if not RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$").search(body):
		return {}
	var packed := Marshalls.base64_to_raw(body)
	if packed.is_empty() or Marshalls.raw_to_base64(packed) != body:
		return {}
	var bytes := packed.decompress_dynamic(MAX_DECODED, FileAccess.COMPRESSION_DEFLATE)
	if bytes.is_empty() or bytes.size() > MAX_DECODED:
		return {}
	# Restrict JSON to numbers, booleans and arrays nested at most three deep.
	var depth := 0
	for byte in bytes:
		if byte == 91:
			depth += 1
		elif byte == 93:
			depth -= 1
		elif not ((byte >= 48 and byte <= 57) or byte in [43, 44, 45, 46, 69, 97, 101, 102, 108, 114, 115, 116, 117]):
			return {}
		if depth < 0 or depth > 3:
			return {}
	var json := JSON.new()
	if depth != 0 or json.parse(bytes.get_string_from_ascii()) != OK or not json.data is Array or json.data.size() < SHARE_FIELDS.size() or json.data.size() > SHARE_FIELDS.size() + 2:
		return {}
	var row := {"mode": "分享", "date": Time.get_datetime_string_from_system(false, true).substr(5, 11)}
	for i in SHARE_FIELDS.size():
		row[SHARE_FIELDS[i]] = json.data[i]
	if int(row.points) >= 128:
		row.layout_revision = int(row.points) / 128
		row.points = int(row.points) % 128
	if int(row.points) > 32:
		row.stamina = true
		row.points = int(row.points) - 64
	var extra: Array = json.data.slice(SHARE_FIELDS.size())
	if not extra.is_empty() and extra[0] is Array:
		row.policies = extra[0]
		extra.remove_at(0)
	if not extra.is_empty():
		if extra.size() != 1 or not (extra[0] is int or extra[0] is float):
			return {}
		row.arena_seed = int(extra[0])
	return row

func _compatible(row: Dictionary, game: Model) -> bool:
	if (row.get("stamina", false) and int(row.points) != int(game.cfg.command_points)) or row.life.min() < 1 or row.wins[0] + row.wins[1] >= row.round:
		return false
	game.cfg.command_points = int(row.points)
	game.factions = _ints(row.factions)
	if not Policies.restore(game, row): return false
	var areas := [[], []]
	var total := [0.0, 0.0]
	var last_side := 0
	for i in row.roster.size():
		var c: Array = row.roster[i]
		var side := int(c[0])
		var kind := int(c[2])
		var unit := game.unit(kind)
		if side < last_side or kind not in game.recruits(side) or unit.tier > row.tiers[side] or row.alive[i] > unit.count:
			return false
		last_side = side
		var cell := Vector2i(c[3], c[4])
		var rot := int(c[6]) if c.size() > 6 else 0
		var density := int(c[7]) if c.size() > 7 else 0
		var box := game.recorded_deployment_rect(kind, cell, rot, density)
		if not game.recorded_deployment_valid(kind, cell, rot, density):
			return false
		for other in areas[side]:
			if box.intersects(other):
				return false
		areas[side].append(box)
		total[side] += float(row.alive[i]) / unit.count * unit.cost
	var winner := -1 if absf(total[0] - total[1]) < 0.01 else (0 if total[0] > total[1] else 1)
	if total.min() > 0:
		# A stalemate can end with survivors on both sides. Playback verification
		# checks the recorded outcome against the actual simulation.
		winner = int(row.outcome)
	if row.outcome != winner or row.damage != (0 if winner < 0 else 1):
		return false
	if row.get("stamina", false):
		# Regen depends on order timing, which playback replays exactly.
		for a in row.orders:
			if a[6] < 0 and not Model.BATTLEFIELD.has_point(Vector2(a[3], a[4])):
				return false
		return _rules(game, row.roster) == int(row.rules)
	var points := [game.command_limit(0), game.command_limit(1)]
	points[0] += int(row.get("cp_bonus", 0))
	for a in row.orders:
		points[int(a[1])] -= 1
		if a[6] < 0 and not Model.BATTLEFIELD.has_point(Vector2(a[3], a[4])):
			return false
	return points == _ints(row.cp) and _rules(game, row.roster) == int(row.rules)

func import_code(code: String) -> bool:
	error = "回放码无效或不完整"
	var row := _unpack(code)
	if row.is_empty():
		return false
	var game := Model.new(0)
	if not _valid(row, game):
		return false
	if expired(row):
		error = EXPIRED
		return false
	if not _compatible(row, game):
		error = "阵容或规则不兼容，无法导入"
		return false
	var next := _records.duplicate()
	var payload := _payload(row)
	for i in next.size():
		if _payload(next[i]) == payload:
			row = next.pop_at(i)
			break
	next.push_front(row)
	if next.size() > CAPACITY:
		next.pop_back()
	if not _store.write_data({"format": FORMAT, "records": next}):
		error = "本机存储不可用，未导入回放"
		return false
	_records = next
	page = 0
	open_group = -1
	round_page = 0
	last_index = 0
	_previous = null
	error = ""
	return true

func _pair(value: Variant, low: int, high: int) -> bool:
	return value is Array and value.size() == 2 and Storage.whole(value[0], low, high) and Storage.whole(value[1], low, high)

# Disk reads are untrusted. Reject malformed entries without erasing the
# remaining history or passing unchecked kinds, coordinates or IDs to a model.
func _valid(raw: Variant, game: Model) -> bool:
	if not raw is Dictionary or not raw.get("mode") is String or raw.mode.length() > 16:
		return false
	if raw.has("faction_passives") and not raw.faction_passives is bool: return false
	if not Storage.whole(raw.get("layout_revision", 0), 0, Model.CURRENT_LAYOUT): return false
	game.use_deployment_layout(int(raw.get("layout_revision", 0)))
	if not raw.get("date") is String or raw.date.length() > 24:
		return false
	if not Storage.whole(raw.get("map"), 0, 9999) or not Terrain.is_valid_map_index(int(raw.get("map"))) or not Storage.whole(raw.get("seat"), 0, 1):
		return false
	if Terrain.is_custom_map(int(raw.get("map"))) and raw.has("map_spec") and not Terrain.CustomMaps.is_valid_spec(raw["map_spec"]):
		return false
	if not Storage.whole(raw.get("seed"), 0, 4294967295) or not Storage.whole(raw.get("rules"), 0, 4294967295):
		return false
	if not Storage.whole(raw.get("rounds"), 1, 100) or not Storage.whole(raw.get("round"), 1, int(raw.rounds)):
		return false
	if not Storage.whole(raw.get("max_life"), 1, 50) or int(raw.max_life) not in [5, 10, 20, 50] or not _pair(raw.get("life"), 0, int(raw.max_life)):
		return false
	if not _pair(raw.get("gold"), 0, 1000000000) or not _pair(raw.get("wins"), 0, 100):
		return false
	if not _pair(raw.get("factions"), 0, Pixels.NAMES.size() - 1) or not _pair(raw.get("tiers"), 1, 3):
		return false
	if not Storage.whole(raw.get("points"), 0, 32) or not _pair(raw.get("cp"), 0, int(raw.points)+int(raw.get("cp_bonus", 0))+2):
		return false
	if raw.has("stamina") and not raw.stamina is bool:
		return false
	if raw.has("cp_bonus") and not Storage.whole(raw.cp_bonus, 0, 16):
		return false
	if raw.has("arena_seed") and not Storage.whole(raw.arena_seed, 1, 2147483646):
		return false
	if not Storage.whole(raw.get("tick"), 1, game.LIMIT) or not Storage.whole(raw.get("contact"), -1, int(raw.tick)):
		return false
	if not Storage.whole(raw.get("outcome"), -1, 1) or not Storage.whole(raw.get("damage"), 0, 1000):
		return false
	if not raw.get("roster") is Array or not raw.get("alive") is Array or not raw.get("orders") is Array:
		return false
	if raw.roster.size() > 2 * game.MAX_COMPANIES or raw.alive.size() != raw.roster.size():
		return false
	var ids := {}
	var counts := [0, 0]
	for i in raw.roster.size():
		var c = raw.roster[i]
		if not c is Array or c.size() not in [6, 7, 8] or not Storage.whole(c[0], 0, 1) or not Storage.whole(c[1], 0, 100000):
			return false
		if c.size() >= 7 and not Storage.whole(c[6], 0, 1): return false
		if c.size() == 8 and (game.layout_revision < Model.EXPANDED_LAYOUT or not Storage.whole(c[7], 0, 1)): return false
		if not Storage.whole(c[2], 0, game.cfg.units.size() - 1) or not Storage.whole(c[5], 1, int(raw.round)):
			return false
		if not Storage.whole(c[3], 0, game.COLS - 1) or not Storage.whole(c[4], 0, game.ROWS - 1):
			return false
		if ids.has(int(c[1])) or not Storage.whole(raw.alive[i], 0, 1000):
			return false
		ids[int(c[1])] = int(c[0])
		counts[int(c[0])] += 1
	if counts.min() == 0 or counts.max() > game.MAX_COMPANIES:
		return false
	var limits := [int(raw.points), int(raw.points)]
	if raw.has("policies"):
		var match_copy := Model.new(0)
		match_copy.use_deployment_layout(game.layout_revision)
		match_copy.cfg.command_points = raw.points
		if not Policies.restore(match_copy, raw): return false
		Policies.register_extra_ids(match_copy, ids)
		for side in 2:
			limits[side] = match_copy.command_limit(side)
	limits[0] += int(raw.get("cp_bonus", 0))
	# A stamina pool recharges floor(tick / period) times per side at most.
	var max_orders = limits[0] + limits[1]
	if raw.get("stamina", false):
		max_orders += 2 * (int(raw.tick) / Model.CP_REGEN_TICKS) + 2
	if raw.orders.size() > max_orders or raw.cp[0] > limits[0] or raw.cp[1] > limits[1]:
		return false
	var previous := 0
	for a in raw.orders:
		if not a is Array or (a.size() != 7 and (a.size() != 8 or not a[7] is bool or not a[7])) or not Storage.whole(a[0], previous, int(raw.tick) - 1):
			return false
		if not Storage.whole(a[1], 0, 1) or not Storage.whole(a[2], 0, 100000) or ids.get(int(a[2])) != a[1]:
			return false
		var neutral := Storage.whole(a[6], Wildlife.TARGET_BASE, Wildlife.TARGET_BASE + Wildlife.COUNT - 1) and Wildlife.supports_map(int(raw.map))
		if not a[5] is bool or (not neutral and not Storage.whole(a[6], -1, 100000)):
			return false
		if neutral and (a[5] or a.size() != 7): return false
		if not neutral and a[6] >= 0 and ids.get(int(a[6])) != 1 - a[1]:
			return false
		for axis in [3, 4]:
			if not (a[axis] is int or a[axis] is float) or not is_finite(a[axis]) or absf(a[axis]) > 100000:
				return false
		previous = int(a[0])
	return true

# Ignore unrelated roster edits. A changed participating unit makes this
# replay incompatible; engine changes are also caught by the result check.
func _rules(game: Model, roster: Array) -> int:
	var stats := {}
	for c in roster:
		stats[str(int(c[2]))] = game.unit(int(c[2]))
	return JSON.stringify(stats).hash()

func save_round(game: Model, mode: String, player_seat: int = 0) -> int:
	if game is Playback or game.phase != "result" or not game.sim or player_seat not in [0, 1]:
		return -1
	if _previous and _previous.get_ref() == game.sim:
		return last_index
	var roster := []
	for team in game.armies:
		for c in team:
			var item := [c.side, c.id, c.kind, c.cell.x, c.cell.y, c.round]
			var density := int(c.get("density", 0)) if game.layout_revision >= Model.EXPANDED_LAYOUT else 0
			if int(c.get("rot", 0)) != 0 or density != 0: item.append(int(c.get("rot", 0)))
			if density != 0: item.append(density)
			roster.append(item)
	var row := {
		"mode": mode.left(16), "date": Time.get_datetime_string_from_system(false, true).substr(5, 11),
		"seed": game.sim.seed_value, "arena_seed": game.arena_seed, "map": game.features.map_index if game.features else 0,
		"layout_revision": game.layout_revision,
		"seat": player_seat, "round": game.round_no, "rounds": int(game.cfg.rounds),
		"max_life": int(game.cfg.life), "points": int(game.cfg.command_points), "tiers": game.tiers.duplicate(),
		"stamina": game.stamina_enabled, "cp_bonus": game.extra_cp_limit,
		"wins": game.opening_wins.duplicate(), "life": game.opening_life.duplicate(),
		"gold": game.gold.duplicate(), "factions": game.factions.duplicate(), "roster": roster,
		"orders": game.order_log.duplicate(true), "rules": _rules(game, roster),
		"tick": game.tick, "contact": game.sim.contact, "outcome": game.outcome,
		"cp": game.cp.duplicate(), "damage": game.damage,
		"alive": Policies.regular_alive(game)
	}
	if game.features and Terrain.is_custom_map(int(game.features.map_index)):
		row["map_spec"] = game.features.to_spec()
	if game.policies_enabled:
		row.policies = Policies.snapshot(game)
	if game.faction_passives_enabled:
		row.faction_passives = true
	var match_id: String = str(game.get_meta("lzqj_match_id", ""))
	if match_id == "":
		match_id = "%d-%d" % [Time.get_ticks_usec(), game.get_instance_id()]
		game.set_meta("lzqj_match_id", match_id)
	row["match"] = match_id
	if not _valid(row, game):
		error = "本次会战记录不完整"
		last_index = -1
		return -1
	_previous = weakref(game.sim)
	_records.push_front(row)
	if size() > CAPACITY:
		_records.pop_back()
	page = 0
	open_group = -1
	round_page = 0
	last_index = 0
	error = ""
	_store.write_data({"format": FORMAT, "records": _records})
	return last_index

func jump_tick(index: int) -> int:
	if index < 0 or index >= size():
		return 0
	var row: Dictionary = _records[index]
	var focus := int(row.contact)
	for a in row.orders:
		if a[1] == row.seat:
			focus = int(a[0])
	return maxi(0, focus - Model.HZ * 2)

func _ints(items: Array) -> Array:
	return items.map(func(n): return int(n))

func replay(index: int) -> Playback:
	error = ""
	if index < 0 or index >= size():
		error = "未找到这场会战"
		return null
	var row: Dictionary = _records[index]
	if expired(row):
		error = EXPIRED
		return null
	var game := Playback.new(0)
	game.use_deployment_layout(int(row.get("layout_revision", 0)))
	if _rules(game, row.roster) != int(row.rules):
		error = "兵种规则已更新，暂时无法重放"
		return null
	game.expected = row
	game.inputs = row.orders
	game.versus = true
	game.phase = "deploy"
	game.round_no = int(row.round)
	if row.has("arena_seed"):
		game.set_arena_seed(int(row.arena_seed))
	else:
		game.set_arena_offset(Vector2.ZERO)
	game.cfg.rounds = int(row.rounds)
	game.cfg.life = int(row.max_life)
	game.cfg.command_points = int(row.points)
	game.stamina_enabled = bool(row.get("stamina", false))
	game.extra_cp_limit = int(row.get("cp_bonus", 0))
	for key in ["life", "gold", "tiers", "factions", "wins"]:
		game[key] = _ints(row[key])
	if not Policies.restore(game, row):
		error = "无法还原国策和建筑位置"
		return null
	for c in row.roster:
		var side := int(c[0])
		var kind := int(c[2])
		var cell := Vector2i(c[3], c[4])
		var rot := int(c[6]) if c.size() > 6 else 0
		var density := int(c[7]) if c.size() > 7 else 0
		if kind not in game.recruits(side) or not game.recorded_deployment_valid(kind, cell, rot, density):
			error = "历史阵型与当前版本不兼容"
			return null
		var entry := {"side": side, "id": int(c[1]), "kind": kind, "cell": cell, "round": int(c[5])}
		if rot != 0: entry.rot = rot
		if density != 0: entry.density = density
		game.armies[side].append(entry)
		game.next_id = maxi(game.next_id, int(c[1]) + 1)
	seat = int(row.seat)
	map_index = int(row.map)
	if map_index:
		if row.get("map_spec") is Dictionary and Terrain.CustomMaps.is_valid_spec(row["map_spec"]):
			game.features = Terrain.from_spec(row["map_spec"], map_index)
		else:
			game.features = Terrain.new(map_index)
	if not game.start():
		error = "当前版本无法恢复此阵型"
		return null
	# Earlier releases stopped at 90 seconds, even with survivors on both sides.
	if row.tick == LEGACY_LIMIT:
		game.sim.limit = LEGACY_LIMIT
	game.apply_inputs()
	return game

func verify(game: Model) -> bool:
	if not game is Playback or game.phase != "result":
		return false
	var row: Dictionary = game.expected
	error = "规则已更新，回放结果与原局不一致"
	if game.input_error or game.cursor != row.orders.size() or game.tick != row.tick:
		return false
	if game.outcome != row.outcome or game.damage != row.damage or game.cp != _ints(row.cp):
		return false
	if Policies.regular_alive(game) != _ints(row.alive):
		return false
	error = ""
	return true

func _draw_round_row(g: Node2D, index: int, area: Rect2) -> void:
	var row: Dictionary = _records[index]
	var width: float = area.size.x
	var x: float = area.position.x
	var key := "history_play_%d" % index
	var body := area
	if not expired(row):
		body.size.x -= 74
		g.buttons[key] = body
		_a_button(g, "history_share_%d" % index, Rect2(area.end.x - 70, area.position.y + 4, 70, 47), "分享", false, true, 15)
	var pressed_row: bool = g.pressed_key == key
	AT.chamfer(g, body, 6.0, Color(8/255.0, 24/255.0, 38/255.0, 0.92) if pressed_row else Color(5/255.0, 15/255.0, 25/255.0, 0.80), AT.CARD_BORDER if pressed_row else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	var is_draw: bool = row.outcome == -1
	var is_win: bool = row.outcome == row.seat
	var accent: Color = g.DIM if is_draw else (UI.AQUA if is_win else g.RED)
	var label := "平" if is_draw else ("胜" if is_win else "负")
	g.draw_rect(Rect2(x + 3, area.position.y + 5, 3, 45), accent)
	g._text(x + 10, area.position.y + 34, 39, label, 21, accent)
	var first: String = Pixels.NAMES[int(row.factions[int(row.seat)])]
	var second: String = Pixels.NAMES[int(row.factions[1 - int(row.seat)])]
	g.room.standard(g, Pixels.NAMES.find(first), Vector2(x + 73, area.position.y + 5), 36)
	var middle := width - 399
	g._text(x + 99, area.position.y + 23, middle, first + "  对  " + second, 16)
	g._text(x + 99, area.position.y + 43, middle, "%s  ·  %s  ·  第 %d 回合" % [row.mode, Terrain.map_title(int(row.map)), row.round], 13, g.DIM)
	g.room.standard(g, Pixels.NAMES.find(second), Vector2(area.end.x - 274, area.position.y + 5), 36, first == second)
	g._text(area.end.x - 246, area.position.y + 23, 113, row.date, 13, g.DIM)
	g._text(area.end.x - 246, area.position.y + 43, 113, "%.1f 秒" % (float(row.tick) / Model.HZ), 14)
	if expired(row):
		g._text(area.end.x - 130, area.position.y + 33, 124, EXPIRED, 14, g.DIM)
		return
	UI.icon(g, "play", Vector2(area.end.x - 124, area.position.y + 27), g.GOLD, 1.5)
	g._text(area.end.x - 116, area.position.y + 33, 40, "回放", 14, g.GOLD)

func _draw_group_row(g: Node2D, indices: Array, group_index: int, area: Rect2) -> void:
	var latest: Dictionary = _records[indices[0]]
	var width: float = area.size.x
	var x: float = area.position.x
	var key := "history_group_%d" % group_index
	g.buttons[key] = area
	var pressed_row: bool = g.pressed_key == key
	AT.chamfer(g, g.buttons[key], 6.0, Color(8/255.0, 24/255.0, 38/255.0, 0.92) if pressed_row else Color(5/255.0, 15/255.0, 25/255.0, 0.80), AT.CARD_BORDER if pressed_row else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	var is_draw: bool = latest.outcome == -1
	var is_win: bool = latest.outcome == latest.seat
	var accent: Color = g.DIM if is_draw else (UI.AQUA if is_win else g.RED)
	var label := "平" if is_draw else ("胜" if is_win else "负")
	g.draw_rect(Rect2(x + 3, area.position.y + 5, 3, 45), accent)
	g._text(x + 10, area.position.y + 34, 39, label, 21, accent)
	var first: String = Pixels.NAMES[int(latest.factions[int(latest.seat)])]
	var second: String = Pixels.NAMES[int(latest.factions[1 - int(latest.seat)])]
	g.room.standard(g, Pixels.NAMES.find(first), Vector2(x + 73, area.position.y + 5), 36)
	var middle := width - 399
	g._text(x + 99, area.position.y + 23, middle, first + "  对  " + second, 16)
	g._text(x + 99, area.position.y + 43, middle, "%s  ·  %s  ·  最新第 %d 回合" % [latest.mode, Terrain.map_title(int(latest.map)), int(latest.round)], 13, g.DIM)
	g.room.standard(g, Pixels.NAMES.find(second), Vector2(area.end.x - 274, area.position.y + 5), 36, first == second)
	g._text(area.end.x - 246, area.position.y + 23, 113, latest.date, 13, g.DIM)
	g._text(area.end.x - 246, area.position.y + 43, 113, "共 %d 回合" % indices.size(), 14, g.GOLD)
	g._text(area.end.x - 120, area.position.y + 33, 112, EXPIRED if expired(latest) else "选回合", 15, g.DIM if expired(latest) else g.GOLD)

func draw(g: Node2D) -> void:
	var width := UI.content_bounds(g.w).size.x
	var x: float = (g.w - width) / 2.0
	var y: float = (g.h - 350.0) / 2.0
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.vgrad(g, Rect2(0, 0, g.w, 60), Color(4/255.0, 12/255.0, 20/255.0, 0.62), Color(4/255.0, 12/255.0, 20/255.0, 0.0))
	var list := groups()
	if open_group >= list.size():
		close_group()
	_a_button(g, "history_back", Rect2(x, y, 100, 44), "返回")
	_a_button(g, "history_import", Rect2(x + 108, y, 124, 44), "粘贴回放码", false, true, 15)
	var title_x := x + 244.0
	var title_w := width - 244.0
	g._text(title_x, y + 29, title_w, "本局回放" if open_group >= 0 else "历史回放", 22, g.GOLD)
	AT.ornament(g, title_x + title_w * 0.5, y + 41, minf(130.0, title_w), Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	if _records.is_empty():
		UI.icon(g, "play", Vector2(g.w / 2.0, y + 140), g.GOLD, 3)
		g._text(x, y + 195, width, "还没有会战记录", 19)
		g._text(x, y + 229, width, "完成首回合后，可在这里回看双方的布阵与指挥。", 15, g.DIM)
		if error or not _store.ok:
			g._text(x, y + 268, width, error if error else "读取本地记录失败", 14, g.RED)
		return
	var text := ""
	if open_group >= 0:
		var indices: Array = list[open_group]
		round_page = clampi(round_page, 0, maxi(0, (indices.size() - 1) / PAGE_SIZE))
		for slot in PAGE_SIZE:
			var pos := round_page * PAGE_SIZE + slot
			if pos >= indices.size():
				break
			_draw_round_row(g, indices[pos], Rect2(x, y + 52 + slot * 59, width, 55))
		var round_pages := ceili(float(indices.size()) / PAGE_SIZE)
		_a_button(g, "history_prev", Rect2(x, y + 300, 100, 47), "上一页", false, round_page > 0, 15, false, true)
		_a_button(g, "history_next", Rect2(x + width - 100, y + 300, 100, 47), "下一页", false, round_page + 1 < round_pages, 15, false, true)
		var head: Dictionary = _records[indices[0]]
		var a: String = Pixels.NAMES[int(head.factions[int(head.seat)])]
		var b: String = Pixels.NAMES[int(head.factions[1 - int(head.seat)])]
		text = "%s 对 %s · 已录 %d 回合  ·  第 %d / %d 页" % [a, b, indices.size(), round_page + 1, round_pages]
	else:
		page = clampi(page, 0, maxi(0, (list.size() - 1) / PAGE_SIZE))
		for slot in PAGE_SIZE:
			var group_index := page * PAGE_SIZE + slot
			if group_index >= list.size():
				break
			var indices: Array = list[group_index]
			var area := Rect2(x, y + 52 + slot * 59, width, 55)
			if indices.size() == 1:
				_draw_round_row(g, indices[0], area)
			else:
				_draw_group_row(g, indices, group_index, area)
		var pages := ceili(float(list.size()) / PAGE_SIZE)
		_a_button(g, "history_prev", Rect2(x, y + 300, 100, 47), "上一页", false, page > 0, 15, false, true)
		_a_button(g, "history_next", Rect2(x + width - 100, y + 300, 100, 47), "下一页", false, page + 1 < pages, 15, false, true)
		text = "本机共 %d 局 · 保存 %d / %d 回合  ·  第 %d / %d 页" % [list.size(), size(), CAPACITY, page + 1, pages]
	if transfer_status: text = transfer_status
	if not _store.ok:
		text = "本地存储不可用，新增记录暂存于本次游戏"
	if error != "":
		text = error
	g._text(x + 110, y + 329, width - 220, text, 14, g.DIM if _store.ok and error == "" else g.RED)
