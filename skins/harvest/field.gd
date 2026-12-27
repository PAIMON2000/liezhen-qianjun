extends RefCounted

# Draw-only. The foundation and every cover envelope come from FieldFeatures.
const Model = preload("res://src/campaign_model.gd")
const Features = preload("res://src/field_features.gd")
const Slices = preload("res://skins/harvest/slices.gd")
const Depth = preload("res://skins/harvest/depth.gd")
const FILE := "res://skins/harvest/scenery.png"
# In oak_trial.STYLES atlas order, independent of recruitment/menu order.
# Signature landmark, nearby building, outlying landmark, principal and secondary cover.
const SETS := [
	["rolls","longhouse","threshing-barn","ripe","oats"],
	["sloop","longhouse","wreck","oats","lily"],
	["smithy","threshing-barn","wagon","steppe","ripe"],
	["caravan","villa","column","oats","steppe"],
	["glacier","lodge","wreck","ice-reed","ice-reed"],
	["wreck","lodge","glacier","oats","ice-reed"],
	["wagon","longhouse","log","steppe","oats"],
	["gate","villa","column","heather","bramble"],
	["lion","courtyard","store","bamboo","lotus"],
	["store","courtyard","log","maple","bamboo"],
	["stair","courtyard","log","lotus","bamboo"],
	["log","longhouse","stair","bamboo","lotus"],
	["crown","gate","villa","bramble","heather"],
	["column","villa","marble","bramble","steppe"],
	["galley","villa","sloop","oats","heather"],
	["marble","villa","gate","lily","heather"],
]
# Fixed regional heritage on the eight non-fort maps; lot IDs survive custom maps.
const REGIONS := [9,0,8,5,3,14,6,10]
const LOTS := [
	"store","courtyard","longhouse","windmill","courtyard","store",
	"lodge","wreck","caravan","villa","galley","villa",
	"wagon","longhouse","stair","courtyard","store","courtyard",
	"lion","column","marble","column","wagon","log",
]
const BASES := { "windmill": Rect2(11,70,51,30), "longhouse": Rect2(9,36,90,24),
	"threshing-barn": Rect2(7,35,105,22) }
# A small ambient colour shift on the same hand-painted field, applied to
# static terrain only. No rendering feedback, light nodes or live normals.
const LAND := [
	Color(1,1,1),Color(.93,1.07,1.28),Color(1.10,.96,.94),Color(1.24,1.07,.96),
	Color(1.05,1.25,1.61),Color(.93,1.10,1.42),Color(1.13,1.08,.96),Color(.92,.93,1.19),
	Color(.92,1.09,1.17),Color(1.09,.95,1.03),Color(.84,1.05,.99),Color(.81,1.05,.91),
	Color(1.07,.92,.92),Color(1.12,1.01,.96),Color(.94,1.09,1.17),Color(1.08,1.13,1.31)]
const DIM := Color(.91,.92,.86)
const SOFT := Color(.86,.89,.82,.85)
static var light: Texture2D
static var atlas: Texture2D
static var pieces := {}
static var masks := {}
var depth := Depth.new()
var layered := false
var theme := 0
var phase := 0
var fort := false
var compete := false
var obstacles: Array
var screen: Rect2
var scale: Vector2
var offset: Vector2

static func paint_light(canvas, area: Rect2, row: int, amount: float) -> void:
	const LIGHT_FILE := "res://skins/autumn/field.png"
	if light == null:
		if ResourceLoader.exists(LIGHT_FILE):
			light = load(LIGHT_FILE)
		else:
			light = ImageTexture.create_from_image(Image.load_from_file(LIGHT_FILE))
	canvas.draw_texture_rect(light,area,false,Color(LAND[row],amount))

static func prepare() -> void:
	if atlas != null: return
	var raw: Image
	if ResourceLoader.exists(FILE):
		atlas = load(FILE)
		raw = atlas.get_image()
	else:
		raw = Image.load_from_file(FILE)
		atlas = ImageTexture.create_from_image(raw)
	if raw.is_compressed(): raw.decompress()
	for key in Slices.RECTS:
		var piece := AtlasTexture.new()
		piece.atlas = atlas
		piece.region = Slices.RECTS[key]
		piece.filter_clip = true
		pieces[key] = piece
		var mask := BitMap.new()
		mask.create_from_image_alpha(raw.get_region(Rect2i(piece.region)),.40)
		masks[piece] = mask

func begin(canvas, terrain, arena: Rect2, overview: bool, row: int) -> void:
	prepare()
	theme = row
	fort = Features.is_fort(terrain.map_index)
	compete = terrain.map_index==10
	obstacles = terrain.WALLS
	scale = arena.size / Model.BATTLEFIELD.size
	offset = arena.position + (terrain.origin_offset - Model.BATTLEFIELD.position) * scale
	screen = arena if overview else Rect2(0,0,canvas.w,canvas.h)
	layered = not overview and canvas.game.phase=="battle"
	phase = 0
	if layered:
		depth.masks = masks
		depth.begin(canvas.game.sim.get_instance_id())
		canvas.renderer.scenery_layer = depth
		phase = posmod(floori(canvas.camera.render_tick(canvas)*5.0/canvas.game.HZ),6)

func draw(canvas, terrain, arena: Rect2, overview: bool, row: int) -> void:
	begin(canvas,terrain,arena,overview,row)
	margin(canvas,terrain)
	cover(canvas, terrain.WOODS)
	for i in terrain.WALLS.size():
		var wall: Rect2 = terrain.WALLS[i]
		var key := landmark(wall,i,terrain)
		building(canvas,wall,i,key)

func landmark(wall: Rect2, i: int, terrain) -> String:
	var names: Array = SETS[theme]
	var center := wall.get_center()
	if Model.BOARD.intersects(wall):
		if theme==0 and terrain.map_index==1: return "windmill"
		return names[0] if i%2==0 or Features.is_fort(terrain.map_index) else names[2]
	if theme==0:
		# Keep the mill and grain together at the eastern holding.
		if center.x>1200 and center.x<1650 and center.y<0: return "windmill"
		return ["longhouse","threshing-barn","rolls","longhouse"][i%4]
	return names[[1,2,1,0,2][i%5]]

func _screen_box(world: Rect2) -> Rect2:
	return Rect2(offset+world.position*scale,world.size*scale)

func _low(canvas, name: String, foot: Vector2, width: float, tint: Color) -> void:
	var src: Rect2 = Slices.RECTS[name]
	var extent := src.size*(width/src.size.x)
	var dst := _screen_box(Rect2(foot-extent*Vector2(.5,1),extent))
	if screen.intersects(dst): canvas.draw_texture_rect_region(atlas,dst,src,tint)

# Low, permeable objects frame two side entrances. Leave passable ground
# between the clusters, and omit them wherever authored play areas conflict.
func margin(canvas, terrain) -> void:
	if Features.is_custom_map(terrain.map_index): return
	var frost := theme in [4,5]
	var farm := theme in [0,2,3,6]
	var shore := theme in [1,5,14]
	var light := Color(.77,.80,.93,.90) if frost else Color(.88,.87,.80,.93)
	for site in [Vector2(275,441),Vector2(1036,218),Vector2(84,214),Vector2(1172,492)]:
		var frame := Rect2(site-Vector2(90,47),Vector2(180,87))
		if not screen.intersects(_screen_box(frame)): continue
		var free := true
		for area: Rect2 in terrain.WALLS:
			if area.intersects(frame):
				free=false
				break
		if not free: continue
		for area: Rect2 in terrain.WOODS:
			if area.intersects(frame):
				free=false
				break
		if not free: continue
		var west: bool = site.x<600
		var side := 1.0 if west else -1.0
		_low(canvas,"hawthorn",site+Vector2(-side*40,-14),78,light)
		_low(canvas,"broken-fence" if west else "fence",site+Vector2(side*9,-9),53,light)
		if farm:
			_low(canvas,"gleaned",site+Vector2(-side*17,25),113,Color(.90,.90,.79,.54))
			_low(canvas,"cart" if west else "sheaves",site+Vector2(-side*12,9),37,light)
			_low(canvas,"sacks",site+Vector2(side*15,13),25,light)
		else:
			_low(canvas,"trough" if shore else "stones",site+Vector2(side*8,6),38,light)
			_low(canvas,"stones",site+Vector2(-side*16,12),24,light)

func cover(canvas, woods: Array) -> void:
	var names: Array = SETS[theme]
	for i in woods.size():
		var patch: Rect2 = woods[i]
		if not screen.intersects(_screen_box(patch.grow(170 if fort else 70))): continue
		var center := patch.get_center()
		var outer := not Model.BOARD.intersects(patch)
		var name: String = names[4 if outer and i%3==1 else 3]
		if not fort and theme==5: name="ice-reed"
		if name=="ripe":
			var foot := Vector2(center.x + patch.size.x*.12,patch.end.y+15)
			_low(canvas,"gleaned",foot,minf(172,patch.size.x*.8),Color(.91,.90,.81,.68))
		if outer and fort:
			_verge(canvas,patch,i)
		var src: Rect2 = Slices.RECTS[name]
		# Overlap intact clumps across broad woodland. Taper the outer ranks
		# to approximate the authored ellipse, retaining the natural tips.
		var width := minf(minf(patch.size.x*1.04,patch.size.y*src.size.aspect()*1.08),285.0)
		# Keep long outer fields at the same pixel density as the smaller
		# patches. Stagger the clumps so distant rows do not stack in columns.
		if outer and patch.size.x>300.0: width=minf(width,210.0+(i%3)*11)
		var height := width / src.size.aspect()
		var rows := maxi(1,ceili((patch.size.y/height-1.16)/.69)+1)
		var pitch := (patch.size.y-height)/maxi(1,rows-1)
		for y in rows:
			var cy := center.y if rows==1 else patch.position.y+height*.5+y*pitch
			var u := (cy-center.y)/patch.size.y
			var span := patch.size.x*sqrt(maxf(.1,1.0-3.5*u*u))
			var w := minf(width,span*1.05)
			var cols := maxi(1,ceili((span/w-1.18)/.76)+1)
			for x in cols:
				var cx := center.x if cols==1 else patch.position.x+patch.size.x*.5+(span-w)*(float(x)/(cols-1)-.5)
				var ext := Vector2(w,w/src.size.aspect())
				var pivot := Vector2(cx,cy)
				if outer and rows>1 and cols>1:
					var alt: int = (x+2*y+i)%3
					ext *= 1.0 - .035*alt
					pivot += Vector2((y%2-.5)*w*.12,(alt-1)*height*.055)
				var dst := _screen_box(Rect2(pivot-ext*.5,ext))
				if not screen.intersects(dst): continue
				var frame := src
				frame.position.x += (src.size.x+2)*posmod(phase+i+2*y+x,6)
				var tint := Color(.90,.93,.85,.97) if (x+y+i)%3 else Color(.96,.95,.90,.97)
				canvas.draw_texture_rect_region(atlas,dst,frame,tint)
				if layered: depth.add_crop(atlas,dst,frame,tint)

# Continue fields past the opening view with strips of stubble, low fences
# and isolated trees. Leave the neighbouring movement lanes visually open.
func _verge(canvas, patch: Rect2, i: int) -> void:
	var side := 1 if i%2==0 else -1
	var foot := Vector2(patch.get_center().x+side*patch.size.x*.19,patch.end.y)
	var strip := Rect2(foot-Vector2(180,20),Vector2(360,90))
	for wall: Rect2 in obstacles:
		# Keep bundles clear of nearby roofs, even on shallow wall footprints.
		if strip.intersects(Rect2(wall.position.x,wall.end.y-wall.size.x*.8,wall.size.x,wall.size.x*.8)):
			return
	if theme in [0,2,3,6]:
		_low(canvas,"gleaned",foot+Vector2(34*side,39),180,Color(.89,.9,.79,.66))
		_low(canvas,"gleaned",foot+Vector2(-104*side,47),152,Color(.85,.87,.75,.56))
		_low(canvas,"sheaves" if i%3 else "cart",foot+Vector2(77*side,43),40,DIM)
	elif theme in [4,5]:
		_low(canvas,"stones",foot+Vector2(-48*side,21),88,SOFT)
	else:
		_low(canvas,"hawthorn",foot+Vector2(-57*side,25),124,SOFT)
	if i%3!=2:
		_low(canvas,"fence" if i%2 else "broken-fence",foot+Vector2(112*side,4),63,DIM)
	if theme not in [4,5,13] and i%3==1:
		var crown: Vector2 = Slices.RECTS["village-oak"].size*1.28
		_prop(canvas,"village-oak",Rect2(foot+Vector2(132*side,23)-crown*Vector2(.5,1),crown),-2-i,SOFT,1.0)

static func bounds(wall: Rect2, key: String) -> Rect2:
	var src: Rect2 = Slices.RECTS[key]
	var size := src.size*(wall.size.x/src.size.x)
	var foot := Vector2(wall.get_center().x,wall.end.y)
	if BASES.has(key):
		var base: Rect2 = BASES[key]
		var factor := wall.size.x/base.size.x
		if key=="windmill": factor=minf(1.24,factor)
		return Rect2(foot-Vector2(base.get_center().x,base.end.y)*factor,src.size*factor)
	return Rect2(foot-size*Vector2(.5,1),size)

func _prop(canvas, key: String, world: Rect2, id: int, tint: Color, upper: float) -> void:
	var target := _screen_box(world)
	if not screen.intersects(target): return
	if layered:
		depth.add_prop(id,pieces[key],target,tint,upper)
	else:
		canvas.draw_texture_rect_region(atlas,target,Slices.RECTS[key],tint)

func building(canvas, wall: Rect2, i: int, key: String, override_box := Rect2()) -> void:
	var box := override_box if override_box.has_area() else bounds(wall,key)
	# Keep the compact top landmark below the turn banner. Its low flanks
	# still mark the horizontal limits of the original obstacle.
	var top := compete and i==0
	if top and box.size.y>wall.size.y:
		var fitted := box.size*(wall.size.y/box.size.y)
		box = Rect2(wall.get_center()-fitted*.5,fitted)
	if not screen.intersects(_screen_box(box.merge(wall).grow(230))): return
	# Only existing obstacles receive buildings. Yard plants, low crops and
	# hedges are visual accents. The middle of the deployment zone stays clear.
	if key=="windmill":
		var foot := Vector2(wall.get_center().x,wall.end.y)
		_low(canvas,"gleaned",foot+Vector2(20,14),wall.size.x*1.43,Color(.93,.93,.82,.76))
		_low(canvas,"broken-fence",foot+Vector2(-wall.size.x*.42,-12),43,DIM)
		_low(canvas,"sacks",foot+Vector2(-wall.size.x*.45,0),28,DIM)
		_low(canvas,"sheaves",foot+Vector2(wall.size.x*.46,-3),40,DIM)
	if top:
		var edge := Vector2(wall.position.x,wall.end.y)
		_low(canvas,"gleaned" if theme==0 else "hawthorn",edge+Vector2(22,3),62,SOFT)
		_low(canvas,"sacks" if theme in [0,1,3,6] else "stones",edge+Vector2(wall.size.x-13,0),27,DIM)
	if not Model.BOARD.grow(16).intersects(wall):
		var cold := theme in [4,5]
		var side := -1 if i%2==0 else 1
		var foot := Vector2(wall.get_center().x,wall.end.y)
		var end := foot+Vector2(side*(wall.size.x*.5+42),-9-(i%3)*12)
		if theme in [0,1,2,3,6]:
			_low(canvas,"gleaned",foot+Vector2(-side*57,44),122+(i%3)*17,Color(.93,.93,.81,.62))
		var light := Color(.74,.78,.86,.90) if cold else Color(.84,.83,.77,.89)
		if not Model.BOARD.grow(95).intersects(wall):
			_low(canvas,"broken-fence" if i%2 else "fence",foot+Vector2(-side*(wall.size.x*.5+21),3),62,light)
			_low(canvas,["cart","trough","sacks","platform"][i%4],foot+Vector2(side*wall.size.x*.38,24),36,light)
			if theme==0 and i%2==1:
				_low(canvas,"gleaned",foot+Vector2(side*103,68),157,SOFT)
				_low(canvas,"sheaves",foot+Vector2(side*86,47),39,light)
		if i%3!=1:
			_low(canvas,"hawthorn",end+Vector2(side*21,17),92+(i%4)*12,Color(.75,.82,.91) if cold else DIM)
		if not cold and i%4!=2:
			var size: Vector2 = Slices.RECTS["village-oak"].size*(.82+(i%4)*.1)
			_prop(canvas,"village-oak",Rect2(end-size*Vector2(.5,1),size),i*2+1,SOFT,1.0)
	var upper := clampf((wall.position.y-box.position.y)/box.size.y,.0,1.0)
	var tint := Color.WHITE if Model.BOARD.intersects(wall) else DIM
	_prop(canvas,key,box,i*2,tint,upper if upper>.18 else 1.0)
