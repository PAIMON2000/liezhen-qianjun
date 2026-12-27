extends SceneTree

# Run with a graphics driver. Verify the two production cache sizes independently.
func _init():
	call_deferred("run")

func run():
	var g = load("res://skins/golden_plain.tscn").instantiate()
	g.game = g.Model.new(1221)
	root.add_child(g)
	await process_frame
	g.set_process(false)
	g.set_physics_process(false)
	for index in range(2, 10):
		if g.game.has_method("set_arena_seed"):
			g.game.set_arena_seed(1221 + index)
		g.game.features = preload("res://src/field_features.gd").new(index)
		var terrain = g.game.features
		g.landscape.terrain = terrain
		for size in [Vector2i(1440, 744), Vector2i(2880, 1488)]:
			g.stamps.size = size
			var pixels: PackedByteArray
			for pass_index in 2:
				g.stamps.render_target_update_mode = SubViewport.UPDATE_ONCE
				g.landscape.queue_redraw()
				await RenderingServer.frame_post_draw
				var frame = g.stamps.get_texture().get_image()
				assert(frame.get_size() == size and frame.get_used_rect().has_area())
				if pass_index:
					assert(frame.get_data() == pixels)
				else:
					pixels = frame.get_data()
				var art = g.landscape.regional
				assert(art.current == index - 2 and art.lots.size() == terrain.WALLS.size())
				var offset: Vector2 = terrain.origin_offset if "origin_offset" in terrain else Vector2.ZERO
				assert(art.offset == offset)
				for j in art.lots.size():
					var lot := Rect2(art.lots[j].position, art.lots[j].size.abs())
					assert(is_equal_approx(lot.get_center().x, terrain.WALLS[j].get_center().x))
					assert(is_equal_approx(lot.end.y, terrain.WALLS[j].end.y + 3.0))
					assert(Rect2(Vector2.ZERO, art.buildings.get_size()).encloses(art.sources[j]))
		print("OK ", terrain.MAP_NAMES[index], " ", g.landscape.regional.offset)
	g.queue_free()
	quit()
