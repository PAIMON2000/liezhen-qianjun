extends SceneTree

const Realm = preload("res://src/realm.gd")
const View = preload("res://src/realm_view.gd")
const Store = preload("res://src/realm_store.gd")
const Battle = preload("res://src/realm_battle.gd")
var failures := 0

class Unavailable extends Store:
	func _read(_slot: int) -> Variant:
		return null

class Stub:
	var w := 640.0
	var h := 360.0
	var left := false
	var encountered := false

	func _leave_world() -> void:
		left = true

	func _encounter() -> void:
		encountered = true

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var ok := _run()
	print("Realm checkpoint failures ", failures)
	quit(failures if ok else 1)

func _run() -> bool:
	var store := Store.new("")
	_check(store._muster([6, 3, 10, 5, 4], [31, 31, 15, 15, 87], true) == [4, 2, 12, 6, 3], "old full and wounded companies scale with new muster")
	_check(store._muster([1, 1], [39, 111], true) == [1, 1], "a surviving engine remains alive after conversion")
	_check(store._muster([6], [31]) == null and store._muster([7], [31], true) == null, "validate against the saved muster limit")
	var checkpoint := Store.new("")
	var legacy := Realm.new()
	legacy.start_ember(1, 1)
	var home: int = legacy.capitals[1]
	legacy.army[home] = [31, 31]
	legacy.strength[home] = [4, 2]
	legacy.cells[home] = []
	_check(checkpoint.save(0, legacy), "create in-memory muster checkpoint")
	var saved: Dictionary = JSON.parse_string(checkpoint._read(0))
	saved.erase("muster_revision")
	# All other towns in this fixture also need their original muster limits.
	for city in legacy.army.size():
		for j in legacy.army[city].size():
			var template: Dictionary = legacy.catalog.unit(legacy.army[city][j])
			saved.strength[city][j] = template.get("previous_count", template.count)
	saved.strength[home] = [6, 3]
	checkpoint._write(0, JSON.stringify(saved))
	legacy.strength[home] = []
	_check(checkpoint.restore(0, legacy) and legacy.strength[home] == [4, 2], "restore old v6 knights at full and half strength")
	_check(checkpoint.save(0, legacy) and checkpoint.read_slot(0).strength[home] == [4, 2], "resaving will not migrate the same troops twice")
	var stub := Stub.new()
	var fresh := View.new(store)
	_check(not fresh.choosing_slot and fresh.difficulty == 1, "empty storage starts on normal picker")
	fresh.command(stub, "realm_map")
	_check(fresh.r.ember, "retired map command cannot switch away from Ember")
	fresh.command(stub, "realm_pick_0")
	fresh.command(stub, "realm_level")
	fresh.command(stub, "realm_level")
	fresh.command(stub, "realm_begin")
	_check(fresh.r.money[0] == 400 and fresh.r.difficulty == 0 and fresh.r.divided and fresh.r.owner.size() == 240, "relaxed Ember launch")
	_check(store.read_slot(0).status == "ready", "checkpoint at launch")
	fresh.command(stub, "realm_day")
	_check(store.read_slot(0).day == 2, "checkpoint on day change")
	fresh.command(stub, "realm_exit")
	fresh.command(stub, "realm_confirm")
	_check(stub.left, "save and exit")
	var next := View.new(store)
	_check(next.choosing_slot, "show slots when progress exists")
	next.command(stub, "realm_new_0")
	next.command(stub, "realm_pick_1")
	next.command(stub, "realm_begin")
	_check(next.overwrite and next.r.player < 0, "require explicit overwrite for current saves")
	next.command(stub, "realm_cancel")
	next.command(stub, "realm_slots")
	next.command(stub, "realm_resume_0")
	_check(next.r.divided and next.r.player == 0 and next.r.day == 2 and next.r.difficulty == 0, "cancel left current save intact")
	var current: String = store._read(0)
	for version in range(1, Store.VERSION):
		store._write(1, JSON.stringify({"version": version, "owner": [0], "old_progress": true}))
		var retired := View.new(store)
		_check(retired.choosing_slot and retired.save_slots[1].status == "retired", "old slot appears damaged: version %d" % version)
		_check(store._read(1) == Store.RETIRED_SAVE, "old progress is removed")
		_check(store.read_slot(1).status == "retired" and not store.restore(1, retired.r), "retired marker persists and cannot resume")
		retired.command(stub, "realm_resume_1")
		_check(retired.choosing_slot and retired.r.player < 0, "old resume command cannot enter campaign")
	_check(store._read(0) == current, "legacy cleanup preserves current save")
	next = View.new(store)
	next.command(stub, "realm_new_1")
	next.command(stub, "realm_pick_0")
	next.command(stub, "realm_level")
	next.command(stub, "realm_begin")
	_check(not next.overwrite and next.r.difficulty == 2 and next.r.money[0] == 200, "damaged slot starts current campaign directly")
	var cap: int = next.r.selected
	var guard: int = next.r.guard
	next.r.target = guard
	next.command(stub, "realm_move")
	next.command(stub, "realm_move")
	_check(stub.encountered and store.read_slot(1).source == cap, "checkpoint before combat")
	stub.encountered = false
	var loaded := View.new(store)
	loaded.command(stub, "realm_resume_1")
	_check(loaded.r.source == cap and loaded.r.dest == guard and stub.encountered, "resume at deployment")
	var battle := Battle.new()
	battle.prepare(loaded.r)
	_check(battle.armies[1].is_empty() and battle.armies[0].size() == 4, "resume hides enemy as normal")
	loaded.r.resolve(loaded.r.player)
	_check(loaded.checkpoint() and store.read_slot(1).source == -1, "settled map persisted")
	_check(store.read_slot(0).day == 2 and store.read_slot(2).status == "empty", "independent slots")
	var retry := View.new(store)
	retry.command(stub, "realm_new_1")
	retry.command(stub, "realm_pick_5")
	retry.command(stub, "realm_begin")
	retry.command(stub, "realm_overwrite")
	var new_save := store.read_slot(1)
	_check(new_save.player == 5 and new_save.day == 1 and new_save.divided and new_save.owner.size() == 240, "confirmed overwrite starts current campaign")
	var r := Realm.new()
	r.start_ember(0, 1)
	r.rng.seed = -8783274821879323040
	cap = r.selected
	var troops: Array = r.starter(0).slice(0, 3)
	r.reserves[0].append({"troops": troops, "cells": [Vector2i.ZERO, Vector2i(4, 4), Vector2i(8, 8)], "strength": r.full_strength(troops), "spent": false, "ap": 3})
	var copy := Realm.new()
	_check(store.save(2, r) and store.restore(2, copy), "save current reserves")
	_check(copy.reserves == r.reserves and copy.rng.state == r.rng.state and copy.rng.seed == r.rng.seed, "preserve formation and 64-bit RNG")
	for i in 5:
		_check(store.save(2, r) and store.restore(2, copy), "round trip on day %d" % r.day)
		for key in Store.FIELDS:
			_check(r.get(key) == copy.get(key), "round-trip field " + key)
		r.next_day()
		copy.next_day()
		_check(r.owner == copy.owner and r.army == copy.army and r.money == copy.money and r.rng.state == copy.rng.state, "next day deterministic")
	var full := Realm.new()
	full.start_ember(1, 1)
	var capital: int = full.capitals[1]
	for i in full.owner.size():
		full.owner[i] = 1
		full.army[i] = []
		full.strength[i] = []
		full.cells[i] = []
	full.capitals.fill(-1)
	full.capitals[1] = capital
	full._victory()
	_check(store.save(2, full) and store.restore(2, copy) and copy.achieved == 100 and copy.milestone == 100, "preserve milestone acknowledgement")
	copy.milestone = 0
	copy._victory()
	_check(not copy.milestone, "restore cannot award victory twice")
	copy.owner.fill(2)
	copy.capitals.fill(-1)
	copy.capitals[2] = capital
	copy._victory()
	store.save(2, copy)
	_check(store.read_slot(2).status == "ended" and not store.restore(2, full), "defeat cannot resume")
	var corrupt = JSON.parse_string(store._read(0))
	corrupt.owner[0] = -1
	store._write(2, JSON.stringify(corrupt))
	_check(store.read_slot(2).status == "invalid" and not store.restore(2, full) and full.player == 1, "reject corrupted current save before updating world")
	store._write(2, "{")
	_check(store.read_slot(2).status == "invalid", "malformed slot")
	var offline := View.new(Unavailable.new(""))
	offline.command(stub, "realm_new_0")
	offline.command(stub, "realm_pick_0")
	offline.command(stub, "realm_begin")
	_check(offline.overwrite and offline.r.player < 0, "storage error is never an empty slot")
	offline.command(stub, "realm_overwrite")
	stub.left = false
	offline.command(stub, "realm_exit")
	offline.command(stub, "realm_confirm")
	_check(offline.confirm and offline.save_failed and not stub.left, "failed saves cannot silently discard progress")
	offline.command(stub, "realm_abandon")
	_check(stub.left, "explicitly leave if storage unavailable")
	var base := "user://test_realm_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	var disk := Store.new(base)
	var classic := Realm.new()
	classic.pick(0)
	_check(not disk.save(0, classic), "classic campaign cannot write saves")
	disk._write(0, JSON.stringify({"version": 4, "owner": classic.owner}))
	_check(disk.read_slot(0).status == "retired" and Store.new(base)._read(0) == Store.RETIRED_SAVE, "legacy data removed from disk, marker survives restart")
	var orig := Realm.new()
	orig.start_ember(1, 1)
	_check(disk.save(0, orig), "replace damaged disk slot with current save")
	orig.next_day()
	_check(disk.save(0, orig), "replace local save")
	var reopened := Store.new(base)
	_check(reopened.restore(0, full) and full.day == 2, "reopen save from disk")
	var alias_base := "user://lzqj_realm_test_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	var alias_path := alias_base.replace("lzqj_", "older_") + "0.json"
	var alias_file := FileAccess.open(alias_path, FileAccess.WRITE)
	alias_file.store_string(JSON.stringify({"version": 4, "owner": classic.owner}))
	alias_file.close()
	var isolated := Store.new(alias_base)
	_check(isolated.read_slot(0).status == "empty" and FileAccess.file_exists(alias_path), "another game's slot must remain untouched")
	_check(not FileAccess.file_exists(alias_base + "0.json"), "unrelated file must not be migrated")
	DirAccess.remove_absolute(alias_path)
	var expanded := Realm.new()
	expanded.start_ember(0, 1)
	var town: int = expanded.capitals[0]
	var formation := Battle.new(9)
	formation.prepare(expanded, town, 0)
	var company: Dictionary = formation.armies[0][0]
	var outer: Vector2i = formation.snap_cell(0, company.kind, formation.zone(0).position)
	company.cell = outer
	_check(formation.save_formation() and expanded.cells[town][0].x < 0 and expanded.cells[town][0].y < 0, "outer deployment positions use the stable campaign coordinate origin")
	_check(store.save(2, expanded) and store.restore(2, copy) and copy.cells[town] == expanded.cells[town], "round trip expanded campaign deployment")
	var restored := Battle.new(9)
	restored.prepare(copy, town, 0)
	_check(restored.armies[0][0].cell == outer and restored.gold[0] == formation.gold[0], "reopen extended deployment with the same location and funds")
	DirAccess.remove_absolute(base + "0.json")
	return true
