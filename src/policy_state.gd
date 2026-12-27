extends RefCounted

# A policy's complete placement fits in six integers, in canonical match coordinates.
static func encode(game, side: int) -> Array:
	var row := [int(game.policy[side])]
	for cell in game.sites[side]:
		row.append(cell.x + game.COLS * cell.y)
	return row

static func snapshot(game) -> Array:
	return [encode(game, 0), encode(game, 1)]

static func restore_sites(game, side: int, row: Array) -> bool:
	if row.size() != game.site_limit(side) + 1:
		return false
	game.sites[side] = []
	for k in range(1, row.size()):
		var value = row[k]
		if not whole(value, 0, game.COLS * game.ROWS - 1):
			return false
		var cell := Vector2i(int(value) % game.COLS, int(value) / game.COLS)
		if not game.place_site(side, cell):
			return false
	return true

static func whole(x, low: int, high: int) -> bool:
	return (x is int or x is float) and x >= low and x <= high and int(x) == x

# Rebuild a replay without paying any bonus twice. Existing recordings lack
# this field and deliberately use the pre-policy simulation.
static func restore(game, row: Dictionary) -> bool:
	if row.has("faction_passives") and not row.faction_passives is bool:
		return false
	game.faction_passives_enabled = bool(row.get("faction_passives", false))
	if not row.has("policies"):
		return true
	var saved = row.policies
	if not saved is Array or saved.size() != 2:
		return false
	game.policies_enabled = true
	game.round_no = int(row.round)
	game.cfg.rounds = int(row.rounds)
	game.factions = [int(row.factions[0]), int(row.factions[1])]
	game.phase = "deploy"
	for side in 2:
		var picks = saved[side]
		if not picks is Array or picks.is_empty() or not whole(picks[0], -1, 2):
			return false
		if (game.round_no < game.policy_round()) != (picks[0] == -1):
			return false
		game.policy[side] = int(picks[0])
		if not restore_sites(game, side, picks):
			return false
	return true

static func regular_alive(game) -> Array:
	var numbers := []
	for fighter in game.fighters:
		if not fighter.has("special"):
			numbers.append(fighter.company.alive)
	return numbers

static func register_extra_ids(game, ids: Dictionary) -> void:
	for side in 2:
		if game.policy[side] != 0:
			continue
		var id: String = game.faction_id(side)
		if id in ["fusang", "gaul", "peacock", "sultanate"]:
			for i in (3 if id == "sultanate" else 1):
				ids[10000 + side * 10 + i] = side
