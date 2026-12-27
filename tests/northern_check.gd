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
	model.factions = [4+(a-32)/8,4+(b-32)/8]
	model.phase = "deploy"
	model.tiers = [3,3]
	check(model.buy(0,a,Vector2i(12,6))=="","left purchase")
	check(model.buy(1,b,Vector2i(2,6))=="","right purchase")
	check(model.start(),"launch")
	return model.sim

func mechanics():
	var sim = match_up(42,32)
	sim._index()
	var c = sim.army[0]
	var m = c.men[0]
	var n = sim.army[1].men[0]
	var ammunition: int = m.ammo
	for j in ammunition:
		sim._strike(m,n,c,120)
		check(m.ammo == ammunition-1-j and sim.missiles.size() == j+1,"limited throws")
		sim.tick = m.cool
	sim._strike(m,n,c,12)
	check(sim.missiles.size()==ammunition and sim.pending[n.id]>0,"melee after last throw")
	sim._strike(c.men[1],n,c,10)
	check(c.men[1].ammo==0 and sim.missiles.size()==ammunition,"early contact")
	check(c.men[2].ammo==ammunition,"individual ammo")

# A broken shaft or stray pixel is visible even when the frame isn't empty.
func connected(tile:Image) -> bool:
	var remaining = {}
	for y in tile.get_height():
		for x in tile.get_width():
			if tile.get_pixel(x,y).a >= 0.5: remaining[Vector2i(x,y)] = true
	if remaining.is_empty(): return false
	var stack = [remaining.keys()[0]]
	while not stack.is_empty():
		var p = stack.pop_back()
		if not remaining.erase(p): continue
		for y in range(-1,2):
			for x in range(-1,2):
				var next = p + Vector2i(x,y)
				if remaining.has(next): stack.append(next)
	return remaining.is_empty()

func _initialize():
	var pixels = Pixels.new()
	for side in range(4,Pixels.NAMES.size()):
		pixels.matchup(side,side)
		var home: Image = pixels.teams[0].get_image()
		var away: Image = pixels.teams[1].get_image()
		var frames: Image = pixels.poses[0].get_image()
		var away_frames: Image = pixels.poses[1].get_image()
		for j in 8:
			var kind: int = Pixels.FIRST[side] + j
			var rect := Rect2i(Pixels.portrait_region(kind, side))
			var n: int = Pixels.SMALL[kind]
			var idle := Pixels.Frames.region(j, Pixels.Frames.IDLE, false, 32)
			var blue := home.get_region(rect)
			var red := away.get_region(rect)
			check(connected(blue), "broken portrait %d/%d" % [side,j])
			check(blue.get_data() == frames.get_region(idle).get_data()
				and red.get_data() == away_frames.get_region(idle).get_data(), "native idle portrait %d/%d" % [side,j])
			var mini_idle := Pixels.Frames.region(j, Pixels.Frames.IDLE, true, n)
			check(connected(frames.get_region(mini_idle)), "broken mini %d/%d" % [side,j])
			for f in Pixels.Frames.WALK:
				var mini = frames.get_region(Pixels.Frames.region(j, f, true, n))
				check(connected(mini),"broken tactical walk %d/%d/%d"%[side,j,f])
			check(blue.get_data() != red.get_data(), "distinct away %d/%d" % [side,j])
		for i in 3:
			var model=Model.new(10+i)
			model.factions=[side,side ^ 1]
			check(model.choose_opening(i),"opening")
			check(model.start() and model.armies[1].size()>=3,"AI deployment")
			check(model.recruits(0).size()==8,"roster")
			var tier_rosters := { "tsardom": [3, 4, 1], "byzantium": [3, 2, 3], "holy_see": [3, 2, 3], "jade": [4, 2, 2] }
			var expected: Array = tier_rosters.get(model.faction_id(0), [3, 3, 2])
			for tier in [1,2,3]:
				check(model.recruits(0).filter(func(k):return model.unit(k).tier==tier).size()==expected[tier - 1],"tier split")
	for first in range(32,Pixels.SMALL.size(),16):
		for i in 8:
			var sim=match_up(first+i,first+i+8)
			for t in 480:
				sim.step()
				if sim.result!="": break
			check(sim.army[0].first>=0 or sim.army[1].first>=0,"pair engaged %d" % (first+i))
	for kind in [59,62,69,86,93]:
		var sim = match_up(kind,72)
		var c = sim.army[0]
		check(c.ranged and c.skirmish and not c.straight,"mounted archery")
	mechanics()
	print("Northern failures: ",failures)
	quit(int(failures>0))
