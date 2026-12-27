extends SceneTree

const Room = preload("res://src/war_room.gd")

func _initialize() -> void:
	var atlas := Image.new()
	assert(atlas.load_png_from_buffer(FileAccess.get_file_as_bytes(Room.FACTION_STANDARDS)) == OK)
	var web := Room.banner_atlas()
	var failures := 0
	for id in Room.Pixels.NAMES.size():
		var source := atlas.get_region(Rect2i(id % 4 * 44, int(id / 4) * 54, 44, 54))
		var home := Room.banner_image(id)
		var away := Room.banner_image(id, true)
		var civil := Room.dyed_banner(id, Color("fff9e8"), Color("a41616"))
		# The importer may fill the colour channels of fully transparent pixels.
		# Visible pixels and all alpha values must still match the PNG.
		var source_matches := true
		var team_differs := false
		for y in 54:
			for x in 44:
				var pixel := home.get_pixel(x, y)
				var original := source.get_pixel(x, y)
				if pixel.a != original.a or (pixel.a > 0 and pixel != original):
					source_matches = false
				if pixel.a > 0 and away.get_pixel(x, y) != pixel:
					team_differs = true
		if not source_matches or not team_differs:
			push_error("Faction flag source or away team mismatch: %d" % id)
			failures += 1
		for y in 54:
			for x in 44:
				if home.get_pixel(x,y).a != away.get_pixel(x,y).a or home.get_pixel(x,y).a != civil.get_pixel(x,y).a:
					push_error("Recolored flag silhouette changed: %d" % id)
					failures += 1
		var crest := Room.CIVILIZATIONS.find(Room.Pixels.NAMES[id])
		for half in 2:
			var expected := Room.banner_image(id, half == 1)
			expected.resize(88, 108, Image.INTERPOLATE_NEAREST)
			var actual := web.get_region(Rect2i(crest % 4 * 110 + 11, (int(crest / 4) + half * 4) * 135 + 13, 88, 108))
			if actual.get_data() != expected.get_data():
				push_error("Web faction flag mapping mismatch: %d/%d" % [id, half])
				failures += 1
	print("Faction standards: 16 home, 16 away, 16 civil, 32 web cells; failures=", failures)
	quit(1 if failures else 0)
