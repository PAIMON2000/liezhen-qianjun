extends RefCounted

# Facades rise north of their footprints, like unit sprites.
const INK := Color("252b30")
const STONE_DARK := Color("686565")
const STONE := Color("c7b795")
const STONE_LIGHT := Color("f0dcae")
const WOOD := Color("79543e")
const ROOFS := [
	[Color("783e37"), Color("b95c3e"), Color("e4935c")],
	[Color("394551"), Color("566c7c"), Color("96a5a5")],
	[Color("6d573b"), Color("a07b42"), Color("ceb275")]
]
var canvas: Node2D
var origin := Vector2.ZERO
var pixel := 2.0

func draw(target: Node2D, footprint: Rect2, kind: int) -> void:
	canvas = target
	var center := footprint.get_center()
	var width := footprint.size.x
	var depth := footprint.size.y
	# A continuous low foundation communicates the full blocked courtyard.
	canvas.draw_rect(Rect2(footprint.position + Vector2(6, 6), footprint.size), Color("343c3370"))
	canvas.draw_rect(footprint.grow(-2.0), Color("574d3e"))
	canvas.draw_rect(footprint.grow(-5.0), Color("9c9474"))
	canvas.draw_rect(Rect2(footprint.position + Vector2(5, 5), Vector2(width - 10, depth * 0.28)), Color("b2a489"))
	for x in range(0, int(width - 12), 14):
		canvas.draw_rect(Rect2(footprint.position + Vector2(7 + x, depth - 7), Vector2(10, 3)), Color("746d56"))
	if kind == 2:
		_keep(center, footprint.size)
		return
	if kind == 0:
		# The central watchpost is the smallest compound.
		_place(center + Vector2(-width * 0.17, depth * 0.06), minf(width / 34.0, depth / 22.0))
		_tower(0)
		_place(center + Vector2(width * 0.23, depth * 0.16), width / 43.0)
		_house(2)
		return
	# The back row is painted first, then the principal structure and outbuildings.
	_place(center + Vector2(-width * 0.26, -depth * 0.30), width / 65.0)
	_house(2 if kind == 5 else 0)
	_place(center + Vector2(width * 0.28, -depth * 0.25), width / 66.0)
	_house(1)
	_place(center + Vector2(-width * 0.19, depth * 0.27), width / 47.0)
	match kind:
		3:
			_chapel()
		4:
			_tower(1)
		5:
			_mill()
		_:
			_house(0)
	_place(center + Vector2(width * 0.30, depth * 0.30), width / 63.0)
	_house(2)

func _place(point: Vector2, size: float) -> void:
	origin = point
	pixel = size

func draw_open_shed(target: Node2D, point: Vector2, roof: int) -> void:
	canvas = target
	_place(point, 2.4)
	var colors: Array = ROOFS[roof]
	# Low, open-sided field shelter: the exposed ground is still traversable.
	_box(-9, 2, 20, 5, Color("3f433554"))
	_box(-9, -7, 19, 4, Color("543628"))
	for bale: Vector2i in [Vector2i(3, 0), Vector2i(6, 1), Vector2i(5, -2)]:
		_box(bale.x - 1, bale.y - 1, 6, 5, Color("50382b"))
		_box(bale.x, bale.y, 4, 3, Color("b07736"))
		_box(bale.x, bale.y, 4, 1, Color("edbd61"))
		_box(bale.x + 2, bale.y, 1, 3, WOOD)
	for x in [-9, 0, 9]:
		_box(x, -6, 2, 10, INK)
		_box(x, -5, 1, 9, WOOD)
		_box(x, 3, 2, 2, STONE_DARK)
		_box(x, 3, 1, 1, STONE)
	_box(-10, -7, 21, 1, Color("c58b52"))
	_shape([Vector2(-12,-7),Vector2(-7,-14),Vector2(9,-14),Vector2(13,-7)], INK)
	_shape([Vector2(-10,-8),Vector2(-6,-13),Vector2(8,-13),Vector2(10,-8)], colors[1])
	_shape([Vector2(8,-13),Vector2(11,-8),Vector2(5,-8)], colors[0])
	_box(-7, -14, 16, 1, colors[2])
	_box(-8, -11, 15, 1, colors[0])
	for x in range(-6, 8, 3):
		_box(x, -12, 2, 1, colors[2])
		_box(x - 1, -9, 2, 1, colors[0])

func _box(x: float, y: float, w: float, h: float, ink: Color) -> void:
	canvas.draw_rect(Rect2(origin + Vector2(x, y) * pixel, Vector2(w, h) * pixel), ink)

func _shape(points: Array, ink: Color) -> void:
	var polygon := PackedVector2Array()
	for point: Vector2 in points:
		polygon.append(origin + point * pixel)
	canvas.draw_colored_polygon(polygon, ink)

func _house(roof: int) -> void:
	var colors: Array = ROOFS[roof]
	_box(-11, 0, 26, 9, Color("3f4335a0"))
	# Stone and timber facade with a shaded side.
	_box(-12, -9, 24, 15, INK)
	_box(-11, -8, 17, 13, STONE)
	_box(6, -8, 5, 13, STONE_DARK)
	_box(-11, -6, 22, 2, Color("59463777"))
	_box(-10, -7, 15, 1, STONE_LIGHT)
	for row in 3:
		for x in range(-9 + (row % 2) * 2, 5, 5):
			_box(x, -5 + row * 3, 3, 1, Color("a3967a"))
	_box(7, -5, 3, 1, Color("625c55"))
	_box(8, 0, 3, 1, Color("625c55"))
	_box(-11, 4, 22, 1, WOOD)
	_box(-7, -3, 5, 8, INK)
	_box(-6, -2, 3, 6, WOOD)
	_box(0, -4, 4, 4, INK)
	_box(1, -3, 2, 2, STONE_LIGHT)
	_box(-10, -6, 1, 10, WOOD)
	# The roof silhouette and two planes share a dark one-pixel perimeter.
	_shape([Vector2(-15,-7),Vector2(-6,-21),Vector2(11,-19),Vector2(15,-8),Vector2(10,-6),Vector2(-15,-6)], INK)
	_shape([Vector2(-13,-8),Vector2(-5,-19),Vector2(9,-17),Vector2(6,-8)], colors[1])
	_shape([Vector2(9,-17),Vector2(13,-9),Vector2(7,-8),Vector2(6,-8)], colors[0])
	_box(-5, -19, 14, 1, colors[2])
	for row in 4:
		var row_y := -9 - row * 2
		var left := -11 + row * 2
		for x in range(left, 7, 4):
			_box(x, row_y, 3, 1, colors[2])
			_box(x + 3, row_y - 1, 1, 1, colors[0])
	_box(10, -18, 3, 6, INK)
	_box(11, -18, 1, 5, STONE_DARK)

func _tower(roof: int) -> void:
	var colors: Array = ROOFS[roof]
	_box(-9, 1, 21, 8, Color("3f4335a0"))
	_box(-10, -25, 20, 31, INK)
	_box(-9, -24, 12, 29, STONE)
	_box(3, -24, 6, 29, STONE_DARK)
	_box(-9, -24, 2, 29, STONE_LIGHT)
	for row in 6:
		var y := -22 + row * 4
		for x in range(-7 + row % 2 * 2, 3, 4):
			_box(x, y, 3, 1, Color("958f7d"))
			_box(x + 1, y + 1, 2, 1, STONE_LIGHT)
		_box(4 + row % 2 * 2, y, 3, 1, Color("5c5a52"))
	_box(-9, -23, 18, 1, STONE_DARK)
	_box(-9, -22, 18, 2, Color("57463980"))
	for x in [-8, -2, 5]:
		_box(x, -22, 2, 3, WOOD)
		_box(x, -22, 1, 2, Color("ac8057"))
	_box(-4, -17, 4, 7, INK)
	_box(-3, -16, 2, 4, WOOD)
	_box(-5, -10, 6, 1, STONE_LIGHT)
	_box(-6, -4, 8, 1, STONE_DARK)
	_box(-5, -3, 6, 8, INK)
	_box(-4, -2, 4, 7, WOOD)
	_box(-4, -2, 1, 7, Color("a2764d"))
	_box(-4, 1, 4, 1, INK)
	_box(-6, 5, 8, 1, STONE_DARK)
	_box(-7, 6, 10, 1, STONE_LIGHT)
	_shape([Vector2(-12,-24),Vector2(0,-37),Vector2(12,-24),Vector2(9,-22),Vector2(-10,-22)], INK)
	_shape([Vector2(-10,-25),Vector2(0,-35),Vector2(0,-25)], colors[2])
	_shape([Vector2(0,-35),Vector2(10,-25),Vector2(0,-25)], colors[1])
	for row in 4:
		var roof_y := -27 - row * 2
		var half := 8 - row * 2
		_box(-half, roof_y, half * 2, 1, colors[0])
		if half > 2:
			_box(-half + 1, roof_y - 1, half - 1, 1, colors[2])
			_box(1, roof_y - 1, half - 2, 1, colors[0])
	_box(-1, -39, 3, 5, INK)
	_box(1, -39, 6, 2, colors[0])

func _chapel() -> void:
	_house(1)
	_place(origin + Vector2(-5, -7) * pixel, pixel * 0.63)
	_tower(1)

func _mill() -> void:
	_house(2)
	_place(origin + Vector2(-4, -8) * pixel, pixel * 0.80)
	_tower(0)
	for direction: Vector2 in [Vector2(1,1), Vector2(-1,1), Vector2(-1,-1), Vector2(1,-1)]:
		var a := origin + Vector2(0, -19) * pixel
		var step := direction * pixel
		var side := step.orthogonal()
		canvas.draw_line(a, a + step * 13, INK, pixel * 2)
		var sail := a + side * 1.4
		canvas.draw_line(sail + step * 4, sail + step * 13, INK, pixel * 5)
		canvas.draw_line(sail + step * 4, sail + step * 12, STONE_LIGHT, pixel * 3)
		for i in [6, 9]:
			var rib: Vector2 = sail + step * i
			canvas.draw_line(rib - side, rib + side, WOOD, pixel)
	_box(-2, -21, 5, 5, INK)
	_box(-1, -20, 3, 3, ROOFS[2][2])

func _keep(center: Vector2, extent: Vector2) -> void:
	var size := extent.x / 58.0
	# Four corner turrets and two deep stone halls break up the silhouette.
	for x in [-0.36, 0.36]:
		_place(center + Vector2(extent.x * x, -extent.y * 0.26), size * 0.70)
		_tower(1)
	_place(center + Vector2(0, -extent.y * 0.15), size)
	_house(1)
	_place(center + Vector2(0, extent.y * 0.15), size * 1.05)
	_house(0)
	for x in [-0.36, 0.36]:
		_place(center + Vector2(extent.x * x, extent.y * 0.31), size * 0.70)
		_tower(1)
