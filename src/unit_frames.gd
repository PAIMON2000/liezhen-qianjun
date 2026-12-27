extends "res://src/unit_motion.gd"

const Infantry = preload("res://src/infantry_frames.gd")
const EngineFrames = preload("res://src/engine_frames.gd")
const Mounted = preload("res://src/mounted_frames.gd")
const Combat = preload("res://src/campaign_combat.gd")
const PALADIN = 31
const BASE_HEIGHT = 8 * (TILE + 32)
const MOBILE_HEIGHT = TILE + 32
# Each mounted row holds three strike phases and one wind-up, crossed with
# the six hoof positions. Skirmishers have another row facing backwards.
const MOBILE = FRAMES
const WIND_UP = MOBILE + 3 * WALK
const BACK = WIND_UP + WALK
const FALL_TICKS = 12
const POSE_HOLD_TICKS = 4
const FOOT_CADENCE = 2.7
const MOUNTED_CADENCE = 1.8

# Card and book previews run independently of the battle clock. Offset
# background units so the whole roster doesn't march in lockstep.
class Preview:
	const STEPS = 36
	var _time := 0.0
	var tick := 0
	var _start := 0

	func replay() -> void:
		_start = tick

	func pose(slot := -1) -> int:
		var offset := -_start if slot < 0 else (slot + 1) * 5
		var step := posmod(tick + offset, STEPS)
		if step < 8:
			return READY + step / 2
		if step < 24:
			return IDLE + (step - 8) / 8
		return (step - 24) % WALK

	func advance(delta: float) -> bool:
		_time += delta
		var step := int(_time * 10)
		if step == tick:
			return false
		tick = step
		return true

static func portrait_origin(row: int, strip: bool) -> Vector2i:
	if strip:
		return Vector2i(row * 32, 80)
	return Vector2i(128, 0) if row == 7 else Vector2i(row % 4 * 32, row / 4 * 32)

static func mini_region(row: int, strip: bool, n: int) -> Rect2i:
	if strip:
		return Rect2i(row * 16, 112, n, n)
	return Rect2i(128 if row == 7 else row * 16, 64, n, n)

static func _kind(first: int, row: int) -> int:
	return PALADIN if first == 0 and row == 7 else first + row

static func mobile_rows(first: int) -> Dictionary:
	var rows = {}
	var next = BASE_HEIGHT
	for row in 8:
		var kind = _kind(first, row)
		if kind in Mounted.MOUNTS:
			rows[kind] = next
			next += MOBILE_HEIGHT * (2 if kind in Mounted.SHOOTERS else 1)
	return rows

static func region(row: int, frame: int, small: bool, n: int, extra_y: int = 0) -> Rect2i:
	var y = row * TILE if not small else 8 * TILE + row * 32
	if frame >= MOBILE:
		y = extra_y + (TILE if small else 0)
		if frame >= BACK:
			y += MOBILE_HEIGHT
			frame -= BACK
		else:
			frame -= MOBILE
	if small:
		return Rect2i(frame * 32 + 4, y + 4, n + 8, n + 8)
	return Rect2i(frame * TILE, y, TILE, TILE)

static func facing_left(m, company, side: int, previous = null) -> bool:
	# The simulation looks at the target on the release tick. Never reverse
	# the entire mount for that one tick or mutate the simulation's facing.
	var heading: Vector2 = m.face
	if company.skirmish and m.moving and not m.pushed.is_zero_approx():
		heading = m.pushed.normalized()
	if absf(heading.x) < 0.1:
		return side == 1 if previous == null else bool(previous)
	return heading.x < 0

static func _steady_family(index: int) -> int:
	if index < WALK:
		return 2
	if index == READY:
		return 4
	if index in [IDLE, IDLE + 1]:
		return 1
	if index >= WIND_UP and index < WIND_UP + WALK:
		return 3
	return 0

static func _steady_pose(family: int, m, company, tick: int) -> int:
	if family == 1:
		return IDLE + int((tick + m.id * 7) % 32 < 12)
	if family == 4:
		return READY
	var gait = _gait(m, company)
	return gait if family == 2 else WIND_UP + gait

static func _gait(m, company) -> int:
	# Distance-driven stride. At the new top speeds a full step still
	# advances at most one of the six poses per 15 Hz simulation tick.
	var cadence := MOUNTED_CADENCE if company.kind in ["rider", "reiter"] else FOOT_CADENCE
	return (int(m.walking * cadence) + m.id * 5) % WALK

static func _shot_pose(m, company, tick: int, desired: int, memory: Dictionary) -> int:
	var last := int(memory.get("sample", tick - 1))
	if tick < last:
		memory.erase("release")
	if tick < last or tick > last + 1:
		memory.erase("preparing")
	memory.sample = tick
	var age: int = tick - m.swing
	if age >= 0 and age < 6:
		# Capture the release even when stationary. Restarting the gallop
		# on the last recovery frame must not turn a forward shot backwards.
		memory.erase("preparing")
		if memory.get("release") != m.swing:
			memory.release = m.swing
			memory.reverse = desired >= BACK
		if desired >= MOBILE:
			return (BACK if memory.reverse else MOBILE) + (desired - MOBILE) % (BACK - MOBILE)
		return desired
	# Confirm a rear-facing wind-up on two distinct simulation ticks.
	# A one-step loss of aim before release can otherwise flash the walk pose.
	if m.moving and m.cool > tick and m.cool - tick <= 3 and (desired < WALK or desired >= MOBILE):
		if desired >= BACK and m.cool - tick == 3:
			memory.preparing = tick
		if memory.has("preparing") and tick == memory.preparing + 1 and desired < BACK:
			memory.erase("preparing")
		if memory.has("preparing") and tick > memory.preparing:
			return BACK + 3 * WALK + _gait(m, company)
		if desired >= BACK: return desired - BACK + MOBILE
	else:
		memory.erase("preparing")
	return desired

static func pose_stable(m, company, tick: int, men: Array, idle: bool, memory: Dictionary) -> int:
	var desired := pose(m, company, tick, men, idle)
	if company.skirmish and not idle and m.hp > 0:
		desired = _shot_pose(m, company, tick, desired, memory)
	var previous := int(memory.get("pose", desired))
	var previous_family := int(memory.get("family", 0))
	var old_steady := _steady_family(previous)
	var new_steady := _steady_family(desired)
	if old_steady > 0 and new_steady > 0 and old_steady != new_steady \
			and tick >= int(memory.get("family_tick", tick)) \
			and tick - int(memory.get("family_tick", tick)) < POSE_HOLD_TICKS:
		desired = _steady_pose(old_steady, m, company, tick)
	var family := _steady_family(desired)
	if family != previous_family:
		memory["family_tick"] = tick
	memory["family"] = family
	memory["pose"] = desired
	return desired

static func passing(company) -> bool:
	if company.kind != "rider": return false
	if company is Dictionary:
		return company.get("charge_through_ticks", 0) > 0 and company.get("routed", -1) < 0
	return company.charge_through_ticks > 0 and company.routed < 0

static func pose(m, company, tick: int, men: Array = [], idle: bool = false) -> int:
	if m.hp <= 0:
		return FALL + clampi((tick - m.died) / 3, 0, 2)
	if idle:
		return IDLE + int((tick + m.id * 7) % 32 < 12)
	var elapsed: int = tick - m.swing
	var mounted: bool = company.kind in ["rider", "reiter"] and (m.moving or passing(company))
	var gait = _gait(m, company)
	var until: int = m.cool - tick
	var preparing: bool = not company.fallback and m.aim >= 0 and until > 0 and until <= 3
	if mounted and (elapsed < 6 or (preparing and company.skirmish)):
		var offset = MOBILE
		if company.skirmish and m.aim >= 0 and m.aim < men.size():
			var direction: float = men[m.aim].pos.x - m.pos.x
			if direction * m.pushed.x < 0:
				offset = BACK
		return offset + (elapsed / 2 if elapsed < 6 else 3) * WALK + gait
	if elapsed < 6:
		if m.swing_bash:
			return BASH + int(elapsed >= 2)
		return STRIKE + elapsed / 2
	if tick - m.blocked_at < 3:
		return BLOCK
	if tick - m.hit < 2:
		return HURT
	if m.moving or mounted:
		# Cavalry raises the sabre for the whole gallop, not only at full run-up.
		if company.kind == "rider" and (m.run_up > 0.5 or passing(company)):
			return WIND_UP + gait
		# An opening melee swing has no preceding cooldown. Lift the arm
		# on approach, without giving the ranks behind it a phantom attack.
		if not mounted and not company.ranged and company.kind != "thrower" and until <= 0 \
				and m.aim >= 0 and m.aim < men.size():
			var foe = men[m.aim]
			var closing: Vector2 = m.pushed - foe.pushed
			if foe.hp > 0 and (foe.pos - m.pos - closing * 2).length_squared() <= company.reach * company.reach:
				return READY
		return gait
	if preparing or company.braced:
		return READY
	return IDLE + int((tick + m.id * 7) % 32 < 12)

static func path(faction: int, away: bool) -> String:
	return "res://src/motion/%02d_%s.png" % [faction, "away" if away else "home"]

func build(sheet: Image, first: int, sizes: Array) -> Image:
	var extra = mobile_rows(first)
	var height = BASE_HEIGHT
	for kind in extra:
		height += MOBILE_HEIGHT * (2 if kind in Mounted.SHOOTERS else 1)
	var columns = FRAMES if extra.is_empty() else 4 * WALK
	var atlas = Image.create(columns * TILE, height, false, Image.FORMAT_RGBA8)
	tile = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	var foot = Infantry.new()
	var engines = EngineFrames.new()
	var riders = Mounted.new()
	for row in 8:
		var kind = _kind(first, row)
		var rig = riders if kind in extra else (engines if kind in EngineFrames.WHEELS else foot)
		rig.tile = tile
		var count = FRAMES
		if kind in extra:
			count += WALK * (8 if kind in Mounted.SHOOTERS else 4)
		for small in [false, true]:
			var n: int = sizes[kind] if small else 32
			var source = mini_region(row, first > 0, n) if small else Rect2i(portrait_origin(row, first > 0), Vector2i(32, 32))
			base = sheet.get_region(source)
			rig.base = base
			for frame in count:
				tile.fill(Color.TRANSPARENT)
				if frame >= MOBILE:
					var phase = (frame - MOBILE) / WALK % 4
					riders.render(kind, READY if phase == 3 else STRIKE + phase, small, (frame - MOBILE) % WALK, frame >= BACK)
				elif frame >= IDLE:
					_reaction(frame, small, kind)
				else:
					rig.render(kind, frame, small)
				var dest = region(row, frame, small, n, extra.get(kind, 0))
				var start = PAD - Vector2i(4, 4) if small else Vector2i.ZERO
				atlas.blit_rect(tile, Rect2i(start, dest.size), dest.position)
	return atlas

func _reaction(frame: int, small: bool, kind: int) -> void:
	var n = base.get_width()
	if frame >= FALL:
		_fall(frame - FALL, kind in Mounted.MOUNTS or kind in EngineFrames.WHEELS)
		return
	if frame == IDLE:
		part(Rect2i(0, 0, n, n), 0, 0)
		return
	if frame == IDLE + 1:
		# Repeat the seam so a rising chest never leaves a transparent gap.
		var seam = n * (2 if kind in Mounted.MOUNTS else 3) / 5
		part(Rect2i(0, 0, n, seam + 1), 0, -1)
		part(Rect2i(0, seam, n, n - seam), 0, 0)
		return
	var guard = frame == BLOCK
	var displacement = (2 if guard else -3) if not small else (1 if guard else -1)
	for y in n:
		var amount = clampf((n - 1 - y) / (n * 0.63), 0.0, 1.0)
		part(Rect2i(0, y, n, 1), roundi(displacement * amount), int(amount > 0.56))

func _fall(phase: int, heavy: bool) -> void:
	# Backward sampling keeps the outline solid while the body turns and
	# settles onto the ground. Use the actual pixel bounds as the foot line.
	var n = base.get_width()
	var bounds = base.get_used_rect()
	var center = bounds.get_center()
	var angle: float = [-0.32, -0.92, -1.53][phase] * (0.47 if heavy else 1.0)
	var squash: float = [0.89, 0.59, 0.41][phase]
	var hip = Vector2(n / 2.0, n / 2.0)
	var limits = Rect2i(0, 0, n, n)
	var body = Image.create(n + 8, n + 8, false, Image.FORMAT_RGBA8)
	for y in range(-4, n + 4):
		for x in range(-4, n + 4):
			var d = Vector2(x, y) - hip
			d.y /= squash
			var source = Vector2i(d.rotated(-angle).round()) + center
			if limits.has_point(source):
				body.set_pixel(x + 4, y + 4, base.get_pixelv(source))
	var used = body.get_used_rect()
	tile.blit_rect(body, used, PAD + Vector2i(used.position.x - 4, bounds.end.y - used.size.y))
