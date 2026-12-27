extends RefCounted

# One mask per silhouette. The field, recruitment tray and book share the same key.
const MARKS := ["guard", "blade", "pike", "archer", "rider", "crossbow", "catapult", "cannon", "militia", "halberd", "greatsword", "landsknecht", "imperial", "reiter", "thrower", "knight", "chariot", "elephant", "twin", "axe", "longbow", "glaive", "spark", "lancer", "claw", "star", "horsebow", "concealed", "routed", "shaken", "charge", "brace"]
const PATH := "res://src/unit_marks.png"
# Shared troop types use a second, recognizable silhouette when two appear
# together in the same eight-slot roster.
const SPECIAL = {
	"paladin": "knight", "boyar": "knight", "keshig": "knight", "mamluk": "knight",
	"cataphract": "knight", "condottiere": "knight", "holy_knight": "knight",
	"chariot": "chariot", "sun_chariot": "chariot", "elephant": "elephant",
	"sohei": "glaive", "shinobi": "star", "royalbow": "longbow",
	"teppo": "spark", "streltsy": "spark", "arquebus": "spark", "marine_gun": "spark",
	"basilica": "longbow", "eagle_bow": "longbow", "berserker": "twin",
	"twin_saber": "twin", "twin_talwar": "twin", "dane": "axe", "bear": "claw",
	"berdysh": "axe", "varangian": "axe", "horus": "axe", "jaguar": "claw",
	"steppe_lance": "lancer", "mangudai": "horsebow", "palace": "imperial"
}

static var _cache: Dictionary = {}
static var _atlas: Image

static func key(unit: Dictionary) -> String:
	var category: String = unit.get("type", unit.id)
	return SPECIAL.get(unit.id, "crossbow" if category == "burgher" else category)

static func _texture(mark: String) -> Texture2D:
	if not _cache.has(mark):
		if _atlas == null:
			_atlas = load(PATH).get_image() if ResourceLoader.exists(PATH) else Image.load_from_file(PATH)
		var index := MARKS.find(mark)
		if index < 0: index = MARKS.find("militia")
		_cache[mark] = ImageTexture.create_from_image(_atlas.get_region(Rect2i(index * 16, 0, 16, 16)))
	return _cache[mark]

static func draw_mark(g: CanvasItem, rect: Rect2, mark: String, ink: Color) -> void:
	if not rect.has_area(): return
	var size := Vector2.ONE * floorf(minf(rect.size.x, rect.size.y))
	g.draw_texture_rect(_texture(mark), Rect2((rect.get_center() - size * 0.5).round(), size), false, ink)

static func draw(g: CanvasItem, rect: Rect2, unit: Dictionary, ink: Color) -> void:
	draw_mark(g, rect, key(unit), ink)
