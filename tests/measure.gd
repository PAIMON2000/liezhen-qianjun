extends SceneTree
const Rules=preload("res://src/rules.gd")
const Battle=preload("res://src/battle.gd")
func _init():
	var r=Rules.new()
	var pairs=[]
	for i in 3:
		var pair=[]
		for b in [false,true]:
			var start=Time.get_ticks_msec()
			var p=r.trial(i,b)
			print("valid ", r.valid(p))
			var sim=Battle.new(r,p)
			while sim.result=="": sim.step()
			var s=sim.summary()
			pair.append(s)
			print(i,b," ",Time.get_ticks_msec()-start," ms ",s.result," ",s.counts," ",s.tick/15.0,"s ",s.contact," ",s.rout," ",s.teams[r.cfg.trials[i].team])
		pairs.append(pair)
	var f=FileAccess.open("res://data/results.json",FileAccess.WRITE)
	if f == null:
		push_error("Cannot write data/results.json")
		quit(1)
		return
	f.store_string(JSON.stringify({"version":r.cfg.version,"hash":FileAccess.get_sha256("res://data/rules.json"),"sim":FileAccess.get_sha256("res://src/battle.gd"),"geometry":FileAccess.get_sha256("res://src/rules.gd"),"pairs":pairs},"\t"))
	f.close()
	quit()
