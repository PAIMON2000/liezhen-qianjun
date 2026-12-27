extends SceneTree
const Model = preload("res://src/campaign_model.gd")
const Pixels = preload("res://src/pixel_units.gd")
var failures = 0

func check(value, label):
	if not value:
		push_error(label)
		failures += 1

func match_up(a,b):
	var model = Model.new(607)
	model.versus = true
	model.factions = [Pixels.ZHENDAN if a<23 else Pixels.FUSANG,Pixels.ZHENDAN if b<23 else Pixels.FUSANG]
	model.phase = "deploy"
	model.tiers = [3,3]
	check(model.buy(0,a,Vector2i(12,6))=="","left purchase")
	check(model.buy(1,b,Vector2i(2,6))=="","right purchase")
	check(model.start(),"launch")
	return model.sim

func mechanics():
	var sim = match_up(18,23)
	var c = sim.army[0]
	var m = c.men[0]
	var n = sim.army[1].men[0]
	sim._index()
	for j in 3:
		sim._strike(m,n,c,200)
		check(m.cool-sim.tick==4 if j<2 else m.cool-sim.tick>40,"repeater cadence")
		sim.tick=m.cool
	check(sim.missiles.size()==3,"burst")
	sim=match_up(21,30)
	check(sim.army[1].concealed,"concealment starts before orders")
	sim.step()
	check(sim.army[0].target==-1,"invisible target")
	sim.army[1].center=sim.army[0].center
	sim.refresh_stealth()
	check(not sim.army[1].concealed,"close reveal")
	c=sim.army[0]
	sim._strike(c.men[0],sim.army[1].men[0],c,210)
	check(sim.missiles.size()==6,"six projectiles")
	for kind in [24,29,30]:
		sim=match_up(kind,23)
		sim._index()
		c=sim.army[0]
		m=c.men[0]
		n=sim.army[1].men[0]
		if kind==29: m.hp=10
		sim._strike(m,n,c,10)
		check(sim.pending[n.id]>c.power*1.4,"opening or fury bonus")
		m.hp=c.max_hp
		sim.pending.fill(0)
		sim._strike(m,n,c,10)
		check(sim.pending[n.id]<c.power*1.14,"normal damage returns")
	sim=match_up(26,15)
	sim._index()
	c=sim.army[0]
	m=c.men[0]
	n=sim.army[1].men[0]
	var other=sim.army[1].men[1]
	n.pos=m.pos+Vector2(16,0)
	other.pos=m.pos-Vector2(16,0)
	sim._strike(m,n,c,16)
	check(sim.pending[other.id]>0,"sweep behind")
	sim=match_up(22,24)
	for i in 220: sim.step()
	check(sim.army[1].men.any(func(v):return v.trampled_at>=0),"chariot trample")

func _initialize():
	var pixels = Pixels.new()
	for side in [2,3]:
		pixels.matchup(side,side)
		var home: Image = pixels.teams[0].get_image()
		var away: Image = pixels.teams[1].get_image()
		var home_atlas: Image = pixels.poses[0].get_image()
		var away_atlas: Image = pixels.poses[1].get_image()
		for j in 8:
			var kind: int = Pixels.FIRST[side] + j
			var rect := Rect2i(Pixels.portrait_region(kind, side))
			var idle := Pixels.Frames.region(j, Pixels.Frames.IDLE, false, 32)
			var blue := home.get_region(rect)
			var red := away.get_region(rect)
			check(blue.get_used_rect().has_area() and blue.get_data() != red.get_data(), "distinct away %d/%d" % [side,j])
			check(blue.get_data() == home_atlas.get_region(idle).get_data()
				and red.get_data() == away_atlas.get_region(idle).get_data(), "native idle portrait %d/%d" % [side,j])
		for i in 3:
			var model=Model.new(10+i)
			model.factions=[side,5-side]
			check(model.choose_opening(i),"opening")
			check(model.start() and model.armies[1].size()>=3,"AI deployment")
			check(model.recruits(0).size()==8,"roster")
			for tier in [1,2,3]:
				check(model.recruits(0).filter(func(k):return model.unit(k).tier==tier).size()==(2 if tier==3 else 3),"tier split")
	for i in 8:
		var sim=match_up(i+15,i+23)
		for t in 480:
			sim.step()
			if sim.result!="": break
		print(i," ",sim.counts)
		check(sim.army[0].first>=0 or sim.army[1].first>=0,"pair engaged")
	mechanics()
	print("Eastern failures: ",failures)
	quit(int(failures>0))
