extends RefCounted

# Coordinates inside a pose are relative to the top left of the unpadded portrait.
# The caller supplies either the detailed portrait or its tactical equivalent.
const PAD = Vector2i(16, 16)
const TILE = 64
const WALK = 6
const READY = 6
const STRIKE = 7
const BASH = 10
const IDLE = 12
const HURT = 14
const BLOCK = 15
const FALL = 16
const FRAMES = 19
const INK = Color("171322")
const SHADE = Color("44364d")
const STEEL = Color("b5bdd6")
const WHITE = Color("fff8dc")
const WOOD = Color("965434")
const GOLD = Color("ffbd55")
const DUST = Color("ffd99399")
const STEP = [-4, -2, 2, 4, 2, -2]
const LIFT = [0, 3, 2, 0, 0, 0]

var tile: Image
var base: Image

func box(x: int, y: int, w: int, h: int, c: Color) -> void:
	tile.fill_rect(Rect2i(PAD + Vector2i(x, y), Vector2i(w, h)), c)

func line(a: Vector2i, b: Vector2i, c: Color, width: int = 1) -> void:
	var n = maxi(1, maxi(absi(a.x - b.x), absi(a.y - b.y)))
	for i in n + 1:
		var p = Vector2i(Vector2(a).lerp(Vector2(b), float(i) / n).round())
		box(p.x - width / 2, p.y - width / 2, width, width, c)

func part(rect: Rect2i, dx: int, dy: int) -> void:
	tile.blend_rect(base, rect, PAD + rect.position + Vector2i(dx, dy))
