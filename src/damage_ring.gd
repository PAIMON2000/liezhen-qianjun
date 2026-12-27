extends RefCounted

# Original pixel artwork at ten native radii. The colored centerline of each
# tile is its nominal radius; the extra two pixels only hold the outline.
const PATH := "res://src/damage_ring.png"
const RADII := [3, 5, 7, 9, 12, 16, 22, 30, 42, 60]
const TILE := 128
static var atlas: Texture2D

static func texture() -> Texture2D:
	if atlas == null:
		atlas = load(PATH) if ResourceLoader.exists(PATH) else ImageTexture.create_from_image(Image.load_from_file(PATH))
	return atlas

static func draw(g, point: Vector2, radius: float, alpha: float) -> void:
	if radius <= 0.0 or alpha <= 0.0: return
	var pixels: float = radius * g.scale.x
	var index := 0
	for i in range(1, RADII.size()):
		if absf(RADII[i] - pixels) < absf(RADII[index] - pixels): index = i
	var art_radius: int = RADII[index]
	var extent := 2 * art_radius + 5
	var source := Rect2(index * TILE, 0, extent, extent)
	var size := Vector2.ONE * extent * radius / art_radius
	g.draw_texture_rect_region(texture(), Rect2(point - size * 0.5, size), source, Color(1, 1, 1, alpha))
