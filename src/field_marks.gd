extends RefCounted

# Shared screen-space ink for field overlays. Positions are projected by callers.
const GOLD := Color("e8cb91")
const RED := Color("dc9a87")
const DIM := Color("b5b9ae")
const RANGE_GOLD := Color("ffc448")
const RANGE_RED := Color("ff593b")
const RANGE_SHADOW := Color("301b14")
const RANGE_LIGHT := Color("fff3c4")

static func soft(tint: Color) -> Color:
	return tint.lerp(Color("c4bca4"), 0.25)

static func stroke(g, path: PackedVector2Array, tint: Color, opacity := 0.85) -> void:
	if path.size() < 2: return
	var centers := {}
	for i in range(1, path.size()):
		_pixel_segment(centers, path[i - 1], path[i])
	var highlights := {Vector2i(path[path.size() >> 1].round()) - Vector2i.ONE: true}
	_pixel_mark(g, centers, highlights, tint, opacity)

static func edge(g, a: Vector2, b: Vector2, tint: Color, opacity := 0.85) -> void:
	stroke(g, PackedVector2Array([a, b]), tint, opacity)

static func _pixel_segment(pixels: Dictionary, a: Vector2, b: Vector2) -> void:
	var start := Vector2i(a.round())
	var end := Vector2i(b.round())
	var delta := end - start
	var steps := maxi(absi(delta.x), absi(delta.y))
	for i in range(steps + 1):
		var t := float(i) / maxf(1.0, steps)
		pixels[Vector2i(Vector2(start).lerp(Vector2(end), t).round())] = true

static func _pixel_dashes(pixels: Dictionary, highlights: Dictionary, path: PackedVector2Array) -> void:
	const DASH := 6.0
	const PERIOD := 13.0
	var phase := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var span := a.distance_to(b)
		var dir := a.direction_to(b)
		var distance := 0.0
		while distance < span:
			var lit := phase < DASH
			var remaining := (DASH if lit else PERIOD) - phase
			var stop := minf(distance + remaining, span)
			if lit:
				var start := a + dir * distance
				_pixel_segment(pixels, start, a + dir * stop)
				if phase < 0.001:
					highlights[Vector2i(start.round()) - Vector2i.ONE] = true
			phase = fposmod(phase + stop - distance, PERIOD)
			if absf(phase - DASH) < 0.001: phase = DASH
			if phase > PERIOD - 0.001: phase = 0.0
			distance = stop

# Integer logical pixels share the grid used by the original order arrows.
# Batch the horizontal one-pixel strokes in one draw call per colour.
static func _pixel_ink(g, pixels: Dictionary, tint: Color) -> void:
	var rows := PackedVector2Array()
	for cell: Vector2i in pixels:
		var p := Vector2(cell) + Vector2(0, 0.5)
		rows.append(p)
		rows.append(p + Vector2.RIGHT)
	if not rows.is_empty(): g.draw_multiline(rows, tint, 1.0, false)

static func _pixel_range(g, path: PackedVector2Array, tint: Color, opacity: float, emphasized: bool) -> void:
	var centers := {}
	var highlights := {}
	_pixel_dashes(centers, highlights, path)
	if not emphasized: highlights.clear()
	_pixel_mark(g, centers, highlights, tint, opacity)

static func _pixel_mark(g, centers: Dictionary, highlights: Dictionary, tint: Color, opacity: float) -> void:
	# The original order trail uses a two-pixel coloured core and a dark
	# one-pixel frame. Reuse that structure for the field overlays.
	var core := {}
	var frame := {}
	for cell: Vector2i in centers:
		for y in range(-1, 1):
			for x in range(-1, 1):
				core[cell + Vector2i(x, y)] = true
		for y in range(-2, 2):
			for x in range(-2, 2):
				frame[cell + Vector2i(x, y)] = true
	for cell: Vector2i in core:
		frame.erase(cell)
	_pixel_ink(g, frame, Color(RANGE_SHADOW, opacity))
	_pixel_ink(g, core, Color(tint, opacity))
	if not highlights.is_empty():
		_pixel_ink(g, highlights, Color(RANGE_LIGHT, opacity))

static func dashed_edge(g, a: Vector2, b: Vector2, tint: Color, opacity := 0.65) -> void:
	_pixel_range(g, PackedVector2Array([a, b]), tint, opacity, opacity > 0.65)

static func box_edges(g, box: Rect2, tint: Color, opacity: float, clip: Rect2) -> void:
	var visible := box.intersection(clip)
	if not visible.has_area(): return
	for x in [box.position.x, box.end.x]:
		if x >= clip.position.x and x <= clip.end.x:
			dashed_edge(g, Vector2(x, visible.position.y), Vector2(x, visible.end.y), tint, opacity)
	for y in [box.position.y, box.end.y]:
		if y >= clip.position.y and y <= clip.end.y:
			dashed_edge(g, Vector2(visible.position.x, y), Vector2(visible.end.x, y), tint, opacity)

# Subordinate grid lines stay one logical pixel wide so a tight grid cannot
# turn into a solid dark patch beneath the sprites.
static func grid_line(g, a: Vector2, b: Vector2, tint: Color) -> void:
	var box := Rect2(a.round(), b.round() - a.round()).abs()
	if box.size.x == 0: box.size.x = 1.0
	if box.size.y == 0: box.size.y = 1.0
	g.draw_rect(box, tint)

static func grid(g, lines: PackedVector2Array, tint: Color) -> void:
	for i in range(0, lines.size(), 2):
		grid_line(g, lines[i], lines[i + 1], tint)

static func faded_edge(g, path: PackedVector2Array, tint: Color, focus: Vector2, radius: float, inner: float) -> void:
	var centers := {}
	var highlights := {}
	var box := Rect2(focus - Vector2.ONE * radius, Vector2.ONE * radius * 2)
	var clip := PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])
	for portion in Geometry2D.intersect_polyline_with_polygon(path, clip):
		_pixel_dashes(centers, highlights, portion)
	var bands := [{}, {}, {}]
	for cell: Vector2i in centers:
		var fade := 1.0 - smoothstep(inner, radius, focus.distance_to(Vector2(cell)))
		if fade > 0.08:
			bands[clampi(int(fade * 3), 0, 2)][cell] = true
	for i in bands.size():
		_pixel_mark(g, bands[i], {}, tint, [0.24, 0.45, 0.68][i])

static func ring(g, center: Vector2, radius: float, tint: Color, opacity := 0.85, start := 0.0, sweep := TAU) -> void:
	var path := PackedVector2Array()
	for i in range(49):
		path.append(center + Vector2.from_angle(start + sweep * i / 48.0) * radius)
	_pixel_range(g, path, tint, opacity, opacity > 0.65)

static func guide_arrow(g, start: Vector2, end: Vector2, tint: Color) -> void:
	var direction := start.direction_to(end)
	var base := end - direction * 9.0
	var wing := direction.orthogonal() * 6.0
	dashed_edge(g, start, base, tint, 0.85)
	stroke(g, PackedVector2Array([base + wing, end, base - wing]), tint)

static func disc(g, center: Vector2, radius: int, tint: Color) -> void:
	var p := center.round()
	for y in range(-radius, radius + 1):
		var half := floori(sqrt(maxf(0.0, radius * radius - y * y)))
		g.draw_rect(Rect2(p + Vector2(-half, y), Vector2(half * 2 + 1, 1)), tint)

static func cursor(g, center: Vector2, radius: int) -> void:
	disc(g, center, radius + 1, RANGE_SHADOW)
	disc(g, center, radius, RANGE_LIGHT)

static func range_surface(g, polygon: PackedVector2Array, tint: Color, ready: bool, emphasized: bool, clip := PackedVector2Array()) -> void:
	if polygon.size() < 3: return
	var ink := tint if ready else DIM
	var fill := 0.045 if emphasized else 0.018
	var opacity := 0.94 if emphasized else 0.30
	if not ready: opacity *= 0.65
	var path := polygon.duplicate()
	path.append(path[0])
	var surfaces := [polygon] if clip.is_empty() else Geometry2D.intersect_polygons(polygon, clip)
	for surface in surfaces:
		if surface.size() >= 3:
			g.draw_colored_polygon(surface, Color(ink, fill))
	# Clip the original perimeter only, so viewport edges never become range edges.
	var paths := [path] if clip.is_empty() else Geometry2D.intersect_polyline_with_polygon(path, clip)
	for portion in paths:
		_pixel_range(g, portion, ink, opacity, emphasized)

static func corners(g, box: Rect2, tint: Color, arm: float, opacity := 0.85) -> void:
	var length := minf(arm, minf(box.size.x, box.size.y) * 0.45)
	if length <= 0: return
	for dx in [-1, 1]:
		for dy in [-1, 1]:
			var corner := box.get_center() - Vector2(dx, dy) * box.size / 2
			stroke(g, PackedVector2Array([corner + Vector2(dx * length, 0), corner, corner + Vector2(0, dy * length)]), tint, opacity)

static func footprint(g, box: Rect2, tint: Color, focused: bool) -> void:
	g.draw_rect(box, Color(tint, 0.09 if focused else 0.035))
	box_edges(g, box, tint, 0.26 if focused else 0.12, g.field)
	corners(g, box, tint, 7.0 if focused else 4.5, 0.9 if focused else 0.55)

static func meter(g, box: Rect2, fraction: float, tint: Color) -> void:
	var at := box.position.round()
	var extent := box.size.round().max(Vector2(1, 2))
	g.draw_rect(Rect2(at, extent), RANGE_SHADOW)
	var filled := clampf(roundf(extent.x * fraction), 0, extent.x)
	if filled > 0:
		g.draw_rect(Rect2(at, Vector2(filled, extent.y - 1)), tint)

static func diamond(g, center: Vector2, radius: float, tint: Color, opacity := 0.85) -> void:
	var path := PackedVector2Array([center + Vector2.UP * radius, center + Vector2.RIGHT * radius, center + Vector2.DOWN * radius, center + Vector2.LEFT * radius, center + Vector2.UP * radius])
	stroke(g, path, tint, opacity)
