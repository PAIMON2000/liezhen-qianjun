extends RefCounted

# Small indexed stamps for the static Forest Fort canvas. Keep the light on
# the upper left, like the masonry. Transparent cells leave irregular edges.
const OAK := [
	".......00000.....",
	".....00344330....",
	"....0344454330...",
	"...034554433220..",
	".00334433223320..",
	"0344322344332210.",
	"0455433455432110.",
	"0344333443322320.",
	"03432223222344330",
	"02223321123443320",
	".0234433223332210",
	".034433222222110.",
	"..0223211121100..",
	"...0111006100....",
	"....000.061......",
	".......00610.....",
]
const FIR := [
	"........0........",
	".......040.......",
	".......0320......",
	"......04420......",
	"......043210.....",
	".....0543220.....",
	"....044332210....",
	"....003211000....",
	".....0433220.....",
	"....044332210....",
	"...05443222210...",
	"..043332111110...",
	"..00321322100....",
	"...0443322210....",
	"..054433222210...",
	".04433222122110..",
	"0333211211111110.",
	"0011100110011000.",
	"..000..061.00....",
	".......061.......",
	"......00610......",
]
const LEAVES := [
	["203c35", "284d3e", "386248", "527c48", "79994d", "a0b55c", "715438"],
	["1f3935", "264a40", "325c4b", "447558", "639158", "91ac62", "715438"],
	["383e2b", "53502d", "796332", "a17b39", "c09647", "d9b961", "715438"],
]

static var crowns: Texture2D
static var herbs: Texture2D

static func _init_stamps() -> void:
	var sheet := Image.create(51, 21, false, Image.FORMAT_RGBA8)
	for kind in LEAVES.size():
		var rows: Array = FIR if kind == 1 else OAK
		for y in rows.size():
			for x in 17:
				var cell: String = rows[y][x]
				if cell != ".":
					sheet.set_pixel(kind * 17 + x, y, Color(LEAVES[kind][int(cell)]))
	crowns = ImageTexture.create_from_image(sheet)

	# Scatter groups of bent blades on a reusable transparent tile.
	var tile := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8172
	for i in 34:
		var patch := Vector2i(rng.randi_range(9, 243), rng.randi_range(7, 248))
		for j in rng.randi_range(2, 5):
			var p := patch + Vector2i(rng.randi_range(-9, 9), rng.randi_range(-5, 5))
			tile.fill_rect(Rect2i(p, Vector2i(3, 1)), Color("38533865"))
			tile.set_pixelv(p + Vector2i.UP, Color("b5c67172"))
			if rng.randf() < 0.65:
				tile.set_pixelv(p + Vector2i(2, -1), Color("526e3ec0"))
				tile.set_pixelv(p + Vector2i(3, -2), Color("c4c97780"))
	herbs = ImageTexture.create_from_image(tile)

static func grass(canvas: Node2D, area: Rect2) -> void:
	if herbs == null:
		_init_stamps()
	for y in range(int(area.position.y), int(area.end.y), 768):
		for x in range(int(area.position.x), int(area.end.x), 768):
			canvas.draw_texture_rect(herbs, Rect2(x, y, 768, 768), false)

static func tree(canvas: Node2D, kind: int, point: Vector2, width: float, light: float) -> void:
	var height := 21 if kind == 1 else 16
	var size := Vector2(17, height) * (width / 17.0)
	var target := Rect2((point - size * 0.5).round(), size)
	canvas.draw_texture_rect_region(crowns, target, Rect2(kind * 17, 0, 17, height), Color(light, light, light))
