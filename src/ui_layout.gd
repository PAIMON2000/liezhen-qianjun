extends RefCounted

static func score_bounds(width: float) -> Rect2:
	return Rect2(width / 2 - 182, 0, 364, 60)

static func soldiers_bounds(points: PackedVector2Array, pad: float) -> Dictionary:
	if points.is_empty(): return {"top": 0.0, "bottom": 0.0, "rect": Rect2()}
	var left = INF
	var right = -INF
	var top = INF
	var bottom = -INF
	for point in points:
		left = minf(left, point.x)
		right = maxf(right, point.x)
		top = minf(top, point.y)
		bottom = maxf(bottom, point.y)
	return {
		"top": top,
		"bottom": bottom,
		"rect": Rect2(Vector2(left, top) - Vector2.ONE * pad,
			Vector2(right - left, bottom - top) + Vector2.ONE * pad * 2),
	}

static func ribbon_keys(draft: bool, folded: bool, stats_available: bool, replaying: bool, duel, policies: bool, chart_open: bool) -> Array:
	var keys := []
	if draft or not folded:
		if stats_available: keys.append("battle_stats")
		if not replaying and (draft or not duel): keys.append("book")
		if draft or policies: keys.append("policies")
		if chart_open:
			keys.append("toggle_flags")
			keys.append("mini_map")
		keys.append("toggle_marks")
	return keys
