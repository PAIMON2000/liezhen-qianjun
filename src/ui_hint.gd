extends RefCounted

const AT = preload("res://src/ui_a_theme.gd")

var text := ""
var left := 0.0
var point := Vector2.ZERO
var phase := ""

func show_hint(g, value: String, local: Vector2, card: Rect2) -> void:
	text = value
	left = 1.8
	point = Vector2(local.x, card.position.y - 5)
	phase = g.game.phase
	g.queue_redraw()

func tick(g, delta: float) -> void:
	if left <= 0.0: return
	if phase != g.game.phase or g.dialog != "" or g.settings_open:
		left = 0.0
	else:
		left = maxf(0.0, left - delta)
	if left <= 0.0: g.queue_redraw()

func box(g) -> Rect2:
	var bounds: Rect2 = g.UI.content_bounds(g.w, g.h).grow(-3)
	var width := minf(ceilf(AT.measure(g, text, 14)) + 16, bounds.size.x)
	var size := Vector2(width, 24)
	var at := point - Vector2(width / 2, size.y)
	return Rect2(at.clamp(bounds.position, bounds.end - size), size)

func draw(g) -> void:
	if left <= 0.0 or phase != g.game.phase or g.dialog != "" or g.settings_open: return
	var area := box(g)
	AT.Art.surface(g, g.UI.skin(g), area, "panel")
	g.renderer.inscription(g, area.position.x + 4, g.UI.text_baseline(area, 14), area.size.x - 8, text, 14, g.WHITE)
