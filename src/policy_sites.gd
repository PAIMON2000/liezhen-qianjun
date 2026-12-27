extends RefCounted

const OakFX = preload("res://src/oak_fx.gd")

# One battlefield sprite per occupied site, even for the paired fortresses.
const BATTERIES = preload("res://src/policy_siege.gd").BATTERIES
const AURA = preload("res://src/policy_combat.gd").AURA
static var _sprites := {}
const Art = preload("res://src/policy_art.gd")
const KEYS = Art.SITE_KEYS

static func _texture(key: String, away: bool, tick: int) -> Texture2D:
	var phase := 0 if key in ["pharaoh", "holy_see", "jade"] else (tick / 2) % 8
	var id := Vector3i(KEYS.find(key), int(away), phase)
	if not _sprites.has(id):
		_sprites[id] = ImageTexture.create_from_image(Art.site_picture(key, away, phase))
	return _sprites[id]

static func draw(g, key: String, area: Rect2, side: int, deploy: bool, away: bool, preview_tick := 0) -> void:
	if key == "jade":
		_grove(g, area, side, away)
		return
	var tick: int = preview_tick if deploy else g.game.sim.tick
	var center := area.get_center()
	var span := minf(area.size.x, area.size.y)
	var edge := clampf(span * (1.0 if deploy else 1.2), 16 if deploy else 12, 152)
	var rect := Rect2(center - Vector2.ONE * edge * 0.5, Vector2.ONE * edge)
	var foot := center + Vector2(0, edge * 0.4)
	var shadow := Vector2.RIGHT * edge * 0.48
	if key == "north_sea":
		foot.x += edge * (0.04 if side == 1 else -0.04)
		shadow *= 0.46
	g.draw_line(foot - shadow, foot + shadow, Color("15152b70"), edge * 0.14)
	if side == 1:
		rect.size.x *= -1
	g.draw_texture_rect(_texture(key, away, tick), rect, false)
	if deploy:
		return
	if key in BATTERIES:
		_volley(g, key, center, edge, side)
	elif key in ["pharaoh", "holy_see"]:
		_pulse(g, center, edge, key == "pharaoh")

static func _volley(g, key: String, center: Vector2, edge: float, side: int) -> void:
	var sim = g.game.sim
	for shot in sim.policy.shots:
		var age: int = sim.tick - shot.launch
		if age >= 4 or shot.side != side or shot.source != key:
			continue
		# Both sites may shoot on the same tick, or just one may have a target.
		if center.distance_squared_to(g.project(shot.origin)) > 0.01:
			continue
		var offset := Vector2(0.44, -0.12) if key == "crowns" else Vector2(0.31, -0.05)
		if side == 1:
			offset.x *= -1
		var at := center + offset * edge
		var axis := at.direction_to(g.project(shot.goal))
		var release := OakFX.policy_launch_key(key)
		if not release.is_empty():
			OakFX.draw(g, release, at, edge * 0.7, float(age)/4.0, 1, Color.WHITE, axis.angle())
		break

static func _pulse(g, center: Vector2, edge: float, healing: bool) -> void:
	var sim = g.game.sim
	var seconds: float = float(sim.tick) / sim.hz
	var start := floorf(seconds / 8.0) * 8 if healing else 0.0
	var age := seconds - start
	if age >= 1.0 or (healing and (start < 8 or start > 32)):
		return
	var light := Color("96ffb6") if healing else Color("ffda80")
	var glow := Color(light, 1.0 - age)
	OakFX.draw(g,"aura",center+Vector2.DOWN*edge*0.35,edge*1.2,age,1,Color(light,glow.a))

static func _grove(g, area: Rect2, side: int, away: bool) -> void:
	var trees := _texture("jade", away, 0)
	var step := area.size / Vector2(2, 3)
	for i in 6:
		var spot := Vector2(i % 2 + 0.5, i / 2 + 0.5)
		var center := area.position + step * (spot + Vector2(sin(i * 7), cos(i * 23)) * 0.12)
		var width := minf(step.x, step.y) * (1.45 + sin(i * 19.3) * 0.14)
		var box := Rect2(center - Vector2.ONE * width / 2, Vector2.ONE * width)
		var shade := Color(0.77, 0.82, 0.71, 0.87) if i % 3 else Color(0.67, 0.76, 0.68, 0.91)
		g.draw_texture_rect(trees, box, false, shade)
	g.draw_rect(area, Color(g.pixels.inks[side], 0.64), false, 1.2)
