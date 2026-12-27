extends RefCounted

# A move is saved atomically. Only the visual interpolation lives here.
const Glyphs = preload("res://src/command_glyphs.gd")
const Frames = preload("res://src/unit_frames.gd")
var symbols = Glyphs.new()
var socket: ImageTexture
var origin := -1
var dest := -1
var before := 0
var progress := 0.0
var seconds := 0.8
var clock := 0.0
var warning := -1
var warning_left := 0.0
var hitboxes := {}

func begin(g,v,a:int,b:int,points:int):
	origin = a
	dest = b
	before = points
	progress = 0.0
	warning = -1
	seconds = clampf(v.pos(g,a).distance_to(v.pos(g,b))/78.0,0.42,1.2)

func warn(site:int):
	warning = site
	warning_left = 1.2

func advance(delta:float) -> bool:
	var prior := floori(clock*2.5)
	clock += delta
	var dirty := prior != floori(clock*2.5)
	if warning>=0:
		warning_left -= delta
		if warning_left<=0: warning = -1
		dirty = true
	if dest>=0:
		progress = minf(1,progress+delta/seconds)
		if progress>=1: dest = -1
		dirty = true
	return dirty

func foot(rect:Rect2) -> Vector2:
	return (rect.get_center()+Vector2(0.48*rect.size.x+6,0.43*rect.size.y+7)).round()

func position(v,i:int) -> Vector2:
	var p := foot(v.occupied[i])
	if i==dest:
		p = foot(v.occupied[origin]).lerp(p,progress)
		p.y += sin(progress*PI)*3
	return p.round()

func moving_anchor(g,v,anchor:Vector2) -> Vector2:
	var start:Vector2 = v._roof_anchor(v.occupied[origin])
	var carry := smoothstep(0.0,.35,progress)*smoothstep(0.0,.35,1-progress)
	var feet := position(v,dest)
	var offset := Vector2(-9 if start.x<=anchor.x else 9,-23)
	var mast := start.lerp(anchor,progress).lerp(feet+offset,carry).round()
	var hand := mast.lerp(feet+offset+Vector2(0,12),carry).round()
	g.draw_line(mast-Vector2(0,14),hand,Color("392335"),1.7)
	g.draw_line(mast-Vector2(0,14),hand,Color("bb8343"),.75)
	return mast

func _socket():
	var mask=symbols.sample("stamina",12).get_image()
	mask.convert(Image.FORMAT_RGBA8)
	var half=Vector2(mask.get_size())/2
	for y in mask.get_height():
		for x in mask.get_width():
			var original=mask.get_pixel(x,y)
			if original.a<0.1: continue
			var d=((Vector2(x,y)+Vector2(.5,.5)-half)/half).abs()
			var color=Color("393345") if d.x+d.y*.75<.66 else Color("817989").lerp(Color("e5d8c2"),original.get_luminance())
			if original.get_luminance()<.14: color=Color("362534")
			mask.set_pixel(x,y,Color(color,original.a))
	socket=ImageTexture.create_from_image(mask)

func draw(g,v,i:int):
	var flag:Rect2 = v.banners[i]
	var top := Vector2(flag.get_center().x,flag.position.y)
	var count:int = before if i==dest else v.r.remaining(i)
	if not socket: _socket()
	var step := 12 if v.zoom>=v.EmberMap.DETAIL else 9
	for j in v.r.DAILY_AP:
		var at := top+Vector2((j-1)*step,-step*.5-1)
		symbols.draw(g,"stamina",at+Vector2(0,.8),step,Color("30192bca"))
		if j<count:
			symbols.draw(g,"stamina",at,step,Color(1.5,1.5,1.35))
		else:
			var size := socket.get_size()*step/12.0
			g.draw_texture_rect(socket,Rect2(at-size/2,size),false)
	hitboxes[i] = [Rect2(top-Vector2(step*1.5,step+1),Vector2(step*3,step+1))]
	if v.zoom>=v.EmberMap.DETAIL or i==dest:
		var feet := position(v,i)
		var pose := Frames.IDLE+floori(clock*2.5)%2
		var facing := 1
		if i==dest:
			pose = floori(progress*seconds*12)%Frames.WALK
			if foot(v.occupied[origin]).x>foot(v.occupied[i]).x: facing = -1
		var shadow := PackedVector2Array()
		for n in 16: shadow.append(feet+Vector2.from_angle(n*TAU/16)*Vector2(9.5,2.2))
		g.draw_colored_polygon(shadow,Color("351e29a5"))
		# First recruit of the player's nation, including White Mast 032.
		var sheet:Texture2D = g.pixels.animation(v.r.ROSTER[v.r.player],false)
		g.draw_texture_rect_region(sheet,Rect2(feet-Vector2(23,34),Vector2(46*facing,46)),Rect2(pose*64,0,64,64))
		hitboxes[i].append(Rect2(feet-Vector2(12,23),Vector2(24,24)))
	if warning==i:
		var at := top+Vector2(-32,-16-(1.2-warning_left)*8)
		var alpha := clampf(warning_left*4,0,1)
		g._text(at.x+1,at.y+1,64,"行动点不足",12,Color("281927",alpha))
		g._text(at.x,at.y,64,"行动点不足",12,Color("ffdf99",alpha))
