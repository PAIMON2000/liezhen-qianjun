extends RefCounted

# Atlas coordinates are independent of the viewport and the current city owner.
const Realm = preload("res://src/realm.gd")
const SIZE = Vector2(1240, 560)
const BATTLEFIELDS = [1, 3, 1, 5, 5, 4, 2, 8, 6, 7, 9, 6, 9, 3, 6, 7]
# Signed offsets at the midpoint of roads that skirt a third settlement.
const DETOURS = {
	Vector2i(0, 2): -15, Vector2i(9, 48): 8, Vector2i(22, 76): -12,
	Vector2i(37, 39): 11, Vector2i(64, 65): -19, Vector2i(80, 81): 22,
}

static func battlefield(city: int) -> int:
	return BATTLEFIELDS[Realm.origin(city)]

static func site(city: int) -> Vector2:
	var entry = Realm.CITIES[city]
	return Vector2(entry[1], entry[2])

static func town_width(city: int) -> float:
	if city < 32:
		return 32.0 if city % 2 == 0 else 26.0
	return 21.0

# The baked roads and the live march highlights must follow the same bends.
# Always generate the curve from the lower id, even for a return trip.
static func route(start: int, finish: int) -> PackedVector2Array:
	var a := site(mini(start, finish))
	var b := site(maxi(start, finish))
	var span := a.distance_to(b)
	var side := a.direction_to(b).orthogonal()
	var key := Vector2i(mini(start, finish), maxi(start, finish))
	var arc := minf(span * 0.1, 9.0) * (-1 if (start + finish) % 2 else 1)
	var steps := ceili(span / 1.5)
	var path := PackedVector2Array()
	for k in steps + 1:
		var t := float(k) / steps
		var bend: float = sin(t * PI) * DETOURS.get(key, arc * (0.65 + 0.55 * cos(t * PI)))
		path.append(a.lerp(b, t) + side * bend)
	if start > finish:
		path.reverse()
	return path
