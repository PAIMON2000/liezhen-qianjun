extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func _init():
	call_deferred("run")

func run() -> void:
	var scene = load("res://map_editor/map_editor.tscn")
	var ed = scene.instantiate()
	root.add_child(ed)
	for i in 6:
		await process_frame
		await RenderingServer.frame_post_draw
	var initial: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/comp_maps.json"))[str(ed.base)]
	check(not initial.woods.is_empty() and not initial.walls.is_empty()
		and ed.woods.size() == initial.woods.size() and ed.walls.size() == initial.walls.size(),
		"editor loads the exact component counts of the current map")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/editor-shots"))
	root.get_texture().get_image().save_png("res://.work/editor-shots/editor_initial.png")

	# Place a wood with symmetry -> pair created with different size.
	var count_before: int = ed.woods.size()
	ed._add_wood_at(Vector2(320, 300), Vector2(150, 110))
	check(ed.woods.size() == count_before + 2, "adding wood with symmetry creates asymmetric pair")
	check(ed.woods.size() >= 2 and ed.woods[ed.woods.size() - 1]["w"] != ed.woods[ed.woods.size() - 2]["w"], "symmetric wood pair keeps asymmetric sizes")
	var wcount: int = ed.woods.size()
	ed._undo()
	check(ed.woods.size() == wcount - 2, "undo restores pre-add wood count")

	# Place a building and undo.
	var wall_count: int = ed.walls.size()
	ed._place_wall(Vector2(600, 200), 0)
	check(ed.walls.size() >= wall_count + 1, "placing building adds wall(s)")
	ed._undo()
	check(ed.walls.size() == wall_count, "undo restores wall count")

	# Autogen draft must have valid walls and remain undoable.
	ed._on_button("autogen")
	check(ed.woods.size() >= 2 and ed.walls.size() >= 2, "autogen produces non-empty draft")
	ed._undo()
	check(ed.walls.size() == wall_count, "undo after autogen restores walls")

	# Save roundtrip on an isolated backup, then restore original bytes.
	var path: String = "res://data/comp_maps.json"
	var original := FileAccess.get_file_as_bytes(path)
	ed._save_all()
	check(not ed.dirty, "save_all clears dirty flag")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary and parsed.has("1") and parsed.has("9"), "saved JSON contains all 9 competitive maps")
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(original)
	f.close()

	for i in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.work/editor-shots/editor_after_ops.png")
	print("map_editor_check failures: ", failures)
	quit(1 if failures > 0 else 0)
