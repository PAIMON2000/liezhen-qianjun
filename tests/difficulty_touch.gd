extends SceneTree

var g
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func tap(key: String) -> void:
	check(g.buttons.has(key), "missing " + key)
	if not g.buttons.has(key):
		return
	var event := InputEventScreenTouch.new()
	event.position = g.to_global(g.buttons[key].get_center())
	event.pressed = true
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)
	await RenderingServer.frame_post_draw

func shot(label: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work"))
	var image := root.get_texture().get_image()
	check(image != null and image.save_png("res://.work/%s_%d.png" % [label, image.get_width()]) == OK, "capture " + label)

func run() -> void:
	g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	for i in 4:
		await process_frame
	await tap("mode_ai")
	check(g.options.difficulty == 3 and g.game.ai_difficulty == 3, "default level three")
	check(g.buttons.difficulty.end.y <= g.buttons.classic.position.y, "compact room avoids format overlap")
	shot("difficulty_room")
	await tap("difficulty")
	for level in range(1, 8):
		check(g.buttons.has("difficulty_pick_%d" % level), "level button %d" % level)
	shot("difficulty_levels")
	await tap("difficulty_pick_7")
	check(g.options.difficulty == 7 and g.game.ai_difficulty == 7, "touch selects level seven")
	await tap("difficulty_prev")
	check(g.game.ai_difficulty == 6, "touch previous level")
	await tap("difficulty_next")
	check(g.game.ai_difficulty == 7, "touch next level")
	g.queue_free()
	await process_frame
	print("Difficulty touch failures ", failures)
	quit(int(failures > 0))
