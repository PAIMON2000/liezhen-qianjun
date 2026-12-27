extends RefCounted

const OakFX = preload("res://src/oak_fx.gd")

const LIFE := {"cannon":0.74, "musket":0.38, "burst":0.89, "stone":0.84,
	"rocket":0.46, "pierce":0.29, "spark":0.16, "dust":0.19}
var active: Array[Dictionary] = []
var residue = preload("res://src/battle_residue.gd").new()
var shake := 0.0
var cooldown := 0.0

func clear() -> void:
	residue.clear()
	active.clear()
	shake = 0
	cooldown = 0

func age(delta: float) -> bool:
	cooldown = maxf(0, cooldown - delta)
	var shaking := shake > 0.0
	shake = maxf(0, shake - delta)
	if active.is_empty(): return shaking or shake > 0.0
	for i in range(active.size()-1, -1, -1):
		var fx := active[i]
		fx.age += delta
		if fx.age >= LIFE[fx.kind]: active.remove_at(i)
	return true

func consume(g, sim, skipping: bool, keep_residue := false) -> void:
	if skipping:
		active.clear()
		shake = 0
		cooldown = 0
	residue.observe(g, sim, skipping and not keep_residue)
	var light := 0
	for fx in sim.projectile_fx:
		if skipping or sim.tick - fx.tick > 4: continue
		var at: Vector2 = g.project(fx.pos)
		if not g.field.grow(28).has_point(at): continue
		var big: bool = fx.kind in ["burst", "stone", "cannon"]
		if not big:
			if active.size() >= 72 or light >= 32: continue
			light += 1
		if active.size() >= 96: active.pop_front()
		fx.age = 0.0
		fx.seed = fposmod(fx.pos.x * 0.73 + fx.pos.y + fx.tick, TAU)
		active.append(fx)
		# Shake is independent of the cinematic camera toggle.
		if big and not g.duel and g.speed == 1:
			shake = maxf(shake, 0.18 if fx.kind == "cannon" else 0.15)
		if big and fx.kind != "cannon" and cooldown <= 0 and g.field.has_point(at):
			g.sound.play_effect("drum")
			cooldown = 0.32
	sim.projectile_fx.clear()

func offset(g) -> Vector2:
	if shake <= 0 or not g.touches.is_empty(): return Vector2.ZERO
	return Vector2(sin(shake*96), cos(shake*122)) * shake * clampf(g.zoom, 0.25, 1.5) * 8.0

func draw(g) -> void:
	for fx in active:
		var point: Vector2 = g.project(fx.pos)
		if not g.field.grow(40).has_point(point): continue
		var t: float = fx.age / LIFE[fx.kind]
		OakFX.impact(g,fx,point,t)

# National-policy callers reuse the same impact and flight artwork.
static func blast(g, p: Vector2, fx: Dictionary, size: float, t: float) -> void:
	var key := "earth" if fx.kind == "stone" else "burst"
	OakFX.draw(g,key,p,g.Pixels.FIELD_EXTENT*size*1.4,t)

static func shell(g, p: Vector2, axis: Vector2, size: float, _length: float, tint: Color) -> void:
	OakFX.draw(g,"shell",p,g.Pixels.FIELD_EXTENT*size,0.3,1,Color.WHITE.lerp(tint,0.25),axis.angle())
