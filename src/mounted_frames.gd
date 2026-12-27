extends "res://src/unit_motion.gd"

# Back leg, front leg, bottom of tack, saddle seam, rider centre, coat.
# These anchors belong to each 32 px portrait, including the two draught teams.
const MOUNTS = {
	4: [8, 22, 24, 13, 14, "985533"],
	31: [8, 21, 27, 14, 15, "e2e0d7"],
	12: [9, 21, 26, 12, 13, "584560"],
	20: [8, 21, 27, 13, 14, "514354"],
	22: [18, 26, 27, 18, 11, "bc6e3a"],
	27: [10, 22, 27, 14, 16, "4d3644"],
	36: [8, 20, 26, 14, 14, "aa5636"],
	53: [8, 20, 26, 14, 14, "8b5033"],
	54: [10, 22, 28, 14, 14, "d5c6b4"],
	58: [10, 21, 27, 14, 14, "ac6235"],
	59: [10, 22, 27, 14, 14, "984821"],
	60: [7, 18, 27, 13, 12, "514356"],
	62: [9, 21, 27, 13, 13, "d9d0ce"],
	63: [8, 21, 27, 14, 13, "603c39"],
	67: [7, 19, 27, 14, 13, "d8904c"],
	69: [10, 21, 27, 13, 14, "ae592f"],
	70: [9, 21, 27, 14, 14, "4c3b45"],
	75: [9, 20, 27, 14, 13, "924a2a"],
	79: [9, 21, 28, 14, 13, "60413b"],
	83: [10, 21, 27, 14, 14, "a55631"],
	86: [9, 20, 27, 14, 13, "e4dddb"],
	87: [6, 18, 27, 12, 10, "8a8196"],
	93: [8, 19, 26, 13, 13, "a0522d"],
	95: [17, 26, 27, 17, 10, "a9582f"],
	109: [9, 21, 27, 12, 14, "954626"],
	110: [8, 20, 28, 14, 13, "ded5df"],
	116: [8, 20, 27, 14, 14, "5c3a3b"],
	118: [10, 23, 27, 14, 14, "a45630"],
	123: [9, 21, 27, 14, 13, "4b3544"],
	127: [9, 21, 28, 14, 13, "ddd7d9"],
}
const SHOOTERS = [12, 59, 62, 69, 86, 93, 109]
const CARTS = [22, 95]
const SABRES = [4, 31, 53, 58, 67, 83, 116, 118, 127]

# Hooves travel backwards during support. Forelegs fold underneath as the
# hind pair overtakes, then reach ahead during suspension. The far side leads.
const FORE_X = [6, 3, 0, -3, -1, 4]
const FORE_Y = [2, 0, 0, 1, 3, 3]
const HIND_X = [-5, -3, 2, 4, 1, -2]
const HIND_Y = [2, 3, 3, 0, 0, 0]
const RISE = [-1, 0, 0, 0, 0, -1]

var _kind: int
var _scale: float
var _profile: Array
var _width: int
var _small: bool

func render(kind: int, frame: int, small: bool, gait: int = -1, reverse: bool = false) -> void:
	_kind = kind
	_profile = MOUNTS[kind]
	_width = base.get_width()
	_scale = _width / 32.0
	_small = small
	if frame < WALK:
		gait = frame
	var moving = gait >= 0
	var cart = kind in CARTS
	var hip = _px(_profile[2])
	var seam = _px(_profile[3])
	var rise = 0
	if moving:
		if kind == 87:
			rise = -int(gait == 2 or gait == 5)
		elif kind == 67:
			rise = -int(gait == 1 or gait == 4)
		else:
			rise = RISE[gait]
		if small:
			hip = _width - 3
		_legs(gait, hip, rise)
	else:
		hip = _width

	# Leave the horse looking the way it travels. The rider alone turns back.
	var upper = _px(_profile[4])
	var shift = 0
	var firing = frame >= READY and frame < BASH
	if firing:
		shift = [1, -2, -1, 0][frame - READY] if kind in SHOOTERS else [-1, 3, 2, 0][frame - READY]
	elif frame >= BASH:
		shift = 2 if frame == BASH else 0
	elif moving and not small:
		shift = [1, 0, 0, -1, 0, 1][gait]
	if small and shift != 0:
		shift = signi(shift)
	var body = 0 if moving else roundi(shift * 0.4)
	var saddle = rise if not cart else 0
	var nod = 0
	if moving and not small and not cart:
		nod = [0, 1, 1, 0, -1, -1][gait]
	if kind == 87 and not small and moving:
		# The end of the trunk extends below the saddle blanket.
		part(Rect2i(23, hip, 9, _width - hip), body, rise + nod)
	if cart:
		_cart(hip, seam, gait, rise)
	else:
		var neck = _px(_profile[1] + 1)
		part(Rect2i(0, seam, neck, hip - seam), body, rise)
		part(Rect2i(neck, seam, _width - neck, hip - seam), body, rise + nod)

	var lean = nod if not small else 0
	var top = base.get_region(Rect2i(0, 0, _width, seam + maxi(0, -lean)))
	if reverse:
		top.flip_x()
		upper = upper * 2 - _width
		shift = -shift
	else:
		upper = 0
	var act = frame >= READY and frame <= STRIKE + 1
	# Retract the original raised tip before extending the attacking arm.
	if act and not cart and kind != 87 and kind not in SHOOTERS:
		var cut = _px(20)
		top.fill_rect(Rect2i(cut, 0, _width - cut, maxi(1, seam - _px(2))), Color.TRANSPARENT)
	tile.blend_rect(top, Rect2i(Vector2i.ZERO, top.get_size()), PAD + Vector2i(upper + shift, saddle + lean))
	if act:
		_action(frame - READY, shift, saddle + lean, reverse)

func _px(value: int) -> int:
	return roundi(value * _scale)

func _legs(gait: int, hip: int, rise: int) -> void:
	var coat = Color(_profile[5])
	var heavy = _kind == 87
	var cart = _kind in CARTS
	var reach = 0.55 if cart else (0.75 if _profile[2] >= 27 else 1.0)
	for far in [true, false]:
		for fore in [false, true]:
			var t = (gait + int(far)) % WALK
			var root_x = _px(_profile[int(fore)]) + (-1 if far else 1)
			var dx = FORE_X[t] if fore else HIND_X[t]
			var lift = FORE_Y[t] if fore else HIND_Y[t]
			if heavy or _kind == 67:
				# The camel paces laterally. The elephant always has support.
				t = (gait + 3 * int(far) + (int(fore) if heavy else 0)) % WALK
				dx = [3, 1, -1, -3, -1, 2][t]
				lift = [0, 0, 0, 0, 1, 1][t] if heavy else [0, 0, 0, 1, 3, 2][t]
			var toe_x = root_x + roundi(_scale * reach * dx)
			var toe_y = _width - 1 - (int(lift >= 2 or (heavy and lift > 0)) if _small else lift)
			var ankle = Vector2i(toe_x, toe_y - int(not _small))
			var bend = (1 if fore else -1) * (1 if _small else 2) if lift > 0 and not heavy else 0
			var knee = Vector2i(roundi((root_x + toe_x) * 0.5) + bend, (hip + rise + ankle.y) / 2)
			if _small:
				knee.y = mini(knee.y, ankle.y - 1)
			var root = Vector2i(root_x, hip + rise - 2)
			var fill = coat.darkened(0.47 if far else 0.08)
			if _small:
				line(root, knee, INK, 2 if heavy else 1)
				line(knee, ankle, INK, 2 if heavy else 1)
				box(ankle.x, ankle.y, 2 if heavy or not far else 1, 1, INK)
				if not far:
					box(knee.x, knee.y, 1, 1, fill)
				continue
			var thick = 5 if heavy else (2 if cart else 3)
			var hoof = 5 if heavy else (2 if cart else 3)
			line(root, knee, INK, thick + 1)
			line(knee, ankle, INK, thick)
			line(root, knee, fill, thick - 1)
			line(knee, ankle, fill, thick - 2)
			box(toe_x - hoof / 2, toe_y, hoof, 1, INK)
			if not far:
				box(toe_x, toe_y - 1, 2 if heavy else 1, 1, coat.lightened(0.18))

func _cart(hip: int, seam: int, gait: int, rise: int) -> void:
	var hitch = _px(14)
	part(Rect2i(0, seam, hitch, _width - seam), 0, 0)
	part(Rect2i(hitch, seam, _width - hitch, hip - seam), 0, rise)
	if gait < 0:
		return
	var hub = Vector2i(_px(8 if _kind == 22 else 6), _px(26))
	var radius = 1.5 if _small else 3.5
	for i in 4:
		var end = hub + Vector2i((Vector2.RIGHT.rotated((i + gait / 6.0) * PI / 2) * radius).round())
		line(hub, end, WOOD if i % 2 else GOLD)
	box(hub.x, hub.y, 1, 1, INK)

func _action(p: int, shift: int, dy: int, reverse: bool) -> void:
	var facing = -1 if reverse else 1
	var grip = Vector2i(_px(_profile[4] + 2 * facing) + shift, _px(11) + dy)
	if _kind in CARTS or _kind == 87:
		return
	if _kind in SHOOTERS:
		var point = Vector2i(_px(_profile[4] + 13 * facing) + shift, _px(8) + dy)
		if _kind in [12, 109]:
			line(grip, point, INK, 1 if _small else 3)
			line(grip, point, STEEL)
		else:
			var bow = point - Vector2i(facing * _px(3), 0)
			var pull = grip + Vector2i(facing * _px([-4, 6, 4][p]), 0)
			for side in [-1, 1]:
				var tip = bow + Vector2i(-facing * _px(3), side * _px(7))
				line(tip, pull, Color("f6dfb7"))
				line(tip, bow, WOOD, 1 if _small else 2)
				line(tip, bow, GOLD)
			if p < 2:
				var arrow = Vector2i(point.x + facing * (1 if not p else _px(7)), point.y)
				line(pull, arrow, WHITE)
		return
	var sword = _kind in SABRES
	var tip = Vector2i([11, 36, 32][p], [-13, 10, 22][p]) if sword else Vector2i([30, 43, 38][p], [0, 12, 16][p])
	tip = Vector2i(mini(_px(tip.x), _width + 2) if _small else _px(tip.x), _px(tip.y) + dy)
	var neck = Vector2i(Vector2(tip).lerp(Vector2(grip), 0.3).round())
	line(grip, tip, INK, 2 if _small else 3)
	line(grip, tip, STEEL if sword else WOOD)
	line(neck, tip, WHITE, 1 if _small else 2)
	if not _small:
		box(grip.x - 1, grip.y - 1, 3, 3, GOLD)
		if sword:
			var shine = Vector2i(Vector2(grip).lerp(Vector2(tip), 0.62).round())
			line(shine, tip, Color("fff3c4d8"))
