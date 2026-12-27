extends RefCounted

# Only display state lives here. Never move a soldier or consume a simulation
# random number from a drawing pass. The same projections serve both skins.
const Marks = preload("res://src/field_marks.gd")
const OakFX = preload("res://src/oak_fx.gd")
const Art = preload("res://src/policy_art.gd")
const Actors = preload("res://src/policy_actors.gd")
const Sites = preload("res://src/policy_sites.gd")
const Combat = preload("res://src/policy_combat.gd")
const AURA = Combat.AURA
const NAMES = {"mirage":"幻象", "shadow":"幻影卫士", "elephant":"巨型白象", "saint":"旗手"}
var walls := [[], []]
var wall_boxes := [[], []]

func inside(point: Vector2, side: int) -> bool:
	for area: Rect2 in walls[side]:
		if area.grow(0.001).has_point(point): return true
	return false

func overlaps(area: Rect2, side: int) -> bool:
	for rect: Rect2 in wall_boxes[side]:
		if area.intersects(rect): return true
	return false

static func away(game, side: int) -> bool:
	return side == 1 and game.factions[0] == game.factions[1]

static func _reach(key: String) -> float:
	if key in ["gaul", "north_sea", "pharaoh", "holy_see"]:
		return AURA
	return Combat.Siege.BATTERIES.get(key, {}).get("reach", 0.0)

func _draw_site(g, key: String, area: Rect2, side: int, deploy: bool, structure: Dictionary = {}, gate := true) -> void:
	var team: Color = g.pixels.inks[side]
	var visitor := away(g.game, side)
	if not structure.is_empty():
		if not structure.alive:
			var foot := area.get_center() + Vector2(0, minf(area.size.y * 0.28, 20.0))
			var pile := PackedVector2Array([
				foot + Vector2(-21, 5), foot + Vector2(-15, -3), foot + Vector2(-7, -5),
				foot + Vector2(1, -13), foot + Vector2(10, -8), foot + Vector2(15, -4), foot + Vector2(21, 5)
			])
			g.draw_colored_polygon(pile, Color("5c584fc9"))
			pile.append(pile[0])
			g.draw_polyline(pile, Color("242628d0"), 1.2)
			g.draw_circle(foot + Vector2(-7, 1), 4.5, Color("746e62"))
			g.draw_circle(foot + Vector2(9, 2), 3.5, Color("45443f"))
			g.draw_line(foot + Vector2(-3, -7), foot + Vector2(4, 1), Color("2c2d2f"), 1.4)
			return
		if key == "zhendan":
			Art.wall(g, area, Color.WHITE, visitor, gate)
			Marks.edge(g, area.position, area.position + Vector2(0, area.size.y), Marks.soft(team), 0.7)
		elif key in Sites.KEYS:
			Sites.draw(g, key, area, side, deploy, visitor)
		return
	if key == "zhendan":
		Art.wall(g, area, Color.WHITE, visitor, gate)
		Marks.edge(g, area.position, area.position + Vector2(0, area.size.y), Marks.soft(team), 0.7)
		return
	if key == "jade" or not deploy:
		if key in Sites.KEYS:
			Sites.draw(g, key, area, side, deploy, visitor)
		return
	# During deployment the sprite itself goes above the formation labels.
	Marks.footprint(g, area, Marks.soft(team), g.policies.editing and side == g._my_side())
	if not g.policies.editing or side != g._my_side():
		return
	Marks.diamond(g, area.position, 3.0, Marks.GOLD)
	var reach := _reach(key)
	if reach > 0:
		var radius: Vector2 = Vector2.ONE * reach * g._deploy_scale()
		var pts := PackedVector2Array()
		for j in 72:
			pts.append(area.get_center() + Vector2.from_angle(TAU * j / 72.0) * radius)
		Marks.range_surface(g, pts, Marks.soft(team), true, true)

func ground(g) -> void:
	var game = g.game
	var deploy = game.phase == "deploy"
	for side in 2:
		walls[side].clear()
		wall_boxes[side].clear()
		if not game.policies_enabled or game.policy[side] != 0: continue
		var key = game.faction_id(side)
		var size = Vector2(game.site_size(side))*game.PITCH
		for i in game.sites[side].size():
			var cell: Vector2i = game.sites[side][i]
			var structure: Dictionary = {}
			if not deploy and game.sim.policy:
				var sid: int = game.sim.policy.site_structure_id(side, i)
				if sid >= 0: structure = game.sim.policy.structure(sid)
			var world = game.zone(side).position + Vector2(cell)*game.PITCH
			var origin = g.project(world)
			var area = Rect2(origin,g.project(world+size)-origin)
			if not area.intersects(g.field): continue
			if key == "zhendan" and (structure.is_empty() or structure.alive):
				walls[side].append(Rect2(world,size))
				wall_boxes[side].append(area)
			_draw_site(g, key, area, side, deploy, structure, i == game.sites[side].size() / 2)

func markers(g) -> void:
	# Keep interactive site markers visible above deployed soldiers.
	var game = g.game
	for side in 2:
		if game.policy[side] != 0 or game.sites[side].is_empty(): continue
		var key = game.faction_id(side)
		if key in ["zhendan","jade"]: continue
		var size = Vector2(game.site_size(side))*game.PITCH
		for cell in game.sites[side]:
			var world = game.zone(side).position + Vector2(cell)*game.PITCH
			var p = g.project(world + size*0.5)
			if not g.field.has_point(p): continue
			var visitor := away(game, side)
			var edge := 32 if g.policies.editing else 25
			if key in Actors.SPECIAL:
				Actors.draw(g, Actors.SPECIAL[key], p, edge, side == 1, visitor, Color.WHITE, Actors.IDLE)
			else:
				var area := Rect2(p - Vector2.ONE * edge / 2, Vector2.ONE * edge)
				if key in Sites.KEYS:
					Sites.draw(g, key, area, side, true, visitor)
				else:
					g.draw_rect(area, Color("10182cce"))
					Marks.corners(g, area, Marks.soft(g.pixels.inks[side]), 5.0)
					Art.draw(g, key, 0, area.grow(-1), Color.WHITE, visitor)

# Both the formation badge and the locator must identify a temporary unit
# even when its regular counterpart is fighting alongside it.
func icon(g, f: Dictionary, area: Rect2, team: Color) -> void:
	var special: String = f.get("special", "")
	if Actors.is_actor(f):
		Actors.draw(g, special, area.get_center(), area.size.x, f.side == 1,
			away(g.game, f.side), Color.WHITE, Actors.IDLE)
	elif special in ["shadow", "mirage"]:
		Art.draw(g, g.game.faction_id(f.side), 0, area, Color.WHITE, away(g.game, f.side))
	else:
		g._unit_icon(area, f.kind, team)

static func _flake_rand(seed_value: int) -> float:
	var n := (seed_value * 1103515245 + 12345) & 0x7fffffff
	n = ((n ^ (n >> 11)) * 2654435761) & 0x7fffffff
	n = n ^ (n >> 15)
	return float(n & 0xfffff) / 1048576.0

# Screen-space storm layer: independent of camera pan, zoom, shake and HUD field bounds.
func weather(g) -> void:
	if g.game.phase != "battle" or g.game.sim == null or g.game.sim.policy == null: return
	var sim = g.game.sim
	var effects = sim.policy
	var duration := float(Combat.BLIZZARD_SECONDS * sim.hz)
	var tick := float(sim.tick)
	if tick >= duration or "tsardom" not in effects.wonders: return
	var fade := minf(clampf(tick / (sim.hz * 0.6), 0.0, 1.0), clampf((duration - tick) / (sim.hz * 1.5), 0.0, 1.0))
	if fade <= 0.0: return
	var screen := Rect2(-g.position / g.scale, g.get_viewport_rect().size / g.scale)
	var seconds: float = tick / float(sim.hz)
	var gust := sin(seconds * 1.7) * 14.0 + sin(seconds * 3.1) * 4.0
	g.draw_rect(screen, Color(0.50, 0.72, 0.98, 0.17 * fade))
	# Two depth layers share a left-down prevailing wind with per-flake speed variation.
	for layer in 2:
		var count := 150 if layer == 0 else 85
		var margin := 28.0 if layer == 0 else 44.0
		var span := screen.size + Vector2.ONE * margin * 2.0
		var width := 1.0 if layer == 0 else 1.6
		var base_alpha := 0.42 if layer == 0 else 0.82
		var seed_offset := 1000 if layer == 0 else 0
		for i in count:
			var r1 := _flake_rand(i + seed_offset)
			var r2 := _flake_rand(i * 3 + 17 + seed_offset)
			var r3 := _flake_rand(i * 7 + 53 + seed_offset)
			var speed := (85.0 + 75.0 * r2) if layer == 0 else (165.0 + 115.0 * r2)
			var vel := Vector2(-speed, speed * (0.42 + 0.14 * r3))
			var pos := Vector2(
				fposmod(r1 * span.x + vel.x * seconds + gust, span.x) - margin,
				fposmod(r2 * span.y + vel.y * seconds, span.y) - margin
			) + screen.position
			var streak := vel.normalized() * (5.0 + 5.0 * r3) * (1.0 if layer == 0 else 1.45)
			g.draw_line(pos, pos - streak, Color(0.92, 0.98, 1.0, base_alpha * fade), width)

func events(g) -> void:
	var sim = g.game.sim
	var effects = sim.policy
	if not effects: return
	var tick = sim.tick
	for fx in effects.structure_fx:
		var age: float = float(tick - fx.tick) / sim.hz
		if age < 0.0 or age > 1.0: continue
		var center = g.project(fx.pos)
		if not g.field.has_point(center): continue
		g.effects.projectiles.blast(g, center, {"kind":"burst", "seed":fx.tick, "radius":0}, clampf(g.zoom,0.8,1.65)*1.5, age)
	for shot in effects.shots:
		var t = clampf(float(tick-shot.launch)/maxf(1,shot.arrival-shot.launch),0,1)
		var from = g.project(shot.origin)
		var to = g.project(shot.goal)
		var point = from.lerp(to,t)
		var big = shot.source in ["coast","crowns"]
		if big and g.field.has_point(to):
			OakFX.draw(g, "mark", to, g.Pixels.FIELD_EXTENT*g._unit_scale(), minf(t,0.999), 1, Color(1,1,1,0.55))
		point.y -= sin(t*PI) * (26 if big else 8)
		if g.field.has_point(point):
			var axis: Vector2 = (to-from-Vector2.DOWN*cos(t*PI)*PI*(26 if big else 8)).normalized()
			var key := OakFX.policy_projectile_key(shot.source)
			if key == "shell":
				g.effects.projectiles.shell(g, point, axis, clampf(g.zoom,0.65,1.65), minf(18, point.distance_to(from)), g.GOLD)
			elif not key.is_empty():
				OakFX.draw(g, key, point, g.Pixels.FIELD_EXTENT*g._unit_scale(), minf(t,0.999), 1, Color.WHITE, axis.angle())
	for event in effects.phoenix_fx:
		var age: float = float(tick-event.tick) / sim.hz
		if age < 0 or age > 1.6: continue
		var p = g.project(event.pos)-Vector2(0, age*32)
		if g.field.has_point(p):
			var radius = 25 + age*12
			var wings: int = [0, 1, 2, 1][(tick - event.tick) / 2 % 4]
			var bird = Art.texture("byzantium", 0, away(g.game, event.side), wings)
			var fade := minf(1, (1.6 - age) * 2)
			g.draw_texture_rect(bird, Rect2(p - Vector2.ONE * radius, Vector2.ONE * radius * 2),
				false, Color(1, 1, 1, fade))
			OakFX.draw(g, "glint", p, radius, fposmod(age*2,1.0), 1, Color(1,1,1,fade))

func paint(g, f: Dictionary, soldier, point: Vector2, tint: Color, extent: float, left: bool, pose) -> void:
	var effects = g.game.sim.policy
	if effects and effects.wall_active(f.unit, g.game.sim.tick) and soldier.hp > 0:
		OakFX.draw(g, "ward", point + Vector2.DOWN * extent * 0.4, extent, fposmod(g.game.sim.tick/12.0,1.0))
	if effects and effects.shields[soldier.id] > 0 and soldier.hp > 0:
		OakFX.draw(g, "ward", point, extent, fposmod(g.game.sim.tick/10.0,1.0))
	var special: String = f.get("special", "")
	if Actors.is_actor(f):
		var edge := Actors.extent_for(special, extent)
		if special == "saint" and soldier.hp > 0:
			_descent(g, point, edge)
		Actors.draw(g, special, point, edge, left, away(g.game, f.side), tint, pose)
		return
	if special == "mirage" and soldier.hp <= 0:
		# Vanish in place, without a tumbling body or a mark on the ground.
		var age: int = g.game.sim.tick - soldier.died
		var t := age / 7.0
		if t >= 1.0:
			return
		point.y -= extent * t * 0.55
		point.x += sin(soldier.id + age) * t * extent * 0.25
		tint.a *= 1.0 - t
		pose = Actors.IDLE
	if special != "":
		tint *= Actors.tint_for(special)
	g.pixels.paint(g, point, f.kind, f.side, extent, left, tint, pose)

func _descent(g, at: Vector2, extent: float) -> void:
	var sim = g.game.sim
	var t: float = float(sim.tick) / sim.hz
	if t <= 0 or t >= 1:
		return
	OakFX.draw(g, "glint", at, extent, t, 1, Color(1,1,1,sin(t*PI)))
