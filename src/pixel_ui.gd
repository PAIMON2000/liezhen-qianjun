extends RefCounted

const Art = preload("res://src/interface_art.gd")

# platform draws its own menu above the game. Reserve the same space in the
# 640 × 360 logical canvas on all platforms, including native previews.
const CORNER_SIZE = Vector2(150, 56)
const CONTENT_WIDTH := 520.0

static func content_bounds(screen_width: float, screen_height: float = 0.0) -> Rect2:
	var width := minf(CONTENT_WIDTH, screen_width - 24.0)
	return Rect2((screen_width - width) * 0.5, 0, width, screen_height)

static func header_end(screen_width: float, content_end: float) -> float:
	return minf(content_end, screen_width - CORNER_SIZE.x)

# All ornament is drawn inside the supplied bounds. Presses only change colour.
const INK = Color("142a34")
const BG = Color("142c36")
const PANEL = Color("203f49")
const EDGE = Color("64818a")
const SLATE = Color("2c505b")
const LIGHT = Color("f6e9d0")
const BRASS = Color("d5b585")
const GOLD = Color("f3c37e")
const AQUA = Color("a5df9b")
const DIM = Color("c0ccbf")
const SERIF = ["STZhongsong", "Songti SC", "Noto Serif CJK SC", "SimSun"]
# Keep historical ownership IDs. The art faction is independent of both teams.
const SKINS = [
	{"id": "mist", "action": Color("f4b650"), "paper": Color("f0dfbf"), "wood": Color("98653f"),
		"name": "橡泉铁骑", "art": "oak", "place": "灰冠古道", "glow": Color("f77519"),
		"motif": "pve", "bg": Color("101725"), "panel": Color("18243d"),
		"button": Color("243556"), "edge": Color("80745e"), "trim": Color("bba77f"), "accent": Color("ffe3af"), "cloth": Color("19263f")},
	{"id": "frost", "action": Color("a4d4e8"), "paper": Color("d9e5ea"), "wood": Color("637b9d"),
		"name": "凛河近卫", "art": "frost", "place": "冰河灯渡", "glow": Color("54bcff"),
		"motif": "snow", "bg": Color("0e1b29"), "panel": Color("172c3e"),
		"button": Color("254368"), "edge": Color("537da1"), "trim": Color("83bad5"),
		"accent": Color("b2eaff"), "cloth": Color("29578b")},
	{"id": "jade", "action": Color("91d6af"), "paper": Color("deead6"), "wood": Color("527665"),
		"name": "青蔓翠卫", "art": "jade", "place": "林间果市", "glow": Color("66d696"),
		"motif": "cloud", "bg": Color("0d211f"), "panel": Color("12302a"),
		"button": Color("1d4946"), "edge": Color("477b6b"), "trim": Color("79b196"),
		"accent": Color("a3efc6"), "cloth": Color("1d655a")}
]
const ICONS = {
	"wheat": ["00000000111","00000110111","00000110110","00010011000","00011010111","00001101110","01001000000","01110111000","00101110000","01000000000","10000000000"],
	"snow": ["00000100000","01001110010","00100100100","00010101000","01001110010","11111011111","01001110010","00010101000","00100100100","01001110010","00000100000"],
	"cloud": ["00000000000","00001110000","00011011000","01110001110","11001100011","10011000001","11001110111","01110000000","00001111110","00000000000","00000000000"],
	"heart": ["00000000000","01110001110","11111011111","10111111111","11111111111","11111111111","01111111110","00111111100","00011111000","00001110000","00000100000"],
	"star": ["00000100000","00001110000","00001110000","11111111111","01111111110","00111111100","00111111100","00111111100","01111011110","01100000110","01000000010"],
	"gear": ["00001110000","01001110010","01111111110","00110001100","11100000111","11100000111","11100000111","00110001100","01111111110","01001110010","00001110000"],
	"book": ["00000000000","11111011111","10001110001","10101110101","10001110001","10101110101","10001110001","10001110001","11111111111","00001110000","00000000000"],
	"sound": ["00001000000","00011000100","00111010010","11111001001","11111001001","11111001001","11111001001","11111001001","00111010010","00011000100","00001000000"],
	"mute": ["00001000000","00011000000","00111000000","11111010001","11111001010","11111000100","11111001010","11111010001","00111000000","00011000000","00001000000"],
	"check": ["00000000000","00000000000","00000000011","00000000111","00000001110","11000011100","11100111000","01111110000","00111100000","00011000000","00000000000"],
	"back": ["00000000000","00001100000","00011000000","00110000000","01111111111","11111111111","01111111111","00110000000","00011000000","00001100000","00000000000"],
	"next": ["00000000000","00011000000","00001100000","00000110000","00000011000","00000001100","00000011000","00000110000","00001100000","00011000000","00000000000"],
	"play": ["00000000000","00110000000","00111100000","00111111000","00111111100","00111111110","00111111100","00111111000","00111100000","00110000000","00000000000"],
	"pause": ["00000000000","01110001110","01110001110","01110001110","01110001110","01110001110","01110001110","01110001110","01110001110","01110001110","00000000000"],
	"menu": ["00000000000","11111111111","11111111111","00000000000","11111111111","11111111111","00000000000","11111111111","11111111111","00000000000","00000000000"],
	"lan": ["00000000000","00111111100","01100000110","11000000011","00011111000","00110001100","01000000010","00001110000","00010001000","00000100000","00000000000"],
	"remote": ["00011111000","00100100100","01001010010","10001010001","11111111111","10001010001","11111111111","10001010001","01001010010","00100100100","00011111000"],
	"ai": ["11000000011","11100000111","01110001110","00111011100","10011111001","01001110010","00111111100","00110001100","01111011110","11000000011","10000000001"],
	"pve": ["01100000000","01111111000","01111111111","01111111110","01111111100","01111111110","01110011111","01100000000","01100000000","01100000000","11110000000"],
	"crown": ["00000100000","10001110001","11011111011","11111111111","11111111111","01111111110","01111111110","01111111110","00000000000","01111111110","01111111110"]
}

static func skin(g: Node2D) -> Dictionary:
	# The separate sandbox HUD has no player profile.
	if "honors" in g and g.honors != null:
		return SKINS[g.honors.active_skin()]
	return SKINS[0]

static func strip(g: Node2D, box: Rect2, top: bool) -> void:
	var bounds := content_bounds(g.w, g.h)
	var inner := box.intersection(bounds)
	if skin(g).has("art"):
		Art.veil(g,inner,0.68)
		Art.rule(g,inner.position.x,inner.end.y-2 if top else inner.position.y+1,inner.size.x,Color("f2c27bde"))
		return
	Art.surface(g, skin(g), inner, "panel")
	var y := inner.end.y - 2 if top else inner.position.y + 1
	g.draw_rect(Rect2(inner.position.x + 6, y, inner.size.x - 12, 1), skin(g).edge)


static func icon(g, key: String, at: Vector2, color: Color, step: float = 2.0):
	if skin(g).has("art") and "renderer" in g and g.renderer and "glyphs" in g.renderer:
		var brass = g.renderer.glyphs
		if brass.has_symbol(key):
			brass.draw(g,key,at,roundf(step*11),Color(Color.WHITE,color.a))
			return
	var glyph = ICONS[key]
	var origin = (at - Vector2.ONE * step * 5.5).round()
	for y in glyph.size():
		var start = -1
		for x in 12:
			if x < 11 and glyph[y][x] == "1":
				if start < 0: start = x
			elif start >= 0:
				var run := Rect2(origin + Vector2(start, y) * step, Vector2(x - start, 1) * step)
				if color.v > 0.6:
					g.draw_rect(Rect2(run.position + Vector2(0, step), run.size), Color(INK, color.a * 0.8))
				g.draw_rect(run, color.lightened(0.18) if y < 4 and color.v > 0.6 else color)
				start = -1

static func _step_rect(g, box: Rect2, ink: Color, cut: float):
	g.draw_rect(Rect2(box.position.x + cut, box.position.y, box.size.x - cut * 2, box.size.y), ink)
	if cut > 0:
		for x in [box.position.x, box.end.x - cut]:
			g.draw_rect(Rect2(x, box.position.y + cut, cut, box.size.y - 2 * cut), ink)

static func panel(g, box: Rect2, fill: Color, edge: Color):
	var style := skin(g)
	if fill == BG:
		fill = style.bg
	elif fill == PANEL:
		fill = style.panel
	if edge == EDGE:
		edge = style.edge
	elif edge == BRASS:
		edge = style.trim
	# Keep battlefield overlays and tiny status indicators at their authored opacity.
	if edge.a < 0.9 or box.size.x < 36 or box.size.y < 28:
		g.draw_rect(box, fill)
		if edge.a > 0: g.draw_rect(box, edge, false, 1)
		return
	var selected: bool = edge != style.edge and edge != style.trim
	if fill.v > 0.74:
		_step_rect(g, box, fill, 2)
		return
	Art.surface(g, style, box, "panel", false, true, edge if selected else Color.TRANSPARENT)


static func _bands(g: Node2D, box: Rect2, tint: Color) -> void:
	var height := floorf(box.size.y / 8)
	for i in 3:
		g.draw_rect(Rect2(box.position.x, box.position.y + i * height, box.size.x, height), Color(tint, 0.045 * (3 - i)))

static func _frame(g: Node2D, box: Rect2, fill: Color, edge: Color, style: Dictionary) -> void:
	if edge.a <= 0 or box.size.y < 29 or box.size.x < 36:
		g.draw_rect(box, fill)
		if edge.a > 0: g.draw_rect(box, edge, false, 1)
		return
	box = Rect2(box.position.round(), box.end.round() - box.position.round())
	_step_rect(g, box, INK, 3)
	_step_rect(g, box.grow(-1), edge, 2)
	_step_rect(g, box.grow(-2), fill, 2)
	var bright: bool = fill == style.accent
	if fill.a >= 0.95:
		_bands(g, box.grow(-3), LIGHT if bright else style.trim)
	if box.size.x >= 240 and box.size.y >= 110:
		g.draw_rect(box.grow(-5), Color(style.trim, 0.34), false, 1)
	var highlight := fill.lightened(0.47) if bright else Color("ffffff20")
	var shade := fill.darkened(0.21) if bright else Color("180c0559")
	g.draw_rect(Rect2(box.position.x + 4, box.position.y + 2, box.size.x - 8, 1), highlight)
	g.draw_rect(Rect2(box.position.x + 4, box.end.y - 5, box.size.x - 8, 3), shade)
	if box.size.x >= 90 and box.size.y >= 42:
		_corners(g, box, style, Color(INK, 0.4) if bright else Color(style.trim, 0.72))

static func _corners(g: Node2D, box: Rect2, style: Dictionary, tint: Color) -> void:
	# Tiny mirrored brass tabs, ice facets or square scrolls. Stay inside the
	# existing bevel so control sizes and label baselines never change.
	for side in [-1, 1]:
		var start := Vector2(box.end.x - 4 if side < 0 else box.position.x + 4, box.position.y + 4)
		match style.motif:
			"snow":
				for i in 3:
					g.draw_rect(Rect2(start + Vector2(side * (4 - 2 * i), 2 * i), Vector2(side * 2, 2)).abs(), tint)
				g.draw_rect(Rect2(start, Vector2(side * 2, 2)).abs(), tint)
			"cloud":
				g.draw_rect(Rect2(start, Vector2(side * 7, 1)).abs(), tint)
				g.draw_rect(Rect2(start, Vector2(side, 5)).abs(), tint)
				g.draw_rect(Rect2(start + Vector2(0, 4), Vector2(side * 4, 1)).abs(), tint)
				g.draw_rect(Rect2(start + Vector2(side * 3, 2), Vector2(side, 2)).abs(), tint)
			_:
				g.draw_rect(Rect2(start, Vector2(side * 5, 1)).abs(), tint)
				g.draw_rect(Rect2(start + Vector2(0, 1), Vector2(side * 2, 2)).abs(), tint)

# The same 20-by-24 silhouette holds a season emblem or a mode icon.
static func pennant(g: Node2D, at: Vector2, height: float, style: Dictionary, symbol: String = "", tint: Color = Color.TRANSPARENT) -> void:
	var step := height / 24.0
	var corner := at - Vector2(10, 12) * step
	var color: Color = style.accent if tint.a == 0 else tint
	var cloth: Color = style.cloth if symbol.is_empty() else style.cloth.darkened(0.27)
	g.draw_rect(Rect2(corner + Vector2(1, 1) * step, Vector2(18, 17) * step), style.trim)
	g.draw_rect(Rect2(corner + Vector2(2, 2) * step, Vector2(16, 16) * step), cloth)
	g.draw_rect(Rect2(corner, Vector2(20, 1) * step), color)
	g.draw_rect(Rect2(corner + Vector2(2, 2) * step, Vector2(16, 1) * step), cloth.darkened(0.35))
	# Large gallery standards have a capped rod and a woven border. Small HUD
	# versions prioritise silhouette and contrast over individual threads.
	if height >= 70:
		for x in [0, 18]:
			g.draw_rect(Rect2(corner + Vector2(x, 0) * step, Vector2(2, 2) * step), style.trim)
			g.draw_rect(Rect2(corner + Vector2(x, 0) * step, Vector2(2, 1) * step), LIGHT)
		for x in [2, 17]:
			g.draw_rect(Rect2(corner + Vector2(x, 3) * step, Vector2(1, 15) * step), cloth.darkened(0.24))
			for y in [4, 8, 12, 16]:
				g.draw_rect(Rect2(corner + Vector2(x, y) * step, Vector2.ONE * step), Color(color, 0.52))
		g.draw_rect(Rect2(corner + Vector2(3, 3) * step, Vector2(14, 1) * step), Color(color, 0.17))
	for row in 6:
		for side in [-1, 1]:
			var start := corner + Vector2(10 + 9 * side, 18 + row) * step
			g.draw_rect(Rect2(start, Vector2(-side * (9 - row), 1) * step).abs(), style.trim)
			if row < 5:
				g.draw_rect(Rect2(start - Vector2(side * step, 0), Vector2(-side * (7 - row), 1) * step).abs(), cloth)
	var key: String = style.motif if symbol.is_empty() else symbol
	if height >= 70:
		icon(g, key, at - Vector2(0, step), cloth.darkened(0.43), step)
	icon(g, key, at - Vector2(0, 2 * step), color, step)

static func skin_card(g: Node2D, area: Rect2, style: Dictionary, selected: bool, down: bool) -> void:
	var edge: Color = GOLD if selected else style.edge
	var fill: Color = style.panel
	_frame(g, area, fill.lightened(0.1) if down else fill, edge, style)
	if selected:
		g.draw_rect(Rect2(area.position.x + 8, area.position.y + 2, area.size.x - 16, 2), GOLD)
	var center := area.get_center()
	pennant(g, center - Vector2(0, 34), minf(area.size.y * 0.44, 126), style)
	divider(g, center + Vector2(0, area.size.y * 0.27), area.size.x * 0.37, style)

static func text_baseline(box: Rect2, size: float) -> float:
	return roundf(box.get_center().y + size * 0.34)

static func _plate(g: Node2D, box: Rect2, fill: Color, edge: Color) -> void:
	var r := Rect2(box.position.round(), box.size.round())
	_step_rect(g, r, edge, 2)
	_step_rect(g, r.grow(-1), fill, 1)

# Shared pixel chevron and < label > brackets (same motif as the war-room selectors).
static func chevron(g: Node2D, center: Vector2, direction: int, light: float, step := 1.0, alpha := 1.0) -> void:
	var shade := Color("ae6b2e").lerp(Color("edac48"), light)
	var gold := Color("f5c265").lerp(Color("fff1a8"), light)
	var shine := Color("fff1b6").lerp(Color.WHITE, light)
	var dark := Color("25150f")
	if alpha < 1.0:
		shade.a = alpha
		gold.a = alpha
		shine.a = alpha
		dark.a = alpha
	for shadow in [true, false]:
		for row in range(-5, 6):
			var x := direction * (2 - absi(row))
			var p := center.round() + Vector2(x - 1, row) * step
			if shadow:
				g.draw_rect(Rect2(p - Vector2(step, 0), Vector2(5, 2.5) * step), dark)
			else:
				g.draw_rect(Rect2(p, Vector2(3, 1) * step), gold if row <= 0 else shade)
				g.draw_rect(Rect2(p + Vector2((direction + 1) * step, 0), Vector2.ONE * step), shine if row <= 0 else gold)

static func brackets(g: Node2D, center: Vector2, radius: float, light: float, pull := false, alpha := 1.0) -> void:
	for direction in [-1, 1]:
		chevron(g, center + Vector2(direction * (radius - (2.0 if pull else 0.0)), 0), direction, light, 1.0, alpha)

static func brackets_around(g: Node2D, center: Vector2, content_w: float, light: float, pull := false, alpha := 1.0) -> void:
	brackets(g, center, content_w * 0.5 + 13.0, light, pull, alpha)

static func use_brackets(label: String) -> bool:
	if label.is_empty() or label in ["+", "-", "−", "<", ">"]:
		return false
	if label.ends_with("×") and label.left(label.length() - 1).is_valid_int():
		return false
	return true

static func measure_label(face: Font, scale_factor: float, value: String, size: int, width: float) -> float:
	var pixel_size := maxi(1, roundi(size * scale_factor))
	var available := maxi(1, floori(width * scale_factor))
	if value.length() * pixel_size >= available:
		var measured := face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x
		if measured > available:
			pixel_size = maxi(1, floori(pixel_size * available / measured))
			while pixel_size > 1 and face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x > available:
				pixel_size -= 1
	return face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x / scale_factor

static func bracket_label(g: Node2D, area: Rect2, label: String, size: int, ink: Color, light: float, down: bool, enabled: bool, face: Font = null, scale_factor := 0.0) -> void:
	if face == null: face = g.font
	if scale_factor <= 0.0: scale_factor = g.scale.x
	var pixel := maxi(1, roundi(size * scale_factor))
	var natural_w: float = face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel).x / scale_factor
	var show_brackets := area.size.x >= 56.0 and use_brackets(label) and natural_w + 28.0 <= area.size.x
	var max_w := maxf(10.0, area.size.x - (22.0 if show_brackets else 8.0))
	var baseline := text_baseline(area, size) + (1 if down else 0)
	var cx := area.get_center().x
	if show_brackets:
		var w := measure_label(face, scale_factor, label, size, max_w)
		var radius := minf(w * 0.5 + 11.0, area.size.x * 0.5 - 8.0)
		brackets(g, Vector2(cx, baseline - 5.0), radius, light, down, 1.0 if enabled else 0.42)
	if "renderer" in g and g.renderer != null:
		g.renderer.inscription(g, cx - max_w * 0.5, baseline, max_w, label, size, ink, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		g._text(cx - max_w * 0.5, baseline, max_w, label, size, ink)

static func label_ornament(g: Node2D, area: Rect2, enabled: bool, down: bool) -> void:
	var style: Dictionary = skin(g)
	var accent := Color(style.accent, 1.0 if enabled else 0.42)
	if down and enabled: g.draw_rect(area, Color(style.accent, 0.1))
	var y := roundf(area.end.y - 4)
	var cx := roundf(area.get_center().x)
	var half := minf(30.0, floorf(area.size.x * 0.32))
	var seg := maxf(0.0, half - 9.0)
	g.draw_rect(Rect2(cx - half, y, seg, 1), Color(accent, 0.8 * accent.a))
	g.draw_rect(Rect2(cx + 9, y, seg, 1), Color(accent, 0.8 * accent.a))
	icon(g, style.motif, Vector2(cx, y), Color(LIGHT if down else accent, accent.a), 1.0)

static func action_label(g: Node2D, area: Rect2, label: String, size: int, ink: Color, down: bool, enabled: bool) -> void:
	var baseline := text_baseline(area, size) + (1 if down else 0)
	if "renderer" in g and g.renderer != null:
		g.renderer.inscription(g, area.position.x + 4, baseline, area.size.x - 8, label, size, ink, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		g._text(area.position.x + 4, baseline, area.size.x - 8, label, size, ink)

# Tabs and action buttons share the underline motif; only selectors use chevrons.
static func button(g, area: Rect2, primary: bool, enabled: bool, down: bool, tab: bool = false, bare: bool = false):
	var style: Dictionary = skin(g)
	var accent: Color = style.accent
	if bare:
		if down and enabled: g.draw_rect(area.grow(-1), Color(accent, 0.14))
		return
	Art.surface(g, style, area, "selected" if primary else ("panel" if tab else "button"), down, enabled)


# Crop around the source centre. Atlas clips must never sample a neighbouring tile.
static func cover_source(source: Rect2, bounds: Vector2) -> Rect2:
	var sample = bounds * minf(source.size.x / bounds.x, source.size.y / bounds.y)
	return Rect2(source.get_center() - sample * 0.5, sample)

static func cover(g, texture: Texture2D, box: Rect2, source: Rect2 = Rect2()):
	if not source.has_area(): source = Rect2(Vector2.ZERO, texture.get_size())
	g.draw_texture_rect_region(texture, box, cover_source(source, box.size))

static func divider(g, at: Vector2, half: float, style: Dictionary = {}):
	if at.y < CORNER_SIZE.y and at.x + half > g.w - CORNER_SIZE.x: return
	if style.is_empty():
		style = skin(g)
	for sign_x in [-1, 1]:
		g.draw_rect(Rect2(at.x + (10 if sign_x > 0 else -half), at.y, half - 10, 1), style.edge)
		g.draw_rect(Rect2(at + Vector2(sign_x * 10 - 1, -1), Vector2(3, 3)), style.trim)
	icon(g, style.motif, at, style.accent, 1.0)

# Leave the platform menu clear even on screens without host controls.
static func header_ornament(g: Node2D, right_x: float, center_y: float, width: float = 136.0) -> void:
	if center_y < CORNER_SIZE.y and right_x > g.w - CORNER_SIZE.x: return
	if width < 32: return
	var style := skin(g)
	var center := Vector2(right_x - width / 2, center_y).round()
	var ink := Color(style.trim, 0.58)
	icon(g, style.motif, center, ink, 2)
	for side in [-1, 1]:
		var length := floorf(width / 2) - 16
		g.draw_rect(Rect2(center + Vector2(side * 16, 0), Vector2(side * length, 1)).abs(), Color(style.edge, 0.7))
		g.draw_rect(Rect2(center + Vector2(side * 15 - 1, -1), Vector2(3, 3)), ink)

static func _switch(g: Node2D, box: Rect2, on: bool, style: Dictionary) -> void:
	_step_rect(g, box, style.edge, 3)
	_step_rect(g, box.grow(-1), Color(style.accent, 0.34) if on else style.bg, 2)
	var knob := Rect2(box.end.x - 17 if on else box.position.x + 3, box.position.y + 3, 14, box.size.y - 6)
	g.draw_rect(knob, LIGHT if on else DIM)
	if on: g.draw_rect(knob.grow(-5), style.accent.darkened(0.2))

static func _setting_label(g: Node2D, box: Rect2, value: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var base := text_baseline(box, size)
	if "renderer" in g and g.renderer != null:
		g.renderer.inscription(g, box.position.x, base, box.size.x, value, size, color, align)
	else:
		var face: Font = g.game.font
		var sc: float = g.game.scale.x
		var px := maxi(1, roundi(size * sc))
		var avail := maxi(1, floori(box.size.x * sc))
		var at := (Vector2(box.position.x, base) * sc).round()
		g.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE / sc)
		if color.v > 0.6:
			g.draw_string(face, at + Vector2.ONE, value, align, avail, px, INK)
		g.draw_string(face, at, value, align, avail, px, color)
		g.draw_set_transform(Vector2.ZERO)

static func settings_back_box(w: float, h: float) -> Rect2:
	return Rect2(w / 2 - 91, h / 2 + 108, 182, 46)

static func settings(g, w: float, h: float, sound, can_replay_lesson := false):
	if "renderer" in g: g.renderer.page_ground(g)
	else: g.draw_rect(Rect2(0, 0, w, h), Color("130e09ee"))
	var style := skin(g)
	var card_w := minf(364, w - 24)
	var card_h := 318.0
	var card := Rect2(roundf((w - card_w) * 0.5), roundf((h - card_h) * 0.5) - 2.0, card_w, card_h)
	_frame(g, card, style.panel, style.trim, style)
	var cx := card.position.x
	var cy := card.position.y
	var settings_title := "游戏设置"
	var ui_font: Font = g.font if ("font" in g and g.font != null) else g.game.font
	var ui_scale: float = g.scale.x if "renderer" in g else g.game.scale.x
	var title_px := maxi(1, roundi(20 * ui_scale))
	var title_w: float = ui_font.get_string_size(settings_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_px).x / ui_scale
	var icon_cx := card.get_center().x - (23.0 + 8.0 + title_w) * 0.5 + 11.5
	var label_cx := icon_cx + 19.5 + title_w * 0.5
	if "renderer" in g:
		g.renderer.ribbon.draw_icon(g, "menu", Vector2(icon_cx, cy + 25))
	elif "ribbon" in g and g.ribbon != null:
		g.ribbon.draw_icon(g, "menu", Vector2(icon_cx, cy + 25))
	_setting_label(g, Rect2(label_cx - title_w * 0.5 - 4, cy + 10, title_w + 8, 30), settings_title, 20, style.accent, HORIZONTAL_ALIGNMENT_CENTER)
	g.draw_rect(Rect2(cx + 24, cy + 43, card_w - 48, 1), Color(style.edge, 0.6))

	var inner_x := cx + 16
	var inner_w := card_w - 32
	var switch_x := inner_x + inner_w - 56
	var status_x := inner_x + inner_w - 152
	var label_w := inner_w - 162
	var rows := [
		["cinematic", "单机关键时刻特写", sound.cinematic, "已开启" if sound.cinematic else "已关闭"],
		["sound", "游戏声音", not sound.muted, "已静音" if sound.muted else "已开启"],
		["music", "背景音乐", sound.music_enabled, "已开启" if sound.music_enabled else "已关闭"],
		["effects", "游戏音效", sound.effects_enabled, "已开启" if sound.effects_enabled else "已关闭"]
	]
	for i in rows.size():
		var item: Array = rows[i]
		var row := Rect2(inner_x, cy + 50 + i * 42, inner_w, 38)
		g._button(item[0], row, "")
		var down: bool = ("pressed_key" in g and g.pressed_key == item[0]) or ("game" in g and g.game != null and "action" in g.game and g.game.action == item[0])
		g.draw_rect(row.grow(-1), Color(style.button, 0.5 if down else (0.34 if i % 2 == 0 else 0.24)))
		_setting_label(g, Rect2(row.position.x + 10, row.position.y, label_w, row.size.y), item[1], 15, LIGHT)
		_setting_label(g, Rect2(status_x, row.position.y, 80, row.size.y), item[3], 13, style.accent if item[2] else DIM, HORIZONTAL_ALIGNMENT_RIGHT)
		_switch(g, Rect2(switch_x, row.get_center().y - 10, 44, 20), item[2], style)

	var link_y := cy + 222
	var link_w := floorf((inner_w - 20) / 3)
	for i in 3:
		var keys := ["settings_privacy", "settings_data", "settings_licenses"]
		var names := ["隐私政策", "数据与注销", "制作名单"]
		g._button(keys[i], Rect2(inner_x + i * (link_w + 10), link_y, link_w, 36), names[i], false, true, 14)
	var done := Rect2(inner_x, cy + 266, inner_w, 40)
	if can_replay_lesson:
		var bottom_w := floorf((inner_w - 12) / 2)
		g._button("lesson_replay", Rect2(inner_x, cy + 266, bottom_w, 40), "重练教学", false, true, 14)
		done = Rect2(inner_x + bottom_w + 12, cy + 266, inner_w - bottom_w - 12, 40)
	g._button("settings_close", done, "完成", true, true, 14)
	g._text(cx - 20, card.end.y + 17, card_w + 40, "适龄提示 12+", 11, g.DIM)

# Privacy, wipe and account deletion entry required by the platform rules.
static func data_panel(g, w: float, h: float, cloud_available: bool, armed: bool, message: String, cloud_paused: bool = false, cloud_armed: bool = false, account_open: bool = false):
	if "renderer" in g: g.renderer.page_ground(g)
	else: g.draw_rect(Rect2(0, 0, w, h), Color("130e09ee"))
	var x = w / 2 - 240
	var y = h / 2 - 173
	var panel = Rect2(x, y, 480, 346)
	g.draw_rect(panel, Color(BG, 0.25))
	g._text(x, y + 30, panel.size.x, "隐私与数据", 20, GOLD)
	g._button("data_back", settings_back_box(w, h), "返回", true, true, 16)
	g._text(x, y + 56, panel.size.x, "清除后无法恢复，请谨慎操作", 12, g.DIM)
	var cloud_label = "恢复云端同步" if cloud_paused else "清除云端存档"
	var cloud_desc = "恢复自动云同步（保留本机）" if cloud_paused else "删除云端存档并暂停同步"
	var rows_desc := [
		[Rect2(x + 18, y + 64, 188, 40), "data_cloud", cloud_label, cloud_paused, cloud_available, cloud_desc],
		[Rect2(x + 18, y + 107, 188, 40), "data_local", "清除本机数据", false, true, "设置、教学、战役、回放与战绩"],
		[Rect2(x + 18, y + 150, 188, 40), "data_privacy", "查看隐私政策", false, true, "数据清单与删除说明"],
		[Rect2(x + 18, y + 193, 188, 40), "data_account", "注销账号", false, true, "查看平台注销方法与说明"],
	]
	for item in rows_desc:
		var row: Rect2 = item[0]
		g._button(item[1], row, item[2], item[3], item[4], 14)
		g.renderer.text(g, x + 222, text_baseline(row, 14), 240, item[5], 12, g.DIM, null, HORIZONTAL_ALIGNMENT_LEFT)
	if armed:
		g._text(x, y + 253, panel.size.x, "再次点击「清除本机数据」确认，清除后无法恢复", 12, GOLD)
	elif cloud_armed and not cloud_paused:
		g._text(x, y + 253, panel.size.x, "再次点击「清除云端存档」确认删除并暂停同步", 12, GOLD)
	elif message != "":
		g._text(x, y + 253, panel.size.x, message, 12, GOLD if message.contains("已") else g.DIM)
	g._text(x, y + 272, panel.size.x, "请联系当前版本的发布者", 12, g.DIM)
	if account_open:
		g.buttons.clear()
		g.draw_rect(Rect2(0, 0, w, h), Color("130e09c8"))
		var card = Rect2(x + 14, y + 46, 452, 274)
		g._panel(card, BG, BRASS)
		var ix = card.position.x
		var iy = card.position.y
		g._text(ix, iy + 30, card.size.x, "注销平台账号", 19, GOLD)
		g._text(ix, iy + 56, card.size.x, "账号注销不可恢复，请谨慎操作", 13, g.RED)
		g._text(ix + 20, iy + 86, card.size.x - 40, "1. 在平台应用内由账号本人验证身份并操作注销", 12, g.WHITE)
		g._text(ix + 20, iy + 108, card.size.x - 40, "2. 向当前发布者确认云端存档与举报记录清理情况", 12, g.WHITE)
		g._text(ix + 20, iy + 130, card.size.x - 40, "3. 关联数据清理或删榜需求请联系：", 12, g.WHITE)
		g._text(ix, iy + 158, card.size.x, "请联系当前版本的发布者", 14, GOLD)
		g._text(ix, iy + 180, card.size.x, "数据查询、更正与删除请以发布者的说明为准", 12, g.DIM)
		g._button("account_close", Rect2(ix + 24, iy + 200, 188, 44), "返回", false, true, 14)
		g._button("account_policy", Rect2(ix + 240, iy + 200, 188, 44), "查看隐私政策", false, true, 14)
