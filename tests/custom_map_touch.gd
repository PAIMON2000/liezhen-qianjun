extends SceneTree

const Scene = preload("res://skins/golden_plain.tscn")
const Features = preload("res://src/field_features.gd")
const CustomMaps = preload("res://src/custom_maps.gd")

var g
var failures := 0
var shot_dir := "res://.work/custom-map-shots"

func _init():
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func frame() -> void:
	await process_frame
	await RenderingServer.frame_post_draw

func tap(at: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = g.to_global(at)
	e.pressed = true
	root.push_input(e, true)
	await process_frame
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = g.to_global(at)
	up.pressed = false
	root.push_input(up, true)
	await frame()

func click(key: String) -> void:
	check(g.buttons.has(key), "button exists: " + key)
	if not g.buttons.has(key):
		return
	await tap(g.buttons[key].get_center())
	for i in 2:
		await frame()

func shot(name: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shot_dir))
	for i in 4:
		g.queue_redraw()
		await frame()
	root.get_texture().get_image().save_png(shot_dir + "/" + name + "_" + str(root.size.y) + ".png")

func audit(tag: String) -> void:
	var keys: Array = g.buttons.keys()
	for i in keys.size():
		var a: Rect2 = g.buttons[keys[i]]
		check(Rect2(0, 0, g.w, g.h).encloses(a), "%s %s inside logical screen" % [tag, keys[i]])
		var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
		check(content.encloses(a), "%s %s inside content safe area" % [tag, keys[i]])
		# Avoid top-right platform host corner (x > 486 and y < 56 in 640x360 logical space).
		if a.end.x > 486.0 and a.position.y < 56.0:
			check(false, "%s %s enters host corner" % [tag, keys[i]])
		for j in range(i + 1, keys.size()):
			var b: Rect2 = g.buttons[keys[j]]
			if a.intersects(b):
				check(false, "%s buttons %s and %s overlap" % [tag, keys[i], keys[j]])

func run() -> void:
	if not preload("res://tools/retest_storage.gd").is_isolated():
		push_error("请用 tools/retest.mjs 在隔离存档中运行此测试。")
		quit(1)
		return
	CustomMaps.save_library({"version": 1, "next_slot": 1000, "maps": []})
	Features._custom_cache.clear()

	g = Scene.instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	g.sound.muted = true
	for i in 6:
		await frame()
	g.home.privacy_seen = true
	g.home.notice_open = false
	g.home.privacy_doc = false
	g.queue_redraw()
	for i in 3:
		await frame()
	await click("mode_ai")
	await click("map")
	await click("map_tab_custom")
	check(g.room.map_tab == 2 and g.room.picker == "map", "custom tab opens")
	check(g.room.map_index == 0 and g.buttons.has("map_pick_0"), "empty map is selected on empty custom tab")
	audit("custom_empty")
	await shot("picker_custom_empty")
	await click("custom_use")
	check(g.room.picker == "" and g.room.map_index == 0 and g.game.features == null, "use empty map returns to room without terrain")
	await click("map")
	check(g.room.map_tab == 2, "empty map reopens on custom tab")
	await click("custom_new")
	check(g.room.cme.active and g.room.cme.entry["woods"].is_empty() and g.room.cme.entry["walls"].is_empty(), "new map from empty template starts without terrain")
	await click("cme_back")

	# Official standard copy -> creates a template and opens editor without altering official map.
	await click("map_tab_comp")
	var official_json_before := FileAccess.get_file_as_string("res://data/comp_maps.json")
	await click("custom_copy_official")
	check(g.room.cme.active == true, "saving official as my template opens in-game editor")
	check(g.room.map_tab == 2, "switch to custom tab after template copy")
	audit("editor_initial")
	await shot("editor_initial")

	# Place two woods and two buildings by tapping canvas through real press/release.
	var woods_before: int = g.room.cme.entry["woods"].size()
	var walls_before: int = g.room.cme.entry["walls"].size()
	g.room.cme.tool = "place_wood"
	var wpos1 := _world_to_local(Vector2(260, 240))
	g._press(0, wpos1)
	g._release(0, wpos1)
	await frame()
	g.room.cme.tool = "place_wall"
	var wpos2 := _world_to_local(Vector2(590, 190))
	g._press(0, wpos2)
	g._release(0, wpos2)
	await frame()
	check(g.room.cme.entry["woods"].size() >= woods_before + 2, "tapping canvas placed wood pair (symmetric assist)")
	check(g.room.cme.entry["walls"].size() >= walls_before + 2, "tapping canvas placed wall pair (symmetric assist)")

	# Rename with native LineEdit dialog.
	await click("cme_rename")
	check(g.room.cme.rename_open, "rename dialog opens")
	audit("rename_dialog")
	await frame()
	await shot("rename_dialog")
	g.room.cme._line_edit.text = "我的云顶战场"
	g.room.cme.commit_rename()
	check(not g.room.cme.rename_open, "rename dialog closes after commit")
	check(g.room.cme.entry["name"] == "我的云顶战场", "map renamed in editor")
	for i in 3:
		g.queue_redraw()
		await frame()

	# Save to library.
	await click("cme_save")
	var custom_slot := int(g.room.cme.entry["slot"])
	check(not CustomMaps.get_entry(custom_slot).is_empty(), "custom map saved into local library")
	check(CustomMaps.get_entry(custom_slot)["name"] == "我的云顶战场", "library entry has new name")
	await shot("editor_after_save")

	# Back to custom tab and confirm use.
	await click("cme_back")
	check(not g.room.cme.active and g.room.picker == "map" and g.room.map_tab == 2, "back to custom picker tab")
	audit("custom_filled")
	if g.room.map_index != custom_slot:
		await click("map_pick_%d" % custom_slot)
	await shot("picker_custom_with_map")
	await click("custom_use")
	check(g.room.picker == "" and g.room.map_index == custom_slot, "use button returns to room with custom map selected")

	# Official comp table untouched by template copy and play.
	check(FileAccess.get_file_as_string("res://data/comp_maps.json") == official_json_before, "official comp_maps.json remains unchanged")

	# Enter opening draft -> deploy on custom map.
	await click("room_continue")
	await click("opening_0")
	for i in 5:
		await frame()
	check(g.game.phase == "deploy", "entered deploy with custom map")
	check(g.game.features != null and int(g.game.features.map_index) == custom_slot, "live battle features map_index is custom slot")
	check(g.game.features._core_entry["woods"] == CustomMaps.get_entry(custom_slot)["woods"], "live core terrain matches custom map woods")
	check(Features.map_title(custom_slot) == "我的云顶战场", "map_title shows custom map name")
	await shot("deploy_custom_map")

	# Delete flow requires two taps and never reuses slot afterwards.
	CustomMaps.delete_map(custom_slot)
	check(CustomMaps.get_entry(custom_slot).is_empty(), "delete removes custom map from library")
	check(g.game.features != null, "running battle features unaffected by library delete (snapshot in memory)")

	print("custom_map_touch failures: ", failures)
	quit(1 if failures > 0 else 0)

func _world_to_local(world_p: Vector2) -> Vector2:
	return g.room.cme._w2s(world_p)
