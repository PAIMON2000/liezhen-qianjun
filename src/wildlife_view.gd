extends RefCounted

static var atlas: Texture2D
const CELL := Vector2(64, 64)
const FOOT := Vector2(32, 46)
# Measured directly from each native pose (exclusive bottom edge is the hoof line).
const POSE_BOUNDS := [Rect2(18, 24, 28, 22), Rect2(18, 24, 27, 22), Rect2(18, 24, 28, 22)]

static func texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path): return load(path)
	return ImageTexture.create_from_image(Image.load_from_file(path))

static func frame_for(sheep: Dictionary, view_tick: float) -> int:
	if sheep.dead >= 0 or sheep.state != "move":
		return 0
	return 1 + posmod(floori(view_tick * 0.45 + sheep.id), 2)

static func pixel_scale(g, extent: float) -> float:
	var density: float = g.scale.x
	return maxi(4, roundi(extent * density)) / (32.0 * density)

static func screen_foot(g, sheep: Dictionary, view_tick: float, include_shake := true) -> Vector2:
	var fraction := clampf(view_tick - g.game.tick + 1.0, 0.0, 1.0)
	var point: Vector2 = sheep.last.lerp(sheep.pos, fraction)
	var p: Vector2 = g.project(point)
	if include_shake:
		p += g.effects.projectiles.offset(g)
	var density: float = g.scale.x
	return (p * density).round() / density

static func local_bounds(frame: int, scale: float, left: bool) -> Rect2:
	var bounds: Rect2 = POSE_BOUNDS[frame]
	bounds = Rect2((bounds.position - FOOT) * scale, bounds.size * scale)
	if left:
		bounds.position.x = -bounds.end.x
	return bounds

static func screen_bounds(g, sheep: Dictionary) -> Rect2:
	var tick: float = g.camera.render_tick(g)
	var p := screen_foot(g, sheep, tick)
	var extent: float = g.Pixels.FIELD_EXTENT * g._unit_scale()
	var bounds := local_bounds(frame_for(sheep, tick), pixel_scale(g, extent), sheep.left)
	bounds.position += p
	return bounds

static func queue(g, soldiers: Array, view_tick: float, extent: float) -> void:
	if g.game.wildlife.animals.is_empty(): return
	if atlas == null:
		atlas = texture("res://skins/wildlife/sheep_motion.png")
	for sheep in g.game.wildlife.animals:
		var age: float = view_tick - sheep.dead
		if sheep.dead >= 0 and age >= g.game.HZ:
			continue
		# The board already applied its shake offset before queuing all soldiers.
		var p := screen_foot(g, sheep, view_tick, false)
		if not g.field.grow(40).has_point(p):
			continue
		var frame := frame_for(sheep, view_tick)
		var tint := Color.WHITE
		if sheep.dead >= 0:
			tint.a = clampf(1.0 - age / g.game.HZ, 0.0, 1.0)
		elif sheep.hit >= 0:
			tint = Color("eab8a1")
		soldiers.append([0 if sheep.dead >= 0 else 1, p.y, sheep.id,
			paint.bind(g, atlas, frame, p, pixel_scale(g, extent), sheep.left, tint, sheep.dead >= 0)])

static func paint(g, image: Texture2D, frame: int, p: Vector2, scale: float, left: bool, tint: Color, fallen: bool) -> void:
	var stretch := Vector2(-1.0 if left else 1.0, 0.5 if fallen else 1.0)
	# Mirror around the same world hoof point, without shifting the destination rectangle.
	g.draw_set_transform(p, 0.0, stretch)
	g.draw_texture_rect_region(image, Rect2(-FOOT * scale, CELL * scale), Rect2(Vector2(frame * CELL.x, 0), CELL), tint)
	g.draw_set_transform(Vector2.ZERO)

static func pick(g, local: Vector2, best: float) -> int:
	var id := -1
	for sheep in g.game.wildlife.animals:
		if sheep.dead >= 0:
			continue
		var bounds := screen_bounds(g, sheep)
		var distance := local.distance_to(local.clamp(bounds.position, bounds.end))
		if distance < best:
			best = distance
			id = sheep.id
	return id
