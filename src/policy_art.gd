extends RefCounted

# Sheet layout is baked in art_preview/unit-motion/studies/policy-r1/bake.py.
const IDS = ["gaul", "rhine", "zhendan", "fusang", "victoria", "north_sea",
	"tsardom", "khanate", "sultanate", "byzantium", "peacock", "pharaoh",
	"jade", "crowns", "coast", "holy_see"]
const Pixels = preload("res://src/pixel_units.gd")
const SITE_KEYS = ["victoria", "rhine", "crowns", "north_sea", "pharaoh", "holy_see", "jade"]
static var _sheets := {}
static var _cache := {}

static func sheet(key: String) -> Image:
	if not _sheets.has(key):
		var path := "res://src/policy_pixels/%s.png" % key
		# Source checkouts may be run before the editor imports the new artwork.
		_sheets[key] = load(path).get_image() if ResourceLoader.exists(path) else Image.load_from_file(path)
	return _sheets[key]

static func texture(id: String, slot: int, away := false, wings := 0) -> Texture2D:
	var key = id + str(slot) + ("_away" if away else "") + str(wings)
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(picture(id, slot, away, wings))
	return _cache[key]

static func picture(id: String, slot: int, away := false, wings := 0) -> Image:
	if slot >= 3:
		return sheet("walls").get_region(Rect2i((slot - 3) * 32, int(away) * 48, 32, 48))
	var row := IDS.find(id)
	if row < 0:
		return Image.create(32, 32, false, Image.FORMAT_RGBA8)
	if slot == 0:
		if id in SITE_KEYS:
			return _entity_icon(site_picture(id, away, 0))
		if id in ["gaul", "peacock"]:
			var actor := "saint" if id == "gaul" else "elephant"
			return _entity_icon(sheet(actor).get_region(Rect2i(12 * 64, int(away) * 64, 64, 64)))
	var col := 2 + wings if id == "byzantium" and slot == 0 and wings > 0 else slot
	var icon := sheet("cards").get_region(Rect2i(col * 32, (row + int(away) * IDS.size()) * 32, 32, 32))
	# Retain the approved objects. Only replace their outdated insignia.
	if slot == 2 and id == "byzantium":
		_motif(icon, id, Rect2i(10, 8, 12, 17), away)
	elif slot == 2 and id == "pharaoh":
		_motif(icon, id, Rect2i(10, 10, 12, 12), away)
	elif slot == 2 and id == "zhendan":
		_motif(icon, id, Rect2i(10, 7, 12, 14), away)
	return icon

static func _entity_icon(cell: Image) -> Image:
	var bounds := cell.get_used_rect()
	var icon := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	if not bounds.has_area():
		return icon
	var cut := cell.get_region(bounds)
	var ratio := 30.0 / maxi(bounds.size.x, bounds.size.y)
	var size := (Vector2(bounds.size) * ratio).round()
	cut.resize(maxi(1, int(size.x)), maxi(1, int(size.y)), Image.INTERPOLATE_NEAREST)
	icon.blit_rect(cut, Rect2i(Vector2i.ZERO, cut.get_size()), (Vector2i(32, 32) - cut.get_size()) / 2)
	return icon

static func _motif(cell: Image, id: String, area: Rect2i, away: bool, stone := false) -> void:
	var nation := IDS.find(id)
	var palette: Array = Pixels.AWAY[nation] if away else Pixels.HOME[nation]
	var fabric := Color(palette[1]).lerp(Color("65503e"), 0.26)
	var thread := Color("e6c48b") if fabric.v < 0.65 else Color("38283a")
	if stone:
		thread = Color(palette[0]).lerp(Color("49343b"), 0.22)
		fabric = Color("c5a16c")
	var symbol: Array = Pixels.MOTIFS[nation]
	var edge := mini(area.size.x, area.size.y)
	var inset := (area.size - Vector2i(edge, edge)) / 2
	for y in area.size.y:
		for x in area.size.x:
			var point := area.position + Vector2i(x, y)
			var old := cell.get_pixelv(point)
			if old.a < 0.5:
				continue
			var paint := fabric.darkened(0.12 * float(x) / maxf(1, area.size.x - 1))
			var hue_gap := absf(wrapf(old.h - fabric.h + 0.5, 0.0, 1.0) - 0.5)
			if hue_gap < 0.09 and absf(old.v - fabric.v) < 0.24 and old.s > 0.20:
				paint = old
			var local := Vector2i(x, y) - inset
			if local.x >= 0 and local.y >= 0 and local.x < edge and local.y < edge:
				var mx := local.x * symbol.size() / edge
				var my := local.y * symbol.size() / edge
				if symbol[my][mx] == "#":
					paint = thread
			cell.set_pixelv(point, paint)

static func _cloth_livery(cell: Image, id: String, area: Rect2i) -> void:
	# In mirror games change the fabric, not the masonry, wood or vegetation.
	var nation := IDS.find(id)
	var source := Color(Pixels.HOME[nation][1])
	var target := Color(Pixels.AWAY[nation][1]).lerp(Color("625047"), 0.25)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var color := cell.get_pixel(x, y)
			var hue_gap := absf(wrapf(color.h - source.h + 0.5, 0.0, 1.0) - 0.5)
			if color.a < 0.5 or color.s < 0.34 or hue_gap > 0.13:
				continue
			var value := clampf(color.v * target.v / maxf(0.35, source.v), 0.10, 0.95)
			cell.set_pixel(x, y, Color.from_hsv(target.h, minf(color.s, target.s), value, color.a))

static func site_picture(id: String, away: bool, phase: int) -> Image:
	var row := SITE_KEYS.find(id)
	var cell := sheet("sites").get_region(Rect2i(phase * 64, row * 64, 64, 64))
	if away:
		match id:
			"victoria":
				_cloth_livery(cell, id, Rect2i(30, 3, 19, 17))
			"rhine":
				_cloth_livery(cell, id, Rect2i(16, 8, 42, 17))
			"crowns":
				_cloth_livery(cell, id, Rect2i(14, 19, 40, 14))
			"north_sea":
				_cloth_livery(cell, id, Rect2i(19, 15, 26, 35))
			"pharaoh":
				_cloth_livery(cell, id, Rect2i(26, 9, 13, 39))
			"holy_see":
				_cloth_livery(cell, id, Rect2i(12, 35, 9, 18))
				_cloth_livery(cell, id, Rect2i(44, 35, 9, 18))
	match id:
		"rhine":
			_motif(cell, id, Rect2i(29, 31, 10, 10), away)
		"crowns":
			_motif(cell, id, Rect2i(16, 22, 7, 9), away)
			_motif(cell, id, Rect2i(28, 22, 6, 9), away)
		"north_sea":
			_motif(cell, id, Rect2i(22, 19, 19, 23), away)
		"pharaoh":
			_motif(cell, id, Rect2i(28, 17, 9, 10), away, true)
			_motif(cell, id, Rect2i(28, 30, 9, 10), away, true)
		"holy_see":
			# Keep the existing pavilion and roof. Use a plain brass cap in
			# place of the old radiating finial.
			cell.fill_rect(Rect2i(24, 0, 16, 13), Color.TRANSPARENT)
			cell.fill_rect(Rect2i(31, 10, 3, 3), Color("c69a55"))
			cell.fill_rect(Rect2i(30, 12, 5, 2), Color("79553c"))
			_motif(cell, id, Rect2i(13, 37, 7, 10), away)
			_motif(cell, id, Rect2i(45, 37, 7, 10), away)
	return cell

static func draw(g, id: String, slot: int, rect: Rect2, tint: Color = Color.WHITE, away := false) -> void:
	var size = Vector2.ONE * minf(rect.size.x, rect.size.y)
	g.draw_texture_rect(texture(id, slot, away), Rect2(rect.get_center() - size / 2, size), false, tint)

# Fill the entire deployment rectangle. No outline or padding at north/south
# edges, so touching sections form a single continuous length of wall.
static func wall(g, rect: Rect2, tint: Color = Color.WHITE, away := false, gate := true) -> void:
	g.draw_texture_rect(texture("zhendan", 3 if gate else 4, away), rect, false, tint)
