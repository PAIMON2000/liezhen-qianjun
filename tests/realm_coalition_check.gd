extends SceneTree

const Realm = preload("res://src/realm.gd")
const Coalition = preload("res://src/realm_coalition.gd")
const Store = preload("res://src/realm_store.gd")
const BORDERS = [2, 4, 6, 10, 12]
var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _fixture(level: int = 1) -> Realm:
	var r := Realm.new()
	r.pick(0, level)
	r.day = 12
	r.achieved = 50
	r.owner.fill(0)
	r.capitals.fill(-1)
	r.capitals[0] = 0
	r.money.fill(0)
	r.money[0] = 1000
	r.strategies = [0,0,0]
	for i in r.owner.size():
		r.army[i] = []
		r.strength[i] = []
	# Most fixtures exercise the stage-three coalition of the original rules.
	r.coalition_stage = 3
	return r

func _border(r: Realm, n: int, city: int) -> void:
	r.owner[city] = n
	r.capitals[n] = city

func _threshold() -> void:
	var r := _fixture()
	Coalition.update_stage(r)
	_check(r.coalition_stage == 4 and not Coalition.active(r), "conquest disbands coalition")
	for i in range(47, 96):
		r.owner[i] = 1
	Coalition.update_stage(r)
	_check(Coalition.active(r), "hysteresis keeps the coalition when falling to 47 cities")
	for i in range(39, 47):
		r.owner[i] = 1
	Coalition.update_stage(r)
	_check(r.coalition_stage == 2 and not Coalition.active(r), "only dropping below 40 cities relieves the coalition")
	var fresh := Realm.new()
	fresh.pick(0)
	fresh.owner.fill(0)
	for i in range(47, 96):
		fresh.owner[i] = 1
	Coalition.update_stage(fresh)
	_check(fresh.coalition_stage == 2 and not Coalition.active(fresh) and Coalition.mobilize(fresh).is_empty(), "47 cities on the way up stay below the coalition")
	fresh.owner[47] = 0
	Coalition.update_stage(fresh)
	_check(Coalition.active(fresh), "coalition at 48 cities")
	for i in range(48, 72):
		fresh.owner[i] = 0
	Coalition.update_stage(fresh)
	_check(fresh.coalition_stage == 4, "total siege at 72 cities")
	for i in range(48, 72):
		fresh.owner[i] = 1
	Coalition.update_stage(fresh)
	_check(fresh.coalition_stage == 3 and Coalition.active(fresh), "falling back to 48 cities keeps the coalition")
	fresh.milestone = 50
	_check(Coalition.mobilize(fresh).is_empty(), "wait for milestone confirmation")
	fresh.milestone = 0
	fresh.day = 2
	fresh.army[58] = fresh.starter(1)
	fresh.strength[58] = fresh.full_strength(fresh.army[58])
	_check(Coalition.order(fresh, 1).is_empty(), "honor protected days")
	var early := Realm.new()
	early.pick(0)
	early.owner.fill(1)
	for i in 12:
		early.owner[i] = 0
	Coalition.update_stage(early)
	_check(early.coalition_stage == 1 and not Coalition.active(early), "border raids begin at twelve cities")
	early.army[36] = [early.kinds(1)[0]]
	early.strength[36] = early.full_strength(early.army[36])
	early.day = 12
	Coalition.harass(early)
	_check(early.army[36].size() == 2 and early.news.begins_with("边境袭扰"), "early pressure uses border reinforcements")

func _waves(level: int) -> void:
	var r := _fixture(level)
	for k in BORDERS.size():
		_border(r, k + 1, BORDERS[k])
	r.day = 11
	Coalition.mobilize(r)
	_check(r.spent.count(true) == 0 and r.news == "", "no wave between intervals")
	r.day = 12
	var seed_before: int = r.rng.state
	_check(Coalition.mobilize(r).is_empty(), "fresh reinforcements cannot attack immediately")
	_check(r.spent.count(true) == level + 1 and r.rng.state == seed_before, "bounded waves without random draws")
	_check(r.news.begins_with("包围网") and ("等" in r.news) == (level > 0), "wave size shown in news")
	for i in BORDERS:
		if not r.spent[i]:
			continue
		var n: int = r.owner[i]
		_check(r.army[i] == r.starter(n) and r.cells[i].is_empty(), "four local companies")
		_check(r.money[n] == 3 * (r.upkeep(n) - r.TAX), "three days of payroll deficit")
		for _day in 3:
			r._pay_day(n)
		_check(r.money[n] == 0 and r.army[i].size() == 4, "wages paid normally")
	r.day = 13
	r.spent.fill(false)
	var actions := Coalition.mobilize(r)
	_check(actions.size() == level + 1, "each supported front can march next day")
	for n in actions:
		var move := Coalition.order(r, n)
		_check(move.size() == 2 and r.valid(move[0], move[1]) and r.owner[move[1]] == 0, "legal attack")

func _limits_and_save() -> void:
	var r := _fixture()
	_border(r, 1, 2)
	r.owner[3] = 1
	r.army[2] = [r.kinds(1)[0]]
	r.cells[2] = [Vector2i.ZERO]
	r.spent[2] = true
	r.money[1] = 500
	for _i in 4:
		r.reserves[1].append({"troops": r.starter(1), "cells": [], "spent": false})
	r.news = "欠饷"
	Coalition.mobilize(r)
	_check(r.news == "欠饷" and r.money[1] == 500, "no masking warnings or subsidizing rich countries")
	_check(r.army[2].size() == 4 and r.cells[2].is_empty() and r.spent[2], "fill a thin garrison without partial layouts")
	var store := Store.new("")
	_check(not store.save(0, r), "retired coalition fixture cannot save as a campaign")
	r.army[2].resize(Realm.SLOTS)
	r.army[2].fill(r.kinds(1)[0])
	r.day = 16
	r.news = ""
	Coalition.mobilize(r)
	_check(r.army[2].size() == Realm.SLOTS and not r.army[3] and r.forces(1) == Realm.LIMIT, "count reserves in army cap")
	_check(r.news == "", "no phantom reinforcements")

func _route() -> void:
	var r := _fixture()
	_border(r, 6, 12)
	for i in [56, 57, 58]:
		r.owner[i] = 6
	r.army[56] = r.starter(6)
	r.day = 11
	_check(Coalition.order(r, 6) == [56, 12], "route through two friendly towns")
	r.march(56, 12)
	r.day = 12
	r.spent.fill(false)
	_check(Coalition.mobilize(r) == [6] and not r.army[58], "use a neighboring army before free troops")
	_check(Coalition.order(r, 6) == [12, 58], "advance to the frontier")
	_border(r, 5, 58)
	_check(Coalition.order(r, 6).is_empty(), "no fighting or crossing another AI")
	r.army[58] = r.starter(5)
	_check(Coalition.order(r, 5)[0] == 58, "contact takes priority")
	r.spent[58] = true
	_check(Coalition.order(r, 5).is_empty() and Coalition.order(r, 0).is_empty(), "respect spent flags and player control")

func _directions() -> void:
	for level in 3:
		var r := _fixture(level)
		r.day = 13
		for k in BORDERS.size():
			_border(r, k + 1, BORDERS[k])
			r.army[BORDERS[k]] = r.starter(k + 1)
		var actions := Coalition.mobilize(r)
		_check(actions.size() == Realm.MARCH_BUDGET[level], "daily march budget")
		_check(1 in actions and 4 in actions, "pressure from both ends of the map")
		r.day += 1
		_check(Coalition.mobilize(r)[0] != actions[0], "rotate the lead front")

func _next_day() -> void:
	var r := _fixture()
	_border(r, 1, 2)
	r.day = 11
	r.rng.seed = 503
	r.next_day()
	_check(r.army[2] == r.starter(1) and r.spent[2] and r.owner.count(1) == 1, "wave after payday, no instant attack")
	var copy := _fixture()
	_border(copy, 1, 2)
	copy.day = 11
	copy.rng.seed = 503
	copy.next_day()
	r.next_day()
	copy.next_day()
	_check(r.owner.count(1) == 2 and not r.army[2], "army takes a neighboring empty city next day")
	_check(r.owner == copy.owner and r.army == copy.army and r.money == copy.money and r.rng.state == copy.rng.state, "repeatable from the same seed")

func _regroup() -> void:
	var r := _fixture()
	_border(r, 6, 12)
	r.army[12] = [r.kinds(6)[0]]
	for j in r.paths[12]:
		r.army[j] = r.starter(0)
	_check(Coalition.order(r, 6).is_empty(), "hold against overwhelming defenders")
	Coalition.mobilize(r)
	_check(r.army[12].size() == 4 and r.spent[12], "support an outnumbered frontier")
	r.day += 1
	r.spent.fill(false)
	_check(not Coalition.order(r, 6).is_empty(), "attack comparable defenders after rallying")
	r.army[58] = []
	_check(Coalition.order(r, 6) == [12, 58], "an exposed town outranks a defended one")

func _rally() -> void:
	var r := _fixture()
	r.arms_race = true
	r.day = 6
	r.army[0] = r.starter(0) + r.starter(0)
	_border(r,1,2)
	r.army[2] = [r.kinds(1)[0]]
	r.money[1] = 0
	var before: int = r.army[2].size()
	var supported := Coalition.rally(r)
	_check(supported == [1] and r.army[2].size() > before and r.spent[2],"arms race reinforces through normal recruitment")
	_check(r.supply[1] > 0 and r.supply_days[1] == 3,"arms race includes three paydays")
	_check(r.owner[2] == 1 and r.money[1] >= 0,"rally preserves territory and treasury")
	for _day in 3: r._pay_day(1)
	_check(r.supply[1] == 0 and r.supply_days[1] == 0,"rally payroll expires")

func _initialize() -> void:
	_threshold()
	_rally()
	for level in 3:
		_waves(level)
	_limits_and_save()
	_route()
	_directions()
	_next_day()
	_regroup()
	print("Realm coalition failures ", failures)
	quit(failures)
