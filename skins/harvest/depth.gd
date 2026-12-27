extends RefCounted

# Screen-space sprites for a single battle frame. The renderer only passes
# living soldiers after applying its own visibility and camera filters.
const FADE_IN := 0.15
const RESTORE := 0.24
const COVER_ALPHA := 0.34
const Pixels = preload("res://src/pixel_units.gd")
var concealed_tint := Color(0.89, 1.0, 0.94, 0.86)

class Prop:
	var id: int
	var texture: Texture2D
	var mask: BitMap
	var area: Rect2
	var tint: Color
	var upper_ratio: float
	var blocked := false

	func overlaps(body: Rect2) -> bool:
		var upper := Rect2(area.position, area.size * Vector2(1, upper_ratio))
		var overlap := upper.intersection(body)
		if not overlap.has_area():
			return false
		# Ignore transparent space between the blades and around broken rails.
		for y in [0.18, 0.5, 0.82]:
			for x in [0.18, 0.5, 0.82]:
				var sample := overlap.position + overlap.size * Vector2(x, y)
				var uv := (sample - area.position) / area.size
				if mask.get_bitv(Vector2i(uv * texture.get_size())):
					return true
		return false

	func paint(canvas, opacity: float) -> void:
		if opacity >= 1.0 or upper_ratio >= 1.0:
			canvas.draw_texture_rect(texture, area, false, Color(tint, tint.a * opacity))
			return
		# Blend over the last eight source rows above the solid stone base.
		var base := roundi(upper_ratio * texture.get_height())
		var transition := mini(8, base)
		_band(canvas, 0, base - transition, opacity)
		for row in range(base - transition, base, 2):
			var weight := 1.0 - float(base - row) / (transition + 1.0)
			_band(canvas, row, mini(row + 2, base), lerpf(opacity, 1.0, weight))
		_band(canvas, base, texture.get_height(), 1.0)

	func _band(canvas, first: int, end: int, alpha: float) -> void:
		var scale_y := area.size.y / texture.get_height()
		var part := Rect2(area.position.x, area.position.y + first * scale_y, area.size.x, (end - first) * scale_y)
		var pixels := Rect2(0, first, texture.get_width(), end - first)
		canvas.draw_texture_rect_region(texture, part, pixels, Color(tint, tint.a * alpha))

class Crop:
	var texture: Texture2D
	var area: Rect2
	var source: Rect2
	var tint: Color

	func paint_tips(canvas, region: Rect2) -> void:
		# Take the tapered tips from the same wind pose. Only the lower legs
		# are overdrawn, and the fragment never crosses the plot boundary.
		var scale_xy := source.size / area.size
		var uv := Rect2(source.position, region.size * scale_xy)
		uv.position.x += (region.position.x - area.position.x) * scale_xy.x
		canvas.draw_texture_rect_region(texture, region, uv, Color(tint, 0.78))

var props: Array[Prop] = []
var crops: Array[Crop] = []
var opacity := {}
var masks := {}
var last_tick := -1.0
var battle_id := 0
var covered_feet := 0
# The full map can contain hundreds of clumps. At wide zoom only test
# objects in the soldier's horizontal strip, padded for the body height.
const STRIP := 64.0
var prop_strips := {}
var crop_strips := {}
const EMPTY := []

func _index(strips: Dictionary, item) -> void:
	var area: Rect2 = item.area
	for y in range(floori(area.position.y/STRIP)-1,floori(area.end.y/STRIP)+2):
		if not strips.has(y): strips[y] = []
		strips[y].append(item)

func begin(sim_id: int) -> void:
	props.clear()
	crops.clear()
	prop_strips.clear()
	crop_strips.clear()
	covered_feet = 0
	if sim_id != battle_id:
		battle_id = sim_id
		opacity.clear()
		last_tick = -1.0

func add_prop(id: int, texture: Texture2D, area: Rect2, tint: Color, upper_ratio := 1.0) -> void:
	var prop := Prop.new()
	prop.id = id
	prop.texture = texture
	prop.mask = masks[texture]
	prop.area = area
	prop.tint = tint
	prop.upper_ratio = upper_ratio
	props.append(prop)
	_index(prop_strips,prop)

func add_crop(texture: Texture2D, area: Rect2, source: Rect2, tint: Color) -> void:
	var crop := Crop.new()
	crop.texture = texture
	crop.area = area
	crop.source = source
	crop.tint = tint
	crops.append(crop)
	_index(crop_strips,crop)

func place_unit(g, queue: Array, at: Vector2, kind: int, extent: float, id: int) -> float:
	var density: float = g.scale.x
	var pixels := maxi(4, roundi(extent * density))
	var foot := ((at * density).round() + Pixels.foot_offset(kind, pixels).round()) / density
	var height := pixels / density
	var body := Rect2(foot - Vector2(0.38, 1.0) * height, Vector2(0.76, 1.0) * height)
	var strip := floori(foot.y/STRIP)
	var nearby_props: Array = prop_strips.get(strip,EMPTY) if height<=STRIP else props
	for prop: Prop in nearby_props:
		if not prop.blocked and foot.y < prop.area.end.y and prop.area.intersects(body):
			prop.blocked = prop.overlaps(body)
	var legs := Rect2(foot - Vector2(0.47, 0.39) * height, Vector2(0.94, 0.43) * height)
	var nearby_crops: Array = crop_strips.get(strip,EMPTY) if height<=STRIP else crops
	for crop: Crop in nearby_crops:
		var region := legs.intersection(crop.area)
		if region.has_area():
			queue.append([1, foot.y + 0.01, id, crop.paint_tips.bind(g, region)])
			covered_feet += 1
	return foot.y

func queue_props(g, queue: Array, view_tick: float) -> void:
	var reset := last_tick < 0 or view_tick < last_tick
	var seconds: float = (view_tick - last_tick) / g.game.HZ
	last_tick = view_tick
	var previous := opacity
	opacity = {}
	for prop in props:
		var target := COVER_ALPHA if prop.blocked else 1.0
		var alpha := target
		if not reset and previous.has(prop.id):
			var duration := FADE_IN if prop.blocked else RESTORE
			alpha = move_toward(previous[prop.id], target, seconds * (1.0 - COVER_ALPHA) / duration)
		opacity[prop.id] = alpha
		queue.append([1, prop.area.end.y, -1 - prop.id, prop.paint.bind(g, alpha)])
