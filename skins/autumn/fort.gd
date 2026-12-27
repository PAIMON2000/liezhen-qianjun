extends RefCounted

const Model = preload("res://src/campaign_model.gd")
const Features = preload("res://src/field_features.gd")
const Landscape = preload("res://skins/fort_landscape.gd")
const COVER := Rect2(900,0,254,127)
# Also referenced by map art previews for their separate UI landscape relief.
const SHADE := Rect2(1190,0,192,96)
const CROWN := Rect2(Vector2(900, 150), Features.AUTUMN_CROWN_SIZE)
const WALL := Rect2(Vector2(900, 260), Features.AUTUMN_WALL_SIZE)
const TUFT := Rect2(1180,300,26,11)
const MILL := Rect2(0,440,490,361)
const BRIDGE := Rect2(500,440,540,356)

var enabled := true
var scenery
var theme_row := 0
var wind := preload("res://skins/autumn/wind.gd").new()
var field: Texture2D
var atlas: Texture2D
var tufts := PackedVector2Array()

func _texture(name: String) -> Texture2D:
	var path := "res://skins/autumn/" + name + ".png"
	if ResourceLoader.exists(path):
		return load(path)
	return ImageTexture.create_from_image(Image.load_from_file(path))

func draw(canvas, terrain, arena: Rect2, overview: bool) -> void:
	if field == null:
		field = _texture("field")
		atlas = _texture("scenery")
		for i in 48:
			var uv := Vector2(fposmod(i*0.618,1.0),fposmod(i*0.293,1.0))
			if not Rect2(0.35,0.34,0.30,0.32).has_point(uv): tufts.append(uv)
	var scale_xy := arena.size / Model.BATTLEFIELD.size
	var offset: Vector2 = arena.position + (terrain.origin_offset - Model.BATTLEFIELD.position)*scale_xy
	var screen: Rect2 = arena if overview else Rect2(0,0,canvas.w,canvas.h)
	if not overview and not arena.encloses(screen):
		canvas.draw_rect(screen,Color("363a39"))
		_border(canvas,arena,scale_xy,screen)
	canvas.draw_texture_rect(field,arena,false,scenery.LAND[theme_row] if scenery else Color.WHITE)
	# Low scattered blades only beyond the two deployment areas.
	for uv in tufts:
		var spot := Rect2(arena.position + arena.size*uv,TUFT.size*scale_xy)
		if screen.intersects(spot): canvas.draw_texture_rect_region(atlas,spot,TUFT)
	if scenery:
		scenery.draw(canvas,terrain,arena,overview,theme_row)
	else:
		_draw_features(canvas, terrain, scale_xy, offset, screen)
	if not overview and canvas.game.phase == "battle":
		wind.draw(canvas,arena)

# The base game and the art previews use the same proportional silhouettes and
# contact pixels. Preview lighting may tint the central art without adding shadows.
func _draw_features(canvas, terrain, scale_xy: Vector2, offset: Vector2, screen: Rect2, highlight_core := false) -> void:
	for i in terrain.WOODS.size():
		var patch: Rect2 = terrain.WOODS[i]
		var area := Rect2(offset+patch.position*scale_xy,patch.size*scale_xy)
		if not screen.intersects(area): continue
		# The grass artwork already contains its dark roots and contact shading.
		var tint := Color(1.09, 1.035, 0.96) if highlight_core and i < 2 else Color.WHITE
		for bounds in Landscape.foliage_bounds(area, COVER.size):
			canvas.draw_texture_rect_region(atlas,bounds,COVER,tint)
	for i in terrain.WALLS.size():
		var lot: Rect2 = terrain.WALLS[i]
		var area := Rect2(offset+lot.position*scale_xy,lot.size*scale_xy)
		if not screen.intersects(area): continue
		# The statue and masonry sprites include their own ground-contact pixels.
		if i == 0:
			var tint := Color(1.25, 1.19, 1.05) if highlight_core else Color.WHITE
			canvas.draw_texture_rect_region(atlas,Landscape.fit_scenery(area, CROWN.size),CROWN,tint)
		else:
			var tier_height := area.size.y / Features.AUTUMN_WALL_ROWS
			for row in Features.AUTUMN_WALL_ROWS:
				var tier := Rect2(area.position + Vector2(0, row * tier_height), Vector2(area.size.x, tier_height))
				var tint := Color("a7a1a0") if row == 0 else Color.WHITE
				canvas.draw_texture_rect_region(atlas,Landscape.fit_scenery(tier, WALL.size),WALL,tint)

func _border(canvas, arena: Rect2, s: Vector2, screen: Rect2) -> void:
	var tree := Rect2(440 if s.x < 0.35 else 0,0,440,430)
	for src: Rect2 in [MILL,BRIDGE,tree]:
		var size := src.size*s*1.4
		var pos := Vector2(arena.position.x+arena.size.x*0.22,arena.end.y)
		if src == BRIDGE: pos.x = arena.end.x-arena.size.x*0.22-size.x
		if src == tree: pos = arena.position+Vector2(arena.size.x*0.2,-size.y)
		var dst := Rect2(pos,size)
		if screen.intersects(dst): canvas.draw_texture_rect_region(atlas,dst,src)
