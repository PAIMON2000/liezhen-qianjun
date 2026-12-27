extends RefCounted

# Local checkpoints are independent of the online career. Version 1 stores
# faction/settlement indices in realm order and units by stable campaign ID.
const Realm = preload("res://src/realm.gd")
const EmberOpening = preload("res://src/ember_opening.gd")
# Only the divided 240-city campaign (v6) can be resumed.
const VERSION = 6
const RETIRED_SAVE = '{"retired":true}'
const SLOTS = 3
const PATH = "user://lzqj_realm_v1_"
const FIELDS = [
	"player", "difficulty", "day", "selected", "source", "dest", "achieved", "milestone",
	"capitals", "money", "owner", "spent", "action_points", "army", "cells", "reserves", "end",
	"journeys", "arms_race", "supply", "supply_days", "strategies", "strategy_due",
	"strength", "tech", "coalition_stage", "passive_recruit_day"
]
var _path: String
var _bridge
var _memory := {}
var _keys := {}
var _template := Realm.new()

func _init(path: String = PATH) -> void:
	_path = path
	if OS.has_feature("web") and _path != "":
		_bridge = JavaScriptBridge.get_interface("LzqjCareerStore")
	for k in _template.catalog.cfg.units.size():
		_keys[_template.catalog.unit(k).id] = k

func _read(slot: int) -> Variant:
	if _path == "":
		return _memory.get(slot, "")
	if OS.has_feature("web"):
		return _bridge.load("realm-%d" % slot) if _bridge else null
	var file := _path + str(slot) + ".json"
	if not FileAccess.file_exists(file):
		return ""
	var stream := FileAccess.open(file, FileAccess.READ)
	if not stream:
		return null
	var text := stream.get_as_text()
	stream.close()
	return text

func _write(slot: int, body: String) -> bool:
	if _path == "":
		_memory[slot] = body
		return true
	if OS.has_feature("web"):
		return _bridge != null and _bridge.save("realm-%d" % slot, body) == true
	var file := _path + str(slot) + ".json"
	var stream := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if not stream or not stream.store_string(body):
		return false
	stream.flush()
	var ok := stream.get_error() == OK
	stream.close()
	return ok and DirAccess.rename_absolute(file + ".tmp", file) == OK

func _companies(troops: Array, positions: Array) -> Array:
	var result := []
	for i in troops.size():
		var entry := [_template.catalog.unit(troops[i]).id]
		if i < positions.size():
			entry.append(positions[i].x)
			entry.append(positions[i].y)
		result.append(entry)
	return result

func _normalized(troops: Array, alive: Variant) -> Array:
	var muster := []
	for j in troops.size():
		var full := int(_template.catalog.unit(troops[j]).count)
		var current := int(alive[j]) if alive is Array and j < alive.size() else full
		muster.append(clampi(current, 1, full))
	return muster

func save(slot: int, realm: Realm) -> bool:
	if slot not in range(SLOTS) or realm.player < 0 or not realm.ember or not realm.divided:
		return false
	var raw := {
		"version": VERSION,
		"expanded_deployment": true,
		"muster_revision": 1,
		"seed": str(realm.rng.seed), "state": str(realm.rng.state),
		"armies": [], "replacements": []
	}
	for key in FIELDS:
		if key not in ["army", "cells", "reserves", "end"]:
			raw[key] = realm.get(key)
	raw.ember = true
	raw.defense = realm.defense.encode()
	raw.reserve_ap = []
	raw.guard = realm.guard
	raw.rebel = realm.rebel
	raw.relief_used = realm.relief_used
	# Always store one muster per company, even for hand-edited fixtures.
	raw.strength = []
	for city in realm.sites.size():
		raw.armies.append(_companies(realm.army[city], realm.cells[city]))
		raw.strength.append(_normalized(realm.army[city], realm.strength[city]))
	for list in realm.reserves:
		var pending := []
		for unit in list:
			pending.append([unit.spent, _companies(unit.troops, unit.cells), _normalized(unit.troops, unit.get("strength", []))])
		raw.replacements.append(pending)
		raw.reserve_ap.append(list.map(func(unit): return 0 if unit.spent else unit.get("ap",Realm.DAILY_AP)))
	return _write(slot, JSON.stringify(raw))

func _number(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and value == int(value)

func _list(items: Variant, count: int) -> bool:
	return items is Array and items.size() == count

func _formation(value: Variant, faction: int, expanded: bool = false, legacy_muster := false) -> Dictionary:
	if not value is Array or value.size() > Realm.SLOTS:
		return {}
	var troops := []
	var cells := []
	var bounds := Rect2i(Vector2i.ZERO, _template.catalog.GRID)
	if expanded:
		bounds = bounds.grow(_template.catalog.EXTRA_DEPLOYMENT_CELLS)
	var used := []
	var migrated := []
	var needs_repack := false
	for entry in value:
		if not entry is Array or entry.size() not in [1, 3] or not entry[0] is String:
			return {}
		var kind: int = _keys.get(entry[0], -1)
		if kind not in _template.kinds(faction):
			return {}
		if entry.size() == 3:
			if not _number(entry[1], bounds.position.x, bounds.end.x) or not _number(entry[2], bounds.position.y, bounds.end.y):
				return {}
			var cell := Vector2i(int(entry[1]), int(entry[2]))
			var footprint := Rect2i(cell, _template.catalog.footprints[kind])
			if legacy_muster:
				# A wider formation may no longer fit old saved cells. The field
				# allocator can repack the roster on the next deployment.
				if not bounds.encloses(footprint) or migrated.any(func(area): return area.intersects(footprint)):
					needs_repack = true
				migrated.append(footprint)
				var unit: Dictionary = _template.catalog.unit(kind)
				if unit.has("previous_count"):
					footprint.size = Vector2i(2, int(unit.previous_count) / 2)
			if not bounds.encloses(footprint) or used.any(func(area): return area.intersects(footprint)):
				return {}
			used.append(footprint)
			cells.append(cell)
		troops.append(kind)
	if not cells.is_empty() and cells.size() != troops.size():
		return {}
	return {"troops": troops, "cells": [] if needs_repack else cells}

# Decode into separate arrays before touching the live realm. This also
# normalizes JSON numbers and restores the two 64-bit RNG fields losslessly.
func _decode(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	if raw.has("expanded_deployment") and not raw.expanded_deployment is bool:
		return {}
	var expanded: bool = raw.get("expanded_deployment", false)
	if not _number(raw.get("muster_revision", 0), 0, 1): return {}
	var legacy_muster := int(raw.get("muster_revision", 0)) == 0
	var version = raw.get("version")
	if not _number(version, VERSION, VERSION):
		return {}
	if not raw.get("ember") is bool or not raw.ember or not raw.get("relief_used") is bool:
		return {}
	_template.configure_map(true)
	var cities: int = _template.sites.size()
	var factions: int = Realm.HOUSE_SLOTS
	var data := {"army": [], "cells": [], "reserves": [], "end": "",
		"journeys": [], "arms_race": false, "supply": [], "supply_days": [], "strategies": [], "strategy_due": 0,
		"strength": [], "tech": [], "coalition_stage": 0,
		"ember": true, "divided": true, "guard": -1, "rebel": -1, "relief_used": false}
	data.journeys.resize(cities)
	data.journeys.fill(-1)
	data.supply.resize(factions)
	data.supply.fill(0)
	data.supply_days.resize(factions)
	data.supply_days.fill(0)
	var recruit_days = raw.get("passive_recruit_day", [])
	if not raw.has("passive_recruit_day"):
		recruit_days.resize(factions)
		recruit_days.fill(0)
	if not _list(recruit_days, factions): return {}
	data.passive_recruit_day = []
	for value in recruit_days:
		if not _number(value, 0, 2147483647): return {}
		data.passive_recruit_day.append(int(value))
	if not raw.arms_race is bool or not _list(raw.journeys,cities) or not _list(raw.supply,factions) \
			or not _list(raw.supply_days,factions) or not raw.strategies is Array or raw.strategies.size() > 3 \
			or not _number(raw.strategy_due,0,48) or int(raw.strategy_due) not in [0,12,24,48]:
		return {}
	for i in cities:
		if not _number(raw.journeys[i],-1,cities-1): return {}
		data.journeys[i] = int(raw.journeys[i])
	for i in factions:
		if not _number(raw.supply[i],0,9007199254740991) or not _number(raw.supply_days[i],0,3): return {}
		data.supply[i] = int(raw.supply[i])
		data.supply_days[i] = int(raw.supply_days[i])
	for kind in raw.strategies:
		if not _number(kind,0,Realm.STRATEGY_NAMES.size()-1): return {}
		data.strategies.append(int(kind))
	data.arms_race = raw.arms_race
	data.strategy_due = int(raw.strategy_due)
	if not _number(raw.get("coalition_stage"), 0, Realm.Coalition.STAGE_NAMES.size() - 1) \
			or not _list(raw.get("tech"), factions) or not _list(raw.get("strength"), cities):
		return {}
	data.coalition_stage = int(raw.coalition_stage)
	for n in factions:
		if not _number(raw.tech[n], 1, 3): return {}
		data.tech.append(int(raw.tech[n]))
	var limits := {
		"player": [0, Realm.ROSTER.size() - 1], "difficulty": [0, Realm.DIFFICULTIES.size() - 1],
		"day": [1, 2147483647], "achieved": [0, 100], "milestone": [0, 100],
		"selected": [-1, cities - 1], "source": [-1, cities - 1], "dest": [-1, cities - 1]
	}
	for key in limits:
		if not _number(raw.get(key), limits[key][0], limits[key][1]):
			return {}
		data[key] = int(raw[key])
	_template.player = data.player
	var objectives: Array = EmberOpening.objectives(_template)
	var original_capital: int = _template.capitals[data.player]
	for role in ["guard", "rebel"]:
		if not _number(raw.get(role), 0, cities - 1):
			return {}
		var site := int(raw[role])
		if _template.homes[site] != data.player or site not in _template.paths[original_capital]:
			return {}
		data[role] = site
	if data.rebel != objectives[1] or data.guard == data.rebel:
		return {}
	data.relief_used = raw.relief_used
	if data.achieved not in [0, 50, 100] or data.milestone not in [0, data.achieved]:
		return {}
	for key in ["seed", "state"]:
		if not raw.get(key) is String or not raw[key].is_valid_int():
			return {}
		data[key] = int(raw[key])
	for key in ["money", "capitals", "replacements"]:
		if not _list(raw.get(key), factions):
			return {}
	for key in ["owner", "spent", "armies"]:
		if not _list(raw.get(key), cities):
			return {}
	var forces := []
	forces.resize(factions)
	forces.fill(0)
	data.owner = []
	data.spent = []
	data.action_points = []
	if raw.has("action_points") and not _list(raw.action_points,cities): return {}
	if raw.has("reserve_ap") and not _list(raw.reserve_ap,factions): return {}
	for i in cities:
		if not _number(raw.owner[i], 0, factions - 1) or not raw.spent[i] is bool:
			return {}
		var n := int(raw.owner[i])
		if n >= Realm.FIRST_BRANCH and _template.homeland(n) == data.player:
			return {}
		if _template.local_actor(n) and _template.homes[i] != data.player:
			return {}
		if n == EmberOpening.GUARD and i != data.guard:
			return {}
		var unit := _formation(raw.armies[i], data.player if _template.local_actor(n) else n, expanded, legacy_muster)
		if unit.is_empty():
			return {}
		if n == EmberOpening.WAITING and not unit.troops.is_empty():
			return {}
		var alive = _muster(raw.strength[i], unit.troops, legacy_muster)
		if alive == null: return {}
		# Old v6 neutral towns become rebel territory without adding a separate army.
		if n == EmberOpening.WAITING:
			n = EmberOpening.REBEL
		data.strength.append(alive)
		data.army.append(unit.troops)
		data.cells.append(unit.cells)
		data.owner.append(n)
		data.spent.append(raw.spent[i])
		var ap = raw.action_points[i] if raw.has("action_points") else Realm.DAILY_AP
		if not _number(ap,0,Realm.DAILY_AP) or (not raw.spent[i] and ap==0): return {}
		data.action_points.append(int(ap))
		if not _template.local_actor(n) and not unit.troops.is_empty():
			forces[n] += 1
	data.money = []
	data.capitals = []
	for n in factions:
		if not _number(raw.money[n], -9007199254740991, 9007199254740991) or not _number(raw.capitals[n], -1, cities - 1):
			return {}
		var home := int(raw.capitals[n])
		if _template.local_actor(n):
			if home != -1 or not _list(raw.replacements[n],0): return {}
			data.capitals.append(-1)
			data.money.append(int(raw.money[n]))
			data.reserves.append([])
			continue
		if (home < 0) != (n not in data.owner) or (home >= 0 and data.owner[home] != n):
			return {}
		var list = raw.replacements[n]
		if not list is Array or list.size() + forces[n] > Realm.LIMIT or (home < 0 and not list.is_empty()):
			return {}
		var reserve := []
		if raw.has("reserve_ap") and not _list(raw.reserve_ap[n],list.size()): return {}
		for row in list:
			if not row is Array or row.size() != 3 or not row[0] is bool:
				return {}
			var unit := _formation(row[1], n, expanded, legacy_muster)
			if unit.is_empty() or unit.troops.is_empty():
				return {}
			var alive = _muster(row[2], unit.troops, legacy_muster)
			if alive == null: return {}
			unit.strength = alive
			unit.spent = row[0]
			if raw.has("reserve_ap"):
				var points = raw.reserve_ap[n][reserve.size()]
				if not _number(points,0,Realm.DAILY_AP) or (not unit.spent and points==0): return {}
				unit.ap = int(points)
			reserve.append(unit)
		data.capitals.append(home)
		data.money.append(int(raw.money[n]))
		data.reserves.append(reserve)
	if data.player not in data.owner:
		data.end = "最后一座城邦失守"
	elif data.selected < 0:
		return {}
	var defense = Realm.Defense.new()
	if not defense.decode(_template,data,raw.get("defense",{}),legacy_muster): return {}
	data.defense=defense.encode()
	# If interrupted by the OS in combat, restart at the last deployment.
	var a: int = data.source
	var b: int = data.dest
	if a < 0:
		if b >= 0:
			return {}
	elif b not in _template.paths[a] or data.owner[a] == data.owner[b] or data.milestone \
			or data.player not in [data.owner[a], data.owner[b]] or not data.army[a] or (not data.army[b] and not defense.present(_template,b)):
		return {}
	elif _template.local_actor(data.owner[a]):
		return {}
	return data

# Validate one saved muster against its company list.
func _muster(value: Variant, troops: Array, legacy_muster := false) -> Variant:
	if not _list(value, troops.size()): return null
	var alive := []
	for j in troops.size():
		var unit: Dictionary = _template.catalog.unit(troops[j])
		var saved_count := int(unit.get("previous_count", unit.count) if legacy_muster else unit.count)
		if not _number(value[j], 1, saved_count): return null
		alive.append(maxi(1, roundi(float(value[j]) * unit.count / saved_count)))
	return alive

func read_slot(slot: int) -> Dictionary:
	if slot not in range(SLOTS):
		return {"status": "unavailable"}
	var text = _read(slot)
	if not text is String:
		return {"status": "unavailable"}
	if text.is_empty():
		return {"status": "empty"}
	if text == RETIRED_SAVE:
		return {"status": "retired"}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"status": "invalid"}
	if json.data is Dictionary and _number(json.data.get("version"), 1, VERSION - 1):
		# Remove the old progress, leaving a marker so the slot remains visibly damaged.
		return {"status": "retired" if _write(slot, RETIRED_SAVE) else "invalid"}
	var data := _decode(json.data)
	if data.is_empty():
		return {"status": "invalid"}
	data.status = "ready" if data.end.is_empty() else "ended"
	return data

func restore(slot: int, realm: Realm) -> bool:
	var data := read_slot(slot)
	if data.status != "ready":
		return false
	realm.configure_map(true)
	for key in FIELDS:
		realm.set(key, data[key])
	realm.divided = true
	realm.defense = Realm.Defense.new()
	realm.defense.decode(realm,data,data.defense)
	realm.guard = data.guard
	realm.rebel = data.rebel
	realm.relief_used = data.relief_used
	realm.target = -1
	realm.news = "已继续战役  ·  " + Realm.DIFFICULTIES[realm.difficulty]
	realm.rng.seed = data.seed
	realm.rng.state = data.state
	return true
