extends Node2D

# 在离屏画布一次绘制地貌和四帧兵种图集。颜色与外观独立于规则。
const CLOTH = [Color("167aa0"),Color("b53532")]
const LIGHT = [Color("71ecff"),Color("ff9870")]
const INK = Color("16232c")
const GOLD = Color("ffcf76")
const SIZE = 36
var terrain=false
var rng=RandomNumberGenerator.new()

func _draw():
	if terrain:
		_land()
		return
	for k in 10:
		for frame in 4:
			draw_set_transform(Vector2(18+36*frame,25+k*36)*3,0,Vector2(3,3))
			_man(k,frame)

func poly(points:Array,col:Color):
	var p=PackedVector2Array()
	for v in points: p.append(Vector2(v[0],v[1]))
	draw_colored_polygon(p,col)

func rod(a:Vector2,b:Vector2,c:Color,w:float):
	draw_line(a,b,INK,w+1.1)
	draw_line(a,b,c,w)

func _man(k:int,frame:int):
	var t=k%5
	var side=int(k>=5)
	var coat=CLOTH[side]
	var edge=LIGHT[side]
	var steel=Color("deede7")
	var mount=t==0
	var a=1 if frame==1 else (-1 if frame==2 else 0)
	var swing=frame==3
	var y=-5 if mount else 0
	if mount:
		for x in [-5,-2,3,5]:
			rod(Vector2(x,-5),Vector2(x+a*signi(x),0),Color("6c4232"),1.25)
		poly([[-11,-3],[-8,-9],[2,-9],[5,-14],[9,-12],[11,-7],[7,-7],[5,-4],[-6,-4],[-7,-7]],INK)
		poly([[-7,-7],[-5,-9],[3,-8],[6,-13],[9,-11],[10,-8],[6,-9],[4,-5],[-5,-5]],Color("b77b50"))
		rod(Vector2(4,-9),Vector2(9,-10),GOLD,0.6)
	else:
		for i in [-1,1]:
			rod(Vector2(1.4*i,-4),Vector2(i*(1.5+a),0),Color("725043"),1.4)
	poly([[-2,y-10],[-6-a,y-3],[0,y-2],[4,y-4],[3,y-10]],INK)
	poly([[-2,y-9],[-5-a,y-4],[2,y-3],[3,y-9]],coat)
	draw_line(Vector2(-3,y-5),Vector2(2,y-4),edge,1)
	draw_circle(Vector2(0,y-11),3.65,INK)
	draw_circle(Vector2(0,y-11),2.95,coat if t==1 else Color("98adbb"))
	draw_circle(Vector2(1,y-11),1.9,Color("f6bd81"))
	draw_line(Vector2(-2.7,y-12),Vector2(3.3,y-12),edge if t==1 else steel,1.5)
	if t!=1:
		draw_line(Vector2(-0.5,y-12),Vector2(0.2,y-8.5),INK,1.25)
		poly([[-4,y-13],[-3,y-16],[1,y-16],[2,y-14],[-1,y-14]],coat)
		draw_line(Vector2(-3,y-15.6),Vector2(1,y-15.6),edge,0.9)
	if t==1:
		var x=6 if swing else 4
		draw_arc(Vector2(x-2,-8),4.8,-1.25,1.25,10,INK,1.8)
		draw_arc(Vector2(x-2,-8),4.8,-1.25,1.25,10,GOLD,1)
		draw_polyline([Vector2(x,-13),Vector2(x-3,-8),Vector2(x,-3)],steel,0.5)
		if swing: rod(Vector2(2,-8),Vector2(13,-8),steel,0.6)
	elif t==2:
		var x=5 if swing else 3
		poly([[x-4,-10],[x+3,-11],[x+3,-3],[x,-1],[x-4,-3]],INK)
		poly([[x-3,-9],[x+2,-10],[x+2,-4],[x,-2],[x-3,-4]],coat)
		draw_line(Vector2(x,-9),Vector2(x,-3),edge,1.25)
		draw_line(Vector2(x-3,-8),Vector2(x+2,-9),GOLD,1)
	else:
		var tip=Vector2(15,y-8) if swing else Vector2(11,y-14)
		if t==3:
			rod(Vector2(3,-7),Vector2(11,-7) if swing else Vector2(6,-15),steel,1.6)
		else:
			rod(Vector2(-3,y-5),tip,Color("d59e57"),1)
			draw_line(tip.lerp(Vector2(-3,y-5),0.23),tip,steel,1.6)
		draw_circle(Vector2(0,y-7),2.7,INK)
		draw_circle(Vector2(0,y-7),2.1,coat)
		draw_circle(Vector2(0,y-7),1,GOLD)

func jitter(n:float) -> float:
	return rng.randf_range(-n,n)

func _land():
	rng.seed=735
	draw_rect(Rect2(0,0,1600,760),Color("66774e"))
	for i in 1600:
		var p=Vector2(rng.randf()*1600,rng.randf()*760)
		var r=rng.randf_range(15,95)
		draw_set_transform(p,0,Vector2(1,0.65))
		draw_circle(Vector2.ZERO,r,Color("132f2e12") if rng.randf()<0.55 else Color("ebcf7912"))
	draw_set_transform(Vector2.ZERO)
	for i in 4500:
		var x=jitter(800)
		var y=380+sin(x*0.008)*43+rand_gauss()*48
		draw_circle(Vector2(800+x,y),rng.randf_range(2,23),Color("dbb26b0c"))
	for i in 26000:
		var p=Vector2(rng.randf()*1600,rng.randf()*760)
		var light=Color("efdd9144") if rng.randf()<0.48 else Color("1c3e3944")
		draw_line(p,p+Vector2(jitter(5),jitter(3)),light,rng.randf_range(0.6,2.2))
	for r in [95,101,118]:
		draw_arc(Vector2(800,380),r,0,TAU,100,Color("f6dda44a"),2)
	for i in 32:
		var dir=Vector2.from_angle(TAU*i/32)
		draw_line(Vector2(800,380)+dir*102,Vector2(800,380)+dir*116,Color("ead19255"),3)
	for i in 8:
		draw_set_transform(Vector2(800,380),PI*i/4)
		poly([[-10,23],[0,88 if i%2==0 else 53],[10,23],[0,32]],Color("fff0c845"))
	draw_set_transform(Vector2.ZERO)
	for i in 600:
		var p=Vector2(rng.randf()*1600,rng.randf()*760)
		if p.x>172 and p.x<1428 and p.y>44 and p.y<716: continue
		var r=rng.randf_range(7,31)
		draw_circle(p+Vector2(7,10),r,Color("14262480"))
		draw_circle(p,r,Color("253e32"))
		for j in 8:
			var q=p+Vector2(jitter(r*0.68),jitter(r*0.65))
			draw_circle(q,r*0.57,Color("4a602e") if i%4 else Color("915121"))
			draw_circle(q-Vector2(2,3),r*0.43,Color("698042") if i%4 else Color("c98736"))
			draw_circle(q-Vector2(3,7),r*0.24,Color("e2cd7566"))

func rand_gauss() -> float:
	return rng.randfn(0,1)
