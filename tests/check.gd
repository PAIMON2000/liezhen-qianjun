extends SceneTree
const Rules=preload("res://src/rules.gd")
const Battle=preload("res://src/battle.gd")
var r=Rules.new()
var failures=0

func check(ok:bool,desc:String):
	if ok: print("PASS ",desc)
	else:
		push_error(desc)
		failures+=1

func power_sum(sim) -> float:
	var total=0.0
	for m in sim.men: total+=m.hp
	return total

func play(p:Dictionary,speed:int) -> Dictionary:
	var b=Battle.new(r,p)
	var min_ratio=1.0
	while b.result=="":
		for sub in speed:
			b.step()
			if b.result!="": break
		if b.tick%60==0:
			for m in b.live:
				var j=b.heads[m.cell]
				while j>m.id:
					var n=b.men[j]
					min_ratio=minf(min_ratio,m.pos.distance_to(n.pos)/b.diameter)
					j=n.link
	check(min_ratio>0.3,"local separation, sampled min %.3f diameters" % min_ratio)
	return b.summary()

static func load_measures() -> Array:
	const PATH = "res://data/results.json"
	if not FileAccess.file_exists(PATH):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or not data.get("pairs") is Array:
		return []
	if data.get("hash") != FileAccess.get_sha256("res://data/rules.json"):
		return []
	if data.get("sim") != FileAccess.get_sha256("res://src/battle.gd"):
		return []
	if data.get("geometry") != FileAccess.get_sha256("res://src/rules.gd"):
		return []
	if data.pairs.size() != 3:
		return []
	for pair in data.pairs:
		if not pair is Array or pair.size() != 2 or not pair[0] is Dictionary or not pair[1] is Dictionary:
			return []
	return data.pairs

func _init():
	var p=r.setup()
	check(r.valid(p) and r.valid(r.setup(1)),"both enemy layouts")
	var other=p.duplicate(true)
	other.slots[1][0]=20
	check(r.conflict(other,1).contains("部署区") and not r.valid(other),"boundary")
	other.slots[1]=other.slots[2].duplicate()
	check(r.conflict(other,1).contains("重叠") and not r.valid(other),"overlap")
	other.format=0
	check(not r.valid(other) and not r.valid({"slots":[]}),"invalid saves")
	var measures = load_measures()
	if measures.is_empty():
		push_error("Missing, invalid or stale data/results.json. Review changes and run tests/measure.gd to refresh.")
		quit(1)
		return
	var results=[]
	for i in 3:
		var t=r.cfg.trials[i]
		var a=r.trial(i,false)
		var b=r.trial(i,true)
		check(r.valid(a) and r.valid(b) and r.valid(JSON.parse_string(JSON.stringify(b))),"valid experiment %d and save round trip" % i)
		var copy=a.duplicate(true)
		if i==2: copy.override=b.override
		else:
			var axis=0 if i==0 else 2
			copy.slots[t.team][axis]=b.slots[t.team][axis]
		check(copy==b and a!=b,"only planned variable differs %d" % i)
		var left=Battle.new(r,a)
		var right=Battle.new(r,b)
		check(left.counts==[315,315] and right.counts==left.counts and power_sum(left)==power_sum(right),"strength and health conserved")
		var pair=[]
		for j in 2:
			var s=play([a,b][j],1)
			check(JSON.parse_string(JSON.stringify(s)) == measures[i][j], "measurement replay %d/%d" % [i,j])
			check(s.rout>=0 and s.result!="","rout occurs and battle settles")
			for k in 10:
				if s.teams[k].distance>r.reach([a,b][j],k)+0.005:
					check(false,"exceeded reach")
			pair.append(s)
		results.append(pair)
		var l=pair[0].teams[t.team]
		var h=pair[1].teams[t.team]
		if i==0: check(l.first<h.first and l.contact<h.contact,"delayed cavalry")
		if i==1: check(r.footprint(a,2).size.y>r.footprint(b,2).size.y and r.footprint(a,2).size.x>r.footprint(b,2).size.x,"density changes area")
		if i==2: check(l.first>h.first and h.distance>t.a and h.distance<=t.b,"extended reach")
	for speed in [2,4]:
		check(play(p,speed)==results[0][0],"seeded replay at %dx" % speed)
	var cut=Battle.new(r,p)
	cut.limit=3
	for n in 5: cut.step()
	check(cut.result.begins_with("超时") and cut.tick==3 and cut.contact==-1 and cut.rout==-1,"timeout and unobserved events")
	var alt=play(r.setup(1),4)
	check(alt.result!="" and alt.tick<=r.cfg.timeout*r.cfg.hz,"alternate enemy finished: %s, %.2f s" % [alt.result,float(alt.tick)/alt.hz])
	print("FAILURES ",failures)
	quit(1 if failures>0 else 0)
