extends RefCounted

static func range_outline(center: Vector2, offsets: PackedVector2Array, reach: float, facing: Vector2, arc: float) -> PackedVector2Array:
	var ring = PackedVector2Array()
	var sector = facing.length_squared() > 0
	var steps = 64 if sector else 128
	for i in range(steps + 1 if sector else steps):
		var angle = facing.angle() + (float(i) / steps - 0.5) * arc if sector else TAU * i / steps
		var ray = Vector2.from_angle(angle)
		var farthest = 0.0
		for offset in offsets:
			var side = offset.cross(ray)
			var chord = reach * reach - side * side
			if chord >= 0:
				farthest = maxf(farthest, offset.dot(ray) + sqrt(chord))
		ring.append(center + ray * farthest)
	return ring
