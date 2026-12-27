extends RefCounted

# The wind only samples the renderer clock. No particle nodes, RNG or simulation writes.
var clouds := true
var waves := true
var leaves := true
var _clouds: Array[Texture2D] = []
const WIND := Vector2(1.0,0.33)

func _cloud(seed_value: int) -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.056
	noise.fractal_octaves = 3
	var im := Image.create(192, 112, false, Image.FORMAT_RGBA8)
	for y in 112:
		for x in 192:
			var p := Vector2((x-96)/96.0, (y-56)/56.0)
			var d := p.length() + 0.36 * noise.get_noise_2d(x, y)
			var a := (1.0-smoothstep(0.33,0.91,d)) * (1.0-smoothstep(0.78,1.0,p.length()))
			im.set_pixel(x,y,Color(0.075,0.10,0.22,roundf(a*6.0)*0.021))
	return ImageTexture.create_from_image(im)

func draw(g, frame: Rect2) -> void:
	if not (clouds or waves or leaves):
		return
	if clouds and _clouds.is_empty():
		_clouds.assign([_cloud(111), _cloud(337)])
	var t: float = g.camera.render_tick(g) / g.game.HZ
	var screen := Rect2(0,0,g.w,g.h)
	# Each cloud starts and ends completely beyond the painted court.
	for i in range(6 if clouds else 0):
		var phase := fposmod(t * (0.009 + (i%2)*0.002) + 0.14 + i*0.169, 1.0)
		var pos := Vector2(-0.30,-0.07 + (i*3%5)*0.17) + WIND*phase*1.6
		var span := Vector2(0.43,0.38) if i%2 else Vector2(0.55,0.49)
		var dst := Rect2(frame.position + (pos-span/2)*frame.size, span*frame.size)
		if dst.intersects(screen):
			g.draw_texture_rect(_clouds[i%2], dst, false)
	# Short raking highlights travel in groups across the meadow.
	for i in range(24 if waves else 0):
		var phase := fposmod(t*0.24 + i*0.391, 1.0)
		var strength := sin(PI*phase)
		var u := Vector2(0.15+fposmod(i*0.397,0.60),0.25+fposmod(i*0.213,0.51)) + WIND*phase*0.11
		var p := frame.position + frame.size*u
		if not screen.has_point(p):
			continue
		for j in 5:
			var s := frame.size.x/4200.0
			var center := p + Vector2(j*5, (j*13)%9 - j*2)*s
			var tip := center + Vector2(7,-3)*s*strength
			g.draw_line(center,tip,Color(1,0.86,0.5,0.17*strength),maxf(s,0.6))
	# Small fluttering leaves originate near the windward canopy.
	for i in range(26 if leaves else 0):
		var age := fposmod(t * (0.086 + 0.006*(i%4)) + i*0.618, 1.0)
		var uv := Vector2(0.14+fposmod(i*0.137,0.51),0.13+fposmod(i*0.213,0.54)) + WIND*age*0.27
		uv.y += 0.009*sin(age*23.0+i)
		var quiet := smoothstep(0.10,0.15,(uv-Vector2(0.5,0.5)).length())
		if quiet == 0: continue
		var p := frame.position + frame.size*uv
		if not screen.has_point(p):
			continue
		var px := maxf(1.0/g.scale.x,frame.size.x/4200.0)
		var a := quiet*smoothstep(0.0,0.13,age)*(1.0-smoothstep(0.78,1.0,age))
		var v := Vector2.from_angle(sin(t*3+i))*px
		g.draw_line(p-v*2,p+v*2,Color(0.38,0.16,0.09,a),px*2)
		g.draw_line(p-v,p+v*2,Color(0.92,0.56,0.20,a),px)
