extends RefCounted

# Forest Fort's painted surface. All coordinates match FieldFeatures, which
# remains the authority for forest cover and building collision.
const LANES = [
	[Vector2(-1800,496),Vector2(-1450,484),Vector2(-1168,484),Vector2(-868,484),Vector2(-740,340),
		Vector2(-748,136),Vector2(-210,-133),Vector2(96,-74),Vector2(343,75),Vector2(514,202),
		Vector2(608,230),Vector2(735,186),Vector2(842,122),Vector2(1085,-319),Vector2(1520,-110),
		Vector2(2080,44),Vector2(2352,64),Vector2(2640,64),Vector2(3000,-90)],
	[Vector2(-1350,-951),Vector2(-1280,-601),Vector2(-652,-171),Vector2(-210,-133),Vector2(-225,-960)],
	[Vector2(608,230),Vector2(532,282),Vector2(524,420),Vector2(436,520),Vector2(326,857),Vector2(676,872),Vector2(883,1075),Vector2(869,1580)],
	[Vector2(-1680,1500),Vector2(-430,1161),Vector2(0,992),Vector2(326,857)],
	[Vector2(842,122),Vector2(961,302),Vector2(1223,596),Vector2(1618,761),Vector2(1764,1183),Vector2(1894,1580)],
	[Vector2(1618,761),Vector2(2020,396),Vector2(2136,325),Vector2(2136,170),Vector2(2080,44),Vector2(1920,-930)],
	[Vector2(-1174,750), Vector2(-1216,613), Vector2(-1168,484), Vector2(-1184,285), Vector2(-1142,98), Vector2(-1168,-118)],
	[Vector2(-1476,242), Vector2(-1286,192), Vector2(-1168,230), Vector2(-1040,248), Vector2(-873,180), Vector2(-748,208)],
	[Vector2(2402,-355), Vector2(2370,-112), Vector2(2352,64), Vector2(2376,175), Vector2(2340,312), Vector2(2378,496)],
	[Vector2(2140,306), Vector2(2258,326), Vector2(2350,308), Vector2(2490,276), Vector2(2572,346), Vector2(2708,366)]
]
const WIDTHS = [30, 13, 16, 14, 14, 16, 20, 15, 20, 16]
const CROPS = [Vector2(-430,1270),Vector2(-295,1230),Vector2(2140,476),Vector2(1940,150),Vector2(1810,190),Vector2(-327,-322),Vector2(1653,1350)]
const Model = preload("res://src/campaign_model.gd")
const Buildings = preload("res://skins/fort_buildings.gd")
const Foliage = preload("res://skins/fort_foliage.gd")

# Uniformly fit a sprite to its authored area.
static func fit_scenery(area: Rect2, source: Vector2) -> Rect2:
	var factor := minf(area.size.x / source.x, area.size.y / source.y)
	var extent := source * factor
	return Rect2(area.get_center() - extent * 0.5, extent)

# Long or narrow concealment patches use overlapping intact groups.
static func foliage_bounds(area: Rect2, source: Vector2) -> Array[Rect2]:
	var first := fit_scenery(area, source)
	var span := area.size / first.size
	var axis := 0 if span.x > span.y else 1
	var count := 1 if span[axis] <= 1.25 else ceili(span[axis])
	var bounds: Array[Rect2] = []
	if count == 1:
		bounds.append(first)
		return bounds
	for i in count:
		var rect := first
		rect.position[axis] = lerpf(area.position[axis], area.end[axis] - rect.size[axis], float(i) / (count - 1))
		bounds.append(rect)
	return bounds

func paint(canvas, meadow: Texture2D, origin_offset := Vector2.ZERO) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3057
	canvas.draw_texture_rect(meadow, Rect2(Model.BATTLEFIELD.position - origin_offset, Model.BATTLEFIELD.size), false, Color(1.16, 1.18, 0.99))
	# A sunlit clearing behind the opening formations fades to cooler margins.
	var area := Model.BATTLEFIELD
	var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	var shade := Color("244b4538")
	for i in 4:
		var wedge := PackedVector2Array([area.get_center(), corners[i], corners[(i + 1) % 4]])
		canvas.draw_polygon(wedge, PackedColorArray([Color("e1d97736"), shade, shade]))
	Foliage.grass(canvas, area)
	# Understory stays within the existing ellipses; overlapping groves share
	# one ground colour so their junctions have no hard seam.
	for woods: Rect2 in canvas.terrain.WOODS:
		_oval(canvas, woods.get_center(), woods.size * 0.49, Color("486746"))
	for i in LANES.size():
		_road(canvas, LANES[i], WIDTHS[i], rng)
	_doorways(canvas)
	_market_street(canvas, Vector2(-1168, 484), -250, 328, 282)
	_market_street(canvas, Vector2(2352, 64), -138, 268, 166)
	for point: Vector2 in CROPS:
		_field(canvas, point, rng)
	_compass(canvas)
	_woodland(canvas, rng)
	_buildings(canvas, rng)

func _oval(canvas, center: Vector2, radii: Vector2, ink: Color) -> void:
	var points := PackedVector2Array()
	for i in 24:
		var direction := Vector2.from_angle(i * TAU / 24)
		points.append(center + direction * radii)
	canvas.draw_colored_polygon(points, ink)

func _road(canvas, points: Array, width: float, rng: RandomNumberGenerator) -> void:
	var curve := Curve2D.new()
	curve.bake_interval = 10.0
	for i in points.size():
		var tangent: Vector2 = (points[mini(i + 1, points.size() - 1)] - points[maxi(0, i - 1)]) * 0.15
		curve.add_point(points[i], -tangent, tangent)
	var path := curve.get_baked_points()
	canvas.draw_polyline(path, Color("908654"), width * 2.25)
	canvas.draw_polyline(path, Color("a78b59"), width * 1.85)
	canvas.draw_polyline(path, Color("c1a26e"), width * 1.45)
	# Two recessed wheel tracks, with breaks and flecks of grass in the middle.
	for i in range(1, path.size()):
		var point := path[i]
		var side := point.direction_to(path[i - 1]).orthogonal()
		for direction in [-1, 1]:
			var verge: Vector2 = (point + side * direction * rng.randf_range(0.74, 1.2) * width).snapped(Vector2(3, 3))
			var turf := Color("849356") if rng.randf() < 0.6 else Color("b69b61")
			canvas.draw_rect(Rect2(verge - Vector2(3, 3), Vector2(rng.randi_range(2, 4) * 3, 6)), turf)
			if rng.randf() < 0.20:
				continue
			var offset: Vector2 = side * direction * (width * 0.32 + rng.randf_range(-1.0, 1.0))
			canvas.draw_line(path[i - 1] + offset, point + offset, Color("a48658"), 2.6)
		if i % 2 == 0 or rng.randf() < 0.2:
			var patch := (point + side * rng.randf_range(-width, width)).snapped(Vector2(4, 4))
			var color := Color("95834e") if i % 2 == 0 else Color("d3b780")
			canvas.draw_rect(Rect2(patch, Vector2(6, 4)), color)

func _doorways(canvas) -> void:
	if canvas.terrain.map_index != 1:
		return
	# Only the approach is painted here. A doorway never creates a new path
	# through a blocked lot. South-facing rows connect by side alleys.
	var rng := RandomNumberGenerator.new()
	rng.seed = 506
	_road(canvas, [Vector2(-1560,484), Vector2(-1526,600), Vector2(-1484,693), Vector2(-1330,593), Vector2(-1216,613)], 11, rng)
	_road(canvas, [Vector2(-1216,613), Vector2(-1132,718), Vector2(-998,723), Vector2(-948,616), Vector2(-985,484)], 9, rng)
	_road(canvas, [Vector2(2306,504), Vector2(2378,496), Vector2(2502,465)], 10, rng)
	_road(canvas, [Vector2(2022,-184), Vector2(2146,-176), Vector2(2228,-132), Vector2(2370,-129)], 9, rng)
	_road(canvas, [Vector2(2500,-182), Vector2(2653,-161), Vector2(2658,-46), Vector2(2608,64)], 10, rng)
	# Shared junctions break up the repeated pattern of one spur per house.
	# Order follows the outlying lots in FieldFeatures.FORT_WALLS.
	var junctions := [
		Vector2(-1348,198), Vector2(-1286,192), Vector2(-1040,248), Vector2(-873,180),
		Vector2(-1328,484), Vector2(-1174,393), Vector2(-1112,484),
		Vector2(-1484,693), Vector2(-1484,693), Vector2(-1174,750),
		Vector2(-998,723), Vector2(-958,662),
		Vector2(2228,-132), Vector2(2272,-130), Vector2(2653,-161),
		Vector2(2295,64), Vector2(2658,-46),
		Vector2(2258,326), Vector2(2490,276), Vector2(2572,346),
		Vector2(2306,504), Vector2(2502,465),
	]
	for i in range(10, mini(canvas.terrain.WALLS.size(), 10 + junctions.size())):
		var lot: Rect2 = canvas.terrain.WALLS[i]
		var door := Vector2(lot.get_center().x, lot.end.y)
		var junction: Vector2 = junctions[i - 10]
		var bend := door.lerp(junction, 0.46) + Vector2(rng.randf_range(-8, 8), 12)
		if junction.y < door.y:
			bend = Vector2(lot.end.x + 22, door.y + 14)
		var yard := door + Vector2(0, -lot.size.y * 0.28)
		_oval(canvas, yard, lot.size * Vector2(0.74, 0.68), Color("938453ae"))
		_oval(canvas, yard, lot.size * Vector2(0.61, 0.57), Color("a48b59"))
		_road(canvas, [door, bend, junction], rng.randf_range(7, 10), rng)
		# Small garden shrubs at the corners leave the lanes unobstructed.
		var side := -1 if rng.randf() < 0.5 else 1
		var corner := door + Vector2(lot.size.x * 0.55 * side, rng.randf_range(-32, -6))
		for j in rng.randi_range(0, 5):
			var shrub := corner + Vector2(rng.randf_range(-10, 10), j * 8 - 9)
			Foliage.tree(canvas, 0, shrub, rng.randf_range(16, 32), rng.randf_range(0.91, 1.09))
		for j in 20:
			var spot := yard + Vector2.from_angle(rng.randf() * TAU) * lot.size * rng.randf_range(0.56, 0.78)
			var ink := Color("859353") if j % 3 else Color("bfa475")
			canvas.draw_rect(Rect2(spot.snapped(Vector2(3, 3)), Vector2(9, 5)), ink)

func _market_street(canvas, crossroad: Vector2, left: int, right: int, gate: int) -> void:
	# Staggered paving and a short apron from the high street to the keep.
	var paving := RandomNumberGenerator.new()
	paving.seed = 932
	for row in range(-6, 3):
		var start := left if row >= -2 else gate - 23
		var stop := right if row >= -2 else gate + 23
		for x in range(start, stop, 12):
			var at := crossroad + Vector2(x + 6 * (row & 1), row * 10 - 5)
			var stone := Color("c5ac82").darkened(paving.randf_range(0.0, 0.16))
			canvas.draw_rect(Rect2(at, Vector2(11, 9)), stone)

func _field(canvas, point: Vector2, rng: RandomNumberGenerator) -> void:
	var dir := Vector2.from_angle(-0.24 + sin(point.y * 0.005) * 0.16)
	var side := dir.orthogonal()
	var rows := rng.randi_range(5, 7)
	for i in range(-rows, rows + 1):
		var p := point + side * i * 8
		var half := 63.0 - absf(i) * 2.0
		canvas.draw_line(p - dir * half, p + dir * half, Color("8e7850"), 7.0)
		canvas.draw_line(p - dir * half, p + dir * half, Color("a69b60"), 4.0)
		for j in range(-int(half), int(half), 8):
			var at := p + dir * j
			canvas.draw_line(at, at - side * 3, Color("c1ae74"), 2.5)

func _compass(canvas) -> void:
	var center := Model.BOARD.get_center()
	var ink := Color("b4b79b65")
	for radius in [45, 49]:
		canvas.draw_arc(center, radius, 0, TAU, 48, ink, 1.8)
	for i in 8:
		var direction := Vector2.from_angle(i * TAU / 8)
		var perpendicular := direction.orthogonal() * 4.5
		var tip := center + direction * (39.0 if i % 2 == 0 else 24.0)
		canvas.draw_colored_polygon(PackedVector2Array([center + perpendicular, tip, center - perpendicular]), ink)

func _woodland(canvas, rng: RandomNumberGenerator) -> void:
	rng.seed = 601
	var trees: Array = []
	for woods: Rect2 in canvas.terrain.WOODS:
		var center := woods.get_center()
		var pine := center.y < -300 or center.x < -900 or center.x > 2110
		for j in int(woods.get_area() / 1560) + 3:
			var angle := rng.randf() * TAU
			var distance := sqrt(rng.randf())
			var point := center + Vector2.from_angle(angle) * distance * (woods.size - Vector2(24, 24)) * 0.5
			var width := rng.randf_range(52, 86) * (1.0 - 0.24 * distance)
			var kind := 1 if pine else 0
			if rng.randf() < 0.24:
				kind = 0 if pine else 1
			if not pine and rng.randf() < 0.07:
				kind = 2
			trees.append([point, width, kind])
		# Small, low crowns mark the actual edge without obscuring the clearing.
		var count := int(woods.size.length() / 20)
		for j in count:
			var angle := (j + rng.randf_range(0.2, 0.8)) * TAU / count
			var point := center + Vector2.from_angle(angle) * woods.size * rng.randf_range(0.44, 0.50)
			trees.append([point, rng.randf_range(23, 41), 0])
	trees.sort_custom(func(a, b): return a[0].y < b[0].y)
	for tree in trees:
		var point: Vector2 = tree[0]
		var width: float = tree[1]
		canvas.draw_circle(point + Vector2(6, 7), width * 0.46, Color("233f3885"))
	for tree in trees:
		Foliage.tree(canvas, tree[2], tree[0], tree[1], rng.randf_range(0.84, 1.06))

func _buildings(canvas, rng: RandomNumberGenerator) -> void:
	var buildings := Buildings.new()
	# Open field shelters are decorative, unlike the walled farmsteads below.
	for i in CROPS.size():
		var point: Vector2 = CROPS[i] + Vector2(78 if i % 2 == 0 else -76, -68)
		if not canvas.terrain.forest(point) and not canvas.terrain.blocked(point):
			buildings.draw_open_shed(canvas, point, 2 if i % 2 == 0 else 0)
	for i in canvas.terrain.WALLS.size():
		var wall: Rect2 = canvas.terrain.WALLS[i]
		var center := wall.get_center()
		# Earth and stone footing anchors each hamlet around its real footprint.
		var footing := center + Vector2(0, wall.size.y * 0.2)
		var outline := PackedVector2Array()
		for j in 24:
			var direction := Vector2.from_angle(j * TAU / 24)
			outline.append(footing + direction * wall.size * Vector2(0.62, 0.43) * rng.randf_range(0.90, 1.08))
		canvas.draw_colored_polygon(outline, Color("948652"))
		_oval(canvas, footing, wall.size * Vector2(0.51, 0.34), Color("b19a66"))
		for j in 28:
			var direction := Vector2.from_angle(rng.randf() * TAU)
			var p := footing + direction * wall.size * Vector2(0.68, 0.46) * rng.randf_range(0.76, 1.0)
			var ink := Color("6f7958") if j % 3 else Color("a69976")
			canvas.draw_rect(Rect2(p.snapped(Vector2(4, 4)), Vector2(6, 4)), ink)
		_oval(canvas, center + Vector2(9, wall.size.y * 0.28), wall.size * Vector2(0.51, 0.26), Color("433e32a0"))
		buildings.draw(canvas, wall, canvas.terrain.houses[i])
