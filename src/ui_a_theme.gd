extends RefCounted

# Shared A-direction visual tokens and drawing primitives.
# Layout stays in each page; this file owns shape, ink, type alignment and
# backdrop helpers so new pages do not fork main_menu_a's drawing code.

const Art = preload("res://src/interface_art.gd")
static var _places := {}

const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")

const ABYSS := Color("030b12")
const GOLD := Color("c6a674")
const ICON_GOLD := Color("d0ab67")
const IVORY := Color("f6ead4")
const TITLE := Color("f2d8a0")
const MUTED := Color("bcc9be")
const GOOD := Color("a8d9c1")
const EASY := Color("e8bd7a")
# Disabled controls read as "not tappable" through a darker, more opaque plate
# plus dimmer ink. The old flat #7e7568 on the see-through fill measured 1.26:1
# over grass — unreadable. DISABLED_INK on DISABLED_FILL measures ~3.9:1, still
# clearly weaker than the 6.0:1 of an enabled IVORY label.
const DISABLED_INK := Color("bcc9be")
const DISABLED_FILL := Color(8/255.0, 24/255.0, 38/255.0, 0.50)
const BUTTON_FILL := Color(8/255.0, 24/255.0, 38/255.0, 0.26)
const BUTTON_FILL_STRONG := Color(8/255.0, 24/255.0, 38/255.0, 0.42)
const BUTTON_BORDER := Color(164/255.0, 136/255.0, 88/255.0, 0.32)
const BUTTON_BORDER_STRONG := Color(164/255.0, 136/255.0, 88/255.0, 0.46)
const BUTTON_HIGHLIGHT := Color(236/255.0, 203/255.0, 142/255.0, 0.10)
const CARD_BORDER := Color(197/255.0, 158/255.0, 93/255.0, 0.42)
const GLASS_TOP := Color(5/255.0, 15/255.0, 25/255.0, 0.82)
const GLASS_BOTTOM := Color(5/255.0, 15/255.0, 25/255.0, 0.74)
const DIM_LINE := Color(177/255.0, 146/255.0, 92/255.0, 0.35)
const HAIRLINE := Color(181/255.0, 147/255.0, 87/255.0, 0.40)
const NAV_LABELS := {"book": "图鉴", "policies": "国策", "settings": "设置", "battle_stats": "部队统计", "report": "举报"}
# Shared minimum height for tappable controls. 44 design pixels (on the
# 360-high canvas) is the same comfortable touch size as the ranking buttons.
const TOUCH_HEIGHT := 44.0


static func measure(g, value: String, size: int) -> float:
	return g.font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, roundi(size * g.scale.x))).x / g.scale.x


static func tl(g, x: float, baseline: float, value: String, size: int, color: Color, width := 190.0, shadow := false) -> void:
	g.renderer.text(g, x, baseline, width, value, size, color, null if shadow else g.font, HORIZONTAL_ALIGNMENT_LEFT)


static func tc(g, cx: float, baseline: float, value: String, size: int, color: Color, shadow := false) -> void:
	var w := measure(g, value, size) + 2.0
	g.renderer.text(g, cx - w * 0.5, baseline, w, value, size, color, null if shadow else g.font, HORIZONTAL_ALIGNMENT_CENTER)


static func right_text(g, right: float, baseline: float, value: String, size: int, color: Color, shadow := false) -> void:
	var w := measure(g, value, size)
	g.renderer.text(g, right - w, baseline, w + 1.0, value, size, color, null if shadow else g.font, HORIZONTAL_ALIGNMENT_LEFT)


static func chamfer_points(rect: Rect2, cut: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(rect.position.x + cut, rect.position.y), Vector2(rect.end.x - cut, rect.position.y),
		Vector2(rect.end.x, rect.position.y + cut), Vector2(rect.end.x, rect.end.y - cut),
		Vector2(rect.end.x - cut, rect.end.y), Vector2(rect.position.x + cut, rect.end.y),
		Vector2(rect.position.x, rect.end.y - cut), Vector2(rect.position.x, rect.position.y + cut)])


static func chamfer(g, rect: Rect2, cut: float, fill: Color, border: Color, highlight := Color.TRANSPARENT) -> void:
	if rect.size.x >= 36 and rect.size.y >= 22 and fill.v < 0.58 and fill.a >= 0.2:
		var accent := border if border.a >= 0.85 else Color.TRANSPARENT
		if border == CARD_BORDER and rect.size.y < 80:
			accent = UI.skin(g).trim
		Art.surface(g, UI.skin(g), rect, "panel" if rect.size.y > 60 else "button", false, true, accent)
		return
	var pts := chamfer_points(rect, cut)
	g.draw_colored_polygon(pts, fill)
	if highlight.a > 0.0:
		g.draw_line(Vector2(rect.position.x + cut + 3, rect.position.y + 2), Vector2(rect.end.x - cut - 3, rect.position.y + 2), highlight, 1.0)
	if border.a > 0.0:
		var edge := pts.duplicate()
		edge.append(pts[0])
		g.draw_polyline(edge, border, 1.0, true)


static func button(g, rect: Rect2, primary := false, disabled := false, down := false) -> void:
	Art.surface(g, UI.skin(g), rect, "selected" if primary else "button", down, not disabled)


static func press_feedback(g) -> void:
	# Some pages register hand-drawn rows directly (main menu, tabs, toggles),
	# so a final pass guarantees every captured control acknowledges a hold.
	if not ("pressed_key" in g) or g.pressed_key == "":
		return
	if ("moved" in g) and g.moved:
		return
	if not g.buttons.has(g.pressed_key):
		return
	var rect: Rect2 = g.buttons[g.pressed_key]
	if not rect.has_area():
		return
	if mist(g):
		Art.ember(g, rect.grow(-1), 0.22)
		return
	chamfer(g, rect.grow(-0.5), 6.0, Color(245/255.0, 205/255.0, 139/255.0, 0.17), Color(255/255.0, 226/255.0, 165/255.0, 0.94), Color(255/255.0, 236/255.0, 188/255.0, 0.30))


static func labeled_button(g, key: String, rect: Rect2, title: String, primary := false, enabled := true, size := 15, grouped := false) -> void:
	if enabled:
		g.buttons[key] = rect
	var down: bool = enabled and g.pressed_key == key and not g.moved
	if grouped and mist(g):
		if primary or down: Art.ember(g, rect.grow(-2))
		else: Art.rule(g,rect.position.x+2,rect.end.y-3,rect.size.x-4,Art.HAIR)
	else:
		Art.surface(g, UI.skin(g), rect, "action" if primary else "button", down, enabled)
	if title.is_empty():
		return
	var ink := primary_ink(g) if primary else IVORY
	if not enabled:
		ink = DISABLED_INK
	var fitted := size
	while fitted > 8 and measure(g, title, fitted) > rect.size.x - 10.0:
		fitted -= 1
	tc(g, rect.get_center().x, rect.get_center().y + fitted * 0.34 + (1.0 if down else 0.0), title, fitted, ink)


static func hgrad_ease(g, box: Rect2, left: Color, right: Color) -> void:
	var strips := 48
	var strip_w := box.size.x / strips
	for i in strips:
		var t := (i + 0.5) / strips
		var eased := t * t * (3.0 - 2.0 * t)
		g.draw_rect(Rect2(box.position.x + i * strip_w, box.position.y, strip_w, box.size.y), left.lerp(right, eased))


static func vgrad(g, box: Rect2, top: Color, bottom: Color) -> void:
	g.draw_polygon(
		PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


static func ornament(g, cx: float, y: float, width: float, color: Color) -> void:
	g.draw_line(Vector2(cx - width * 0.5, y), Vector2(cx - 8, y), Color(color, color.a * 0.55), 1.0)
	g.draw_line(Vector2(cx + 8, y), Vector2(cx + width * 0.5, y), Color(color, color.a * 0.55), 1.0)
	g.draw_colored_polygon(PackedVector2Array([Vector2(cx, y - 2.4), Vector2(cx + 2.4, y), Vector2(cx, y + 2.4), Vector2(cx - 2.4, y)]), color)
	g.draw_circle(Vector2(cx - 7, y), 0.9, Color(color, color.a * 0.7))
	g.draw_circle(Vector2(cx + 7, y), 0.9, Color(color, color.a * 0.7))


static func arrow_right(g, pos: Vector2, color: Color) -> void:
	if mist(g):
		ui_icon(g,"next",pos,12,color)
		return
	g.draw_colored_polygon(PackedVector2Array([pos + Vector2(-3.5, -4), pos + Vector2(3.5, 0), pos + Vector2(-3.5, 4)]), color)


static func ui_icon(g, key: String, center: Vector2, size: float, color: Color) -> void:
	UI.icon(g, key, center, color, size / 11.0)


static func banner(g, id: int, cx: float, top: float, width: float, away := false) -> void:
	g.room.standard(g, id, Vector2(cx, top), width, away, false, true)


static func file_texture(path: String) -> Texture2D:
	# Web exports expose imported textures through ResourceLoader only. The
	# globalized path points outside the virtual filesystem there, which made
	# the main-menu map silently disappear on phones. Keep the raw-file
	# fallback for desktop runs where the image has not been imported yet.
	if ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is Texture2D:
			return loaded
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)


static func map_src(g, texture: Texture2D) -> Rect2:
	return UI.cover_source(Rect2(Vector2.ZERO, texture.get_size()), Vector2(g.w, g.h))


static func blur_region(g, rect: Rect2, fade_right: float, texture: Texture2D) -> void:
	if texture == null:
		return
	var src := map_src(g, texture)
	var factor := Vector2(src.size.x / g.w, src.size.y / g.h)
	var inner := Rect2(rect.position.x, rect.position.y, rect.size.x - fade_right, rect.size.y)
	if inner.size.x > 0.0:
		g.draw_texture_rect_region(texture, inner, Rect2(src.position + inner.position * factor, inner.size * factor))
	var steps := 24
	var w := fade_right / steps
	for i in steps:
		var t := (i + 0.5) / steps
		var strip := Rect2(inner.end.x + i * w, rect.position.y, w + 0.25, rect.size.y)
		var a := 1.0 - t * t * (3.0 - 2.0 * t)
		g.draw_texture_rect_region(texture, strip, Rect2(src.position + strip.position * factor, Vector2(w + 0.25, rect.size.y) * factor), Color(1, 1, 1, a))


static func faction_crest(g, faction: int, center: Vector2, size: float, color: Color) -> void:
	if faction < 0 or faction >= Pixels.CRESTS.size():
		return
	var glyph: Array = Pixels.CRESTS[faction]
	var step := size / 11.0
	var origin := (center - Vector2.ONE * step * 5.5).round()
	for y in glyph.size():
		var row := str(glyph[y])
		var start := -1
		for x in 12:
			if x < 11 and row[x] == "#":
				if start < 0:
					start = x
			elif start >= 0:
				var run := Rect2(origin + Vector2(start, y) * step, Vector2(x - start, 1) * step)
				if color.v > 0.6:
					g.draw_rect(Rect2(run.position + Vector2(0, step), run.size), Color(UI.INK, color.a * 0.8))
				g.draw_rect(run, color.lightened(0.18) if y < 4 and color.v > 0.6 else color)
				start = -1


static func portrait(g, pixels, faction: int, kind: int, center: Vector2, size: float) -> void:
	var region: Rect2 = Pixels.portrait_region(kind, faction)
	if region.size.x <= 0.0:
		return
	var kit: Texture2D = pixels.kit(faction, false)
	size *= region.size.x / 32.0
	g.draw_texture_rect_region(kit, Rect2(center.x - size * 0.5, center.y - size * 0.5, -size, size), region)


# Keep scenery, textile and layout independent. Raw PNGs also work before import.
static func faction_texture(style: Dictionary, cloth := false) -> Texture2D:
	var key: String = style.art + ("_cloth" if cloth else "")
	if not _places.has(key):
		_places[key] = file_texture("res://skins/ui_factions/%s.png" % key)
	return _places[key]


static func hanging(g, area: Rect2, style: Dictionary = {}) -> void:
	if style.is_empty(): style = UI.skin(g)
	var cloth := faction_texture(style, true)
	if not cloth:
		Art.column(g,area)
		return
	# Clip the source into the plain weave, beyond the corner ornaments.
	var x := [0,36,220,256]
	var y := [0,44,309,341]
	var s := minf(1.0,minf(area.size.x/136.0,area.size.y/260.0))
	var col := [area.position.x,area.position.x+roundf(36*s),area.end.x-roundf(36*s),area.end.x]
	var row := [area.position.y,area.position.y+roundf(44*s),area.end.y-roundf(32*s),area.end.y]
	for i in 3:
		for j in 3:
			g.draw_texture_rect_region(cloth, Rect2(col[i],row[j],col[i+1]-col[i],row[j+1]-row[j]),
				Rect2(x[i],y[j],x[i+1]-x[i],y[j+1]-y[j]))


static func scenery(g, style: Dictionary, box: Rect2, tint := Color.WHITE) -> void:
	var tex := faction_texture(style)
	if not tex: tex = file_texture(Art.CAMP)
	if tex:
		var source := UI.cover_source(Rect2(Vector2.ZERO,tex.get_size()),box.size)
		g.draw_texture_rect_region(tex,box,source,tint)


static func home_backdrop(g) -> void:
	scenery(g, UI.skin(g), Rect2(0,0,g.w,g.h), Color("b9b7b9"))


static func reading_desk(g) -> void:
	camp(g,0.22)
	# Tall ledgers show the side seam only. Keep the corner clasps out of text.
	hanging(g,Rect2(g.w*0.5-284,-44,568,g.h+76))


static func camp(g, veil := 0.0) -> void:
	var screen := Rect2(0, 0, g.w, g.h)
	scenery(g, UI.skin(g), screen, Color("c3bfbd"))
	if veil > 0:
		g.draw_rect(screen, Color(UI.skin(g).bg, veil))


static func menu_box(g) -> Rect2:
	return Rect2(g.w * 0.5 - 230, 12, 72, TOUCH_HEIGHT)


static func mist(g) -> bool:
	return UI.skin(g).has("art")


static func primary_ink(g) -> Color:
	return UI.skin(g).accent if mist(g) else Art.INK


static func menu(g, key := "menu", expanded := false, joined := false) -> void:
	var hit := menu_box(g)
	g.buttons[key] = hit
	var down: bool = g.pressed_key == key and not g.moved
	if joined and mist(g):
		var mid := hit.get_center()
		ui_icon(g, "menu", mid - Vector2(18, 0), 17, TITLE)
		tc(g, mid.x + 10, mid.y + 4, "收起" if expanded else "菜单", 12, IVORY, true)
		g.draw_rect(Rect2(hit.end.x, mid.y - 10, 1, 19), Art.HAIR)
		return
	button(g, hit.grow_individual(0, -7, 0, -7), false, false, down)
	var center := hit.get_center()
	UI.icon(g, "menu", center - Vector2(17, 0), IVORY, 1.1)
	tc(g, center.x + 10, center.y + 4.5, "收起" if expanded else "菜单", 13, IVORY)


static func rail(g, y: float) -> void:
	var bounds: Rect2 = UI.content_bounds(g.w)
	Art.rule(g,bounds.position.x,y+1,bounds.size.x,Color("24130ec9"))
	Art.rule(g,bounds.position.x,y,bounds.size.x,Color("f2c27bde"))


static func header(g, title: String, back_key: String, back_label: String, links: Array = []) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	if mist(g):
		vgrad(g,Rect2(0,0,g.w,56),Color("1d1919a6"),Color.TRANSPARENT)
		rail(g,52)
	if back_key == "menu":
		menu(g, "menu", false, true)
	elif mist(g):
		var back := Rect2(menu_box(g).position.x, 3, 78, 44)
		g.buttons[back_key] = back
		ui_icon(g,"back",back.position+Vector2(9,22),12,TITLE)
		tc(g, back.get_center().x+6, 29, back_label, 12, IVORY,true)
		g.draw_rect(Rect2(back.end.x, 14, 1, 20), Art.HAIR)
	else:
		labeled_button(g, back_key, Rect2(menu_box(g).position.x, 3, 78, 44), "‹ " + back_label, false, true, 12)
	var right := 488.0 + ox
	for i in range(links.size() - 1, -1, -1):
		var label: String = NAV_LABELS.get(links[i], links[i])
		var span := maxf(44.0, measure(g, label, 11) + 16)
		right -= span
		var box := Rect2(right, 3, span, 44)
		if mist(g):
			g.buttons[links[i]] = box
			tc(g, box.get_center().x, 29, label, 12, IVORY,true)
			g.draw_rect(Rect2(right-2, 14, 1, 20), Art.HAIR)
		else:
			labeled_button(g, links[i], box, label, false, true, 11)
		right -= 4
	var width := minf(280.0, right - ox - 176.0)
	var cx := minf(320 + ox, right - minf(width, measure(g, title, 18) + 8) * 0.5)
	g._text(cx - width / 2, 30, width, title, 18, TITLE if mist(g) else IVORY)
