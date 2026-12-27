extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const Features = preload("res://src/field_features.gd")
# Index 0..7 follows FieldFeatures maps 2..9. These are paint choices only.
# Each list follows the existing lot order, including landmarks at crossings.
const LOTS := [
	[16, 17, 17, 0, 1, 16, 17, 1, 17],
	[3, 2, 2, 2, 3, 2, 2, 2, 2],
	[18, 4, 5, 5, 4, 18, 4, 5, 5, 4],
	[6, 7, 7, 7, 6, 7, 7, 7],
	[19, 9, 20, 8, 19, 9, 8, 20, 19, 9],
	[10, 11, 21, 11, 21, 21, 11, 21, 10, 11, 21, 11],
	[13, 12, 22, 12, 12, 13, 22, 12, 12, 12],
	[14, 23, 23, 15, 14, 15, 23, 14],
]
const WASH := ["bd945340", "56824236", "4c9b833c", "c3e0f4bc", "efc17ca8", "ccb56564", "dca84270", "25766053"]
const LIGHT := ["ffe59326", "ebed8725", "f5e38522", "f4faff38", "ffe5ab36", "ffdf932b", "ffd16f28", "d0e37727"]
const EDGE := ["66424934", "20403442", "2a555b36", "416a9230", "a4592c33", "624a4130", "85512c3a", "123c3845"]
const BASE := [
	Color(1.25,1.19,1.06), Color(1.13,1.2,0.99), Color(1.12,1.23,1.14), Color(1.33,1.46,1.96),
	Color(1.94,1.32,1.05), Color(1.42,1.18,0.94), Color(1.58,1.25,0.87), Color(1.02,1.21,1.15)
]
const FLOOR := ["84585c","395934","486c42","688b9e","8b9959","667444","a47132","215640"]
const VERGE := ["efa8ae","b7b466","c8c982","f2faff","ffda87","d0bd96","dba550","d69956"]
const Harvest = preload("res://skins/harvest/field.gd")
var scenery := Harvest.new()
var buildings: Texture2D
var map_lots: Array = []
var lots: Array[Rect2] = []
var sources: Array[Rect2] = []
var tints: Array[Color] = []
var current := -1
var offset := Vector2.ZERO

func prepare(canvas, region: int) -> void:
	Harvest.prepare()
	buildings = Harvest.atlas
	current = region
	map_lots = canvas.terrain.lots if canvas.terrain.lots.size() == canvas.terrain.WALLS.size() else LOTS[current]
	lots.clear()
	sources.clear()
	tints.clear()

func backdrop(g, arena: Rect2, texture: Texture2D, region: int) -> void:
	# Extend only the soil and sea beyond the playable area, never duplicate
	# interactive landmarks or introduce a second set of forest boundaries.
	var screen := Rect2(0, 0, g.w, g.h)
	if arena.encloses(screen):
		return
	var first := ((screen.position - arena.position) / arena.size).floor()
	var last := ((screen.end - arena.position) / arena.size).floor()
	for y in range(int(first.y), int(last.y) + 1):
		for x in range(int(first.x), int(last.x) + 1):
			if x == 0 and y == 0:
				continue
			var tile := Rect2(arena.position + Vector2(x, y) * arena.size, arena.size)
			var flip := Vector2(-1 if x % 2 else 1, -1 if y % 2 else 1)
			g.draw_set_transform(tile.get_center(), 0, flip)
			soil(g, texture, Rect2(-tile.size / 2, tile.size), region)
	g.draw_set_transform(Vector2.ZERO)
	if region in [3, 5]:
		var shore := 1220.0 if region == 3 else -565.0
		var water := Color("396a89") if region == 3 else Color("265e8e")
		var edge: float = g.project(Vector2(0, shore) + offset).y
		var start := clampf(edge, 0, g.h) if region == 3 else 0.0
		var end := float(g.h) if region == 3 else clampf(edge, 0, g.h)
		g.draw_rect(Rect2(0, start, g.w, end - start), water)

func soil(canvas: Node2D, texture: Texture2D, area: Rect2, region: int) -> void:
	canvas.draw_texture_rect(texture, area, false, BASE[region])
	canvas.draw_rect(area, Color(WASH[region]))
	var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	var shade := Color(EDGE[region])
	var tones := PackedColorArray([Color(LIGHT[region]), shade, shade])
	for i in 4:
		canvas.draw_polygon(PackedVector2Array([area.get_center(), corners[i], corners[(i + 1) % 4]]), tones)
	Harvest.paint_light(canvas,area,Harvest.REGIONS[region],.20 if region==3 else .42)

func scatter(canvas: Node2D, area: Rect2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1103 + current
	var lit := Color(Color(VERGE[current]), 0.50)
	var dark := Color(Color(FLOOR[current]), 0.44)
	# Tiny clusters rather than uniformly distributed points behind soldiers.
	for i in 670:
		var patch := area.position + area.size * Vector2(rng.randf(), rng.randf())
		var drift := current in [3, 4]
		for j in rng.randi_range(2, 5):
			var p := (patch + Vector2(rng.randf_range(-30, 30), rng.randf_range(-12, 12))).snapped(Vector2(3, 3))
			var span := rng.randi_range(3, 10) if drift else 3
			canvas.draw_rect(Rect2(p, Vector2(span * 3, 3)), dark)
			canvas.draw_rect(Rect2(p + Vector2(3, -3), Vector2(span * 2, 3)), lit)
			if not drift and j % 2:
				canvas.draw_rect(Rect2(p + Vector2(6, -6), Vector2(3, 6)), dark)

# Panorama and recruitment use the exact same sprites as the moving camera.
func woodland(canvas, woods: Array) -> void:
	scenery.begin(canvas,canvas.terrain,Model.BATTLEFIELD,true,Harvest.REGIONS[current])
	scenery.margin(canvas,canvas.terrain)
	scenery.cover(canvas,woods)

func settlement(canvas, walls: Array) -> void:
	settlement_kinds(canvas,walls,LOTS[current])

func settlement_kinds(canvas, walls: Array, kinds: Array) -> void:
	scenery.begin(canvas,canvas.terrain,Model.BATTLEFIELD,true,Harvest.REGIONS[current])
	for i in walls.size():
		var wall: Rect2 = walls[i]
		var key := _lot_key(wall,i,kinds)
		var dest := _building_area(wall,key)
		lots.append(dest)
		sources.append(Harvest.Slices.RECTS[key])
		tints.append(Harvest.DIM)
		scenery.building(canvas,wall,i,key,dest)

func _lot_key(wall: Rect2, i: int, kinds: Array) -> String:
	var kind := int(kinds[i]) if i<kinds.size() else int(LOTS[current][i%LOTS[current].size()])
	if current==1 and not Model.BOARD.intersects(wall) and kind==2 and i%3==1:
		return "threshing-barn"
	return Harvest.LOTS[clampi(kind,0,Harvest.LOTS.size()-1)]

func _building_area(wall: Rect2, key: String) -> Rect2:
	var src: Rect2 = Harvest.Slices.RECTS[key]
	var size := src.size*(wall.size.x/src.size.x)
	return Rect2(Vector2(wall.get_center().x,wall.end.y+3)-size*Vector2(.5,1),size)

func detail(g, arena: Rect2) -> void:
	var terrain = g.game.features
	if current != Features.base_index(terrain.map_index)-2: return
	scenery.begin(g,terrain,arena,false,Harvest.REGIONS[current])
	scenery.margin(g,terrain)
	scenery.cover(g,terrain.WOODS)
	for i in terrain.WALLS.size():
		var wall: Rect2 = terrain.WALLS[i]
		var key := _lot_key(wall,i,map_lots)
		scenery.building(g,wall,i,key,_building_area(wall,key))
