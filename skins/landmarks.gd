extends Node2D

var terrain
# Room panoramas carry a full bake. In matches only ground is cached.
var ground_only := false
var ground_cached := false
const Model = preload("res://src/campaign_model.gd")
const Marks = preload("res://src/field_marks.gd")
const Features = preload("res://src/field_features.gd")
const FortLandscape = preload("res://skins/fort_landscape.gd")
var oak_trial := preload("res://skins/oak_trial.gd").new()
var fort_meadow: Texture2D
# Watchtower, croft, keep, chapel, ruin, mill, oak, fir, amber oak.
var rng = RandomNumberGenerator.new()
var ground: Texture2D
# Reuse the sprites in the deployment strip without re-baking the full map when
# someone pans, changes view, locks a formation or starts a network battle.
var plan_sprites: Array = []
var canopy_edges: Array[Dictionary] = []

func _stamp(atlas: Texture2D, target: Rect2, source: Rect2, tint: Color):
	draw_texture_rect_region(atlas, target, source, tint)
	if Features.is_fort(terrain.map_index):
		return # Forest Fort uses the complete bake in deployment.
	var extent = target.size.abs()
	var center = target.position + extent / 2
	if Model.DEPLOY_BOUNDS.grow(180).has_point(center):
		plan_sprites.append([atlas, center, target.size, source, tint])

func draw_plan(g, mirror: bool):
	if region >= 0:
		g.draw_rect(g.field, Color(Color(SOIL[region]), 0.76 if region in [3, 4] else 0.49))
	var factor = sqrt(g.field.get_area() / g._deploy_view().get_area())
	for entry in plan_sprites:
		var point: Vector2 = entry[1]
		var extent: Vector2 = entry[2] * factor
		if mirror:
			point.x = g.game.board.position.x + g.game.board.end.x - point.x
			extent.x = -extent.x
		var box = Rect2(g.project(point) - extent.abs()/2, extent)
		if Rect2(box.position, extent.abs()).intersects(g.field):
			g.draw_texture_rect_region(entry[0], box, entry[3], entry[4])

# Forest cover uses the union of ellipses. Clip internal seams once per map,
# keeping the same gaps and clearings in deployment and in battle.
func _build_canopy_edges() -> void:
	canopy_edges.clear()
	var field := Rect2(Model.BATTLEFIELD.position - terrain.origin_offset, Model.BATTLEFIELD.size)
	var border := PackedVector2Array([
		field.position, Vector2(field.end.x, field.position.y),
		field.end, Vector2(field.position.x, field.end.y)
	])
	var crowns: Array[PackedVector2Array] = []
	for i in terrain.WOODS.size():
		crowns.append(terrain.forest_outline(i))
	for i in crowns.size():
		var loop := crowns[i].duplicate()
		loop.append(loop[0])
		var paths: Array[PackedVector2Array] = [loop]
		if not field.encloses(terrain.WOODS[i]):
			paths = Geometry2D.intersect_polyline_with_polygon(loop, border)
		for j in crowns.size():
			if i == j or not terrain.WOODS[i].intersects(terrain.WOODS[j]):
				continue
			var visible: Array[PackedVector2Array] = []
			for path in paths:
				visible.append_array(Geometry2D.clip_polyline_with_polygon(path, crowns[j]))
			paths = visible
		canopy_edges.append({"bounds": terrain.WOODS[i], "paths": paths})

func draw_guide(g, mirror: bool, focus: Vector2) -> void:
	var start: Vector2 = g.project(terrain.origin_offset)
	var end: Vector2 = g.project(terrain.origin_offset + Model.BOARD.size)
	if mirror:
		var right := end.x
		end.x = start.x
		start.x = right
	var ratio := (end - start) / Model.BOARD.size
	var view := Transform2D(Vector2(ratio.x, 0), Vector2(0, ratio.y), start)
	# Reveal only terrain around the destination, especially in the overview.
	const RADIUS := 125.0
	var screen_focus: Vector2 = g.project(focus)
	var screen_radius := RADIUS * absf(ratio.x)
	var area := Rect2(screen_focus, Vector2.ZERO).grow(screen_radius)
	for edge in canopy_edges:
		if not area.intersects(view * edge.bounds):
			continue
		for path: PackedVector2Array in edge.paths:
			var line := view * path
			Marks.faded_edge(g, line, Color("aaca78"), screen_focus, screen_radius, 53.0 * absf(ratio.x))
const Pixels = preload("res://src/pixel_units.gd")
const WarRoom = preload("res://src/war_room.gd")
var regional := preload("res://skins/region_art.gd").new()
var biomes: Texture2D
var region: int
var _banner_tex: Dictionary = {}
var crossings = []
# Region index -> war_room.CIVILIZATIONS crest index for the map standard.
const EMBLEMS = [6,1,5,4,11,9,7,10]
const SOIL = ["958271","70885a","799889","afc1cb","d9b479","ad9e76","b99f66","52775b"]

func _atlas(path):
	return load(path) if ResourceLoader.exists(path) else ImageTexture.create_from_image(Image.load_from_file(path))

func _ready():
	fort_meadow = _atlas("res://skins/fort_meadow.png")
	biomes = _atlas("res://skins/biomes.png")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw():
	ground_cached = ground_only
	crossings.clear()
	plan_sprites.clear()
	_build_canopy_edges()
	rng.seed = 3057
	region = Features.base_index(terrain.map_index)-2
	var scale_factor = Vector2(get_viewport_rect().size)/Model.BATTLEFIELD.size
	var translation: Vector2 = -Model.BATTLEFIELD.position * scale_factor
	if Features.is_fort(terrain.map_index):
		draw_set_transform(translation,0,scale_factor)
		if oak_trial.active(terrain.map_index):
			oak_trial.paint(self, fort_meadow)
		else:
			FortLandscape.new().paint(self, fort_meadow)
		return
	if region < 0:
		draw_texture_rect(ground, get_viewport_rect(), false)
		return
	regional.prepare(self, region)
	regional.soil(self, fort_meadow, get_viewport_rect(), region)
	draw_set_transform(translation,0,scale_factor)
	regional.offset = Vector2.ZERO
	regional.scatter(self, Rect2(Model.BATTLEFIELD.position - regional.offset, Model.BATTLEFIELD.size))
	_region_ground()
	# Keep authored water crossings, not the painted road network.
	if not crossings.is_empty():
		for points in terrain.lanes: _crossings(points)
	if ground_only: return
	regional.woodland(self, terrain.WOODS)
	if terrain.get("lots") is Array and terrain.lots.size() == terrain.WALLS.size() and not terrain.lots.is_empty():
		regional.settlement_kinds(self, terrain.WALLS, terrain.lots)
	else:
		regional.settlement(self, terrain.WALLS)

func _tile(atlas,idx,p,width,tint=Color.WHITE,flip=false):
	var cell = atlas.get_size()/4
	var source = Rect2(Vector2(idx%4,idx/4)*cell,cell).grow(-3)
	var size = Vector2.ONE * width
	var target = Rect2(p - size/2, size)
	if flip: target.size.x *= -1
	_stamp(atlas, target, source, tint)

# Shallow crossings and distant slopes are decorative. Only WALLS stop a march.
func _standard(p):
	draw_line(p,p+Vector2(0,-95),Color("362d27"),5)
	draw_line(p,p+Vector2(0,-95),Color("efd690"),2)
	var top = p+Vector2(0,-88)
	draw_circle(top+Vector2(0,-7),4,Color("fbd889"))
	var crest: int = EMBLEMS[clampi(region,0,EMBLEMS.size()-1)]
	if not _banner_tex.has(crest):
		var id: int = Pixels.NAMES.find(WarRoom.CIVILIZATIONS[crest])
		_banner_tex[crest] = ImageTexture.create_from_image(WarRoom.banner_image(id))
	var w := 34.0
	var box := Rect2(Vector2(top.x - w * 0.5, top.y - 2), Vector2(w, w * 54.0 / 44.0))
	draw_texture_rect(_banner_tex[crest], Rect2(box.position + Vector2(2, 3), box.size), false, Color("130c0980"))
	draw_texture_rect(_banner_tex[crest], box, false)

func _river_y(x,level):
	return level+sin(x*0.003+region)*115+sin(x*0.007+0.8)*37+sin(x*0.013)*13

func _stream(level,depth,ink,coast=0):
	var foam = PackedVector2Array()
	var far = PackedVector2Array()
	for x in range(-2300, 3500, 14):
		var p = Vector2(x,_river_y(x,level))
		var radius = depth*(0.51+0.15*sin(x*0.004)+0.055*cos(x*0.011))
		var near = p+Vector2(0,radius if coast==0 else 0)
		var outer = p+Vector2(0,-radius if coast==0 else coast*1050)
		foam.append(near)
		far.append(outer)
		# Short segments allow the shoreline and the channel to change width independently.
		if foam.size()>1:
			draw_polygon([foam[-2],near,outer,far[-2]],[Color(ink).lightened(0.22),Color(ink).lightened(0.22),Color(ink),Color(ink)])

	for i in foam.size():
		for j in (9 if coast else 3):
			var q = foam[i].lerp(far[i],rng.randf_range(0.04,0.89))
			var length = rng.randf_range(7,56)
			draw_line(q,q+Vector2(length,0),Color("d8fffa37") if j%3 else Color("173e611f"),2.2)
		if coast:
			var at = foam[i]+Vector2(0,coast*(32+sin(i*0.24)*15))
			if i%9<6: draw_line(at,at+Vector2(19,foam[mini(i+1,foam.size()-1)].y-foam[i].y),Color("dcf9ee88"),3)
	for bank in [foam,far]:
		draw_polyline(bank,Color("e3d7ac55"),34)
		draw_polyline(bank,Color("f0edcf90"),9)
		draw_polyline(bank,Color("eaffeccb"),2)
	if coast == 0: crossings.append([level,depth])

func _bridge(p,angle,span):
	var dir = Vector2.from_angle(angle)
	var side = dir.orthogonal()
	for k in range(-span,span,9):
		var q = p+k*dir
		draw_line(q-side*23,q+side*23,Color("4b3930"),10)
		draw_line(q-side*21,q+side*21,Color("cead7c") if k%2 else Color("ba9366"),7)
	for sign_y in [-1,1]:
		var q = p+sign_y*side*21
		draw_line(q-dir*span,q+dir*span,Color("553729"),4)
		for j in range(-span,span+1,32):
			draw_circle(q+dir*j,5,Color("634331"))
			draw_circle(q+dir*j-Vector2(1,2),3,Color("f4e5be"))

func _region_ground():
	rng.seed = 761+region
	match region:
		2:
			_stream(-520,130,"438f91")
			_stream(1105,90,"428987")
		3: _stream(1220,350,"396a89",1)
		4:
			for r in terrain.WOODS:
				var center = r.get_center()+Vector2(0,r.size.y*0.36)
				for layer in 3:
					var edge = PackedVector2Array()
					for i in 48:
						var a = TAU*i/48
						var radius = 0.57-layer*0.073+0.035*sin(a*5)+0.065*cos(a*3)
						edge.append(center+Vector2.from_angle(a)*r.size*radius)
					draw_colored_polygon(edge,Color(["9b9f69","75b1a0","4a9290"][layer]))
				for j in 26:
					var p = center+Vector2.from_angle(rng.randf()*TAU)*r.size*rng.randf_range(0.08,0.35)
					draw_line(p,p+Vector2(17,0),Color("c0ffef85"),2)
		5: _stream(-565,440,"265e8e",-1)
		7: _stream(790,88,"377b72")
	for peak in terrain.ridges:
		_tile(biomes,region*2,Vector2(peak.x,peak.y),peak.z,Color.WHITE,peak.x>800)

func _crossings(points: Array):
	var curve = Curve2D.new()
	curve.bake_interval = 10.0
	for i in points.size():
		var v = (points[mini(i+1,points.size()-1)]-points[maxi(0,i-1)])*0.15
		curve.add_point(points[i],-v,v)
	var path = curve.get_baked_points()

	for water in crossings:
		var last = -200.0
		for i in range(1,path.size()):
			var a = path[i-1]
			var b = path[i]
			if (a.y-_river_y(a.x,water[0]))*(b.y-_river_y(b.x,water[0])) > 0: continue
			if i-last < 20: continue
			last = i
			var angle = a.angle_to_point(b)
			var slope = (_river_y(a.x+4,water[0])-_river_y(a.x-4,water[0]))/8
			var depth = water[1]*(0.51+0.15*sin(a.x*0.004)+0.055*cos(a.x*0.011))
			_bridge(a,angle,ceili(depth/maxf(0.55,absf(sin(angle)-slope*cos(angle)))+27))
