extends RefCounted

# Source art is a transparent four-column atlas. Origins follow the painted
# baselines, including the low, wide horizontal strokes of 一 and 二.
const SOURCE := "res://src/round_gold.png"
const ORDER := "第一回合战前指挥二三四五六七八九十零胜负"
const CENTER_X := [151, 426, 699, 975]
const CENTER_Y := [181, 450, 711, 973, 1238]
const CELL := 256
const DIGITS := "零一二三四五六七八九"
var source: Image
var cache := {}

func _init() -> void:
	# Web exports contain an imported texture, fresh native checkouts the PNG.
	source = load(SOURCE).get_image() if ResourceLoader.exists(SOURCE) else Image.load_from_file(SOURCE)
	if source.is_compressed():
		source.decompress()

static func title(n: int) -> String:
	assert(n > 0 and n < 100)
	var tens := floori(n / 10.0)
	var text := DIGITS[tens] if tens > 1 else ""
	if tens > 0: text += "十"
	if n % 10 != 0: text += DIGITS[n % 10]
	return "第" + text + "回合"

func _letter(glyph: String, pixels: int) -> Texture2D:
	var id := ORDER.find(glyph)
	assert(id >= 0)
	var key := Vector2i(id, pixels)
	if not cache.has(key):
		var center := Vector2i(CENTER_X[id % 4], CENTER_Y[floori(id/4.0)])
		var shape := source.get_region(Rect2i(center - Vector2i(128,128), Vector2i(CELL,CELL)))
		shape.fix_alpha_edges()
		shape.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
		cache[key] = ImageTexture.create_from_image(shape)
	return cache[key]

func draw(g, text: String, y: float, factor: float, alpha := 1.0):
	var s: float = g.scale.x
	var side := 20.0 if factor == 1.0 else 19.0 * factor
	if factor == 1.0 and text.length() > 4: side = 17.5
	var pixels := roundi(side * s)
	var base := Vector2(roundf((g.w*s - pixels*text.length())/2.0), roundf(y*s - pixels/2.0))
	for i in text.length():
		var cell := Rect2((base + Vector2(i*pixels, 0))/s, Vector2.ONE*pixels/s)
		g.draw_texture_rect(_letter(text[i], pixels), cell, false, Color(1, 1, 1, alpha))
