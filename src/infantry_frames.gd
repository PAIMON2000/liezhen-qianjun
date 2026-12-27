extends "res://src/unit_motion.gd"

# Art anchors in 32 px portraits. The tip of each bow, its grip and the
# height of a projectile vary with the pose in the source sheet.
const BOW = {
	3: [20, 4, 25, 14, 23], 17: [24, 10, 27, 21, 28], 25: [22, 1, 25, 19, 28],
	34: [20, 2, 26, 17, 29], 37: [23, 4, 27, 16, 28], 45: [23, 6, 27, 16, 27],
	50: [21, 6, 26, 17, 27], 57: [21, 4, 27, 16, 27], 66: [21, 6, 26, 17, 27],
	74: [19, 5, 26, 15, 27], 82: [19, 6, 26, 16, 27], 90: [20, 7, 26, 17, 27],
	98: [19, 7, 26, 17, 27], 101: [20, 7, 26, 17, 27], 114: [19, 6, 26, 16, 27],
	121: [20, 6, 26, 16, 27], 125: [20, 6, 26, 16, 27],
}
const CROSSBOW = {5: 14, 9: 19, 18: 20, 106: 17}
const FIREARM = {28: 18, 51: 18, 107: 16, 117: 14}
const THROW = [42, 99]
# The ready pose also doubles as the braced stance in combat.
const PIKE = [2, 8, 10, 16, 19, 23, 33, 44, 49, 56, 65, 72, 76, 81, 89, 92, 97, 105, 108, 113, 122, 124]
const SHIELD = [0, 7, 13, 15, 32, 35, 40, 48, 61, 64, 73, 77, 80, 88, 96, 102, 104, 120, 126]

# Grip at the lower left of the exposed part of the weapon. Swing the
# original pixels so that unique blades, pennants and axe heads survive.
const GRIP = {
	1: Vector2i(20, 15), 2: Vector2i(17, 20), 7: Vector2i(19, 18),
	8: Vector2i(17, 17), 10: Vector2i(21, 16), 11: Vector2i(19, 18),
	13: Vector2i(23, 15), 16: Vector2i(17, 18), 19: Vector2i(19, 21),
	23: Vector2i(19, 16), 26: Vector2i(20, 19), 33: Vector2i(19, 18),
	38: Vector2i(20, 18), 41: Vector2i(22, 20), 43: Vector2i(22, 22),
	44: Vector2i(19, 14), 46: Vector2i(17, 19), 48: Vector2i(20, 18),
	49: Vector2i(18, 17), 52: Vector2i(19, 18), 56: Vector2i(19, 17),
	65: Vector2i(19, 17), 68: Vector2i(21, 18), 72: Vector2i(18, 17),
	76: Vector2i(18, 18), 78: Vector2i(17, 20), 80: Vector2i(21, 16),
	81: Vector2i(18, 17), 84: Vector2i(21, 17), 85: Vector2i(18, 17),
	89: Vector2i(18, 17), 91: Vector2i(21, 18), 92: Vector2i(19, 12),
	94: Vector2i(21, 19), 96: Vector2i(21, 16), 97: Vector2i(18, 17),
	100: Vector2i(21, 19), 102: Vector2i(21, 14), 103: Vector2i(20, 24),
	104: Vector2i(22, 16), 105: Vector2i(18, 17), 108: Vector2i(18, 15),
	112: Vector2i(21, 20), 113: Vector2i(19, 17), 115: Vector2i(20, 17),
	120: Vector2i(21, 15), 122: Vector2i(19, 17), 124: Vector2i(19, 17),
}

func render(kind: int, frame: int, small: bool) -> void:
	if frame < WALK:
		_march(kind, frame, small)
	elif frame >= BASH:
		_push(frame - BASH, small)
	elif frame == STRIKE + 2:
		part(Rect2i(Vector2i.ZERO, base.get_size()), 0, 0)
	elif kind in BOW:
		_draw_bow(kind, frame - READY, small)
	elif kind in CROSSBOW or kind in FIREARM:
		_recoil(kind, frame - READY, small)
	elif kind in THROW:
		_throw(kind, frame - READY, small)
	else:
		_melee(kind, frame - READY, small)

func _march(kind: int, frame: int, small: bool) -> void:
	var n = base.get_width()
	var floor_y = base.get_used_rect().end.y - 1
	var hem = floor_y - (1 if small else 4)
	# The boots often sit left of the portrait centre. Find the stance
	# independently of the weapon and plume, including in the 9 px kit.
	var shoes = base.get_region(Rect2i(0, floor_y - 1, n, 2)).get_used_rect()
	var mid = (shoes.position.x + shoes.end.x) / 2
	var bob = -int(frame % 3 == 1)
	var sway = 0 if small else int(frame in [1, 2])
	for leg in 2:
		var phase = (frame + 3 * leg) % WALK
		var shade = WOOD if leg else SHADE
		if small:
			var dx = [-2, -1, 1, 2, 1, -1][phase]
			var foot = Vector2i(mid + dx, floor_y - int(LIFT[phase] > 0))
			var hip = Vector2i(mid + leg * 2 - 1, hem + bob)
			line(hip, foot, INK, 2)
			box(foot.x - 1, foot.y, 2, 1, INK)
			box(foot.x, foot.y - 1, 1, 1, shade)
		else:
			var x = mid + signi(STEP[phase]) * 2
			var foot = Vector2i(mid + STEP[phase] * 3 / 2, floor_y - LIFT[phase])
			var knee = Vector2i(mid + STEP[phase] + LIFT[phase], hem + 1 - LIFT[phase])
			line(Vector2i(x + sway, hem - 2 + bob), knee, INK, 5)
			line(knee, foot - Vector2i.DOWN, INK, 4)
			line(knee, foot - Vector2i.DOWN, shade, 2)
			box(foot.x - 2, foot.y - 2, 6, 3, INK)
			box(foot.x - 1, foot.y - 1, 4, 1, shade)
	part(Rect2i(0, 0, n, hem), sway, bob)
	if kind in SHIELD or kind in [44, 92]:
		var x = mid + (1 if small else 3)
		part(Rect2i(x, hem, n - x, n - hem), sway, bob)

# Keep both feet planted during wind-up, contact and recovery. A cutout
# above/right of the grip is drawn separately in the new hand position.
func _lean(dx: int, grip: Vector2i = Vector2i.ZERO, kind: int = -1) -> void:
	var n = base.get_width()
	var ground = base.get_used_rect().end.y - 1
	for y in n:
		var width = grip.x if y < grip.y else n
		var left = roundi(n * 0.34) if kind == 42 and y < n * 0.56 else 0
		# The serpent headdress overlaps the blade above the hilt.
		if kind == 103 and y < n / 2:
			width = roundi(n * 0.81)
		var weight = clampf((ground - y) / (n * 0.35), 0.0, 1.0)
		part(Rect2i(left, y, width - left, 1), roundi(dx * weight), 0)

func _push(p: int, small: bool) -> void:
	var n = base.get_width()
	var dx = [1, 0][p] if small else [4, 1][p]
	_lean(dx)
	if p == 0:
		line(Vector2i(n * 2 / 3, n / 2), Vector2i(n, n / 2), SHADE, 1 if small else 3)

func _draw_bow(kind: int, p: int, small: bool) -> void:
	var bow = BOW[kind]
	var n = base.get_width()
	var scale = n / 32.0
	var dx = [1, -1, 0][p] if small else [1, -2, -1][p]
	_lean(dx)
	var y = roundi(bow[3] * scale)
	var grip = Vector2i(roundi(bow[2] * scale) + dx, y)
	var pull = Vector2i(roundi([9, 22, 17][p] * scale) + dx, y)
	var x = roundi(bow[0] * scale) + dx
	var string = Color("ffefc599")
	if kind == 25 and not small:
		line(Vector2i(22 + dx, 7), Vector2i(20 + dx, 13), SHADE)
	for tip in [bow[1], bow[4]]:
		line(Vector2i(x, roundi(tip * scale)), pull, string)
	if p == 0:
		line(pull, grip + Vector2i(1 if small else 5, 0), GOLD)
	elif p == 1:
		line(grip, Vector2i(n + (2 if small else 6), y), WHITE)
	if not small:
		box(pull.x - 2, pull.y - 1, 4, 3, INK)
		box(pull.x - 1, pull.y - 1, 2, 2, WOOD)

func _recoil(kind: int, p: int, small: bool) -> void:
	var n = base.get_width()
	if small and kind in CROSSBOW and p == 2:
		# Recoil is only one pixel here. Dip the shoulders before returning to idle.
		var hem = base.get_used_rect().end.y - 2
		part(Rect2i(0, hem, n, n - hem), 0, 0)
		part(Rect2i(0, 0, n, hem), -1, 1)
		return
	var dx = [1, -1, 0][p] if small else [1, -3, -1][p]
	_lean(dx)
	if p == 1 and kind not in FIREARM:
		var y = roundi(CROSSBOW[kind] * n / 32.0)
		var x = base.get_used_rect().end.x + dx
		line(Vector2i(x - 1, y), Vector2i(n + (2 if small else 6), y), WHITE)

func _throw(kind: int, p: int, small: bool) -> void:
	var n = base.get_width()
	var dx = [-1, 1, 1][p] if small else [-3, 4, 2][p]
	if p == 0:
		_lean(dx)
		return
	# A released projectile already has a sprite in the simulation.
	var cut = Vector2i(n * 13 / 16, n * 3 / 4) if kind == 42 else Vector2i(n * 5 / 8, n * 5 / 8)
	_lean(dx, cut, kind)
	_reach(n, dx, p, small)

func _reach(n: int, dx: int, p: int, small: bool) -> void:
	var fist = Vector2i(n * 7 / 8 + dx, n / 2 + (p - 1) * n / 5)
	var shoulder = Vector2i(n / 2 + dx, n * 3 / 5)
	line(shoulder, fist, INK, 2 if small else 5)
	line(shoulder, fist, WOOD, 1 if small else 3)
	if not small:
		box(fist.x - 2, fist.y - 3, 5, 6, INK)
		box(fist.x - 1, fist.y - 2, 3, 4, GOLD)
		box(fist.x - 1, fist.y - 2, 2, 1, WHITE)

func _melee(kind: int, p: int, small: bool) -> void:
	var pike = kind in PIKE
	var shield = kind in SHIELD
	var dx = [-1, 1, 1][p] if small else [-2, 3, 2][p]
	var n = base.get_width()
	var reach = n + (2 if small else (8 if pike else 4))
	var y = n / 2
	if not small and kind in GRIP:
		var origin = GRIP[kind]
		var hand = origin + Vector2i(dx, 0)
		var end = hand + Vector2i([0, 4, 2][p], [-2, -1, 1][p])
		var angle = [30, 44, 54][p] if pike else [-20, 46, 79][p]
		_lean(dx, origin, kind)
		line(hand, end, INK, 5)
		line(hand, end, WOOD, 3)
		_pivot(origin, end, deg_to_rad(angle), kind)
		y = end.y
	elif shield:
		# Strike from behind the intact shield rim.
		if p > 0:
			var tip = Vector2i(reach - p, y + (p - 1) * n / 7)
			line(Vector2i(n / 2, y), tip, INK, 2 if small else 4)
			line(Vector2i(n / 2, y), tip, STEEL, 1 if small else 2)
		_lean(dx)
	elif kind == 47:
		_lean(dx)
		if p > 0:
			_reach(n, dx, p, small)
	else:
		var cut = Vector2i.ZERO
		if p > 0 or pike:
			if small and kind in GRIP:
				cut = Vector2i((Vector2(GRIP[kind]) * (n / 32.0)).round())
			elif kind == 29:
				cut = Vector2i(n * 23 / 32, n * 14 / 32)
		_lean(dx, cut, kind)
		if p > 0 or pike:
			var tip_y = [y - 1, y, y + n / (6 if pike else 3)][p]
			var tip = Vector2i(reach - absi(p - 1), tip_y)
			var hand = Vector2i(n * 2 / 3 + dx, y + n / 8)
			line(hand, tip, INK, 2 if small else 4)
			line(hand, tip, STEEL, 1 if small else 2)
			line(tip - Vector2i(2, 0), tip, WHITE)

# Sample backwards in the rotated rectangle to avoid holes between texels.
func _pivot(origin: Vector2i, hand: Vector2i, angle: float, kind: int) -> void:
	var bounds = Rect2i(origin.x, 0, 32 - origin.x, origin.y)
	var rotation = Transform2D(angle, Vector2(hand))
	var target = rotation * Rect2(Vector2(0, -origin.y), Vector2(bounds.size))
	var inverse = rotation.affine_inverse()
	var area = Rect2i(target.grow(1)).intersection(Rect2i(-PAD, tile.get_size()))
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var source = origin + Vector2i((inverse * Vector2(x, y)).round())
			if kind == 103 and source.y < 16 and source.x < 26:
				continue
			if bounds.has_point(source):
				var color = base.get_pixelv(source)
				if color.a > 0.0:
					tile.set_pixelv(PAD + Vector2i(x, y), color)
