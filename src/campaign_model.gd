extends RefCounted

const Battle = preload("res://src/campaign_combat.gd")
const UnitBehavior = preload("res://src/unit_behavior.gd")
const Features = preload("res://src/field_features.gd")
const BotBrain = preload("res://src/bot_brain.gd")
const BattleRules = preload("res://src/campaign_battle_rules.gd")
const Economy = preload("res://src/policy_economy.gd")
const PolicyCombatRules = preload("res://src/policy_combat.gd")
const MAX_COMPANIES = 20
const TIER_NAMES = ["", "先锋", "主力", "精锐"]
# Extend the rear and both flanks without moving the front line or opening formations.
const ORIGINAL_REAR_COLS = 8
const ORIGINAL_ROW_MARGIN = 8
const BASE_ROWS = 16
const ORIGINAL_GRID = Vector2i(16 + ORIGINAL_REAR_COLS, BASE_ROWS + ORIGINAL_ROW_MARGIN * 2)
# Soldier coordinates remain at 16 world units even when formations spread out.
const PITCH = Vector2(16, 16)
const DEPLOYMENT_TILE = Vector2i(4, 4)
const EXTRA_DEPLOYMENT_CELLS = 3 * DEPLOYMENT_TILE.x
const EXPANDED_GRID = ORIGINAL_GRID + Vector2i(EXTRA_DEPLOYMENT_CELLS, EXTRA_DEPLOYMENT_CELLS * 2)
const EXPANDED_LAYOUT = 1
const CURRENT_LAYOUT = 2
const FORMATION_SPACING_SCALE = 1.25
const HZ = 15
const CP_REGEN_TICKS = 5 * HZ
# Sanity bound for imported records and automated runs, never a live battle deadline.
const LIMIT = 60 * 60 * HZ
const BOARD = Rect2(0, 0, 1200, 620)
const ORIGINAL_SIDE_INSET = 136.0
const DEPLOY_VIEW_MARGIN = 20.0
const DEPLOY_BOUNDS = Rect2(ORIGINAL_SIDE_INSET-DEPLOY_VIEW_MARGIN,(BOARD.size.y-ORIGINAL_GRID.y*PITCH.y)/2-DEPLOY_VIEW_MARGIN,BOARD.size.x-2*(ORIGINAL_SIDE_INSET-DEPLOY_VIEW_MARGIN),ORIGINAL_GRID.y*PITCH.y+2*DEPLOY_VIEW_MARGIN)
const BATTLEFIELD = Rect2(-BOARD.size * 1.5, BOARD.size * 4)
const ARENA_SHIFT_LIMIT := Vector2(680.0, 300.0)
const ARENA_MIN_SHIFT := 280.0
const ARENA_WALL_CLEARANCE := 32.0
const ARENA_BOUNDARY_MARGIN := 560.0
const ARENA_MAX_FOREST := 0.30
const ARENA_MIN_BUILDINGS := 1
const ARENA_MAX_BUILDINGS := 2
var board := BOARD
var deploy_bounds := DEPLOY_BOUNDS
var GRID := ORIGINAL_GRID
var COLS := ORIGINAL_GRID.x
var ROWS := ORIGINAL_GRID.y
var REAR_COLS := ORIGINAL_REAR_COLS
var DEPLOY_ROW_MARGIN := ORIGINAL_ROW_MARGIN
var DEPLOY_SIDE_INSET := ORIGINAL_SIDE_INSET
var layout_revision := 0
var arena_offset := Vector2.ZERO
var arena_seed := 1
var _arena_manual := false
var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
var factions = [0,0]
var rng = RandomNumberGenerator.new()
var round_no = 1
var gold = [0, 0]
var life = [0, 0]
var wins = [0, 0]
# Command stamina in whole points; cp_regen holds elapsed ticks toward the next point.
var cp = [0, 0]
var cp_regen = [0, 0]
# Legacy recordings set false to replay fixed per-round budgets without regen.
var stamina_enabled := true
# Extra max stamina for side 0 from campaign strategies.
var extra_cp_limit := 0
var armies = [[], []]
var previous_player: Array = []
var next_id = 0
# Local grid anchors are deliberately excluded from the serialized roster.
var formation_anchors := {}
var phase = "opening"
var tiers = [1, 1]
var ai_difficulty := BotBrain.DEFAULT_LEVEL
var bot_tech_round: int
var bot_saving = false
var fighters: Array = []
var events: Array = []
# Successful orders from both armies in simulation-tick order, including AI.
# Undoing a paused order also removes the corresponding final entry.
var order_log: Array = []
var opening_life: Array = []
var opening_wins: Array = []
var sim
var wildlife = preload("res://src/battle_wildlife.gd").new()
var features = null:
	set(value):
		features = value
		if features != null:
			features.origin_offset = Vector2.ZERO
		if not _arena_manual:
			_roll_arena(int(features.map_index) if features != null else 0)
var versus = false
# The arena enables both systems. Realm enables only faction passives.
var policies_enabled := false
var faction_passives_enabled := false
var policy := [-1, -1]
var sites := [[], []]
var tick = 0
var outcome = -1
# Only the scripted first lesson starts at asymmetric 1 vs 3 life.
var tutorial_tier_settlement := false
var damage = 0
# Winning companies still alive at settlement, keyed by unit tier (1–3).
var survivors_by_tier: Dictionary[int, int] = {}
var match_over = false
var match_winner = -1
var supports_rotation := true
# Live modes use the merged square grid. Raw soldier coordinates remain
# available to deterministic replay reconstruction and standalone fixtures.
var merged_deployment := false
var footprints: Array[Vector2i] = []

func _init(seed_value: int = -1, live_deployment: bool = false):
	UnitBehavior.expand(cfg)
	if seed_value < 0: rng.randomize()
	else: rng.seed = seed_value
	set_arena_seed(posmod(int(rng.seed), 2147483646) + 1)
	bot_tech_round = rng.randi_range(1, 2)
	gold = [int(cfg.initial_gold), int(cfg.initial_gold)]
	life = [int(cfg.life), int(cfg.life)]
	# JSON numbers are floats. Keep roster membership checks and card keys integral.
	for faction in cfg.factions:
		faction.recruits = faction.recruits.map(func(k): return int(k))
	# Base movement uses quarter-grid increments while preserving pursuit roles.
	for u in cfg.units:
		u.speed = UnitBehavior.base_speed(cfg, u)
		footprints.append(Vector2i(maxi(1, int(ceilf(float(u.count) / float(u.files)))), int(u.files)))
	if live_deployment:
		use_deployment_layout(CURRENT_LAYOUT)

func use_deployment_layout(revision: int) -> void:
	layout_revision = revision
	merged_deployment = revision >= EXPANDED_LAYOUT
	var extra := EXTRA_DEPLOYMENT_CELLS if merged_deployment else 0
	GRID = ORIGINAL_GRID + Vector2i(extra, extra * 2)
	COLS = GRID.x
	ROWS = GRID.y
	REAR_COLS = ORIGINAL_REAR_COLS + extra
	DEPLOY_ROW_MARGIN = ORIGINAL_ROW_MARGIN + extra
	DEPLOY_SIDE_INSET = ORIGINAL_SIDE_INSET - extra * PITCH.x
	if _arena_manual:
		_apply_arena_offset(arena_offset)
	else:
		_roll_arena(int(features.map_index) if features != null else 0)

func legacy_cell_offset(side: int) -> Vector2i:
	var extra := EXTRA_DEPLOYMENT_CELLS if layout_revision >= EXPANDED_LAYOUT else 0
	return Vector2i(extra if side == 0 else 0, extra)

func unit(kind: int) -> Dictionary:
	return cfg.units[kind]

func organization(side: int, kind: int) -> int:
	return organization_for_faction(factions[side], kind)

func organization_for_faction(nation: int, kind: int) -> int:
	var u = unit(kind)
	if u.has("organization"):
		return clampi(int(u.organization), 0, 100)
	var value := int(cfg.factions[nation].get("organization", 65))
	if u.get("brace", false):
		value = maxi(value, 88)
	return value

func effective_reach(side: int, kind: int) -> float:
	var u = unit(kind)
	if passives_active() and faction_id(side) == "victoria" and UnitBehavior.behavior(cfg, u) == "archer":
		return u.reach * 1.05
	return u.reach

func recruits(side: int) -> Array:
	return cfg.factions[factions[side]].recruits

func openings(side: int) -> Array:
	return cfg.factions[factions[side]].openings

func faction_id(side: int) -> String:
	return cfg.factions[factions[side]].id

func passives_active() -> bool:
	return faction_passives_enabled or policies_enabled

func enable_policies() -> void:
	if policies_enabled:
		return
	policies_enabled = true
	if round_no == 1:
		for side in 2:
			if faction_id(side) == "pharaoh":
				gold[side] += 15

func policy_round() -> int:
	return 3 if Economy.quick(self) else 5

func policy_due(side: int) -> bool:
	return policies_enabled and side in [0, 1] and phase == "deploy" and round_no >= policy_round() and policy[side] == -1

func choose_policy(side: int, slot: int) -> bool:
	if not policy_due(side) or slot < Economy.WONDER or slot > Economy.TACTICS:
		return false
	policy[side] = slot
	gold[side] += Economy.policy_income(self, side, round_no)
	if not versus:
		auto_militia(side)
	return true

func price(side: int, kind: int) -> int:
	return Economy.price(self, side, kind) if passives_active() else int(unit(kind).cost)

func command_limit(side: int) -> int:
	var base := int(cfg.command_points)
	if base <= 0: return 0
	if side == 0: base += extra_cp_limit
	if policies_enabled and policy[side] == Economy.TACTICS and faction_id(side) == "zhendan":
		return base + 2
	return base

func site_limit(side: int) -> int:
	if not policies_enabled or side not in [0, 1] or policy[side] != Economy.WONDER:
		return 0
	var spec: Array = Economy.SITES.get(faction_id(side), [])
	return 0 if spec.is_empty() else spec[0]

func site_size(side: int) -> Vector2i:
	if site_limit(side) == 0:
		return Vector2i.ZERO
	return Economy.SITES[faction_id(side)][1]

func can_place_site(side: int, cell: Vector2i) -> bool:
	if phase != "deploy" or side not in [0, 1] or sites[side].size() >= site_limit(side):
		return false
	return Economy.valid_site(self, side, cell, sites[side].size())

func place_site(side: int, cell: Vector2i) -> bool:
	if not can_place_site(side, cell):
		return false
	sites[side].append(cell)
	return true

func remove_site(side: int, index: int) -> bool:
	if phase != "deploy" or site_limit(side) == 0 or index < 0 or index >= sites[side].size():
		return false
	sites[side].remove_at(index)
	return true

func placement_complete(side: int) -> bool:
	if side not in [0, 1] or policy_due(side) or sites[side].size() != site_limit(side):
		return false
	for i in sites[side].size():
		if not Economy.valid_site(self, side, sites[side][i], i):
			return false
	return true

func auto_sites(side: int) -> bool:
	if phase != "deploy" or site_limit(side) == 0:
		return false
	return Economy.auto_sites(self, side)

func auto_militia(side: int) -> bool:
	if not policies_enabled or phase != "deploy" or side not in [0, 1]:
		return false
	return Economy.auto_militia(self, side)

func footprint_of(kind: int, rot: int = 0, density: int = 0) -> Vector2i:
	var size := footprints[kind]
	if density == 1:
		size = (size - Vector2i.ONE) * 2 + Vector2i.ONE
	return Vector2i(size.y, size.x) if posmod(rot, 2) == 1 else size

func company_size(company: Dictionary) -> Vector2i:
	return footprint_of(int(company.kind), int(company.get("rot", 0)), int(company.get("density", 0)))

func deployment_tile() -> Vector2i:
	return DEPLOYMENT_TILE if merged_deployment else Vector2i.ONE

func deployment_grid() -> Vector2i:
	return GRID / deployment_tile()

func deployment_tiles(kind: int, rot: int = 0, density: int = 0) -> Vector2i:
	var size := footprint_of(kind, rot, density)
	var tile := deployment_tile()
	return Vector2i((Vector2(size) / Vector2(tile)).ceil())

func deployment_cells(kind: int, rot: int = 0, density: int = 0) -> Array[Vector2i]:
	var tile := deployment_tile()
	var span := deployment_tiles(kind, rot, density) * tile
	var padding := (span - footprint_of(kind, rot, density)) / 2
	var cells: Array[Vector2i] = []
	for x in range(0, GRID.x - span.x + 1, tile.x):
		for y in range(0, GRID.y - span.y + 1, tile.y):
			cells.append(Vector2i(x, y) + padding)
	return cells

func nearest_deployment_cell(side: int, kind: int, preferred: Vector2i, rot: int = 0, density: int = 0, gap: int = 0) -> Vector2i:
	var chosen := Vector2i(-1, -1)
	var best := INF
	var best_has_gap := false
	var span := deployment_tiles(kind, rot, density) * deployment_tile()
	var padding := (span - footprint_of(kind, rot, density)) / 2
	# Resolve equally close candidates in mirrored order for the guest.
	for slot in deployment_cells(kind, rot, density):
		var candidate := slot
		if side == 1: candidate.x = GRID.x - span.x - slot.x + 2 * padding.x
		if placement_error(side, kind, candidate, -1, rot, density) != "": continue
		var area := deployment_rect(kind, candidate, rot, density)
		var has_gap: bool = not armies[side].any(func(c): return company_rect(c).grow(gap).intersects(area))
		var distance := Vector2(candidate - preferred).length_squared()
		if (has_gap and not best_has_gap) or (has_gap == best_has_gap and distance < best):
			best = distance
			best_has_gap = has_gap
			chosen = candidate
	return chosen

func deployment_rect(kind: int, cell: Vector2i, rot: int = 0, density: int = 0) -> Rect2i:
	var size := footprint_of(kind, rot, density)
	var tile := deployment_tile()
	# Existing saved formations keep their soldier coordinates and reserve every square they touch.
	var start := Vector2i((Vector2(cell) / Vector2(tile)).floor()) * tile
	var end := Vector2i((Vector2(cell + size) / Vector2(tile)).ceil()) * tile
	return Rect2i(start, end - start)

func company_rect(company: Dictionary) -> Rect2i:
	return deployment_rect(company.kind, company.cell, int(company.get("rot", 0)), int(company.get("density", 0)))

func recorded_deployment_rect(kind: int, cell: Vector2i, rot: int = 0, density: int = 0) -> Rect2i:
	return deployment_rect(kind, cell, rot, density) if layout_revision >= EXPANDED_LAYOUT else Rect2i(cell, footprint_of(kind, rot, density))

func recorded_deployment_valid(kind: int, cell: Vector2i, rot: int = 0, density: int = 0) -> bool:
	if layout_revision >= EXPANDED_LAYOUT and align_deployment_cell(kind, Vector2(cell), rot, density) != cell: return false
	return Rect2i(Vector2i.ZERO, GRID).encloses(recorded_deployment_rect(kind, cell, rot, density))

# Local +X faces the enemy. Both deployment and combat rotate these same slots.
func _formation_slot(style: String, index: int, files: int, slot: Vector2) -> Vector2:
	var edge := absf(slot.y) / maxf(1.0, (files - 1) * 0.5)
	match style:
		"diamond":
			return [Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2.LEFT][index] * 0.88
		"close":
			slot *= 0.86
		"stagger":
			slot.y += 0.18 if slot.x > 0.0 else -0.18
		"point":
			slot.x -= edge * 0.48
		"arc":
			slot.x += edge * 0.42
		"wave":
			slot.x += 0.21 if (index % files) % 2 == 0 else -0.21
		"scatter":
			slot.x += (posmod(index * 7, 11) - 5) * 0.055
		"line":
			slot.y *= 1.24
	return slot

func formation_offsets(kind: int, rot: int = 0, density: int = 0, side: int = 0) -> PackedVector2Array:
	var u = unit(kind)
	var files = int(u.files)
	var rows = ceili(float(u.count) / files)
	var spacing := float(u.spacing) * (2.0 if density == 1 else 1.0)
	if layout_revision >= EXPANDED_LAYOUT:
		# Revision one retains its exact spacing for saved battles and replays.
		spacing *= FORMATION_SPACING_SCALE
	if layout_revision == CURRENT_LAYOUT and int(u.count) <= 10:
		# Normal infantry has five files; give it extra space inside the two squares.
		spacing = float(u.spacing) * (2.75 if density == 1 else (1.5 if int(u.count) == 10 else 1.375))
	var base_organization := organization(side, kind)
	var jitter_scale := 4.0 * (1.0 - base_organization / 100.0) if base_organization < 60 else 0.0
	var style: String = u.get("formation", "")
	var shaped := layout_revision == CURRENT_LAYOUT and not tutorial_tier_settlement
	var raw := PackedVector2Array()
	var mean := Vector2.ZERO
	for i in int(u.count):
		var p := Vector2((rows - 1) * 0.5 - floori(float(i) / files), i % files - (files - 1) * 0.5)
		if shaped:
			p = _formation_slot(style, i, files, p)
		p *= spacing
		if jitter_scale > 0.0:
			var jx := posmod((i + 1) * 37 + (kind + 1) * 17 + (side + 1) * 11, 31) / 15.0 - 1.0
			var jy := posmod((i + 1) * 19 + (kind + 1) * 29 + (side + 1) * 23, 31) / 15.0 - 1.0
			p += Vector2(jx, jy) * jitter_scale
		raw.append(p)
		mean += p
	mean /= maxf(float(raw.size()), 1.0)
	# Fit each axis separately so the front rank keeps its depth on narrow tiles.
	var scale := Vector2.ONE
	if shaped:
		var extent := Vector2.ZERO
		for point in raw:
			extent = extent.max((point - mean).abs())
		var room := Vector2(deployment_tiles(kind, 0, density) * deployment_tile()) * PITCH * 0.5 - Vector2.ONE * 5.0
		scale = (room / extent.max(Vector2.ONE)).min(Vector2.ONE)
	var offsets := PackedVector2Array()
	for p in raw:
		var centered := (p - mean) * scale
		offsets.append(Vector2(-centered.y, centered.x) if posmod(rot, 2) == 1 else centered)
	return offsets

func set_arena_seed(value: int) -> void:
	arena_seed = clampi(value, 1, 2147483646)
	_arena_manual = false
	_roll_arena(int(features.map_index) if features != null else 0)

# Tutorial drills and legacy replays pin the original central board.
func set_arena_offset(value: Vector2) -> void:
	_arena_manual = true
	_apply_arena_offset(value)

func _apply_arena_offset(value: Vector2) -> void:
	arena_offset = value
	board = Rect2(BOARD.position + value, BOARD.size)
	var extra := Vector2(EXTRA_DEPLOYMENT_CELLS, EXTRA_DEPLOYMENT_CELLS) * PITCH if layout_revision >= EXPANDED_LAYOUT else Vector2.ZERO
	deploy_bounds = Rect2(DEPLOY_BOUNDS.position + value - extra, DEPLOY_BOUNDS.size + extra * 2)
	if features != null:
		features.origin_offset = Vector2.ZERO

func _zone_at(board_position: Vector2, side: int, original: bool = false) -> Rect2:
	var size = Vector2(ORIGINAL_GRID if original else GRID) * PITCH
	var inset := ORIGINAL_SIDE_INSET if original else DEPLOY_SIDE_INSET
	var margin = (BOARD.size.y - size.y) / 2 + board_position.y
	var left = board_position.x + inset if side == 0 else board_position.x + BOARD.size.x - inset - size.x
	return Rect2(Vector2(left, margin), size)

func _arena_layout_valid(offset: Vector2, walls: Array, woods: Array = []) -> bool:
	if offset.length() < ARENA_MIN_SHIFT:
		return false
	var arena := Rect2(BOARD.position + offset, BOARD.size)
	if not BATTLEFIELD.grow(-ARENA_BOUNDARY_MARGIN).encloses(arena):
		return false
	var home := _zone_at(BOARD.position + offset, 0, true)
	var away := _zone_at(BOARD.position + offset, 1, true)
	var buildings := 0
	for wall: Rect2 in walls:
		if home.intersects(wall.grow(ARENA_WALL_CLEARANCE)) or away.intersects(wall.grow(ARENA_WALL_CLEARANCE)):
			return false
		if arena.intersects(wall):
			buildings += 1
	if not woods.is_empty() and buildings not in range(ARENA_MIN_BUILDINGS, ARENA_MAX_BUILDINGS + 1):
		return false
	if not woods.is_empty():
		for side in 2:
			var covered := 0
			var zone := _zone_at(BOARD.position + offset, side, true)
			for x in ORIGINAL_GRID.x:
				for y in ORIGINAL_GRID.y:
					var point: Vector2 = zone.position + (Vector2(x, y) + Vector2.ONE * 0.5) * PITCH
					if _point_in_woods(woods, point):
						covered += 1
						if covered > int(ORIGINAL_GRID.x * ORIGINAL_GRID.y * ARENA_MAX_FOREST):
							return false
	return true

static func _point_in_woods(woods: Array, point: Vector2) -> bool:
	for rect: Rect2 in woods:
		if rect.has_point(point) and ((point - rect.get_center()) / rect.size).length_squared() <= 0.25:
			return true
	return false

func arena_terrain_stats() -> Dictionary:
	if features == null:
		return {"buildings":0,"cover":[0.0,0.0]}
	var buildings := 0
	for wall: Rect2 in features.WALLS:
		if board.intersects(wall):
			buildings += 1
	var cover := [0.0, 0.0]
	for side in 2:
		var covered := 0
		for x in COLS:
			for y in ROWS:
				var point: Vector2 = zone(side).position + (Vector2(x, y) + Vector2.ONE * 0.5) * PITCH
				if features.forest(point):
					covered += 1
		cover[side] = float(covered) / (COLS * ROWS)
	return {"buildings":buildings,"cover":cover}

func _roll_arena(map_index: int) -> void:
	var walls: Array = []
	var woods: Array = []
	if features != null and int(features.map_index) == map_index:
		walls = features.WALLS
		woods = features.WOODS
	elif map_index > 0:
		var terrain = preload("res://src/field_features.gd").new(map_index)
		walls = terrain.WALLS
		woods = terrain.WOODS
	if Features.is_fixed_arena(map_index):
		_apply_arena_offset(Vector2.ZERO)
		return
	var picker := RandomNumberGenerator.new()
	picker.seed = arena_seed + map_index * 1000003
	for attempt in 64:
		var candidate := Vector2(picker.randf_range(-ARENA_SHIFT_LIMIT.x, ARENA_SHIFT_LIMIT.x),
			picker.randf_range(-ARENA_SHIFT_LIMIT.y, ARENA_SHIFT_LIMIT.y))
		if _arena_layout_valid(candidate, walls, woods):
			_apply_arena_offset(candidate)
			return
	for x in range(-int(ARENA_SHIFT_LIMIT.x), int(ARENA_SHIFT_LIMIT.x) + 1, 85):
		for y in range(-int(ARENA_SHIFT_LIMIT.y), int(ARENA_SHIFT_LIMIT.y) + 1, 60):
			var candidate := Vector2(x, y)
			if _arena_layout_valid(candidate, walls, woods):
				_apply_arena_offset(candidate)
				return
	_apply_arena_offset(Vector2.ZERO)

func zone(side: int) -> Rect2:
	return _zone_at(board.position, side)

func deployment_area_clear(side: int, area: Rect2i) -> bool:
	if layout_revision < EXPANDED_LAYOUT or features == null: return true
	var world := Rect2(zone(side).position + Vector2(area.position) * PITCH, Vector2(area.size) * PITCH)
	return not features.WALLS.any(func(wall: Rect2): return world.intersects(wall))

func center(side: int, kind: int, cell: Vector2i, rot: int = 0, density: int = 0) -> Vector2:
	if layout_revision >= EXPANDED_LAYOUT:
		var area := deployment_rect(kind, cell, rot, density)
		return zone(side).position + (Vector2(area.position) + Vector2(area.size) * 0.5) * PITCH
	return zone(side).position + (Vector2(cell) + Vector2(footprint_of(kind, rot, density)) / 2) * PITCH

func align_deployment_cell(kind: int, cell: Vector2, rot: int = 0, density: int = 0) -> Vector2i:
	var size := footprint_of(kind, rot, density)
	var tile := deployment_tile()
	var span := deployment_tiles(kind, rot, density) * tile
	var padding := (span - size) / 2
	var anchor := Vector2i(((cell - Vector2(padding)) / Vector2(tile)).round())
	return anchor.clamp(Vector2i.ZERO, (GRID - span) / tile) * tile + padding

func snap_cell(side: int, kind: int, pos: Vector2, rot: int = 0, density: int = 0) -> Vector2i:
	var grid_pos := (pos - zone(side).position) / PITCH
	if layout_revision >= EXPANDED_LAYOUT:
		var span := deployment_tiles(kind, rot, density) * deployment_tile()
		var padding := (span - footprint_of(kind, rot, density)) / 2
		return align_deployment_cell(kind, grid_pos - Vector2(span) / 2 + Vector2(padding), rot, density)
	return align_deployment_cell(kind, grid_pos - Vector2(footprint_of(kind, rot, density)) / 2, rot, density)

func company_at(side: int, pos: Vector2) -> int:
	var cell = Vector2i(((pos - zone(side).position) / PITCH).floor())
	for company in armies[side]:
		if company_rect(company).has_point(cell):
			return company.id
	return -1

func find_company(side: int, id: int) -> Dictionary:
	for company in armies[side]:
		if company.id == id:
			return company
	return {}

func opening_cost(index: int, side: int = 0) -> int:
	var cost = 0
	for entry in openings(side)[index].units: cost += int(unit(entry[0]).cost)
	return cost

# AI enables faction bonuses only after leaving the room. Quote without
# changing the draft or consuming a once-per-round discount.
func ai_opening_cost(index: int, side: int = 0) -> int:
	var total := 0
	var used_discount := false
	for entry in openings(side)[index].units:
		var kind := int(entry[0])
		var eligible := Economy.first_discount(self, side, kind) > 0
		total += int(unit(kind).cost) if eligible and used_discount else Economy.price(self, side, kind)
		used_discount = used_discount or eligible
	return total

func _deploy_opening(side: int, index: int) -> bool:
	var budget = gold[side]
	var first_id = next_id
	if not armies[side].is_empty(): return false
	for entry in openings(side)[index].units:
		var kind = int(entry[0])
		var cell := Vector2i(entry[1], entry[2]) + Vector2i(REAR_COLS,DEPLOY_ROW_MARGIN)
		if side == 1: cell.x = COLS - footprints[kind].x - cell.x
		# A preset can showcase one signature unit before normal mobilization.
		var tier: int = tiers[side]
		tiers[side] = maxi(tier, int(unit(kind).tier))
		if merged_deployment:
			cell = nearest_deployment_cell(side, kind, cell, 0, 0, deployment_tile().x)
		var error := buy(side,kind,cell)
		tiers[side] = tier
		if error != "":
			gold[side] = budget
			next_id = first_id
			armies[side].clear()
			return false
	return true

func choose_opening(index: int, side: int = 0) -> bool:
	if phase != "opening" or index < 0 or index >= openings(side).size(): return false
	phase = "deploy"
	if _deploy_opening(side,index): return true
	phase = "opening"
	return false

func upgrade_cost(side: int) -> int:
	var index = tiers[side] - 1
	if index >= cfg.upgrade_costs.size():
		return 0
	var cost := int(cfg.upgrade_costs[index])
	return maxi(1, cost - 30) if passives_active() and faction_id(side) == "rhine" else cost

func can_upgrade(side: int) -> bool:
	var cost = upgrade_cost(side)
	if phase != "deploy" or policy_due(side) or cost == 0 or gold[side] < cost: return false
	# Never spend the last recruit's budget while the field is empty.
	if not armies[side].is_empty(): return true
	return recruits(side).any(func(k): return unit(k).tier <= tiers[side]+1 and price(side, k) <= gold[side]-cost)

func upgrade(side: int) -> bool:
	if not can_upgrade(side): return false
	var cost = upgrade_cost(side)
	gold[side] -= cost
	tiers[side] += 1
	return true

func unlocked(side: int, kind: int) -> bool:
	return kind in recruits(side) and unit(kind).tier <= tiers[side]

func mobilization_requirement(kind: int) -> String:
	return "需动员" + TIER_NAMES[int(unit(kind).tier)]

func company_limit(_side: int) -> int:
	return MAX_COMPANIES

func placement_error(side: int, kind: int, cell: Vector2i, moving_id: int = -1, rot: int = 0, density: int = 0) -> String:
	if phase != "deploy": return "只能在军备阶段招募"
	if policy_due(side): return "请先选择国策"
	if kind not in recruits(side): return "请选择本阵营兵种"
	var area := deployment_rect(kind, cell, rot, density)
	if not Rect2i(Vector2i.ZERO, GRID).encloses(area): return "超出部署区"
	if not deployment_area_clear(side, area): return "建筑阻挡部署"
	if merged_deployment:
		var span := deployment_tiles(kind, rot, density) * deployment_tile()
		var padding := (span - footprint_of(kind, rot, density)) / 2
		if area.size != span or cell != area.position + padding: return "请对齐部署格"
	if moving_id >= 0:
		var old = find_company(side,moving_id)
		if old.is_empty() or old.kind != kind or old.round != round_no: return "旧部队位置已锁定"
	else:
		if not unlocked(side, kind): return mobilization_requirement(kind)
		if armies[side].size() >= company_limit(side): return "军团数量已达上限"
		if gold[side] < price(side, kind): return "金币不足"
	for company in armies[side]:
		if company.id == moving_id: continue
		if area.intersects(company_rect(company)): return "方阵重叠"
	return ""

func buy(side: int, kind: int, cell: Vector2i, rot: int = 0, density: int = 0) -> String:
	var turn := posmod(rot, 2)
	var error = placement_error(side,kind,cell,-1,turn,density)
	if error != "": return error
	var paid := price(side, kind)
	gold[side] -= paid
	var company := {"id":next_id, "kind":kind, "cell":cell, "side":side, "round":round_no}
	if turn != 0:
		company.rot = turn
	if density == 1:
		company.density = 1
	if passives_active():
		company.paid = paid
	armies[side].append(company)
	next_id += 1
	return ""

func reposition(side: int, id: int, cell: Vector2i, rot: int = -1) -> String:
	var company = find_company(side,id)
	if company.is_empty(): return "请选择己方军团"
	var turn := int(company.get("rot", 0)) if rot < 0 else posmod(rot, 2)
	if turn != int(company.get("rot", 0)) and not can_rotate_company(side, company):
		return "旧部队位置已锁定"
	var error = placement_error(side,company.kind,cell,id,turn,int(company.get("density", 0)))
	if error == "":
		formation_anchors.erase(id)
		company.cell = cell
		if turn != 0: company.rot = turn
		else: company.erase("rot")
	return error

func can_rotate_company(side: int, company: Dictionary) -> bool:
	return supports_rotation and phase == "deploy" and side in [0, 1] and int(company.side) == side \
		and int(company.round) == round_no and not company.get("preset", false) and not policy_due(side)

func rotate_company(side: int, id: int) -> String:
	var company := find_company(side, id)
	if company.is_empty() or not can_rotate_company(side, company): return "旧部队位置已锁定"
	var old_rot := int(company.get("rot", 0))
	var new_rot := posmod(old_rot + 1, 2)
	var density := int(company.get("density", 0))
	var old_center := center(side, int(company.kind), company.cell, old_rot, density)
	old_center = formation_anchors.get(id, old_center)
	var new_cell := snap_cell(side, int(company.kind), old_center, new_rot, density)
	var error := placement_error(side, int(company.kind), new_cell, id, new_rot, density)
	if error != "": return "旋转后空间不足"
	formation_anchors[id] = old_center
	company.cell = new_cell
	if new_rot != 0: company.rot = new_rot
	else: company.erase("rot")
	return ""

func toggle_density(side: int, id: int) -> String:
	var company := find_company(side, id)
	if company.is_empty() or not can_rotate_company(side, company): return "旧部队位置已锁定"
	var old_density := int(company.get("density", 0))
	var new_density := 1 - old_density
	var rot := int(company.get("rot", 0))
	var old_center := center(side, int(company.kind), company.cell, rot, old_density)
	old_center = formation_anchors.get(id, old_center)
	var new_cell := snap_cell(side, int(company.kind), old_center, rot, new_density)
	var error := placement_error(side, int(company.kind), new_cell, id, rot, new_density)
	if error != "": return "切换阵型后空间不足"
	formation_anchors[id] = old_center
	company.cell = new_cell
	if new_density != 0: company.density = new_density
	else: company.erase("density")
	return ""

func _refund_fraction(side: int) -> float:
	return 0.9 if passives_active() and faction_id(side) == "coast" else float(cfg.sell_fraction)

func _resale_gold(paid: int, side: int) -> int:
	# Prevent whole-gold refunds such as 180 × 70% from rounding down to 125.
	return floori(paid * _refund_fraction(side) + 0.0000001)

func refund(kind: int, side: int = 0) -> int:
	return _resale_gold(int(unit(kind).cost), side)

func sell_value(side: int, company: Dictionary) -> int:
	if company.round == round_no:
		if passives_active():
			return Economy.undo_value(self, side, company, false)
		return int(unit(company.kind).cost)
	var paid := int(company.get("paid", unit(company.kind).cost))
	return _resale_gold(paid, side)

func sell(side: int, id: int) -> String:
	if phase != "deploy": return "仅军备阶段可出售"
	if policy_due(side): return "请先选择国策"
	var company = find_company(side, id)
	if company.is_empty(): return "请选择己方军团"
	if company.get("preset", false): return "残局预设部队不可出售"
	if company.round == round_no:
		gold[side] += Economy.undo_value(self, side, company, true) if passives_active() else int(unit(company.kind).cost)
	else:
		var amount := sell_value(side, company)
		if armies[side].size() == 1 and not recruits(side).any(func(k): return unlocked(side,k) and price(side, k) <= gold[side]+amount):
			return "请保留最后一队，余款不足以重新招募"
		gold[side] += amount
	formation_anchors.erase(id)
	armies[side].erase(company)
	return ""

func _bot_recruit():
	BotBrain.recruit(self)

func _battle_seed() -> int:
	return rng.randi()

func start() -> bool:
	if phase != "deploy" or armies[0].is_empty(): return false
	if policies_enabled and not placement_complete(0): return false
	if versus:
		if armies[1].is_empty(): return false
		if policies_enabled and not placement_complete(1): return false
	else:
		if policy_due(1):
			choose_policy(1, BotBrain.choose_policy(self))
		_bot_recruit()
		if policies_enabled and not placement_complete(1) and not auto_sites(1):
			return false
	previous_player = armies[0].duplicate(true)
	if features != null:
		features.origin_offset = Vector2.ZERO
	fighters.clear()
	events.clear()
	order_log.clear()
	opening_life = life.duplicate()
	opening_wins = wins.duplicate()
	var roster = BattleRules.combat_roster(self)
	var adapter = BattleRules.new(self, roster)
	sim = Battle.new(adapter, {"seed":_battle_seed(), "companies":roster,
		"bounds":BATTLEFIELD, "split":adapter.split})
	for k in roster.size():
		var company = roster[k]
		var entry := {"id":company.id, "kind":company.kind, "side":company.side, "unit":k, "company":sim.army[k],
			"rot":int(company.get("rot", 0)), "density":int(company.get("density", 0))}
		if company.has("special"):
			entry.special = company.special
		fighters.append(entry)
	if features:
		sim.features = features
		features.refresh(sim)
	sim.refresh_stealth()
	wildlife.setup(self)
	cp = [command_limit(0), command_limit(1)]
	cp_regen = [0, 0]
	tick = 0
	phase = "battle"
	return true

func fighter(id: int) -> Dictionary:
	for f in fighters:
		if f.id == id: return f
	return {}

func waypoint(kind: int, destination: Vector2) -> Vector2:
	# Allow the entire formation to turn at the edge of the field.
	var margin = (Vector2(footprints[kind]) * PITCH).length() / 2
	var inner = BATTLEFIELD.grow(-margin)
	return destination.clamp(inner.position, inner.end)

func is_structure_target(enemy_id: int) -> bool:
	return sim != null and sim.policy != null and sim.policy.is_structure_target(enemy_id)

func _structure_standoff(kind: int, c, s: Dictionary) -> Vector2:
	var offset: Vector2 = c.center - s.pos
	if offset.length() <= c.reach * 0.9:
		return c.center
	var dir: Vector2 = offset.normalized() if offset.length_squared() > 0.01 else -c.axis
	return waypoint(kind, s.pos + dir * (c.reach * 0.85))

func make_order(f: Dictionary, destination: Vector2, enemy_id: int):
	var sheep: Dictionary = wildlife.animal(enemy_id)
	if not sheep.is_empty():
		if sheep.dead >= 0: return null
		return Battle.Order.new(waypoint(f.kind, sheep.pos))
	if is_structure_target(enemy_id):
		var s: Dictionary = sim.policy.from_target(enemy_id)
		if s.is_empty() or not s.alive or s.side == f.side or not PolicyCombatRules.is_siege_engine(f.company):
			return null
		return Battle.Order.new(_structure_standoff(f.kind, f.company, s))
	if enemy_id < 0:
		var point = waypoint(f.kind,destination)
		if sim.features and sim.features.blocked(point): return null
		return Battle.Order.new(point)
	var enemy = fighter(enemy_id)
	if enemy.is_empty() or enemy.side == f.side or enemy.company.concealed or not sim.targetable(enemy.company): return null
	return Battle.Order.new(enemy.company.center,enemy.unit)

func order(side: int, id: int, destination: Vector2, append: bool = false, enemy_id: int = -1, guard := false) -> bool:
	if phase != "battle" or cp[side] <= 0: return false
	var f = fighter(id)
	if f.is_empty() or f.side != side or f.company.routed >= 0: return false
	if f.get("special", "") == "mirage": return false
	var c = f.company
	if c.evade_ticks > 0 and not c.skirmish: return false
	if enemy_id < 0 and sim.will_drop_move(f.unit): return false
	var sheep: Dictionary = wildlife.animal(enemy_id)
	var wildlife_target := not sheep.is_empty()
	if wildlife_target:
		if sheep.dead >= 0 or guard or append: return false
		if wildlife.locked_target(self, id) == sheep: return false
		destination = sheep.pos
	var structure_target := is_structure_target(enemy_id)
	var command = make_order(f,destination,enemy_id)
	if command == null: return false
	var is_rider := UnitBehavior.behavior_for_kind(cfg, c.kind) == "rider"
	if guard:
		if append or not c.can_brace or command.target < 0: return false
		var rider = sim.army[command.target]
		if UnitBehavior.behavior_for_kind(cfg, rider.kind) != "rider" or rider.routed >= 0: return false
	if structure_target:
		var sid: int = int(sim.policy.from_target(enemy_id).id)
		if sim.policy.locked_structure(f.unit) == sid: return false
		c.orders.clear()
		if command.point.distance_to(c.center) > Battle.ARRIVAL:
			c.orders.append(command)
		c.focus = -1
		c.retreat_hold = false
		sim.policy.set_manual_lock(f.unit, sid)
	elif append and not c.orders.is_empty() and c.orders[0].target < 0 and c.orders.back().target < 0 and (command.target < 0 or is_rider):
		# Future movement or rider pursuit leaves the active leg and its
		# movement state intact. Each new waypoint is still a paid order.
		if command.target < 0 and command.point.distance_to(c.orders.back().point) <= Battle.ARRIVAL: return false
		c.orders.append(command)
	else:
		var last = c.orders.back() if not c.orders.is_empty() else null
		# A direct drag to a queued destination skips all earlier legs.
		# Only an append or a single active order can repeat the tail.
		var compare_tail: bool = last != null and (append or c.orders.size() == 1)
		if command.target >= 0:
			if c.focus == command.target or (compare_tail and last.target == command.target):
				if append or guard == (sim.guard_target(c) == command.target): return false
		elif not wildlife_target:
			if compare_tail and last.target < 0 and last.point.is_equal_approx(command.point): return false
			var start_point = last.destination(sim.army) if append and last != null else c.center
			if command.point.distance_to(start_point) <= Battle.ARRIVAL: return false
		if not append: c.orders.clear()
		c.focus = -1
		if c.ranged and command.target >= 0:
			c.orders.clear()
			c.focus = command.target
		else:
			c.orders.append(command)
		if not c.ranged:
			c.regrouping = not c.orders.is_empty() and c.orders[0].target < 0
			if c.regrouping:
				c.regroup_point = c.orders[0].point
			c.regroup_ticks = 0
			c.regroup_ready_ticks = 0
		else:
			c.regrouping = false
		if is_rider and not _keeps_run_up(c, command.destination(sim.army)):
			c.charging = false
			for m in c.men:
				m.run_up = 0.0
		c.charge_through_ticks = 0
		c.charge_through_dir = Vector2.ZERO
		c.charge_turn_ticks = 0
		c.charge_turn_dir = Vector2.ZERO
		c.retreat_hold = c.fallback and command.target < 0 and not wildlife_target
		if sim.policy: sim.policy.clear_structure_lock(f.unit)
	cp[side] -= 1
	sim.set_guard(c, command.target if guard else -1)
	var entry := [tick, side, id, destination.x, destination.y, append, enemy_id]
	if guard: entry.append(true)
	order_log.append(entry)
	return true

func _keeps_run_up(c, destination: Vector2) -> bool:
	if c.charge_through_ticks > 0 or c.charge_turn_ticks > 0:
		return false
	# 按实际行进方向比较，连续改令不能借上一条未执行的命令逐次掉头。
	# 前向范围沿用 CampaignCombat._strike 的冲锋方向判定。
	var forward: Vector2 = c.advance_dir if not c.advance_dir.is_zero_approx() else c.axis
	return forward.dot(c.center.direction_to(destination)) > Battle.CHARGE_FORWARD_DOT

func _closest(f: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var dist = INF
	for enemy in fighters:
		if enemy.side == f.side or enemy.company.concealed or enemy.company.routed >= 0: continue
		var d = f.company.center.distance_squared_to(enemy.company.center)
		if d < dist:
			dist = d
			best = enemy
	return best

func _bot_command():
	BotBrain.command(self)

# Regen advances only from simulation steps, so single-player pause never
# recharges stamina and playback reconstructs the same curve.
func _regen_cp() -> void:
	if not stamina_enabled: return
	for side in 2:
		var limit := command_limit(side)
		if cp[side] >= limit:
			cp_regen[side] = 0
			continue
		cp_regen[side] += 1
		if cp_regen[side] >= CP_REGEN_TICKS:
			cp_regen[side] = 0
			cp[side] += 1

func step():
	if phase != "battle": return
	if not versus and tick % BotBrain.command_interval(ai_difficulty, HZ) == 0: _bot_command()
	if not wildlife.animals.is_empty(): wildlife.step(self)
	sim.step()
	tick = sim.tick
	_regen_cp()
	if not sim.events.is_empty():
		var event = sim.events[0]
		var f = fighters[event[1]]
		var line = "%.1f 秒  %s %s %s" % [float(event[0])/HZ,"我方" if f.side==0 else "敌方",f.company.name,event[2]]
		if events.is_empty() or events[0]!=line: events.push_front(line)
	if sim.result != "": _finish()

func remaining() -> Array:
	var count = [0, 0]
	for f in fighters:
		if f.company.alive > 0 and not f.has("special"): count[f.side] += 1
	return count

# The arena treats a standoff as a draw only at an exact residual tie. Realm
# battles override this with a truce threshold.
func stalemate_draw(value: Array) -> bool:
	return absf(value[0] - value[1]) < 0.01

func _finish():
	var value = [0.0, 0.0]
	for f in fighters:
		if f.has("special"): continue
		value[f.side] += float(f.company.alive) / f.company.total * unit(f.kind).cost
	outcome = -1 if stalemate_draw(value) else (0 if value[0] > value[1] else 1)
	if sim != null and sim.winner != -2:
		outcome = sim.winner
	damage = 0
	survivors_by_tier.clear()
	if outcome >= 0:
		wins[outcome] += 1
		damage = 0 if tutorial_tier_settlement else 1
		for f in fighters:
			if f.side != outcome or f.company.alive <= 0 or f.has("special"): continue
			var tier = int(unit(f.kind).tier)
			survivors_by_tier[tier] = survivors_by_tier.get(tier, 0) + 1
			if tutorial_tier_settlement: damage += tier
		life[1 - outcome] = maxi(0, life[1 - outcome] - damage)
	match_over = 0 in life or round_no >= int(cfg.rounds)
	if match_over:
		match_winner = -1 if life[0] == life[1] else (0 if life[0] > life[1] else 1)
		if life[0] == life[1] and wins[0] != wins[1]: match_winner = 0 if wins[0] > wins[1] else 1
	phase = "result"

func next_income(side: int = 0) -> int:
	if match_over or round_no >= int(cfg.rounds): return 0
	# Index zero is the payout from round one, for use in round two.
	var schedule: Array = cfg.quick_round_income if Economy.quick(self) else cfg.round_income
	var income := int(schedule[mini(round_no, schedule.size()) - 1])
	if passives_active():
		income += Economy.passive_income(self, side)
	if policies_enabled:
		income += Economy.policy_income(self, side, round_no + 1)
	return income

func advance() -> bool:
	if phase != "result" or match_over: return false
	for side in 2:
		gold[side] += next_income(side)
	round_no += 1
	phase = "deploy"
	if policies_enabled and not versus:
		for side in 2:
			auto_militia(side)
	return true
