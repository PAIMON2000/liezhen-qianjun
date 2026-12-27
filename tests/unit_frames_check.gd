extends SceneTree

const Pixels = preload("res://src/pixel_units.gd")
const Model = preload("res://src/campaign_model.gd")
const Battle = preload("res://src/battle.gd")
const Frames = Pixels.Frames
var failures = 0
var checked = 0
var oak_gait: Dictionary = {}

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

# The frozen PNGs' binary alpha masks are independent of palette changes.
static func _mask_sha256(cell: Image) -> String:
	var mask := PackedByteArray()
	mask.resize(cell.get_width() * cell.get_height())
	for y in cell.get_height():
		for x in cell.get_width():
			mask[y * cell.get_width() + x] = int(cell.get_pixel(x, y).a > 0.0)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(mask)
	return context.finish().hex_encode()

func _inspect(atlas: Image, row: int, kind: int, small: bool, extra: int) -> void:
	var n = Pixels.SMALL[kind] if small else 32
	var label = "kind %d small=%s" % [kind, small]
	var idle = atlas.get_region(Frames.region(row, Frames.IDLE, small, n, extra)).get_data()
	if not small:
		var idle_region := Frames.region(row, Frames.IDLE, false, n, extra)
		var contact := Pixels._measure_ground_contact(atlas, idle_region, kind)
		check(atlas.get_region(idle_region).get_used_rect().end.y == Pixels.foot_y(kind) + 1, label + " shadow baseline matches the native feet")
		check(contact.x >= 0 and contact.y <= Frames.TILE and contact.y - contact.x >= 8, label + " measured contact width lies inside the sprite")
	var phases = [Frames.WALK, 4, 2, 2, 2, 3]
	if extra:
		for j in (8 if kind in Frames.Mounted.SHOOTERS else 4):
			phases.append(Frames.WALK)
	var index = 0
	var walk = []
	var oak := kind in [0,1,2,3,4,5,6,Frames.PALADIN]
	var gait := [3,4,5,6,5,4]
	if kind == 4: gait = [3,4,5,6,7,10]
	if kind == Frames.PALADIN: gait = [3,5,4,5,3,4]
	var poses = []
	for count in phases:
		var distinct = {}
		var feet = {}
		for i in count:
			var rect = Frames.region(row, index + i, small, n, extra)
			check(Rect2i(Vector2i.ZERO, atlas.get_size()).encloses(rect), label + " outside atlas")
			var cell = atlas.get_region(rect)
			var used = cell.get_used_rect()
			if oak and index == 0:
				# Imported textures can pad fully transparent pixels with neighbouring
				# colours. Compare every visible RGBA value, including partial alpha.
				var visible: Image = cell.duplicate()
				for py in visible.get_height():
					for px in visible.get_width():
						if visible.get_pixel(px, py).a == 0.0:
							visible.set_pixel(px, py, Color.TRANSPARENT)
				poses.append(hash(visible.get_data()))
			check(used.has_area(), label + " missing frame %d" % (index + i))
			if index + i in [Frames.STRIKE, Frames.STRIKE + 1]:
				check(cell.get_data() != idle, label + " attack phase %d looks idle" % i)
			# Whole-sprite translation must not pass as a walk cycle.
			distinct[hash(cell.get_region(used).get_data())] = true
			if count == Frames.WALK:
				var ground = (4 if small else 16) + n
				var height = 3 if small else 5
				# The cart and elephant kick up dust just in front of the feet.
				var feet_rect := Rect2i(ground - n, ground - height, n - 2, height)
				# Grey Crown hooves extend below the old 32-pixel portrait.
				if not small and kind in [4,Frames.PALADIN]:
					feet_rect = Rect2i(0,45,64,19)
				elif not small and extra:
					# Use the full-width hoof band of the native silhouette. The old
					# portrait mask at y=43..47 can land on the saddle or on the trunk.
					var floor_y := Pixels.foot_y(kind)
					feet_rect = Rect2i(0, floor_y-5, Frames.TILE, Frames.TILE-floor_y+5)
					check(used.end.y == floor_y+1, label + " moving ground contact %d" % (index+i))
				var lower = cell.get_region(feet_rect)
				# Hash visible pixels only: transparent texels can keep residual RGB from strikes/dust.
				for py in lower.get_height():
					for px in lower.get_width():
						if lower.get_pixel(px, py).a < 0.02:
							lower.set_pixel(px, py, Color.TRANSPARENT)
				var fingerprint = hash(lower.get_data())
				feet[fingerprint] = true
				if index == 0:
					walk.append(fingerprint)
				elif index >= Frames.MOBILE:
					check(fingerprint == walk[i], label + " rider interrupted stride at %d" % (index + i))
			checked += 1
		if not poses.is_empty() and index == 0:
			var references: Array = oak_gait.get(str(kind), {}).get("small" if small else "native", [])
			check(references.size() == gait.size(), label + " Oak gait reference count")
			for j in gait.size():
				if j < references.size():
					var expected: Dictionary = references[j]
					var xywh: Array = expected.bounds
					var bounds := Rect2i(int(xywh[0]), int(xywh[1]), int(xywh[2]), int(xywh[3]))
					var observed: Image = atlas.get_region(Frames.region(row,j,small,n,extra))
					check(observed.get_used_rect() == bounds, label + " Oak gait bounds %d" % j)
					check(_mask_sha256(observed) == expected.mask_sha256, label + " Oak gait silhouette %d" % j)
				for k in j:
					if gait[j] == gait[k]: check(poses[j] == poses[k], label + " repeated gait")
		check(distinct.size() >= mini(3, count), label + " insufficient poses from %d" % index)
		if extra and count == Frames.WALK:
			check(feet.size() >= 3, label + " missing hoof movement")
		index += count

func _first_attack(faction: int, kind: int) -> void:
	# Exercise the real targeting and attack timer, including the policy-enabled
	# battle used by the main menu. A valid atlas alone cannot catch a lost swing.
	var game = Model.new(42)
	game.factions = [faction, Pixels.VICTORIA]
	game.versus = true
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.enable_policies()
	var name = game.unit(kind).name
	# Animation fixtures must afford the unit under the current balance table.
	game.gold[0] = maxi(game.gold[0], game.price(0, kind))
	check(game.buy(0, kind, Vector2i(20, 6)) == "", "deploy " + name)
	check(game.buy(1, 32, Vector2i(2, 6)) == "", "deploy opposing militia")
	if not game.start():
		check(false, "start " + name)
		return
	var sim = game.sim
	var company = sim.army[0]
	if kind == 1:
		# Exercise the approach animation while individual pursuit is allowed.
		company.organization = company.organization_base * 0.35
	var ready = {}
	while game.phase == "battle" and company.first < 0:
		game.step()
		if kind == 1 and company.first < 0:
			for m in company.men:
				if Frames.pose(m, company, sim.tick, sim.men) == Frames.READY:
					ready[m.id] = sim.tick
	var visible := 0
	for m in company.men:
		if m.swing != sim.tick or m.hp <= 0:
			continue
		var pose = Frames.pose(m, company, sim.tick, sim.men)
		var riding = pose >= Frames.MOBILE and pose < Frames.MOBILE + Frames.WALK
		check(pose in [Frames.STRIKE, Frames.BASH] or riding, name + " contact pose")
		if kind == 1:
			check(ready.get(m.id) == sim.tick - 1, "swordsman raises arm before first contact")
		visible += 1
	check(visible > 0, name + " never attacked")
	if kind == 1:
		check(visible < company.total and ready.size() == visible, "rear ranks keep marching")
		check(sim.army[1].men.any(func(m): return m.hit == sim.tick), "sword contact deals damage")

func _timing() -> void:
	var man = Battle.Man.new()
	var company = Battle.Company.new()
	man.hp = 100
	man.swing = 20
	man.cool = 40
	man.aim = 1
	check(Frames.pose(man, company, 20) == Frames.STRIKE, "contact tick")
	check(Frames.pose(man, company, 26) in [Frames.IDLE, Frames.IDLE + 1], "return to rest")
	check(Frames.pose(man, company, 38) == Frames.READY, "anticipation")
	man.swing_bash = true
	check(Frames.pose(man, company, 21) == Frames.BASH, "fallback attack")
	man.hit = 31
	check(Frames.pose(man, company, 31) == Frames.HURT, "damage reaction")
	man.blocked_at = 34
	check(Frames.pose(man, company, 34) == Frames.BLOCK, "guard reaction")
	man.died = 40
	man.hp = 0
	for j in 3:
		check(Frames.pose(man, company, 40 + 3 * j) == Frames.FALL + j, "fall phase %d" % j)

func _cavalry_pose_stability() -> void:
	var man = Battle.Man.new()
	var company = Battle.Company.new()
	man.hp = 100
	man.swing = 20
	man.cool = 40
	man.moving = true
	company.kind = "rider"
	check(Frames.pose(man, company, 20) >= Frames.MOBILE and Frames.pose(man, company, 20) < Frames.MOBILE + Frames.WALK,
		"short melee correction keeps the mounted contact pose")
	check(Frames.pose(man, company, 30) < Frames.WALK, "short melee correction keeps playing the hoof cycle")
	man.moving = false
	check(Frames.pose(man, company, 30) in [Frames.IDLE, Frames.IDLE + 1], "stationary melee cavalry stays idle")
	man.moving = true
	company.regrouping = true
	check(Frames.pose(man, company, 30) < Frames.WALK, "manual regroup plays cavalry movement")
	company.regrouping = false
	company.routed = 20
	check(Frames.pose(man, company, 30) < Frames.WALK, "routing and rally recovery play cavalry movement")
	company.routed = -1
	man.run_up = 1
	check(Frames.pose(man, company, 30) >= Frames.WIND_UP and Frames.pose(man, company, 30) < Frames.WIND_UP + Frames.WALK,
		"established run-up still plays the cavalry gallop")

func _contact_motion() -> void:
	var game = Model.new(42)
	game.phase = "deploy"
	game.tiers = [3, 3]
	game.buy(0, 4, Vector2i(12, 6))
	game.buy(0, 0, Vector2i(12, 16))
	game.buy(1, 3, Vector2i(2, 6))
	game.start()
	var sim = game.sim
	sim.features = null
	for company in sim.army:
		company.never_rout = true
		company.power = 0
		for man in company.men:
			man.hp = 100000
	var riders = sim.army[0]
	var bows = sim.army[sim.split]
	for step in 30 * sim.hz:
		if bows.fallback:
			break
		game.step()
	check(bows.fallback, "cavalry pins archers into melee")
	var moving_samples := 0
	for step in 6 * sim.hz:
		game.step()
		for man in riders.men:
			if man.hp <= 0 or not man.moving:
				continue
			moving_samples += 1
			var index = Frames.pose(man, riders, sim.tick, sim.men)
			check(index not in [Frames.IDLE, Frames.IDLE + 1], "contact pursuit never flashes an idle horse")
	check(moving_samples > 0, "contact fixture exercises cavalry pursuit")
	sim._break_ranks(0, riders)
	moving_samples = 0
	for step in sim.hz:
		game.step()
		for man in riders.men:
			if man.hp <= 0 or not man.moving:
				continue
			moving_samples += 1
			var index = Frames.pose(man, riders, sim.tick, sim.men)
			check(index not in [Frames.IDLE, Frames.IDLE + 1], "rout recovery never flashes an idle horse")
	check(moving_samples > 0, "rout fixture exercises cavalry movement")

func _retreat() -> void:
	# Repro: mounted archer #2 flees left but takes a shot at the pursuing
	# swordsmen on the right. Only the upper body should turn to the target.
	var game = Model.new(1222)
	game.factions = [7, 0]
	game.phase = "deploy"
	game.versus = true
	check(game.upgrade(0), "enable riders")
	check(game.buy(0, 59, Vector2i(22, 6)) == "", "buy mounted archer")
	check(game.buy(1, 1, Vector2i(0, 6)) == "", "buy infantry")
	check(game.start(), "start retreat test")
	var sim = game.sim
	var c = sim.army[0]
	var m = c.men[2]
	var release = -1
	var steps = {}
	for step in 300:
		game.step()
		var shot = sim.missiles.any(func(s): return s.source == m.id and s.launch == sim.tick)
		if shot and c.evade_ticks >= 10:
			release = sim.tick
		if release < 0:
			continue
		var elapsed = sim.tick - release
		var index = Frames.pose(m, c, sim.tick, sim.men)
		check(m.moving and Frames.facing_left(m, c, 0), "mount reversed while retreating")
		if elapsed == 6:
			check(index < Frames.WALK and steps.size() >= 3, "return to gallop after moving shot")
			return
		check(index >= Frames.BACK and (index - Frames.BACK) / Frames.WALK == elapsed / 2, "rear shot phase")
		steps[index % Frames.WALK] = true
	check(false, "no mounted shot during retreat")

func _init() -> void:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/oak_gait.json"))
	if not manifest is Dictionary or not manifest.has("units"):
		push_error("Missing Oak gait reference metadata")
		quit(1)
		return
	oak_gait = manifest.units
	var sprites = Pixels.new()
	var model = Model.new(357)
	for unit in model.cfg.units:
		var action: String = model.UnitBehavior.behavior(model.cfg, unit)
		var company := {"kind": model.UnitBehavior.ENGINE_TAG.get(action, unit.get("type", unit.id))}
		var man := {"id": 0, "walking": 0.0}
		var previous := Frames._gait(man, company)
		var phases := {previous: true}
		for tick in 15 * 12:
			man.walking += float(unit.speed) * 0.16 / 15.0
			var pose := Frames._gait(man, company)
			check(posmod(pose - previous, Frames.WALK) <= 1, unit.id + " march gait does not skip phases")
			phases[pose] = true
			previous = pose
		check(phases.size() == Frames.WALK, unit.id + " full march gait")
	for faction in Pixels.NAMES.size():
		sprites.matchup(faction, faction)
		for kind in model.cfg.factions[faction].recruits:
			_first_attack(faction, kind)
		for side in 2:
			var atlas = sprites.poses[side].get_image()
			for row in 8:
				var kind = Frames.PALADIN if faction == 0 and row == 7 else row + Pixels.FIRST[faction]
				var unit = model.unit(kind)
				var role = unit.get("type", unit.id)
				var extra = sprites.mounted_rows.get(kind, 0)
				check((role in ["rider", "reiter"]) == (extra > 0), "mount rig %d" % kind)
				check((role == "reiter") == (kind in Frames.Mounted.SHOOTERS), "rear shot rig %d" % kind)
				check((role in ["cannon", "catapult"]) == (kind in Frames.EngineFrames.WHEELS), "engine rig %d" % kind)
				for small in [false, true]:
					_inspect(atlas, row, kind, small, extra)
	_timing()
	_cavalry_pose_stability()
	_contact_motion()
	_retreat()
	print("Unit animation frames: ", checked, ", failures: ", failures)
	quit(int(failures > 0))
