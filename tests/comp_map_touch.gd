extends SceneTree

const Scene = preload("res://skins/golden_plain.tscn")
const Features = preload("res://src/field_features.gd")
var g
var failures := 0
var shot_dir := "res://.work/comp-map-shots"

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
	if DisplayServer.get_name() == "headless":
		return
	for i in 6:
		g.queue_redraw()
		await frame()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shot_dir))
	root.get_texture().get_image().save_png(shot_dir + "/" + name + ".png")

func audit_buttons(tag: String) -> void:
	var keys: Array = g.buttons.keys()
	for i in keys.size():
		var a: Rect2 = g.buttons[keys[i]]
		check(Rect2(0, 0, g.w, g.h).encloses(a), "%s button %s inside screen" % [tag, keys[i]])
		var content: Rect2 = g.UI.content_bounds(g.w, g.h).grow(0.01)
		check(content.encloses(a), "%s button %s inside content safe area" % [tag, keys[i]])
		for j in range(i + 1, keys.size()):
			var b: Rect2 = g.buttons[keys[j]]
			if a.intersects(b):
				check(false, "%s buttons %s and %s overlap" % [tag, keys[i], keys[j]])

func run() -> void:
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
	check(g.room.map_index == 10, "AI room default map_index is 10 (Linbao competitive)")
	check(Features.map_title(g.room.map_index) == "林堡·竞技", "default card title is 林堡·竞技")
	await shot("room_default_%d" % root.size.y)

	await click("map")
	check(g.room.picker == "map", "map picker opened")
	check(g.room.map_tab == 1, "picker opens on competitive tab for default map_index=10")
	audit_buttons("comp_tab")
	check(g.buttons.has("map_tab_std") and g.buttons.has("map_tab_comp"), "both tabs present")
	check(g.buttons.has("map_pick_10"), "Linbao competitive card present on comp tab")
	check(g.buttons.has("map_pick_102") and g.buttons.has("map_pick_109"), "region competitive cards 102..109 present")
	check(not g.buttons.has("map_pick_101") and not g.buttons.has("map_pick_111"), "no duplicate codes on comp grid")
	for base in range(1, 10):
		check(g.room.comp_thumbs.get(base) is ViewportTexture, "competitive thumbnail uses real terrain render for base %d" % base)
	await shot("picker_comp_%d" % root.size.y)

	await click("map_tab_std")
	check(g.room.map_tab == 0 and g.room.picker == "map", "switch to standard tab keeps picker open")
	audit_buttons("std_tab")
	check(g.buttons.has("map_pick_1") and Features.MAP_NAMES[1] == "林堡", "standard tab Linbao card renamed")
	check(g.buttons.has("map_pick_9"), "last standard region card present")
	check(not g.buttons.has("map_pick_0") and not g.buttons.has("map_pick_10"), "empty and competitive cards absent from standard tab")
	check(g.room.picker_entries().size() == 9, "standard tab has nine region maps")
	for base in range(1, 10):
		check(g.room.std_thumbs.get(base) is ViewportTexture, "standard thumbnail uses real terrain render for base %d" % base)
		check(g.room.std_thumbs.get(base) != g.room.comp_thumbs.get(base), "standard and competitive thumbnails are independent for base %d" % base)
	await shot("picker_std_%d" % root.size.y)

	await click("map_tab_custom")
	check(g.room.map_tab == 2 and g.buttons.has("map_pick_0"), "empty map is available on custom tab")
	check(g.room.picker_entries()[0].index == 0, "empty map is first custom picker entry")
	audit_buttons("custom_tab")
	await shot("picker_custom_empty_%d" % root.size.y)
	await click("map_pick_0")
	check(g.room.map_index == 0 and g.room.picker == "", "picked empty map from custom tab")
	check(g.game.features == null, "empty map clears live terrain")
	await click("map")
	check(g.room.map_tab == 2, "picker reopens on custom tab for empty map")
	await click("map_tab_std")

	# Pick standard Linbao (index 1) then confirm name 林堡 in room.
	await click("map_pick_1")
	check(g.room.picker == "" and g.room.map_index == 1, "picked standard Linbao (map_index=1)")
	await shot("room_linbao_standard_%d" % root.size.y)

	# Reopen picker -> opens on standard tab for map 1, switch to comp and pick 102.
	await click("map")
	check(g.room.map_tab == 0, "picker opens on standard tab for standard map 1")
	await click("map_tab_comp")
	await click("map_pick_102")
	check(g.room.map_index == 102 and g.room.picker == "", "picked 绯樱山道·竞技 map_index=102")
	await click("map")
	await click("map_tab_custom")
	check(g.game.features != null and g.game.features.map_index == 102, "browsing custom maps preserves live terrain")
	await click("room_close")
	check(g.room.map_index == 102, "cancel custom browsing restores chosen map")
	await click("room_continue")
	await click("opening_0")
	for i in 4:
		await frame()
	check(g.game.phase == "deploy", "entered deploy phase")
	check(g.game.features != null and int(g.game.features.map_index) == 102, "battle uses comp map 102")
	check(g.game.arena_offset == Vector2.ZERO, "comp arena offset zero in live game")
	await shot("deploy_comp_102_%d" % root.size.y)

	# Capture all 9 competitive variants in real deploy phase.
	if root.size.y >= 700:
		var codes: Array = [10, 102, 103, 104, 105, 106, 107, 108, 109]
		for code in codes:
			g.queue_free()
			await process_frame
			g = Scene.instantiate()
			g.game = g.Model.new(1221)
			root.add_child(g)
			g.sound.muted = true
			for i in 6:
				await process_frame
			g.home.privacy_seen = true
			g.home.notice_open = false
			g.home.privacy_doc = false
			g.queue_redraw()
			g._command("mode_ai")
			g.room.map_index = int(code)
			g._command("room_continue")
			g._command("opening_0")
			g.game.features = Features.new(int(code))
			g._refresh_map()
			for i in 8:
				g.queue_redraw()
				await process_frame
				await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.work/comp-map-shots/board_%d.png" % int(code))

	print("comp_map_touch failures: ", failures)
	quit(1 if failures > 0 else 0)
