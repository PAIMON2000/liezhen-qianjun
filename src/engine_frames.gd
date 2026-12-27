extends "res://src/unit_motion.gd"

# Portrait-space hub centres and inner radii. Leave the original rims and
# painted carriage visible, particularly on the three decorated gun carts.
const WHEELS = {
	6: [Vector3i(8, 25, 3), Vector3i(24, 25, 3)],
	14: [Vector3i(17, 24, 5)],
	21: [Vector3i(10, 26, 4), Vector3i(26, 27, 3)],
	39: [Vector3i(8, 27, 3), Vector3i(27, 27, 3)],
	55: [Vector3i(7, 25, 4), Vector3i(24, 25, 4)],
	71: [Vector3i(7, 27, 3), Vector3i(27, 27, 3)],
	111: [Vector3i(7, 25, 4), Vector3i(23, 25, 4)],
	119: [Vector3i(8, 25, 4), Vector3i(23, 25, 4)],
}

# The upper assembly extends lower on the left. The two cut heights keep
# each crest on the stationary lower layer throughout the firing sequence.
const SEAMS = {
	14: Vector3i(10, 23, 19),
	21: Vector3i(0, 18, 18),
	55: Vector3i(8, 19, 15),
	111: Vector3i(7, 18, 15),
	119: Vector3i(7, 19, 15),
}

func render(kind: int, frame: int, small: bool) -> void:
	if frame < WALK:
		_roll(kind, frame, small)
	elif frame >= BASH:
		_shove(kind, frame == BASH, small)
	elif kind in SEAMS:
		_recoil(kind, frame - READY, small)
	else:
		_swing(kind, frame - READY, small)

func _point(x: int, y: int) -> Vector2i:
	return Vector2i((Vector2(x, y) * base.get_width() / 32.0).round())

func _roll(kind: int, frame: int, small: bool, push: int = 0) -> void:
	var n = base.get_width()
	var lift = int(frame == 1 or frame == 4)
	var seam = _point(0, 20).y
	# Repeat the joining scanline when the suspended body rides up.
	part(Rect2i(0, 0, n, seam + lift), push if small else 2 * push, -lift)
	part(Rect2i(0, seam, n, n - seam), push, 0)
	for wheel in WHEELS[kind]:
		var hub = _point(wheel.x, wheel.y)
		var accent = base.get_pixelv(hub)
		hub.x += push
		if small:
			# One contrasting pair of pixels stays legible on a 3x3 wheel.
			var glint = Vector2i(Vector2.RIGHT.rotated((frame + 0.25) * TAU / WALK).round())
			box(hub.x + glint.x, hub.y + glint.y, 1, 1, GOLD)
			box(hub.x - glint.x, hub.y - glint.y, 1, 1, WOOD)
			continue
		# A quarter turn closes the loop for four equal spokes.
		var radius: int = wheel.z
		var recess = base.get_pixel(wheel.x + 2, wheel.y - 1).lerp(INK, 0.42)
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if x * x + y * y <= radius * radius:
					box(hub.x + x, hub.y + y, 1, 1, recess)
		for i in 4:
			var angle = (i + float(frame) / WALK) * PI / 2
			var edge = hub + Vector2i((Vector2.RIGHT.rotated(angle) * radius).round())
			line(hub, edge, WOOD, 2)
			line(hub, edge, accent)
		box(hub.x - 1, hub.y - 1, 3, 3, WOOD)
		box(hub.x, hub.y, 1, 1, GOLD)

func _shove(kind: int, impact: bool, small: bool) -> void:
	_roll(kind, 3 if impact else 1, small, int(impact))

func _recoil(kind: int, phase: int, small: bool) -> void:
	var n = base.get_width()
	var seam: Vector3i = SEAMS[kind]
	var rear = _point(seam.x, seam.y)
	var front = _point(seam.x, seam.z)
	var dx: int = [1, -3, -1, 0][phase]
	if small:
		dx = [1, -1, 0, 0][phase]
	if rear.x > 0:
		part(Rect2i(0, rear.y, rear.x, n - rear.y), 0, 0)
		part(Rect2i(0, 0, rear.x, rear.y), dx, 0)
	part(Rect2i(front.x, front.y, n - front.x, n - front.y), 0, 0)
	part(Rect2i(front.x, 0, n - front.x, front.y), dx, 0)

func _swing(kind: int, phase: int, small: bool) -> void:
	var n = base.get_width()
	var cup = kind == 6
	var pivot = _point(16, 14) if cup else _point(17, 8 if kind == 39 else 7)
	var tip: Vector2i
	if cup:
		tip = [_point(3, 12), _point(17, -1), _point(27, 4), _point(10, 2)][phase]
		var back = _point(16, 8)
		part(Rect2i(back, Vector2i(n, pivot.y) - back), 0, 0)
		part(Rect2i(0, pivot.y, n, n - pivot.y), 0, 0)
	else:
		# Keep the original chassis and standard below the moving arm.
		var deck = _point(0, 23 if kind == 39 else 22).y
		part(Rect2i(0, deck, n, n - deck), 0, 0)
		for foot in [_point(10, 22), _point(25, 22), _point(17, 22)]:
			_beam(pivot, foot, small)
		tip = [_point(6, 14), _point(17, -6), _point(28, 1), _point(8, -1)][phase]
		var counter = pivot + Vector2i((Vector2(pivot - tip) * 0.75).round())
		_beam(pivot, counter, small)
		var corner = _point(23, 10 if kind == 39 else 9)
		var size = _point(8, 8)
		var weight = counter + Vector2i(-size.x / 2, 1) - corner
		part(Rect2i(corner, size), weight.x, weight.y)
	_beam(pivot, tip, small)
	box(pivot.x, pivot.y, 1 if small else 2, 1 if small else 2, GOLD)
	if cup:
		if phase == 0:
			var scoop = _point(10, 11)
			part(Rect2i(Vector2i.ZERO, scoop), tip.x - scoop.x / 2, tip.y - scoop.y + 2)
			return
		var rim = [_point(4, 0), _point(4, 0), _point(3, 3), _point(4, -2)][phase]
		line(tip - rim, tip + rim, INK, 2 if small else 4)
		line(tip - rim, tip + rim, GOLD)
		if not small:
			for end in [tip - rim, tip + rim]:
				box(end.x - 1, end.y - 2, 3, 2, WOOD)
	else:
		var drop: Vector2i = [_point(-1, 4), _point(-5, 1), _point(4, 3), _point(-3, 4)][phase]
		line(tip, tip + drop, WOOD, 1 if small else 2)
		if phase == 0:
			var sling = _point(0, 14 if kind == 39 else 13)
			var bag = _point(9, 9)
			part(Rect2i(sling, bag), tip.x - bag.x / 2, tip.y - sling.y)

func _beam(a: Vector2i, b: Vector2i, small: bool) -> void:
	line(a, b, INK, 2 if small else 5)
	line(a, b, WOOD, 1 if small else 3)
	if not small:
		line(a, b, Color("dd9745"))
