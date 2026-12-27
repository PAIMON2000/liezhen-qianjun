extends SceneTree

const Features = preload("res://src/field_features.gd")
const Model = preload("res://src/campaign_model.gd")
const Versus = preload("res://src/versus.gd")
const Landscape = preload("res://skins/fort_landscape.gd")
const Buildings = preload("res://skins/harvest/field.gd")
const OakTrial = preload("res://skins/oak_trial.gd")
const RegionArt = preload("res://skins/region_art.gd")

class SceneryProbe:
	var terrain
	var texture_rects: Array = []
	func draw_texture_rect(_texture, _target, _tile, _tint := Color.WHITE) -> void:
		pass
	func draw_texture_rect_region(_texture, target: Rect2, source: Rect2, _tint := Color.WHITE) -> void:
		texture_rects.append([target, source])
	func draw_colored_polygon(_points, _tint) -> void:
		pass
	func draw_rect(_rect, _tint) -> void:
		pass
	func draw_circle(_point, _radius, _tint) -> void:
		pass
	func _atlas(path: String) -> Texture2D:
		return load(path)
	func _standard(_base) -> void:
		pass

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
	check(Features.MAP_NAMES.size() == 11, "MAP_NAMES keeps 11 entries")
	check(Features.MAP_NAMES[1] == "林堡", "Linbao standard map renamed to 林堡")
	check(Features.MAP_NAMES[10] == "林堡·竞技", "legacy slot 10 name unchanged")
	var codes: Array = [10]
	for base in range(2, 10):
		codes.append(Features.comp_index(base))
	check(Features.map_title(10) == "林堡·竞技", "map_title(10) is 林堡·竞技")
	check(Features.map_title(1) == "林堡", "map_title(1) is 林堡")
	check_scenery_proportions()
	check_scenery_draws()
	for code in codes:
		var base := Features.base_index(code)
		var terrain = Features.new(code)
		check(terrain.map_index == code, "features map_index preserved for %d" % code)
		check(Features.map_title(code) == Features.MAP_NAMES[base] + "·竞技", "comp title for %d" % code)
		check(Features.is_fort(code) == (base == 1), "is_fort matches base art for %d" % code)
		var model = Model.new(1221)
		model.features = terrain
		check(model.arena_offset == Vector2.ZERO, "competitive arena offset fixed at zero for %d" % code)
		check(model.features.WALLS.size() > 0 and model.features.WOODS.size() > 0, "competitive terrain has sparse features for %d" % code)
		# Engine-level geometry constraints must hold for any user-authored layout.
		var stats: Dictionary = model.arena_terrain_stats()
		print("INFO map=%d buildings_in_board=%d cover=%s woods=%d walls_total=%d" % [code, int(stats["buildings"]), str(stats["cover"]), terrain.WOODS.size(), terrain.WALLS.size()])
		var bounds_ok := true
		for wall: Rect2 in terrain.WALLS:
			if wall.size.x <= 0.0 or wall.size.y <= 0.0 or not Model.BATTLEFIELD.encloses(wall):
				bounds_ok = false
		check(bounds_ok, "walls have positive size inside BATTLEFIELD for %d" % code)
		for wood: Rect2 in terrain.WOODS:
			if wood.size.x <= 0.0 or wood.size.y <= 0.0:
				check(false, "wood ellipse non-positive size for %d" % code)
		if base >= 2:
			check(terrain.lots.size() == terrain.WALLS.size(), "custom lot art kinds match wall count for %d" % code)
			for lot in terrain.lots:
				if int(lot) < 0 or int(lot) >= 24:
					check(false, "lot art index out of range for %d" % code)
		# Online versus uses the same competitive terrain on both seats.
		var duel = Versus.new(0, [0, 0], 99, code, true)
		check(duel.battle.features.WOODS == terrain.WOODS and duel.battle.features.WALLS == terrain.WALLS, "Versus loads comp terrain for %d" % code)
		var d0 = Versus.new(0, [0, 0], 99, code, true)
		var d1 = Versus.new(1, [0, 0], 99, code, true)
		check(d0._previous == d1._previous, "Versus hash consistent across seats for %d" % code)

	# Deterministic from JSON across two loads.
	var a = Features.new(105)
	var b = Features.new(105)
	check(a.WOODS == b.WOODS and a.WALLS == b.WALLS, "JSON competitive terrain deterministic across loads")

	# Standard map rolling still offsets (non-competitive unchanged).
	var std_model = Model.new(77)
	std_model.features = Features.new(2)
	check(std_model.features.map_index == 2, "standard map 2 unchanged index")

	print("comp_maps_check failures: ", failures)
	quit(1 if failures > 0 else 0)

func check_scenery_proportions() -> void:
	var autumn = Features.new(10)
	var entry: Dictionary = Features.read_comp_table()["1"]
	var original: Array = entry.walls[0]
	var crown: Rect2 = autumn.WALLS[0]
	check(is_equal_approx(crown.size.aspect(), Features.AUTUMN_CROWN_SIZE.aspect()), "autumn statue uses source aspect in collision")
	check(is_equal_approx(crown.size.x, float(original[2])) and is_equal_approx(crown.end.y, float(original[1] + original[3])), "autumn statue preserves width and ground contact")
	check(autumn.blocked(crown.get_center()), "autumn statue still blocks movement")
	check(not autumn.blocked(Vector2(crown.get_center().x, crown.position.y - 6)), "open ground above corrected statue is walkable")
	for i in range(1, autumn.WALLS.size()):
		var wall: Rect2 = autumn.WALLS[i]
		check(is_equal_approx(wall.size.aspect(), Features.AUTUMN_WALL_SIZE.aspect() / Features.AUTUMN_WALL_ROWS), "autumn two-row ruin matches source aspect %d" % i)
	var fixture := Rect2(10, 20, 94, 62)
	for source in [Vector2(191, 83), Vector2(42, 91), Vector2(254, 127)]:
		var fitted := Landscape.fit_scenery(fixture, source)
		check(is_equal_approx(fitted.size.aspect(), source.aspect()) and fitted.get_center().is_equal_approx(fixture.get_center()), "sprite fit preserves aspect and center")
		for area in [Rect2(0, 0, 500, 80), Rect2(0, 0, 80, 500), fixture]:
			var groups := Landscape.foliage_bounds(area, source)
			var union: Rect2 = groups[0]
			for group in groups:
				check(is_equal_approx(group.size.aspect(), source.aspect()), "foliage group preserves source aspect")
				union = union.merge(group)
			check(union.get_center().is_equal_approx(area.get_center()), "foliage groups stay centered")
	for style in Buildings.SETS:
		for key in style.slice(0, 3):
			var building := Buildings.bounds(fixture, key)
			var art: Rect2 = Buildings.Slices.RECTS[key]
			check(is_equal_approx(building.size.aspect(), art.size.aspect()), "fort building preserves source aspect: " + key)

func check_scenery_draws() -> void:
	var probe := SceneryProbe.new()
	var oak := OakTrial.new()
	for code in [1, 10, 101, 1001]:
		probe.terrain = custom_fixture(1) if code == 1001 else Features.new(code)
		var original_walls: Array = probe.terrain.WALLS.duplicate()
		var original_woods: Array = probe.terrain.WOODS.duplicate()
		for faction in OakTrial.STYLES:
			oak.select(faction)
			probe.texture_rects.clear()
			oak.detail(probe, probe.terrain, Model.BATTLEFIELD, true)
			check_draw_aspects(probe.texture_rects, "%d %s" % [code, faction])
		check(probe.terrain.WALLS == original_walls and probe.terrain.WOODS == original_woods, "drawing leaves terrain geometry intact: %d" % code)
	var regional := RegionArt.new()
	for base in range(2, 10):
		for code in [base, Features.comp_index(base), 1000+base]:
			probe.terrain = custom_fixture(base) if code>=1000 else Features.new(code)
			var original_walls: Array = probe.terrain.WALLS.duplicate()
			var original_woods: Array = probe.terrain.WOODS.duplicate()
			probe.texture_rects.clear()
			regional.prepare(probe, base - 2)
			regional.woodland(probe, probe.terrain.WOODS)
			if probe.terrain.lots.is_empty():
				regional.settlement(probe, probe.terrain.WALLS)
			else:
				regional.settlement_kinds(probe, probe.terrain.WALLS, probe.terrain.lots)
			check_draw_aspects(probe.texture_rects, str(code))
			check(probe.terrain.WALLS == original_walls and probe.terrain.WOODS == original_woods, "regional drawing preserves geometry: %d" % code)

func custom_fixture(base: int):
	var spec := {"n":"test", "b":base, "w":[[272,150,60,185],[764,354,288,84]],
		"r":[[515,250,108,46]], "k":[1], "l":[Features.REGION_LOT_POOL[posmod(base-2,8)][0]]}
	var terrain = Features.from_spec(spec,1000+base)
	check(Features.base_index(terrain.map_index)==base and terrain.WALLS[0]==Rect2(515,250,108,46), "custom scenery style %d" % base)
	return terrain

func check_draw_aspects(rects: Array, label: String) -> void:
	if rects.is_empty():
		check(false, "no scenery sprites drawn: " + label)
		return
	for pair in rects:
		var target: Rect2 = pair[0]
		var source: Rect2 = pair[1]
		if not is_equal_approx(target.size.abs().aspect(), source.size.aspect()):
			check(false, "distorted scenery %s: %s -> %s" % [label, source, target])
			return
	check(true, "all scenery sprites preserve source aspect: " + label)
