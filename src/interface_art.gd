extends RefCounted

# All dimensions are local to the supplied surface. No input registration or text here.
const PAPER := Color("f0dfbf")
const INK := Color("193644")
const SHADE := Color("12283199")
const CAMP := "res://skins/ui_factions/oak.png"


static func block(g, r: Rect2, color: Color, cut := 3.0) -> void:
	var c := minf(cut, minf(r.size.x, r.size.y) / 3.0)
	g.draw_rect(Rect2(r.position.x + c, r.position.y, r.size.x - 2 * c, r.size.y), color)
	for x in [r.position.x, r.end.x - c]:
		g.draw_rect(Rect2(x, r.position.y + c, c, r.size.y - 2 * c), color)


static func seam(g, r: Rect2, ink: Color) -> void:
	for x in range(int(r.position.x + 3), int(r.end.x - 5), 6):
		for y in [r.position.y, r.end.y - 1]:
			g.draw_rect(Rect2(x, y, 3, 0.8), ink)
	for y in range(int(r.position.y + 4), int(r.end.y - 6), 6):
		for x in [r.position.x, r.end.x - 1]:
			g.draw_rect(Rect2(x, y, 0.8, 3), ink)


# Reuse a few feather masks regardless of screen count or label width.
# These are rendered in logical pixels. No world RNG, input, or per-frame allocations.
static var _masks := {}
const WARM_TEXT := Color("ffe3af")
const HAIR := Color("c2a5718a")

static func _mask(kind: String) -> Texture2D:
	if _masks.has(kind): return _masks[kind]
	var wide := kind in ["wide","page","column"]
	var size := Vector2i(256 if wide else 96, 224 if kind in ["page","column"] else 64)
	var im := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 472
	for y in size.y:
		for x in size.x:
			var grain := (rng.randf() - 0.5) * 0.55
			var u := minf(x, size.x - 1 - x)
			var v := minf(y, size.y - 1 - y)
			var a := smoothstep(-1.0, 7.0, u + grain * 1.4) * smoothstep(-0.3, 3.0, v + grain)
			if kind == "column":
				a = smoothstep(-2.0,21.0,u+grain)*smoothstep(-2.0,6.0,v+grain)
			if kind == "ember":
				a = pow(sin(PI * (x + 0.5) / size.x) * sin(PI * (y + 0.5) / size.y), 0.75)
			im.set_pixel(x, y, Color(1, 1, 1, clampf(a * (0.98 + grain * 0.04), 0, 1)))
	_masks[kind] = ImageTexture.create_from_image(im)
	return _masks[kind]

static func rule(g, x: float, y: float, length: float, ink := HAIR) -> void:
	if length <= 0: return
	g.draw_texture_rect_region(_mask("ember"), Rect2(x, y, length, 1), Rect2(0, 31, 96, 1), ink)

# Soft backing for text over open scenery. Dialogs still need an opaque reading surface.
static func column(g, r: Rect2, opacity := 0.76) -> void:
	g.draw_texture_rect(_mask("column"),r,false,Color(0.095,0.092,0.088,opacity))
	rule(g,r.position.x,r.position.y+3,r.size.x)
	rule(g,r.position.x,r.end.y-4,r.size.x)

static func veil(g, r: Rect2, opacity := 0.84) -> void:
	var kind := "page" if r.size.y > 120 else ("wide" if r.size.x > 200 else "small")
	g.draw_texture_rect(_mask(kind), r, false, Color(0.105, 0.105, 0.101, opacity))

static func ember(g, r: Rect2, amount := 0.30) -> void:
	var style: Dictionary = g.UI.skin(g)
	g.draw_texture_rect(_mask("ember"), r, false, Color(style.glow, amount))
	rule(g, r.position.x, r.position.y, r.size.x, Color(style.action, 0.66))
	rule(g, r.position.x, r.end.y-1, r.size.x, Color(style.accent, 0.73))

static func _mist(g, r: Rect2, role: String, down: bool, enabled: bool, accent: Color) -> void:
	if role == "paper":
		block(g, r, Color("e4dac2f5"), 4)
		rule(g, r.position.x, r.position.y+2, r.size.x, Color("fff5d7"))
		return
	var panel := role in ["cloth", "panel"]
	var lit := enabled and (role in ["action","selected"] or down)
	veil(g, r, (0.87 if r.size.y >= 120 else 0.76) if panel else (0.62 if enabled else 0.48))
	if lit:
		ember(g, r.grow(-2), 0.50 if down else 0.30)
	else:
		rule(g, r.position.x, r.end.y-3, r.size.x, HAIR if enabled else Color("aca69946"))
		if panel: rule(g, r.position.x, r.position.y+2, r.size.x)
	if accent.a > 0:
		g.draw_rect(Rect2(r.position.x+3, r.position.y+5, 2, r.size.y-10), accent)


static func surface(g, style: Dictionary, rect: Rect2, role: String, down := false, enabled := true, accent := Color.TRANSPARENT) -> void:
	if minf(rect.size.x, rect.size.y) < 8:
		g.draw_rect(rect, style.panel)
		return
	if style.has("art"):
		_mist(g, rect, role, down, enabled, accent)
		return
	var paper := role == "paper"
	var large := role in ["paper", "cloth"]
	var warm := role == "action" and enabled
	var fill: Color = style.panel if role in ["cloth", "panel"] else style.button
	if paper:
		fill = style.paper
	elif warm:
		fill = style.action
	elif not enabled:
		fill = style.bg.lerp(Color.GRAY, 0.27)
	elif role == "selected":
		fill = fill.lerp(style.trim, 0.20)
	var r := rect
	if down and enabled:
		fill = fill.darkened(0.10) if warm else fill.lightened(0.09)
		r = r.grow_individual(0, 1, 0, 0)
	var edge: Color = style.edge
	if warm or paper:
		edge = fill.darkened(0.32)
	elif accent.a > 0.0:
		edge = accent
	elif role == "selected" or down:
		edge = style.trim
	var cut := 5.0 if large or warm else 3.0
	if style.id == "frost":
		cut = 2.0
	elif style.id == "jade":
		cut = 4.0
	var shadow := r
	shadow.position.y += 1 if down else (3 if large else 2)
	block(g, shadow, SHADE, cut)
	block(g, r, edge if paper else style.bg, cut)
	block(g, r.grow(-1), fill, cut - 1)
	if warm or large:
		g.draw_rect(Rect2(r.position.x + 2, r.end.y - 4, r.size.x - 4, 2), fill.darkened(0.12))
		for x in [r.position.x + 3, r.end.x - 6]:
			g.draw_rect(Rect2(x, r.position.y + 2, 3, 1), fill.lightened(0.32))
	g.draw_rect(Rect2(r.position.x + cut, r.position.y + 1, r.size.x - cut * 2, 1), fill.lightened(0.27))
	g.draw_rect(Rect2(r.position.x + cut, r.end.y - 2, r.size.x - cut * 2, 1), fill.darkened(0.2))
	if paper:
		var p := r.position + Vector2(r.size.x, 0)
		for h in 12:
			g.draw_rect(Rect2(p.x - 12, p.y + h, 12 - h, 1), fill.darkened(0.14))
	elif role == "selected" or accent.a > 0:
		g.draw_rect(Rect2(r.position.x + 2, r.position.y + 4, 2, r.size.y - 8), edge)
	elif enabled and not warm and r.size.x >= 62 and r.size.y >= 26 and role != "panel":
		if style.id == "mist":
			seam(g, r.grow(-4), Color(style.trim, 0.8 if large else 0.61))
		else:
			g.draw_rect(r.grow(-3), Color(style.trim, 0.72), false, 1)
	if large:
		rail(g, r, style)


static func rail(g, r: Rect2, style: Dictionary) -> void:
	var wood: Color = style.wood
	var bar := Rect2(r.position.x - 6, r.position.y - 5, r.size.x + 12, 7)
	block(g, bar, wood.darkened(0.52), 1)
	block(g, bar.grow(-1), wood, 1)
	g.draw_rect(Rect2(bar.position.x + 2, bar.position.y + 1, bar.size.x - 4, 1), wood.lightened(0.48))
	for x in [r.position.x + 10, r.end.x - 14]:
		for i in 2:
			block(g, Rect2(x + 3 * i, bar.position.y - 2 + i, 3, 12), wood.darkened(0.32), 1)
			g.draw_rect(Rect2(x + 3 * i, bar.position.y - 1 + i, 2, 8), style.trim)
