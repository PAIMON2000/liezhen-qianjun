extends RefCounted

const SIZE := Vector2(4096, 2304)
const PAINT_SIZE := Vector2i(2048, 1152)
const NEUTRAL_COLORS := [Color("776e65"), Color("b65b46"), Color("e0d3a7")]

const REGION := 1.55
const DETAIL := 3.5
const MAST_RECT := Rect2(1312,672,896,1088)
# World anchors. Priority silhouettes still show at regional scale.
const MAST_RIDGE := [
	[5,1516,838,44], [2,1559,835,48], [6,1585,849,27],
	[3,1548,854,24], [5,1591,914,30],
	[4,1580,924,63], [3,1620,924,56], [5,1655,938,39], [3,1638,953,25],
	[6,1739,1092,32], [8,1760,1108,60], [0,1802,1132,88],
	[1,1859,1157,82], [8,1897,1173,38], [6,1827,1160,38],
	[6,1776,1151,42], [2,2041,1182,42],
	[4,1926,1189,59], [3,1918,1263,61], [5,1965,1252,45],
	[7,1886,1275,39], [4,1847,1289,55], [6,1764,1348,45], [3,1898,1251,31], [5,1945,1284,32], [6,1787,1358,30]]

const SCENERY := [
	[1,1424,980,23], [0,1420,920,15], [1,1702,857,22],
	[1,1985,1059,25], [1,2027,1275,22], [1,1814,1444,21],
	[1,1725,1515,22], [0,1695,1500,17],
	[4,1594,1020,27], [8,1634,1017,13], [3,1648,1125,23],
	[4,1776,1177,24], [5,1887,1233,25], [8,1791,1080,15],
	[0,1412,855,32], [0,1493,788,22], [0,1667,828,34],
	[0,1416,1035,24], [0,1777,960,25], [0,2017,1088,28],
	[0,1939,1416,25], [0,1794,1561,20],
	[1,1389,981,24], [1,1678,880,21], [1,1916,994,24],
	[1,2055,1297,24], [1,1816,1507,21],
	[2,1469,1022,33],
	[2,1559,1064,24], [2,1585,1079,32], [2,1730,1232,34],
	[2,1760,1243,46], [2,1812,1402,34], [2,1699,1576,25],
	[7,1496,1041,30], [7,1874,1094,28],
	[7,1805,1204,35],
	[6,1661,1044,34], [6,1730,1043,31], [6,1486,889,27], [6,1747,1310,27],
	[3,1899,1224,25], [8,1840,1231,16],
	[4,1494,1094,34], [4,1581,1003,34], [4,1726,1174,32],
	[5,1656,1164,41], [5,1853,1064,37],
	[8,1514,977,16], [8,1593,884,15], [8,1951,1133,16],
	[8,1988,1218,16], [8,1796,1353,16], [8,1691,1609,16]]
var coast: Texture2D
var props: Array[Texture2D] = []
var ridge: Array[Texture2D] = []
var ocean: Texture2D
var paper: Texture2D
var cities := PackedVector2Array()
var roads := []
var buildings: Array[Texture2D] = []
var ports := {}
var mast_ports := {}
# White Mast prototype. Cache the land silhouettes independently of ownership.
var mast_masks := {}
var mast_bounds := {}
var gates := {}
var original_capitals := {}
var relief := []
var mainland: Texture2D
var regions: Array[Texture2D] = []
var colors: Array[Color] = []
var dyes := {}
var centers := PackedVector2Array()
var counts := PackedInt32Array()
var _province_counts := PackedInt32Array()
var _province_sums := PackedVector2Array()
# Each run contains x, y, length and city IDs at this pixel, its right and its lower edge.
var _runs := PackedInt32Array()
var _overlay: ImageTexture
var _last_owners := []


func _image(path: String) -> Image:
	if ResourceLoader.exists(path):
		var texture = load(path)
		if texture is Texture2D:
			var image: Image = texture.get_image()
			if image.is_compressed():
				image.decompress()
			return image
	return Image.load_from_file(path)


func _init() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/chart.json"))
	var realms = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/realms.json"))
	for p in data.cities:
		cities.append(Vector2(p[0], p[1]))
	for i in data.get("gates", []):
		gates[int(i)] = true
	for i in realms.owner.size():
		if realms.owner[i] == 0: mast_bounds[i] = Rect2i()
	for e in data.roads:
		var a := int(e[0])
		var b := int(e[1])
		if e[2]:
			ports[a] = true
			ports[b] = true
			for endpoint in [a,b]:
				if int(realms.owner[endpoint]) == 0: mast_ports[endpoint] = true
		var points := PackedVector2Array()
		for p in e[3]:
			points.append(Vector2(p[0], p[1]))
		roads.append([a, b, bool(e[2]), points])
	for realm in realms.realms:
		original_capitals[int(realm.capital)] = true
		colors.append(Color(realm.color))
	colors.append_array(NEUTRAL_COLORS)
	# Individually dyed cloth. The same loom, trim, and emblem remain in use.
	var cloth := [
		"265669","446332","653747","56374d","823833","153f53","294c47","27445c",
		"724235","335352","683744","7b3033","325068","214d59","29475b","54394a",
		"dfbd78","dba65e","7ea8af","e2bd74","d6b272","edb640","db926f","cebe8b",
		"dda453","c6b674","d5ae59","e4b269","d48c52","c8b378","dbc68f","86aba1"]
	for n in range(19,51):
		var dye := Color(cloth[n-19])
		dyes[n]=dye
		colors.append(dye.lerp(Color("ffefcd"),0.34 if n<35 else 0.09))
	var paper_image := _image("res://data/ember/paper.png")
	# The corner is entirely open ocean. Tile that material into the letterbox.
	ocean = ImageTexture.create_from_image(paper_image.get_region(Rect2i(0,0,68,56)))
	var shore := _image("res://data/ember/mast_coast.png")
	shore.generate_mipmaps()
	coast = ImageTexture.create_from_image(shore)
	_load_sheet("res://data/ember/mast_props.png",props)
	_load_sheet("res://data/ember/mast_ridge.png",ridge)
	paper_image.generate_mipmaps()
	paper = ImageTexture.create_from_image(paper_image)
	var sheet := _image("res://data/ember/settlements.png")
	for i in 20:
		var cell := sheet.get_region(Rect2i((i % 5) * 64, (i / 5) * 64, 64, 64))
		buildings.append(ImageTexture.create_from_image(cell.get_region(cell.get_used_rect())))
	_load_sheet("res://data/ember/regions.png",regions,8,48)
	var ground := _image("res://data/ember/mainland.png")
	ground.generate_mipmaps()
	mainland = ImageTexture.create_from_image(ground)
	relief = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/scenery.json"))


func _load_sheet(path: String, textures: Array[Texture2D], columns := 3, count := 9) -> void:
	var sheet := _image(path)
	for i in count:
		var cell := sheet.get_region(Rect2i(i%columns*64,i/columns*64,64,64))
		# Preserve the old footprint with transparent padding instead of a dark rim.
		textures.append(ImageTexture.create_from_image(cell.get_region(cell.get_used_rect().grow(1))))


func site(i: int) -> Vector2:
	return cities[i]


func overview_site(r, i: int) -> bool:
	return not r.army[i].is_empty() or i in [r.selected, r.target] or i in r.capitals or ports.has(i) or (r.target < 0 and r.valid(r.selected,i))


func width(i: int, r) -> float:
	if original_capitals.has(i): return 64.0
	if r.settlements[i] == r.Settlement.CITY: return 56.0
	return 42.0 if r.settlements[i] == r.Settlement.VILLAGE_A else 36.0


func _prepare_runs() -> void:
	var image := _image("res://data/ember/provinces.png")
	image.clear_mipmaps()
	image.convert(Image.FORMAT_L8)
	image.resize(PAINT_SIZE.x, PAINT_SIZE.y, Image.INTERPOLATE_NEAREST)
	var pixels := image.get_data()
	var stride := PAINT_SIZE.x
	_province_sums.resize(cities.size() + 1)
	_province_counts.resize(cities.size() + 1)
	for y in PAINT_SIZE.y:
		var row := y * stride
		var start := 0
		var previous := -1
		for x in stride + 1:
			var key := -1
			if x < stride:
				var id := int(pixels[row + x])
				if id != 0:
					var right := int(pixels[row + x + 1]) if x + 1 < stride else 0
					var lower := int(pixels[row + x + stride]) if y + 1 < PAINT_SIZE.y else 0
					if right == id:
						right = 0
					if lower == id:
						lower = 0
					key = id | (right << 8) | (lower << 16)
			if key == previous:
				continue
			if previous >= 0:
				var length := x - start
				var province := previous & 255
				_runs.append_array(PackedInt32Array([start, y, length, previous]))
				if mast_bounds.has(province-1):
					var strip := Rect2i(start,y,length,1)
					var bounds: Rect2i = mast_bounds[province-1]
					mast_bounds[province-1] = bounds.merge(strip) if bounds.has_area() else strip
				_province_counts[province] += length
				_province_sums[province] += Vector2((start + (length - 1) * 0.5) * length, y * length) * 2
			start = x
			previous = key


	# Only fifteen local textures, allocated once. Preserve boundary ink above the tint.
	var masks := {}
	for site_id in mast_bounds:
		var size: Vector2i = mast_bounds[site_id].size
		masks[site_id] = Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	for k in range(0, _runs.size(), 4):
		var site_id := (_runs[k+3] & 255) - 1
		if not masks.has(site_id): continue
		var pos := Vector2i(_runs[k], _runs[k+1]) - Vector2i(mast_bounds[site_id].position)
		masks[site_id].fill_rect(Rect2i(pos, Vector2i(_runs[k+2],1)), Color.WHITE)
	for site_id in masks:
		masks[site_id].generate_mipmaps()
		mast_masks[site_id] = ImageTexture.create_from_image(masks[site_id])


func _mast_tint(g, r, box: Rect2, zoom: float) -> void:
	var alpha := remap(clampf(zoom,1,2.4),1,2.4,0.65,0.40)
	if zoom > 2.4: alpha = remap(clampf(zoom,2.4,4.8),2.4,4.8,0.40,0.25)
	if zoom > 4.8: alpha = remap(clampf(zoom,4.8,8),4.8,8,0.25,0.18)
	var scale := box.size / Vector2(PAINT_SIZE)
	for i in mast_masks:
		var b := Rect2(mast_bounds[i])
		var rect := Rect2(box.position + b.position*scale, b.size*scale)
		var tint := Color(colors[r.owner[i]],alpha)
		if zoom >= REGION and r.selected >= 0 and r.owner[r.selected] == r.player and r.owner[i] != r.player and r.valid(r.selected,i):
			if r.target < 0:
				tint = Color("ffda65",0.45)
			elif r.target == i:
				tint = Color("ef6938",0.49)
		g.draw_texture_rect(mast_masks[i],rect,false,tint)


func _paint(owners: Array) -> void:
	if _overlay != null and owners == _last_owners:
		return
	if _runs.is_empty():
		_prepare_runs()
	var palette: Array[Color] = []
	palette.append(Color.TRANSPARENT)
	centers.resize(colors.size())
	counts.resize(colors.size())
	centers.fill(Vector2.ZERO)
	counts.fill(0)
	for i in owners.size():
		var owner := int(owners[i])
		palette.append(Color(colors[owner], 0.49))
		centers[owner] += _province_sums[i + 1]
		counts[owner] += _province_counts[i + 1]
	for i in colors.size():
		if counts[i] > 0:
			centers[i] /= counts[i]
	var image := Image.create(PAINT_SIZE.x, PAINT_SIZE.y, false, Image.FORMAT_RGBA8)
	for k in range(0, _runs.size(), 4):
		var key := _runs[k + 3]
		var id := key & 255
		var right := (key >> 8) & 255
		var lower := (key >> 16) & 255
		var owner: int = owners[id - 1]
		var border: bool = (right != 0 and owners[right - 1] != owner) or (lower != 0 and owners[lower - 1] != owner)
		var color := palette[id]
		if not border and (right != 0 or lower != 0):
			color = color.lerp(Color("64482e"), 0.32)
		if mast_bounds.has(id-1):
			color = Color("64482e48") if right != 0 or lower != 0 else Color.TRANSPARENT
		if border:
			color = Color("563e2cd9")
		image.fill_rect(Rect2i(_runs[k], _runs[k + 1], _runs[k + 2], 1), color)
	image.generate_mipmaps()
	if _overlay == null:
		_overlay = ImageTexture.create_from_image(image)
	else:
		_overlay.update(image)
	_last_owners = owners.duplicate()


func building_rect(kind: int, p: Vector2, w: float) -> Rect2:
	var building := buildings[kind]
	var size := (building.get_size() * w / building.get_width()).round()
	return Rect2((p - size * 0.5).round(), size)


func _edge_key(a: int, b: int) -> int:
	return mini(a, b) * cities.size() + maxi(a, b)


func _road(g, e: Array, box: Rect2, scale: Vector2, zoom: float, highlighted: bool, chosen: bool) -> void:
	var line: PackedVector2Array = Transform2D(0.0, scale, 0.0, box.position) * e[3]
	var w := clampf(zoom * 1.15, 1.05, 4.5)
	if highlighted:
		w += 1.7
	if chosen:
		w += 1.1
	if e[2] and not highlighted and not chosen:
		w = clampf(zoom * 0.45, 1.1, 2.0)
	if chosen and not e[2] and (mast_bounds.has(e[0]) or mast_bounds.has(e[1])):
		w = clampf(zoom*0.48,1.4,3.2)
	var local_ferry := mast_ports.has(e[0]) or mast_ports.has(e[1])
	if local_ferry and not highlighted and not chosen: w *= 0.70
	var edge := Color("775234cc")
	var ink := Color("fff0bece")
	if highlighted:
		edge = Color("67441c")
		ink = Color("ffd261")
	if chosen:
		edge = Color("71360f")
		ink = Color("fff7ac")
	var a := Vector2(line[0])
	var b := Vector2(line[-1])
	if e[2]:
		if line.size() == 4:
			for approach in [[a, line[1], e[0]], [b, line[2], e[1]]]:
				if zoom >= DETAIL:
					var tip: Vector2 = approach[1]
					var dir: Vector2 = (tip - approach[0]).normalized()
					var start := tip - dir * minf(approach[0].distance_to(tip),scale.x*30)
					g.draw_line(start,tip,Color("594430"),scale.x*10)
					for k in 6:
						var plank := start.lerp(tip,k/5.0)
						var arm := dir.orthogonal()*scale.x*(6 if k%5==0 else 4)
						g.draw_line(plank-arm,plank+arm,Color("c1925a"),scale.x*3.5)
					g.draw_line(approach[0], start, edge, w + 1.2, true)
					g.draw_line(approach[0], start, ink, w, true)
					continue
				g.draw_line(approach[0], approach[1], edge, w + 1.2, true)
				g.draw_line(approach[0], approach[1], ink, w, true)
			a = line[1]
			b = line[2]
		var dash := clampf(zoom * 3.2, 3.2, 12.0)
		if local_ferry and not highlighted and not chosen:
			g.draw_dashed_line(a,b,Color("453a2c90"),w+0.65,dash,true,true)
			g.draw_dashed_line(a,b,Color("fff0c3de"),w,dash,true,true)
			return
		g.draw_dashed_line(a, b, Color("3d382c"), w + 1, dash, true, true)
		g.draw_dashed_line(a, b, ink if highlighted or chosen else Color("f3db9a"), w, dash, true, true)
	else:
		g.draw_polyline(line, edge, w + 1.1, true)
		g.draw_polyline(line, ink, w, true)


func _island_layer(g, box: Rect2, visible: Rect2, zoom: float, items: Array, textures: Array[Texture2D], alpha: float) -> void:
	var scale := box.size / SIZE
	for item in items:
		var at := Vector2(item[1],item[2])
		if not visible.has_point(at) or (zoom < DETAIL and item[3] < 50): continue
		var tex := textures[item[0]]
		var extent := (tex.get_size() * float(item[3]) * scale.x / tex.get_width()).round()
		var center := box.position + at * scale
		g.draw_texture_rect(tex, Rect2((center - extent*0.5).round(),extent),false,Color(1,1,1,alpha))


func draw(g, view, box: Rect2) -> void:
	var r = view.r
	var scale := box.size / SIZE
	var zoom := float(view.zoom)
	var bounds: Rect2 = view.area(g)
	var visible := Rect2((bounds.position - box.position) / scale, bounds.size / scale).grow(100)
	_paint(r.owner)
	g.draw_texture_rect(paper, box, false)
	g.draw_texture_rect(mainland, box, false, Color(1,1,1,clampf(zoom - 0.65, 0.35, 1.0)))
	if visible.intersects(MAST_RECT):
		var shore_rect := Rect2(box.position + MAST_RECT.position * scale, MAST_RECT.size * scale)
		g.draw_texture_rect(coast, shore_rect, false, Color(1,1,1,clampf(zoom - 0.65, 0.35, 1.0)))
		_mast_tint(g,r,box,zoom)
	g.draw_texture_rect(_overlay, box, false)
	var compact := zoom < REGION
	if not compact:
		_island_layer(g,box,visible,zoom,relief,regions,0.91)
	if not compact and visible.intersects(MAST_RECT):
		_island_layer(g,box,visible,zoom,MAST_RIDGE,ridge,0.96)
		if zoom >= DETAIL:
			_island_layer(g,box,visible,zoom,SCENERY,props,0.88)
	var reachable := {}
	var journey := {}
	var selected := int(r.selected)
	var target := int(r.target)
	if selected >= 0 and r.owner[selected] == r.player:
		for dest in r.paths[selected]:
			if r.valid(selected, dest):
				reachable[_edge_key(selected, dest)] = true
		if target >= 0:
			var path: Array = r.route(selected, target)
			for i in range(path.size() - 1):
				journey[_edge_key(path[i], path[i + 1])] = true
	# Ferries stay visible. Land routes appear only for the chosen journey.
	for e in roads:
		if not e[2]: continue
		var points: PackedVector2Array = e[3]
		if not visible.intersects(Rect2(points[0], points[-1] - points[0]).abs().grow(32)):
			continue
		var key := _edge_key(e[0], e[1])
		if not reachable.has(key) and not journey.has(key):
			_road(g, e, box, scale, zoom, false, false)
	for e in roads:
		var key := _edge_key(e[0], e[1])
		if e[2] and reachable.has(key) and not journey.has(key):
			_road(g, e, box, scale, zoom, true, false)
	for e in roads:
		var key := _edge_key(e[0], e[1])
		if journey.has(key):
			_road(g, e, box, scale, zoom, true, true)
	for i in cities.size():
		if not visible.has_point(cities[i]):
			continue
		var p := box.position + cities[i] * scale
		var w := maxf(6.0, width(i, r) * scale.x)
		var major: bool = r.settlements[i] == r.Settlement.CITY
		var marked := i == selected or i == target
		if marked and not mast_bounds.has(i):
			var accent := Color("ffb53a") if i == selected else Color("ef7646")
			g.draw_circle(p, maxf(w * 0.72, 6.0), accent, false, 2.0, true)
		var available: bool = target < 0 and reachable.has(_edge_key(selected, i))
		if compact and not overview_site(r, i): continue
		if compact and not marked and not available and not r.army[i]:
			if i in r.capitals:
				w = 12.0
			elif ports.has(i):
				g.draw_circle(p,2.4,Color("20424b"))
				g.draw_circle(p,1.45,Color("8ee4d4"))
				continue
		elif zoom < DETAIL and not major and not marked and not ports.has(i) and not available and not r.army[i]:
			g.draw_circle(p, 1.55, Color("61453699"), true, -1, true)
			continue
		var kind: int = r.homes[i] if major else 15 + r.settlements[i]
		var building := buildings[kind]
		var rect := building_rect(kind,p,w)
		var local_site := mast_bounds.has(i)
		if local_site and available:
			var foot := Vector2(rect.get_center().x,rect.end.y-1)
			var glow := Color("ffda54") if r.owner[i] != r.player else Color("8ffada")
			for layer in 5:
				var reach := w * (0.71 - 0.07 * layer)
				var h := maxf(1.0,reach*0.23)
				var oval := PackedVector2Array()
				for j in 24:
					oval.append(foot + Vector2.from_angle(j*TAU/24)*Vector2(reach,h))
				g.draw_colored_polygon(oval,Color(glow,0.12+layer*0.07))
		g.draw_texture_rect(building, rect, false)
		if available and not local_site:
			var base := Vector2(p.x, rect.end.y + 1)
			var d := Vector2(minf(6, w * 0.4), 0)
			g.draw_line(base - d, base + d, Color("57371c"), 3)
			g.draw_line(base - d, base + d, Color("ffdb61"), 1.5)
		if ports.has(i):
			var q := p + Vector2(0, rect.size.y * 0.38)
			for part in [1.0, 0.63]:
				var hull := PackedVector2Array()
				for v in [Vector2(-0.36, -0.08), Vector2(0.36, -0.08), Vector2(0.22, 0.11), Vector2(-0.22, 0.11)]:
					hull.append(q + v * w * part)
				g.draw_colored_polygon(hull, Color("203c40") if part == 1.0 else Color("68e1d7"))
		if gates.has(i):
			for side in [-1, 1]:
				var foot := p + Vector2(side * 0.48, 0.2) * w
				g.draw_line(foot, foot - Vector2(0, w * 0.55), Color("56331f"), w * 0.19)
				g.draw_line(foot, foot - Vector2(0, w * 0.49), Color("ca6730"), w * 0.09)
