extends "res://src/unit_frames.gd"

# UnitFrames pose order. The second row is the mirror-match livery.
const Art = preload("res://src/policy_art.gd")
const SPECIAL = {"gaul": "saint", "peacock": "elephant"}
const GIANT_SCALE := 1.44

static func extent_for(special: String, extent: float) -> float:
	return extent * (GIANT_SCALE if special == "elephant" else 1.0)

static func is_actor(fighter: Dictionary) -> bool:
	return fighter.get("special", "") in ["saint", "elephant"]

static func tint_for(special: String) -> Color:
	match special:
		"shadow": return Color(0.75, 0.86, 1.45, 0.72)
		"mirage": return Color(1.36, 1.28, 0.75, 0.55)
	return Color.WHITE

static func draw(g, special: String, at: Vector2, extent: float, left: bool, away: bool, tint: Color, pose: int) -> void:
	var density: float = g.scale.x
	var pixels := Art.Pixels.frame_pixels(extent, density)
	var small := pixels < 20
	var key := Vector4i(int(special == "elephant"), int(away), int(small), pose)
	var cache: Dictionary = g.pixels.actor_poses
	if not cache.has(key):
		var cell := frame_image(special, pose, away, small)
		cache[key] = ImageTexture.create_from_image(cell)
	var corner := (at * density - Vector2.ONE * pixels).round() / density
	var size := Vector2(-1 if left else 1, 1) * 2 * pixels / density
	g.draw_texture_rect(cache[key], Rect2(corner, size), false, tint)

static func portrait(special: String, away: bool) -> Image:
	return Art.picture("peacock" if special == "elephant" else "gaul", 0, away)

static func frame_image(special: String, pose: int, away: bool, small := false) -> Image:
	var cell := Art.sheet(special).get_region(Rect2i(pose * TILE, int(away) * TILE, TILE, TILE))
	if small:
		# At tactical zoom keep the one-pixel device and strong team colour
		# that would disappear in a straight nearest-neighbour reduction.
		cell.generate_mipmaps()
		cell.resize(32, 32, Image.INTERPOLATE_TRILINEAR)
		cell.clear_mipmaps()
		for y in 32:
			for x in 32:
				var c := cell.get_pixel(x, y)
				c.s = minf(c.s * 1.27, 1.0)
				cell.set_pixel(x, y, Color(c, 1) if c.a >= 0.32 else Color.TRANSPARENT)
		# Leave a clear gutter after filtering the finial and the extended tusks.
		for edge in [0, 31]:
			cell.fill_rect(Rect2i(edge, 0, 1, 32), Color.TRANSPARENT)
			cell.fill_rect(Rect2i(0, edge, 32, 1), Color.TRANSPARENT)
	return cell
