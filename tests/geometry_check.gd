extends SceneTree

const Geometry = preload("res://src/geometry.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var center = Vector2(100, 50)
	var full = Geometry.range_outline(center, PackedVector2Array([Vector2.ZERO]), 10.0, Vector2.ZERO, 0.0)
	check(full.size() == 128, "full circle sample count")
	check(full[0].is_equal_approx(Vector2(110, 50)), "full circle starts at right edge")
	for point in full:
		check(point.distance_to(center) <= 10.001, "full circle stays inside reach")
	var sector = Geometry.range_outline(center, PackedVector2Array([Vector2.ZERO]), 10.0, Vector2.RIGHT, PI)
	check(sector.size() == 65, "sector sample count")
	check(sector[0].distance_to(center) <= 10.001 and sector[-1].distance_to(center) <= 10.001, "sector endpoints stay on circle")
	var offset = Geometry.range_outline(center, PackedVector2Array([Vector2(5, 0)]), 10.0, Vector2.ZERO, 0.0)
	check(offset[0].is_equal_approx(Vector2(115, 50)), "offset shape extends intersection")
	print("Geometry failures ", failures)
	quit(int(failures > 0))
