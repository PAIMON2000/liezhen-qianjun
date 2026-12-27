extends RefCounted

# Shared atlas for all sixteen Grey Crown armies. One row per clips.json entry.
const PATH := "res://src/battle_fx.png"
const Infantry = preload("res://src/infantry_frames.gd")
const Mounted = preload("res://src/mounted_frames.gd")
const CLIPS := {
	"blade": Vector3i(0,7,267),
	"guard": Vector3i(1,7,267),
	"block": Vector3i(2,5,200),
	"bash": Vector3i(3,7,267),
	"thrust": Vector3i(4,7,267),
	"brace": Vector3i(5,12,600),
	"stop": Vector3i(6,9,360),
	"trample": Vector3i(7,7,267),
	"loose": Vector3i(8,5,200),
	"arrow": Vector3i(9,12,480),
	"miss": Vector3i(10,5,190),
	"snap": Vector3i(11,5,200),
	"bolt": Vector3i(12,8,310),
	"pierce": Vector3i(13,7,290),
	"sling": Vector3i(14,5,200),
	"stone": Vector3i(15,12,610),
	"mark": Vector3i(16,12,720),
	"earth": Vector3i(17,12,840),
	"wake": Vector3i(18,12,470),
	"rush": Vector3i(19,10,400),
	"rider": Vector3i(20,10,400),
	"knight": Vector3i(21,10,400),
	"contact": Vector3i(22,8,330),
	"heavy": Vector3i(23,10,410),
	"soft": Vector3i(24,5,200),
	"armor": Vector3i(25,5,200),
	"spark": Vector3i(26,4,160),
	"fall": Vector3i(27,10,420),
	"flag": Vector3i(28,7,267),
	"aura": Vector3i(29,12,1200),
	"ward": Vector3i(30,9,350),
	"glint": Vector3i(31,12,800),
	"bullet": Vector3i(32,12,480),
	"rocket": Vector3i(33,12,480),
	"axe_fly": Vector3i(34,12,480),
	"javelin": Vector3i(35,12,480),
	"muzzle": Vector3i(36,8,380),
	"burst": Vector3i(37,12,840),
	"dust": Vector3i(38,8,240),
	"status_tick": Vector3i(39,8,500),
	"shell": Vector3i(40,12,480),
}
const STRIKE := {
	0: ["guard",20,-2], 1: ["blade",17,-2], 2: ["thrust",20,0],
	3: ["loose",15,0], 4: ["rider",27,-5], 5: ["snap",15,-1],
	6: ["sling",3,-17], 31: ["knight",26,13],
}
static var atlas: Texture2D

static func strike_key(f: Dictionary, bash: bool = false) -> String:
	if f.get("special", "") == "saint": return "flag"
	if f.get("special", "") == "elephant": return "trample"
	if bash: return "bash"
	var c = f.company
	match c.kind:
		"guard", "imperial", "militia": return "guard"
		"pike", "halberd", "landsknecht": return "thrust"
		"blade", "greatsword": return "blade"
		"archer": return "loose"
		"reiter": return "muzzle" if projectile_key(f) == "bullet" else "loose"
		"crossbow", "burgher": return "snap"
		"thrower", "catapult":
			return "muzzle" if projectile_key(f) == "rocket" else "sling"
		"musket", "cannon": return "muzzle"
		"rider":
			if f.kind in Mounted.CARTS or f.kind == 87: return "trample"
			return "knight" if f.kind in Mounted.SABRES else "rider"
	return "thrust"

static func texture() -> Texture2D:
	if atlas == null:
		atlas = load(PATH) if ResourceLoader.exists(PATH) else ImageTexture.create_from_image(Image.load_from_file(PATH))
	return atlas

# width is the 32px body width, matching PixelUnits.paint. Clamp tiny
# sparks at tactical zoom so nearest sampling cannot erase an entire flash.
static func draw(g, key: String, at: Vector2, width: float, t: float, facing := 1, tint := Color.WHITE, angle := 0.0) -> void:
	if t < 0 or t >= 1: return
	var clip: Vector3i = CLIPS[key]
	var src := Rect2(int(t*clip.y)*64,clip.x*64,64,64)
	var density: float = g.scale.x
	var half := maxf(6.0,roundf(width*density))/density
	var center := (at*density).round()/density
	var box := Rect2(center-Vector2.ONE*half,Vector2.ONE*2*half)
	var transformed := angle != 0.0 or facing < 0
	if transformed:
		g.draw_set_transform(center, angle, Vector2(facing, 1))
		box.position = -Vector2.ONE*half
	g.draw_texture_rect_region(texture(),box,src,tint)
	if transformed: g.draw_set_transform(Vector2.ZERO)

static func strike(g, f: Dictionary, m, at: Vector2, width: float, facing: int, age: float) -> void:
	var key := strike_key(f, m.swing_bash)
	# Firearm launch flashes are consumed by the authoritative projectile event.
	if key == "muzzle" and f.company.kind in ["musket","cannon"]: return
	var data: Array = [key, 20, -2]
	if STRIKE.has(f.kind) and not m.swing_bash and f.get("special","") == "":
		data = STRIKE[f.kind]
	elif key == "flag": data = [key, 17, 0]
	elif key == "trample": data = [key, 21, 9]
	elif key == "sling": data = [key, 8, -6]
	elif key == "muzzle": data = [key, 14, -10] if f.company.kind == "reiter" else [key, 20, -7]
	elif key in ["loose", "snap"]: data = [key, 16, 0]
	elif key in ["rider", "knight"]: data = [key, 27, -4]
	elif key == "thrust" and Infantry.GRIP.has(f.kind):
		data = [key, 24, Infantry.GRIP[f.kind].y - 17]
	var point := at + Vector2(data[1]*facing,data[2])*width/32.0
	# Contact pose for the hammer and shield is the second strike cell.
	if data[0] in ["knight","guard"]: age -= 2.0
	var ms: int = CLIPS[data[0]].z
	var t: float = age*1000.0/(ms*g.game.sim.hz)
	draw(g,data[0],point,width,t,facing)
	if data[0] == "sling":
		draw(g,"trample",at+Vector2.DOWN*width*0.47,width,t,facing)

static func defense(g, m, at: Vector2, width: float, facing: int, tick: float) -> void:
	draw(g,"block",at+Vector2(13*facing,-2)*width/32.0,width,(tick-m.blocked_at)/3.0,facing)
	draw(g,"trample",at+Vector2.DOWN*width*0.46,width,(tick-m.trampled_at)/4.0,facing)

# Select the visual family from the effective company, never its trajectory.
# A shadow has the donor company type; a mirage has a converted melee type.
static func projectile_key(f: Dictionary) -> String:
	var c = f.company
	match c.kind:
		"musket": return "bullet"
		"cannon": return "shell"
		"archer": return "arrow"
		"reiter": return "bullet" if c.cavalry_role == "gun" else "arrow"
		"crossbow", "burgher": return "bolt"
		"thrower": return "javelin" if f.kind == 99 else "axe_fly"
		"catapult": return "rocket" if c.volley > 1 else "stone"
	return ""

static func policy_projectile_key(source: String) -> String:
	return {"victoria":"arrow", "rhine":"bolt", "crowns":"shell", "coast":"shell"}.get(source, "")

static func policy_launch_key(source: String) -> String:
	match policy_projectile_key(source):
		"arrow": return "loose"
		"bolt": return "snap"
		"shell": return "muzzle"
	return ""

static func missile(g, f: Dictionary, _shot, p: Vector2, axis: Vector2, progress: float, width: float) -> void:
	var key := projectile_key(f)
	if key.is_empty(): return
	var angle := axis.angle()
	if key == "axe_fly": angle += progress * TAU
	draw(g,key,p,width,minf(0.999,progress),1,Color.WHITE,angle)

static func impact_key(event: String) -> String:
	return {"stone":"earth", "burst":"burst", "rocket":"burst", "cannon":"muzzle",
		"musket":"muzzle", "pierce":"pierce", "spark":"spark", "dust":"dust"}.get(event, "miss")

static func impact(g, fx: Dictionary, point: Vector2, t: float) -> void:
	var width: float = g.Pixels.FIELD_EXTENT*g._unit_scale()
	var key := impact_key(fx.kind)
	if key in ["earth", "burst"]: width *= 1.65
	if fx.kind == "cannon": width *= 1.35
	draw(g,key,point,width,t,-1 if fx.axis.x<0 else 1)
