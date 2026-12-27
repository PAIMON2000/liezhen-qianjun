extends SceneTree

# Usage: --script tests/campaign_balance.gd -- a g,b,p,r,x,c 8
# Codes follow campaign.json. Each sample keeps the seed when swapping sides.
const Model = preload("res://src/campaign_model.gd")
const KINDS = "gbparxcmhuldsif"

func deploy(g,side:int,group:String):
	g.factions[side] = int(KINDS.find(group[0]) >= 7)
	g.tiers[side] = 3
	g.gold[side] = 10000
	var lines = [[],[]]
	for letter in group:
		var k = KINDS.find(letter)
		assert(k >= 0)
		lines[int(g.unit(k).reach > 26)].append(k)
	for back in 2:
		var line = lines[back]
		var height = 0
		for kind in line: height += g.footprints[kind].y
		var y = 8-height/2
		for kind in line:
			var width = g.footprints[kind].x
			var x = 12-(width if back and not lines[0].is_empty() else 0)
			var error = g.buy(side,kind,Vector2i(x if side == 0 else g.COLS-width-x,y))
			assert(error == "",str(error))
			y += g.footprints[kind].y
	g.gold[side] = 0

func series(left:String,right:String,samples:int):
	var wins = [0,0,0]
	var remaining = [0,0]
	var timeout = 0
	var totals = [0,0,0,0,0,0]
	for i in samples:
		for blue in 2:
			var g = Model.new(1222+i)
			g.phase = "deploy"
			g.cfg.command_points = 0
			deploy(g,blue,left)
			deploy(g,1-blue,right)
			g.start()
			g.sim.seed_value = 1222+i
			g.sim.rng.seed = 1222+i
			while g.phase == "battle": g.step()
			var sim = g.sim
			wins[2 if g.outcome < 0 else int(g.outcome != blue)] += 1
			for side in 2: remaining[int(side != blue)] += sim.counts[side]
			if sim.result == sim.STALEMATE: timeout += 1
			totals[0] += sim.blocks
			totals[1] += sim.charges
			totals[2] += sim.counters
			totals[3] += sim.friendly_hits
			for event in sim.events:
				if event[2] in ["撤离","撤射"]: totals[4] += 1
				if event[2] == "转为近战": totals[5] += 1
	print("%s vs %s W/L/D %s | left %.1f / %.1f | timeouts %d | blocks charges counters friendly hits escapes melee %s" % [left,right,wins,remaining[0]/(samples*2.0),remaining[1]/(samples*2.0),timeout,totals])

# Full campaign with regular income, upgrades and AI. Purchases are attempted
# in priority order. Unaffordable recruits carry no cost.
func campaign(preset:int) -> bool:
	var paths = [
		["","p","bg","rg","b","pa","ra","xg"],
		["","r","bg","gb","pp","ag","gb","bp"],
		["","x","pg","","","cg","gb","ra"]
	]
	var g = Model.new(625+preset)
	if not g.choose_opening(preset): return false
	while true:
		if g.round_no==1 or (g.round_no==3 and preset==2):
			if not g.upgrade(0): return false
		for role in paths[preset][g.round_no]:
			var kind = KINDS.find(role)
			var bought = false
			var preferred = [11,9,13,7,5,3,1]
			if g.unit(kind).reach>26: preferred = [5,7,3,9,1,11,13]
			for x in preferred:
				for y in [6,2,10,0,12,4,8,13]:
					if g.buy(0,kind,Vector2i(x,y))=="":
						bought = true
						break
				if bought: break
		if not g.start(): return false
		var roster = ["",""]
		for side in 2:
			for u in g.armies[side]:
				roster[side] += KINDS[u.kind]
				if not g.unlocked(side,u.kind) or g.gold[side]<0: return false
		while g.phase=="battle": g.step()
		print("Round ",g.round_no," ",roster," tiers ",g.tiers," gold ",g.gold," hp ",g.life," ticks ",g.tick)
		if g.match_over: break
		if not g.advance(): return false
	print("Winner ",g.match_winner)
	return true

func _init():
	var args = OS.get_cmdline_user_args()
	if args.is_empty():
		for other in ["b","p","g","r"]: series("a",other,4)
		series("r","p",4)
		series("gpa","gpb",4)
	elif args[0]=="campaign":
		var ok = campaign(int(args[1]))
		quit(0 if ok else 1)
		return
	else:
		for other in args[1].split(","): series(args[0],other,int(args[2]))
	quit()
