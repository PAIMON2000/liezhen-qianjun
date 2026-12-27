extends SceneTree

const Career = preload("res://src/career.gd")
const Honors = preload("res://src/honors.gd")
var failures := 0

func check(condition: bool, name: String) -> void:
	if not condition:
		failures += 1
		push_error(name)

func _init() -> void:
	# Aborted tests must not pass if a GDScript runtime error stops a subtest.
	var complete := _events() and _levels() and _persistence() and _navigation()
	print("Honors checks complete ", complete, " failures ", failures)
	quit(int(not complete or failures > 0))

func _events() -> bool:
	var career := Career.new("")
	var honors := Honors.new(career, "")
	check(honors.stats().games == 0 and honors.mastery(15).level == 1, "initial mastery")
	check(honors.equipped("flag") == 0 and not honors.equip("flag", 2), "locked cosmetics")
	check(honors.record_match(3, 0, 1, "ai", "2") != "", "first completion grants a set")
	honors.record_match(3, 0, 1, "ai", "2")
	honors.record_match(3, 1, 1, "lan", "2")
	honors.record_match(3, 1, -1, "lan", "3")
	check(honors.mastery(3).xp == 40, "one completion per mode and id")
	check(honors.stats().lan.wins == 1 and honors.stats().lan.draws == 1, "guest win and draw")
	for mode in ["invalid", "remote", "replay"]:
		honors.record_match(3, 0, 0, mode)
	honors.record_match(16, 0, 0, "ai")
	honors.record_match(3, 2, 0, "ai")
	honors.record_match(3, 0, 3, "ai")
	check(honors.stats().games == 3 and career.total_events() == 0, "no malformed or repeated results")
	honors.record_match(3, 0, 1, "daily", "2026-12-23")
	honors.record_match(3, 0, 0, "daily", "")
	check(honors.stats().daily == 0, "only date-stamped wins count")
	honors.record_match(3, 0, 0, "daily", "2026-12-23")
	honors.record_match(2, 0, 0, "daily", "2026-12-23")
	check(honors.mastery(3).xp == 70 and honors.mastery(2).xp == 0, "unique daily reward across factions")
	career.record_clear(2, "")
	career.record_match(2, 0, 0, 10, "")
	career.record_match(2, 0, 0, 10, "")
	check(honors.mastery(2).xp == 120 and honors.stats().games == 4, "one clear and one verified duel")
	check(honors.stats().wins == 2 and honors.stats().draws == 1 and honors.stats().losses == 1, "aggregate stats")
	check(honors.unlocked(6) and honors.equip("title", 6) and honors.equip("flag", 1), "mix unlocked pairs")
	check(honors.display_title() == Honors.SETS[6].title, "chosen title")
	return true

func _levels() -> bool:
	var honors := Honors.new(Career.new(""), "")
	for i in 16:
		honors.record_match(i, 0, 0, "ai", "game-%d" % i)
		check(honors.mastery(i).xp == 20 and honors.mastery(i).level == 2, "all 16 factions can progress")
	check(honors.unlocked(8) and honors.stats().factions == 16, "final banner unlocked")
	for i in 3:
		honors.record_match(2, 0, 0, "daily", "day-%d" % i)
	check(honors.unlocked(5) and honors.mastery(2).level == 3, "daily milestones")
	for i in 60:
		honors.record_match(2, 0, 1, "ai", "extra-%d" % i)
	check(honors.unlocked(7) and honors.mastery(2).level == 6 and honors.mastery(2).xp == 710, "level cap")
	return true

func _persistence() -> bool:
	var path := "user://honors_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var career := Career.new("")
	var honors := Honors.new(career, path)
	honors.record_match(4, 0, 0, "ai", "guest")
	honors.equip("flag", 1)
	career.select_profile("test_a")
	check(honors.stats().games == 0 and honors.equipped("flag") == 0, "login isolates offline data")
	honors.record_match(2, 0, 0, "daily", "2026-12-22")
	honors.record_match(4, 1, 1, "lan", "guest")
	honors.equip("title", 1)
	check(honors.storage_ok, "atomic writes")
	honors = Honors.new(career, path)
	honors.record_match(4, 1, 1, "lan", "guest")
	honors.record_match(2, 0, 0, "daily", "2026-12-22")
	check(honors.stats().games == 1 and honors.stats().daily == 1, "repeat protection after reload")
	check(honors.equipped("flag") == 0 and honors.equipped("title") == 1, "outfit restored")
	career.select_profile("")
	check(honors.stats().ai.wins == 1 and honors.equipped("flag") == 1, "guest save restored")
	var offline := path + "_offline.json"
	var file := FileAccess.open(offline, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	honors = Honors.new(career, path)
	check(honors.stats().games == 0 and not honors.storage_ok, "invalid save never grants rewards")
	for key in ["version", "ai", "recent", "days", "title"]:
		var data := honors._empty()
		data[key] = null
		check(honors._validate(data).is_empty(), "ignore malformed " + key)
	for filename in [offline, path + "_" + "test_a".sha256_text() + ".json"]:
		DirAccess.remove_absolute(filename)
	return true

func _navigation() -> bool:
	var honors := Honors.new(Career.new(""), "")
	honors.open(3)
	honors.handle("honor_faction_15")
	check(honors.faction == 15, "faction preview")
	honors.handle("honor_tab_2")
	honors.handle("honor_next")
	check(honors.page == 1, "award page")
	honors.handle("honor_award_7")
	honors.handle("honor_equip")
	check(honors.tab == 3 and honors.preview == 7 and honors.equipped("flag") == 0, "locked preview")
	honors.record_match(0, 0, 0, "ai", "1")
	honors.handle("honor_preview_1")
	honors.handle("honor_equip")
	honors.handle("honor_title")
	check(honors.preview == 0 and honors.equipped("flag") == 1, "separate flag and title")
	check(not honors.handle("honor_back"), "back exits honors")
	return true
