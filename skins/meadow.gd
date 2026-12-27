extends "res://src/paint.gd"

# Bake the entire 4x4 battlefield once. Positions are relative to the compass.
func _land():
	rng.seed = 735
	var c = Vector2(1600,760)
	# Keep open ground clear of silhouettes. Low-contrast worn grass bands
	# follow the prevailing wind rather than a straight line through units.
	const PATH := "res://skins/fort_meadow.png"
	var base: Texture2D = load(PATH) if ResourceLoader.exists(PATH) else ImageTexture.create_from_image(Image.load_from_file(PATH))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	draw_texture_rect(base, Rect2(Vector2.ZERO, c * 2), false, Color(1.22, 1.16, 0.91))
	for i in 520:
		var p := Vector2(jitter(1600), jitter(760))
		var light := Color("e9c9672d") if absf(p.y) < 490 else Color("2e543b36")
		for j in rng.randi_range(3, 7):
			var q: Vector2 = (c + p + Vector2(jitter(49), jitter(13))).snapped(Vector2(3, 3))
			draw_rect(Rect2(q, Vector2(rng.randi_range(3, 10) * 3, 3)), light)
	for r in [46,49,58]:
		draw_arc(c,r,0,TAU,100,Color("ffe4ac40"),1)
	for i in 32:
		var dir = Vector2.from_angle(TAU*i/32)
		draw_line(c+dir*50,c+dir*57,Color("ffdf9945"),1.5)
	for i in 8:
		draw_set_transform(c,PI*i/4)
		poly([[-5,11],[0,44 if i%2==0 else 26],[5,11],[0,16]],Color("fff1c942"))
	draw_set_transform(Vector2.ZERO)
	# Flat tufts only. Woods and buildings are drawn separately by the map.
	for i in (400 if OS.has_feature("web") else 1250):
		var p = c+Vector2(jitter(1600),jitter(760))
		for j in rng.randi_range(2,7):
			var q = p+Vector2(jitter(11),jitter(4))
			draw_rect(Rect2(q,Vector2(5,2)),Color("1c392834"))
			draw_rect(Rect2(q-Vector2(0,1),Vector2(3,1)),Color("cfca6742"))
	for i in (100 if OS.has_feature("web") else 300):
		var p = c+Vector2(jitter(1600),jitter(760))
		draw_rect(Rect2(p,Vector2(4,2)),Color("3a453950"))
		draw_rect(Rect2(p-Vector2(0,1),Vector2(3,2)),Color("a19b7f68"))
