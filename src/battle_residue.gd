# Bounded, view-only battlefield debris. All positions and lifetimes use the
# existing battle clock; no nodes, collision, damage or simulation RNG.
extends RefCounted

const OakFX = preload("res://src/oak_fx.gd")
const Frames = preload("res://src/unit_frames.gd")
const ARROW_LIMIT := 200
# Explicit weapon families. Mounted skirmishers require the *bow* role.
const ARROW_TYPES := ["archer", "crossbow", "burgher"]
# Original atlas arrow row: tail/shaft x=14..30, full arrow x=14..41.
# Exclude the head and leading shaft; the right edge is the ground contact.
const ARROW_REGION := Rect2(14, 9 * 64 + 29, 17, 7)
const ARROW_QUAD := [Vector3(-1.0, -0.5, 0), Vector3(0.0, -0.5, 0),
	Vector3(0.0, 0.5, 0), Vector3(-1.0, 0.5, 0)]
const SMOKE_LIMIT := 20
const CORPSE_LIMIT := 150
const CORPSE_TINT := Color(0.88, 0.83, 0.79, 0.95)
const SMOKE_CELL := Vector2i(40, 32)
const SMOKE_FRAMES := 12
const SMOKE_FPS := 8.0

var enabled := true
var arrows: Array[Dictionary] = []
var smoke: Array[Dictionary] = []
var corpses := {}
var last_tick := -1
static var _smoke_atlas: ImageTexture
var _arrow_mesh: MultiMesh
var _arrow_tick := -1
var _arrow_size := Vector2.ZERO
var _arrow_dirty := true

func clear() -> void:
	arrows.clear()
	smoke.clear()
	corpses.clear()
	last_tick = -1
	_arrow_dirty = true

static func leaves_arrow(unit: Dictionary) -> bool:
	var type: String = unit.get("type", unit.id)
	return type in ARROW_TYPES or (type == "reiter" and unit.get("cavalry_role", "") == "bow")

func observe(g, sim, skipping: bool) -> void:
	if skipping or not enabled or sim.tick < last_tick:
		clear()
		last_tick = sim.tick
		return
	if sim.tick != last_tick:
		var arrow_count := arrows.size()
		for entries in [arrows, smoke]:
			for i in range(entries.size() - 1, -1, -1):
				if entries[i].until <= sim.tick:
					entries.remove_at(i)
		_arrow_dirty = _arrow_dirty or arrows.size() != arrow_count
		for id in corpses.keys():
			var record: Dictionary = corpses[id]
			var m = sim.men[id]
			if record.until <= sim.tick or m.hp > 0 or m.died != record.tick:
				corpses.erase(id)
		# Only deaths since the previous observation can enter the bounded pool.
		for m in sim.men:
			if m.hp > 0 or m.died <= last_tick or m.died > sim.tick:
				continue
			var f: Dictionary = g.game.fighters[m.unit]
			if f.get("special", "") != "" or (f.company.concealed and f.side != g._my_side()):
				continue
			var seed := posmod(hash(m.id), 300)
			if seed % 3 != 0:
				continue
			if corpses.size() >= CORPSE_LIMIT:
				corpses.erase(corpses.keys()[0])
			corpses[m.id] = {"tick": m.died, "until": m.died + (60 + seed % 61) * sim.hz,
				"pos": m.pos, "left": g.effects.facing_left(m, f.company, f.side)}
		last_tick = sim.tick

	for fx in sim.projectile_fx:
		if sim.tick - fx.tick > 4:
			continue
		var valid_source: bool = fx.source_unit >= 0 and fx.source_unit < sim.army.size()
		var c = sim.army[fx.source_unit] if valid_source else null
		var seed := posmod(hash(fx.pos) ^ hash(fx.tick) ^ hash(fx.source_unit), 10000)
		if fx.kind == "burst" and ((c != null and c.kind == "cannon") or fx.get("policy_source", "") in ["crowns", "coast"]):
			if smoke.size() >= SMOKE_LIMIT:
				smoke.pop_front()
			smoke.append({"pos": fx.pos, "tick": fx.tick, "until": fx.tick + (4.0 + seed % 41 / 10.0) * sim.hz,
				"phase": seed % SMOKE_FRAMES})
		elif c != null and fx.kind in ["spark", "dust"] and c.volley == 1 and OakFX.projectile_key(g.game.fighters[fx.source_unit]) in ["arrow", "bolt"]:
			if seed % 3 != 0:
				continue
			if arrows.size() >= ARROW_LIMIT:
				arrows.pop_front()
			# The exposed shaft always rises from its buried end. Direction
			# follows the shot's horizontal component; nearly vertical shots vary.
			var right: bool = fx.axis.x >= 0 if absf(fx.axis.x) >= 0.05 else seed % 2 == 0
			var slope := 0.60 + float(seed % 15) * 0.045
			var angle := slope if right else PI - slope
			arrows.append({"pos": fx.pos, "angle": angle,
				"until": fx.tick + (30 + seed % 31) * sim.hz})
			_arrow_dirty = true

func retained(m) -> bool:
	return enabled and corpses.has(m.id) and corpses[m.id].tick == m.died

func draw_ground(g, sim, view: Rect2, extent: float) -> void:
	if not enabled:
		return
	_draw_arrows(g, sim, extent)
	for id in corpses:
		var record: Dictionary = corpses[id]
		var m = sim.men[id]
		if m.hp > 0 or m.died != record.tick or sim.tick - m.died < Frames.FALL_TICKS:
			continue
		var f: Dictionary = g.game.fighters[m.unit]
		if f.company.concealed and f.side != g._my_side():
			continue
		var p: Vector2 = g.project(record.pos)
		if not view.has_point(p):
			continue
		var tint := CORPSE_TINT
		tint.a *= clampf((record.until - sim.tick) / (5.0 * sim.hz), 0.0, 1.0)
		g.pixels.paint(g, p, f.kind, f.side, extent, record.left, tint, Frames.FALL + 2)

# The arrow sprites share a single instanced quad. The instance transforms
# are in world coordinates, so camera motion only moves the parent draw command.
func _make_arrow_mesh() -> void:
	var texture_size: Vector2 = OakFX.texture().get_size()
	var region := ARROW_REGION
	var uv_start := region.position / texture_size
	var uv_end := region.end / texture_size
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(ARROW_QUAD)
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([uv_start, Vector2(uv_end.x, uv_start.y), uv_end,
		Vector2(uv_start.x, uv_end.y)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var quad := ArrayMesh.new()
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_arrow_mesh = MultiMesh.new()
	_arrow_mesh.transform_format = MultiMesh.TRANSFORM_2D
	_arrow_mesh.use_colors = true
	_arrow_mesh.mesh = quad
	_arrow_mesh.instance_count = ARROW_LIMIT

func _draw_arrows(g, sim, extent: float) -> void:
	if arrows.is_empty():
		return
	if _arrow_mesh == null:
		_make_arrow_mesh()
	var scale: float = g._battle_scale()
	var density: float = g.scale.x
	var size := Vector2(maxf(3.0 / density, extent * 0.48), maxf(1.0 / density, extent * 0.15)) / scale
	var rebuild := _arrow_dirty or not size.is_equal_approx(_arrow_size)
	if rebuild:
		_arrow_mesh.visible_instance_count = arrows.size()
		for i in arrows.size():
			var arrow := arrows[i]
			_arrow_mesh.set_instance_transform_2d(i, Transform2D(arrow.angle, size, 0.0, arrow.pos))
	if rebuild or _arrow_tick != sim.tick:
		for i in arrows.size():
			var remaining: float = arrows[i].until - sim.tick
			if rebuild or remaining <= 3.0 * sim.hz:
				var alpha := clampf(remaining / (3.0 * sim.hz), 0.0, 1.0)
				_arrow_mesh.set_instance_color(i, Color(0.78, 0.73, 0.65, alpha * 0.85))
		_arrow_tick = sim.tick
		_arrow_size = size
		_arrow_dirty = false
	g.draw_set_transform(g.project(Vector2.ZERO), 0, Vector2.ONE * scale)
	g.draw_multimesh(_arrow_mesh, OakFX.texture())
	g.draw_set_transform(Vector2.ZERO)

# A fixed dust base and three cycling translucent curls. Each curl becomes
# invisible before wrapping to its starting position, so the loop has no jump.
static func smoke_image() -> Image:
	var image := Image.create(SMOKE_CELL.x * SMOKE_FRAMES, SMOKE_CELL.y, false, Image.FORMAT_RGBA8)
	for frame in SMOKE_FRAMES:
		var time := float(frame) / SMOKE_FRAMES
		var lobes := [
			[Vector4(14, 25, 10, 4), 0.48],
			[Vector4(24, 25, 11, 4), 0.50],
			[Vector4(20, 21, 9, 6), 0.51],
		]
		for i in 3:
			var t := fposmod(time + float(i) / 3.0, 1.0)
			var x := 19.0 + sin(float(i) * 2.4 + t * TAU) * (2.0 + 3.0 * t)
			var y := lerpf(23.0, 6.0, t)
			var rx := lerpf(5.5, 9.0, t)
			var ry := lerpf(4.0, 6.5, t)
			lobes.append([Vector4(x, y, rx, ry), sin(t * PI) * 0.86])
		for y in SMOKE_CELL.y:
			for x in SMOKE_CELL.x:
				var strength := 0.0
				for entry in lobes:
					var lobe: Vector4 = entry[0]
					var offset := Vector2((x-lobe.x) / lobe.z, (y-lobe.y) / lobe.w)
					strength = maxf(strength, (1.0 - offset.length_squared()) * float(entry[1]))
				if strength < 0.09:
					continue
				var tier := floorf(strength * 5.0) / 5.0
				var light := 0.64 + tier * 0.33 + float((x + y) % 3) * 0.012
				image.set_pixel(frame * SMOKE_CELL.x + x, y, Color(light, light * 0.96, light * 0.90, 0.15 + tier * 0.68))
	return image

static func smoke_texture() -> ImageTexture:
	if _smoke_atlas == null:
		_smoke_atlas = ImageTexture.create_from_image(smoke_image())
	return _smoke_atlas

static func smoke_frame(age_ticks: float, hz: float, phase: int) -> int:
	return int(fposmod(age_ticks * SMOKE_FPS / hz + phase, SMOKE_FRAMES))

func draw_smoke(g, sim, view: Rect2, extent: float, view_tick: float) -> void:
	if not enabled or smoke.is_empty():
		return
	var atlas := smoke_texture()
	for cloud in smoke:
		var age: float = view_tick - cloud.tick
		var life: float = cloud.until - cloud.tick
		if age < 0.0 or age >= life:
			continue
		var t := age / life
		var fade := smoothstep(0.0, 0.28, age / sim.hz) * (1.0 - smoothstep(0.70, 1.0, t))
		# The ground contact and display size are fixed for the cloud's whole life.
		# Only the internal shape is animated, based on the existing battle clock.
		var p: Vector2 = g.project(cloud.pos)
		if not view.grow(extent * 3.0).has_point(p):
			continue
		var frame := smoke_frame(age, sim.hz, int(cloud.get("phase", 0)))
		var size := Vector2(2.7, 2.1) * extent
		g.draw_texture_rect_region(atlas, Rect2(p - size * Vector2(0.5, 0.90), size),
			Rect2(Vector2(frame * SMOKE_CELL.x, 0), Vector2(SMOKE_CELL)), Color(1, 1, 1, fade * 0.78))
