extends "res://tests/campaign_touch.gd"

const RealmLesson = preload("res://src/realm_lesson.gd")

func frame() -> void:
	g.queue_redraw()
	await process_frame
	await process_frame
	for key in g.buttons:
		var rect: Rect2 = g.buttons[key]
		check(g.UI.content_bounds(g.w, g.h).grow(0.01).encloses(rect), "safe " + key)
		check(not Rect2(g.w - 150, 0, 150, 56).intersects(rect), "platform corner " + key)
		check(minf(rect.size.x, rect.size.y) >= 44, "touch " + key)
		for other in g.buttons:
			if key < other:
				check(not rect.intersects(g.buttons[other]), key + " overlaps " + other)

func press_key(key: String) -> void:
	if not g.buttons.has(key):
		check(false, "missing " + key + " in " + str(g.buttons.keys()))
		quit(1)
		await process_frame
		return
	var at: Vector2 = g.buttons[key].get_center()
	touch(at, true)
	touch(at, false)
	await frame()

func choose(site: int) -> void:
	var point: Vector2 = g.world.pos(g, site)
	check(g.world.area(g).has_point(point), "target on screen")
	touch(point, true)
	touch(point, false)
	await frame()

func run():
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path = "user://isolated_realm_lesson.cfg"
	g.sound.muted = true
	root.add_child(g)
	g._init_memory_placeholders()
	g.set_process(false)
	var record_path := "user://realm_lesson_test_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var record = preload("res://src/local_record.gd").new(record_path)
	g.commands.setup_realm_lesson(record_path)
	await frame()
	await press_key("mode_pve")
	check(g.world is RealmLesson and g.world.store._path.is_empty(), "first entry goes straight to isolated practice")
	shot("lesson_capital")
	var first = g.world
	for key in ["realm_lesson_leave", "realm_lesson_continue", "realm_begin", "realm_resume_0", "mode_pve"]:
		g._command(key)
	check(g.world == first and not FileAccess.file_exists(record_path), "cannot bypass with stale commands")
	await choose(first.r.selected)
	await press_key("realm_exit")
	check(not g.buttons.has("realm_lesson_leave"), "no skip button")
	await press_key("realm_stay")
	await press_key("realm_exit")
	await press_key("realm_lesson_home")
	check(g.world == null and not FileAccess.file_exists(record_path), "returning home does not unlock campaign")
	await press_key("mode_pve")
	check(g.world != first and g.world.step == first.Step.CAPITAL, "unfinished visit restarts at step one")
	var v = g.world
	var r = v.r
	var home: int = r.selected
	var start: int = r.money[r.player]
	var quote: int = r.Opening.price(r)
	g._command("realm_day")
	g._command("realm_build")
	await choose(r.rebel)
	check(not v.intel and r.day == 1 and g._on_map(), "off-step commands ignored")
	await choose(home)
	shot("lesson_guard")
	await choose(r.guard)
	shot("lesson_intel")
	await press_key("realm_cancel")
	check(not v.intel and r.remaining(home) == 3 and r.money[r.player] == start, "look without paying")
	await choose(r.guard)
	g._command("realm_auto")
	check(v.intel and v.auto_battle == null, "no accidental attack")
	await press_key("realm_enlist")
	check(r.owner[r.guard] == r.player and r.money[r.player] == start - quote and r.remaining(home) == 2, "real enlistment")
	await choose(r.rebel)
	g._command("realm_move")
	check(v.intel and g._on_map(), "manual battle blocked")
	await press_key("realm_auto")
	check(v.auto_battle != null and r.remaining(home) == 0, "battle costs two")
	g._command("realm_lesson_leave")
	check(g.world == v and not g.buttons.has("realm_lesson_leave"), "busy overlay cannot skip")
	while v.auto_battle:
		v.advance_auto(g)
	await frame()
	print("Lesson result ", r.news, " / ", r.owner.count(r.player), " cities")
	if v.replenish: await press_key("realm_replenish_no")
	if r.strategy_due: await press_key("realm_strategy_1")
	shot("lesson_day")
	var net: int = r.income(r.player) - r.upkeep(r.player)
	var before: int = r.money[r.player]
	await press_key("realm_day")
	check(r.day == 2 and r.money[r.player] == before + net, "real daily balance")
	check(v.destination >= 0, "opening army can practice marching")
	if v.destination >= 0:
		var goal: int = v.destination
		await choose(goal)
		await press_key("realm_cancel")
		await choose(goal)
		shot("lesson_march")
		g._command("realm_lesson_continue")
		check(g.world == v and not FileAccess.file_exists(record_path), "not complete until march confirmed")
		await press_key("realm_move")
		check(record.read_data().get("status") == "completed", "completion persisted before summary dismissal")
		g._command("realm_lesson_continue")
		check(g.world == v, "march animation finishes before leaving")
		check(v.movement.dest == goal and r.remaining(goal) == 2, "march costs one")
		v.movement.advance(2.0)
		await frame()
	shot("lesson_summary")
	check(g.buttons.keys() == ["realm_lesson_continue"], "only the campaign action remains")
	await press_key("realm_lesson_continue")
	check(g.world != v and g.world.r.player < 0 and g.world.store._memory.is_empty(), "practice never occupies campaign slots")
	shot("lesson_picker")
	check(not g.buttons.has("realm_lesson"), "no replay on picker")
	await press_key("realm_exit")
	await press_key("mode_pve")
	check(g.buttons.has("realm_pick_0"), "same session goes directly to campaign")
	await press_key("realm_exit")
	g.commands = preload("res://src/campaign_commands.gd").new()
	g.commands.setup_realm_lesson(record_path)
	await press_key("mode_pve")
	check(g.buttons.has("realm_pick_0"), "new session reads completion from disk")
	var original = g.world
	g._command("realm_lesson")
	check(g.world == original, "old replay command disabled")
	var saved = original.Realm.new()
	saved.start_ember(3, 2)
	check(original.store.save(0, saved), "create a resumable campaign")
	original.save_slots[0] = original.store.read_slot(0)
	await press_key("realm_slots")
	check(g.buttons.has("realm_resume_0") and not g.buttons.has("realm_lesson"), "slots offer normal play only")
	DirAccess.remove_absolute(record_path)
	await press_key("realm_new_1")
	await press_key("realm_pick_2")
	await press_key("realm_begin")
	check(g.world == original and original.r.player == 2 and original.store.read_slot(1).status == "ready", "normal campaign after lesson")
	g.queue_free()
	await process_frame
	print("Realm lesson failures ", failures)
	quit(failures)
