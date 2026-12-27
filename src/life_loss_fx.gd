extends RefCounted

# Result-only screen-space effect. All coordinates are already projected by the
# battle renderer. No simulation state, RNG or independent clock is retained.
const IMPACT_AT := 0.70
const DURATION := 1.20
const MAX_TRAILS := 72
const CORE := Color("fff6d7")
const GOLD := Color("ffd078")
const EMBER := Color("df7953")


static func _ink(color: Color, alpha: float) -> Color:
	return Color(color, clampf(alpha, 0.0, 1.0))


static func _pixel(g, at: Vector2, size: float, color: Color) -> void:
	var area := Rect2((at - Vector2.ONE * size * 0.5).round(), Vector2.ONE * size)
	g.draw_rect(area, color)


static func _point(source: Vector2, target: Vector2, progress: float, index: int) -> Vector2:
	var distance := source.distance_to(target)
	var direction := source.direction_to(target)
	var perpendicular := Vector2(-direction.y, direction.x)
	var lane := float(index % 7 - 3) / 3.0
	var bend := perpendicular * lane * minf(distance * 0.12, 24.0)
	var travel := pow(progress, 1.42)
	return source.lerp(target, travel) + bend * sin(travel * PI)


static func _flight(g, sources: PackedVector2Array, target: Vector2, age: float, team: Color) -> void:
	var stride := maxi(1, ceili(float(sources.size()) / MAX_TRAILS))
	var light := CORE.lerp(team.lightened(0.35), 0.12)
	var halo := GOLD.lerp(team.lightened(0.20), 0.32)
	var core_size := 3.0 if stride == 1 else 2.0
	for i in sources.size():
		var source := sources[i]
		var ignite := float(i % 7) * 0.009
		var launch := 0.115 + float(i % 5) * 0.018
		var glow := smoothstep(ignite, ignite + 0.055, age)
		if glow <= 0.0:
			continue
		var progress := clampf((age - launch) / (IMPACT_AT - launch), 0.0, 1.0)
		var at := _point(source, target, progress, i)
		# Every visible source gets a bright core. Keep the more expensive halo
		# and streak on a deterministic subset when many companies are alive.
		if i % stride == 0:
			if progress > 0.0:
				var previous := _point(source, target, maxf(0.0, progress - 0.11), i)
				var tail := at + (previous - at).limit_length(18.0)
				g.draw_line(tail.round(), at.round(), _ink(halo, 0.9 * glow), 2.0)
				_pixel(g, tail.lerp(at, 0.58), 2.0, _ink(light, 0.8 * glow))
			else:
				_pixel(g, at + Vector2.UP * 2.0, 2.0, _ink(halo, 0.78 * glow))
				_pixel(g, at, 5.0, _ink(halo, 0.64 * glow))
		_pixel(g, at, core_size, _ink(light, glow))


static func _impact(g, target: Vector2, age: float, team: Color) -> void:
	var since := age - IMPACT_AT
	var progress := clampf(since / (DURATION - IMPACT_AT), 0.0, 1.0)
	var fade := 1.0 - smoothstep(0.16, 1.0, progress)
	var accent := GOLD.lerp(team.lightened(0.25), 0.30)
	# A faceted shock ring leaves the avatar's center open after the brief hit.
	var radius := lerpf(13.0, 29.0, 1.0 - pow(1.0 - progress, 2.0))
	for i in 8:
		var start := Vector2.from_angle(TAU * float(i) / 8.0)
		var end := Vector2.from_angle(TAU * (float(i) + 0.74) / 8.0)
		g.draw_line((target + start * radius).round(), (target + end * radius).round(), _ink(EMBER, fade * 0.86), 2.0)
		g.draw_line((target + start * (radius - 2.0)).round(), (target + end * (radius - 2.0)).round(), _ink(CORE, fade * 0.9), 1.0)
	# Unequal pixel fragments read as a single hard burst, not a screen flash.
	for i in 12:
		var direction := Vector2.from_angle((float(i) + 0.4) * TAU / 12.0)
		var reach := lerpf(10.0, 25.0 + float(i % 4) * 2.0, 1.0 - pow(1.0 - progress, 2.0))
		var at := target + direction * reach
		var tail := at - direction * lerpf(8.0, 2.0, progress)
		g.draw_line(tail.round(), at.round(), _ink(accent if i % 3 != 0 else EMBER, fade), 2.0 if i % 3 == 0 else 1.0)
		_pixel(g, at, 2.0, _ink(CORE if progress < 0.25 else EMBER, fade))
	var flash := 1.0 - smoothstep(0.0, 0.16, since)
	if flash > 0.0:
		var arm := lerpf(18.0, 8.0, 1.0 - flash)
		g.draw_line((target + Vector2.LEFT * arm).round(), (target + Vector2.RIGHT * arm).round(), _ink(EMBER, flash), 4.0)
		g.draw_line((target + Vector2.UP * arm).round(), (target + Vector2.DOWN * arm).round(), _ink(EMBER, flash), 4.0)
		g.draw_line((target + Vector2.LEFT * arm).round(), (target + Vector2.RIGHT * arm).round(), _ink(GOLD, flash), 2.0)
		g.draw_line((target + Vector2.UP * arm).round(), (target + Vector2.DOWN * arm).round(), _ink(GOLD, flash), 2.0)
		g.draw_line((target + Vector2(-9, -9) * flash).round(), (target + Vector2(9, 9) * flash).round(), _ink(accent, flash), 2.0)
		g.draw_line((target + Vector2(-9, 9) * flash).round(), (target + Vector2(9, -9) * flash).round(), _ink(accent, flash), 2.0)
		_pixel(g, target, 11.0, _ink(accent, flash))
		_pixel(g, target, 7.0, _ink(CORE, flash))


static func draw(g, sources: PackedVector2Array, target: Vector2, age: float, winner_color: Color) -> void:
	if age < 0.0 or age >= DURATION:
		return
	if age < IMPACT_AT:
		_flight(g, sources, target, age, winner_color)
	else:
		_impact(g, target, age, winner_color)
